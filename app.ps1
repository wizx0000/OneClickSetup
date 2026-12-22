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
[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="一鍵安裝與設定" Width="1120" Height="760" MinWidth="980" MinHeight="660"
        WindowStartupLocation="CenterScreen" UseLayoutRounding="True" SnapsToDevicePixels="True"
        FontFamily="Segoe UI Variable Text, Segoe UI, Microsoft JhengHei UI" FontSize="14"
        Background="{DynamicResource WinBg}" Foreground="{DynamicResource Text}">
  <Window.Resources>
    <FontFamily x:Key="Icons">Segoe Fluent Icons, Segoe MDL2 Assets</FontFamily>

    <Style x:Key="CardBox" TargetType="Border">
      <Setter Property="Background" Value="{DynamicResource Card}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource Stroke}"/>
      <Setter Property="BorderThickness" Value="1"/>
      <Setter Property="CornerRadius" Value="12"/>
    </Style>

    <Style x:Key="BtnBase" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Padding" Value="18,9"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="8" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.86"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="b" Property="Opacity" Value="0.72"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.4"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="{DynamicResource Accent}"/>
      <Setter Property="Foreground" Value="{DynamicResource AccentText}"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Padding" Value="28,10"/>
    </Style>
    <Style x:Key="Secondary" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="{DynamicResource CardSolid}"/>
      <Setter Property="Foreground" Value="{DynamicResource Text}"/>
      <Setter Property="BorderBrush" Value="{DynamicResource StrokeStrong}"/>
      <Setter Property="BorderThickness" Value="1"/>
    </Style>
    <Style x:Key="Danger" TargetType="Button" BasedOn="{StaticResource Secondary}">
      <Setter Property="Foreground" Value="{DynamicResource Err}"/>
    </Style>
    <Style x:Key="Link" TargetType="Button" BasedOn="{StaticResource BtnBase}">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="{DynamicResource Accent}"/>
      <Setter Property="BorderThickness" Value="0"/>
      <Setter Property="Padding" Value="6,3"/>
      <Setter Property="FontSize" Value="12.5"/>
    </Style>
    <Style x:Key="Nav" TargetType="Button">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Foreground" Value="{DynamicResource Text}"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="8" Padding="10,8">
              <ContentPresenter HorizontalAlignment="Stretch"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="{DynamicResource CardHover}"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Switch" TargetType="CheckBox">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Width="40" Height="20" Background="Transparent">
              <Border x:Name="track" CornerRadius="10" BorderThickness="1" BorderBrush="{DynamicResource ToggleOff}" Background="Transparent"/>
              <Ellipse x:Name="knob" Width="12" Height="12" Fill="{DynamicResource ToggleOff}" HorizontalAlignment="Left" Margin="4,0,0,0"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsChecked" Value="True">
                <Setter TargetName="track" Property="Background" Value="{DynamicResource Accent}"/>
                <Setter TargetName="track" Property="BorderBrush" Value="{DynamicResource Accent}"/>
                <Setter TargetName="knob" Property="Fill" Value="{DynamicResource AccentText}"/>
                <Setter TargetName="knob" Property="Margin" Value="24,0,0,0"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="10"/>
      <Setter Property="MinWidth" Value="10"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True">
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb">
                      <Border CornerRadius="3" Margin="2,2,2,2" Background="{DynamicResource ToggleOff}" Opacity="0.5"/>
                    </ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Grid>
    <Grid.ColumnDefinitions>
      <ColumnDefinition Width="244"/>
      <ColumnDefinition/>
    </Grid.ColumnDefinitions>

    <!-- 側欄 -->
    <Border Grid.Column="0" Background="{DynamicResource SideBg}" BorderBrush="{DynamicResource Stroke}" BorderThickness="0,0,1,0">
      <DockPanel Margin="12,16,12,14">
        <StackPanel DockPanel.Dock="Top" Orientation="Horizontal" Margin="8,0,0,18">
          <Border Width="28" Height="28" CornerRadius="8" Background="{DynamicResource AccentGrad}">
            <TextBlock Text="&#xE896;" FontFamily="{StaticResource Icons}" Foreground="White" FontSize="14"
                       HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <TextBlock Text="一鍵安裝與設定" FontSize="15" FontWeight="SemiBold" Margin="10,0,0,0" VerticalAlignment="Center"/>
        </StackPanel>
        <StackPanel DockPanel.Dock="Bottom">
          <Border Style="{StaticResource CardBox}" Padding="12,10" CornerRadius="10">
            <StackPanel>
              <StackPanel Orientation="Horizontal" Margin="0,0,0,4">
                <Ellipse x:Name="NetDot" Width="7" Height="7" Margin="0,0,7,0" VerticalAlignment="Center"/>
                <TextBlock x:Name="NetText" FontSize="12" Foreground="{DynamicResource Text2}"/>
              </StackPanel>
              <TextBlock x:Name="MachineText" FontSize="12" Foreground="{DynamicResource Text2}" LineHeight="20" TextWrapping="Wrap"/>
            </StackPanel>
          </Border>
          <Button x:Name="BtnTheme" Style="{StaticResource Nav}" Margin="0,8,0,0">
            <StackPanel Orientation="Horizontal">
              <TextBlock x:Name="ThemeIcon" FontFamily="{StaticResource Icons}" FontSize="15" VerticalAlignment="Center" Foreground="{DynamicResource Text2}"/>
              <TextBlock x:Name="ThemeText" Margin="10,0,0,0" FontSize="13" Foreground="{DynamicResource Text2}" VerticalAlignment="Center"/>
            </StackPanel>
          </Button>
        </StackPanel>
        <StackPanel x:Name="NavPanel"/>
      </DockPanel>
    </Border>

    <!-- 主區 -->
    <Grid Grid.Column="1">
      <!-- 畫面一：選擇 -->
      <Grid x:Name="SelectPage">
        <Grid.RowDefinitions>
          <RowDefinition/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <ScrollViewer x:Name="SelectScroll" VerticalScrollBarVisibility="Auto">
          <StackPanel x:Name="SelectStack" Margin="30,24,30,24"/>
        </ScrollViewer>
        <Border Grid.Row="1" Background="{DynamicResource SideBg}" BorderBrush="{DynamicResource Stroke}" BorderThickness="0,1,0,0" Padding="30,14">
          <DockPanel>
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal">
              <Button x:Name="BtnNone" Style="{StaticResource Secondary}" Content="全部取消" Margin="0,0,10,0"/>
              <Button x:Name="BtnStart" Style="{StaticResource Primary}" Content="開始執行"/>
            </StackPanel>
            <TextBlock x:Name="SelInfo" VerticalAlignment="Center" Foreground="{DynamicResource Text2}" FontSize="13"/>
          </DockPanel>
        </Border>
      </Grid>

      <!-- 軟體更新 -->
      <Grid x:Name="UpdatePage" Visibility="Collapsed">
        <Grid.RowDefinitions>
          <RowDefinition/>
          <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <ScrollViewer x:Name="UpdateScroll" VerticalScrollBarVisibility="Auto">
          <StackPanel Margin="30,24,30,24">
            <DockPanel Margin="0,0,0,18">
              <Button x:Name="BtnScan" DockPanel.Dock="Right" Style="{StaticResource Secondary}" Content="檢查更新" VerticalAlignment="Center"/>
              <StackPanel>
                <TextBlock Text="軟體更新" FontSize="22" FontWeight="SemiBold"/>
                <TextBlock x:Name="UpdateSub" FontSize="13" Margin="0,4,12,0" TextWrapping="Wrap" Foreground="{DynamicResource Text2}"/>
              </StackPanel>
            </DockPanel>
            <ProgressBar x:Name="ScanBar" Height="4" IsIndeterminate="False" Visibility="Collapsed" Margin="0,0,0,18"
                         BorderThickness="0" Background="{DynamicResource Track}" Foreground="{DynamicResource Accent}"/>
            <StackPanel x:Name="UpdateStack"/>
          </StackPanel>
        </ScrollViewer>
        <Border Grid.Row="1" Background="{DynamicResource SideBg}" BorderBrush="{DynamicResource Stroke}" BorderThickness="0,1,0,0" Padding="30,14">
          <DockPanel>
            <Button x:Name="BtnUpdate" DockPanel.Dock="Right" Style="{StaticResource Primary}" Content="更新選取的軟體"/>
            <TextBlock x:Name="UpdateInfo" VerticalAlignment="Center" Foreground="{DynamicResource Text2}" FontSize="13"/>
          </DockPanel>
        </Border>
      </Grid>

      <!-- 畫面二：執行中 -->
      <Grid x:Name="RunPage" Visibility="Collapsed" Margin="30,24,30,24">
        <Grid.RowDefinitions>
          <RowDefinition Height="Auto"/>
          <RowDefinition/>
        </Grid.RowDefinitions>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="1.05*"/>
          <ColumnDefinition/>
        </Grid.ColumnDefinitions>

        <Border Grid.ColumnSpan="2" Style="{StaticResource CardBox}" CornerRadius="14" Padding="22,18" Margin="0,0,0,16">
          <DockPanel>
            <Grid DockPanel.Dock="Left" Width="92" Height="92" Margin="0,0,24,0">
              <Ellipse Stroke="{DynamicResource Track}" StrokeThickness="8"/>
              <Ellipse x:Name="RingArc" Stroke="{DynamicResource AccentGrad}" StrokeThickness="8" StrokeDashCap="Round"
                       StrokeStartLineCap="Round" StrokeEndLineCap="Round" RenderTransformOrigin="0.5,0.5">
                <Ellipse.RenderTransform><RotateTransform Angle="-90"/></Ellipse.RenderTransform>
              </Ellipse>
              <TextBlock x:Name="RingText" FontSize="20" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Grid>
            <StackPanel DockPanel.Dock="Right" VerticalAlignment="Center" Margin="20,0,0,0">
              <Button x:Name="BtnStop" Style="{StaticResource Danger}" Content="停止" MinWidth="128"/>
              <Button x:Name="BtnBack" Style="{StaticResource Primary}" Content="回到選擇畫面" MinWidth="128" Visibility="Collapsed"/>
              <Button x:Name="BtnLogs" Style="{StaticResource Link}" Content="儲存紀錄到桌面" Margin="0,8,0,0"/>
            </StackPanel>
            <StackPanel VerticalAlignment="Center">
              <TextBlock x:Name="HeroTitle" FontSize="18" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
              <TextBlock x:Name="HeroSub" Foreground="{DynamicResource Text2}" Margin="0,4,0,0" TextTrimming="CharacterEllipsis"/>
              <Grid Height="6" Margin="0,12,0,0">
                <Border CornerRadius="3" Background="{DynamicResource Track}"/>
                <Border x:Name="BarFill" CornerRadius="3" HorizontalAlignment="Left" Background="{DynamicResource AccentGrad}" Width="0"/>
              </Grid>
              <TextBlock x:Name="HeroMeta" Margin="0,10,0,0" Foreground="{DynamicResource Text2}" FontSize="12.5"/>
            </StackPanel>
          </DockPanel>
        </Border>

        <Border Grid.Row="1" Style="{StaticResource CardBox}" CornerRadius="14" Padding="16,14,8,10" Margin="0,0,8,0">
          <DockPanel>
            <DockPanel DockPanel.Dock="Top" Margin="0,0,8,8">
              <TextBlock DockPanel.Dock="Right" Text="按「停止」會做完目前這項才停" FontSize="12" Foreground="{DynamicResource Text3}" VerticalAlignment="Center"/>
              <TextBlock Text="步驟" FontWeight="SemiBold"/>
            </DockPanel>
            <ScrollViewer x:Name="StepsScroll" VerticalScrollBarVisibility="Auto">
              <StackPanel x:Name="StepsPanel"/>
            </ScrollViewer>
          </DockPanel>
        </Border>

        <Border Grid.Row="1" Grid.Column="1" Style="{StaticResource CardBox}" CornerRadius="14" Padding="16,14,14,14" Margin="8,0,0,0">
          <DockPanel>
            <TextBlock DockPanel.Dock="Top" Text="詳細紀錄" FontWeight="SemiBold" Margin="0,0,0,8"/>
            <Border Background="{DynamicResource Console}" BorderBrush="{DynamicResource Stroke}" BorderThickness="1" CornerRadius="10" Padding="12,8">
              <ScrollViewer x:Name="LogScroll" VerticalScrollBarVisibility="Auto">
                <StackPanel x:Name="LogPanel"/>
              </ScrollViewer>
            </Border>
          </DockPanel>
        </Border>
      </Grid>
    </Grid>

    <!-- 確認卡片 -->
    <Grid x:Name="Sheet" Grid.ColumnSpan="2" Visibility="Collapsed" Background="{DynamicResource Scrim}">
      <Border Width="470" Background="{DynamicResource SheetBg}" CornerRadius="14" BorderBrush="{DynamicResource StrokeStrong}"
              BorderThickness="1" HorizontalAlignment="Center" VerticalAlignment="Center">
        <Border.Effect><DropShadowEffect BlurRadius="40" ShadowDepth="8" Opacity="0.3"/></Border.Effect>
        <StackPanel>
          <StackPanel Margin="26,24,26,18">
            <Border x:Name="SheetIconBg" Width="42" Height="42" CornerRadius="11" HorizontalAlignment="Left" Margin="0,0,0,14">
              <TextBlock x:Name="SheetIcon" FontFamily="{StaticResource Icons}" FontSize="20" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <TextBlock x:Name="SheetTitle" FontSize="17" FontWeight="SemiBold" TextWrapping="Wrap" Margin="0,0,0,8"/>
            <TextBlock x:Name="SheetText" Foreground="{DynamicResource Text2}" TextWrapping="Wrap" LineHeight="22"/>
            <Border x:Name="SheetDetailBox" Background="{DynamicResource Track}" CornerRadius="8" Padding="12,10" Margin="0,14,0,0">
              <TextBlock x:Name="SheetDetail" TextWrapping="Wrap" FontSize="12.5"/>
            </Border>
          </StackPanel>
          <Border Background="{DynamicResource SideBg}" BorderBrush="{DynamicResource Stroke}" BorderThickness="0,1,0,0" CornerRadius="0,0,14,14" Padding="26,14">
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
              <Button x:Name="SheetNo" Style="{StaticResource Secondary}" Margin="0,0,10,0"/>
              <Button x:Name="SheetYes" Style="{StaticResource Primary}"/>
            </StackPanel>
          </Border>
        </StackPanel>
      </Border>
    </Grid>
  </Grid>
</Window>
'@

$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
foreach ($n in 'NavPanel', 'NetDot', 'NetText', 'MachineText', 'BtnTheme', 'ThemeIcon', 'ThemeText', 'SelectPage', 'SelectScroll',
               'SelectStack', 'BtnNone', 'BtnStart', 'SelInfo', 'RunPage', 'RingArc', 'RingText', 'BtnStop', 'BtnBack', 'BtnLogs',
               'HeroTitle', 'HeroSub', 'BarFill', 'HeroMeta', 'StepsScroll', 'StepsPanel', 'LogScroll', 'LogPanel', 'Sheet',
               'SheetIconBg', 'SheetIcon', 'SheetTitle', 'SheetText', 'SheetDetailBox', 'SheetDetail', 'SheetNo', 'SheetYes',
               'UpdatePage', 'UpdateScroll', 'BtnScan', 'UpdateSub', 'ScanBar', 'UpdateStack', 'BtnUpdate', 'UpdateInfo') {
    $ui[$n] = $window.FindName($n)
}

# ---------------- 顏色主題 ----------------
$Themes = @{
    light = @{
        WinBgSolid = '#F3F4F8'; SideBg = '#59FFFFFF'; Card = '#C7FFFFFF'; CardSolid = '#FFFFFF'; CardHover = '#E6FFFFFF'
        Stroke = '#14000000'; StrokeStrong = '#22000000'; Text = '#1B1B1F'; Text2 = '#5D6070'; Text3 = '#8B8E9C'
        Accent = '#0A64D8'; AccentText = '#FFFFFF'; AccentSoft = '#1A0A64D8'
        Ok = '#12893A'; OkSoft = '#1F12893A'; Warn = '#B86E00'; WarnSoft = '#22B86E00'; Err = '#C42B1C'; ErrSoft = '#1CC42B1C'
        Track = '#14000000'; ToggleOff = '#8A8D98'; Console = '#99FFFFFF'; SheetBg = '#FFFFFF'; Scrim = '#47000000'
        G1 = '#0A64D8'; G2 = '#7A4FD6'
    }
    dark = @{
        WinBgSolid = '#1F2027'; SideBg = '#08FFFFFF'; Card = '#10FFFFFF'; CardSolid = '#2B2C34'; CardHover = '#18FFFFFF'
        Stroke = '#14FFFFFF'; StrokeStrong = '#22FFFFFF'; Text = '#F2F2F5'; Text2 = '#B4B6C2'; Text3 = '#80838F'
        Accent = '#4C9BFF'; AccentText = '#08111F'; AccentSoft = '#264C9BFF'
        Ok = '#4CC777'; OkSoft = '#244CC777'; Warn = '#F0B33C'; WarnSoft = '#26F0B33C'; Err = '#FF7B6B'; ErrSoft = '#24FF7B6B'
        Track = '#17FFFFFF'; ToggleOff = '#6B6E7A'; Console = '#40000000'; SheetBg = '#2B2C34'; Scrim = '#73000000'
        G1 = '#4C9BFF'; G2 = '#A988FF'
    }
}
$CatGrad = @{ 1 = @('#3A8DFF', '#0A64D8'); 2 = @('#A07CFF', '#6B3FD0'); 3 = @('#FF8A70', '#D6452F'); 0 = @('#9AA1B0', '#5F6675') }

function New-Brush([string]$hex) {
    $b = New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.ColorConverter]::ConvertFromString($hex))
    $b.Freeze(); return $b
}
function New-Grad([string]$a, [string]$b) {
    $g = New-Object System.Windows.Media.LinearGradientBrush (
        [System.Windows.Media.ColorConverter]::ConvertFromString($a),
        [System.Windows.Media.ColorConverter]::ConvertFromString($b), 45)
    $g.Freeze(); return $g
}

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
    foreach ($k in $t.Keys) { if ($k -notin 'G1', 'G2', 'WinBgSolid') { Set-Res $k (New-Brush $t[$k]) } }
    Set-Res 'AccentGrad' (New-Grad $t.G1 $t.G2)
    Set-Res 'WinBg' $(if ($script:Mica) { [System.Windows.Media.Brushes]::Transparent } else { New-Brush $t.WinBgSolid })
    if ($script:Hwnd -ne [IntPtr]::Zero) {
        $v = [int]$dark
        [void][Native.Dwm]::DwmSetWindowAttribute($script:Hwnd, 20, [ref]$v, 4)    # 標題列深色
    }
    $ui.ThemeIcon.Text = if ($dark) { [string][char]0xE706 } else { [string][char]0xE708 }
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
function New-Text([string]$text, [double]$size = 14, [string]$fg = 'Text', [string]$weight = 'Normal') {
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $text; $t.FontSize = $size
    $t.FontWeight = [System.Windows.FontWeights]::$weight
    $t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $fg)
    return $t
}
function New-Icon([int]$code, [double]$size = 15, [string]$fg = 'Text') {
    $t = New-Text ([string][char]$code) $size $fg
    $t.FontFamily = $window.Resources['Icons']
    $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'
    return $t
}
function New-Box([double]$w, [double]$h, [double]$radius) {
    $b = New-Object System.Windows.Controls.Border
    $b.Width = $w; $b.Height = $h; $b.CornerRadius = New-Object System.Windows.CornerRadius $radius
    return $b
}
function Set-Ref($el, $prop, [string]$key) { $el.SetResourceReference($prop, $key) }

