<#
  Checks the sprite characters and the animation state machine (lib\sprite.ps1).
  No window, no Claude calls.

    powershell -ExecutionPolicy Bypass -File tools\sprite-test.ps1

  Atlases: 512x512, alpha only 0 or 255, every frame of a grounded animation stands
  on the ground line (feet in row y=54, nothing below). Config: every animation,
  mood and act points at frames and animations that exist. Machine: loops repeat,
  a shot plays once and hands back to the loop, priorities hold.
  Exit code 0 - all passed.
#>
Add-Type -AssemblyName PresentationCore, WindowsBase, PresentationFramework
Add-Type @'
public static class SpriteCheck {
    // px: BGRA of one 512x512 atlas. Returns pixels whose alpha is neither 0 nor 255.
    public static int SemiAlpha(byte[] px) { int n = 0; for (int i = 3; i < px.Length; i += 4) if (px[i] != 0 && px[i] != 255) n++; return n; }
    // Lowest row of the frame that has an opaque pixel, -1 if the frame is empty.
    public static int Bottom(byte[] px, int stride, int fx, int fy, int size) {
        for (int y = size - 1; y >= 0; y--) for (int x = 0; x < size; x++)
            if (px[(fy + y) * stride + (fx + x) * 4 + 3] != 0) return y;
        return -1;
    }
}
'@
$script:Root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $script:Root 'lib\sprite.ps1')

$script:Fail = 0
function Check([bool]$ok, [string]$what) { if (-not $ok) { $script:Fail++; "FAIL  $what" } }

Check ($null -ne $script:SpriteDef) 'characters.json loads'
$chars = Get-SpriteCharacters
Check ($chars.Count -eq @($script:SpriteDef.characters).Count) 'every listed character has a PNG'
$size = [int]$script:SpriteDef.frame; $cols = [int]$script:SpriteDef.columns
$ground = [int]$script:SpriteDef.origin.y - 1
# Animations whose frames leave the ground on purpose.
$airborne = @('celebrate', 'jump', 'surprised')

foreach ($ch in $chars) {
    $bi = New-Object System.Windows.Media.Imaging.BitmapImage
    $bi.BeginInit(); $bi.UriSource = New-Object System.Uri (Join-Path $SpriteDir "$($ch.id).png"); $bi.CacheOption = 'OnLoad'; $bi.EndInit()
    Check ($bi.PixelWidth -eq 512 -and $bi.PixelHeight -eq 512) "$($ch.id): 512x512"
    $src = New-Object System.Windows.Media.Imaging.FormatConvertedBitmap $bi, ([System.Windows.Media.PixelFormats]::Bgra32), $null, 0
    $stride = 512 * 4
    $px = New-Object byte[] ($stride * 512)
    $src.CopyPixels($px, $stride, 0)
    Check ([SpriteCheck]::SemiAlpha($px) -eq 0) "$($ch.id): alpha is 0 or 255 only"
    foreach ($name in $script:SpriteAnims.Keys) {
        if ($name -in $airborne) { continue }
        foreach ($f in $script:SpriteAnims[$name].frames) {
            $b = [SpriteCheck]::Bottom($px, $stride, ($f % $cols) * $size, [math]::Floor($f / $cols) * $size, $size)
            Check ($b -eq $ground) "$($ch.id): $name frame $f stands on y=$ground (bottom at $b)"
        }
    }
    Check ((Get-SpriteFrames $ch.id).Count -eq 64) "$($ch.id): 64 frames cut"
}

foreach ($name in $script:SpriteAnims.Keys) {
    $a = $script:SpriteAnims[$name]
    Check ($a.frames.Count -gt 0 -and $a.frames.Count -eq $a.ms.Count) "$name`: a duration for every frame"
    Check (@($a.frames | Where-Object { $_ -lt 0 -or $_ -gt 63 }).Count -eq 0) "$name`: frames within the atlas"
    Check (@($a.ms | Where-Object { $_ -lt 60 }).Count -eq 0) "$name`: no frame shorter than 60 ms"
}
foreach ($p in $script:SpriteDef.moods.PSObject.Properties) { Check ($script:SpriteAnims.ContainsKey([string]$p.Value)) "mood $($p.Name) -> $($p.Value) exists" }
foreach ($mood in 'sleep', 'doze', 'idle', 'work', 'wait', 'dead', 'offline') { Check ([bool]$script:SpriteDef.moods.$mood) "mood $mood is mapped" }
foreach ($x in $script:SpriteDef.idleActs)  { Check ($x.do -eq 'walk' -or $script:SpriteAnims.ContainsKey([string]$x.do)) "idle act $($x.do) exists" }
foreach ($x in $script:SpriteDef.clickActs) { Check ($script:SpriteAnims.ContainsKey([string]$x.do)) "click act $($x.do) exists" }

