# ---------------------------------------------------------------- events ----

$border = $win.Content
$border.add_MouseLeftButtonDown({
    try {
        $win.DragMove()
        # Save the position right after dragging: if the process is killed hard,
        # the coordinates are still not lost.
        $script:Cfg.left = [math]::Round($win.Left)
        $script:Cfg.top  = [math]::Round($win.Top)
        Save-Config $script:Cfg
    } catch {}
})
function Set-Details([bool]$open) {
    if ($open) {
        $UI.Details.Visibility = 'Visible'
        $UI.BtnToggle.Text     = [char]0x25B4
    } else {
        $UI.Details.Visibility = 'Collapsed'
        $UI.BtnToggle.Text     = [char]0x25BE
    }
    $script:Cfg.expanded = $open
    Save-Config $script:Cfg
}

$UI.BtnToggle.add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    Set-Details ($UI.Details.Visibility -ne 'Visible')
})
# Opened on button up, as the panel: on button down the widget itself takes focus.
$UI.BtnSettings.add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true })
$UI.BtnSettings.add_MouseLeftButtonUp({
    param($s, $e)
    $e.Handled = $true
    if ($setWin.IsVisible) { $setWin.Hide() } else { Show-Settings }
})
$UI.BtnHide.add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    $win.Hide()
})
# Claude Code's version: with an update out - update, otherwise its changelog.
$UI.LineVersion.add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    if (Test-UpdateAvailable) {
        Start-ClaudeUpdate
        Update-Widget
    } else {
        Start-Process $ChangelogPage
    }
})
$UI.LineClawdVer.add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    # A new release out - update to it; otherwise the changelog.
    if (Test-ClawdUpdate) { Start-ClawdUpdate; $script:ClawdVerKey = $null; Update-Widget }
    else                  { Open-ClawdChangelog }
})
$UI.Mascot.add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    $script:Mz.idleSince = Get-Date
    Start-MascotClick
})
# The panel opens on button up: on button down the widget itself takes focus,
# which would hide a panel opened at that moment.
$UI.TipBadge.add_MouseLeftButtonDown({ param($s, $e) $e.Handled = $true })
$UI.TipBadge.add_MouseLeftButtonUp({
    param($s, $e)
    $e.Handled = $true
    Show-Panel
})
# A reminder's Windows notification clicked - straight to the chat.
$notify.add_BalloonTipClicked({ if (-not $advWin.IsVisible) { Show-Panel } })
$UI.StatusRow.add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    Start-Process $StatusUrl
})
$UI.BtnLogin.add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    Start-ClaudeLogin
    if ($script:LoginProc -and -not $kick.IsEnabled) { $kick.Start() }
})
$UI.BtnExit.add_MouseLeftButtonDown({
    param($s, $e)
    $e.Handled = $true
    Stop-Widget
})

$timer = New-Object System.Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromSeconds([double]$script:Cfg.refreshSeconds)
$timer.add_Tick({
    # Hidden in the tray: only the tray icon is left to keep fresh - every third tick will do.
    if (-not $win.IsVisible) { $script:HiddenTick = ([int]$script:HiddenTick + 1) % 3; if ($script:HiddenTick) { return } }
    try { Update-Widget } catch {
        $UI.LineStamp.Text = T 'error'
        try {
            "$(Get-Date -Format s)`t$($_.Exception.Message)`t$($_.InvocationInfo.PositionMessage)" |
                Out-File (Join-Path $script:Root 'widget-error.log') -Append -Encoding utf8
        } catch {}
    }
})
$timer.Start()
# Back from the tray: do not wait for the next tick with numbers up to half a minute old.
$win.add_IsVisibleChanged({ if ($win.IsVisible -and $win.IsLoaded) { try { Update-Widget } catch {} } })

# The /usage reply arrives in a couple of seconds - after start and a manual refresh
# pick it up before the full tick.
$kick = New-Object System.Windows.Threading.DispatcherTimer
$kick.Interval = [TimeSpan]::FromMilliseconds(500)
$kick.add_Tick({
    if ($script:LoginProc) {
        if (-not $script:LoginProc.HasExited) { return }
        try { Update-Widget } catch {}
        return
    }
    Collect-UsageProbe
    if (-not $script:UsageProc) {
        $kick.Stop()
        try { Update-Widget } catch {}
    }
})