# ---------------- 側欄 ----------------
$NavItems = @(
    @{ Key = 'top'; Label = '快速開始';   Icon = 0xE80F; Cat = 1 },
    @{ Key = 1;     Label = '安裝軟體';   Icon = 0xE896; Cat = 1 },
    @{ Key = 2;     Label = '系統設定';   Icon = 0xE713; Cat = 2 },
    @{ Key = 3;     Label = '清除與重設'; Icon = 0xE74D; Cat = 3 },
    @{ Key = 'update'; Label = '軟體更新'; Icon = 0xE895; Cat = 1 },
    @{ Key = 'run'; Label = '執行紀錄';   Icon = 0xE81C; Cat = 0 }
)
$NavBadges = @{}
$NavButtons = @{}
foreach ($n in $NavItems) {
    $btn = New-Object System.Windows.Controls.Button
    $btn.Style = $window.Resources['Nav']
    $btn.Margin = '0,1,0,1'
    $g = New-Object System.Windows.Controls.DockPanel
    $ico = New-Box 28 28 7
    $ico.Background = New-Grad $CatGrad[$n.Cat][0] $CatGrad[$n.Cat][1]
    $ico.Child = New-Icon $n.Icon 13 'AccentText'
    $ico.Child.Foreground = [System.Windows.Media.Brushes]::White
    [System.Windows.Controls.DockPanel]::SetDock($ico, 'Left')
    $badge = New-Object System.Windows.Controls.Border
    $badge.CornerRadius = 9; $badge.Padding = '8,1'; $badge.VerticalAlignment = 'Center'
    Set-Ref $badge ([System.Windows.Controls.Border]::BackgroundProperty) 'Track'
    $bt = New-Text '' 11.5 'Text2'; $badge.Child = $bt
    [System.Windows.Controls.DockPanel]::SetDock($badge, 'Right')
    $lbl = New-Text $n.Label 14; $lbl.Margin = '11,0,0,0'; $lbl.VerticalAlignment = 'Center'
    [void]$g.Children.Add($ico); [void]$g.Children.Add($badge); [void]$g.Children.Add($lbl)
    if ($n.Key -in 'top', 'update') { $badge.Visibility = 'Collapsed' }
    $btn.Content = $g
    $btn.Tag = $n.Key
    [void]$ui.NavPanel.Children.Add($btn)
    $NavBadges[$n.Key] = @{ Box = $badge; Text = $bt }
    $NavButtons[$n.Key] = $btn
    if ($n.Key -eq 'run') {
        $sep = New-Object System.Windows.Controls.Border
        $sep.Height = 1; $sep.Margin = '6,10,6,10'
        Set-Ref $sep ([System.Windows.Controls.Border]::BackgroundProperty) 'Stroke'
        $ui.NavPanel.Children.Insert($ui.NavPanel.Children.Count - 1, $sep)
        $badge.Visibility = 'Collapsed'
        $btn.IsEnabled = $false
    }
}

