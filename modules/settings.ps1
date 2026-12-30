<#
  ② 系統設定：預設程式、停用開機啟動、工作列、整理桌面
#>

# ---------------- 預設程式 ----------------
function Get-CapabilityMap([string]$appName, [string]$sub) {
    # 從 RegisteredApplications 讀程式自己登記的關聯（ProgId 以程式實際登記的為準）
    $map = @{}
    $reg = Get-ItemProperty 'HKLM:\SOFTWARE\RegisteredApplications' -ErrorAction SilentlyContinue
    if (-not $reg -or -not $reg.$appName) { return $map }
    $props = Get-ItemProperty "HKLM:\$($reg.$appName)\$sub" -ErrorAction SilentlyContinue
    if (-not $props) { return $map }
    foreach ($p in $props.PSObject.Properties) { if ($p.Name -notlike 'PS*') { $map[$p.Name] = "$($p.Value)" } }
    return $map
}
function Test-ProgId([string]$progId) { return (Test-Path "Registry::HKEY_CLASSES_ROOT\$progId") }

# Bandizip 登記的壓縮檔類型：副檔名 -> @(ProgId, 'Bandizip')
function Get-BandizipAssoc {
    $bz = Get-CapabilityMap 'Bandizip' 'FileAssociations'
    if ($bz.Count -eq 0) {
        foreach ($e in '.zip', '.7z', '.rar', '.tar', '.gz', '.tgz', '.bz2', '.xz', '.alz', '.egg', '.zipx', '.cab') { $bz[$e] = "Bandizip$e" }
    }
    $map = [ordered]@{}
    foreach ($e in ($bz.Keys | Sort-Object)) { if (Test-ProgId $bz[$e]) { $map[$e] = @($bz[$e], 'Bandizip') } }
    return $map
}

