<#
  ① 安裝軟體
#>

$OdtUrl = 'https://officecdn.microsoft.com/pr/wsus/setup.exe'
$QsUrl  = 'https://download.teamviewer.com/download/TeamViewerQS_x64.exe'
# QuickSupport 是單一程式，直接放在公用桌面（每個帳號的桌面都看得到），不另外建捷徑
$QsExe    = Join-Path $PublicDesk 'TeamViewerQS_x64.exe'
$OldQsDir = Join-Path $env:ProgramFiles 'TeamViewer QuickSupport'    # v1.1.0 以前放的位置

$Apps = @{
    chrome = @{ Name = 'Google Chrome'; Id = 'Google.Chrome'; Source = 'winget'
        Paths = @("$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
                  "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
                  "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")
        FallbackUrl = 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi'
        FallbackFile = 'chrome-enterprise-x64.msi' }
    line = @{ Name = 'LINE'; Id = 'XPFCC4CD725961'; Source = 'msstore'
        Paths = @("$env:LOCALAPPDATA\LINE\bin\LineLauncher.exe",
                  "$env:LOCALAPPDATA\LINE\bin\current\LINE.exe") }
    bandizip = @{ Name = 'Bandizip'; Id = 'Bandisoft.Bandizip'; Source = 'winget'
        Paths = @("$env:ProgramFiles\Bandizip\Bandizip.exe",
                  "${env:ProgramFiles(x86)}\Bandizip\Bandizip.exe")
        FallbackUrl = 'https://bandisoft.app/bandizip/BANDIZIP-SETUP-STD-X64.EXE'
        FallbackFile = 'BANDIZIP-SETUP-STD-X64.EXE'; FallbackArgs = '/S' }
    acrobat = @{ Name = 'Adobe Acrobat Reader'; Id = 'Adobe.Acrobat.Reader.64-bit'; Source = 'winget'
        Paths = @("$env:ProgramFiles\Adobe\Acrobat DC\Acrobat\Acrobat.exe",
                  "${env:ProgramFiles(x86)}\Adobe\Acrobat Reader DC\Reader\AcroRd32.exe") }
    # 微軟商店應用程式：沒有固定的程式位置，用套件名稱判斷有沒有安裝
    '3cx' = @{ Name = '3CX'; Id = '9NW77489NGJ0'; Source = 'msstore'; Package = '3CXDMCC.3CX' }
}

# 程式有沒有裝：回傳程式位置（商店應用程式回傳套件名稱），沒裝回傳 $null
function Get-AppPath($app) {
    if (-not $app.Package) { return (Get-FirstExisting $app.Paths) }
    $repo = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\Repository\Packages'
    return (Get-Item -Path "$repo\$($app.Package)_*" -ErrorAction SilentlyContinue | Select-Object -First 1).PSChildName
}

# ---------------- 安裝前檢查（網路、winget），只做一次 ----------------
$script:InstallReady = $null
function Test-InstallReady([switch]$NeedWinget) {
    if ($null -eq $script:InstallReady) {
        try {
            $null = Invoke-WebRequest -Uri 'http://www.msftconnecttest.com/connecttest.txt' -UseBasicParsing -TimeoutSec 15
            Info '網路：正常'
            $script:InstallReady = $true
        } catch {
            Fail '無法連線網路，安裝項目全部略過'
            $script:InstallReady = $false
        }
    }
    if (-not $script:InstallReady) { return $false }

    if ($NeedWinget) {
        if ($null -eq $script:WingetOk) {
            if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
                Info '找不到 winget，嘗試註冊「應用程式安裝程式」…'
                try { Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe } catch { }
                $env:Path += ";$env:LOCALAPPDATA\Microsoft\WindowsApps"
            }
            $script:WingetOk = [bool](Get-Command winget -ErrorAction SilentlyContinue)
            if ($script:WingetOk) {
                Info "winget：$(& winget --version)"
                & winget source update 2>&1 | Out-Null
            } else {
                Fail 'winget 無法使用。請到 Microsoft Store 更新「應用程式安裝程式」後再執行'
                Start-Process 'ms-windows-store://pdp/?productid=9NBLGGH4NNS1'
            }
        }
        return $script:WingetOk
    }
    return $true
}