function Set-NavActive($key) {
    foreach ($k in $NavButtons.Keys) {
        $b = $NavButtons[$k]
        if ("$k" -eq "$key") { Set-Ref $b ([System.Windows.Controls.Control]::BackgroundProperty) 'Card' }
        else { $b.Background = [System.Windows.Media.Brushes]::Transparent }
    }
}

# 電腦資訊
$net = [System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()
Set-Ref $ui.NetDot ([System.Windows.Shapes.Shape]::FillProperty) $(if ($net) { 'Ok' } else { 'Err' })
$ui.NetText.Text = if ($net) { '網路已連線' } else { '沒有網路（安裝項目無法執行）' }
$Version = if ($env:OCS_VERSION) { $env:OCS_VERSION } else { '本機測試版' }
$ui.MachineText.Text = "電腦　$env:COMPUTERNAME`n使用者　$($meName.Split('\')[-1])`n$OsName`n工具版本　$Version"

# ---------------- 畫面一：選擇 ----------------
$Rows    = @{}    # Id -> @{ Check; Row }
$Section = @{}    # Cat -> header element
$PresetCards = @{}

function Test-Installed([string]$id) {
    switch ($id) {
        'office'       { return (Test-Path (Join-Path $OfficeRoot 'WINWORD.EXE')) }
        'quicksupport' { return (Test-Path $QsExe) }
        default        { if ($Apps.ContainsKey($id)) { return [bool](Get-FirstExisting $Apps[$id].Paths) } }
    }
    return $false
}

$title = New-Text '要做什麼？' 22 'Text' 'SemiBold'
$sub = New-Text '選一個情境，或在下方逐項開關。滑鼠停在項目上可以看完整說明。' 13 'Text2'
$sub.Margin = '0,4,0,18'
[void]$ui.SelectStack.Children.Add($title)
[void]$ui.SelectStack.Children.Add($sub)

if (-not $SameUser) {
    $warn = New-Object System.Windows.Controls.Border
    $warn.CornerRadius = 10; $warn.Padding = '14,10'; $warn.Margin = '0,0,0,16'
    Set-Ref $warn ([System.Windows.Controls.Border]::BackgroundProperty) 'ErrSoft'
    $wt = New-Text "目前桌面登入的是 $deskUser，但這個工具是用 $meName 的權限執行。會動到使用者資料的項目已停用。請用本人帳號（需為管理員）登入後再執行。" 13 'Err'
    $wt.TextWrapping = 'Wrap'; $warn.Child = $wt
    [void]$ui.SelectStack.Children.Add($warn)
}

# 情境卡
$presetGrid = New-Object System.Windows.Controls.Grid
$presetGrid.Margin = '0,0,0,24'
foreach ($i in 0, 1) { $c = New-Object System.Windows.Controls.ColumnDefinition; [void]$presetGrid.ColumnDefinitions.Add($c) }
$Presets = @(
    @{ Key = 'new';      Title = '新電腦安裝'; Icon = 0xE7F8; Cat = 1; Desc = '安裝 6 個軟體，套用預設程式、電源、開機啟動、工作列，並整理桌面' },
    @{ Key = 'handover'; Title = '交機清除';   Icon = 0xE777; Cat = 3; Desc = '清除瀏覽紀錄、下載、搜尋紀錄等個人資料，並整理工作列與桌面' }
)
for ($i = 0; $i -lt 2; $i++) {
    $p = $Presets[$i]
    $card = New-Object System.Windows.Controls.Border
    $card.Style = $window.Resources['CardBox']
    $card.Padding = '16,16'; $card.Cursor = 'Hand'
    $card.Margin = if ($i -eq 0) { '0,0,6,0' } else { '6,0,0,0' }
    $card.Tag = $p.Key
    $dp = New-Object System.Windows.Controls.DockPanel
    $ic = New-Box 44 44 11
    $ic.Background = New-Grad $CatGrad[$p.Cat][0] $CatGrad[$p.Cat][1]
    $ic.Child = New-Icon $p.Icon 19; $ic.Child.Foreground = [System.Windows.Media.Brushes]::White
    $ic.VerticalAlignment = 'Top'
    [System.Windows.Controls.DockPanel]::SetDock($ic, 'Left')
    $chk = New-Box 22 22 11
    Set-Ref $chk ([System.Windows.Controls.Border]::BackgroundProperty) 'Accent'
    $chk.Child = New-Icon 0xE73E 11 'AccentText'
    $chk.VerticalAlignment = 'Top'; $chk.Visibility = 'Hidden'
    [System.Windows.Controls.DockPanel]::SetDock($chk, 'Right')
    $st = New-Object System.Windows.Controls.StackPanel
    $st.Margin = '14,0,8,0'
    $h = New-Text $p.Title 15.5 'Text' 'SemiBold'
    $d = New-Text $p.Desc 12.5 'Text2'; $d.TextWrapping = 'Wrap'; $d.Margin = '0,4,0,0'; $d.LineHeight = 19
    [void]$st.Children.Add($h); [void]$st.Children.Add($d)
    [void]$dp.Children.Add($ic); [void]$dp.Children.Add($chk); [void]$dp.Children.Add($st)
    $card.Child = $dp
    [System.Windows.Controls.Grid]::SetColumn($card, $i)
    [void]$presetGrid.Children.Add($card)
    $PresetCards[$p.Key] = @{ Card = $card; Check = $chk }
    $card.Add_MouseLeftButtonUp({ param($s, $e) Set-Preset $s.Tag })
}
[void]$ui.SelectStack.Children.Add($presetGrid)

# 三個分類
foreach ($cat in 1, 2, 3) {
    $hd = New-Object System.Windows.Controls.DockPanel
    $hd.Margin = '2,0,2,8'
    $lnk = New-Object System.Windows.Controls.Button
    $lnk.Style = $window.Resources['Link']; $lnk.Tag = $cat
    [System.Windows.Controls.DockPanel]::SetDock($lnk, 'Right')
    $ht = New-Text $CatalogCategories[$cat] 15 'Text' 'SemiBold'; $ht.VerticalAlignment = 'Center'
    [void]$hd.Children.Add($lnk); [void]$hd.Children.Add($ht)
    [void]$ui.SelectStack.Children.Add($hd)
    $Section[$cat] = @{ Header = $hd; Link = $lnk }
    $lnk.Add_Click({ param($s, $e)
        $c = [int]$s.Tag
        $items = @($Catalog | Where-Object { $_.Cat -eq $c -and $Rows[$_.Id].Check.IsEnabled })
        $allOn = @($items | Where-Object { $Rows[$_.Id].Check.IsChecked }).Count -eq $items.Count
        foreach ($it in $items) { $Rows[$it.Id].Check.IsChecked = -not $allOn }
        Update-Selection
    })

    $list = New-Object System.Windows.Controls.Border
    $list.Style = $window.Resources['CardBox']
    $list.Margin = '0,0,0,24'
    $ls = New-Object System.Windows.Controls.StackPanel
    $list.Child = $ls
    $first = $true
    foreach ($item in ($Catalog | Where-Object { $_.Cat -eq $cat } | Sort-Object { $_.Order })) {
        $row = New-Object System.Windows.Controls.Border
        $row.Padding = '16,11'; $row.Background = [System.Windows.Media.Brushes]::Transparent; $row.Cursor = 'Hand'
        $row.BorderThickness = if ($first) { '0' } else { '0,1,0,0' }
        Set-Ref $row ([System.Windows.Controls.Border]::BorderBrushProperty) 'Stroke'
        $row.ToolTip = $item.Tip
        $first = $false
        $dp = New-Object System.Windows.Controls.DockPanel
        $ic = New-Box 34 34 9
        Set-Ref $ic ([System.Windows.Controls.Border]::BackgroundProperty) 'Track'
        $ic.Child = New-Icon $item.Icon 15 'Text'
        [System.Windows.Controls.DockPanel]::SetDock($ic, 'Left')
        $cb = New-Object System.Windows.Controls.CheckBox
        $cb.Style = $window.Resources['Switch']; $cb.IsHitTestVisible = $false; $cb.VerticalAlignment = 'Center'; $cb.Margin = '12,0,0,0'
        [System.Windows.Controls.DockPanel]::SetDock($cb, 'Right')
        [void]$dp.Children.Add($ic); [void]$dp.Children.Add($cb)
        if ($item.Cat -eq 1 -and (Test-Installed $item.Id)) {
            $chip = New-Object System.Windows.Controls.Border
            $chip.CornerRadius = 9; $chip.Padding = '8,2'; $chip.VerticalAlignment = 'Center'
            Set-Ref $chip ([System.Windows.Controls.Border]::BackgroundProperty) 'OkSoft'
            $chip.Child = New-Text '已安裝' 11.5 'Ok'
            [System.Windows.Controls.DockPanel]::SetDock($chip, 'Right')
            [void]$dp.Children.Add($chip)
        }
        $tx = New-Object System.Windows.Controls.StackPanel
        $tx.Margin = '14,0,0,0'; $tx.VerticalAlignment = 'Center'
        $lb = New-Text $item.Label 14 'Text' 'SemiBold'
        $sb = New-Text $item.Sub 12 'Text2'; $sb.Margin = '0,2,0,0'; $sb.TextTrimming = 'CharacterEllipsis'
        [void]$tx.Children.Add($lb); [void]$tx.Children.Add($sb)
        [void]$dp.Children.Add($tx)
        $row.Child = $dp
        if ($item.UserData -and -not $SameUser) {
            $cb.IsEnabled = $false; $row.Opacity = 0.45; $row.Cursor = 'Arrow'
            $sb.Text = '需要用本人帳號登入才能執行'
        }
        $row.Tag = $cb
        $row.Add_MouseEnter({ param($s, $e) if ($s.Tag.IsEnabled -and -not $script:Running) { Set-Ref $s ([System.Windows.Controls.Border]::BackgroundProperty) 'CardHover' } })
        $row.Add_MouseLeave({ param($s, $e) $s.Background = [System.Windows.Media.Brushes]::Transparent })
        $row.Add_MouseLeftButtonUp({ param($s, $e)
            if ($s.Tag.IsEnabled -and -not $script:Running) { $s.Tag.IsChecked = -not $s.Tag.IsChecked; Update-Selection }
        })
        [void]$ls.Children.Add($row)
        $Rows[$item.Id] = @{ Check = $cb; Row = $row; Item = $item }
    }
    [void]$ui.SelectStack.Children.Add($list)
}

function Get-SelectedIds { @($Catalog | Where-Object { $Rows[$_.Id].Check.IsChecked -and $Rows[$_.Id].Check.IsEnabled } | ForEach-Object { $_.Id }) }

function Update-Selection {
    $ids = @(Get-SelectedIds)
    foreach ($cat in 1, 2, 3) {
        $all = @($Catalog | Where-Object { $_.Cat -eq $cat })
        $on  = @($all | Where-Object { $ids -contains $_.Id })
        $NavBadges[$cat].Text.Text = "$($on.Count)/$($all.Count)"
        $Section[$cat].Link.Content = if ($on.Count -eq @($all | Where-Object { $Rows[$_.Id].Check.IsEnabled }).Count -and $on.Count -gt 0) { '全部關閉' } else { '全部開啟' }
    }
    foreach ($p in $PresetCards.Keys) {
        $want = @($Catalog | Where-Object { (($_.Presets -split ',') -contains $p) -and $Rows[$_.Id].Check.IsEnabled } | ForEach-Object { $_.Id })
        $match = ($want.Count -gt 0) -and ($want.Count -eq $ids.Count) -and (@($want | Where-Object { $ids -notcontains $_ }).Count -eq 0)
        $c = $PresetCards[$p]
        if ($match) {
            Set-Ref $c.Card ([System.Windows.Controls.Border]::BorderBrushProperty) 'Accent'
            $c.Card.BorderThickness = '2'; $c.Card.Padding = '15'
            $c.Check.Visibility = 'Visible'
        } else {
            Set-Ref $c.Card ([System.Windows.Controls.Border]::BorderBrushProperty) 'Stroke'
            $c.Card.BorderThickness = '1'; $c.Card.Padding = '16'
            $c.Check.Visibility = 'Hidden'
        }
    }
    if ($ids.Count -eq 0) {
        $ui.SelInfo.Inlines.Clear()
        $ui.SelInfo.Text = '還沒有選擇任何項目'
        $ui.BtnStart.IsEnabled = $false
        return
    }
    $mins = 0; foreach ($it in $Catalog) { if ($ids -contains $it.Id) { $mins += [int]$it.Est } }
    $needNet = @($Catalog | Where-Object { $_.Cat -eq 1 -and $ids -contains $_.Id }).Count -gt 0
    $ui.SelInfo.Inlines.Clear()
    $r1 = New-Object System.Windows.Documents.Run ("已選 $($ids.Count) 項")
    $r1.FontSize = 15; $r1.FontWeight = 'SemiBold'; $r1.SetResourceReference([System.Windows.Documents.TextElement]::ForegroundProperty, 'Text')
    $rest = "　預估約 $mins 分鐘" + $(if ($needNet) { '・需要網路' } else { '' })
    [void]$ui.SelInfo.Inlines.Add($r1)
    [void]$ui.SelInfo.Inlines.Add((New-Object System.Windows.Documents.Run $rest))
    $ui.BtnStart.IsEnabled = $true
}

function Set-Preset([string]$preset) {
    if ($script:Running) { return }
    foreach ($item in $Catalog) {
        $cb = $Rows[$item.Id].Check
        if (-not $cb.IsEnabled) { continue }
        $cb.IsChecked = switch ($preset) {
            'none'  { $false }
            default { ($item.Presets -split ',') -contains $preset }
        }
    }
    Update-Selection
}

# ---------------- 確認卡片 ----------------
$script:SheetYes = $null
$script:SheetNo  = $null
function Show-Sheet([string]$Title, [string]$Text, [string]$Detail = '', [string]$Yes = '確定', [string]$No = '',
                    [string]$Kind = 'warn', [scriptblock]$OnYes = $null, [scriptblock]$OnNo = $null) {
    $ui.SheetTitle.Text = $Title
    $ui.SheetText.Text  = $Text
    $ui.SheetDetail.Text = $Detail
    $ui.SheetDetailBox.Visibility = if ($Detail) { 'Visible' } else { 'Collapsed' }
    $ui.SheetYes.Content = $Yes
    $ui.SheetNo.Content  = $No
    $ui.SheetNo.Visibility = if ($No) { 'Visible' } else { 'Collapsed' }
    $icon = @{ warn = 0xE7BA; info = 0xE946; ok = 0xE73E; danger = 0xE74D }[$Kind]
    $fg   = @{ warn = 'Warn'; info = 'Accent'; ok = 'Ok'; danger = 'Err' }[$Kind]
    $bg   = @{ warn = 'WarnSoft'; info = 'AccentSoft'; ok = 'OkSoft'; danger = 'ErrSoft' }[$Kind]
    $ui.SheetIcon.Text = [string][char]$icon
    Set-Ref $ui.SheetIcon ([System.Windows.Controls.TextBlock]::ForegroundProperty) $fg
    Set-Ref $ui.SheetIconBg ([System.Windows.Controls.Border]::BackgroundProperty) $bg
    $script:SheetYes = $OnYes
    $script:SheetNo  = $OnNo
    $ui.Sheet.Visibility = 'Visible'
    $ui.SheetYes.Focus() | Out-Null
}
$ui.SheetYes.Add_Click({ $ui.Sheet.Visibility = 'Collapsed'; $cb = $script:SheetYes; $script:SheetYes = $null; if ($cb) { & $cb } })
$ui.SheetNo.Add_Click({  $ui.Sheet.Visibility = 'Collapsed'; $cb = $script:SheetNo;  $script:SheetNo  = $null; if ($cb) { & $cb } })

# ---------------- 畫面二：執行中 ----------------
$script:Running = $false
$script:Done    = $false
$script:LogFile = $null
$script:Steps   = @()
$script:Counts  = @{ ok = 0; warn = 0; err = 0 }
$LogLevels = @{ head = 'Accent'; ok = 'Ok'; warn = 'Warn'; err = 'Err'; dim = 'Text2'; info = 'Text' }

function Write-UiLog([string]$msg, [string]$level = 'info') {
    $time = '{0:HH:mm:ss}' -f (Get-Date)
    $tb = New-Object System.Windows.Controls.TextBlock
    $tb.TextWrapping = 'Wrap'; $tb.FontSize = 12.5; $tb.Margin = '0,1,0,1'
    $tb.FontFamily = New-Object System.Windows.Media.FontFamily 'Cascadia Mono, Consolas, Microsoft JhengHei UI'
    $r0 = New-Object System.Windows.Documents.Run "$time  "
    $r0.SetResourceReference([System.Windows.Documents.TextElement]::ForegroundProperty, 'Text3')
    $r1 = New-Object System.Windows.Documents.Run $msg
    $r1.SetResourceReference([System.Windows.Documents.TextElement]::ForegroundProperty, $LogLevels[$level])
    if ($level -eq 'head') { $r1.FontWeight = 'SemiBold' }
    [void]$tb.Inlines.Add($r0); [void]$tb.Inlines.Add($r1)
    [void]$ui.LogPanel.Children.Add($tb)
    while ($ui.LogPanel.Children.Count -gt 800) { $ui.LogPanel.Children.RemoveAt(0) }
    $ui.LogScroll.ScrollToEnd()
    if ($level -eq 'dim' -or $level -eq 'info') { if ($msg.Trim()) { $ui.HeroSub.Text = $msg.Trim() } }
    if ($script:LogFile) {
        try { [IO.File]::AppendAllText($script:LogFile, "$time  $msg`r`n", (New-Object System.Text.UTF8Encoding $false)) } catch { }
    }
}

function Set-Ring([double]$pct) {
    $pct = [Math]::Max([double]0, [Math]::Min([double]1, [double]$pct))   # 一定要用 double，否則 PowerShell 會四捨五入成 0 或 1
    $circ = [Math]::PI * (92 - 8) / 8      # 圓周長（以線寬為單位）
    $ui.RingArc.StrokeDashArray = New-Object System.Windows.Media.DoubleCollection (,[double[]]@(($pct * $circ), 1000))
    $ui.RingArc.Visibility = if ($pct -le 0) { 'Hidden' } else { 'Visible' }
    $ui.RingText.Text = '{0:0}%' -f ($pct * 100)
    $parent = $ui.BarFill.Parent
    $ui.BarFill.Width = [Math]::Max([double]0, [double]($parent.ActualWidth * $pct))
}

function New-StepRow([string]$label) {
    $dp = New-Object System.Windows.Controls.DockPanel
    $dp.Margin = '0,4,8,4'
    $st = New-Box 24 24 12
    [System.Windows.Controls.DockPanel]::SetDock($st, 'Left')
    $tm = New-Text '' 12 'Text3'; $tm.VerticalAlignment = 'Center'
    [System.Windows.Controls.DockPanel]::SetDock($tm, 'Right')
    $lb = New-Text $label 13.5 'Text3'; $lb.Margin = '12,0,0,0'; $lb.VerticalAlignment = 'Center'; $lb.TextTrimming = 'CharacterEllipsis'
    [void]$dp.Children.Add($st); [void]$dp.Children.Add($tm); [void]$dp.Children.Add($lb)
    [void]$ui.StepsPanel.Children.Add($dp)
    $row = @{ Status = $st; Time = $tm; Label = $lb; Start = $null }
    Set-StepState $row 'wait'
    return $row
}

function Set-StepState($row, [string]$state, [string]$time = '') {
    $st = $row.Status
    $st.BorderThickness = 0; $st.Child = $null
    switch ($state) {
        'wait' {
            $st.Background = [System.Windows.Media.Brushes]::Transparent
            $st.BorderThickness = 1.5
            Set-Ref $st ([System.Windows.Controls.Border]::BorderBrushProperty) 'Text3'
            Set-Ref $row.Label ([System.Windows.Controls.TextBlock]::ForegroundProperty) 'Text3'
            $row.Label.FontWeight = 'Normal'
        }
        'now' {
            Set-Ref $st ([System.Windows.Controls.Border]::BackgroundProperty) 'AccentSoft'
            $st.Child = New-Icon 0xE768 10 'Accent'
            Set-Ref $row.Label ([System.Windows.Controls.TextBlock]::ForegroundProperty) 'Text'
            $row.Label.FontWeight = 'SemiBold'
            $row.Time.Text = '進行中'
        }
        default {
            $map = @{ ok = @('OkSoft', 'Ok', 0xE73E); warn = @('WarnSoft', 'Warn', 0xE7BA); err = @('ErrSoft', 'Err', 0xE711) }[$state]
            Set-Ref $st ([System.Windows.Controls.Border]::BackgroundProperty) $map[0]
            $st.Child = New-Icon $map[2] 11 $map[1]
            Set-Ref $row.Label ([System.Windows.Controls.TextBlock]::ForegroundProperty) 'Text'
            $row.Label.FontWeight = 'Normal'
            $row.Time.Text = $time
        }
    }
}

function Update-Meta {
    if (-not $script:StartTime) { return }
    $el = (Get-Date) - $script:StartTime
    $n = [Math]::Min($script:CurIndex + 1, [Math]::Max(1, $script:Steps.Count))
    $ui.HeroMeta.Text = "第 $n / $($script:Steps.Count) 項　　已花 {0:mm\:ss}　　完成 $($script:Counts.ok)・注意 $($script:Counts.warn)・失敗 $($script:Counts.err)" -f $el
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

function Set-Running([bool]$on) {
    $script:Running = $on
    $ui.BtnStop.Visibility = if ($on) { 'Visible' } else { 'Collapsed' }
    $ui.BtnStop.IsEnabled = $on
    $ui.BtnBack.Visibility = if ($on) { 'Collapsed' } else { 'Visible' }
    foreach ($k in 'top', 1, 2, 3, 'update') { $NavButtons[$k].IsEnabled = -not $on }
    $NavButtons['run'].IsEnabled = $true
}

function Show-Page([string]$page) {
    $pages = @{ select = $ui.SelectPage; update = $ui.UpdatePage; run = $ui.RunPage }
    foreach ($k in $pages.Keys) { $pages[$k].Visibility = if ($k -eq $page) { 'Visible' } else { 'Collapsed' } }
    Set-NavActive $(if ($page -eq 'select') { 'top' } else { $page })
}

# ---------------- 軟體更新頁 ----------------
$script:Scanning   = $false
$script:UpdateRows = @()       # @{ Check; Item }
$script:LastMode   = 'select'  # 上一次執行的是哪一頁的工作（完成後回到那一頁）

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
    $script:UpdateRows = @()
    $ui.UpdateStack.Children.Clear()
    $ui.UpdateSub.Text = '正在檢查這台電腦的軟體，大約需要半分鐘…'
    $ui.ScanBar.Visibility = 'Visible'; $ui.ScanBar.IsIndeterminate = $true
    $ui.BtnScan.IsEnabled = $false
    $NavBadges['update'].Box.Visibility = 'Collapsed'
    Update-UpdateInfo

    $rs = [runspacefactory]::CreateRunspace(); $rs.Open()
    # 掃描用自己的訊息佇列，不要混進執行紀錄
    $rs.SessionStateProxy.SetVariable('sync', [hashtable]::Synchronized(@{ Queue = New-Object 'System.Collections.Concurrent.ConcurrentQueue[object]' }))
    $script:ScanPS = [powershell]::Create(); $script:ScanPS.Runspace = $rs
    [void]$script:ScanPS.AddScript($ScanWorker.ToString()).AddArgument($Root)
    $script:ScanHandle = $script:ScanPS.BeginInvoke()
}

function Complete-Scan {
    $script:Scanning = $false
    $ui.ScanBar.IsIndeterminate = $false; $ui.ScanBar.Visibility = 'Collapsed'
    $ui.BtnScan.IsEnabled = $true; $ui.BtnScan.Content = '重新檢查'
    $r = $null
    try { $r = @($script:ScanPS.EndInvoke($script:ScanHandle))[-1] } catch { $r = @{ Error = $_.Exception.Message; Items = @() } }
    try { $script:ScanPS.Runspace.Close(); $script:ScanPS.Dispose() } catch { }
    if (-not $r) { $r = @{ Error = '沒有收到檢查結果。'; Items = @() } }
    if ($r.Error) { $ui.UpdateSub.Text = "檢查失敗：$($r.Error)"; Update-UpdateInfo; return }
    Show-Updates @($r.Items)
}

function Show-Updates($items) {
    $script:UpdateRows = @()
    $ui.UpdateStack.Children.Clear()
    if ($items.Count -eq 0) {
        $ui.UpdateSub.Text = '檢查完成，沒有找到需要更新的軟體。'
        Update-UpdateInfo; return
    }
    $ui.UpdateSub.Text = "找到 $($items.Count) 個可以更新的軟體。"
    $NavBadges['update'].Text.Text = "$($items.Count)"
    $NavBadges['update'].Box.Visibility = 'Visible'
    foreach ($grp in @(@{ On = $true; Title = '常用軟體' }, @{ On = $false; Title = '其他（開發工具、系統元件等，需要時再開啟）' })) {
        $list = @($items | Where-Object { [bool]$_.On -eq $grp.On })
        if ($list.Count -eq 0) { continue }
        $h = New-Text $grp.Title 15 'Text' 'SemiBold'; $h.Margin = '2,0,2,8'
        [void]$ui.UpdateStack.Children.Add($h)
        $box = New-Object System.Windows.Controls.Border
        $box.Style = $window.Resources['CardBox']; $box.Margin = '0,0,0,24'
        $sp = New-Object System.Windows.Controls.StackPanel; $box.Child = $sp
        $first = $true
        foreach ($it in $list) {
            $row = New-Object System.Windows.Controls.Border
            $row.Padding = '16,11'; $row.Background = [System.Windows.Media.Brushes]::Transparent; $row.Cursor = 'Hand'
            $row.BorderThickness = if ($first) { '0' } else { '0,1,0,0' }; $first = $false
            Set-Ref $row ([System.Windows.Controls.Border]::BorderBrushProperty) 'Stroke'
            $row.ToolTip = $it.Id
            $dp = New-Object System.Windows.Controls.DockPanel
            $cb = New-Object System.Windows.Controls.CheckBox
            $cb.Style = $window.Resources['Switch']; $cb.IsHitTestVisible = $false; $cb.VerticalAlignment = 'Center'; $cb.Margin = '12,0,0,0'
            $cb.IsChecked = [bool]$it.On
            [System.Windows.Controls.DockPanel]::SetDock($cb, 'Right')
            $tx = New-Object System.Windows.Controls.StackPanel; $tx.VerticalAlignment = 'Center'
            $lb = New-Text $it.Name 14 'Text' 'SemiBold'; $lb.TextTrimming = 'CharacterEllipsis'
            $vs = New-Text "$($it.Version)  →  $($it.New)" 12 'Text2'; $vs.Margin = '0,2,0,0'; $vs.TextTrimming = 'CharacterEllipsis'
            [void]$tx.Children.Add($lb); [void]$tx.Children.Add($vs)
            [void]$dp.Children.Add($cb); [void]$dp.Children.Add($tx)
            $row.Child = $dp; $row.Tag = $cb
            $row.Add_MouseEnter({ param($s, $e) Set-Ref $s ([System.Windows.Controls.Border]::BackgroundProperty) 'CardHover' })
            $row.Add_MouseLeave({ param($s, $e) $s.Background = [System.Windows.Media.Brushes]::Transparent })
            $row.Add_MouseLeftButtonUp({ param($s, $e) $s.Tag.IsChecked = -not $s.Tag.IsChecked; Update-UpdateInfo })
            [void]$sp.Children.Add($row)
            $script:UpdateRows += @{ Check = $cb; Item = $it }
        }
        [void]$ui.UpdateStack.Children.Add($box)
    }
    Update-UpdateInfo
}

function Get-SelectedUpdates { @($script:UpdateRows | Where-Object { $_.Check.IsChecked } | ForEach-Object { $_.Item }) }
function Update-UpdateInfo {
    $n = @(Get-SelectedUpdates).Count
    $ui.BtnUpdate.IsEnabled = ($n -gt 0) -and -not $script:Scanning
    $ui.UpdateInfo.Text = if ($n -gt 0) { "已選 $n 個軟體，更新時可能會關閉正在使用的軟體" } elseif ($script:UpdateRows.Count) { '還沒有選擇任何軟體' } else { '' }
}
$ui.UpdateSub.Text = '找出這台電腦上有新版的軟體，選好之後一次更新。'
Update-UpdateInfo

function Start-Work($updates = $null) {
    if ($script:Scanning) {
        Show-Sheet -Title '正在檢查軟體更新' -Text '請等檢查完成後再執行，避免兩邊同時使用安裝功能。' -Kind 'info'
        return
    }
    $ids = if ($updates) { @() } else { @(Get-SelectedIds) }
    $count = if ($updates) { @($updates).Count } else { $ids.Count }
    if ($count -eq 0) { return }
    $script:LastMode = if ($updates) { 'update' } else { 'select' }
    $logDir = Join-Path $Root 'logs'
    New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    $script:LogFile = Join-Path $logDir ('run-{0:yyyyMMdd-HHmmss}.log' -f (Get-Date))
    $ui.LogPanel.Children.Clear(); $ui.StepsPanel.Children.Clear()
    $script:Steps = @(); $script:CurIndex = 0
    $script:Counts = @{ ok = 0; warn = 0; err = 0 }
    $script:StartTime = Get-Date
    $ui.HeroTitle.Text = '準備中…'; $ui.HeroSub.Text = ''
    Set-Ring 0
    Show-Page 'run'
    Write-UiLog "開始執行（$count 個項目）　電腦：$env:COMPUTERNAME　使用者：$meName" 'info'

    $sync.Stop = $false; $sync.Question = $null; $sync.HasAnswer = $false
    $script:Done = $false
    Set-Running $true

    $rs = [runspacefactory]::CreateRunspace()
    $rs.ApartmentState = 'STA'
    $rs.Open()
    $rs.SessionStateProxy.SetVariable('sync', $sync)
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    [void]$ps.AddScript($Worker.ToString()).AddArgument($ids).AddArgument($Root).AddArgument($updates)
    $script:PS = $ps; $script:RS = $rs
    $script:Handle = $ps.BeginInvoke()
}

function Complete-Work($msg) {
    $script:Done = $true
    Set-Ring 1
    $fail = @($msg.Summary | Where-Object { $_.Status -eq '失敗' }).Count
    $warnN = @($msg.Summary | Where-Object { $_.Status -eq '注意' }).Count
    if ($msg.Stopped) { $ui.HeroTitle.Text = '已停止'; Set-Ring ($script:CurIndex / [Math]::Max(1, $script:Steps.Count)) }
    elseif ($fail -gt 0) { $ui.HeroTitle.Text = "完成，但有 $fail 個項目失敗" }
    elseif ($warnN -gt 0) { $ui.HeroTitle.Text = "完成，有 $warnN 個項目需要注意" }
    else { $ui.HeroTitle.Text = '全部完成' }
    Write-UiLog "記錄檔：$script:LogFile" 'dim'
    $ui.HeroSub.Text = if ($fail -gt 0) { '可以只開啟失敗的項目再執行一次，已完成的會自動略過。' } else { '可以直接關閉視窗，工具不會留下任何背景程式。' }
    Update-Meta
    Set-Running $false
    try { $script:PS.Dispose(); $script:RS.Close() } catch { }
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
            'plan' { foreach ($l in $m.Labels) { $script:Steps += (New-StepRow $l) } }
            'progress' {
                $script:CurIndex = $m.N
                if ($m.N -lt $script:Steps.Count) {
                    Set-StepState $script:Steps[$m.N] 'now'
                    $script:Steps[$m.N].Start = Get-Date
                    $script:Steps[$m.N].Label.BringIntoView()
                }
                $ui.HeroTitle.Text = "正在處理：$($m.Text)"
                Set-Ring ($m.N / [Math]::Max(1, $m.Total))
            }
            'stepdone' {
                $row = $script:Steps[$m.N]
                $state = @{ '完成' = 'ok'; '注意' = 'warn'; '失敗' = 'err' }[$m.Status]
                $script:Counts[$state]++
                $span = if ($row.Start) { '{0:mm\:ss}' -f ((Get-Date) - $row.Start) } else { '' }
                Set-StepState $row $state $span
                Set-Ring (($m.N + 1) / [Math]::Max(1, $script:Steps.Count))
            }
            'done' { Complete-Work $m }
        }
    }
    if ($script:Running) { Update-Meta }
    if ($script:Scanning -and $script:ScanHandle.IsCompleted) { Complete-Scan }
    # 背景工作意外結束（沒有送出 done）
    if ($script:Running -and -not $script:Done -and $script:Handle -and $script:Handle.IsCompleted -and $sync.Queue.IsEmpty) {
        foreach ($e in $script:PS.Streams.Error) { Write-UiLog "錯誤：$e" 'err' }
        Complete-Work @{ Summary = @(@{ Status = '失敗' }); Total = 1; NeedReboot = $false; Stopped = $false }
        $ui.HeroTitle.Text = '執行時發生錯誤，請查看詳細紀錄'
    }
})

