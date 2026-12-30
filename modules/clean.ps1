<#
  ③ 清除與重設（從一鍵清除.bat 移植，清除內容與方式不變）
  差異：
  - 原本的 Read-Host 確認改成主視窗的對話框（在按「開始執行」時確認）
  - 這個工具是管理員權限，重新啟動檔案總管改成讓 Windows 自己重開（必要時用一般使用者權限啟動）
#>

Remove-TypeData System.Array -ErrorAction SilentlyContinue   # 避免 PS 5.1 陣列轉 JSON 格式錯誤

$Exp    = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer'
$Recent = Join-Path $env:APPDATA 'Microsoft\Windows\Recent'
$QaFile = Join-Path $Recent 'AutomaticDestinations\f01b4d95cf55d32a.automaticDestinations-ms'
$Browsers = @(
    @{ Name = 'Chrome'; UserData = (Join-Path $env:LOCALAPPDATA 'Google\Chrome\User Data') },
    @{ Name = 'Edge';   UserData = (Join-Path $env:LOCALAPPDATA 'Microsoft\Edge\User Data') }
)

# ---------------- 搜尋紀錄 ----------------
function Clear-SearchHistory {
    # 「搜尋歷程記錄」功能維持開啟，只清除已存的紀錄
    Set-Dword 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsDeviceSearchHistoryEnabled' 1

    # 清除已存的紀錄：舊版存在 DeviceSearchCache，新版 Win11 存在搜尋介面的內建網頁資料（EBWebView）
    $targets = @()
    foreach ($pkg in 'MicrosoftWindows.Client.CBS_cw5n1h2txyewy', 'Microsoft.Windows.Search_cw5n1h2txyewy') {
        $ls = Join-Path $env:LOCALAPPDATA "Packages\$pkg\LocalState"
        $targets += Join-Path $ls 'DeviceSearchCache'
        foreach ($sub in 'Local Storage', 'Session Storage', 'IndexedDB', 'History', 'History-journal',
                         'Cache', 'Code Cache', 'Service Worker', 'WebStorage') {
            $targets += Join-Path $ls "EBWebView\Default\$sub"
        }
    }
    # 搜尋程式被關閉後會自動重開，所以關閉後立刻刪除，最多重試 3 次
    $left = @($targets | Where-Object { Test-Path -LiteralPath $_ })
    for ($i = 0; $i -lt 3 -and $left.Count -gt 0; $i++) {
        Stop-Process -Name SearchHost, SearchApp -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 300
        $left = Remove-Paths $left
    }
    if ($left.Count -gt 0) { Warn "部分搜尋紀錄被占用，未能清除（$($left.Count) 項）" }
    else { Ok '搜尋歷程記錄已清除' }
}

# ---------------- 開始功能表 ----------------
# 公司版的開始功能表釘選：Office 全套 + Windows 常用工具（兩排）
$StartPins = @(
    @{ desktopAppLink = '%ALLUSERSPROFILE%\Microsoft\Windows\Start Menu\Programs\Microsoft Edge.lnk' },
    @{ desktopAppId   = 'Microsoft.Office.WINWORD.EXE.15' },
    @{ desktopAppId   = 'Microsoft.Office.EXCEL.EXE.15' },
    @{ desktopAppId   = 'Microsoft.Office.POWERPNT.EXE.15' },
    @{ desktopAppId   = 'Microsoft.Office.OUTLOOK.EXE.15' },
    @{ desktopAppId   = 'Microsoft.Windows.Explorer' },
    @{ packagedAppId  = 'windows.immersivecontrolpanel_cw5n1h2txyewy!microsoft.windows.immersivecontrolpanel' },
    @{ packagedAppId  = 'Microsoft.WindowsStore_8wekyb3d8bbwe!App' },
    @{ packagedAppId  = 'Microsoft.Windows.Photos_8wekyb3d8bbwe!App' },
    @{ packagedAppId  = 'Microsoft.WindowsCalculator_8wekyb3d8bbwe!App' },
    @{ packagedAppId  = 'Microsoft.WindowsAlarms_8wekyb3d8bbwe!App' },
    @{ packagedAppId  = 'Microsoft.WindowsNotepad_8wekyb3d8bbwe!App' },
    @{ packagedAppId  = 'Microsoft.Paint_8wekyb3d8bbwe!App' },
    @{ packagedAppId  = 'Microsoft.ScreenSketch_8wekyb3d8bbwe!App' }
)