# 執行 winget，把輸出逐行顯示在執行紀錄（濾掉進度條字元）
function Invoke-Winget([string[]]$wargs) {
    $global:LASTEXITCODE = 0
    & winget @wargs 2>&1 | ForEach-Object {
        $l = ("$_" -replace '[\x00-\x1F]', ' ').Trim()
        if ($l.Length -gt 1 -and $l -notmatch '[█▒░■]' -and $l -notmatch '^[\-\\|/\s]+$') { Info "  $l" }
    }
    return $LASTEXITCODE
}

# 從官方網站下載安裝檔並安裝，回傳安裝程式的結束代碼
function Invoke-AppFallback($app) {
    $file = Join-Path $TempDir $app.FallbackFile
    Save-File $app.FallbackUrl $file
    Info '安裝中…'
    if ($file -like '*.msi') {
        $p = Start-Process msiexec.exe -ArgumentList "/i `"$file`" /qn /norestart" -Wait -PassThru
    } else {
        $p = Start-Process -FilePath $file -ArgumentList $app.FallbackArgs -Wait -PassThru
    }
    Start-Sleep -Seconds 3
    return $p.ExitCode
}

function Install-App($app) {
    $exe = Get-AppPath $app
    if ($exe) { Ok "$($app.Name) 已安裝，略過"; return }
    if (-not (Test-InstallReady -NeedWinget)) { return }

    Info "winget 安裝 $($app.Name) 中…"
    $code = Invoke-Winget @('install', '--id', $app.Id, '-e', '--source', $app.Source, '--silent',
                            '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
    Start-Sleep -Seconds 3
    $exe = Get-AppPath $app

    # winget 失敗時（例如廠商更新了安裝檔、winget 清單還沒跟上造成「雜湊不符」），改從官方網站下載
    if (-not $exe -and $app.FallbackUrl) {
        Warn ("winget 安裝失敗（代碼 0x{0:X8}），改從官方網站下載最新版" -f $code)
        try {
            $exit = Invoke-AppFallback $app
            $exe = Get-FirstExisting $app.Paths
            if (-not $exe) { Fail "$($app.Name) 官方安裝檔結束代碼 $exit"; return }
        } catch {
            Fail "$($app.Name) 官方網站下載失敗：$($_.Exception.Message)"; return
        }
    }

    # 商店應用程式沒裝成功：打開商店頁面，讓使用者自己按「取得」
    if (-not $exe -and $app.Package) {
        Info ("自動安裝沒有成功（代碼 0x{0:X8}），改成打開微軟商店" -f $code)
        Start-Process "ms-windows-store://pdp/?productid=$($app.Id)"
        while (-not $exe) {
            $yes = Ask -Title "從微軟商店安裝 $($app.Name)" -Text "沒辦法自動安裝，已經幫你打開微軟商店。`n請按「取得」或「安裝」，等它裝好。" `
                       -Detail '裝好之後按「已裝好，檢查」。' -Yes '已裝好，檢查' -No '略過'
            if (-not $yes) { Warn "已略過：$($app.Name)"; return }
            $exe = Get-AppPath $app
            if (-not $exe) { Info "還沒偵測到 $($app.Name)，請等商店顯示安裝完成" }
        }
    }

    if ($exe)            { Ok "$($app.Name) 安裝完成" }
    elseif ($code -eq 0) { Warn "$($app.Name)：winget 回報成功，但找不到程式位置" }
    else                 { Fail ("$($app.Name)：winget 代碼 0x{0:X8}" -f $code) }
}

function Install-Chrome   { Install-App $Apps.chrome }
function Install-Line     { Install-App $Apps.line }
function Install-Bandizip { Install-App $Apps.bandizip }
function Install-Acrobat  { Install-App $Apps.acrobat }
function Install-3CX      { Install-App $Apps['3cx'] }

