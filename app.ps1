<#
  一鍵安裝與設定：主視窗（WPF）
  - Windows 11：半透明 Mica 背景；Windows 10：實色背景，功能一樣
  - 亮色 / 深色跟隨系統，可在左下角切換
  - 工作在背景執行緒進行；進度、步驟、詳細紀錄、確認都在同一個視窗
  由「一鍵安裝與設定.bat」啟動；會自動要求系統管理員權限。
#>

$Root = $PSScriptRoot

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms

# ---------------- 系統管理員權限 ----------------
$me = [Security.Principal.WindowsIdentity]::GetCurrent()
if (-not (New-Object Security.Principal.WindowsPrincipal $me).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    try {
        Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden `
            -ArgumentList "-NoProfile -STA -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$PSCommandPath`""
    } catch {
        [void][System.Windows.MessageBox]::Show('需要系統管理員權限才能執行，請在跳出的視窗按「是」。', '一鍵安裝與設定')
    }
    exit
}

if (-not ('Native.Dwm' -as [type])) {
    Add-Type -Namespace Native -Name Dwm -MemberDefinition @'
[DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int val, int size);
[StructLayout(LayoutKind.Sequential)] public struct MARGINS { public int l, r, t, b; }
[DllImport("dwmapi.dll")] public static extern int DwmExtendFrameIntoClientArea(IntPtr hwnd, ref MARGINS m);
'@
}

# ---------------- 共用狀態（主視窗 ↔ 背景執行緒） ----------------
$sync = [hashtable]::Synchronized(@{
    Queue     = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]'
    Stop      = $false
    Question  = $null
    Answer    = $false
    HasAnswer = $false
})

. (Join-Path $Root 'modules\catalog.ps1')
. (Join-Path $Root 'modules\common.ps1')     # 只用來讀取路徑設定（判斷「已安裝」）
. (Join-Path $Root 'modules\install.ps1')

# ---------------- 檢查：登入的帳號是不是自己 ----------------
$meName = $me.Name
$deskUser = $null
try {
    # 只看「這個視窗所在的登入工作階段」的檔案總管（同時有其他人登入時，不會拿到別人的）
    $mySession = (Get-Process -Id $PID).SessionId
    $ex = Get-CimInstance Win32_Process -Filter "Name='explorer.exe' AND SessionId=$mySession" | Select-Object -First 1
    if ($ex) { $o = Invoke-CimMethod -InputObject $ex -MethodName GetOwner; if ($o.User) { $deskUser = "$($o.Domain)\$($o.User)" } }
} catch { }
$SameUser = (-not $deskUser) -or ($deskUser -ieq $meName)

$osInfo  = Get-CimInstance Win32_OperatingSystem
$OsBuild = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuildNumber
$OsName  = ($osInfo.Caption -replace '^Microsoft\s+', '')

