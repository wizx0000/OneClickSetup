<#
  功能清單：主視窗用來產生開關，背景執行時用來決定要呼叫哪個函式。
  Order   ：實際執行順序（安裝 → 清除 → 設定 → 重新啟動檔案總管 → 整理桌面）
  Presets ：情境卡會開啟哪些項目（new = 新電腦安裝，handover = 交機清除）
  Also    ：同時顯示在另一個分類（共用同一個開關）
  UserData：會動到「目前登入使用者」的資料；用別人的管理員帳號執行時會停用
  Explorer：執行後需要重新啟動檔案總管
  Icon    ：Segoe Fluent Icons / Segoe MDL2 Assets 圖示代碼
  Sub     ：顯示在名稱下方的簡短說明；Tip：滑鼠停留時的完整說明
  Est     ：預估分鐘數（顯示在底部）
#>

$Catalog = @(
    # ---------------- ① 安裝軟體 ----------------
    @{ Id = 'office';     Cat = 1; Order = 10; Func = 'Install-Office';         Presets = 'new'; Icon = 0xE8A5; Est = 20
       Label = 'Office 2019 標準版';      Sub = 'Word、Excel、PowerPoint、Outlook・64 位元・不啟用'
       Tip = '會出現 Office 官方安裝視窗。已有其他版本的 Office 時會先詢問是否移除。' },
    @{ Id = 'chrome';     Cat = 1; Order = 11; Func = 'Install-Chrome';         Presets = 'new'; Icon = 0xE774; Est = 2
       Label = 'Google Chrome';           Sub = '最新版・winget 失敗時改從 Google 官網下載'
       Tip = 'winget 安裝，失敗時改從 Google 官網下載企業版。' },
    @{ Id = 'line';       Cat = 1; Order = 12; Func = 'Install-Line';           Presets = 'new'; Icon = 0xE8BD; Est = 2; UserData = $true
       Label = 'LINE';                    Sub = '安裝在目前登入的使用者'
       Tip = '從 Microsoft Store 來源安裝。' },
    @{ Id = 'bandizip';   Cat = 1; Order = 13; Func = 'Install-Bandizip';       Presets = 'new'; Icon = 0xE7B8; Est = 1
       Label = 'Bandizip';                Sub = '壓縮軟體・winget 失敗時改從官網下載'
       Tip = 'winget 安裝，失敗時改從 Bandisoft 官網下載。' },
    @{ Id = 'acrobat';    Cat = 1; Order = 14; Func = 'Install-Acrobat';        Presets = 'new'; Icon = 0xE7C3; Est = 3
       Label = 'Adobe Acrobat Reader';    Sub = 'PDF 閱讀器・64 位元'
       Tip = 'winget 安裝。' },
    @{ Id = 'quicksupport'; Cat = 1; Order = 15; Func = 'Install-QuickSupport'; Presets = 'new'; Icon = 0xE7F4; Est = 1
       Label = 'TeamViewer QuickSupport'; Sub = '遠端協助・每次下載官方最新版'
       Tip = '單一程式，直接下載到公用桌面（每個帳號的桌面都看得到）。' },
    @{ Id = '3cx';        Cat = 1; Order = 16; Func = 'Install-3CX';            Presets = 'new'; Icon = 0xE717; Est = 2; UserData = $true
       Label = '3CX';                     Sub = '網路電話・從微軟商店安裝'
       Tip = '從微軟商店安裝在目前登入的使用者。沒辦法自動安裝時，會打開商店頁面讓你按。裝好後需要自己登入。' },

    # ---------------- ③ 清除與重設（先清除，再做設定） ----------------
    @{ Id = 'browserprofiles'; Cat = 3; Order = 30; Func = 'Clear-BrowserProfiles'; Presets = 'handover'; Icon = 0xE77B; Est = 1; UserData = $true
       Label = '瀏覽器設定檔與帳號';      Sub = '登出帳號，只留預設設定檔'
       Tip = '其他設定檔全部刪除，預設設定檔裡登入的帳號登出（同時會清除 Cookie 與自動填入）。書籤、存在這台電腦的密碼、擴充功能保留。會強制關閉瀏覽器。' },
    @{ Id = 'browserdata'; Cat = 3; Order = 31; Func = 'Clear-BrowserData';      Presets = 'handover'; Icon = 0xE774; Est = 1; UserData = $true
       Label = '瀏覽紀錄、Cookie、快取';   Sub = '保留密碼、書籤、擴充功能'
       Tip = 'Chrome / Edge 刪除瀏覽紀錄、Cookie、快取、下載紀錄、自動填入、網站設定。' },
    @{ Id = 'search';      Cat = 3; Order = 32; Func = 'Clear-SearchHistory';    Presets = 'handover'; Icon = 0xE721; Est = 1; UserData = $true
       Label = '搜尋紀錄';                Sub = '只清除紀錄，功能維持開啟'
       Tip = '只清除已存的搜尋紀錄，「搜尋歷程記錄」設定維持開啟。' },
    @{ Id = 'startmenu';   Cat = 3; Order = 33; Func = 'Reset-StartMenu';        Presets = 'handover'; Icon = 0xE8FC; Est = 1; UserData = $true
       Label = '開始功能表重設';          Sub = '釘選改回公司版，清空建議'
       Tip = '釘選：Edge、Word、Excel、PowerPoint、Outlook、檔案總管、設定、Microsoft Store、相片、小算盤、時鐘、記事本、小畫家、剪取工具（Windows 11 24H2 以上，只套用一次，之後可自己調整）。「顯示最近新增的應用程式」與建議設定維持不變。' },
    @{ Id = 'explorer';    Cat = 3; Order = 34; Func = 'Reset-ExplorerHistory';  Presets = 'handover'; Icon = 0xE8B7; Est = 1; UserData = $true; Explorer = $true
       Label = '檔案總管、快速存取重設';   Sub = '最近使用的檔案、資料夾選項'
       Tip = '資料夾選項還原預設、清除最近使用的檔案與歷程記錄、快速存取恢復預設釘選。' },
    @{ Id = 'network';     Cat = 3; Order = 35; Func = 'Clear-NetworkDrives';    Presets = 'handover'; Icon = 0xE8CE; Est = 1; UserData = $true
       Label = '網路位置、網路磁碟機';     Sub = '中斷連線並移除網路位置'
       Tip = '刪除「本機」底下的網路位置，中斷所有網路磁碟機。' },
    @{ Id = 'downloads';   Cat = 3; Order = 36; Func = 'Move-DownloadsToRecycle'; Presets = 'handover'; Icon = 0xE896; Est = 1; UserData = $true
       Label = '下載資料夾';              Sub = '內容移到資源回收筒'
       Tip = '「下載」資料夾內容全部移到資源回收筒。' },
    @{ Id = 'desktopfiles'; Cat = 3; Order = 36; Func = 'Move-DesktopFilesToRecycle'; Presets = 'handover'; Icon = 0xE8A5; Est = 1; UserData = $true
       Label = '桌面檔案';                Sub = '檔案和資料夾移到資源回收筒'
       Tip = '目前使用者桌面上的檔案和資料夾（Excel、Word、圖片等）移到資源回收筒。捷徑、程式（例如 AnyDesk）和這個工具不會動。桌面有跟 OneDrive 同步時不會清除。' },
    @{ Id = 'recyclebin';  Cat = 3; Order = 37; Func = 'Clear-RecycleBinAll';    Presets = 'handover'; Icon = 0xE74D; Est = 1; UserData = $true
       Label = '清空資源回收筒';          Sub = '清空後無法復原'
       Tip = '清空資源回收筒，無法復原。' },

    # ---------------- ② 系統設定 ----------------
    @{ Id = 'defaults';    Cat = 2; Order = 50; Func = 'Set-DefaultApps';        Presets = 'new'; Icon = 0xE7AC; Est = 1
       Label = '預設程式';                Sub = '網頁用 Chrome、PDF 用 Acrobat'
       Tip = '瀏覽器和 PDF 受 Windows 保護，會打開設定畫面讓你按一下，工具會立刻檢查。' },
    @{ Id = 'archives';    Cat = 2; Order = 51; Func = 'Set-ArchiveApps';        Presets = 'new,handover'; Icon = 0xF012; Est = 1; UserData = $true
       Label = '壓縮檔關聯';              Sub = 'ZIP、RAR、7Z 用 Bandizip 開啟'
       Tip = '會自動改好。沒成功時會跳出選擇畫面讓你按，工具會立刻檢查。需要先安裝 Bandizip。' },
    @{ Id = 'power';       Cat = 2; Order = 52; Func = 'Set-PowerPlan';          Presets = 'new'; Icon = 0xE7E8; Est = 1
       Label = '電源設定';                Sub = '螢幕、睡眠永不，關閉快速啟動'
       Tip = '關閉顯示器和睡眠設為永不、PCI Express 連結狀態電源管理關閉，電池與一般電源都一樣，桌機也一併設定。同時關閉快速啟動，讓每次關機都是完整關機。' },
    @{ Id = 'nicpower';    Cat = 2; Order = 53; Func = 'Set-NicPower';           Presets = 'new'; Icon = 0xE839; Est = 1
       Label = '有線網卡省電關閉';        Sub = '節能功能全關，網路會中斷幾秒'
       Tip = '自動找出有線網卡（含 USB 網卡、擴充座）有哪些省電、節能選項並關閉，再取消「允許電腦關閉這個裝置以節省電源」。Wi-Fi、VPN 和網路喚醒設定不會動。' },
    @{ Id = 'startup';     Cat = 2; Order = 54; Func = 'Disable-StartupApps';    Presets = 'new'; Icon = 0xE768; Est = 1
       Label = '停用開機啟動';            Sub = '只保留防毒和 3CX'
       Tip = '跟工作管理員的「停用」一樣，可以再重新啟用。' },
    @{ Id = 'taskbar';     Cat = 2; Order = 55; Func = 'Set-Taskbar';            Presets = 'new,handover'; Icon = 0xE8A9; Est = 1; UserData = $true; Explorer = $true
       Label = '工作列整理';              Sub = '只留檔案總管與 Chrome，關閉小工具'
       Tip = '只保留開始、搜尋、檔案總管、Google Chrome，並關閉小工具（天氣、新聞）。Windows 不允許自動關閉時，會打開設定畫面讓你按一下。' },
    @{ Id = 'taskbarleft'; Cat = 2; Order = 56; Func = 'Set-TaskbarLeft';        Presets = 'new,handover'; Icon = 0xE8E4; Est = 1; UserData = $true; Explorer = $true
       Label = '工作列靠左';              Sub = '圖示靠左對齊'
       Tip = '等同「設定 > 個人化 > 工作列 > 工作列行為 > 工作列對齊」選「靠左」。Windows 10 本來就靠左，會自動略過。' },
    @{ Id = 'classicmenu'; Cat = 2; Order = 57; Func = 'Set-ClassicContextMenu'; Presets = 'new'; Icon = 0xE700; Est = 1; UserData = $true; Explorer = $true
       Label = '傳統右鍵選單';            Sub = '右鍵直接顯示完整選單'
       Tip = 'Windows 11 的右鍵選單改回 Windows 10 樣式。Windows 10 本來就是這樣，會自動略過。' },
    @{ Id = 'desktop';     Cat = 2; Also = 3; Order = 90; Func = 'Set-Desktop';            Presets = 'new,handover'; Icon = 0xE7F8; Est = 1; UserData = $true
       Label = '整理桌面';                Sub = '固定順序，移除多餘捷徑'
       Tip = '資源回收筒、本機、控制台、Chrome、LINE、Word、Excel、Acrobat、TeamViewer、Bandizip。只處理捷徑，檔案要用「清除與重設」的「桌面檔案」清除。' }
)

$CatalogCategories = @{
    1 = '安裝軟體'
    2 = '系統設定'
    3 = '清除與重設'
    4 = '軟體更新'
}