function Install-QuickSupport {
    if (-not (Test-InstallReady)) { return }
    try {
        $tmp = Join-Path $TempDir 'TeamViewerQS_x64.exe'
        Save-File $QsUrl $tmp
        Get-Process -Name 'TeamViewerQS*' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue   # 正在執行時無法覆蓋
        Copy-Item -LiteralPath $tmp -Destination $QsExe -Force -ErrorAction Stop
        Ok '已下載最新版 QuickSupport 到桌面'

        # 清掉舊版放的位置和指向它的捷徑，避免桌面上出現兩個
        $wsh = New-Object -ComObject WScript.Shell
        foreach ($desk in @($PublicDesk, $UserDesk) | Select-Object -Unique) {
            foreach ($lnk in Get-ChildItem -LiteralPath $desk -Filter '*.lnk' -Force -ErrorAction SilentlyContinue) {
                try { $t = $wsh.CreateShortcut($lnk.FullName).TargetPath } catch { $t = '' }
                if ($t -and $t.StartsWith($OldQsDir, [StringComparison]::OrdinalIgnoreCase)) {
                    Remove-Item -LiteralPath $lnk.FullName -Force -ErrorAction SilentlyContinue
                }
            }
        }
        if (Test-Path -LiteralPath $OldQsDir) {
            Remove-Item -LiteralPath $OldQsDir -Recurse -Force -ErrorAction SilentlyContinue
            Info '已移除舊版放在 Program Files 的 QuickSupport 和它的捷徑'
        }
    } catch {
        if (Test-Path $QsExe) { Warn "下載新版失敗，保留舊版：$($_.Exception.Message)" }
        else { Fail $_.Exception.Message }
    }
}

function Install-Office {
    $c2r = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Office\ClickToRun\Configuration' -ErrorAction SilentlyContinue
    $releaseIds = if ($c2r) { "$($c2r.ProductReleaseIds)" } else { '' }
    if ($releaseIds -match 'Standard2019Volume' -and (Test-Path (Join-Path $OfficeRoot 'WINWORD.EXE'))) {
        Ok 'Office 2019 標準版已安裝，略過'; return
    }
    if (-not (Test-InstallReady)) { return }

    $odtDir = Join-Path $TempDir 'odt'
    $odt    = Join-Path $odtDir 'setup.exe'
    try {
        Info '下載 Office 部署工具（ODT）'
        Save-File $OdtUrl $odt
    } catch { Fail $_.Exception.Message; return }

    if ($releaseIds) {
        Warn "這台電腦已經有其他版本的 Office：$releaseIds"
        $yes = Ask -Title '這台電腦已經有其他版本的 Office' `
                   -Text '不同版本的 Office 不能同時存在，必須先移除才能安裝 Office 2019 標準版。' `
                   -Detail "偵測到：$releaseIds" -Yes '移除並安裝' -No '略過 Office'
        if (-not $yes) { Warn '保留現有 Office，略過安裝'; return }
        $removeXml = Join-Path $odtDir 'remove.xml'
        @'
<Configuration>
  <Remove All="TRUE" />
  <Display Level="Full" AcceptEULA="TRUE" />
  <Property Name="FORCEAPPSHUTDOWN" Value="TRUE" />
</Configuration>
'@ | Set-Content -Path $removeXml -Encoding UTF8
        Info '移除現有 Office 中（會出現 Office 視窗）…'
        Start-Process -FilePath $odt -ArgumentList "/configure `"$removeXml`"" -Wait
    }

    $cfg = Join-Path $odtDir 'config.xml'
    Copy-Item -LiteralPath (Join-Path $Root 'office\config.xml') -Destination $cfg -Force
    Info '安裝 Office 中，會出現 Office 官方安裝視窗（約 10–30 分鐘，視網速而定）…'
    $p = Start-Process -FilePath $odt -ArgumentList "/configure `"$cfg`"" -Wait -PassThru
    if (Test-Path (Join-Path $OfficeRoot 'WINWORD.EXE')) {
        Ok 'Office 2019 標準版安裝完成（尚未啟用）'
        $script:NeedReboot = $true
    } else {
        Fail "Office 安裝失敗，ODT 結束代碼 $($p.ExitCode)"
    }
}