function Reset-StartMenu {
    # 「顯示最近新增的應用程式」、「顯示提示與建議」維持原本設定，不動

    # 「在開始顯示建議的檔案、最近使用的檔案、捷徑清單」：關閉再開啟，清空目前顯示的建議檔案
    $adv = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
    Set-Dword $adv 'Start_TrackDocs' 0
    Stop-Process -Name StartMenuExperienceHost -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    Set-Dword $adv 'Start_TrackDocs' 1
    Ok '已清空「開始」的建議檔案（設定維持開啟）'

    # 釘選改成公司版（Windows 11 24H2 以上，用微軟的「開始功能表釘選」原則，只套用一次，之後可以自己調整）
    $build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuildNumber
    if ($build -ge 26100) {
        New-Item -ItemType Directory -Path $DataDir -Force | Out-Null
        $json = Join-Path $DataDir 'start-pins.json'
        $obj = [ordered]@{ applyOnce = $true; pinnedList = @($StartPins) }
        [IO.File]::WriteAllText($json, ($obj | ConvertTo-Json -Depth 5 -Compress), $utf8)
        $pol = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\Explorer'
        if (-not (Test-Path $pol)) { New-Item -Path $pol -Force | Out-Null }
        Set-ItemProperty -Path $pol -Name 'ConfigureStartPins' -Value 1 -Type DWord
        New-ItemProperty -Path $pol -Name 'ConfigureStartPinsJSON' -Value $json -PropertyType ExpandString -Force | Out-Null
        Info '釘選：Edge、Word、Excel、PowerPoint、Outlook、檔案總管、設定、Microsoft Store、相片、小算盤、時鐘、記事本、小畫家、剪取工具'
    } else {
        Info '這台 Windows 版本不支援自訂釘選，改恢復成 Windows 預設釘選'
    }

    # 刪除釘選紀錄檔，「開始」重新啟動時會重建釘選（有上面的設定就用公司版，沒有就用 Windows 預設）
    $startDir = Join-Path $env:LOCALAPPDATA 'Packages\Microsoft.Windows.StartMenuExperienceHost_cw5n1h2txyewy\LocalState'
    $files = @('start.bin', 'start2.bin', 'start3.bin') | ForEach-Object { Join-Path $startDir $_ }
    for ($i = 0; $i -lt 3; $i++) {
        Stop-Process -Name StartMenuExperienceHost -Force -ErrorAction SilentlyContinue   # 關閉後會自動重開，所以要立刻刪除
        Start-Sleep -Milliseconds 300
        foreach ($sf in $files) { Remove-Item -LiteralPath $sf -Force -ErrorAction SilentlyContinue }
        if (-not ($files | Where-Object { Test-Path -LiteralPath $_ })) { break }
    }
    if ($files | Where-Object { Test-Path -LiteralPath $_ }) { Warn '「開始」釘選紀錄檔被占用，未能重設釘選' }
    elseif ($build -ge 26100) { Ok '「開始」釘選已重設為公司版（如果沒有馬上變，登出再登入一次就會套用）' }
    else { Ok '「開始」已釘選已恢復成預設' }
}

# ---------------- 檔案總管、快速存取 ----------------
# 快速存取（左側「常用」）重設為 Windows 預設：刪除 f01b4d95cf55d32a 紀錄檔後，檔案總管重新啟動會自動恢復
# 桌面、下載、文件、圖片、音樂、影片 六個預設釘選。
# 關閉檔案總管後「立刻」刪除（Windows 會在一兩秒內自動重開檔案總管），避免舊紀錄被寫回去。
function Reset-QuickAccess {
    for ($i = 0; $i -lt 3; $i++) {
        Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
        Start-Sleep -Milliseconds 300
        Remove-Item -LiteralPath $QaFile -Force -ErrorAction SilentlyContinue
        if (-not (Test-Path -LiteralPath $QaFile)) { return }
    }
}