# ---------------- 介面 ----------------
$xamlText = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="一鍵安裝與設定" Width="1240" Height="760" MinWidth="1020" MinHeight="600"
        WindowStartupLocation="CenterScreen" UseLayoutRounding="True" SnapsToDevicePixels="True"
        FontFamily="Segoe UI Variable Text, Segoe UI, Microsoft JhengHei UI" FontSize="14"
        Background="{DynamicResource WinBg}" Foreground="{DynamicResource Ink}">
  <Window.Resources>
    <FontFamily x:Key="Icons">Segoe Fluent Icons, Segoe MDL2 Assets</FontFamily>

    <!-- 各種按鈕只差圓角和顏色 -->
    <Style x:Key="Big" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Height" Value="48"/><Setter Property="FontSize" Value="15"/>
      <Setter Property="FontWeight" Value="SemiBold"/><Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Background" Value="{DynamicResource Acc}"/><Setter Property="Foreground" Value="{DynamicResource AccInk}"/>
      <Setter Property="Template"><Setter.Value>@@T13@@</Setter.Value></Setter>
    </Style>
    <Style x:Key="Quiet" TargetType="Button" BasedOn="{StaticResource Big}">
      <Setter Property="Background" Value="{DynamicResource Well}"/><Setter Property="Foreground" Value="{DynamicResource Ink}"/>
    </Style>
    <Style x:Key="Outline" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Padding" Value="12,9"/><Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Background" Value="Transparent"/><Setter Property="Foreground" Value="{DynamicResource Ink}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource Line2}"/><Setter Property="BorderThickness" Value="1"/>
      <Setter Property="HorizontalContentAlignment" Value="Left"/>
      <Setter Property="Template"><Setter.Value>@@T10@@</Setter.Value></Setter>
    </Style>
    <Style x:Key="Link" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Padding" Value="4,3"/><Setter Property="FontSize" Value="12.5"/>
      <Setter Property="Background" Value="Transparent"/><Setter Property="Foreground" Value="{DynamicResource Acc}"/><Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Template"><Setter.Value>@@T5@@</Setter.Value></Setter>
    </Style>
    <Style x:Key="Nav" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Padding" Value="12,11"/><Setter Property="Margin" Value="0,0,0,3"/>
      <Setter Property="Background" Value="Transparent"/><Setter Property="BorderThickness" Value="0"/><Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template"><Setter.Value>@@T11@@</Setter.Value></Setter>
    </Style>
    <Style x:Key="Tile" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Padding" Value="14"/><Setter Property="Height" Value="112"/><Setter Property="Margin" Value="5"/>
      <Setter Property="BorderThickness" Value="1"/><Setter Property="HorizontalContentAlignment" Value="Stretch"/><Setter Property="VerticalContentAlignment" Value="Stretch"/>
      <Setter Property="Template"><Setter.Value>@@T14@@</Setter.Value></Setter>
    </Style>
    <Style x:Key="Row" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/><Setter Property="Padding" Value="2,11,4,11"/><Setter Property="Margin" Value="0,0,26,0"/>
      <Setter Property="Background" Value="Transparent"/><Setter Property="BorderBrush" Value="{DynamicResource Line}"/><Setter Property="BorderThickness" Value="0,0,0,1"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template"><Setter.Value>@@T0@@</Setter.Value></Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="10"/><Setter Property="MinWidth" Value="10"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="ScrollBar">
          <Track x:Name="PART_Track" IsDirectionReversed="True"><Track.Thumb><Thumb><Thumb.Template>
            <ControlTemplate TargetType="Thumb"><Border CornerRadius="3" Margin="2" Background="{DynamicResource Ink3}" Opacity="0.4"/></ControlTemplate>
          </Thumb.Template></Thumb></Track.Thumb></Track>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="226"/><ColumnDefinition/><ColumnDefinition Width="318"/>
    </Grid.ColumnDefinitions>

    <!-- 左：這台電腦、四個分類、快速選擇 -->
    <DockPanel Margin="14,14,14,16">
      <StackPanel DockPanel.Dock="Top" Margin="10,0,10,20">
        <TextBlock x:Name="PcName" FontSize="21" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
        <TextBlock x:Name="PcInfo" FontSize="12.5" LineHeight="19" Margin="0,2,0,0" Foreground="{DynamicResource Ink2}" TextTrimming="CharacterEllipsis"/>
      </StackPanel>
      <StackPanel DockPanel.Dock="Bottom" Margin="6,0,6,0">
        <Button x:Name="BtnLastLog" Style="{StaticResource Link}" HorizontalAlignment="Left" Visibility="Collapsed" Content="儲存上次的紀錄到桌面"/>
        <Button x:Name="BtnTheme" Style="{StaticResource Link}" HorizontalAlignment="Left" Foreground="{DynamicResource Ink2}">
          <StackPanel Orientation="Horizontal">
            <TextBlock x:Name="ThemeIcon" FontFamily="{StaticResource Icons}" FontSize="13" VerticalAlignment="Center"/>
            <TextBlock x:Name="ThemeText" Margin="9,0,0,0" VerticalAlignment="Center"/>
          </StackPanel>
        </Button>
        <TextBlock x:Name="Foot" FontSize="12.5" Margin="4,3,0,0" TextWrapping="Wrap" Foreground="{DynamicResource Ink3}"/>
      </StackPanel>
      <StackPanel>
        <StackPanel x:Name="NavPanel"/>
        <StackPanel x:Name="QuickPanel" Margin="10,20,10,0">
          <TextBlock Text="快速選擇" FontSize="12.5" Margin="0,0,0,8" Foreground="{DynamicResource Ink3}"/>
        </StackPanel>
      </StackPanel>
    </DockPanel>

    <!-- 中：選擇項目 -->
    <ScrollViewer x:Name="PickView" Grid.Column="1" VerticalScrollBarVisibility="Auto">
      <StackPanel Margin="26,12,26,26">
        <DockPanel Margin="0,0,0,18">
          <Button x:Name="BtnScan" DockPanel.Dock="Right" Style="{StaticResource Outline}" Padding="18,9" Content="檢查更新" VerticalAlignment="Center" Visibility="Collapsed"/>
          <StackPanel>
            <TextBlock x:Name="PageTitle" FontSize="25" FontWeight="SemiBold"/>
            <TextBlock x:Name="PageSub" Margin="0,3,12,0" TextWrapping="Wrap" Foreground="{DynamicResource Ink2}"/>
          </StackPanel>
        </DockPanel>
        <Border x:Name="Banner" CornerRadius="12" Padding="16,12" Margin="0,0,0,18" Background="{DynamicResource BadSoft}" Visibility="Collapsed">
          <TextBlock x:Name="BannerText" FontSize="13" LineHeight="20" TextWrapping="Wrap" Foreground="{DynamicResource Bad}"/>
        </Border>
        <ProgressBar x:Name="ScanBar" Height="4" Visibility="Collapsed" Margin="0,0,0,18" BorderThickness="0"
                     Background="{DynamicResource Well}" Foreground="{DynamicResource Acc}"/>
        <Grid x:Name="Pages"/>
      </StackPanel>
    </ScrollViewer>

    <!-- 中：執行中 -->
    <DockPanel x:Name="RunView" Grid.Column="1" Margin="26,12,26,26" Visibility="Collapsed">
      <StackPanel DockPanel.Dock="Top">
        <TextBlock x:Name="LiveKicker" Foreground="{DynamicResource Ink2}"/>
        <TextBlock x:Name="LiveTitle" FontSize="32" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
        <TextBlock x:Name="LiveSub" Margin="0,3,0,0" Foreground="{DynamicResource Ink2}" TextTrimming="CharacterEllipsis"/>
        <UniformGrid x:Name="Meter" Rows="1" Height="10" Margin="-2,24,-2,10"/>
        <TextBlock x:Name="LiveNums" FontSize="13" Margin="0,0,0,20" Foreground="{DynamicResource Ink2}"/>
      </StackPanel>
      <Border Background="{DynamicResource Pane}" BorderBrush="{DynamicResource Line}" BorderThickness="1" CornerRadius="14" Padding="18,12,8,12">
        <ScrollViewer x:Name="LogScroll" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="LogPanel" Margin="0,0,8,0"/></ScrollViewer>
      </Border>
    </DockPanel>

    <!-- 右：執行單 -->
    <Border Grid.Column="2" Background="{DynamicResource SheetPane}" BorderBrush="{DynamicResource Line}" BorderThickness="1,1,0,0" CornerRadius="14,0,0,0">
      <DockPanel>
        <StackPanel DockPanel.Dock="Top" Margin="22,18,22,12">
          <TextBlock x:Name="QTitle" FontSize="15" FontWeight="SemiBold"/>
          <TextBlock x:Name="QSub" FontSize="12.5" Margin="0,2,0,0" Foreground="{DynamicResource Ink2}"/>
        </StackPanel>
        <Border DockPanel.Dock="Bottom" BorderBrush="{DynamicResource Line}" BorderThickness="0,1,0,0" Padding="22,16,22,20">
          <StackPanel>
            <TextBlock x:Name="GoAsk" FontSize="13" LineHeight="20" Margin="0,0,0,11" TextWrapping="Wrap"/>
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition/></Grid.ColumnDefinitions>
              <Button x:Name="BtnCancel" Style="{StaticResource Quiet}" Content="取消" Width="72" Margin="0,0,8,0"/>
              <Button x:Name="BtnGo" Grid.Column="1" Style="{StaticResource Big}"/>
            </Grid>
            <Button x:Name="BtnStop" Style="{StaticResource Quiet}" Content="做完這項就停止"/>
            <Button x:Name="BtnLogs" Style="{StaticResource Quiet}" Content="儲存紀錄到桌面" Margin="0,0,0,8"/>
            <Button x:Name="BtnBack" Style="{StaticResource Big}" Content="回到選擇畫面"/>
          </StackPanel>
        </Border>
        <ScrollViewer x:Name="QScroll" VerticalScrollBarVisibility="Auto"><StackPanel x:Name="QPanel" Margin="22,0,12,12"/></ScrollViewer>
      </DockPanel>
    </Border>

    <!-- 確認卡片（執行途中需要決定時） -->
    <Grid x:Name="Sheet" Grid.ColumnSpan="3" Visibility="Collapsed" Background="{DynamicResource Scrim}">
      <Border Width="470" Background="{DynamicResource Solid}" CornerRadius="16" BorderBrush="{DynamicResource Line2}" BorderThickness="1"
              HorizontalAlignment="Center" VerticalAlignment="Center">
        <Border.Effect><DropShadowEffect BlurRadius="44" ShadowDepth="10" Opacity="0.32"/></Border.Effect>
        <StackPanel Margin="26,24,26,22">
          <Border x:Name="SheetIconBg" Width="42" Height="42" CornerRadius="21" HorizontalAlignment="Left" Margin="0,0,0,14">
            <TextBlock x:Name="SheetIcon" FontFamily="{StaticResource Icons}" FontSize="19" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <TextBlock x:Name="SheetTitle" FontSize="18" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,7"/>
          <TextBlock x:Name="SheetText" Foreground="{DynamicResource Ink2}" TextWrapping="Wrap" LineHeight="22"/>
          <Border x:Name="SheetDetailBox" Background="{DynamicResource Well}" CornerRadius="10" Padding="14,11" Margin="0,14,0,0">
            <TextBlock x:Name="SheetDetail" TextWrapping="Wrap" FontSize="13" LineHeight="20"/>
          </Border>
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,22,0,0">
            <Button x:Name="SheetNo" Style="{StaticResource Quiet}" Height="42" Padding="22,0" FontSize="14" Margin="0,0,8,0"/>
            <Button x:Name="SheetYes" Style="{StaticResource Big}" Height="42" Padding="26,0" FontSize="14"/>
          </StackPanel>
        </StackPanel>
      </Border>
    </Grid>
  </Grid>
