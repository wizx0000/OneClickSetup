<#
  軟體更新：用 winget 找出這台電腦有新版的軟體，並更新選取的項目
#>

# 預設開啟更新的常用軟體；其他（開發工具、系統元件、不認得的）列出來但預設關閉
$UpdateDefaultOn = '^(Google\.Chrome|Microsoft\.Edge|Mozilla\.Firefox|Adobe\.Acrobat|Bandisoft\.|RARLab\.|7zip\.|' +
                   'TeamViewer\.|AnyDesk|Microsoft\.Teams|Microsoft\.OneDrive|Microsoft\.Outlook|Zoom\.|LINE\.|XPFCC4CD725961|' +
                   'VideoLAN\.VLC|Notepad\+\+)'
# 不列出來：Office 2019 是大量授權版，用 winget 更新會換成別的版本；它有自己的更新機制
# 舊版 Teams（Classic）已經停產，下載點也關閉了，更新一定失敗
$UpdateSkip = '^Microsoft\.Office$|^Microsoft\.Office\.|^Microsoft\.OfficeDeploymentTool|^Microsoft\.Teams\.Classic$'

# 把 winget upgrade 的文字表格轉成清單。
# 名稱可能有空白和中文，所以從右邊往左認：來源、可用版本、目前版本、識別碼
function ConvertFrom-WingetTable([string[]]$lines) {
    $seen = @{}
    foreach ($raw in $lines) {
        $l = ("$raw" -replace '[\x00-\x1F]', ' ').Trim()
        if ($l -notmatch '^(?<name>.+?)\s+(?<id>\S+)\s+(?<ver>(?:[<>]\s)?\S+)\s+(?<new>\S+)\s+(?<src>winget|msstore)$') { continue }
        $m = $Matches
        if ($m.id -notmatch '^[^\s.]+(\.[^\s.]+)+$|^[A-Z0-9]{12,14}$') { continue }
        if ($m.id -match $UpdateSkip -or $seen[$m.id]) { continue }
        $seen[$m.id] = $true
        @{ Id = $m.id; Name = $m.name.Trim(); Version = $m.ver; New = $m.new; Source = $m.src
           On = [bool]($m.id -match $UpdateDefaultOn) }
    }
}

# 回傳 @{ Error = 訊息或 $null; Items = 清單 }
function Get-AppUpdates {
    if (-not (Test-InstallReady -NeedWinget)) { return @{ Error = '沒有網路，或 winget 無法使用。'; Items = @() } }
    $global:LASTEXITCODE = 0
    $out = @(& winget upgrade --accept-source-agreements --disable-interactivity 2>&1 | ForEach-Object { "$_" })
    $code = $LASTEXITCODE
    $items = @(ConvertFrom-WingetTable $out | Sort-Object { -not $_.On }, { $_.Name })
    # 0x8A15002B：沒有可用的更新
    if ($items.Count -eq 0 -and $code -ne 0 -and $code -ne -1978335189) {
        return @{ Error = ('winget 檢查失敗（代碼 0x{0:X8}）。' -f $code); Items = @() }
    }
    return @{ Error = $null; Items = $items }
}

$script:UpdatedIds = @()
function Update-App($u) {
    if (-not (Test-InstallReady -NeedWinget)) { return }
    Info "$($u.Version) → $($u.New)"
    $code = Invoke-Winget @('upgrade', '--id', $u.Id, '-e', '--source', $u.Source, '--silent',
                            '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
    switch ('0x{0:X8}' -f $code) {
        '0x00000000' { Ok "$($u.Name) 更新完成"; $script:UpdatedIds += $u.Id; return }
        # 掃描時有新版，但新版的安裝方式跟電腦上裝的不同，winget 不會套用
        '0x8A15002B' { Warn "$($u.Name) 沒有更新：有新版 $($u.New)，但跟目前安裝的版本類型不同，請到官方網站下載安裝"; return }
        '0x8A150109' { Warn "$($u.Name) 已更新，要重新開機才會完成"; $script:NeedReboot = $true; return }
        '0x8A150101' { Fail "$($u.Name) 正在使用中，請關閉後再更新"; return }
        '0x8A150103' { Fail "$($u.Name) 的檔案正在使用中，請關閉後再更新"; return }
        '0x8A150102' { Fail '有其他安裝程式正在執行，請稍後再試'; return }
    }

    # winget 更新失敗，而且有官方下載網址（Chrome、Bandizip）就改用官方安裝檔
    $app = $Apps.Values | Where-Object { $_.Id -eq $u.Id -and $_.FallbackUrl } | Select-Object -First 1
    if ($app) {
        Warn ("winget 更新失敗（代碼 0x{0:X8}），改從官方網站下載最新版" -f $code)
        try {
            $exit = Invoke-AppFallback $app
            if ($exit -in 0, 3010) { Ok "$($u.Name) 更新完成"; $script:UpdatedIds += $u.Id }
            else { Fail "$($u.Name) 官方安裝檔結束代碼 $exit" }
        } catch { Fail "$($u.Name) 官方網站下載失敗：$($_.Exception.Message)" }
        return
    }
    Fail ("$($u.Name) 更新失敗（winget 代碼 0x{0:X8}）" -f $code)
}

# 全部更新完再掃描一次，確認真的換成新版
function Confirm-Updates {
    if ($script:UpdatedIds.Count -eq 0) { Info '沒有更新成功的項目需要確認'; return }
    $r = Get-AppUpdates
    if ($r.Error) { Warn "無法確認結果：$($r.Error)"; return }
    $still = @($r.Items | Where-Object { $script:UpdatedIds -contains $_.Id })
    foreach ($s in $still) { Warn "$($s.Name) 仍顯示舊版 $($s.Version)，重新開機或重開該軟體後再檢查一次" }
    if ($still.Count -eq 0) { Ok "已確認 $($script:UpdatedIds.Count) 個軟體都是最新版" }
}