function Set-DefaultApps {
    $assoc = [ordered]@{}   # Identifier -> @(ProgId, ApplicationName)

    $chromeUrl  = Get-CapabilityMap 'Google Chrome' 'URLAssociations'
    $chromeFile = Get-CapabilityMap 'Google Chrome' 'FileAssociations'
    foreach ($id in 'http', 'https') {
        $pid_ = if ($chromeUrl[$id]) { $chromeUrl[$id] } else { 'ChromeHTML' }
        if (Test-ProgId $pid_) { $assoc[$id] = @($pid_, 'Google Chrome') }
    }
    foreach ($id in '.htm', '.html', '.shtml', '.xht', '.xhtml', '.mhtml') {
        $pid_ = if ($chromeFile[$id]) { $chromeFile[$id] } else { 'ChromeHTML' }
        if (Test-ProgId $pid_) { $assoc[$id] = @($pid_, 'Google Chrome') }
    }

    $acro = Get-CapabilityMap 'Adobe Acrobat' 'FileAssociations'
    foreach ($c in @($acro['.pdf'], 'Acrobat.Document.DC', 'AcroExch.Document.DC') | Where-Object { $_ }) {
        if (Test-ProgId $c) { $assoc['.pdf'] = @($c, 'Adobe Acrobat'); break }
    }

    $bz = Get-BandizipAssoc
    foreach ($e in $bz.Keys) { $assoc[$e] = $bz[$e] }

    if ($assoc.Count -eq 0) { Fail '找不到 Chrome、Acrobat Reader、Bandizip，無法設定預設程式'; return }

    # 加入網域的電腦：設定檔要長期保留給原則使用；其他電腦用完就刪（放暫存資料夾）
    $inDomain = (Get-CimInstance Win32_ComputerSystem).PartOfDomain
    if ($inDomain) { New-Item -ItemType Directory -Path $DataDir -Force | Out-Null; $xmlPath = Join-Path $DataDir 'defaults.xml' }
    else { $xmlPath = Join-Path $TempDir 'defaults.xml' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine('<?xml version="1.0" encoding="UTF-8"?>')
    [void]$sb.AppendLine('<DefaultAssociations>')
    foreach ($k in $assoc.Keys) {
        [void]$sb.AppendLine(('  <Association Identifier="{0}" ProgId="{1}" ApplicationName="{2}" />' -f $k, $assoc[$k][0], $assoc[$k][1]))
    }
    [void]$sb.AppendLine('</DefaultAssociations>')
    [IO.File]::WriteAllText($xmlPath, $sb.ToString(), $utf8)

    if (-not $assoc.Contains('https')) { Warn '網頁：Chrome 沒裝好，略過' }
    if (-not $assoc.Contains('.pdf'))  { Warn 'PDF：Acrobat Reader 沒裝好，略過' }

    # 1. 之後在這台電腦新增的帳號：第一次登入時自動套用
    & dism.exe /Online /Import-DefaultAppAssociations:"$xmlPath" | Out-Null
    if ($LASTEXITCODE -eq 0) { Info '已設定：之後新增的帳號第一次登入時自動套用' }

    # 2. 加入網域的電腦：用原則，每次登入都會套用（Windows 只對加入網域的電腦套用這個原則）
    #    （這是 Windows 自己在登入時處理的設定，不是這個工具在背景執行）
    $polKey = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System'
    if ($inDomain) {
        if (-not (Test-Path $polKey)) { New-Item -Path $polKey -Force | Out-Null }
        Set-ItemProperty -Path $polKey -Name 'DefaultAssociationsConfiguration' -Value $xmlPath -Type String
        Ok '已加入網域：設定原則，每次登入都會自動套用（重新登入後生效）'
        $script:NeedReboot = $true
        return
    }
    # 沒加入網域時原則無效，清掉舊版寫入的原則
    Remove-ItemProperty -Path $polKey -Name 'DefaultAssociationsConfiguration' -ErrorAction SilentlyContinue

    # 3. 目前的帳號：Windows 不允許程式直接修改預設程式，要使用者自己按一下
    $isWin11 = [int](Get-CimInstance Win32_OperatingSystem).BuildNumber -ge 22000

    # 3-1 網頁：打開 Chrome 的預設值頁面，最上方「設為預設值」一次改好全部網頁類型
    $web = @(@('https', 'http', '.html') | Where-Object { $assoc.Contains($_) })
    if ($web.Count -gt 0) {
        $bad = @($web | Where-Object { -not (Test-DefaultApp $_ $assoc[$_][0]) })
        if ($bad.Count -eq 0) { Ok '網頁 → Google Chrome（已經是預設）' }
        else {
            $how = if ($isWin11) { '在開啟的設定頁最上方，按「設為預設值」。' } else { '在「網頁瀏覽器」點目前的瀏覽器，改選 Google Chrome。' }
            for ($try = 1; $try -le 2 -and $bad.Count -gt 0; $try++) {
                if ($isWin11) { Start-Process ('ms-settings:defaultapps?registeredAppMachine=' + [uri]::EscapeDataString('Google Chrome')) }
                else          { Start-Process 'ms-settings:defaultapps' }
                Info '等待手動設定：網頁 → Google Chrome'
                $yes = Ask -Title '設定預設瀏覽器：Google Chrome' `
                           -Text "Windows 不允許程式自動修改預設瀏覽器，需要你按一下：`n$how" `
                           -Detail '設定好之後按「已設定，檢查」，工具會馬上確認。' -Yes '已設定，檢查' -No '略過'
                if (-not $yes) { break }
                Start-Sleep -Seconds 1
                $bad = @($web | Where-Object { -not (Test-DefaultApp $_ $assoc[$_][0]) })
            }
            Get-Process -Name SystemSettings -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
            if ($bad.Count -eq 0) { Ok '網頁 → Google Chrome' }
            else { Warn ("網頁沒有設定成功（{0} 仍是 {1}）" -f ($bad -join '、'), (Get-CurrentProgId $bad[0])) }
        }
    }

    # 3-2 PDF：跳出 Windows 的「選擇開啟方式」視窗，選好按「一律」就完成，不用自己找
    if (-not $assoc.Contains('.pdf')) { return }
    if (Test-DefaultApp '.pdf' $assoc['.pdf'][0]) { Ok '.pdf → Adobe Acrobat（已經是預設）'; return }
    foreach ($x in @(Set-ByOpenWith @(@{ Ext = '.pdf'; App = 'Adobe Acrobat' }) $assoc)) { Write-NotSet $x.Ext }
}

function Write-NotSet([string]$ext) {
    Warn ("{0} 沒有設定成功（目前是 {1}）" -f $ext, $(if ($c = Get-CurrentProgId $ext) { $c } else { '未設定' }))
}

# 一個一個跳出「選擇開啟方式」視窗讓使用者選；回傳還沒改好的項目（按「略過」就不再追問，回傳空的）
function Set-ByOpenWith($bad, $assoc) {
    $isWin11 = [int](Get-CimInstance Win32_OperatingSystem).BuildNumber -ge 22000
    $list = ($bad | ForEach-Object { "・$($_.Ext)　選「$($_.App)」" }) -join "`n"
    $alwaysWord = if ($isWin11) { '「一律」' } else { '勾選「一律使用此應用程式開啟」再按「確定」' }
    $yes = Ask -Title "還有 $($bad.Count) 種檔案的預設程式要設定" `
               -Text "接下來會一個一個跳出 Windows 的「選擇開啟方式」視窗，請照下面選好程式，再按 $alwaysWord：" `
               -Detail $list -Yes '開始設定' -No '略過'
    if (-not $yes) { Warn ('已略過：' + (($bad | ForEach-Object { $_.Ext }) -join '、')); return }

    foreach ($x in $bad) {
        Info "請在「選擇開啟方式」視窗選「$($x.App)」，再按 $alwaysWord（$($x.Ext)）"
        Invoke-OpenWith $x.Ext
        if (Test-DefaultApp $x.Ext $assoc[$x.Ext][0]) { Ok "$($x.Ext) → $($x.App)" } else { $x }
    }
}

# ---------------- 壓縮檔關聯 ----------------
# ZIP、RAR、7Z → Bandizip：先自動改；不行就跳「選擇開啟方式」；再不行就打開設定頁讓使用者自己改
function Set-ArchiveApps {
    $assoc = Get-BandizipAssoc
    if ($assoc.Count -eq 0) { Warn '找不到 Bandizip，請先安裝 Bandizip 再執行一次'; return }
    $bad = @()
    foreach ($e in '.zip', '.rar', '.7z') {
        if (-not $assoc.Contains($e)) { Warn "$e：Bandizip 沒有登記這種檔案，略過"; continue }
        $id = $assoc[$e][0]
        if (Test-DefaultApp $e $id) { Ok "$e → Bandizip（已經是預設）" }
        elseif (Set-ArchiveDefault $e $id) { Ok "$e → Bandizip（自動設定）" }
        else { Info "$e 沒辦法自動設定，改成手動選擇"; $bad += @{ Ext = $e; App = 'Bandizip' } }
    }
    if ($bad.Count -eq 0) { return }

    $left = @(Set-ByOpenWith $bad $assoc)
    if ($left.Count -eq 0) { return }

    $isWin11 = [int](Get-CimInstance Win32_OperatingSystem).BuildNumber -ge 22000
    if ($isWin11) {
        Start-Process ('ms-settings:defaultapps?registeredAppMachine=' + [uri]::EscapeDataString('Bandizip'))
        $how = '在開啟的 Bandizip 設定頁，點下面每一種檔案，改選 Bandizip。'
    } else {
        Start-Process 'ms-settings:defaultapps'
        $how = '在開啟的設定頁最下面，點「依檔案類型選擇預設應用程式」，把下面的檔案改成 Bandizip。'
    }
    Info '等待手動設定：壓縮檔 → Bandizip'
    $yes = Ask -Title '設定壓縮檔的預設程式：Bandizip' -Text $how `
               -Detail (($left | ForEach-Object { "・$($_.Ext)" }) -join "`n") -Yes '已設定，檢查' -No '略過'
    if ($yes) { Start-Sleep -Seconds 1 }
    Get-Process -Name SystemSettings -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    foreach ($x in $left) {
        if (Test-DefaultApp $x.Ext $assoc[$x.Ext][0]) { Ok "$($x.Ext) → Bandizip" } else { Write-NotSet $x.Ext }
    }
}

# 壓縮檔自動改預設程式：清掉使用者之前的選擇，Windows 就會改用登記在目前帳號的程式。
# 瀏覽器和 PDF 有 Windows 額外保護，不要用這個方式
function Set-ArchiveDefault([string]$ext, [string]$progId) {
    if ($ext -in '.pdf', '.htm', '.html') { return $false }
    try {
        $cls = "HKCU:\Software\Classes\$ext"
        if (-not (Test-Path $cls)) { New-Item -Path $cls -Force -ErrorAction Stop | Out-Null }
        Set-ItemProperty -Path $cls -Name '(default)' -Value $progId -ErrorAction Stop
        $key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey("Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\$ext", $true)
        if ($key) {
            foreach ($n in 'UserChoice', 'UserChoiceLatest') { $key.DeleteSubKeyTree($n, $false) }
            $key.Close()
        }
    } catch { Info "$ext：$($_.Exception.Message)"; return $false }
    [void](Get-EffectiveProgId $ext)                                                      # 確保 API 已載入
    [OneClick.Assoc]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)       # 通知檔案總管關聯改變了
    Start-Sleep -Milliseconds 500
    return ((Get-EffectiveProgId $ext) -eq $progId)
}

