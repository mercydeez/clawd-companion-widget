<#
  Development only: look at any animation of any character, frame by frame.
  Not part of the widget and not reachable from it.

    powershell -ExecutionPolicy Bypass -File tools\anim-preview.ps1
    powershell -ExecutionPolicy Bypass -File tools\anim-preview.ps1 -Shot out.png   # a sheet of every animation of
                                                 [-Character cosmo]              # one character, no window

  Pick a character and an animation, change the speed, pause, step with the buttons
  or the arrow keys (space - pause). The red line is the ground (y=55), the blue
  one the anchor (x=32): feet should stay on one and the body around the other.
#>
param([string]$Shot, [string]$Character = 'clawd')
Add-Type -AssemblyName PresentationCore, WindowsBase, PresentationFramework
$script:Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $script:Root 'lib\sprite.ps1')
$Zoom = 6
$names = @($script:SpriteDef.animations.PSObject.Properties | ForEach-Object { $_.Name })

if ($Shot) {
    # Every animation as a row of its frames, drawn straight into a bitmap.
    $frames = Get-SpriteFrames $Character
    $cell = 64 * 2; $labelW = 90
    $maxN = ($names | ForEach-Object { $script:SpriteAnims[$_].frames.Count } | Measure-Object -Maximum).Maximum
    $dv = New-Object System.Windows.Media.DrawingVisual
    [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($dv, 'NearestNeighbor')
    $dc = $dv.RenderOpen()
    $W = $labelW + $maxN * $cell; $H = $names.Count * $cell
    $dc.DrawRectangle((New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromRgb(0x1C, 0x1D, 0x22))), $null, (New-Object System.Windows.Rect 0, 0, $W, $H))
    $pen = New-Object System.Windows.Media.Pen ((New-Object System.Windows.Media.SolidColorBrush ([System.Windows.Media.Color]::FromArgb(90, 228, 122, 120))), 1)
    $tf = New-Object System.Windows.Media.Typeface 'Segoe UI'
    for ($r = 0; $r -lt $names.Count; $r++) {
        $a = $script:SpriteAnims[$names[$r]]
        $ft = New-Object System.Windows.Media.FormattedText $names[$r], ([System.Globalization.CultureInfo]::InvariantCulture), 'LeftToRight', $tf, 12, ([System.Windows.Media.Brushes]::Gainsboro), 1.0
        $dc.DrawText($ft, (New-Object System.Windows.Point 8, ($r * $cell + 54)))
        $gy = $r * $cell + 55 * 2 + 0.5
        $dc.DrawLine($pen, (New-Object System.Windows.Point $labelW, $gy), (New-Object System.Windows.Point ($labelW + $a.frames.Count * $cell), $gy))
        for ($i = 0; $i -lt $a.frames.Count; $i++) {
            if ($a.dim) { $dc.PushOpacity(0.5) }
            $dc.DrawImage($frames[$a.frames[$i]], (New-Object System.Windows.Rect ($labelW + $i * $cell), ($r * $cell), $cell, $cell))
            if ($a.dim) { $dc.Pop() }
        }
    }
    $dc.Close()
    $rtb = New-Object System.Windows.Media.Imaging.RenderTargetBitmap $W, $H, 96, 96, ([System.Windows.Media.PixelFormats]::Pbgra32)
    $rtb.Render($dv)
    $enc = New-Object System.Windows.Media.Imaging.PngBitmapEncoder
    $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($rtb))
    $fs = [System.IO.File]::Create($Shot); $enc.Save($fs); $fs.Close()
    "$Character -> $Shot"
    return
}

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Sprite preview (dev)" SizeToContent="WidthAndHeight" ResizeMode="NoResize"
        Background="#FF1C1D22" Foreground="#FFEAE5DD" FontFamily="Segoe UI" FontSize="12">
  <StackPanel Margin="14">
    <StackPanel Orientation="Horizontal" Margin="0,0,0,10">
      <ComboBox x:Name="Who" Width="130" Margin="0,0,8,0"/>
      <ComboBox x:Name="What" Width="130"/>
    </StackPanel>
    <Border Background="#FF25262D" BorderBrush="#22FFFFFF" BorderThickness="1" HorizontalAlignment="Left">
      <Canvas Width="$(64 * $Zoom)" Height="$(64 * $Zoom)">
        <Image x:Name="View" Width="$(64 * $Zoom)" Height="$(64 * $Zoom)" RenderOptions.BitmapScalingMode="NearestNeighbor"/>
        <Rectangle Canvas.Top="$(55 * $Zoom)" Width="$(64 * $Zoom)" Height="1" Fill="#99E47A78"/>
        <Rectangle Canvas.Left="$(32 * $Zoom)" Width="1" Height="$(64 * $Zoom)" Fill="#665BA8F0"/>
      </Canvas>
    </Border>
    <TextBlock x:Name="Info" Margin="0,8,0,8" FontFamily="Consolas" Foreground="#FFAAA59D"/>
    <StackPanel Orientation="Horizontal">
      <Button x:Name="Prev" Content="&#x25C0;" Width="34" Margin="0,0,4,0"/>
      <Button x:Name="Play" Content="Pause" Width="64" Margin="0,0,4,0"/>
      <Button x:Name="Next" Content="&#x25B6;" Width="34" Margin="0,0,12,0"/>
      <TextBlock Text="speed" VerticalAlignment="Center" Margin="0,0,6,0" Foreground="#FFAAA59D"/>
      <Slider x:Name="Speed" Width="130" Minimum="0.1" Maximum="3" Value="1" VerticalAlignment="Center"/>
      <TextBlock x:Name="SpeedText" Text="1.0x" Width="36" Margin="6,0,0,0" VerticalAlignment="Center"/>
    </StackPanel>
  </StackPanel>
