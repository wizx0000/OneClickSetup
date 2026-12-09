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
    $ex = $pref.profile.content_settings.exceptions
    if ($ex) { foreach ($k in $ex.PSObject.Properties) { $n += @($k.Value.PSObject.Properties).Count } }
    $z = $pref.partition.per_host_zoom_levels
    if ($z) { foreach ($k in $z.PSObject.Properties) { $n += @($k.Value.PSObject.Properties).Count } }
    return $n
}

# 只保留預設設定檔
function Clear-BrowserProfiles {
    Stop-Browsers
    foreach ($b in $Browsers) {
        $name = $b.Name; $userData = $b.UserData
        if (-not (Test-Path -LiteralPath $userData)) { Info "找不到 $name，略過"; continue }
        Stop-Browsers
        $lsPath = Join-Path $userData 'Local State'
        $state = Read-Json $lsPath
        if (-not ($state -and $state.profile)) { Warn "$name 的 Local State 無法讀取，略過刪除其他設定檔"; continue }
        $cache = $state.profile.info_cache
        if ($cache) {
            foreach ($k in @($cache.PSObject.Properties.Name)) {
                if ($k -ne 'Default') { $cache.PSObject.Properties.Remove($k) }
            }
        }
        $state.profile | Add-Member -NotePropertyName last_used -NotePropertyValue 'Default' -Force
        $state.profile | Add-Member -NotePropertyName last_active_profiles -NotePropertyValue @('Default') -Force
        if ($state.profile.PSObject.Properties['profiles_order']) { $state.profile.profiles_order = @('Default') }
        Write-Json $lsPath $state
        $profiles = @(Get-ChildItem -LiteralPath $userData -Directory | Where-Object { $_.Name -match '^Profile \d+$' })
        foreach ($pf in $profiles) {
            Remove-Item -LiteralPath $pf.FullName -Recurse -Force -ErrorAction SilentlyContinue
            if (Test-Path -LiteralPath $pf.FullName) { Warn "$name 設定檔無法完全刪除：$($pf.Name)" }
            else { Ok "$name 已刪除設定檔：$($pf.Name)" }
        }
        if ($profiles.Count -eq 0) { Ok "$name 只有預設設定檔，不需刪除" }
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
                $ex = $pref.profile.content_settings.exceptions
                if ($ex) { foreach ($k in @($ex.PSObject.Properties.Name)) { $ex.$k = New-Object PSObject } }
                if ($pref.partition -and $pref.partition.per_host_zoom_levels) {
                    $pref.partition.per_host_zoom_levels = New-Object PSObject
                }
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

function Clear-RecycleBinAll {
    Clear-RecycleBin -Force -ErrorAction SilentlyContinue
    Ok '資源回收筒已清空'
}