# 直接問 Windows：現在點兩下這種檔案，實際會用哪個程式登記開啟
function Get-EffectiveProgId([string]$ext) {
    if (-not ('OneClick.Assoc' -as [type])) {
        Add-Type -Namespace OneClick -Name Assoc -MemberDefinition @"
[DllImport("shlwapi.dll", CharSet = CharSet.Unicode)] public static extern int AssocQueryString(int flags, int str, string assoc, string extra, System.Text.StringBuilder o, ref uint n);
[DllImport("shell32.dll")] public static extern void SHChangeNotify(int e, int f, IntPtr a, IntPtr b);
"@
    }
    $n = [uint32]1024; $sb = New-Object System.Text.StringBuilder 1024
    if ([OneClick.Assoc]::AssocQueryString(0, 20, $ext, $null, $sb, [ref]$n) -ne 0) { return $null }
    return $sb.ToString()
}

# 跳出 Windows 的「選擇開啟方式」視窗（Windows 自己的程式，選「一律」會正式改掉預設值）
# 用一個空的範例檔觸發；選好後程式會順便開啟範例檔，這裡自動把它關掉
function Invoke-OpenWith([string]$ext) {
    $dir = Join-Path $TempDir 'openwith'
    New-Item -ItemType Directory -Path $dir -Force | Out-Null
    $file = Join-Path $dir "範例$ext"
    switch ($ext) {
        '.zip'  { [IO.File]::WriteAllBytes($file, [byte[]](@(0x50, 0x4B, 0x05, 0x06) + (,0 * 18))) }
        '.pdf'  { [IO.File]::WriteAllText($file, "%PDF-1.4`n%%EOF`n") }
        default { [IO.File]::WriteAllBytes($file, [byte[]]@()) }
    }
    $since = Get-Date
    Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\OpenWith.exe') -ArgumentList "`"$file`"" -Wait
    # 有些 Windows 版本會把視窗交給另一個 OpenWith 程序，等到它關掉為止（最多 5 分鐘）
    for ($i = 0; $i -lt 300 -and (Get-Process -Name OpenWith -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Seconds 1 }
    Start-Sleep -Seconds 2
    Get-Process -Name Bandizip, Acrobat, AcroRd32 -ErrorAction SilentlyContinue |
        Where-Object { $_.StartTime -gt $since } | Stop-Process -Force -ErrorAction SilentlyContinue
}

# 目前使用者某個類型的預設程式（Windows 11 新版可能存在 UserChoiceLatest）
function Get-CurrentProgId([string]$identifier) {
    if ($identifier.StartsWith('.')) {
        $base = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\$identifier"
    } else {
        $base = "HKCU:\Software\Microsoft\Windows\Shell\Associations\UrlAssociations\$identifier"
    }
    foreach ($k in "$base\UserChoiceLatest", "$base\UserChoiceLatest\ProgId", "$base\UserChoice") {
        $v = (Get-ItemProperty -Path $k -Name ProgId -ErrorAction SilentlyContinue).ProgId
        if ($v) { return $v }
    }
    return $null
}

# 使用者沒選過時（沒有 UserChoice），Windows 會用程式登記的預設值，也算成功
function Test-DefaultApp([string]$identifier, [string]$expected) {
    $cur = Get-CurrentProgId $identifier
    if ($cur) { return ($cur -eq $expected) }
    if ($identifier.StartsWith('.')) {
        return ((Get-ItemProperty "Registry::HKEY_CLASSES_ROOT\$identifier" -ErrorAction SilentlyContinue).'(default)' -eq $expected)
    }
    return $false
}

# ---------------- 停用開機啟動 ----------------
function Disable-StartupApps {
    $names = @(& (Join-Path $Root 'tasks\disable-startup.ps1'))
    if ($names.Count -gt 0) {
        Ok ("已停用：{0}" -f ($names -join '、'))
        Info '可在「工作管理員 → 開機啟動應用程式」重新啟用'
    } else {
        Ok '沒有需要停用的項目'
    }
}

# ---------------- 電源設定 ----------------
# 平衡；關閉顯示器永不、睡眠永不、PCI Express 省電關閉（電池使用中 / 一般電源都一樣；桌機沒有電池也一併設定，不影響）；關閉快速啟動
function Get-PowerValue([string]$sub, [string]$setting) {
    # 回傳 @(一般電源秒數, 電池秒數)；powercfg 輸出最後兩個 0x 數值依序是 AC、DC
    # 用 /qh：有些電腦會把設定隱藏，/query 讀不到
    $out = & powercfg.exe /qh SCHEME_CURRENT $sub $setting 2>$null
    $hex = @([regex]::Matches(($out -join "`n"), '0x[0-9a-fA-F]{8}') | ForEach-Object { [Convert]::ToInt32($_.Value, 16) })
    if ($hex.Count -ge 2) { return @($hex[-2], $hex[-1]) }
    return @($null, $null)
}

function Set-PowerPlan {
    $balanced = '381b4222-f694-41f0-9685-ff5bb260df2e'
    & powercfg.exe /setactive $balanced 2>$null
    if ($LASTEXITCODE -eq 0) { Ok '電源計劃：平衡' }
    else { Warn '這台電腦沒有「平衡」電源計劃，改用目前的電源計劃設定' }

    & powercfg.exe /change monitor-timeout-ac 0
    & powercfg.exe /change monitor-timeout-dc 0
    & powercfg.exe /change standby-timeout-ac 0
    & powercfg.exe /change standby-timeout-dc 0

    # 讀回來確認
    $mon   = Get-PowerValue 'SUB_VIDEO' 'VIDEOIDLE'
    $sleep = Get-PowerValue 'SUB_SLEEP' 'STANDBYIDLE'
    if ($mon[0] -eq 0 -and $mon[1] -eq 0) { Ok '關閉顯示器：永不（一般電源 / 電池）' }
    else { Warn "關閉顯示器設定可能沒有成功（一般電源 $($mon[0]) 秒、電池 $($mon[1]) 秒）" }
    if ($sleep[0] -eq 0 -and $sleep[1] -eq 0) { Ok '讓電腦睡眠：永不（一般電源 / 電池）' }
    else { Warn "睡眠設定可能沒有成功（一般電源 $($sleep[0]) 秒、電池 $($sleep[1]) 秒）" }

    # PCI Express > 連結狀態電源管理：關閉（0 = 關閉、1 = 中度省電、2 = 高度省電）
    if ($null -eq (Get-PowerValue 'SUB_PCIEXPRESS' 'ASPM')[0]) { Info 'PCI Express 連結狀態電源管理：這台電腦沒有這個設定，略過' }
    else {
        & powercfg.exe /setacvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ASPM 0
        & powercfg.exe /setdcvalueindex SCHEME_CURRENT SUB_PCIEXPRESS ASPM 0
        & powercfg.exe /setactive SCHEME_CURRENT     # 重新套用目前的計劃才會立刻生效
        $pcie = Get-PowerValue 'SUB_PCIEXPRESS' 'ASPM'
        if ($pcie[0] -eq 0 -and $pcie[1] -eq 0) { Ok 'PCI Express 連結狀態電源管理：關閉（一般電源 / 電池）' }
        else { Warn "PCI Express 連結狀態電源管理可能沒有關閉成功（一般電源 $($pcie[0])、電池 $($pcie[1])）" }
    }

    # 快速啟動：關閉。公司原則如果強制開啟，這裡改了也沒有用，要提醒
    $forced = (Get-ItemProperty 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\System' -Name HiberbootEnabled -ErrorAction SilentlyContinue).HiberbootEnabled
    $written = Set-RegZero 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power' 'HiberbootEnabled'
    if ($forced -eq 1) { Warn '快速啟動：這台電腦的公司原則強制開啟，無法關閉' }
    elseif ($written) { Ok '快速啟動：關閉（下次關機後生效）' }
    else { Warn '快速啟動沒有關閉成功，請到「控制台 > 電源選項 > 選擇按下電源按鈕時的行為」手動關閉' }
}

# ---------------- 有線網卡省電 ----------------
# 每家網卡的選項不一樣，所以不寫死：用驅動程式的內部代碼或名稱找出省電選項，有的才關
$NicPowerKeys = '*EEE', 'EEE', 'AdvancedEEE', 'EEELinkAdvertisement', 'EnableGreenEthernet', 'GreenEthernet', 'PowerSavingMode',
                'ULPMode', 'SipsEnabled', 'ReduceSpeedOnPowerDown', 'AutoDisableGigabit', '*SelectiveSuspend', '*DeviceSleepOnDisconnect'
$NicPowerName = '節能|省電|低功耗|綠色乙太|Green Ethernet|Energy[- ]Efficient|\bEEE\b|Power ?Sav|Low Power'
$NicPowerSkip = 'Wake|WOL|PME|IdleRestriction'    # 網路喚醒不動；IdleRestriction 是「限制省電」，關掉反而會更省電

# 實體有線網卡（含 USB 網卡、擴充座）；不含 Wi-Fi、藍牙、VPN、虛擬機，也不碰已停用的網卡
function Get-WiredAdapters {
    return @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object {
        $_.InterfaceType -eq 6 -and $_.NdisPhysicalMedium -in 0, 14 -and "$($_.Status)" -notin 'Disabled', 'Not Present' })
}

# 這張網卡的省電選項；Off = 驅動程式自己標示為「關閉」的值，找不到就不動它
function Get-NicPowerOptions($nic) {
    foreach ($p in Get-NetAdapterAdvancedProperty -InterfaceDescription $nic.InterfaceDescription -ErrorAction SilentlyContinue) {
        $key = "$($p.RegistryKeyword)"
        if ($key -match $NicPowerSkip) { continue }
        if ($key -notin $NicPowerKeys -and "$($p.DisplayName)" -notmatch $NicPowerName) { continue }
        $names = @($p.ValidDisplayValues); $vals = @($p.ValidRegistryValues)
        $off = $null
        for ($i = 0; $i -lt $names.Count -and $i -lt $vals.Count; $i++) {
            if ("$($names[$i])".Trim() -match '^(Disabled?|Off|關閉|關|停用|已停用|已關閉)$') { $off = "$($vals[$i])"; break }
        }
        if ($null -eq $off) { continue }
        @{ Name = "$($p.DisplayName)"; Key = $key; Off = $off; IsOff = ("$(@($p.RegistryValue)[0])" -eq $off); Prop = $p }
    }
}

# 「允許電腦關閉這個裝置以節省電源」取消打勾。回傳 off / already / none（沒有這個選項）/ reboot（重開機後生效）/ fail
function Disable-NicPowerOff($nic) {
    try {
        $pm = Get-NetAdapterPowerManagement -InterfaceDescription $nic.InterfaceDescription -ErrorAction Stop
        if ($pm) {
            if ("$($pm.AllowComputerToTurnOffDevice)" -eq 'Unsupported') { return 'none' }
            if ("$($pm.AllowComputerToTurnOffDevice)" -eq 'Disabled') { return 'already' }
            $pm.AllowComputerToTurnOffDevice = 'Disabled'
            $pm | Set-NetAdapterPowerManagement -NoRestart -ErrorAction Stop
            $pm = Get-NetAdapterPowerManagement -InterfaceDescription $nic.InterfaceDescription -ErrorAction Stop
            if ("$($pm.AllowComputerToTurnOffDevice)" -eq 'Disabled') { return 'off' }
        }
    } catch { }
    # 有些驅動程式不支援上面的指令，改寫微軟公布的登錄值（24 = 不允許關閉裝置），重開機後生效
    try {
        $class = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}'
        foreach ($k in Get-ChildItem $class -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' }) {
            $v = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
            if ("$($v.NetCfgInstanceId)" -ne "$($nic.InterfaceGuid)") { continue }
            if ($v.PnPCapabilities -eq 24) { return 'already' }
            New-ItemProperty -LiteralPath $k.PSPath -Name 'PnPCapabilities' -Value 24 -PropertyType DWord -Force -ErrorAction Stop | Out-Null
            return 'reboot'
        }
    } catch { }
    return 'fail'
}

