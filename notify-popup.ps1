param(
    [string]$Title,
    [string]$Message,
    [string]$IconChar = 'C',
    [string]$IconColor = '#6C63FF'
)

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

# 槽位管理：多个通知向上堆叠
$slotDir = Join-Path $env:TEMP 'claude-notify-slots'
if (-not (Test-Path $slotDir)) { New-Item -ItemType Directory -Path $slotDir -Force | Out-Null }
Get-ChildItem $slotDir -File | Where-Object { ((Get-Date) - $_.LastWriteTime).TotalSeconds -gt 10 } | Remove-Item -Force
$slot = 0
while (Test-Path (Join-Path $slotDir "$slot.lock")) { $slot++ }
$lockFile = Join-Path $slotDir "$slot.lock"
'' | Out-File $lockFile -Force

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent"
        Topmost="True" ShowInTaskbar="False" SizeToContent="WidthAndHeight"
        MaxWidth="380" MinWidth="320">
    <Border CornerRadius="10" Padding="16,12" Margin="8">
        <Border.Background>
            <SolidColorBrush Color="#1E1E2E" Opacity="0.95"/>
        </Border.Background>
        <Border.Effect>
            <DropShadowEffect BlurRadius="20" ShadowDepth="2" Opacity="0.4"/>
        </Border.Effect>
        <Grid>
            <Grid.RowDefinitions>
                <RowDefinition Height="Auto"/>
                <RowDefinition Height="Auto"/>
            </Grid.RowDefinitions>
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <Border Name="IconBorder" Grid.Row="0" Grid.RowSpan="2" Grid.Column="0"
                    Width="36" Height="36" CornerRadius="8" Margin="0,0,12,0" VerticalAlignment="Center">
                <TextBlock Name="IconText" FontSize="18" FontWeight="Bold"
                           Foreground="White" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <TextBlock Name="TitleBlock" Grid.Row="0" Grid.Column="1"
                       FontSize="13" FontWeight="SemiBold" Foreground="#CDD6F4"
                       TextTrimming="CharacterEllipsis"/>
            <Button Name="CloseBtn" Grid.Row="0" Grid.Column="2" Content="&#xE711;"
                    FontFamily="Segoe MDL2 Assets" FontSize="10" Foreground="#6C7086"
                    Background="Transparent" BorderThickness="0" Cursor="Hand"
                    Padding="4,0" Margin="8,0,0,0" VerticalAlignment="Top"/>
            <TextBlock Name="MsgBlock" Grid.Row="1" Grid.Column="1" Grid.ColumnSpan="2"
                       FontSize="12" Foreground="#A6ADC8" TextWrapping="Wrap"
                       Margin="0,4,0,0" MaxHeight="60" TextTrimming="CharacterEllipsis"/>
        </Grid>
    </Border>
</Window>
"@

$reader = [System.Xml.XmlNodeReader]::new($xaml)
$window = [System.Windows.Markup.XamlReader]::Load($reader)

$window.FindName('TitleBlock').Text = $Title
$window.FindName('MsgBlock').Text = $Message
$window.FindName('IconText').Text = $IconChar
$window.FindName('IconBorder').Background = New-Object System.Windows.Media.SolidColorBrush(
    [System.Windows.Media.ColorConverter]::ConvertFromString($IconColor)
)

$window.FindName('CloseBtn').Add_Click({ $window.Close() })

# 位置：右下角，新通知在上面，旧的依次往下排
$screen = [System.Windows.SystemParameters]::WorkArea
$notifyHeight = 90
$gap = 8
$baseTop = $screen.Bottom - $notifyHeight - $gap
$window.Left = $screen.Right - 396
$window.Top = $baseTop - ($slot * ($notifyHeight + $gap))

# 滑入 + 淡入动画
$window.Opacity = 0
$window.Add_Loaded({
    $slide = New-Object System.Windows.Media.Animation.DoubleAnimation
    $slide.From = $window.Left + 60
    $slide.To = $window.Left
    $slide.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(300))
    $slide.EasingFunction = New-Object System.Windows.Media.Animation.CubicEase
    $slide.EasingFunction.EasingMode = 'EaseOut'
    $window.BeginAnimation([System.Windows.Window]::LeftProperty, $slide)

    $fadeIn = New-Object System.Windows.Media.Animation.DoubleAnimation
    $fadeIn.From = 0; $fadeIn.To = 1
    $fadeIn.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(300))
    $window.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $fadeIn)
})

# 5 秒后向下滑出 + 淡出
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds(5)
$timer.Add_Tick({
    $timer.Stop()
    # 向下滑出
    $slideDown = New-Object System.Windows.Media.Animation.DoubleAnimation
    $slideDown.From = $window.Top
    $slideDown.To = $screen.Bottom + 10
    $slideDown.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(500))
    $slideDown.EasingFunction = New-Object System.Windows.Media.Animation.CubicEase
    $slideDown.EasingFunction.EasingMode = 'EaseIn'
    $slideDown.Add_Completed({ $window.Close() })
    $window.BeginAnimation([System.Windows.Window]::TopProperty, $slideDown)
})
$timer.Start()

$window.Add_Closed({ Remove-Item $lockFile -Force -ErrorAction SilentlyContinue })
$window.ShowDialog() | Out-Null
