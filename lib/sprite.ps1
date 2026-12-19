# ---------------------------------------------------------------- sprite ----
# The sprite animation engine, without any widget in it: the animation table of
# characters\characters.json, the frames of a character's atlas and a small state
# machine. The widget (lib\sprite-ui.ps1), tools\anim-preview.ps1 and
# tools\sprite-test.ps1 all run on this file alone. Needs $script:Root and WPF.
#
# A character is one 512x512 PNG: 8x8 frames of 64x64, frame n = row * 8 + column.
# Every character shares the same animations, so a new one is a PNG and one line
# in characters.json.

$SpriteDir = Join-Path $script:Root 'characters'
$script:SpriteDef   = $null
$script:SpriteAnims = @{}    # name -> @{ frames = int[]; ms = int[]; priority; dim }
$script:SpriteAtlas = @{}    # character id -> frames (ImageSource[])
$script:SpriteSheet = @{}   # id -> @{ atlas; boxes }
try {
    $script:SpriteDef = [System.IO.File]::ReadAllText((Join-Path $SpriteDir 'characters.json'), [System.Text.Encoding]::UTF8) | ConvertFrom-Json
    foreach ($p in $script:SpriteDef.animations.PSObject.Properties) {
        $frames = @($p.Value.frames | ForEach-Object { [int]$_ })
        $ms     = @($p.Value.ms | ForEach-Object { [int]$_ })
        if ($ms.Count -eq 1) { $ms = @($ms[0]) * $frames.Count }   # one duration for every frame
        $script:SpriteAnims[$p.Name] = @{ frames = $frames; ms = $ms; priority = [int]$p.Value.priority; dim = [bool]$p.Value.dim }
    }
} catch { $script:SpriteDef = $null; $script:SpriteAnims = @{} }

# The characters that can be shown: listed in characters.json and with a PNG next to it.
function Get-SpriteCharacters {
    if (-not $script:SpriteDef) { return ,@() }
    return ,@($script:SpriteDef.characters | Where-Object { Test-Path (Join-Path $SpriteDir "$($_.id).png") })
}

# The 64 frames of a character, cut from its atlas once and frozen: showing a
# frame afterwards is a single Source assignment.
# The whole atlas and where each frame is in it: @{ atlas; boxes }. What the widget's
# character draws from - one texture that stays on the video card, and a frame is a
# move of the brush's window over it. (Giving an Image a new bitmap per frame makes
# WPF build a texture per frame: measured, several ms of CPU each.)
function Get-SpriteSheet([string]$id) {
    [void](Get-SpriteFrames $id)
    return $script:SpriteSheet[$id]
}

function Get-SpriteFrames([string]$id) {
    if ($script:SpriteAtlas.ContainsKey($id)) { return ,$script:SpriteAtlas[$id] }
    $bi = New-Object System.Windows.Media.Imaging.BitmapImage
    $bi.BeginInit()
    $bi.UriSource   = New-Object System.Uri (Join-Path $SpriteDir "$id.png")
    $bi.CacheOption = 'OnLoad'
    $bi.EndInit()
    $bi.Freeze()
    $size = [int]$script:SpriteDef.frame
    $cols = [int]$script:SpriteDef.columns
    $frames = New-Object 'System.Windows.Media.ImageSource[]' ([int]($bi.PixelWidth / $size) * [int]($bi.PixelHeight / $size))
    $seen = @{}; $first = @{}
    $boxes = New-Object 'System.Windows.Rect[]' $frames.Count
    for ($i = 0; $i -lt $frames.Count; $i++) {
        $rect = New-Object System.Windows.Int32Rect (($i % $cols) * $size), ([math]::Floor($i / $cols) * $size), $size, $size
        $f = New-Object System.Windows.Media.Imaging.CroppedBitmap $bi, $rect
        $f.Freeze()
        # Frames drawn the same share one bitmap (idle holds a pose for several frames):
        # the player then sees nothing changed and WPF redraws nothing.
        $px = New-Object byte[] ($size * $size * 4)
        $f.CopyPixels($px, $size * 4, 0)
        $key = [Convert]::ToBase64String($px)
        if (-not $seen.ContainsKey($key)) { $seen[$key] = $f; $first[$key] = $rect }
        $frames[$i] = $seen[$key]
        $r = $first[$key]
        # A brush counts in the picture's own units, which are pixels only at 96 DPI.
        $u = $bi.Width / $bi.PixelWidth
        $boxes[$i] = New-Object System.Windows.Rect ($r.X * $u), ($r.Y * $u), ($r.Width * $u), ($r.Height * $u)
    }
    $script:SpriteSheet[$id] = @{ atlas = $bi; boxes = $boxes }
    $script:SpriteAtlas[$id] = $frames
    return ,$frames
}

# --- state machine ------------------------------------------------------------
# A loop (what the character does while nothing else happens: idle, work, sleep)
# and at most one shot on top of it (wave, jump): the shot plays once and the loop
# takes over again. A shot interrupts a shot of the same or lower priority, never
# a higher one. Any animation can be either: the loop repeats it, a shot plays it once.
#
# Compiled, not PowerShell: it runs for every frame of every visible character,
# and measured in the widget the interpreted version cost more CPU than drawing did.
# Player is the machine plus the one Image it drives: frame, flip, dimming, the
# walk to a target and the snapping of the picture to whole screen pixels.