</Window>
'@
foreach ($r in 0, 5, 10, 11, 13, 14) {
    $xamlText = $xamlText.Replace("@@T$r@@", @"
<ControlTemplate TargetType="Button">
  <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="$r" Padding="{TemplateBinding Padding}">
    <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
  </Border>
  <ControlTemplate.Triggers>
    <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.82"/></Trigger>
    <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.66"/></Trigger>
    <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.42"/></Trigger>
  </ControlTemplate.Triggers>
</ControlTemplate>
"@)
}
[xml]$xaml = $xamlText
$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($m in [regex]::Matches($xamlText, 'x:Name="([A-Z]\w+)"')) { $n = $m.Groups[1].Value; if ($n -ne 'PART_Track') { $ui[$n] = $window.FindName($n) } }

# 小螢幕或放大顯示的筆電：不要超出畫面
$area = [System.Windows.SystemParameters]::WorkArea
$window.Width  = [Math]::Max([double]1020, [Math]::Min([double]1240, [double]($area.Width - 24)))
$window.Height = [Math]::Max([double]600,  [Math]::Min([double]760,  [double]($area.Height - 24)))

# ---------------- 顏色主題 ----------------
$Themes = @{
    light = @{
        WinBgSolid = '#EEF1F2'; Pane = '#FFFFFF'; SheetPane = '#F7F9F9'; Solid = '#FFFFFF'; Line = '#DDE3E4'; Line2 = '#C9D1D3'; NavOn = '#FFFFFF'
        Ink = '#12191C'; Ink2 = '#55636A'; Ink3 = '#65737A'; Well = '#E3E9EA'; Scrim = '#66101A1D'
        Acc = '#0B7D6C'; AccInk = '#FFFFFF'; AccSoft = '#DFF0EC'; AccLine = '#8CCABE'
        Bad = '#C23B2A'; BadInk = '#FFFFFF'; BadSoft = '#FBE6E2'; BadLine = '#E3A79E'; Warn = '#8A5808'; WarnBar = '#DE9A2C'; WarnSoft = '#FAEED6'
    }
    dark = @{
        WinBgSolid = '#161C1F'; Pane = '#1F272A'; SheetPane = '#1A2124'; Solid = '#222B2F'; Line = '#2D373B'; Line2 = '#3E4A4F'; NavOn = '#2D383C'
        Ink = '#EEF3F3'; Ink2 = '#A9B6BA'; Ink3 = '#8F9DA2'; Well = '#2A3438'; Scrim = '#99070B0C'
        Acc = '#52D0B8'; AccInk = '#06231E'; AccSoft = '#18382F'; AccLine = '#2F7768'
        Bad = '#FF8A78'; BadInk = '#350D06'; BadSoft = '#40211D'; BadLine = '#8A4A40'; Warn = '#EFBE62'; WarnBar = '#EFBE62'; WarnSoft = '#3A2D14'
    }
}
function ConvertTo-Color([string]$hex) { return [System.Windows.Media.ColorConverter]::ConvertFromString($hex) }
function New-Brush([string]$hex) { $b = New-Object System.Windows.Media.SolidColorBrush (ConvertTo-Color $hex); $b.Freeze(); return $b }

$script:Mica = $false
$script:Hwnd = [IntPtr]::Zero
# 用方法呼叫寫入資源（PowerShell 的索引子指派會把物件包一層，WPF 樣式會不認得）
function Set-Res([string]$key, $value) {
    if ($window.Resources.Contains($key)) { $window.Resources.Remove($key) }
    $window.Resources.Add($key, $value)
}
function Set-Theme([bool]$dark) {
    $script:Dark = $dark
    $t = if ($dark) { $Themes.dark } else { $Themes.light }
    foreach ($k in $t.Keys) { if ($k -ne 'WinBgSolid') { Set-Res $k (New-Brush $t[$k]) } }
    # 選取中的軟體方塊：由上往下淡出
    foreach ($p in 'Acc', 'Bad') {
        $g = New-Object System.Windows.Media.LinearGradientBrush ((ConvertTo-Color $t["${p}Soft"]), (ConvertTo-Color $t.Pane), 90); $g.Freeze()
        Set-Res "${p}Tile" $g
    }
    Set-Res 'WinBg' $(if ($script:Mica) { [System.Windows.Media.Brushes]::Transparent } else { New-Brush $t.WinBgSolid })
    if ($script:Hwnd -ne [IntPtr]::Zero) {
        $v = [int]$dark
        [void][Native.Dwm]::DwmSetWindowAttribute($script:Hwnd, 20, [ref]$v, 4)    # 標題列深色
    }
    $ui.ThemeIcon.Text = [string][char]$(if ($dark) { 0xE706 } else { 0xE708 })
    $ui.ThemeText.Text = if ($dark) { '切換成亮色' } else { '切換成深色' }
}

$sysDark = (Get-ItemProperty 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize' -Name AppsUseLightTheme -ErrorAction SilentlyContinue).AppsUseLightTheme -eq 0
Set-Theme $sysDark

# Windows 11 22H2 以上：Mica 半透明背景
$window.Add_SourceInitialized({
    $script:Hwnd = (New-Object System.Windows.Interop.WindowInteropHelper $window).Handle
    if ($OsBuild -ge 22621) {
        try {
            $src = [System.Windows.Interop.HwndSource]::FromHwnd($script:Hwnd)
            $src.CompositionTarget.BackgroundColor = [System.Windows.Media.Colors]::Transparent
            $m = New-Object Native.Dwm+MARGINS; $m.l = -1; $m.r = -1; $m.t = -1; $m.b = -1
            [void][Native.Dwm]::DwmExtendFrameIntoClientArea($script:Hwnd, [ref]$m)
            $v = 2
            if ([Native.Dwm]::DwmSetWindowAttribute($script:Hwnd, 38, [ref]$v, 4) -eq 0) { $script:Mica = $true }
        } catch { $script:Mica = $false }
    }
    Set-Theme $script:Dark
})

# ---------------- 小工具 ----------------
$P = @{
    Fg   = [System.Windows.Controls.TextBlock]::ForegroundProperty
    Bg   = [System.Windows.Controls.Border]::BackgroundProperty
    Line = [System.Windows.Controls.Border]::BorderBrushProperty
    CBg  = [System.Windows.Controls.Control]::BackgroundProperty
    CFg  = [System.Windows.Controls.Control]::ForegroundProperty
    CLine = [System.Windows.Controls.Control]::BorderBrushProperty
    Run  = [System.Windows.Documents.TextElement]::ForegroundProperty
}
$Clear = [System.Windows.Media.Brushes]::Transparent
function Set-Ref($el, $prop, [string]$key) { $el.SetResourceReference($prop, $key) }
function Set-Dock($el, [string]$side) { [System.Windows.Controls.DockPanel]::SetDock($el, $side) }
function New-Text([string]$text, [double]$size = 14, [string]$fg = 'Ink', [string]$weight = 'Normal') {
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $text; $t.FontSize = $size; $t.FontWeight = [System.Windows.FontWeights]::$weight
    $t.VerticalAlignment = 'Center'; $t.TextTrimming = 'CharacterEllipsis'
    Set-Ref $t $P.Fg $fg
    return $t
}
function New-Icon([int]$code, [double]$size = 17, [string]$fg = 'Ink3') {
    $t = New-Text ([string][char]$code) $size $fg
    $t.FontFamily = $window.Resources['Icons']; $t.HorizontalAlignment = 'Center'
    return $t
}
function New-Circle([double]$size) {
    $b = New-Object System.Windows.Controls.Border
    $b.Width = $size; $b.Height = $size; $b.CornerRadius = $size / 2; $b.VerticalAlignment = 'Center'
    return $b
}
function Show-If($el, [bool]$on) { $el.Visibility = if ($on) { 'Visible' } else { 'Collapsed' } }

# ---------------- 狀態 ----------------
$script:Page       = 1              # 1 安裝軟體、2 系統設定、3 清除與重設、'update' 軟體更新
$script:Mode       = 'pick'         # pick 選擇中、confirm 等確認、run 執行中、done 跑完
$script:Sel        = @{}            # 項目 Id -> 是否選取
$script:Cells      = @{}            # 項目 Id -> 畫面元件
$script:Updates    = @()            # 掃描到的更新
$script:Scanned    = $false
$script:Scanning   = $false
$script:Running    = $false
$script:Done       = $false
$script:LogFile    = $null
$script:Steps      = @()
$script:Counts     = @{ ok = 0; warn = 0; err = 0 }
$UserName = $meName.Split('\')[-1]

$PageInfo = @{
    1 = @{ Title = '安裝軟體';   Icon = 0xE896; Sub = '點一下選取，已經安裝的會自動略過' }
    2 = @{ Title = '系統設定';   Icon = 0xE713; Sub = '套用到目前登入的帳號' }
    3 = @{ Title = '清除與重設'; Icon = 0xE74D; Sub = "會刪除 $UserName 的資料，執行前會再確認一次" }
    'update' = @{ Title = '軟體更新'; Icon = 0xE895; Sub = '找出這台電腦上有新版的軟體，選好之後一次更新' }
}

function Test-Installed([string]$id) {
    switch ($id) {
        'office'       { return (Test-Path (Join-Path $OfficeRoot 'WINWORD.EXE')) }
        'quicksupport' { return (Test-Path $QsExe) }
        default        { if ($Apps.ContainsKey($id)) { return [bool](Get-FirstExisting $Apps[$id].Paths) } }
    }
    return $false
}
function Test-Blocked($item) { return [bool]($item.UserData -and -not $SameUser) }
function Get-PageItems($page) { if ("$page" -eq 'update') { return @($script:Updates) } else { return @($Catalog | Where-Object { $_.Cat -eq $page -or $_.Also -eq $page } | Sort-Object { $_.Order }) } }
function Get-Picked($items) { return @($items | Where-Object { $script:Sel[$_.Id] }) }
function Get-Queue { if ("$script:Page" -eq 'update') { return @(Get-Picked $script:Updates) } else { return @(Get-Picked @($Catalog | Sort-Object { $_.Order })) } }

# ---------------- 左：分類、快速選擇 ----------------
$ui.PcName.Text = $env:COMPUTERNAME
$ui.PcInfo.Text = "$UserName`n$OsName"
$net = [System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()
$ui.Foot.Text = $(if ($net) { '網路已連線' } else { '沒有網路，無法安裝和更新' }) + "`n工具版本 " + $(if ($env:OCS_VERSION) { $env:OCS_VERSION } else { '本機測試版' })

$NavCells = @{}
foreach ($k in 1, 2, 3, 'update') {
    $b = New-Object System.Windows.Controls.Button; $b.Style = $window.Resources['Nav']; $b.Tag = $k
    $dp = New-Object System.Windows.Controls.DockPanel
    $ic = New-Icon $PageInfo[$k].Icon 17 'Ink2'; $ic.Width = 20; $ic.TextAlignment = 'Center'; Set-Dock $ic 'Left'
    $ct = New-Text '' 12 'Ink3'; Set-Dock $ct 'Right'
    $lb = New-Text $PageInfo[$k].Title 14 'Ink2'; $lb.Margin = '13,0,0,0'
    foreach ($e in $ic, $ct, $lb) { [void]$dp.Children.Add($e) }
    $b.Content = $dp
    [void]$ui.NavPanel.Children.Add($b)
    $NavCells[$k] = @{ Button = $b; Icon = $ic; Count = $ct; Label = $lb }
    $b.Add_Click({ param($s, $e) Set-Page $s.Tag })
}
$QuickCells = @{}
foreach ($q in @{ Key = 'new'; Label = '新電腦安裝' }, @{ Key = 'handover'; Label = '交機清除' }) {
    $b = New-Object System.Windows.Controls.Button; $b.Style = $window.Resources['Outline']; $b.Content = $q.Label; $b.Tag = $q.Key; $b.Margin = '0,0,0,7'
    [void]$ui.QuickPanel.Children.Add($b)
    $QuickCells[$q.Key] = $b
    $b.Add_Click({ param($s, $e) Set-Preset $s.Tag; Set-Page $(if ($s.Tag -eq 'new') { 1 } else { 3 }) })
}

# ---------------- 中：項目 ----------------
# 圓形勾選記號
function New-Mark {
    $m = New-Circle 22; $m.BorderThickness = 1.5
    $m.Child = New-Icon 0xE73E 11 'AccInk'
    return $m
}
function New-Cell($item, [string]$kind, [string]$sub, [string]$tone) {
    $b = New-Object System.Windows.Controls.Button; $b.Style = $window.Resources[$kind]; $b.Tag = $item.Id
    $ic = New-Icon $(if ($item.Icon) { $item.Icon } else { 0xE74C }) $(if ($kind -eq 'Tile') { 21 } else { 17 })
    $mk = New-Mark
    $nm = $(if ($item.Label) { $item.Label } else { $item.Name })
    $lb = New-Text $nm 14 'Ink' 'SemiBold'; $sb = New-Text $sub 12 'Ink3'; $sb.Margin = '0,2,0,0'
    $tx = New-Object System.Windows.Controls.StackPanel
    [void]$tx.Children.Add($lb); [void]$tx.Children.Add($sb)
    if ($kind -eq 'Tile') {
        $g = New-Object System.Windows.Controls.Grid
        $ic.HorizontalAlignment = 'Left'; $ic.VerticalAlignment = 'Top'
        $mk.HorizontalAlignment = 'Right'; $mk.VerticalAlignment = 'Top'
        $tx.VerticalAlignment = 'Bottom'
        foreach ($e in $ic, $mk, $tx) { [void]$g.Children.Add($e) }
    } else {
        $g = New-Object System.Windows.Controls.DockPanel
        $ic.Width = 22; $ic.TextAlignment = 'Center'; Set-Dock $ic 'Left'; Set-Dock $mk 'Right'
        $tx.Margin = '13,0,10,0'; $tx.VerticalAlignment = 'Center'
        foreach ($e in $ic, $mk, $tx) { [void]$g.Children.Add($e) }
    }
    $b.Content = $g
    $b.ToolTip = $(if ($item.Tip) { $item.Tip } else { "$nm`n$($item.Id)" })
    [System.Windows.Automation.AutomationProperties]::SetName($b, $nm)
    $b.Add_Click({ param($s, $e) $script:Sel[$s.Tag] = -not $script:Sel[$s.Tag]; Update-All })
    # 同一個項目可能出現在兩頁，各有自己的畫面元件，共用選取狀態
    $key = if ($script:Cells.ContainsKey($item.Id)) { "$($item.Id)#2" } else { $item.Id }
    $script:Cells[$key] = @{ Id = $item.Id; Button = $b; Icon = $ic; Mark = $mk; Kind = $kind; Tone = $tone }
    return $b
}
function Update-Cell([string]$id) {
    $c = $script:Cells[$id]; $on = [bool]$script:Sel[$c.Id]; $t = $c.Tone
    Set-Ref $c.Icon $P.Fg $(if ($on) { $t } else { 'Ink3' })
    if ($on) { Set-Ref $c.Mark $P.Bg $t } else { $c.Mark.Background = $Clear }
    $c.Mark.BorderThickness = if ($on) { 0 } else { 1.5 }; Set-Ref $c.Mark $P.Line 'Line2'
    Set-Ref $c.Mark.Child $P.Fg "${t}Ink"
    $c.Mark.Child.Visibility = if ($on) { 'Visible' } else { 'Hidden' }
    if ($c.Kind -eq 'Tile') {
        Set-Ref $c.Button $P.CBg $(if ($on) { "${t}Tile" } else { 'Pane' })
        Set-Ref $c.Button $P.CLine $(if ($on) { "${t}Line" } else { 'Line' })
    }
}
# 視窗變窄時減少欄數，文字才不會被切掉
$script:Grids = New-Object System.Collections.ArrayList
function Set-Columns {
    $w = $ui.Pages.ActualWidth
    if ($w -le 0) { return }
    foreach ($g in $script:Grids) { $g.Grid.Columns = if ($g.Kind -eq 'Tile') { if ($w -lt 560) { 2 } else { 3 } } elseif ($w -lt 560) { 1 } else { 2 } }
}
$ui.Pages.Add_SizeChanged({ Set-Columns })
# 一組項目：上面是標題和「全選」，下面是方塊或兩欄清單
function Add-Group($panel, $items, [string]$kind, [string]$tone, [string]$title = '', [string]$note = '') {
    $hd = New-Object System.Windows.Controls.DockPanel; $hd.Margin = '0,0,0,6'
    $lk = New-Object System.Windows.Controls.Button; $lk.Style = $window.Resources['Link']; Set-Dock $lk 'Right'
    Set-Ref $lk $P.CFg $tone
    [void]$hd.Children.Add($lk)
    if ($title) { $h = New-Text $title 15 'Ink' 'SemiBold'; $h.Margin = '0,0,10,0'; Set-Dock $h 'Left'; [void]$hd.Children.Add($h) }
    $nt = New-Text $note 12.5 'Ink3'; [void]$hd.Children.Add($nt)
    [void]$panel.Children.Add($hd)
    $grid = New-Object System.Windows.Controls.Primitives.UniformGrid
    if ($kind -eq 'Tile') { $grid.Columns = 3; $grid.Margin = '-5,0,-5,26' } else { $grid.Columns = 2; $grid.Margin = '0,0,-26,26' }
    foreach ($it in $items) {
        $sub = if ($it.New) { "$($it.Version) → $($it.New)" } else { $it.Sub }
        if ($it.Cat -eq 1) {
            $has = Test-Installed $it.Id
            $sub = if ($it.Id -eq 'quicksupport') { if ($has) { '已在桌面，會換成最新版' } else { '下載到桌面' } } elseif ($has) { '已安裝，會略過' } else { '未安裝' }
        }
        $blocked = Test-Blocked $it
        if ($blocked) { $sub = '需要用本人帳號登入' }
        $cell = New-Cell $it $kind $sub $tone
        $cell.IsEnabled = -not $blocked
        [void]$grid.Children.Add($cell)
    }
    [void]$panel.Children.Add($grid)
    [void]$script:Grids.Add(@{ Grid = $grid; Kind = $kind })
    Set-Columns
    $grp = @{ Items = $items; Link = $lk; Note = $(if (-not $title) { $nt } else { $null }) }
    $lk.Tag = $grp
    $lk.Add_Click({ param($s, $e)
        $can = @($s.Tag.Items | Where-Object { -not (Test-Blocked $_) })
        $all = @(Get-Picked $can).Count -eq $can.Count
        foreach ($i in $can) { $script:Sel[$i.Id] = -not $all }
        Update-All
    })
    return $grp
}

$PagePanels = @{}
$script:Groups = @{}
foreach ($k in 1, 2, 3, 'update') {
    $sp = New-Object System.Windows.Controls.StackPanel
    [void]$ui.Pages.Children.Add($sp)
    $PagePanels[$k] = $sp
    $script:Groups["$k"] = @()
}
$script:Groups['1'] = @(Add-Group $PagePanels[1] (Get-PageItems 1) 'Tile' 'Acc')
$script:Groups['2'] = @(Add-Group $PagePanels[2] (Get-PageItems 2) 'Row' 'Acc')
$script:Groups['3'] = @(Add-Group $PagePanels[3] (Get-PageItems 3) 'Row' 'Bad')
if (-not $SameUser) {
    $ui.BannerText.Text = "桌面登入的是 $deskUser，但工具是用 $meName 的權限執行，所以會動到使用者資料的項目已停用。請用本人的管理員帳號登入後再執行。"
}

# ---------------- 更新畫面 ----------------
function Set-Preset([string]$preset) {
    foreach ($i in $Catalog) { $script:Sel[$i.Id] = (($i.Presets -split ',') -contains $preset) -and -not (Test-Blocked $i) }
}
function Set-Page($page) {
    if ($script:Running) { return }
    $script:Page = $page; $script:Mode = 'pick'
    $ui.PickView.ScrollToTop()
    Update-All
}

function Update-All {
    if ($script:Mode -eq 'confirm') { $script:Mode = 'pick' }
    $upd = "$script:Page" -eq 'update'
    $busy = $script:Mode -eq 'run'
    foreach ($id in $script:Cells.Keys) { Update-Cell $id }
    foreach ($k in $NavCells.Keys) {
        $c = $NavCells[$k]; $on = "$k" -eq "$script:Page"; $items = @(Get-PageItems $k)
        $c.Button.IsEnabled = -not $busy
        if ($on) { Set-Ref $c.Button $P.CBg 'NavOn' } else { $c.Button.Background = $Clear }
        Set-Ref $c.Icon $P.Fg $(if (-not $on) { 'Ink2' } elseif ("$k" -eq '3') { 'Bad' } else { 'Acc' })
        Set-Ref $c.Label $P.Fg $(if ($on) { 'Ink' } else { 'Ink2' })
        $c.Label.FontWeight = if ($on) { 'SemiBold' } else { 'Normal' }
        $c.Count.Text = if ($items.Count) { "$(@(Get-Picked $items).Count)/$($items.Count)" } else { '' }
        Show-If $PagePanels[$k] $on
    }
    $now = @(Get-Picked $Catalog | ForEach-Object { $_.Id })
    foreach ($k in $QuickCells.Keys) {
        $want = @($Catalog | Where-Object { (($_.Presets -split ',') -contains $k) -and -not (Test-Blocked $_) } | ForEach-Object { $_.Id })
        $on = $want.Count -gt 0 -and $want.Count -eq $now.Count -and @($want | Where-Object { $now -notcontains $_ }).Count -eq 0
        $b = $QuickCells[$k]; $b.IsEnabled = -not $busy
        if ($on) { Set-Ref $b $P.CBg 'AccSoft' } else { $b.Background = $Clear }
        Set-Ref $b $P.CLine $(if ($on) { 'Acc' } else { 'Line2' }); Set-Ref $b $P.CFg $(if ($on) { 'Acc' } else { 'Ink' })
    }
    foreach ($g in $script:Groups["$script:Page"]) {
        $can = @($g.Items | Where-Object { -not (Test-Blocked $_) }); $n = @(Get-Picked $g.Items).Count
        $g.Link.Content = if ($can.Count -and $n -eq $can.Count) { '全部取消' } else { '全選' }
        $g.Link.IsEnabled = $can.Count -gt 0
        if ($g.Note) { $g.Note.Text = "已選 $n 項" }
    }
    $ui.PageTitle.Text = $PageInfo[$script:Page].Title
    if (-not $upd) { $ui.PageSub.Text = $PageInfo[$script:Page].Sub } else { $ui.PageSub.Text = $script:ScanText }
    Show-If $ui.BtnScan $upd
    Show-If $ui.ScanBar ($upd -and $script:Scanning)
    Show-If $ui.Banner (-not $SameUser -and -not $upd)
    Show-If $ui.PickView ($script:Mode -in 'pick', 'confirm')
    Show-If $ui.RunView ($script:Mode -in 'run', 'done')
    Show-If $ui.BtnLastLog ($script:Mode -eq 'pick' -and $script:LogFile)
    if ($script:Mode -eq 'pick') { Show-Queue }
    Update-Go
}

# ---------------- 右：執行單 ----------------
function New-StepRow([int]$n, [string]$label, [string]$time) {
    $g = New-Object System.Windows.Controls.Grid; $g.Height = 34
    # 編號之間的連接線：這一列的上緣，加上前一列的下緣
    if ($n -gt 1) {
        $prev = $ui.QPanel.Children[$ui.QPanel.Children.Count - 1]
        foreach ($x in @($g, 'Top'), @($prev, 'Bottom')) {
            $ln = New-Object System.Windows.Shapes.Rectangle
            $ln.Width = 1; $ln.Height = 6; $ln.HorizontalAlignment = 'Left'; $ln.VerticalAlignment = $x[1]; $ln.Margin = '10,0,0,0'
            Set-Ref $ln ([System.Windows.Shapes.Shape]::FillProperty) 'Line2'
            [void]$x[0].Children.Add($ln)
        }
    }
    $dp = New-Object System.Windows.Controls.DockPanel
    $dot = New-Object System.Windows.Controls.Grid; $dot.Width = 20; $dot.Height = 20; $dot.VerticalAlignment = 'Center'; Set-Dock $dot 'Left'
    $tm = New-Text $time 12 'Ink3'; $tm.Margin = '8,0,0,0'; Set-Dock $tm 'Right'
    $lb = New-Text $label 13.5 'Ink'; $lb.Margin = '12,0,0,0'
    foreach ($e in $dot, $tm, $lb) { [void]$dp.Children.Add($e) }
    [void]$g.Children.Add($dp); [void]$ui.QPanel.Children.Add($g)
    $row = @{ N = $n; Dot = $dot; Time = $tm; Label = $lb; Start = $null; Seg = $null }
    Set-StepState $row 'wait'
    return $row
}
function Set-StepState($row, [string]$state, [string]$time = $null) {
    $row.Dot.Children.Clear()
    $c = New-Circle 20
    switch ($state) {
        'wait' {
            $c.BorderThickness = 1.5; Set-Ref $c $P.Line 'Line2'; Set-Ref $c $P.Bg 'SheetPane'
            $c.Child = New-Text "$($row.N)" 10 'Ink3'; $c.Child.HorizontalAlignment = 'Center'
        }
        'now' {
            # 轉圈
            Set-Ref $c $P.Bg 'SheetPane'
            foreach ($a in @('Well', 100), @('Acc', 2.2)) {
                $e = New-Object System.Windows.Shapes.Ellipse; $e.StrokeThickness = 2.5
                Set-Ref $e ([System.Windows.Shapes.Shape]::StrokeProperty) $a[0]
                $e.StrokeDashArray = New-Object System.Windows.Media.DoubleCollection (, [double[]]@($a[1], 100))
                if ($a[0] -eq 'Acc') {
                    $e.RenderTransformOrigin = '0.5,0.5'; $rt = New-Object System.Windows.Media.RotateTransform; $e.RenderTransform = $rt
                    $an = New-Object System.Windows.Media.Animation.DoubleAnimation 0, 360, ([TimeSpan]::FromMilliseconds(900))
                    $an.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
                    $rt.BeginAnimation([System.Windows.Media.RotateTransform]::AngleProperty, $an)
                }
                [void]$row.Dot.Children.Add($e)
            }
        }
        default {
            $m = @{ ok = @('Acc', 0xE73E); warn = @('Warn', 0xE7BA); err = @('Bad', 0xE711) }[$state]
            Set-Ref $c $P.Bg "$($m[0])Soft"; $c.Child = New-Icon $m[1] 10 $m[0]
        }
    }
    if ($state -eq 'now') { $row.Dot.Children.Insert(0, $c) } else { [void]$row.Dot.Children.Add($c) }
    if ($null -ne $time -and $time -ne '') { $row.Time.Text = $time }
    $row.Label.FontWeight = if ($state -eq 'now') { 'SemiBold' } else { 'Normal' }
    Set-Ref $row.Label $P.Fg $(if ($state -eq 'wait' -and $script:Running) { 'Ink3' } else { 'Ink' })
    if ($row.Seg) {
        Set-Ref $row.Seg $P.Bg @{ wait = 'Well'; now = 'Acc'; ok = 'Acc'; warn = 'WarnBar'; err = 'Bad' }[$state]
        $row.Seg.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
        if ($state -eq 'now') {
            $an = New-Object System.Windows.Media.Animation.DoubleAnimation 0.25, 0.8, ([TimeSpan]::FromMilliseconds(700))
            $an.AutoReverse = $true; $an.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
            $row.Seg.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $an)
        }
    }
}
# 選擇中：列出已選的項目
function Show-Queue {
    $q = @(Get-Queue); $upd = "$script:Page" -eq 'update'
    $ui.QPanel.Children.Clear(); $script:Steps = @()
    $ui.QTitle.Text = '執行單'
    $mins = 0; $i = 0
    foreach ($x in $q) {
        $i++; $mins += [int]$x.Est
        [void](New-StepRow $i $(if ($x.Label) { $x.Label } else { $x.Name }) $(if ($x.Est) { "$($x.Est) 分" } else { '' }))
    }
    $ui.QSub.Text = if (-not $q.Count) { '還沒有選擇項目' } elseif ($upd) { "$($q.Count) 個軟體，由上往下更新" } else { "$($q.Count) 項，大約 $mins 分鐘，由上往下執行" }
}
# 執行單下方的按鈕
function Update-Go {
    $m = $script:Mode; $q = @(Get-Queue); $upd = "$script:Page" -eq 'update'
    $clean = -not $upd -and @($q | Where-Object { $_.Cat -eq 3 }).Count -gt 0
    Show-If $ui.GoAsk ($m -eq 'confirm'); Show-If $ui.BtnCancel ($m -eq 'confirm')
    Show-If $ui.BtnGo ($m -in 'pick', 'confirm')
    Show-If $ui.BtnStop ($m -eq 'run'); Show-If $ui.BtnLogs ($m -eq 'done'); Show-If $ui.BtnBack ($m -eq 'done')
    $tone = if ($m -eq 'confirm' -and $clean) { 'Bad' } else { 'Acc' }
    Set-Ref $ui.BtnGo $P.CBg $tone; Set-Ref $ui.BtnGo $P.CFg "${tone}Ink"
    $ui.BtnGo.IsEnabled = $q.Count -gt 0 -and -not $script:Scanning
    if ($m -eq 'confirm') {
        $ui.BtnGo.Content = if ($upd) { "確定更新 $($q.Count) 個" } else { "確定執行 $($q.Count) 項" }
        if ($upd) {
            $ui.GoAsk.Text = '更新時可能會關閉正在使用的軟體，請先儲存工作。VLC、7-Zip 必要時會先移除舊版再裝新版。'; Set-Ref $ui.GoAsk $P.Fg 'Ink2'
        } else {
            $ask = "會清除 $UserName 的資料，並強制關閉 Chrome 和 Edge，請先儲存工作。"
            if ($script:Sel['desktopfiles']) {
                $df = Get-DesktopFiles
                if ($df.Blocked) { $ask += "$($df.Blocked)，所以桌面檔案不會清除。" }
                elseif ($df.Items.Count) { $ask += "包括桌面上的 $($df.Items.Count) 個檔案和資料夾：$((@($df.Items | Select-Object -First 3) | ForEach-Object { $_.Name }) -join '、')$(if ($df.Items.Count -gt 3) { '…' })。" }
            }
            $ui.GoAsk.Text = $ask + $(if ($script:Sel['recyclebin']) { '資源回收筒清空後無法復原。' }); Set-Ref $ui.GoAsk $P.Fg 'Bad'
        }
    } else { $ui.BtnGo.Content = if ($upd) { '開始更新' } else { '開始執行' } }
}

# ---------------- 確認卡片 ----------------
$script:SheetYes = $null
$script:SheetNo  = $null
function Show-Sheet([string]$Title, [string]$Text, [string]$Detail = '', [string]$Yes = '確定', [string]$No = '',
                    [string]$Kind = 'warn', [scriptblock]$OnYes = $null, [scriptblock]$OnNo = $null) {
    $ui.SheetTitle.Text = $Title; $ui.SheetText.Text = $Text; $ui.SheetDetail.Text = $Detail
    Show-If $ui.SheetDetailBox ([bool]$Detail)
    $ui.SheetYes.Content = $Yes; $ui.SheetNo.Content = $No
    Show-If $ui.SheetNo ([bool]$No)
    $k = @{ warn = @(0xE7BA, 'Warn'); info = @(0xE946, 'Acc'); ok = @(0xE73E, 'Acc'); danger = @(0xE7BA, 'Bad') }[$Kind]
    $ui.SheetIcon.Text = [string][char]$k[0]
    Set-Ref $ui.SheetIcon $P.Fg $k[1]; Set-Ref $ui.SheetIconBg $P.Bg "$($k[1])Soft"
    $tone = if ($Kind -eq 'danger' -and $No) { 'Bad' } else { 'Acc' }
    Set-Ref $ui.SheetYes $P.CBg $tone; Set-Ref $ui.SheetYes $P.CFg "${tone}Ink"
    $script:SheetYes = $OnYes; $script:SheetNo = $OnNo
    $ui.Sheet.Visibility = 'Visible'
    [void]$ui.SheetYes.Focus()
}
$ui.SheetYes.Add_Click({ $ui.Sheet.Visibility = 'Collapsed'; $cb = $script:SheetYes; $script:SheetYes = $null; if ($cb) { & $cb } })
$ui.SheetNo.Add_Click({  $ui.Sheet.Visibility = 'Collapsed'; $cb = $script:SheetNo;  $script:SheetNo  = $null; if ($cb) { & $cb } })

# ---------------- 軟體更新：掃描 ----------------
$script:ScanText = $PageInfo['update'].Sub
$ScanWorker = {
    param($Root)
    $ProgressPreference = 'SilentlyContinue'
    try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }
    . (Join-Path $Root 'modules\common.ps1')
    . (Join-Path $Root 'modules\install.ps1')
    . (Join-Path $Root 'modules\update.ps1')
    Get-AppUpdates
}

function Start-Scan {
    if ($script:Scanning -or $script:Running) { return }
    $script:Scanning = $true
    Clear-Updates
    $script:ScanText = '正在檢查這台電腦的軟體，大約需要半分鐘…'
    $ui.ScanBar.IsIndeterminate = $true; $ui.BtnScan.IsEnabled = $false
    Update-All

    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    # 掃描用自己的訊息佇列，不要混進執行紀錄
    $rs.SessionStateProxy.SetVariable('sync', [hashtable]::Synchronized(@{ Queue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]' }))
    $script:ScanPS = [powershell]::Create(); $script:ScanPS.Runspace = $rs
    [void]$script:ScanPS.AddScript($ScanWorker.ToString()).AddArgument($Root)
    $script:ScanHandle = $script:ScanPS.BeginInvoke()
}
function Clear-Updates {
    foreach ($u in $script:Updates) { $script:Cells.Remove($u.Id); $script:Sel.Remove($u.Id) }
    $script:Updates = @(); $script:Groups['update'] = @()
    $PagePanels['update'].Children.Clear()
}
function Complete-Scan {
    $script:Scanning = $false; $script:Scanned = $true
    $ui.ScanBar.IsIndeterminate = $false; $ui.BtnScan.IsEnabled = $true; $ui.BtnScan.Content = '重新檢查'
    $r = $null
    try { $r = @($script:ScanPS.EndInvoke($script:ScanHandle))[-1] } catch { $r = @{ Error = $_.Exception.Message; Items = @() } }
    try { $script:ScanPS.Runspace.Close(); $script:ScanPS.Dispose() } catch { }
    if (-not $r) { $r = @{ Error = '沒有收到檢查結果。'; Items = @() } }
    $script:Updates = @($r.Items)
    foreach ($u in $script:Updates) { $script:Sel[$u.Id] = [bool]$u.On }
    $main = @($script:Updates | Where-Object { $_.On }); $other = @($script:Updates | Where-Object { -not $_.On })
    if ($main.Count)  { $script:Groups['update'] += Add-Group $PagePanels['update'] $main 'Row' 'Acc' '常用軟體' }
    if ($other.Count) { $script:Groups['update'] += Add-Group $PagePanels['update'] $other 'Row' 'Acc' '其他元件' '開發工具、系統元件，需要時再選' }
    $script:ScanText = if ($r.Error) { "檢查失敗：$($r.Error)" } elseif ($script:Updates.Count) { "找到 $($script:Updates.Count) 個可以更新的軟體" } else { '檢查完成，沒有找到需要更新的軟體' }
    if ($script:Mode -in 'pick', 'confirm') { Update-All }
}

# ---------------- 執行 ----------------
$LogLevels = @{ head = 'Ink'; ok = 'Acc'; warn = 'Warn'; err = 'Bad'; dim = 'Ink2'; info = 'Ink2' }
$LogFont = New-Object System.Windows.Media.FontFamily 'Cascadia Mono, Consolas, Microsoft JhengHei UI'
function Write-UiLog([string]$msg, [string]$level = 'info') {
    $time = '{0:HH:mm:ss}' -f (Get-Date)
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.TextWrapping = 'Wrap'; $tb.FontSize = 12.5; $tb.FontFamily = $LogFont
    $tb.Margin = if ($level -eq 'head') { '0,9,0,2' } else { '0,1,0,1' }
    $r0 = New-Object System.Windows.Documents.Run "$time  "; $r0.SetResourceReference($P.Run, 'Ink3')
    $r1 = New-Object System.Windows.Documents.Run ($msg -replace '^▶ ', ''); $r1.SetResourceReference($P.Run, $LogLevels[$level])
    if ($level -eq 'head') { $r1.FontWeight = 'SemiBold' }
    [void]$tb.Inlines.Add($r0); [void]$tb.Inlines.Add($r1)
    [void]$ui.LogPanel.Children.Add($tb)
    while ($ui.LogPanel.Children.Count -gt 800) { $ui.LogPanel.Children.RemoveAt(0) }
    $ui.LogScroll.ScrollToEnd()
    if ($script:Running -and $level -in 'dim', 'info' -and $msg.Trim()) { $ui.LiveSub.Text = $msg.Trim() }
    if ($script:LogFile) {
        try { [IO.File]::AppendAllText($script:LogFile, "$time  $msg`r`n", (New-Object System.Text.UTF8Encoding $false)) } catch { }
    }
}
function Update-Nums {
    if (-not $script:StartTime) { return }
    $c = $script:Counts
    $ui.LiveNums.Text = "完成 $($c.ok)　　注意 $($c.warn)　　失敗 $($c.err)　　已花 {0:mm\:ss}" -f ((Get-Date) - $script:StartTime)
}
# 背景工作決定好實際順序後，執行單換成真正的步驟
function Set-Plan($labels) {
    $ui.QPanel.Children.Clear(); $ui.Meter.Children.Clear(); $script:Steps = @()
    $i = 0
    foreach ($l in $labels) {
        $i++
        $seg = New-Object System.Windows.Controls.Border; $seg.CornerRadius = 3; $seg.Margin = '2,0,2,0'; Set-Ref $seg $P.Bg 'Well'
        [void]$ui.Meter.Children.Add($seg)
        $row = New-StepRow $i $l ''; $row.Seg = $seg
        $script:Steps += $row
    }
}

# ---------------- 背景工作 ----------------
$Worker = {
    param($ids, $Root, $updates)
    $ErrorActionPreference = 'Continue'
    $ProgressPreference    = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    try { [Console]::OutputEncoding = [Text.Encoding]::UTF8 } catch { }

    . (Join-Path $Root 'modules\catalog.ps1')
    . (Join-Path $Root 'modules\common.ps1')
    . (Join-Path $Root 'modules\install.ps1')
    . (Join-Path $Root 'modules\clean.ps1')
    . (Join-Path $Root 'modules\settings.ps1')
    . (Join-Path $Root 'modules\update.ps1')

    $script:NeedReboot = $false
    $script:RanExplorerReset = $false
    Initialize-Run

    $steps = @($Catalog | Where-Object { $ids -contains $_.Id } | Sort-Object { $_.Order })
    # 清除或工作列設定後要重新啟動檔案總管，放在「整理桌面」之前
    $plan = @()
    $restart = @{ Id = 'restartexplorer'; Cat = 2; Label = '重新啟動檔案總管'; Func = 'Restart-ExplorerShell' }
    $needRestart = @($steps | Where-Object { $_.Explorer }).Count -gt 0
    foreach ($s in $steps) {
        if ($needRestart -and $s.Order -ge 90) { $plan += $restart; $needRestart = $false }
        $plan += $s
    }
    if ($needRestart) { $plan += $restart }
    if ($updates) {
        foreach ($u in $updates) { $plan += @{ Id = 'update'; Cat = 4; Label = $u.Name; Func = 'Update-App'; Arg = $u } }
        $plan += @{ Id = 'confirmupdates'; Cat = 4; Label = '再檢查一次版本'; Func = 'Confirm-Updates' }
    }
    Send @{ T = 'plan'; Labels = @($plan | ForEach-Object { $_.Label }) }

    $summary = @()
    for ($i = 0; $i -lt $plan.Count; $i++) {
        if ($sync.Stop) { Log '已停止，剩下的項目沒有執行。' 'warn'; break }
        $s = $plan[$i]
        Send @{ T = 'progress'; N = $i; Total = $plan.Count; Text = $s.Label }
        Log ("▶ {0}｜{1}" -f $CatalogCategories[$s.Cat], $s.Label) 'head'
        $script:StepWarn = 0; $script:StepErr = 0
        try { if ($s.Arg) { & $s.Func $s.Arg } else { & $s.Func } } catch { Fail $_.Exception.Message }
        if ($s.Id -eq 'explorer') { $script:RanExplorerReset = $true }
        $st = if ($script:StepErr) { '失敗' } elseif ($script:StepWarn) { '注意' } else { '完成' }
        $summary += @{ Label = $s.Label; Status = $st }
        Send @{ T = 'stepdone'; N = $i; Status = $st }
    }
    # 不留任何排程工作、暫存檔；關閉工具後、重新開機都不會再執行任何東西
    Log '▶ 清除暫存檔與暫時的排程工作' 'head'
    try { Complete-Run; Ok '已清除，工具關閉後不會在背景執行任何東西' } catch { Warn $_.Exception.Message }
    Send @{ T = 'done'; Summary = $summary; NeedReboot = $script:NeedReboot; Total = $plan.Count; Stopped = [bool]$sync.Stop }
}

function Start-Work {
    $upd = "$script:Page" -eq 'update'
    $q = @(Get-Queue)
    if ($q.Count -eq 0 -or $script:Scanning) { return }
    $ids = if ($upd) { @() } else { @($q | ForEach-Object { $_.Id }) }
    $updates = if ($upd) { $q } else { $null }
    $logDir = Join-Path $Root 'logs'
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    $script:LogFile = Join-Path $logDir ('run-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
    $ui.LogPanel.Children.Clear(); $ui.Meter.Children.Clear()
    $script:CurIndex = 0; $script:Counts = @{ ok = 0; warn = 0; err = 0 }; $script:StartTime = Get-Date
    $ui.LiveKicker.Text = '準備中'; $ui.LiveTitle.Text = '馬上開始'; $ui.LiveSub.Text = ''
    $ui.QTitle.Text = '執行中'; $ui.BtnStop.IsEnabled = $true
    $script:Mode = 'run'; $script:Running = $true; $script:Done = $false
    Update-All; Update-Nums
    Write-UiLog "開始執行（$($q.Count) 個項目）　電腦：$env:COMPUTERNAME　使用者：$meName" 'info'

    $sync.Stop = $false; $sync.Question = $null; $sync.HasAnswer = $false
    $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
    $rs.SessionStateProxy.SetVariable('sync', $sync)
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($Worker.ToString()).AddArgument($ids).AddArgument($Root).AddArgument($updates)
    $script:PS = $ps; $script:RS = $rs
    $script:Handle = $ps.BeginInvoke()
}

function Complete-Work($msg) {
    $script:Done = $true; $script:Running = $false; $script:Mode = 'done'
    $c = $script:Counts
    $ui.LiveKicker.Text = if ($msg.Stopped) { '已停止' } else { '已完成' }
    $ui.LiveTitle.Text = if ($msg.Stopped) { "做完 $($c.ok + $c.warn + $c.err) 項後停止" } elseif ($c.err) { "有 $($c.err) 項失敗" } elseif ($c.warn) { "跑完了，$($c.warn) 項需要注意" } else { "$($script:Steps.Count) 項都完成了" }
    Write-UiLog "記錄檔：$script:LogFile" 'dim'
    $ui.LiveSub.Text = if ($c.err) { '可以只選失敗的項目再執行一次，已完成的會自動略過' } elseif ($c.warn) { '請看下方紀錄的說明' } else { '可以直接關閉視窗，不會留下任何背景程式' }
    $ui.QTitle.Text = '執行結果'; $ui.QSub.Text = "完成 $($c.ok)，注意 $($c.warn)，失敗 $($c.err)"
    Update-Nums
    try { $script:PS.Dispose(); $script:RS.Close() } catch { }
    Update-All
    if ($msg.NeedReboot -and -not $msg.Stopped) {
        Show-Sheet -Title '要現在重新開機嗎？' -Text '有些設定或更新要重新開機後才會完整生效。' `
            -Yes '立即重新開機' -No '稍後' -Kind 'info' -OnYes { Restart-Computer -Force }
    }
}

# ---------------- 計時器：接收背景訊息 ----------------
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(120)
$timer.Add_Tick({
    if ($sync.Question -and $ui.Sheet.Visibility -ne 'Visible') {
        $q = $sync.Question
        $sync.Question = $null
        Show-Sheet -Title $q.Title -Text $q.Text -Detail $q.Detail -Yes $q.Yes -No $q.No -Kind 'warn' `
            -OnYes { $sync.Answer = $true;  $sync.HasAnswer = $true } `
            -OnNo  { $sync.Answer = $false; $sync.HasAnswer = $true }
    }
    $m = $null; $n = 0
    while ($n -lt 200 -and $sync.Queue.TryDequeue([ref]$m)) {
        $n++
        switch ($m.T) {
            'log'  { Write-UiLog $m.Msg $m.Level }
            'plan' { Set-Plan $m.Labels }
            'progress' {
                $script:CurIndex = $m.N
                if ($m.N -lt $script:Steps.Count) {
                    $script:Steps[$m.N].Start = Get-Date
                    Set-StepState $script:Steps[$m.N] 'now' '進行中'
                    $script:Steps[$m.N].Label.BringIntoView()
                }
                $ui.LiveKicker.Text = '正在處理'; $ui.LiveTitle.Text = $m.Text; $ui.LiveSub.Text = ''
                $ui.QSub.Text = "第 $($m.N + 1) 項，共 $($m.Total) 項"
            }
            'stepdone' {
                $row = $script:Steps[$m.N]
                $state = @{ '完成' = 'ok'; '注意' = 'warn'; '失敗' = 'err' }[$m.Status]
                $script:Counts[$state]++
                Set-StepState $row $state $(if ($state -ne 'ok') { $m.Status } else { '{0:mm\:ss}' -f ((Get-Date) - $row.Start) })
            }
            'done' { Complete-Work $m }
        }
    }
    if ($script:Running) { Update-Nums }
    if ($script:Scanning -and $script:ScanHandle.IsCompleted) { Complete-Scan }
    # 背景工作意外結束（沒有送出 done）
    if ($script:Running -and -not $script:Done -and $script:Handle -and $script:Handle.IsCompleted -and $sync.Queue.IsEmpty) {
        foreach ($e in $script:PS.Streams.Error) { Write-UiLog "錯誤：$e" 'err' }
        $script:Counts.err++
        Complete-Work @{ Summary = @(); NeedReboot = $false; Stopped = $false }
        $ui.LiveTitle.Text = '執行時發生錯誤'; $ui.LiveSub.Text = '請儲存紀錄到桌面，查看下方的錯誤訊息'
    }
})

# ---------------- 按鈕 ----------------
$ui.BtnGo.Add_Click({
    if ($script:Mode -eq 'confirm') { Start-Work; return }
    $q = @(Get-Queue)
    # 清除資料、更新軟體：在執行單下方再確認一次
    if ("$script:Page" -eq 'update' -or @($q | Where-Object { $_.Cat -eq 3 }).Count -gt 0) { $script:Mode = 'confirm'; Update-Go }
    else { Start-Work }
})
$ui.BtnCancel.Add_Click({ $script:Mode = 'pick'; Update-Go })
$ui.BtnStop.Add_Click({
    $sync.Stop = $true
    $ui.BtnStop.IsEnabled = $false
    Write-UiLog '收到停止指令，做完目前這一項就停止…' 'warn'
})
$ui.BtnBack.Add_Click({
    $script:Mode = 'pick'
    if ("$script:Page" -eq 'update') { Start-Scan } else { Update-All }      # 更新過了，清單重新檢查
})
$ui.BtnScan.Add_Click({ Start-Scan })
$ui.BtnTheme.Add_Click({ Set-Theme (-not $script:Dark) })
# 工具用完會整個刪除，所以紀錄要另外存到桌面才會留下來
$saveLog = {
    $desk = [Environment]::GetFolderPath('Desktop')
    $dest = Join-Path $desk ('一鍵安裝紀錄-{0}-{1:yyyyMMdd-HHmmss}.txt' -f $env:COMPUTERNAME, (Get-Date))
    try {
        Copy-Item -LiteralPath $script:LogFile -Destination $dest -Force -ErrorAction Stop
        Show-Sheet -Title '已儲存到桌面' -Text (Split-Path $dest -Leaf) -Kind 'ok'
    } catch {
        Show-Sheet -Title '儲存失敗' -Text $_.Exception.Message -Kind 'danger'
    }
}
$ui.BtnLogs.Add_Click($saveLog)
$ui.BtnLastLog.Add_Click($saveLog)

$script:ForceClose = $false
$window.Add_Closing({ param($s, $e)
    if ($script:Running -and -not $script:ForceClose) {
        $e.Cancel = $true
        Show-Sheet -Title '還在執行中，確定要關閉嗎？' -Text '現在關閉可能會讓安裝或清除只做一半。已經開始的 Office 安裝視窗會自己跑完。' `
            -Yes '關閉' -No '繼續執行' -Kind 'danger' -OnYes { $script:ForceClose = $true; $sync.Stop = $true; $window.Close() }
    }
})

Update-All
$timer.Start()
[void]$window.ShowDialog()

# ---------------- 關閉視窗後：清乾淨並完整結束 ----------------
# 不管是正常跑完還是中途關閉，都清掉暫時的排程工作與暫存檔，並強制結束背景執行緒，不留任何東西在執行
try { Get-ScheduledTask -TaskName 'OneClickSetup*' -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false -ErrorAction SilentlyContinue } catch { }
try { Remove-Item -LiteralPath (Join-Path $env:TEMP 'OneClickSetup') -Recurse -Force -ErrorAction SilentlyContinue } catch { }
[Environment]::Exit(0)