# ---------------- 按鈕 ----------------
$ui.BtnNone.Add_Click({ Set-Preset 'none' })
$ui.BtnStart.Add_Click({
    $ids = @(Get-SelectedIds)
    $clean = @($Catalog | Where-Object { $_.Cat -eq 3 -and $ids -contains $_.Id } | ForEach-Object { "・$($_.Label)" })
    if ($clean.Count -gt 0) {
        Show-Sheet -Title '確定要清除這些資料嗎？' -Text "會清除目前使用者（$($meName.Split('\')[-1])）的資料，Chrome 與 Edge 會被強制關閉，請先儲存工作。" `
            -Detail ($clean -join "`n") -Yes '開始清除' -No '取消' -Kind 'danger' -OnYes { Start-Work }
    } else {
        Start-Work
    }
})
$ui.BtnStop.Add_Click({
    $sync.Stop = $true
    $ui.BtnStop.IsEnabled = $false
    Write-UiLog '收到停止指令，做完目前這一項就停止…' 'warn'
})
$ui.BtnBack.Add_Click({
    Show-Page $script:LastMode
    if ($script:LastMode -eq 'update') { Start-Scan }     # 更新過了，清單重新檢查
})
$ui.BtnScan.Add_Click({ Start-Scan })
$ui.BtnUpdate.Add_Click({
    $sel = @(Get-SelectedUpdates)
    if ($sel.Count -eq 0) { return }
    Show-Sheet -Title "要更新這 $($sel.Count) 個軟體嗎？" -Text '更新時可能會關閉正在使用的軟體（例如 LINE、Teams、Chrome），請先儲存工作。VLC、7-Zip 必要時會先移除舊版再裝新版。' `
        -Detail ((@($sel | Select-Object -First 10 | ForEach-Object { "・$($_.Name)" }) + $(if ($sel.Count -gt 10) { "…還有 $($sel.Count - 10) 個" })) -join "`n") -Yes '開始更新' -No '取消' -Kind 'warn' -OnYes { Start-Work @(Get-SelectedUpdates) }
})
# 工具用完會整個刪除，所以紀錄要另外存到桌面才會留下來
$ui.BtnLogs.Add_Click({
    if (-not ($script:LogFile -and (Test-Path -LiteralPath $script:LogFile))) {
        Show-Sheet -Title '還沒有紀錄' -Text '執行過項目之後才會有紀錄可以儲存。' -Kind 'info'
        return
    }
    $desk = [Environment]::GetFolderPath('Desktop')
    $dest = Join-Path $desk ('一鍵安裝紀錄-{0}-{1:yyyyMMdd-HHmmss}.txt' -f $env:COMPUTERNAME, (Get-Date))
    try {
        Copy-Item -LiteralPath $script:LogFile -Destination $dest -Force
        Show-Sheet -Title '已儲存到桌面' -Text (Split-Path $dest -Leaf) -Kind 'ok'
    } catch {
        Show-Sheet -Title '儲存失敗' -Text $_.Exception.Message -Kind 'danger'
    }
})
$ui.BtnTheme.Add_Click({ Set-Theme (-not $script:Dark) })

