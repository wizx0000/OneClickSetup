<#
  共用函式（在背景執行緒裡使用）
  - 所有訊息透過 $sync.Queue 傳回主視窗顯示
  - 需要使用者回答 Yes / No 時透過 Ask 由主視窗跳對話框
#>

$utf8 = New-Object System.Text.UTF8Encoding $false

$DataDir    = Join-Path $env:ProgramData 'OneClickSetup'     # 只有加入網域的電腦會放預設程式設定檔
$TempDir    = Join-Path $env:TEMP 'OneClickSetup'
$PublicDesk = [Environment]::GetFolderPath('CommonDesktopDirectory')
$UserDesk   = [Environment]::GetFolderPath('Desktop')
$OfficeRoot = Join-Path $env:ProgramFiles 'Microsoft Office\root\Office16'
$Marker     = 'HKCU:\Software\OneClickSetup'

# ---------------- 訊息 ----------------
$script:StepWarn = 0
$script:StepErr  = 0

function Send($obj) { $sync.Queue.Enqueue($obj) }
function Log([string]$msg, [string]$level = 'info') { Send @{ T = 'log'; Msg = $msg; Level = $level } }
function Ok([string]$t)   { Log "  完成：$t" 'ok' }
function Info([string]$t) { Log "  $t" 'dim' }
function Warn([string]$t) { $script:StepWarn++; Log "  注意：$t" 'warn' }
function Fail([string]$t) { $script:StepErr++;  Log "  失敗：$t" 'err' }

# 在主視窗跳出確認卡片，等使用者回答（Yes 按鈕回傳 $true）
function Ask([string]$Text, [string]$Title = '一鍵安裝與設定', [string]$Yes = '是', [string]$No = '否', [string]$Detail = '') {
    $sync.HasAnswer = $false
    $sync.Question  = @{ Text = $Text; Title = $Title; Yes = $Yes; No = $No; Detail = $Detail }
    while (-not $sync.HasAnswer) { Start-Sleep -Milliseconds 150 }
    $sync.HasAnswer = $false
    return [bool]$sync.Answer
}

# ---------------- 一般工具 ----------------
function Set-Dword($path, $name, $val) {
    if (-not (Test-Path $path)) { New-Item -Path $path -Force | Out-Null }
    New-ItemProperty -Path $path -Name $name -Value $val -PropertyType DWord -Force | Out-Null
}

# 刪除路徑，回傳刪不掉的清單
function Remove-Paths($paths) {
    $left = @()
    foreach ($p in $paths) {
        if (Test-Path -LiteralPath $p) {
            Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction SilentlyContinue
            if (Test-Path -LiteralPath $p) { $left += $p }
        }
    }
    return ,$left
}

# 瀏覽器設定檔的 JSON 讀寫。不用 ConvertFrom-Json：它不分大小寫，
# 遇到 Chrome / Edge 裡「只有大小寫不同」的欄位名稱會整個讀取失敗。
# 讀出來是 Dictionary（分大小寫），用 $x['欄位'] 存取。
function New-JsonSerializer {
    Add-Type -AssemblyName System.Web.Extensions
    $s = New-Object System.Web.Script.Serialization.JavaScriptSerializer
    $s.MaxJsonLength = [int]::MaxValue
    $s.RecursionLimit = 1000
    return $s
}
function Read-Json($path) {
    try { return (New-JsonSerializer).DeserializeObject([IO.File]::ReadAllText($path, $utf8)) } catch { return $null }
}
function Write-Json($path, $obj) {
    [IO.File]::WriteAllText($path, (New-JsonSerializer).Serialize($obj), $utf8)
}
# 依路徑取值，中間任何一層不存在就回傳 $null
function Get-JsonNode($obj, [string[]]$keys) {
    foreach ($k in $keys) {
        if (-not ($obj -is [Collections.IDictionary]) -or -not $obj.ContainsKey($k)) { return $null }
        $obj = $obj[$k]
    }
    return ,$obj
}
function Get-FirstExisting([string[]]$paths) {
    foreach ($p in $paths) { if ($p -and (Test-Path -LiteralPath $p)) { return $p } }
    return $null
}