# --- machine ---
$s = New-SpriteMachine
$seen = @(1..9 | ForEach-Object { (Step-SpriteMachine $s).frame })
Check (($seen -join ',') -eq '0,1,2,3,4,5,6,7,0') 'idle loops'
Check (Start-SpriteShot $s 'wave') 'a shot starts over a loop'
$w = @(1..8 | ForEach-Object { (Step-SpriteMachine $s).name })
Check (@($w | Where-Object { $_ -ne 'wave' }).Count -eq 0) 'the shot plays all its frames'
$after = Step-SpriteMachine $s
Check ($after.name -eq 'idle' -and $after.frame -eq 0 -and -not $s.Shot) 'then the loop takes over from its first frame'
[void](Start-SpriteShot $s 'celebrate'); [void](Step-SpriteMachine $s)
Check (-not (Start-SpriteShot $s 'wave')) 'a lower shot does not interrupt a higher one'
Check ($s.Shot -eq 'celebrate') 'the higher one keeps playing'
Check (Start-SpriteShot $s 'surprised') 'an equal one does'
Set-SpriteLoop $s 'work'
Check ((Step-SpriteMachine $s).name -eq 'surprised') 'a new loop waits for the shot to end'
1..4 | ForEach-Object { [void](Step-SpriteMachine $s) }
Check ((Step-SpriteMachine $s).name -eq 'work') 'and starts after it'
Check (-not (Start-SpriteShot $s 'nope')) 'an unknown animation is refused'
Set-SpriteLoop $s 'nope'; Check ($s.Loop -eq 'work') 'an unknown loop is ignored'
$d = New-SpriteMachine; Set-SpriteLoop $d 'exhausted'
Check ((Step-SpriteMachine $d).dim) 'exhausted is dimmed'

# --- player: the machine driving a picture ---
$pl = New-Object Sprite.Player
$pl.Img = New-Object System.Windows.Shapes.Rectangle
$pl.Brush = New-Object System.Windows.Media.ImageBrush
$pl.Flip = New-Object System.Windows.Media.ScaleTransform 1, 1
$pl.Boxes = (Get-SpriteSheet $chars[0].id).boxes
$pl.X = 100; $pl.Target = 0
$ms = $pl.Tick(200)
Check ($pl.Walking -and $pl.M.Loop -eq 'walk' -and $pl.Flip.ScaleX -eq -1 -and $ms -eq 95) 'walks to a target on the left, mirrored'
1..80 | ForEach-Object { [void]$pl.Tick(200) }
Check (-not $pl.Walking -and $pl.X -eq 0 -and $pl.M.Loop -eq 'idle' -and $pl.Flip.ScaleX -eq 1) 'arrives, stops and faces front again'
$pl.BaseLoop = 'work'; [void]$pl.Tick(200)
Check ($pl.M.Name -eq 'work') 'the mood loop follows BaseLoop'
[void]$pl.M.StartShot('wave'); $pl.Target = 150; [void]$pl.Tick(200)
Check (-not $pl.Walking -and $pl.M.Name -eq 'wave') 'does not walk in the middle of a shot'
# One idle loop: a tick per pose, not per frame, and no time lost.
$pl.Target = [double]::NaN; $pl.BaseLoop = 'idle'; $pl.M.ClearShot()
do { [void]$pl.Tick(200) } until ($pl.M.Frame -eq 7)      # the last frame of idle: the next tick starts a loop
$b = $pl.Boxes; $runs = 1; foreach ($k in 1..7) { if ($b[$k] -ne $b[$k - 1]) { $runs++ } }
$ticks = 0; $total = 0
do { $total += $pl.Tick(200); $ticks++ } until ($pl.M.Frame -eq 7)
Check ($ticks -eq $runs -and $total -eq 3370) "idle holds a pose in one tick ($ticks ticks for 8 frames, $total ms)"
$pl.BaseLoop = 'work'; $pl.Still = $true
Check ($pl.Tick(200) -eq 1000 -and -not $pl.Walking -and -not $pl.M.Shot) 'reduced motion: one still frame a second, no shot, no walk'
Check ($pl.Brush.Viewbox -eq $pl.Boxes[24] -and $pl.Boxes[24].Y -eq 192 -and $pl.Boxes[24].Width -eq 64) 'and it is the first frame of what he is doing'
Check ($pl.Boxes[1] -eq $pl.Boxes[2] -or $pl.Boxes[0] -eq $pl.Boxes[3]) 'frames drawn the same share one place in the atlas'
Check ((Get-SpritePick $script:SpriteDef.idleActs 0.0) -eq 'walk' -and (Get-SpritePick $script:SpriteDef.idleActs 0.999) -eq 'jump') 'weighted pick covers both ends'

if ($script:Fail) { "$script:Fail failed"; exit 1 }
"all passed ($($chars.Count) characters, $($script:SpriteAnims.Count) animations)"