function Reset-ExplorerHistory {
    Remove-ItemProperty -Path "$Exp\Advanced" -Name LaunchTo -ErrorAction SilentlyContinue        # 開啟檔案總管以：首頁
    Remove-ItemProperty -Path $Exp -Name ShellState, IconUnderline -ErrorAction SilentlyContinue   # 同一視窗開啟、按兩下開啟
    Set-Dword $Exp 'ShowRecent' 1                    # 顯示最近使用的檔案
    Set-Dword $Exp 'ShowFrequent' 1                  # 顯示常用資料夾
    Set-Dword $Exp 'ShowCloudFilesInQuickAccess' 1   # 顯示來自 Office.com 的檔案
    Ok '資料夾選項已還原預設值'

    Get-ChildItem -LiteralPath $Recent -File -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -ne 'desktop.ini' } | Remove-Item -Force -ErrorAction SilentlyContinue

    Reset-QuickAccess
    Get-ChildItem -LiteralPath (Join-Path $Recent 'AutomaticDestinations') -Force -ErrorAction SilentlyContinue |
        Remove-Item -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath (Join-Path $Recent 'CustomDestinations') -Force -ErrorAction SilentlyContinue |
        Remove-Item -Force -ErrorAction SilentlyContinue
    if (Test-Path -LiteralPath $QaFile) { Warn '快速存取紀錄檔被占用，未能重設釘選' }
    else { Ok '快速存取已重設為預設釘選' }

    Wait-Explorer
    foreach ($k in 'RecentDocs', 'TypedPaths', 'WordWheelQuery', 'RunMRU') {
        Remove-Item -Path "$Exp\$k" -Recurse -Force -ErrorAction SilentlyContinue
    }
    Ok '已清除最近使用的檔案與檔案總管歷程記錄'
}

# ---------------- 網路位置、網路磁碟機 ----------------
function Clear-NetworkDrives {
    # 刪除「本機」底下的網路位置（例如 共用資料夾 (\\伺服器)）
    $netShortcuts = Join-Path $env:APPDATA 'Microsoft\Windows\Network Shortcuts'
    $nets = @(Get-ChildItem -LiteralPath $netShortcuts -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' })
    foreach ($n in $nets) {
        Remove-Item -LiteralPath $n.FullName -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $n.FullName) { Warn "無法刪除網路位置：$($n.Name)" } else { Ok "已刪除網路位置：$($n.Name)" }
    }
    if ($nets.Count -eq 0) { Ok '沒有網路位置需要刪除' }

    # 中斷所有網路磁碟機（有磁碟機代號的，例如 Z:），連同「登入時重新連線」的設定一起移除
    # 注意：管理員權限下 net use 看不到一般權限連線的磁碟機，所以用一般使用者權限再執行一次
    $drives  = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=4' -ErrorAction SilentlyContinue)
    $persist = @(Get-ChildItem -Path 'HKCU:\Network' -ErrorAction SilentlyContinue)
    cmd /c 'net use * /delete /y' 2>&1 | Out-Null
    Invoke-AsUser 'cmd.exe' '/c net use * /delete /y' -Wait -TimeoutSec 30 -Hidden
    Get-ChildItem -Path 'HKCU:\Network' -ErrorAction SilentlyContinue | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
    $names = @($drives | ForEach-Object { $_.DeviceID }) + @($persist | ForEach-Object { $_.PSChildName + ':' }) | Sort-Object -Unique
    if ($names.Count -gt 0) { Ok "已中斷網路磁碟機：$($names -join ', ')" } else { Ok '沒有網路磁碟機需要中斷' }
}

# ---------------- 瀏覽器 ----------------
function Get-SiteSettingCount($pref) {
    if (-not $pref) { return -1 }
    $n = 0
    foreach ($path in @('profile', 'content_settings', 'exceptions'), @('partition', 'per_host_zoom_levels')) {
        $node = Get-JsonNode $pref $path
        if ($node -is [Collections.IDictionary]) {
            foreach ($v in @($node.Values)) { if ($v -is [Collections.IDictionary]) { $n += $v.Count } }
        }
    }
    return $n
}

# 設定檔裡跟登入帳號有關的欄位（Preferences / Secure Preferences）
$AccountPrefKeys = 'account_info', 'account_tracker_service_last_update', 'account_values', 'gaia_cookie',
                   'google', 'signin', 'sync', 'sync_profile_info', 'total_passwords_available_for_account'
