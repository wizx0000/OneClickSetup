<# : batch
@echo off
set "OCS_LAUNCHER=%~f0"
start "" powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "iex ((Get-Content -LiteralPath $env:OCS_LAUNCHER -Encoding UTF8) -join [char]10)"
exit /b
#>
# ============================================================
#  一鍵安裝與設定：啟動器
#  每次執行都從 GitHub 下載「最新正式版」→ 開啟主視窗 → 關閉後整個刪除
#  這個檔案放在桌面或隨身碟即可，以後更新功能不用再複製。
#
#  注意：這個檔案存成 UTF-8（無 BOM）+ CRLF。最上面的批次檔部分只有英文，
#        所以不會有中文亂碼、一閃就關的問題；下面是 PowerShell 程式。
# ============================================================

# ---- 設定：GitHub 儲存庫（帳號/名稱）----
$Repo = 'wizx0000/OneClickSetup'

Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Title = '一鍵安裝與設定'

function Show-Error([string]$msg) {
    [void][System.Windows.Forms.MessageBox]::Show($msg, $Title, 'OK', 'Error')
}

# ---------------- 1. 系統管理員權限（一開始就要，才能一路等到關閉再刪檔） ----------------
$id = [Security.Principal.WindowsIdentity]::GetCurrent()
$isAdmin = (New-Object Security.Principal.WindowsPrincipal $id).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    # 把這段程式另存成暫存的 .ps1，用系統管理員權限執行（執行完會自己刪掉）
    $tmp = Join-Path $env:TEMP ('OneClickSetup-Launcher-{0}.ps1' -f [guid]::NewGuid().ToString('N'))
    $body = [IO.File]::ReadAllText($env:OCS_LAUNCHER, [Text.Encoding]::UTF8)
    [IO.File]::WriteAllText($tmp, $body, (New-Object Text.UTF8Encoding $true))
    try {
        Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden `
            -ArgumentList "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$tmp`""
    } catch {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        Show-Error '需要系統管理員權限才能執行，請在跳出的視窗按「是」。'
    }
    return
}

# ---------------- 2. 下載中視窗 ----------------
$splash = New-Object System.Windows.Forms.Form
$splash.Text = $Title
$splash.FormBorderStyle = 'FixedDialog'
$splash.ControlBox = $false
$splash.StartPosition = 'CenterScreen'
$splash.ClientSize = New-Object System.Drawing.Size(380, 110)
$splash.BackColor = [System.Drawing.Color]::White
$splash.TopMost = $true
$lbl = New-Object System.Windows.Forms.Label
$lbl.Font = New-Object System.Drawing.Font('Microsoft JhengHei UI', 11)
$lbl.AutoSize = $false
$lbl.TextAlign = 'MiddleCenter'
$lbl.SetBounds(10, 15, 360, 40)
$lbl.Text = '正在檢查最新版…'
$bar = New-Object System.Windows.Forms.ProgressBar
$bar.Style = 'Marquee'
$bar.SetBounds(40, 65, 300, 14)
$splash.Controls.AddRange(@($lbl, $bar))
$splash.Show()
[System.Windows.Forms.Application]::DoEvents()
function Set-Status([string]$t) { $lbl.Text = $t; [System.Windows.Forms.Application]::DoEvents() }

$work = Join-Path $env:TEMP ('OneClickSetup-App-{0}' -f [guid]::NewGuid().ToString('N'))
try {
    # ---------------- 3. 找出最新正式版（不用 GitHub API，避免次數限制） ----------------
    try {
        $req = [Net.HttpWebRequest]::Create("https://github.com/$Repo/releases/latest")
        $req.AllowAutoRedirect = $false
        $req.Method = 'HEAD'
        $req.UserAgent = 'OneClickSetup'
        $resp = $req.GetResponse()
        $loc = $resp.Headers['Location']
        $resp.Close()
    } catch {
        throw "無法連線到 GitHub，請確認網路後再試一次。`n`n（$($_.Exception.Message)）"
    }
    if (-not $loc -or $loc -notmatch '/releases/tag/([^/?#]+)') { throw "GitHub 上還沒有發布正式版（$Repo）。" }
    $tag = [uri]::UnescapeDataString($Matches[1])

    # ---------------- 4. 下載並解壓縮 ----------------
    Set-Status "正在下載最新版 $tag…"
    New-Item -ItemType Directory -Path $work -Force | Out-Null
    $zip = Join-Path $work 'app.zip'
    $wc = New-Object Net.WebClient
    $wc.Headers['User-Agent'] = 'OneClickSetup'
    $wc.DownloadFile("https://github.com/$Repo/archive/refs/tags/$([uri]::EscapeDataString($tag)).zip", $zip)
    Set-Status '正在準備…'
    Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $work 'src') -Force
    $app = Get-ChildItem -LiteralPath (Join-Path $work 'src') -Recurse -Filter 'app.ps1' | Select-Object -First 1
    if (-not $app) { throw '下載的檔案不完整（找不到 app.ps1），請稍後再試。' }

    # ---------------- 5. 開啟主視窗，等它關閉 ----------------
    $splash.Close()
    $env:OCS_VERSION = $tag
    Start-Process powershell.exe -WindowStyle Hidden -Wait `
        -ArgumentList "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$($app.FullName)`""
} catch {
    try { $splash.Close() } catch { }
    Show-Error $_.Exception.Message
} finally {
    # ---------------- 6. 關閉後刪除下載的程式 ----------------
    for ($i = 0; $i -lt 5 -and (Test-Path -LiteralPath $work); $i++) {
        Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $work) { Start-Sleep -Seconds 1 }
    }
    if ($PSCommandPath -and (Split-Path $PSCommandPath -Leaf) -like 'OneClickSetup-Launcher-*.ps1') {
        Remove-Item -LiteralPath $PSCommandPath -Force -ErrorAction SilentlyContinue
    }
}