</Window>
"@
$w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}; foreach ($n in 'Who', 'What', 'View', 'Info', 'Prev', 'Play', 'Next', 'Speed', 'SpeedText') { $ui[$n] = $w.FindName($n) }
foreach ($c in (Get-SpriteCharacters)) { [void]$ui.Who.Items.Add($c.id) }
foreach ($n in $names) { [void]$ui.What.Items.Add($n) }
$script:St = @{ frames = $null; anim = $null; i = 0; playing = $true }

function Show-Frame {
    $s = $script:St
    if (-not $s.frames -or -not $s.anim) { return }
    $a = $script:SpriteAnims[$s.anim]
    $s.i = (($s.i % $a.frames.Count) + $a.frames.Count) % $a.frames.Count
    $f = $a.frames[$s.i]
    $ui.View.Source  = $s.frames[$f]
    $ui.View.Opacity = $(if ($a.dim) { 0.5 } else { 1 })
    $ui.Info.Text    = "frame $($s.i + 1)/$($a.frames.Count)   atlas #$f (row $([math]::Floor($f / 8)), col $($f % 8))   $($a.ms[$s.i]) ms   priority $($a.priority)"
    $timer.Interval  = [TimeSpan]::FromMilliseconds([math]::Max(15, $a.ms[$s.i] / $ui.Speed.Value))
}
$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.add_Tick({ $script:St.i++; Show-Frame })
function Set-Playing([bool]$on) {
    $script:St.playing = $on
    $ui.Play.Content = $(if ($on) { 'Pause' } else { 'Play' })
    if ($on) { $timer.Start() } else { $timer.Stop() }
}
$ui.Who.add_SelectionChanged({ $script:St.frames = Get-SpriteFrames ([string]$ui.Who.SelectedItem); Show-Frame })
$ui.What.add_SelectionChanged({ $script:St.anim = [string]$ui.What.SelectedItem; $script:St.i = 0; Show-Frame })
$ui.Play.add_Click({ Set-Playing (-not $script:St.playing) })
$ui.Prev.add_Click({ Set-Playing $false; $script:St.i--; Show-Frame })
$ui.Next.add_Click({ Set-Playing $false; $script:St.i++; Show-Frame })
$ui.Speed.add_ValueChanged({ $ui.SpeedText.Text = ('{0:0.0}x' -f $ui.Speed.Value); Show-Frame })
$w.add_KeyDown({
    param($s, $e)
    switch ([string]$e.Key) {
        'Left'  { Set-Playing $false; $script:St.i--; Show-Frame; $e.Handled = $true }
        'Right' { Set-Playing $false; $script:St.i++; Show-Frame; $e.Handled = $true }
        'Space' { Set-Playing (-not $script:St.playing); $e.Handled = $true }
    }
})
$ui.Who.SelectedItem  = $Character
$ui.What.SelectedItem = 'idle'
Set-Playing $true
[void]$w.ShowDialog()