function Save-File([string]$url, [string]$dest) {
    $dir = Split-Path $dest -Parent
    if (-not (Test-Path $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    Info "下載：$url"
    try {
        Start-BitsTransfer -Source $url -Destination $dest -ErrorAction Stop
    } catch {
        (New-Object Net.WebClient).DownloadFile($url, $dest)
    }
    if (-not (Test-Path $dest) -or (Get-Item $dest).Length -lt 10KB) { throw "下載失敗：$url" }
    Info ("下載完成（{0:N1} MB）" -f ((Get-Item $dest).Length / 1MB))
}

# 找出目前使用者桌面上「別人留下的檔案和資料夾」。主視窗確認時、實際清除時都用這個，看到的和刪的才會一樣。
# 不列入：捷徑（由「整理桌面」處理）、程式檔（可能是 AnyDesk、QuickSupport 這類工具）、
#         這個工具本身（包括放著啟動器的資料夾）、工具存的紀錄檔
# 回傳 @{ Blocked = 不能清除的原因或 $null; Items = 檔案和資料夾 }
function Get-DesktopFiles([string]$desk = $UserDesk) {
    if (-not $desk -or -not (Test-Path -LiteralPath $desk)) { return @{ Blocked = '找不到桌面資料夾'; Items = @() } }
    # 桌面同步到雲端或放在伺服器時，刪除會連雲端、伺服器上的檔案一起刪
    $cloud = @($env:OneDrive, $env:OneDriveCommercial, $env:OneDriveConsumer) | Where-Object { $_ }
    if (@($cloud | Where-Object { "$desk\".StartsWith("$($_.TrimEnd('\'))\", [StringComparison]::OrdinalIgnoreCase) }).Count -or $desk -match '\\OneDrive( - [^\\]+)?\\') {
        return @{ Blocked = '桌面正在跟 OneDrive 同步，刪除會連雲端的檔案一起刪掉'; Items = @() }
    }
    if ($desk.StartsWith('\\')) { return @{ Blocked = '桌面放在網路伺服器上，刪除會動到伺服器的檔案'; Items = @() } }

    $keepExt = '.lnk', '.url', '.exe', '.msi', '.bat', '.cmd', '.ps1', '.appref-ms'
    $items = foreach ($i in Get-ChildItem -LiteralPath $desk -Force -ErrorAction SilentlyContinue) {
        if ($i.Name -eq 'desktop.ini' -or $i.Name -like '一鍵安裝紀錄-*.txt') { continue }
        if ($i.Attributes -band [IO.FileAttributes]::ReparsePoint) { continue }      # 指向別處的連結
        if ($i.PSIsContainer) {
            if ("$Root\".StartsWith("$($i.FullName)\", [StringComparison]::OrdinalIgnoreCase)) { continue }
            $tool = Get-ChildItem -LiteralPath $i.FullName -Filter '*.bat' -Recurse -Depth 3 -File -Force -ErrorAction SilentlyContinue |
                Where-Object { $_.Length -lt 100KB -and (Select-String -LiteralPath $_.FullName -Pattern 'OneClickSetup' -SimpleMatch -Quiet) } | Select-Object -First 1
            if ($tool) { continue }
        } elseif ($i.Extension -in $keepExt) { continue }
        $i
    }
    return @{ Blocked = $null; Items = @($items) }
}

# ---------------- 瀏覽器、檔案總管 ----------------
# 重複關閉，直到連續 3 秒都沒有再被自動啟動（Edge 的「啟動加速」會在背景自己重開）
function Stop-Browsers {
    $quiet = 0
    for ($i = 0; $i -lt 30 -and $quiet -lt 3; $i++) {
        $procs = Get-Process -Name chrome, msedge -ErrorAction SilentlyContinue
        if ($procs) { $procs | Stop-Process -Force -ErrorAction SilentlyContinue; $quiet = 0 } else { $quiet++ }
        Start-Sleep -Seconds 1
    }
    if (Get-Process -Name chrome, msedge -ErrorAction SilentlyContinue) { Warn 'Chrome / Edge 無法完全關閉，部分資料可能清不掉' }
}

# 排程工作的執行動作：透過 conhost --headless 啟動，完全不會出現命令視窗
# （直接執行 powershell -WindowStyle Hidden 還是會閃一下黑色視窗）
function New-HiddenAction([string]$exe, [string]$arguments) {
    $conhost = Join-Path $env:SystemRoot 'System32\conhost.exe'
    return New-ScheduledTaskAction -Execute $conhost -Argument ("--headless `"$exe`" $arguments")
}
function New-HiddenPsAction([string]$scriptPath, [switch]$Sta) {
    $staArg = if ($Sta) { '-STA ' } else { '' }
    return New-HiddenAction 'powershell.exe' ("-NoProfile {0}-ExecutionPolicy Bypass -WindowStyle Hidden -File `"{1}`"" -f $staArg, $scriptPath)
}

# 用「一般使用者權限」執行程式（這個工具本身是管理員權限；檔案總管、桌面操作必須用一般權限）
function Invoke-AsUser([string]$exe, [string]$arguments = '', [switch]$Wait, [int]$TimeoutSec = 90, [switch]$Hidden) {
    $name = 'OneClickSetup-RunAsUser'
    $user = [Security.Principal.WindowsIdentity]::GetCurrent().Name
    $action = if ($Hidden) { New-HiddenAction $exe $arguments }
              elseif ($arguments) { New-ScheduledTaskAction -Execute $exe -Argument $arguments }
              else { New-ScheduledTaskAction -Execute $exe }
    $principal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited
    $settings  = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
    Register-ScheduledTask -TaskName $name -Action $action -Principal $principal -Settings $settings -Force | Out-Null
    Start-ScheduledTask -TaskName $name
    if ($Wait) {
        Start-Sleep -Seconds 2
        for ($i = 0; $i -lt $TimeoutSec -and (Get-ScheduledTask -TaskName $name).State -eq 'Running'; $i++) { Start-Sleep -Seconds 1 }
    } else {
        Start-Sleep -Seconds 2
    }
    Unregister-ScheduledTask -TaskName $name -Confirm:$false -ErrorAction SilentlyContinue
}

# 等檔案總管自己重新啟動（Windows 會自動重開）；等不到就用一般使用者權限啟動
function Wait-Explorer {
    for ($i = 0; $i -lt 20; $i++) {
        if (Get-Process -Name explorer -ErrorAction SilentlyContinue) { Start-Sleep -Seconds 2; return }
        Start-Sleep -Milliseconds 500
    }
    Info '檔案總管沒有自動重新啟動，手動啟動中…'
    Invoke-AsUser 'explorer.exe'
    Start-Sleep -Seconds 3
}

# ---------------- 不留痕跡 ----------------
# 工具關閉後不留下任何排程工作、背景程式；重新開機也不會執行任何東西。
# 執行開始與結束時都會清一次（也會清掉舊版留下的登入工作）。
function Remove-Leftovers {
    Get-ScheduledTask -TaskName 'OneClickSetup*' -ErrorAction SilentlyContinue |
        Unregister-ScheduledTask -Confirm:$false -ErrorAction SilentlyContinue
    Remove-Item -Path $Marker -Recurse -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $TempDir -Recurse -Force -ErrorAction SilentlyContinue
    # 舊版放在 ProgramData 的腳本；只有「加入網域的電腦」的預設程式原則需要保留 defaults.xml
    if (Test-Path $DataDir) {
        # 保留原則正在使用的設定檔：預設程式（加入網域的電腦）、開始功能表釘選
        $keep = @(
            (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' -Name DefaultAssociationsConfiguration -ErrorAction SilentlyContinue).DefaultAssociationsConfiguration,
            (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer' -Name ConfigureStartPinsJSON -ErrorAction SilentlyContinue).ConfigureStartPinsJSON
        ) | Where-Object { $_ } | ForEach-Object { [Environment]::ExpandEnvironmentVariables($_) }
        Get-ChildItem -LiteralPath $DataDir -Force -ErrorAction SilentlyContinue |
            Where-Object { $keep -notcontains $_.FullName } |
            Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
        if (-not (Get-ChildItem -LiteralPath $DataDir -Force -ErrorAction SilentlyContinue)) {
            Remove-Item -LiteralPath $DataDir -Force -ErrorAction SilentlyContinue
        }
    }
}

function Initialize-Run {
    Remove-Leftovers
    New-Item -ItemType Directory -Path $TempDir -Force | Out-Null
}

function Complete-Run {
    Remove-Leftovers
    if (Get-ScheduledTask -TaskName 'OneClickSetup*' -ErrorAction SilentlyContinue) {
        Warn '有排程工作沒有清除乾淨，請到工作排程器刪除名稱開頭為 OneClickSetup 的工作'
    }
}