# 設定檔資料夾裡跟登入帳號有關的檔案。
# Web Data 存登入憑證；Cookie 不刪的話，瀏覽器會用網頁的登入狀態把帳號加回來
$AccountFiles = 'Accounts', 'Sync Data', 'Account Web Data', 'Account Web Data-journal',
                'AccountBookmarks', 'AccountBookmarks.bak', 'EncryptedAccountBookmarks2', 'EncryptedAccountBookmarks2.bak',
                'Login Data For Account', 'Login Data For Account-journal',
                'Google Profile Picture.png', 'Edge Profile Picture.png',
                'Web Data', 'Web Data-journal', 'Cookies', 'Cookies-journal', 'Network\Cookies', 'Network\Cookies-journal'

# 設定檔目前登入幾個帳號；讀不到設定檔回傳 -1
function Get-BrowserAccountCount([string]$userData) {
    $prefPath = Join-Path $userData 'Default\Preferences'
    if (-not (Test-Path -LiteralPath $prefPath)) { return 0 }
    $pref = Read-Json $prefPath
    if (-not $pref) { return -1 }
    $list = Get-JsonNode $pref 'account_info'
    $n = if ($list) { @($list).Count } else { 0 }
    $state = Read-Json (Join-Path $userData 'Local State')
    if (Get-JsonNode $state @('profile', 'info_cache', 'Default', 'gaia_id')) { $n = [Math]::Max([int]$n, 1) }
    return $n
}

# 登出預設設定檔裡的帳號（書籤、存在這台電腦的密碼、擴充功能保留）
function Clear-BrowserAccount([string]$name, [string]$userData) {
    $p = Join-Path $userData 'Default'
    if (-not (Test-Path -LiteralPath $p)) { return }
    $before = Get-BrowserAccountCount $userData

    $left = Remove-Paths @($AccountFiles | ForEach-Object { Join-Path $p $_ })
    if ($left.Count -gt 0) { Stop-Browsers; $left = Remove-Paths $left }
    foreach ($l in $left) { Warn "$name 帳號資料無法刪除（檔案被占用）：$l" }

    foreach ($file in 'Preferences', 'Secure Preferences') {
        $path = Join-Path $p $file
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $pref = Read-Json $path
        if (-not $pref) { Fail "$name 的 $file 無法讀取，帳號沒有登出"; continue }
        $changed = $false
        foreach ($k in $AccountPrefKeys) { if ($pref.Remove($k)) { $changed = $true } }
        if ($changed) { Write-Json $path $pref }
    }

    $after = Get-BrowserAccountCount $userData
    if ($after -ne 0)                          { Fail "$name 的帳號沒有完全登出，瀏覽器可能被重新開啟" }
    elseif ($left.Count -gt 0)                 { Warn "$name 帳號已登出，但有檔案沒刪掉" }
    elseif ($before -gt 0)                     { Ok "$name 已登出帳號（$before 個）" }
    else                                       { Ok "$name 沒有登入中的帳號" }
}

