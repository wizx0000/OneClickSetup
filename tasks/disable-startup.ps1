<#
  停用開機啟動程式，只保留防毒和 3CX
  - 做法跟「工作管理員 → 開機啟動應用程式 → 停用」完全一樣（寫入 StartupApproved），
    不刪除任何東西，之後可以在工作管理員裡重新啟用。
  - 涵蓋：登錄 Run（目前使用者 / 全電腦 / 32 位元）、啟動資料夾、Microsoft Store 應用程式的啟動工作
  - 需要系統管理員權限才能停用「全電腦」的項目；沒有權限時只處理目前使用者的項目。

  參數：
    -ListOnly  只列出會被停用的項目，不做任何修改（測試用）
#>
param([switch]$ListOnly)

# 保留：Windows 安全性（防毒）、常見防毒 / 企業端點防護軟體、Realtek 音效服務（停用可能造成耳機插孔偵測或音效設定失效）、3CX 網路電話（沒啟動會漏接來電）
$KeepPattern = 'SecurityHealth|Windows Defender|Windows Security|MsMpEng|Avast|AVG|Kaspersky|\\avp|ESET|egui|Norton|McAfee|Trend ?Micro|Bitdefender|Sophos|Symantec|Malwarebytes|360Tray|Qihoo|Avira|Sentinel|CrowdStrike|CSFalcon|Cortex|Trellix|Cylance|Webroot|F-Secure|Panda|Comodo|Huorong|RtkAudUService|Realtek|3CX'

$Disabled = New-Object System.Collections.Generic.List[string]

function Get-DisabledBytes {
    # 03 00 00 00 + 停用時間（FILETIME），跟工作管理員寫入的格式相同
    $ft = [BitConverter]::GetBytes((Get-Date).ToFileTime())
    return [byte[]](@(3, 0, 0, 0) + $ft)
}

function Test-IsDisabled([string]$approvedKey, [string]$name) {
    $v = (Get-ItemProperty -Path $approvedKey -Name $name -ErrorAction SilentlyContinue).$name
    return ($v -is [byte[]] -and $v.Length -ge 1 -and ($v[0] -band 1) -eq 1)
}

function Disable-Entry([string]$approvedKey, [string]$name, [string]$label) {
    if (Test-IsDisabled $approvedKey $name) { return }
    if ($ListOnly) { $Disabled.Add("$label（將停用）"); return }
    try {
        if (-not (Test-Path $approvedKey)) { New-Item -Path $approvedKey -Force | Out-Null }
        New-ItemProperty -Path $approvedKey -Name $name -Value (Get-DisabledBytes) -PropertyType Binary -Force | Out-Null
        $Disabled.Add($label)
    } catch {
        Write-Host "  無法停用：$label（$($_.Exception.Message)）" -ForegroundColor DarkYellow
    }
}

$approvedBase = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'

# ---------- 登錄 Run ----------
$runSources = @(
    @{ Run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run';             Approved = "HKCU:\$approvedBase\Run" },
    @{ Run = 'HKLM:\Software\Microsoft\Windows\CurrentVersion\Run';             Approved = "HKLM:\$approvedBase\Run" },
    @{ Run = 'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approved = "HKLM:\$approvedBase\Run32" }
)
foreach ($s in $runSources) {
    $props = Get-ItemProperty -Path $s.Run -ErrorAction SilentlyContinue
    if (-not $props) { continue }
    foreach ($p in $props.PSObject.Properties) {
        if ($p.Name -like 'PS*' -or $p.Name -eq '(default)') { continue }
        if ("$($p.Name) $($p.Value)" -match $KeepPattern) { continue }
        Disable-Entry $s.Approved $p.Name $p.Name
    }
}

# ---------- 啟動資料夾 ----------
$folders = @(
    @{ Dir = [Environment]::GetFolderPath('Startup');       Approved = "HKCU:\$approvedBase\StartupFolder" },
    @{ Dir = [Environment]::GetFolderPath('CommonStartup'); Approved = "HKLM:\$approvedBase\StartupFolder" }
)
foreach ($f in $folders) {
    if (-not $f.Dir -or -not (Test-Path -LiteralPath $f.Dir)) { continue }
    foreach ($file in Get-ChildItem -LiteralPath $f.Dir -File -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ne 'desktop.ini' }) {
        if ($file.Name -match $KeepPattern) { continue }
        Disable-Entry $f.Approved $file.Name $file.BaseName
    }
}

# ---------- Microsoft Store 應用程式的啟動工作（例如 Teams、Store 版軟體）----------
# State：2 = 已啟用，1 = 使用者停用
$appData = 'HKCU:\Software\Classes\Local Settings\Software\Microsoft\Windows\CurrentVersion\AppModel\SystemAppData'
foreach ($pkg in Get-ChildItem -Path $appData -ErrorAction SilentlyContinue) {
    foreach ($task in Get-ChildItem -Path $pkg.PSPath -ErrorAction SilentlyContinue) {
        $state = (Get-ItemProperty -Path $task.PSPath -Name State -ErrorAction SilentlyContinue).State
        if ($state -ne 2) { continue }
        $label = ($pkg.PSChildName -split '_')[0]
        if ("$($pkg.PSChildName) $($task.PSChildName)" -match $KeepPattern) { continue }
        if ($ListOnly) { $Disabled.Add("$label（將停用）"); continue }
        try {
            Set-ItemProperty -Path $task.PSPath -Name State -Value 1 -Type DWord
            $Disabled.Add($label)
        } catch { }
    }
}

# 回傳停用的項目名稱
$Disabled