function Set-NicPower {
    $nics = @(Get-WiredAdapters)
    if ($nics.Count -eq 0) { Info '找不到有線網卡，略過'; return }
    foreach ($nic in $nics) {
        Info "網卡：$($nic.InterfaceDescription)"
        $wasUp = "$($nic.Status)" -eq 'Up'

        $opts = @(Get-NicPowerOptions $nic)
        $todo = @($opts | Where-Object { -not $_.IsOff })
        $failed = @()
        foreach ($o in $todo) {
            try { $o.Prop | Set-NetAdapterAdvancedProperty -RegistryValue $o.Off -NoRestart -ErrorAction Stop }
            catch { $failed += $o.Name }
        }
        $power = Disable-NicPowerOff $nic

        # 設定要重新啟動網卡才會生效，只重新啟動一次；沒有改到東西就不動網路
        if ($todo.Count -gt $failed.Count -or $power -eq 'off') {
            Info '重新啟動網卡，網路會中斷幾秒…'
            try { Restart-NetAdapter -InterfaceDescription $nic.InterfaceDescription -Confirm:$false -ErrorAction Stop }
            catch { Warn '網卡沒辦法自動重新啟動，設定會在重開機後生效'; $script:NeedReboot = $true }
            if ($wasUp) {
                for ($i = 0; $i -lt 30; $i++) {
                    if ("$((Get-NetAdapter -InterfaceDescription $nic.InterfaceDescription -ErrorAction SilentlyContinue).Status)" -eq 'Up') { break }
                    Start-Sleep -Seconds 1
                }
                if ($i -ge 30) { Warn '網卡還沒恢復連線，請檢查網路線，或重開機再看一次' }
            }
        }

        # 讀回來確認
        if ($opts.Count -eq 0) { Info '這張網卡的驅動程式沒有省電選項' }
        else {
            $now = @(Get-NicPowerOptions $nic)
            $bad = @($now | Where-Object { -not $_.IsOff } | ForEach-Object { $_.Name })
            $good = @($now | Where-Object { $_.IsOff } | ForEach-Object { $_.Name })
            if ($good.Count -gt 0) { Ok ('省電選項已關閉：' + ($good -join '、')) }
            if ($bad.Count -gt 0 -or $now.Count -eq 0) { Warn ('沒有關閉成功：' + ($(if ($bad.Count) { $bad } else { $todo | ForEach-Object { $_.Name } }) -join '、')) }
        }
        switch ($power) {
            'off'     { Ok '「允許電腦關閉這個裝置以節省電源」：已取消打勾' }
            'already' { Ok '「允許電腦關閉這個裝置以節省電源」：本來就沒有打勾' }
            'none'    { Info '這張網卡沒有「允許電腦關閉這個裝置以節省電源」的選項' }
            'reboot'  { Ok '「允許電腦關閉這個裝置以節省電源」：取消打勾（重開機後生效）'; $script:NeedReboot = $true }
            default   { Warn '「允許電腦關閉這個裝置以節省電源」沒有改成功，請到「裝置管理員 > 網路介面卡 > 電源管理」手動取消' }
        }
    }
}