# 只保留預設設定檔，並登出裡面的帳號
function Clear-BrowserProfiles {
    foreach ($b in $Browsers) {
        $name = $b.Name; $userData = $b.UserData
        if (-not (Test-Path -LiteralPath $userData)) { Info "找不到 $name，略過"; continue }
        Stop-Browsers
        $lsPath = Join-Path $userData 'Local State'
        $state = Read-Json $lsPath
        $prof = Get-JsonNode $state 'profile'
        if (-not ($prof -is [Collections.IDictionary])) { Fail "$name 的 Local State 無法讀取，設定檔沒有清除"; continue }

        # 其他設定檔：清單裡有列的，加上資料夾名稱是 Profile 數字的
        $cache = Get-JsonNode $prof 'info_cache'
        $listed = @()
        if ($cache -is [Collections.IDictionary]) {
            $listed = @($cache.Keys | Where-Object { $_ -ne 'Default' })
            foreach ($k in $listed) { [void]$cache.Remove($k) }

            # 預設設定檔在清單上的帳號名稱、信箱、頭像
            $me = Get-JsonNode $cache 'Default'
            if ($me -is [Collections.IDictionary]) {
                foreach ($k in @($me.Keys | Where-Object { $_ -match '^(gaia_|edge_account_|last_downloaded_gaia_)' -or $_ -in 'user_name', 'hosted_domain', 'enterprise_label', 'managed_user_id' })) {
                    [void]$me.Remove($k)
                }
                $me['is_consented_primary_account'] = $false
                if ($name -eq 'Chrome') {
                    $me['name'] = '您的 Chrome'
                    $me['is_using_default_name'] = $true
                    $me['is_using_default_avatar'] = $true
                }
            }
        }
        $prof['last_used'] = 'Default'
        $prof['last_active_profiles'] = @('Default')
        if ($prof.ContainsKey('profiles_order')) { $prof['profiles_order'] = @('Default') }
        [void]$state.Remove('signin')
        Write-Json $lsPath $state

        $folders = @(Get-ChildItem -LiteralPath $userData -Directory | Where-Object { $_.Name -match '^Profile \d+$' -or $listed -contains $_.Name })
        foreach ($pf in $folders) {
            Remove-Item -LiteralPath $pf.FullName -Recurse -Force -ErrorAction SilentlyContinue
            if (Test-Path -LiteralPath $pf.FullName) { Warn "$name 設定檔無法完全刪除：$($pf.Name)" }
            else { Ok "$name 已刪除設定檔：$($pf.Name)" }
        }
        if ($folders.Count -eq 0) { Ok "$name 只有預設設定檔，不需刪除" }

        Clear-BrowserAccount $name $userData
    }
}
# 清除預設設定檔的瀏覽資料（不動密碼、書籤、擴充功能）
function Clear-BrowserData {
    Stop-Browsers
    $items = @(
        # 瀏覽記錄 + 下載記錄
        'History', 'History-journal', 'Visited Links', 'Top Sites', 'Top Sites-journal',
        'Shortcuts', 'Shortcuts-journal', 'Network Action Predictor', 'Network Action Predictor-journal',
        'Favicons', 'Favicons-journal', 'Sessions',
        # Cookie 和其他網站資料
        'Cookies', 'Cookies-journal', 'Network\Cookies', 'Network\Cookies-journal',
        'Network\Network Persistent State', 'Network\Reporting and NEL', 'Network\Reporting and NEL-journal',
        'Local Storage', 'Session Storage', 'IndexedDB', 'Service Worker', 'databases',
        'File System', 'Storage', 'WebStorage', 'Shared Dictionary', 'Shared Storage', 'Shared Storage-wal',
        'blob_storage', 'Platform Notifications', 'DIPS', 'DIPS-wal', 'DIPS-journal',
        'MediaDeviceSalts', 'MediaDeviceSalts-journal', 'Site Characteristics Database',
        'Network\Trust Tokens', 'Network\Trust Tokens-journal', 'Network\Sdch Dictionaries',
        'Network\Device Bound Sessions', 'Network\Device Bound Sessions-journal',
        # 快取圖片和檔案
        'Cache', 'Code Cache', 'GPUCache', 'DawnCache', 'DawnGraphiteCache', 'DawnWebGPUCache',
        # 自動填入表單資料
        'Web Data', 'Web Data-journal'
    )
    foreach ($b in $Browsers) {
        $name = $b.Name; $userData = $b.UserData
        if (-not (Test-Path -LiteralPath $userData)) { Info "找不到 $name，略過"; continue }
        Stop-Browsers   # 每個瀏覽器處理前都再確認一次已關閉（Edge 會在背景自己重開）
        $p = Join-Path $userData 'Default'
        if (-not (Test-Path -LiteralPath $p)) { Warn "$name 沒有預設設定檔，略過清除"; continue }

        $targets = @($items | ForEach-Object { Join-Path $p $_ })
        # 整個瀏覽器共用的圖形快取
        $targets += @('GrShaderCache', 'ShaderCache', 'GraphiteDawnCache', 'GPUPersistentCache') | ForEach-Object { Join-Path $userData $_ }
        $left = Remove-Paths $targets
        if ($left.Count -gt 0) {
            Stop-Browsers   # 有檔案被占用：再關一次瀏覽器後重試
            $left = Remove-Paths $left
        }
        foreach ($l in $left) { Warn "$name 無法刪除（檔案被占用）：$l" }

        $cookieLeft = (Test-Path -LiteralPath (Join-Path $p 'Network\Cookies')) -or (Test-Path -LiteralPath (Join-Path $p 'Cookies'))
        $cacheLeft  = Test-Path -LiteralPath (Join-Path $p 'Cache')
        if ($cookieLeft) { Warn "$name 的 Cookie 沒有刪除成功" } else { Ok "$name Cookie 和其他網站資料已刪除" }
        if ($cacheLeft)  { Warn "$name 的快取沒有刪除成功" }    else { Ok "$name 快取圖片和檔案已刪除" }

        # 網站設定（權限、例外清單、縮放比例）
        $prefPath = Join-Path $p 'Preferences'
        if (Test-Path -LiteralPath $prefPath) {
            Stop-Browsers   # 寫入前再確認瀏覽器沒有被重新開啟，否則它關閉時會把舊設定寫回去
            $pref = Read-Json $prefPath
            if ($pref) {
                $before = Get-SiteSettingCount $pref
                $ex = Get-JsonNode $pref @('profile', 'content_settings', 'exceptions')
                if ($ex -is [Collections.IDictionary]) { foreach ($k in @($ex.Keys)) { $ex[$k] = @{} } }
                $part = Get-JsonNode $pref 'partition'
                if ($part -is [Collections.IDictionary] -and $part.ContainsKey('per_host_zoom_levels')) { $part['per_host_zoom_levels'] = @{} }
                Write-Json $prefPath $pref
                Start-Sleep -Seconds 2
                $after = Get-SiteSettingCount (Read-Json $prefPath)
                if ($after -eq 0) { Ok "$name 網站設定已清除（$before 筆）" }
                else { Warn "$name 網站設定仍剩 $after 筆，瀏覽器可能被重新開啟並寫回舊設定" }
            } else {
                Warn "$name 的 Preferences 無法讀取，網站設定未清除"
            }
        }
    }
}

