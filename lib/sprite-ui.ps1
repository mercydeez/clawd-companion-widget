# ------------------------------------------------------------- sprite-ui ----
# The sprite characters in the widget. `character` in config.json: "classic" is
# the glyph Clawd of lib\mascot.ps1 with his skins, untouched; any id from
# characters\characters.json puts that character in his place.
#
# What the character does comes from the same observed facts as Clawd's moods
# (Set-MascotMood: sessions running, working, waiting; the main limit used up),
# plus two of its own: /usage not answering (offline) and the main limit dropping
# back after a reset (celebrate). Nothing here guesses what a session is doing.
#
# It costs little: the shared timer of lib\mascot-menu.ps1 ticks once per frame
# (95-230 ms; once a second when still) and a tick is one call into compiled code.

Add-Type -Namespace Win32 -Name Fore -MemberDefinition @'
    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern System.IntPtr GetForegroundWindow();
    [System.Runtime.InteropServices.DllImport("user32.dll")] static extern bool GetWindowRect(System.IntPtr h, out RECT r);
    [System.Runtime.InteropServices.DllImport("user32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode)]
    static extern int GetClassName(System.IntPtr h, System.Text.StringBuilder s, int n);
    public struct RECT { public int L, T, R, B; }
    // The foreground window covers a whole screen (a game, a video) and is not the desktop itself.
    public static bool IsFullscreen() {
        System.IntPtr h = GetForegroundWindow();
        if (h == System.IntPtr.Zero) return false;
        var c = new System.Text.StringBuilder(64);
        GetClassName(h, c, 64);
        string cls = c.ToString();
        if (cls == "Progman" || cls == "WorkerW" || cls == "Shell_TrayWnd") return false;
        RECT r;
        if (!GetWindowRect(h, out r)) return false;
        var b = System.Windows.Forms.Screen.FromHandle(h).Bounds;
        return r.L <= b.Left && r.T <= b.Top && r.R >= b.Right && r.B >= b.Bottom;
    }
'@ -ReferencedAssemblies System.Windows.Forms, System.Drawing

$SpriteSize = 1.0    # widget units per sprite pixel, before rounding to whole screen pixels
$SpriteMind = 400    # ms between looks at what the sessions are doing (Update-SpriteMind)
# Read once, not on every look.
$SpriteMoods = @{}
if ($script:SpriteDef) { foreach ($p in $script:SpriteDef.moods.PSObject.Properties) { $SpriteMoods[$p.Name] = [string]$p.Value } }
$SpriteAwake = @('idle', 'work', 'wait')

$script:Sp = @{
    id = ''; mood = ''; mindAt = [datetime]::MinValue; nextAct = (Get-Date).AddSeconds(8)
    offline = $false; pct = $null; paused = $false; unit = $SpriteSize
}
$script:SpritePreviews = @()   # the cards of the Settings window: @{ img; frames; fsm; due }

# A rectangle painted with a window onto the character's atlas (see Get-SpriteSheet).
$SpriteImg = New-Object System.Windows.Shapes.Rectangle
$SpriteBrush = New-Object System.Windows.Media.ImageBrush
$SpriteBrush.ViewboxUnits = 'Absolute'
$SpriteBrush.Stretch = 'Fill'
$SpriteImg.Fill = $SpriteBrush
[System.Windows.Media.RenderOptions]::SetBitmapScalingMode($SpriteImg, 'NearestNeighbor')
$SpriteImg.Visibility = 'Collapsed'
$SpriteImg.Cursor     = [System.Windows.Input.Cursors]::Hand
$SpriteImg.RenderTransformOrigin = New-Object System.Windows.Point 0.5, 0.5
$SpriteImg.RenderTransform = New-Object System.Windows.Media.ScaleTransform 1, 1
$SpriteImg.ContextMenu = $UI.Mascot.ContextMenu
[void]$UI.MascotArea.Children.Add($SpriteImg)

# The compiled half (lib\sprite.ps1): it owns every frame. PowerShell only tells it
# what the mood is, a few times a second.
$SpritePlayer = New-Object Sprite.Player
$SpritePlayer.Img  = $SpriteImg
$SpritePlayer.Brush = $SpriteBrush
$SpritePlayer.Flip = $SpriteImg.RenderTransform

# A click - a wave (or something rarer) and a heart; a double click - a jump.
$SpriteImg.add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    $script:Mz.idleSince = Get-Date
    if ($script:Sp.mood -in @('dead', 'offline')) { return }
    $act = $(if ($e.ClickCount -ge 2) { 'jump' } else { Get-SpritePick $script:SpriteDef.clickActs $script:Rnd.NextDouble() })
    if ($script:Sp.mood -in @('sleep', 'doze')) { $act = 'wake' }
    [void]$SpritePlayer.M.StartShot($act)
    Start-SpriteLove
})