foreach ($k in $NavButtons.Keys) {
    $NavButtons[$k].Add_Click({ param($s, $e)
        $key = $s.Tag
        if ("$key" -in 'run', 'update') { Show-Page "$key"; return }
        Show-Page 'select'
        if ("$key" -eq 'top') { $ui.SelectScroll.ScrollToTop() }
        else { $Section[[int]$key].Header.BringIntoView() }
    })
}

$script:ForceClose = $false
$window.Add_Closing({ param($s, $e)
    if ($script:Running -and -not $script:ForceClose) {
        $e.Cancel = $true
        Show-Sheet -Title '還在執行中，確定要關閉嗎？' -Text '現在關閉可能會讓安裝或清除只做一半。已經開始的 Office 安裝視窗會自己跑完。' `
            -Yes '關閉' -No '繼續執行' -Kind 'danger' -OnYes { $script:ForceClose = $true; $sync.Stop = $true; $window.Close() }
    }
})
$window.Add_SizeChanged({ if ($script:Running -or $script:Done) { Set-Ring ($(if ($script:Done) { 1 } else { $script:CurIndex / [Math]::Max(1, $script:Steps.Count) })) } })

Set-NavActive 'top'
Update-Selection
$timer.Start()
[void]$window.ShowDialog()

# ---------------- 關閉視窗後：清乾淨並完整結束 ----------------
# 不管是正常跑完還是中途關閉，都清掉暫時的排程工作與暫存檔，並強制結束背景執行緒，不留任何東西在執行
try { Get-ScheduledTask -TaskName 'OneClickSetup*' -ErrorAction SilentlyContinue | Unregister-ScheduledTask -Confirm:$false -ErrorAction SilentlyContinue } catch { }
try { Remove-Item -LiteralPath (Join-Path $env:TEMP 'OneClickSetup') -Recurse -Force -ErrorAction SilentlyContinue } catch { }
[Environment]::Exit(0)