if (-not ('Sprite.Machine' -as [type])) {
    Add-Type -ReferencedAssemblies PresentationCore, PresentationFramework, WindowsBase, System.Xaml -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Windows.Controls;
using System.Windows.Media;

namespace Sprite {
    public class Anim { public int[] Frames; public int[] Ms; public int Priority; public bool Dim; }

    public class Machine {
        public static Dictionary<string, Anim> Anims = new Dictionary<string, Anim>();
        public string Loop = "idle";
        public string Shot;
        int i = -1;
        // What Step() arrived at.
        public string Name = "idle"; public int Frame; public int Ms = 180; public bool Dim;

        public void SetLoop(string name) {
            if (name == null || !Anims.ContainsKey(name) || Loop == name) return;
            Loop = name;
            if (Shot == null) i = -1;   // a playing shot finishes first, then the new loop starts
        }
        public bool StartShot(string name) {
            if (name == null || !Anims.ContainsKey(name)) return false;
            if (Shot != null && Anims[Shot].Priority > Anims[name].Priority) return false;
            Shot = name; i = -1;
            return true;
        }
        // Moves past the following frames of the current animation that are drawn like the
        // current one (never past its end) and returns how long they would have stayed.
        public int SkipSame(System.Windows.Rect[] boxes) {
            Anim a = Anims[Name];
            int more = 0;
            while (i + 1 < a.Frames.Length && boxes[a.Frames[i + 1]] == boxes[a.Frames[i]]) { i++; more += a.Ms[i]; }
            return more;
        }
        public void ClearShot() { if (Shot != null) { Shot = null; i = -1; } }
        public void Step() {
            string name = Shot ?? Loop;
            Anim a = Anims[name];
            i++;
            if (i >= a.Frames.Length) {
                i = 0;
                if (Shot != null) { Shot = null; name = Loop; a = Anims[name]; }
            }
            Name = name; Frame = a.Frames[i]; Ms = a.Ms[i]; Dim = a.Dim;
        }
    }

    public class Player {
        public Machine M = new Machine();
        public System.Windows.FrameworkElement Img;   // filled with Brush
        public ImageBrush Brush;
        public System.Windows.Rect[] Boxes;
        public ScaleTransform Flip;
        public string BaseLoop = "idle";  // what the mood asks for; "walk" replaces it on the way to Target
        public bool Still;                // reduced motion: the first frame of BaseLoop, once a second
        public double X = -1;             // left edge of the character's slot, widget units
        public double Target = double.NaN;
        public int Dir = 1;
        public bool Walking;
        public double Speed = 22;         // widget units per second
        public double Offset;             // from X to the left edge of the picture
        public double Ox, Dev = 1;        // the area's left edge in screen pixels; screen pixels per unit
        int shown = -1, lastMs = 180;
        double lastLeft = double.NaN;

        public void Reset() { shown = -1; lastLeft = double.NaN; }

        // One frame on. span - how far X may go. Returns the milliseconds this frame stays.
        public int Tick(double span) {
            if (X < 0) X = span / 2;
            if (X > span) X = span;
            if (!double.IsNaN(Target) && Target > span) Target = span;
            Walking = false;
            if (!double.IsNaN(Target) && M.Shot == null && !Still) {
                double step = Speed * lastMs / 1000.0, d = Target - X;
                if (Math.Abs(d) <= step) { X = Target; Target = double.NaN; }
                else { Dir = Math.Sign(d); X += step * Dir; Walking = true; }
            }
            M.SetLoop(Walking ? "walk" : BaseLoop);
            int frame, ms; bool dim;
            if (Still) {
                Anim a = Machine.Anims[Machine.Anims.ContainsKey(BaseLoop) ? BaseLoop : "idle"];
                M.ClearShot();
                frame = a.Frames[0]; ms = 1000; dim = a.Dim;
            } else {
                M.Step();
                frame = M.Frame; ms = M.Ms; dim = M.Dim;
                // Frames drawn the same are one pose: wait them out in one tick.
                // Not while walking: each tick is also a step across the widget.
                if (!Walking && Boxes != null) ms += M.SkipSame(Boxes);
            }
            if (frame != shown && Boxes != null) { if (Brush.Viewbox != Boxes[frame]) Brush.Viewbox = Boxes[frame]; shown = frame; }
            double op = dim ? 0.5 : 1.0;
            if (Img.Opacity != op) Img.Opacity = op;
            double sx = (Walking && Dir < 0) ? -1 : 1;
            if (Flip.ScaleX != sx) Flip.ScaleX = sx;
            // Whole screen pixels, or nearest-neighbour scaling draws columns of uneven width.
            double left = (Math.Round(Ox + (X + Offset) * Dev) - Ox) / Dev;
            if (left != lastLeft) { Canvas.SetLeft(Img, left); lastLeft = left; }
            lastMs = ms;
            return ms;
        }
    }
}
'@
}
[Sprite.Machine]::Anims.Clear()
foreach ($name in $script:SpriteAnims.Keys) {
    $a = $script:SpriteAnims[$name]
    $x = New-Object Sprite.Anim
    $x.Frames = [int[]]$a.frames; $x.Ms = [int[]]$a.ms; $x.Priority = $a.priority; $x.Dim = $a.dim
    [Sprite.Machine]::Anims[$name] = $x
}

function New-SpriteMachine { return New-Object Sprite.Machine }
function Set-SpriteLoop($s, [string]$name) { $s.SetLoop($name) }
function Start-SpriteShot($s, [string]$name) { return $s.StartShot($name) }
# One frame on: what to show and for how long.
function Step-SpriteMachine($s) {
    $s.Step()
    return @{ name = $s.Name; frame = $s.Frame; ms = $s.Ms; dim = $s.Dim }
}

# 'do' of one of @{ do; weight }, by weight; $roll - a number in [0, 1).
function Get-SpritePick($list, [double]$roll) {
    $sum = 0.0
    foreach ($x in $list) { $sum += [double]$x.weight }
    $at = $roll * $sum
    foreach ($x in $list) {
        $at -= [double]$x.weight
        if ($at -lt 0) { return [string]$x.do }
    }
    return [string]@($list)[-1].do
}