# Petted - a heart floats up and fades. A WPF animation: no script runs for it.
function Start-SpriteLove {
    $l = $UI.MascotLove
    $head = 44 * $script:Sp.unit   # just above the head: the characters stand 41 pixels tall
    [System.Windows.Controls.Canvas]::SetLeft($l, $SpritePlayer.X + $MascotW / 2 - 5)
    $l.Visibility = 'Visible'
    $d = New-Object System.Windows.Duration ([TimeSpan]::FromMilliseconds(1100))
    $l.BeginAnimation([System.Windows.Controls.Canvas]::BottomProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation $head, ($head + 14), $d))
    $l.BeginAnimation([System.Windows.UIElement]::OpacityProperty, (New-Object System.Windows.Media.Animation.DoubleAnimation 1.0, 0.0, $d))
}

function Get-SpriteId {
    $id = ([string]$script:Cfg.character).ToLower()
    if (-not $id -or $id -eq 'classic' -or -not $script:SpriteDef) { return '' }
    if (-not (Test-Path (Join-Path $SpriteDir "$id.png"))) { return '' }
    return $id
}

# Clawd's animations asked for by the rest of the widget (a session finished its
# reply - jump...) - the nearest thing the sprites have. Called from Start-MascotAct.
function Start-SpriteAct([string]$name) {
    if ($name -in @('jump', 'celebrate', 'wave')) { [void]$SpritePlayer.M.StartShot($name) }
}

# Where a sprite pixel lands on the screen. The window is scaled (config `scale`)
# and so is the display (DPI): the size of a sprite pixel is rounded to a whole
# number of screen pixels and the player snaps its position to them.
function Sync-SpriteGrid {
    $sp = $script:Sp
    $dev = [double]$script:Cfg.scale
    $ox = 0.0; $by = 0.0
    try {
        $src = [System.Windows.PresentationSource]::FromVisual($win)
        if ($src) { $dev *= $src.CompositionTarget.TransformToDevice.M11 }
        $o = $UI.MascotArea.TransformToAncestor($win).Transform((New-Object System.Windows.Point 0, $UI.MascotArea.ActualHeight))
        $k = $dev / [double]$script:Cfg.scale
        $ox = $o.X * $k
        $by = $o.Y * $k
    } catch {}
    $sp.unit = [math]::Max(1, [math]::Round($SpriteSize * $dev)) / $dev
    $size = [int]$script:SpriteDef.frame
    $SpriteImg.Width  = $size * $sp.unit
    $SpriteImg.Height = $size * $sp.unit
    $SpritePlayer.Dev    = $dev
    $SpritePlayer.Ox     = $ox
    $SpritePlayer.Offset = $MascotW / 2 - [int]$script:SpriteDef.origin.x * $sp.unit
    # The ground line of the frame on the bottom of the area, on a whole screen pixel.
    $below = ($size - [int]$script:SpriteDef.origin.y) * $sp.unit
    [System.Windows.Controls.Canvas]::SetBottom($SpriteImg, -$below + ($by - [math]::Round($by)) / $dev)
}

# Every refresh of the widget (10 s) and every change in Settings.
function Update-Sprite {
    $sp = $script:Sp
    $id = Get-SpriteId
    if ($id -ne $sp.id) {
        $sp.id = $id
        $script:Mz.key = $null
        if ($id) {
            $sheet = Get-SpriteSheet $id
            $SpriteBrush.ImageSource = $sheet.atlas
            $SpritePlayer.Boxes = $sheet.boxes
            $SpritePlayer.Reset()
            $SpritePlayer.X      = $script:Mz.x
            $SpritePlayer.Target = [double]::NaN
            $sp.mindAt = [datetime]::MinValue
            $UI.Mascot.Visibility = 'Collapsed'
            $SpriteImg.Visibility = 'Visible'
            foreach ($n in 'MascotZ', 'MascotSoul', 'MascotTag', 'MascotLove', 'MascotBubble') { $UI[$n].Visibility = 'Collapsed' }
            foreach ($r in $script:Dust) { $r.Visibility = 'Collapsed' }
            foreach ($c in $script:Confetti) { $c.r.Visibility = 'Collapsed' }
        } else {
            $SpriteImg.Visibility    = 'Collapsed'
            $UI.Mascot.Visibility    = 'Visible'
            $UI.MascotTag.Visibility = 'Visible'
            # Clawd moves the heart himself: let go of what the animation holds.
            $UI.MascotLove.BeginAnimation([System.Windows.Controls.Canvas]::BottomProperty, $null)
            $UI.MascotLove.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null)
            $script:Mz.x = $SpritePlayer.X; $script:Mz.target = $null
        }
    }
    # A fullscreen app in front: nothing here is worth a frame of its game or film.
    $paused = $false
    try { $paused = [Win32.Fore]::IsFullscreen() } catch {}
    if ($paused -ne $sp.paused) { $sp.paused = $paused; Sync-Mascot }
    if (-not $id) { return }
    Sync-SpriteGrid
    Step-Hearts

    $sp.offline = ($null -eq $script:Usage -and [bool]$script:UsageError)
    # The main limit fell back: its window has reset.
    $pct = (Get-Limits $script:Usage).main.pct
    if ($null -ne $pct -and $null -ne $sp.pct -and ($sp.pct - $pct) -ge 20) { [void]$SpritePlayer.M.StartShot('celebrate') }
    if ($null -ne $pct) { $sp.pct = $pct }
}

