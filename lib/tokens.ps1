# ---------------------------------------------------------------- tokens ----
# Your own token stats: a 30-day strip, streak, rank, badges and a joke line.
# tokens.py (next to widget.ps1) reads Claude Code's local transcripts and writes
# tokens.json; this module runs it in the background every few minutes and shows
# what it wrote. Nothing is sent anywhere and no tokens are spent. Needs Python
# (pythonw on PATH); without it the block stays hidden.

$TokScript   = Join-Path $script:Root 'tokens.py'
$TokJson     = Join-Path $script:Root 'tokens.json'
$TokMinutes  = 5
$TokRamp     = @('#1FFFFFFF', '#FF5C3A2C', '#FF8E4A33', '#FFC2603F', '#FFE8875F')  # empty -> busiest
$script:Tok      = $null
$script:TokProc  = $null
$script:TokTry   = [datetime]::MinValue
$script:TokStamp = $null
$script:TokQuip  = 0
$script:TokPython = $null
try { $script:TokPython = (Get-Command pythonw -ErrorAction Stop).Source } catch {}

foreach ($n in @('TokPanel', 'LblTok', 'LineTok', 'TokBar', 'LineTokStreak', 'LineTokRank', 'LineQuip',
                 'TokDetails', 'LineTokMore', 'LineTokMore2', 'LineTokLevel', 'BarTokLevel', 'TokBadges')) {
    $UI[$n] = $win.FindName($n)
}

function Format-Tok([double]$n) {
    $inv = [System.Globalization.CultureInfo]::InvariantCulture
    if ($n -ge 1e9) { return ($n / 1e9).ToString('0.0', $inv) + 'B' }
    if ($n -ge 1e6) { return ($n / 1e6).ToString('0.0', $inv) + 'M' }
    if ($n -ge 1e3) { return ($n / 1e3).ToString('0', $inv) + 'K' }
    return [string][int]$n
}

function Format-TokDay([string]$iso) {
    try { return ([datetime]::ParseExact($iso, 'yyyy-MM-dd', $null)).ToString('ddd, MMM d', [System.Globalization.CultureInfo]::InvariantCulture) }
    catch { return $iso }
}

# 30 cells, built once; recoloured on each update.
for ($i = 0; $i -lt 30; $i++) {
    $c = New-Object System.Windows.Controls.Border
    $c.CornerRadius = New-Object System.Windows.CornerRadius 2
    $c.Margin       = New-Object System.Windows.Thickness 0.8, 0, 0.8, 0
    $c.Background   = New-Brush $TokRamp[0]
    [void]$UI.TokBar.Children.Add($c)
}

$UI.LineQuip.add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    $script:TokQuip++
    Show-TokQuip
})

function Show-TokQuip {
    $q = @($script:Tok.quips)
    if (-not $q.Count) { return }
    # A new line every 30 seconds; a click skips ahead.
    $slot = [math]::Floor(([DateTimeOffset]::Now.ToUnixTimeSeconds()) / 30)
    $UI.LineQuip.Text = $q[[int](($slot + $script:TokQuip) % $q.Count)]
}

function Read-Tokens {
    try {
        $at = [System.IO.File]::GetLastWriteTimeUtc($TokJson)
        if ($at -eq $script:TokStamp) { return }
        $script:Tok = [System.IO.File]::ReadAllText($TokJson, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        $script:TokStamp = $at
    } catch {}
}

function Update-Tokens {
    if (-not $script:Cfg.showTokens -or -not $script:TokPython -or -not (Test-Path $TokScript)) {
        $UI.TokPanel.Visibility = 'Collapsed'; $UI.TokDetails.Visibility = 'Collapsed'
        return
    }
    if ($script:TokProc -and $script:TokProc.HasExited) { $script:TokProc = $null }
    if (-not $script:TokProc -and ([datetime]::Now - $script:TokTry).TotalMinutes -ge $TokMinutes) {
        $script:TokTry = Get-Date
        try {
            $script:TokProc = Start-Process -FilePath $script:TokPython -ArgumentList "`"$TokScript`"" `
                -WorkingDirectory $script:Root -WindowStyle Hidden -PassThru -ErrorAction Stop
        } catch {}
    }
    Read-Tokens
    $t = $script:Tok
    if (-not $t) { $UI.TokPanel.Visibility = 'Collapsed'; $UI.TokDetails.Visibility = 'Collapsed'; return }
    $UI.TokPanel.Visibility   = 'Visible'
    $UI.TokDetails.Visibility = 'Visible'

    $UI.LineTok.Text = "today $(Format-Tok $t.today)"
    $days = @($t.last30)
    for ($i = 0; $i -lt 30 -and $i -lt $days.Count; $i++) {
        $c = $UI.TokBar.Children[$i]
        $c.Background = New-Brush $TokRamp[[int]$days[$i].l]
        $c.ToolTip    = "$(Format-TokDay $days[$i].d)  ·  $(if ($days[$i].t) { (Format-Tok $days[$i].t) + ' tokens' } else { 'nothing' })"
        $c.Opacity    = $(if ($i -eq 29 -and -not $days[$i].t) { 0.6 } else { 1 })
    }

    $UI.LineTokStreak.Text = $(if ($t.streak) { "$($t.streak)-day streak  ·  best $($t.longest)" } else { "no streak  ·  best $($t.longest)" })
    $UI.LineTokRank.Text   = $t.rank.name
    Show-TokQuip

    $UI.LineTokMore.Text  = "$(Format-Tok $t.total) all-time  ·  $(Format-Tok $t.cacheRead) re-read from cache"
    $best = $(if ($t.best.d) { "best $(Format-Tok $t.best.t) on $((Format-TokDay $t.best.d).Substring(5))" } else { '' })
    $UI.LineTokMore2.Text = (@("peak $($t.peak.label)", $best, "$($t.activeDays) active days") | Where-Object { $_ }) -join '  ·  '
    $UI.LineTokLevel.Text = $(if ($t.rank.next) { "Level $($t.rank.level)  ·  $(Format-Tok $t.rank.toNext) to $($t.rank.next)" } else { "Level $($t.rank.level)  ·  max. Go outside." })
    $UI.BarTokLevel.Width = [math]::Max(3, $BarWidth * [math]::Min(1, [double]$t.rank.progress))

    $UI.TokBadges.Children.Clear()
    foreach ($b in @($t.badges)) {
        $chip = New-Object System.Windows.Controls.Border
        $chip.CornerRadius    = New-Object System.Windows.CornerRadius 7
        $chip.Padding         = New-Object System.Windows.Thickness 6, 1, 6, 2
        $chip.Margin          = New-Object System.Windows.Thickness 0, 0, 4, 4
        $chip.BorderThickness = New-Object System.Windows.Thickness 1
        $chip.ToolTip         = $(if ($b.on) { $b.why } else { "locked: $($b.why)" })
        $tb = New-Object System.Windows.Controls.TextBlock
        $tb.Text = $b.name; $tb.FontFamily = 'Segoe UI'; $tb.FontSize = 9.5
        if ($b.on) {
            $chip.Background = New-Brush '#26E8875F'; $chip.BorderBrush = New-Brush '#59E8875F'
            $tb.Foreground   = New-Brush '#FFF0B49A'
        } else {
            $chip.Background = New-Brush '#00000000'; $chip.BorderBrush = New-Brush '#1FFFFFFF'
            $tb.Foreground   = New-Brush '#FF5C5C66'
        }
        $chip.Child = $tb
        [void]$UI.TokBadges.Children.Add($chip)
    }
}

Read-Tokens
