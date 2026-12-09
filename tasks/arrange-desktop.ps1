<#
  桌面圖示排列（由 install.ps1 排入工作排程器，用「一般使用者權限」執行）
  順序（由上而下、由左至右）：
    資源回收筒、本機、控制台、Chrome、LINE、Word、Excel、Acrobat、TeamViewer、Bandizip
  不在清單裡的檔案、資料夾（包括一鍵安裝工具本身）不會刪除，排在清單後面。

  參數：
    -ListOnly  只列出目前桌面圖示與位置，不做任何修改（測試用）
#>
param([switch]$ListOnly)

$LogDir  = Join-Path $env:TEMP 'OneClickSetup'     # 工具結束時會整個刪除
$LogPath = Join-Path $LogDir 'arrange-desktop.log'

function Write-Log([string]$msg) {
    try {
        if (-not (Test-Path $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
        Add-Content -Path $LogPath -Value ("{0:yyyy-MM-dd HH:mm:ss} {1}" -f (Get-Date), $msg) -Encoding UTF8
    } catch { }
    Write-Host $msg
}

# ---------------- 透過 Windows Shell 介面操作桌面圖示 ----------------
if (-not ('OneClick.DesktopView' -as [type])) {
Add-Type -TypeDefinition @'
using System;
using System.Text;
using System.Runtime.InteropServices;

namespace OneClick {
    [StructLayout(LayoutKind.Sequential)]
    public struct POINT { public int X; public int Y; }

    [ComImport, Guid("85CB6900-4D95-11CF-960C-0080C7F4EE85"), InterfaceType(ComInterfaceType.InterfaceIsDual)]
    interface IShellWindows {
        void _Count(); void _Item(); void _NewEnum(); void _Register(); void _RegisterPending();
        void _Revoke(); void _OnNavigate(); void _OnActivated();
        [PreserveSig] int FindWindowSW(ref object pvarLoc, ref object pvarLocRoot, int swClass, out int phwnd,
                                       int swfwOptions, [MarshalAs(UnmanagedType.IDispatch)] out object ppdispOut);
    }

    [ComImport, Guid("6D5140C1-7436-11CE-8034-00AA006009FA"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IServiceProvider {
        [PreserveSig] int QueryService(ref Guid guidService, ref Guid riid, out IntPtr ppv);
    }

    [ComImport, Guid("000214E2-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellBrowser {
        void _GetWindow(); void _ContextSensitiveHelp(); void _InsertMenusSB(); void _SetMenuSB(); void _RemoveMenusSB();
        void _SetStatusTextSB(); void _EnableModelessSB(); void _TranslateAcceleratorSB(); void _BrowseObject();
        void _GetViewStateStream(); void _GetControlWindow(); void _SendControlMsg();
        [PreserveSig] int QueryActiveShellView(out IntPtr ppshv);
    }

    [ComImport, Guid("000214E3-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellView {
        void _GetWindow(); void _ContextSensitiveHelp(); void _TranslateAccelerator(); void _EnableModeless(); void _UIActivate();
        [PreserveSig] int Refresh();
    }

    [ComImport, Guid("CDE725B0-CCC9-4519-917E-325D72FAB4CE"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IFolderView {
        [PreserveSig] int GetCurrentViewMode(out uint mode);
        [PreserveSig] int SetCurrentViewMode(uint mode);
        [PreserveSig] int GetFolder(ref Guid riid, out IntPtr ppv);
        [PreserveSig] int Item(int iItemIndex, out IntPtr ppidl);
        [PreserveSig] int ItemCount(uint uFlags, out int pcItems);
        [PreserveSig] int Items(uint uFlags, ref Guid riid, out IntPtr ppv);
        [PreserveSig] int GetSelectionMarkedItem(out int piItem);
        [PreserveSig] int GetFocusedItem(out int piItem);
        [PreserveSig] int GetItemPosition(IntPtr pidl, out POINT ppt);
        [PreserveSig] int GetSpacing(ref POINT ppt);
        [PreserveSig] int GetDefaultSpacing(out POINT ppt);
        [PreserveSig] int GetAutoArrange();
        [PreserveSig] int SelectItem(int iItem, uint dwFlags);
        [PreserveSig] int SelectAndPositionItems(uint cidl, [MarshalAs(UnmanagedType.LPArray)] IntPtr[] apidl,
                                                 [MarshalAs(UnmanagedType.LPArray)] POINT[] apt, uint dwFlags);
    }

    [ComImport, Guid("000214E6-0000-0000-C000-000000000046"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IShellFolder {
        void _ParseDisplayName(); void _EnumObjects(); void _BindToObject(); void _BindToStorage(); void _CompareIDs();
        void _CreateViewObject(); void _GetAttributesOf(); void _GetUIObjectOf();
        [PreserveSig] int GetDisplayNameOf(IntPtr pidl, uint uFlags, IntPtr pName);
    }

    public class DesktopView {
        [DllImport("shlwapi.dll", CharSet = CharSet.Unicode)]
        static extern int StrRetToBuf(IntPtr pstr, IntPtr pidl, StringBuilder pszBuf, uint cchBuf);
        [DllImport("user32.dll")] static extern bool SetProcessDPIAware();

        IFolderView fv; IShellView sv; IShellFolder sf;

        public DesktopView() {
            SetProcessDPIAware();
            Type t = Type.GetTypeFromCLSID(new Guid("9BA05972-F6A8-11CF-A442-00A0C90A8F39"));
            IShellWindows sw = (IShellWindows)Activator.CreateInstance(t);
            object loc = 0;            // CSIDL_DESKTOP
            object empty = null;
            int hwnd; object disp;
            int hr = sw.FindWindowSW(ref loc, ref empty, 8 /*SWC_DESKTOP*/, out hwnd, 1 /*SWFO_NEEDDISPATCH*/, out disp);
            if (hr != 0 || disp == null) throw new Exception("找不到桌面視窗 (FindWindowSW 0x" + hr.ToString("X8") + ")");

            Guid sidTop = new Guid("4C96BE40-915C-11CF-99D3-00AA004AE837");   // SID_STopLevelBrowser
            Guid iidSB  = new Guid("000214E2-0000-0000-C000-000000000046");
            IntPtr pSB;
            hr = ((IServiceProvider)disp).QueryService(ref sidTop, ref iidSB, out pSB);
            if (hr != 0) throw new Exception("QueryService 失敗 0x" + hr.ToString("X8"));
            IShellBrowser sb = (IShellBrowser)Marshal.GetObjectForIUnknown(pSB);
            Marshal.Release(pSB);

            IntPtr pSV;
            hr = sb.QueryActiveShellView(out pSV);
            if (hr != 0) throw new Exception("QueryActiveShellView 失敗 0x" + hr.ToString("X8"));
            object view = Marshal.GetObjectForIUnknown(pSV);
            Marshal.Release(pSV);
            sv = (IShellView)view;
            fv = (IFolderView)view;

            Guid iidSF = new Guid("000214E6-0000-0000-C000-000000000046");
            IntPtr pSF;
            hr = fv.GetFolder(ref iidSF, out pSF);
            if (hr != 0) throw new Exception("GetFolder 失敗 0x" + hr.ToString("X8"));
            sf = (IShellFolder)Marshal.GetObjectForIUnknown(pSF);
            Marshal.Release(pSF);
        }

        public int Count { get { int n; fv.ItemCount(2 /*SVGIO_ALLVIEW*/, out n); return n; } }
        public bool AutoArrange { get { return fv.GetAutoArrange() == 0; } }
        public POINT Spacing { get { POINT p = new POINT(); fv.GetSpacing(ref p); return p; } }
        public void Refresh() { sv.Refresh(); }

        IntPtr Pidl(int i) {
            IntPtr pidl;
            int hr = fv.Item(i, out pidl);
            if (hr != 0) throw new Exception("Item(" + i + ") 失敗 0x" + hr.ToString("X8"));
            return pidl;
        }

        // 解析名稱：檔案是完整路徑，系統圖示是 ::{CLSID}
        public string Name(int i) {
            IntPtr pidl = Pidl(i);
            IntPtr strret = Marshal.AllocCoTaskMem(1024);
            try {
                if (sf.GetDisplayNameOf(pidl, 0x8000 /*SHGDN_FORPARSING*/, strret) != 0) return "";
                StringBuilder sb = new StringBuilder(1024);
                StrRetToBuf(strret, pidl, sb, 1024);
                return sb.ToString();
            } finally { Marshal.FreeCoTaskMem(strret); Marshal.FreeCoTaskMem(pidl); }
        }

        public POINT Position(int i) {
            IntPtr pidl = Pidl(i);
            try { POINT p; fv.GetItemPosition(pidl, out p); return p; }
            finally { Marshal.FreeCoTaskMem(pidl); }
        }

        public int Place(int[] idx, int[] xs, int[] ys) {
            IntPtr[] pidls = new IntPtr[idx.Length];
            POINT[] pts = new POINT[idx.Length];
            try {
                for (int k = 0; k < idx.Length; k++) {
                    pidls[k] = Pidl(idx[k]);
                    pts[k].X = xs[k]; pts[k].Y = ys[k];
                }
                return fv.SelectAndPositionItems((uint)idx.Length, pidls, pts, 0x80 /*SVSI_POSITIONITEM*/);
            } finally {
                foreach (IntPtr p in pidls) if (p != IntPtr.Zero) Marshal.FreeCoTaskMem(p);
            }
        }
    }
}
'@
}

# ---------------- 想要的順序 ----------------
# 每一項用正規表示式比對：系統圖示比對 CLSID，捷徑比對「捷徑指向的程式檔名」
$Order = @(
    @{ Name = '資源回收筒'; Pattern = '645FF040-5081-101B-9F08-00AA002F954E' },
    @{ Name = '本機';       Pattern = '20D04FE0-3AEA-1069-A2D8-08002B30309D' },
    @{ Name = '控制台';     Pattern = '5399E694-6CE5-4D6C-8FCE-1D8870FDCBA0|26EE0668-A00A-44D7-9371-BEB064C98683|21EC2020-3AEA-1069-A2DD-08002B30309D' },
    @{ Name = 'Chrome';     Pattern = '^target:chrome\.exe$' },
    @{ Name = 'LINE';       Pattern = '^target:(linelauncher|line)\.exe$' },
    @{ Name = 'Word';       Pattern = '^target:winword\.exe$' },
    @{ Name = 'Excel';      Pattern = '^target:excel\.exe$' },
    @{ Name = 'Acrobat';    Pattern = '^target:(acrobat|acrord32)\.exe$' },
    @{ Name = 'TeamViewer'; Pattern = '^target:teamviewerqs.*\.exe$|\\teamviewerqs[^\\]*\.exe$' },   # 捷徑，或直接放在桌面的程式
    @{ Name = 'Bandizip';   Pattern = '^target:bandizip\.exe$' }
)

function Get-DesktopItems($dv) {
    $shell = New-Object -ComObject WScript.Shell
    $items = @()
    for ($i = 0; $i -lt $dv.Count; $i++) {
        $name = $dv.Name($i)
        $key  = $name
        if ($name -like '*.lnk') {
            try {
                $target = $shell.CreateShortcut($name).TargetPath
                if ($target) { $key = 'target:' + [IO.Path]::GetFileName($target).ToLower() }
            } catch { }
        }
        $pos = $dv.Position($i)
        $items += [pscustomobject]@{ Index = $i; Name = $name; Key = $key; X = $pos.X; Y = $pos.Y }
    }
    return $items
}

# ---------------- 執行 ----------------
if (-not $ListOnly) {

    # 桌面顯示：資源回收筒、本機、控制台；隱藏使用者資料夾、網路
    $icons = @{
        '{645FF040-5081-101B-9F08-00AA002F954E}' = 0   # 資源回收筒
        '{20D04FE0-3AEA-1069-A2D8-08002B30309D}' = 0   # 本機
        '{5399E694-6CE5-4D6C-8FCE-1D8870FDCBA0}' = 0   # 控制台
        '{59031a47-3f72-44a7-89c5-5595fe6b30ee}' = 1   # 使用者資料夾
        '{F02C1A0D-BE21-4350-88B0-7367FC96EF3C}' = 1   # 網路
    }
    foreach ($view in 'NewStartPanel', 'ClassicStartMenu') {
        $key = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\HideDesktopIcons\$view"
        if (-not (Test-Path $key)) { New-Item -Path $key -Force | Out-Null }
        foreach ($g in $icons.Keys) { New-ItemProperty -Path $key -Name $g -Value $icons[$g] -PropertyType DWord -Force | Out-Null }
    }
}

# 剛登入時桌面可能還沒準備好，最多等 1 分鐘
$dv = $null
for ($i = 0; $i -lt 12 -and -not $dv; $i++) {
    try { $dv = New-Object OneClick.DesktopView } catch { $err = $_.Exception.Message; Start-Sleep -Seconds 5 }
}
if (-not $dv) { Write-Log "無法取得桌面：$err"; exit 1 }

if ($ListOnly) {
    $sp = $dv.Spacing
    Write-Host "圖示數：$($dv.Count)　格距：$($sp.X) x $($sp.Y)　自動排列：$($dv.AutoArrange)"
    Get-DesktopItems $dv | Sort-Object X, Y | Format-Table Index, X, Y, Key, Name -AutoSize | Out-String -Width 250
    exit
}

# 套用顯示設定後重新整理桌面，讓資源回收筒 / 本機 / 控制台出現
$dv.Refresh()
Start-Sleep -Seconds 3
$dv = New-Object OneClick.DesktopView

$items = @(Get-DesktopItems $dv)
if ($items.Count -eq 0) { Write-Log '桌面沒有任何圖示'; exit }

# 依清單排出順序，沒列到的（檔案、資料夾、一鍵安裝工具等）照原本位置排在後面
$used = @{}
$ordered = @()
foreach ($o in $Order) {
    $hit = $items | Where-Object { -not $used.ContainsKey($_.Index) -and $_.Key -match $o.Pattern } | Select-Object -First 1
    if ($hit) { $ordered += $hit; $used[$hit.Index] = $true }
    else { Write-Log "桌面上找不到：$($o.Name)" }
}
$rest = @($items | Where-Object { -not $used.ContainsKey($_.Index) } | Sort-Object X, Y)
$all  = @($ordered) + $rest

# 計算格子：由上而下、由左至右
Add-Type -AssemblyName System.Windows.Forms
$sp     = $dv.Spacing
$originX = ($items | Measure-Object X -Minimum).Minimum
$originY = ($items | Measure-Object Y -Minimum).Minimum
$height = [System.Windows.Forms.Screen]::PrimaryScreen.WorkingArea.Height
$rows   = [Math]::Max(1, [Math]::Floor(($height - $originY) / $sp.Y))

if ($dv.AutoArrange) { Write-Log '注意：桌面開啟了「自動排列圖示」，排列可能不會照指定順序' }

$idx = @(); $xs = @(); $ys = @()
for ($k = 0; $k -lt $all.Count; $k++) {
    $idx += [int]$all[$k].Index
    $xs  += [int]($originX + [Math]::Floor($k / $rows) * $sp.X)
    $ys  += [int]($originY + ($k % $rows) * $sp.Y)
}
$hr = $dv.Place([int[]]$idx, [int[]]$xs, [int[]]$ys)
Write-Log ("排列完成（{0} 個圖示，結果 0x{1:X8}）：{2}" -f $all.Count, $hr, (($ordered | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_.Name) }) -join '、'))