# Every frame: the compiled player draws it; the mind below is looked at now and then.
function Step-Sprite {
    $span = [math]::Max(0, $UI.MascotArea.ActualWidth - $MascotW)
    $ms = $SpritePlayer.Tick($span)
    if ($mascotTimer.Interval.TotalMilliseconds -ne $ms) { $mascotTimer.Interval = [TimeSpan]::FromMilliseconds($ms) }
    $now = [datetime]::Now
    if (($now - $script:Sp.mindAt).TotalMilliseconds -ge $SpriteMind) { $script:Sp.mindAt = $now; Update-SpriteMind $now $span }
}

# What should he be doing? From the same observed facts as Clawd's moods.
function Update-SpriteMind([datetime]$now, [double]$span) {
    $m  = $script:Mz
    $sp = $script:Sp
    $pl = $SpritePlayer
    $m.tick++
    $mood = $(if ($m.force) { $m.force } else { $m.mood })
    if ($win.IsMouseOver) { $m.idleSince = $now }
    if ($mood -eq 'idle' -and -not $m.force -and ($now - $m.idleSince).TotalMinutes -ge 10) { $mood = 'doze' }
    if ($sp.offline -and $mood -ne 'dead' -and -not $m.force) { $mood = 'offline' }
    $motion = ([string]$script:Cfg.animation).ToLower()   # full | calm | off
    $pl.Still = ($motion -eq 'off')

    if ($sp.mood -in @('sleep', 'doze') -and $mood -in $SpriteAwake) { [void]$pl.M.StartShot('wake') }
    # A session has just stopped to wait for you.
    if ($mood -eq 'wait' -and $sp.mood -and $sp.mood -ne 'wait') { [void]$pl.M.StartShot('surprised') }
    $sp.mood = $mood
    $m.cur   = $mood
    $loop = $SpriteMoods[$mood]
    $pl.BaseLoop = $(if ($loop) { $loop } else { 'idle' })

    # Idle and free: now and then a stroll or a small act, never two in a row.
    if ($mood -ne 'idle') { $pl.Target = [double]::NaN }
    elseif ($motion -eq 'full' -and -not $pl.M.Shot -and -not $pl.Walking -and $now -ge $sp.nextAct) {
        $sp.nextAct = $now.AddSeconds($script:Rnd.Next(12, 40))
        $act = Get-SpritePick $script:SpriteDef.idleActs $script:Rnd.NextDouble()
        if ($act -eq 'walk') { $pl.Target = $script:Rnd.NextDouble() * $span }
        else                 { [void]$pl.M.StartShot($act) }
    }

    # "?" - a session waits for you; "x" - /usage does not answer.
    $bubble = $(if ($mood -eq 'wait') { '?' } elseif ($mood -eq 'offline') { [string][char]0x00D7 } else { '' })
    $b = $UI.MascotBubble
    if ($bubble) {
        if ($b.Text -ne $bubble -or $b.Visibility -ne 'Visible') {
            $b.Visibility = 'Visible'
            $b.Text       = $bubble
            $b.Foreground = New-Brush $(if ($bubble -eq '?') { $Palette.warn.Wpf } else { '#FF8B8B94' })
            [System.Windows.Controls.Canvas]::SetBottom($b, 34 * $sp.unit)
        }
        [System.Windows.Controls.Canvas]::SetLeft($b, $pl.X + $MascotW / 2 + 24 * $sp.unit)   # beside the head
    } elseif ($b.Visibility -ne 'Collapsed') {
        $b.Visibility = 'Collapsed'
    }

    # The hearts change with the limit (Update-Sprite, every refresh); here they only
    # need the frames of a lost heart blinking.
    if ($m.lostT -ge 0) { Step-Hearts }
}