# ---------------- 下載資料夾、資源回收筒 ----------------
function Move-DownloadsToRecycle {
    Add-Type -AssemblyName Microsoft.VisualBasic
    $dl = (New-Object -ComObject Shell.Application).NameSpace('shell:Downloads').Self.Path
    if (-not ($dl -and (Test-Path -LiteralPath $dl))) { Warn '找不到下載資料夾'; return }
    $n = 0
    foreach ($item in Get-ChildItem -LiteralPath $dl -Force | Where-Object { $_.Name -ne 'desktop.ini' }) {
        try {
            if ($item.PSIsContainer) {
                [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($item.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin')
            } else {
                [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($item.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin')
            }
            $n++
        } catch { Warn "無法移動：$($item.Name)" }
    }
    Ok "已移動 $n 個項目到資源回收筒"
}

# 檔案（或資料夾裡的檔案）是不是正在被其他程式使用。
# 要先檢查：直接刪除使用中的檔案，Windows 會跳出對話框卡住整個流程
function Get-LockedFile($item) {
    $files = if ($item.PSIsContainer) { Get-ChildItem -LiteralPath $item.FullName -Recurse -File -Force -ErrorAction SilentlyContinue } else { $item }
    foreach ($x in $files) {
        try { ([IO.File]::Open($x.FullName, 'Open', 'Read', 'None')).Close() }
        catch [System.UnauthorizedAccessException] { }
        catch [System.IO.IOException] { return $x.Name }
        catch { if ($_.Exception.InnerException -is [System.IO.IOException]) { return $x.Name } }
    }
    return $null
}

# 桌面上別人留下的檔案和資料夾（捷徑和程式不動，見 common.ps1 的 Get-DesktopFiles）
function Move-DesktopFilesToRecycle {
    Add-Type -AssemblyName Microsoft.VisualBasic
    $r = Get-DesktopFiles
    if ($r.Blocked) { Warn "桌面檔案沒有清除：$($r.Blocked)，請手動處理"; return }
    if ($r.Items.Count -eq 0) { Ok '桌面沒有需要清除的檔案'; return }
    $n = 0
    foreach ($item in $r.Items) {
        $busy = Get-LockedFile $item
        if ($busy) { Warn "$($item.Name) 正在使用中，沒有清除。請關閉開啟它的程式後，再執行一次「桌面檔案」"; continue }
        try {
            if ($item.PSIsContainer) {
                [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteDirectory($item.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin')
            } else {
                [Microsoft.VisualBasic.FileIO.FileSystem]::DeleteFile($item.FullName, 'OnlyErrorDialogs', 'SendToRecycleBin')
            }
            $n++; Info "  $($item.Name)"
        } catch { Warn "無法移動：$($item.Name)" }
    }
    Ok "已把桌面上 $n 個檔案和資料夾移到資源回收筒"
}

function Clear-RecycleBinAll {
    Clear-RecycleBin -Force -ErrorAction SilentlyContinue
    Ok '資源回收筒已清空'
}