# ---------------- 工作列 ----------------
function Set-Taskbar {
    $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    Set-Dword $adv 'ShowTaskViewButton' 0   # 工作檢視
    Set-Dword $adv 'ShowCopilotButton' 0    # Copilot
    Set-Dword $adv 'TaskbarMn' 0            # 聊天／Teams
    # 搜尋：如果被隱藏就改成顯示圖示，原本有顯示則維持原樣
    $sk = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search'
    $mode = (Get-ItemProperty -Path $sk -Name SearchboxTaskbarMode -ErrorAction SilentlyContinue).SearchboxTaskbarMode
    if ($mode -eq 0) { Set-Dword $sk 'SearchboxTaskbarMode' 1 }

    # 取消釘選檔案總管與 Chrome 以外的所有應用程式
    function Test-Keep($item) {
        $id = [string]$item.Path
        # Chrome 本體才保留；Google Chat 等 Chrome 網頁應用程式（_crx_）要取消釘選
        return ($id -eq 'Microsoft.Windows.Explorer' -or $item.Name -eq 'Google Chrome' -or
                $id -eq 'Chrome' -or ($id -match '^Chrome\.' -and $id -notmatch '_crx_'))
    }
    $pinDir = Join-Path $env:APPDATA 'Microsoft\Internet Explorer\Quick Launch\User Pinned\TaskBar'
    $hasExplorer = $false; $hasChrome = $false; $unpinned = 0
    try {
        $apps = (New-Object -ComObject Shell.Application).NameSpace('shell:::{4234d49b-0245-4df3-b780-3893943456e1}').Items()
        foreach ($a in $apps) {
            $verb = $a.Verbs() | Where-Object { ($_.Name -replace '&', '') -match '從工作列取消釘選|Unpin from taskbar' } | Select-Object -First 1
            if (-not $verb) { continue }
            if (Test-Keep $a) {
                if ([string]$a.Path -eq 'Microsoft.Windows.Explorer') { $hasExplorer = $true } else { $hasChrome = $true }
            } else {
                try { $verb.DoIt(); $unpinned++ } catch { Warn "無法取消釘選：$($a.Name)" }
            }
        }
    } catch { }
    Ok "已取消釘選 $unpinned 個應用程式"
    # 檔案總管沒有「取消釘選」選項可偵測，改看工作列捷徑
    if (Test-Path -LiteralPath (Join-Path $pinDir 'File Explorer.lnk')) { $hasExplorer = $true }
    if (Test-Path -LiteralPath (Join-Path $pinDir '檔案總管.lnk')) { $hasExplorer = $true }

    # 檔案總管或 Chrome 沒有釘選時，用版面配置檔補上
    if (-not ($hasExplorer -and $hasChrome)) {
        $chromeLnk = @(
            "$env:ProgramData\Microsoft\Windows\Start Menu\Programs\Google Chrome.lnk",
            "$env:APPDATA\Microsoft\Windows\Start Menu\Programs\Google Chrome.lnk"
        ) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        $chromeXml = ''
        if ($chromeLnk) { $chromeXml = "        <taskbar:DesktopApp DesktopApplicationLinkPath=`"$chromeLnk`" />" }
        else { Warn '這台電腦找不到 Google Chrome，無法釘選' }
        $xml = @"
<?xml version="1.0" encoding="utf-8"?>
<LayoutModificationTemplate xmlns="http://schemas.microsoft.com/Start/2014/LayoutModification" xmlns:defaultlayout="http://schemas.microsoft.com/Start/2014/FullDefaultLayout" xmlns:start="http://schemas.microsoft.com/Start/2014/StartLayout" xmlns:taskbar="http://schemas.microsoft.com/Start/2014/TaskbarLayout" Version="1">
  <CustomTaskbarLayoutCollection PinListPlacement="Replace">
    <defaultlayout:TaskbarLayout>
      <taskbar:TaskbarPinList>
        <taskbar:DesktopApp DesktopApplicationID="Microsoft.Windows.Explorer" />
$chromeXml
      </taskbar:TaskbarPinList>
    </defaultlayout:TaskbarLayout>
  </CustomTaskbarLayoutCollection>
</LayoutModificationTemplate>
"@
        $shellDir = Join-Path $env:LOCALAPPDATA 'Microsoft\Windows\Shell'
        if (-not (Test-Path -LiteralPath $shellDir)) { New-Item -ItemType Directory -Path $shellDir -Force | Out-Null }
        [IO.File]::WriteAllText((Join-Path $shellDir 'LayoutModification.xml'), $xml, $utf8)
        # 清掉目前的釘選紀錄，讓檔案總管重新啟動時套用上面的版面配置
        Remove-Item -Path 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Taskband' -Recurse -Force -ErrorAction SilentlyContinue
        Get-ChildItem -LiteralPath $pinDir -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' } |
            Remove-Item -Force -ErrorAction SilentlyContinue
        Ok '工作列釘選重設為：檔案總管、Google Chrome（檔案總管重新啟動後生效）'
    } else {
        Ok '檔案總管、Google Chrome 已在工作列上'
    }
    Set-WidgetsOff
}

# ---------------- 關閉小工具（天氣、新聞） ----------------
# 新版 Windows 11 會擋下程式修改這個設定，被擋下時打開設定頁讓使用者自己關
function Test-RegZero([string]$path, [string]$name) {
    $v = (Get-ItemProperty -Path $path -Name $name -ErrorAction SilentlyContinue).$name
    return ($null -ne $v -and $v -eq 0)
}
function Set-RegZero([string]$path, [string]$name) {
    try {
        if (-not (Test-Path $path)) { New-Item -Path $path -Force -ErrorAction Stop | Out-Null }
        Set-ItemProperty -Path $path -Name $name -Value 0 -Type DWord -ErrorAction Stop
    } catch { }
    return (Test-RegZero $path $name)
}
function Set-WidgetsOff {
    $build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuildNumber
    if ($build -lt 22000) {
        # Windows 10 叫「新聞和興趣」
        if (Set-RegZero 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Windows Feeds' 'EnableFeeds') { Ok '新聞和興趣：已關閉（還看得到的話，重開機後就會消失）' }
        else { Warn '新聞和興趣沒有關閉成功，請在工作列空白處按右鍵 >「新聞和興趣」>「關閉」' }
        return
    }
    $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    $pol = 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh'
    if ((Test-RegZero $adv 'TaskbarDa') -or (Test-RegZero $pol 'AllowNewsAndInterests')) { Ok '小工具：本來就是關閉'; return }
    if (Set-RegZero $adv 'TaskbarDa') { Ok '小工具：已關閉'; return }
    if (Set-RegZero $pol 'AllowNewsAndInterests') { Ok '小工具：已關閉（檔案總管重新啟動後生效）'; return }

    for ($try = 1; $try -le 2; $try++) {
        Start-Process 'ms-settings:taskbar'
        Info '等待手動設定：關閉小工具'
        $yes = Ask -Title '關閉工作列的小工具' `
                   -Text "這台電腦的 Windows 不允許程式關閉小工具，需要你按一下：`n在開啟的「工作列」設定頁，把「小工具」關閉。" `
                   -Detail '關好之後按「已關閉，檢查」，工具會馬上確認。' -Yes '已關閉，檢查' -No '略過'
        if (-not $yes) { break }
        Start-Sleep -Seconds 1
        if (Test-RegZero $adv 'TaskbarDa') { break }
    }
    Get-Process -Name SystemSettings -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    if (Test-RegZero $adv 'TaskbarDa') { Ok '小工具：已關閉' } else { Warn '小工具還沒關閉，可到「設定 > 個人化 > 工作列」關閉' }
}

# ---------------- 工作列靠左 ----------------
function Set-TaskbarLeft {
    $build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuildNumber
    if ($build -lt 22000) { Ok 'Windows 10 的工作列本來就靠左，不需要設定'; return }
    $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    Set-Dword $adv 'TaskbarAl' 0     # 0 = 靠左，1 = 置中
    if ((Get-ItemProperty -Path $adv -Name TaskbarAl -ErrorAction SilentlyContinue).TaskbarAl -eq 0) {
        Ok '工作列圖示對齊：靠左（檔案總管重新啟動後生效）'
    } else {
        Fail '工作列對齊設定沒有寫入成功'
    }
}

# ---------------- 傳統右鍵選單 ----------------
# 等同：reg add HKCU\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32 /ve /f
function Set-ClassicContextMenu {
    $build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuildNumber
    if ($build -lt 22000) { Ok 'Windows 10 本來就是傳統右鍵選單，不需要設定'; return }
    $key = 'HKCU:\Software\Classes\CLSID\{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}\InprocServer32'
    New-Item -Path $key -Force | Out-Null
    Set-ItemProperty -Path $key -Name '(default)' -Value ''
    if (Test-Path $key) { Ok '右鍵選單改成傳統樣式（檔案總管重新啟動後生效）' }
    else { Fail '右鍵選單設定沒有寫入成功' }
}

# ---------------- 重新啟動檔案總管（清除或工作列設定後） ----------------
function Restart-ExplorerShell {
    if ($script:RanExplorerReset) { Reset-QuickAccess }   # 再確認一次快速存取恢復預設
    else { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue }
    Start-Sleep -Seconds 1
    Wait-Explorer
    Ok '檔案總管已重新啟動'
}

# ---------------- 整理桌面 ----------------
function Get-ExistingShortcut([string]$name, [string]$target) {
    $shell = New-Object -ComObject WScript.Shell
    foreach ($desk in @($PublicDesk, $UserDesk)) {
        if (-not (Test-Path $desk)) { continue }
        if (Test-Path -LiteralPath (Join-Path $desk "$name.lnk")) { return $true }
        foreach ($lnk in Get-ChildItem -LiteralPath $desk -Filter '*.lnk' -ErrorAction SilentlyContinue) {
            try { if ($shell.CreateShortcut($lnk.FullName).TargetPath -ieq $target) { return $true } } catch { }
        }
    }
    return $false
}

function New-DesktopShortcut([string]$name, [string]$target, [string]$desktop) {
    if (-not $target -or -not (Test-Path -LiteralPath $target)) { Info "$name 沒有安裝，略過捷徑"; return }
    if (Get-ExistingShortcut $name $target) { return }
    $shell = New-Object -ComObject WScript.Shell
    $lnk = $shell.CreateShortcut((Join-Path $desktop "$name.lnk"))
    $lnk.TargetPath       = $target
    $lnk.WorkingDirectory = Split-Path $target -Parent
    $lnk.IconLocation     = "$target,0"
    $lnk.Save()
    Ok "建立捷徑：$name"
}

function Set-Desktop {
    # 1. 建立需要的捷徑（PowerPoint、Outlook 不放桌面）
    New-DesktopShortcut 'Google Chrome' (Get-FirstExisting $Apps.chrome.Paths) $PublicDesk
    New-DesktopShortcut 'LINE'          (Get-FirstExisting $Apps.line.Paths) $UserDesk     # LINE 裝在使用者底下
    New-DesktopShortcut 'Word'          (Join-Path $OfficeRoot 'WINWORD.EXE') $PublicDesk
    New-DesktopShortcut 'Excel'         (Join-Path $OfficeRoot 'EXCEL.EXE') $PublicDesk
    New-DesktopShortcut 'Adobe Acrobat' (Get-FirstExisting $Apps.acrobat.Paths) $PublicDesk
    # TeamViewer QuickSupport 本身就放在公用桌面，不另外建捷徑
    New-DesktopShortcut 'Bandizip'      (Get-FirstExisting $Apps.bandizip.Paths) $PublicDesk

    # 2. Edge 更新時不要再自動在桌面建立捷徑
    try {
        $edgeKey = 'HKLM:\SOFTWARE\Policies\Microsoft\EdgeUpdate'
        if (-not (Test-Path $edgeKey)) { New-Item -Path $edgeKey -Force | Out-Null }
        Set-ItemProperty -Path $edgeKey -Name 'CreateDesktopShortcutDefault' -Value 0 -Type DWord
    } catch { }
    Set-Dword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes' 'ThemeChangesDesktopIcons' 1

    # 3. 不在清單裡的「捷徑」丟到資源回收筒；檔案、資料夾一律不動；指向這個工具的捷徑保留
    $keep = '^(chrome|linelauncher|line|winword|excel|acrobat|acrord32|bandizip|teamviewerqs.*)\.exe$'
    Add-Type -AssemblyName Microsoft.VisualBasic
    $wsh = New-Object -ComObject WScript.Shell
    $removed = @()
    foreach ($desk in @($PublicDesk, $UserDesk) | Select-Object -Unique) {
        foreach ($f in Get-ChildItem -LiteralPath $desk -File -Force -ErrorAction SilentlyContinue |
                       Where-Object { $_.Extension -in '.lnk', '.url' }) {
            $target = ''
            if ($f.Extension -eq '.lnk') { try { $target = $wsh.CreateShortcut($f.FullName).TargetPath } catch { } }
            if ($target) {
                if ([IO.Path]::GetFileName($target) -match $keep) { continue }
                if ($target.StartsWith($Root, [StringComparison]::OrdinalIgnoreCase)) { continue }   # 不刪到自己
                if ([IO.Path]::GetFileName($target) -like '*一鍵安裝與設定*') { continue }            # 指向啟動器的捷徑也保留
            }
            try {
                [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($f.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin')
                $removed += $f.BaseName
            } catch { Warn "無法移除捷徑：$($f.Name)" }
        }
    }
    if ($removed.Count -gt 0) { Ok ("其他捷徑已丟到資源回收筒：{0}" -f ($removed -join '、')) }

    # 4. 排列圖示：桌面操作要用一般使用者權限，透過暫時的排程工作執行一次，做完立刻刪除
    try {
        Info '排列桌面圖示中…'
        $arrange = Join-Path $Root 'tasks\arrange-desktop.ps1'
        $conhost = Join-Path $env:SystemRoot 'System32\conhost.exe'
        Invoke-AsUser $conhost "--headless `"powershell.exe`" -NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$arrange`"" -Wait -TimeoutSec 90
        $logFile = Join-Path $TempDir 'arrange-desktop.log'
        $last = if (Test-Path $logFile) { Get-Content $logFile -Encoding UTF8 -Tail 3 } else { @() }
        foreach ($l in $last) { if ($l -match '找不到|無法|注意') { Warn ($l -replace '^\S+ \S+ ', '') } }
        Ok '桌面已排列：資源回收筒、本機、控制台、Chrome、LINE、Word、Excel、Acrobat、TeamViewer、Bandizip'
    } catch {
        Fail "排列桌面圖示失敗：$($_.Exception.Message)"
    }
}