# The character cards of the Settings window breathe too - on the same timer.
function Step-SpritePreviews {
    if (-not $script:SpritePreviews.Count) { return }
    if (-not $setWin.IsVisible) { $script:SpritePreviews = @(); return }
    $now = Get-Date
    foreach ($p in $script:SpritePreviews) {
        if ($now -lt $p.due) { continue }
        $p.fsm.Step()
        $p.img.Source = $p.frames[$p.fsm.Frame]
        $p.due = $now.AddMilliseconds($p.fsm.Ms)
    }
}

# A character's card: breathing, waving under the mouse; a click picks it.
function New-SpriteCard($ch) {
    $on = ($ch.id -eq (Get-SpriteId))
    $card = New-SkinCardBox $on
    $card.Width   = 93
    $card.Padding = New-Object System.Windows.Thickness 3, 0, 3, 5
    $img = New-Object System.Windows.Controls.Image
    [System.Windows.Media.RenderOptions]::SetBitmapScalingMode($img, 'NearestNeighbor')
    $img.Width = 64; $img.Height = 64
    $img.HorizontalAlignment = 'Center'
    $img.Margin = New-Object System.Windows.Thickness 0, -6, 0, -4   # the frame is empty above the head and below the feet
    $frames = Get-SpriteFrames $ch.id
    $img.Source = $frames[0]
    $pv = @{ img = $img; frames = $frames; fsm = (New-SpriteMachine); due = (Get-Date).AddMilliseconds($script:Rnd.Next(0, 900)) }
    $script:SpritePreviews += $pv
    $name = New-PanelText $ch.name 10.5 $(if ($on) { '#FFF4F4F5' } else { '#FFD4D4D8' })
    $name.FontWeight = 'SemiBold'; $name.TextAlignment = 'Center'
    $blurb = New-PanelText $ch.blurb 9 '#FF8B8B94'
    $blurb.TextAlignment = 'Center'; $blurb.TextWrapping = 'Wrap'; $blurb.Height = 25
    $blurb.Margin = New-Object System.Windows.Thickness 0, 1, 0, 0
    $box = New-Object System.Windows.Controls.StackPanel
    foreach ($x in $img, $name, $blurb) { [void]$box.Children.Add($x) }
    $card.Child = $box
    $card.Tag   = @{ id = $ch.id; pv = $pv }
    $card.add_MouseEnter({ param($s, $e) [void]$s.Tag.pv.fsm.StartShot('wave'); $s.Tag.pv.due = Get-Date })
    $card.add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; Set-Setting 'character' $s.Tag.id })
    return $card
}

# The "Character" block of the Look tab: the classic Clawd first, then the sprites.
function Add-SpriteCards($p) {
    $script:SpritePreviews = @()
    $chars = Get-SpriteCharacters
    if (-not $chars.Count) { return }
    [void]$p.Children.Add((New-SetHeader (T 'set.character')))
    $wrap = New-Object System.Windows.Controls.WrapPanel
    $classic = New-SkinCardBox (-not (Get-SpriteId))
    $classic.Width   = 93
    $classic.Padding = New-Object System.Windows.Thickness 3, 0, 3, 5
    $box = New-Object System.Windows.Controls.StackPanel
    $glyph = New-PanelText '>_' 24 '#FFD77757'   # he lives in the terminal; his real preview is the skin cards below
    $glyph.FontFamily = New-Object System.Windows.Media.FontFamily 'Consolas'
    $glyph.TextAlignment = 'Center'; $glyph.Height = 54; $glyph.Padding = New-Object System.Windows.Thickness 0, 12, 0, 0
    $name = New-PanelText (T 'set.characterClassic') 10.5 '#FFD4D4D8'
    $name.FontWeight = 'SemiBold'; $name.TextAlignment = 'Center'
    $blurb = New-PanelText (T 'set.characterClassicTip') 9 '#FF8B8B94'
    $blurb.TextAlignment = 'Center'; $blurb.TextWrapping = 'Wrap'; $blurb.Height = 25
    foreach ($x in $glyph, $name, $blurb) { [void]$box.Children.Add($x) }
    $classic.Child = $box
    $classic.add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true; Set-Setting 'character' 'classic' })
    [void]$wrap.Children.Add($classic)
    foreach ($ch in $chars) { [void]$wrap.Children.Add((New-SpriteCard $ch)) }
    [void]$p.Children.Add($wrap)
}
