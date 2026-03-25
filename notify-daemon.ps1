param()

Add-Type -AssemblyName PresentationFramework
Add-Type -AssemblyName PresentationCore
Add-Type -AssemblyName WindowsBase

$tempBase = [System.IO.Path]::GetTempPath()
$queueDir = Join-Path $tempBase 'claude-notify-queue'
if (-not (Test-Path $queueDir)) { New-Item -ItemType Directory -Path $queueDir -Force | Out-Null }

$pidFile = Join-Path $tempBase 'claude-notify-daemon.pid'
$PID | Out-File $pidFile -Force

$script:notifications = [System.Collections.ArrayList]::new()
$script:maxVisible = 5
$script:screen = [System.Windows.SystemParameters]::WorkArea
$script:notifyHeight = 90
$script:gap = 8
$script:baseLeft = $script:screen.Right - 396

function New-NotifyWindow([string]$Title, [string]$Message, [string]$IconChar, [string]$IconColor) {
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

    $window.Left = $script:screen.Right + 10
    $window.Top = $script:screen.Bottom
    $window.Opacity = 1
    $window.Show()

    return $window
}

# index 0 = newest = top, index N = oldest = bottom
# position based on count: always anchored to screen bottom
function Get-SlotTop([int]$SlotIndex, [int]$Total) {
    return $script:screen.Bottom - (($Total - $SlotIndex) * ($script:notifyHeight + $script:gap))
}

function Animate-Position([System.Windows.Window]$Window, [double]$ToLeft, [double]$ToTop, [int]$DurationMs = 300) {
    $dur = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds($DurationMs))
    $ease = New-Object System.Windows.Media.Animation.CubicEase
    $ease.EasingMode = 'EaseOut'

    $animLeft = New-Object System.Windows.Media.Animation.DoubleAnimation
    $animLeft.To = $ToLeft
    $animLeft.Duration = $dur
    $animLeft.EasingFunction = $ease
    $Window.BeginAnimation([System.Windows.Window]::LeftProperty, $animLeft)

    $animTop = New-Object System.Windows.Media.Animation.DoubleAnimation
    $animTop.To = $ToTop
    $animTop.Duration = $dur
    $animTop.EasingFunction = $ease
    $Window.BeginAnimation([System.Windows.Window]::TopProperty, $animTop)
}

function Squeeze-Out([System.Windows.Window]$Window) {
    $slideDown = New-Object System.Windows.Media.Animation.DoubleAnimation
    $slideDown.To = $script:screen.Bottom + 10
    $slideDown.Duration = [System.Windows.Duration]::new([TimeSpan]::FromMilliseconds(300))
    $slideDown.EasingFunction = New-Object System.Windows.Media.Animation.CubicEase
    $slideDown.EasingFunction.EasingMode = 'EaseIn'
    $slideDown.Add_Completed({ $Window.Close() }.GetNewClosure())
    $Window.BeginAnimation([System.Windows.Window]::TopProperty, $slideDown)
}

function Dismiss-Notification([System.Windows.Window]$Window) {
    $idx = -1
    for ($i = 0; $i -lt $script:notifications.Count; $i++) {
        if ($script:notifications[$i].Window -eq $Window) { $idx = $i; break }
    }
    if ($idx -lt 0) { return }

    $entry = $script:notifications[$idx]
    if ($entry.Timer) { $entry.Timer.Stop() }
    $script:notifications.RemoveAt($idx)

    Squeeze-Out $Window

    $total = $script:notifications.Count
    for ($j = 0; $j -lt $total; $j++) {
        $w = $script:notifications[$j].Window
        Animate-Position $w $script:baseLeft (Get-SlotTop $j $total)
    }
}

function Add-Notification([string]$Title, [string]$Message, [string]$IconChar, [string]$IconColor) {
    $window = New-NotifyWindow $Title $Message $IconChar $IconColor

    # insert new at index 0 (top)
    $entry = @{ Window = $window; Timer = $null }
    $script:notifications.Insert(0, $entry)

    # reposition all notifications (anchored to bottom)
    $total = $script:notifications.Count
    for ($i = 0; $i -lt $total; $i++) {
        $w = $script:notifications[$i].Window
        Animate-Position $w $script:baseLeft (Get-SlotTop $i $total)
    }

    # close button
    $window.FindName('CloseBtn').Add_Click({ Dismiss-Notification $window }.GetNewClosure())

    # auto dismiss after 5s
    $timer = New-Object System.Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromSeconds(5)
    $timer.Add_Tick({
        $timer.Stop()
        Dismiss-Notification $window
    }.GetNewClosure())
    $timer.Start()
    $entry.Timer = $timer

    # if over max, squeeze out the oldest (bottom)
    if ($script:notifications.Count -gt $script:maxVisible) {
        $oldest = $script:notifications[$script:notifications.Count - 1]
        if ($oldest.Timer) { $oldest.Timer.Stop() }
        $script:notifications.RemoveAt($script:notifications.Count - 1)
        Squeeze-Out $oldest.Window
    }
}

function Process-QueueFile([string]$FilePath) {
    Start-Sleep -Milliseconds 50
    try {
        $data = Get-Content $FilePath -Raw -Encoding UTF8 | ConvertFrom-Json
        Remove-Item $FilePath -Force -ErrorAction SilentlyContinue
        Add-Notification $data.title $data.message $data.iconChar $data.iconColor
    } catch {
        Remove-Item $FilePath -Force -ErrorAction SilentlyContinue
    }
}

Get-ChildItem $queueDir -Filter '*.json' | Sort-Object CreationTime | ForEach-Object {
    Process-QueueFile $_.FullName
}

$pollTimer = New-Object System.Windows.Threading.DispatcherTimer
$pollTimer.Interval = [TimeSpan]::FromMilliseconds(200)
$pollTimer.Add_Tick({
    $files = Get-ChildItem $queueDir -Filter '*.json' -ErrorAction SilentlyContinue | Sort-Object CreationTime
    foreach ($f in $files) {
        Process-QueueFile $f.FullName
    }

    if ($script:notifications.Count -eq 0) {
        if (-not $script:idleSince) {
            $script:idleSince = Get-Date
        } elseif (((Get-Date) - $script:idleSince).TotalSeconds -gt 30) {
            $pollTimer.Stop()
            Remove-Item $pidFile -Force -ErrorAction SilentlyContinue
            [System.Windows.Application]::Current.Shutdown()
        }
    } else {
        $script:idleSince = $null
    }
})
$pollTimer.Start()

$app = New-Object System.Windows.Application
$app.ShutdownMode = 'OnExplicitShutdown'
$app.Run() | Out-Null
