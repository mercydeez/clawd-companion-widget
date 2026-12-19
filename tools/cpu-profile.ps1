<#
  CPU of the widget, measured: runs sandboxed copies of the working tree (own folder,
  own mutex via CUW_SMOKE, like tools\smoke.ps1) with different config.json and reports
  the share of one core each used. The widget you are running is not touched; each copy
  shows its window for about a minute.

    powershell -ExecutionPolicy Bypass -File tools\cpu-profile.ps1 [-Seconds 30] [-Cases sprite-idle,classic-idle]
#>
param([int]$Seconds = 30, [string[]]$Cases, [string]$ShotDir)
# -ShotDir: also save a picture of each copy's window (PrintWindow: the window itself,
# whatever is in front of it) as <ShotDir>\<case>.png.
Add-Type -AssemblyName System.Drawing
Add-Type @'
using System; using System.Runtime.InteropServices;
public static class WinShot {
    public delegate bool P(IntPtr h, IntPtr l);
    [DllImport("user32.dll")] static extern bool EnumWindows(P p, IntPtr l);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
    [DllImport("user32.dll")] static extern bool IsWindowVisible(IntPtr h);
    [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h, out R r);
    [DllImport("user32.dll")] static extern bool PrintWindow(IntPtr h, IntPtr dc, uint flags);
    [DllImport("user32.dll")] public static extern bool SetProcessDPIAware();
    [DllImport("kernel32.dll")] public static extern bool QueryProcessCycleTime(IntPtr h, out ulong c);
    public struct R { public int L, T, Rt, B; }
    public static bool Save(uint pid, string path) {
        IntPtr best = IntPtr.Zero; int area = 0; R br = new R();
        EnumWindows((h, l) => { uint p; GetWindowThreadProcessId(h, out p); R r;
            if (p == pid && IsWindowVisible(h) && GetWindowRect(h, out r)) { int a = (r.Rt - r.L) * (r.B - r.T); if (a > area) { area = a; best = h; br = r; } }
            return true; }, IntPtr.Zero);
        if (best == IntPtr.Zero || area == 0) return false;
        using (var bmp = new System.Drawing.Bitmap(br.Rt - br.L, br.B - br.T))
        using (var g = System.Drawing.Graphics.FromImage(bmp)) {
            IntPtr dc = g.GetHdc(); PrintWindow(best, dc, 2); g.ReleaseHdc(dc);
            bmp.Save(path);
        }
        return true;
    }
}
'@ -ReferencedAssemblies System.Drawing
[void][WinShot]::SetProcessDPIAware()
$repo = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$quiet = @{ showChat = $false; showReminders = $false; showTasks = $false; showActions = $false
            showLists = $false; showAdvisor = $false; clawdSession = $false; theme = 'ember'; left = 60; top = 60 }
# _mood pins what the character does (the developer mode's switch), so that a case
# measures the same thing whatever your own sessions are doing at the moment.
$all = [ordered]@{
    nomascot      = @{ showMascot = $false; showSky = $false; _mood = 'idle' }
    'classic-idle' = @{ character = 'classic'; _mood = 'idle' }
    'classic-work' = @{ character = 'classic'; _mood = 'work' }
    'sprite-idle'  = @{ character = 'cosmo';   _mood = 'idle' }
    'sprite-work'  = @{ character = 'cosmo';   _mood = 'work' }
    'sprite-sleep' = @{ character = 'cosmo';   _mood = 'sleep' }
    'sprite-nosky' = @{ character = 'cosmo';   _mood = 'idle'; showSky = $false }
    'sprite-still' = @{ character = 'cosmo';   _mood = 'idle'; animation = 'off' }
    'still-nosky'  = @{ character = 'cosmo';   _mood = 'idle'; animation = 'off'; showSky = $false }
    'sprite-wait'  = @{ character = 'luna';    _mood = 'wait' }
    'settings'     = @{ character = 'mochi';   _mood = 'idle'; _settings = $true }
    'card-idle'    = @{ character = 'cosmo';   _mood = 'idle'; softwareRender = $false }   # drawn on the video card
    'classic-xmas' = @{ character = 'classic'; _mood = 'idle'; theme = 'christmas' }
    'sprite-xmas'  = @{ character = 'cosmo';   _mood = 'idle'; theme = 'christmas' }
    'hidden'       = @{ character = 'cosmo';   _mood = 'idle'; _hide = $true }
}
if (-not $Cases) { $Cases = @($all.Keys) }
$Cases = @($Cases | ForEach-Object { $_ -split ',' })   # -File passes "a,b" as one string
$env:CUW_SMOKE = '1'
foreach ($name in $Cases) {
    # Under the repo, not %TEMP%: a sandboxed parent process may see a private copy of AppData.
    $root = Join-Path $repo ".prof\$name"
    Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory $root -Force | Out-Null
    foreach ($d in 'lib', 'skins', 'characters') { if (Test-Path (Join-Path $repo $d)) { Copy-Item (Join-Path $repo $d) $root -Recurse } }
    Copy-Item (Join-Path $repo '*.xaml'), (Join-Path $repo '*.md'), (Join-Path $repo 'widget.ps1') $root
    Copy-Item (Join-Path $repo 'tokens.json') $root -ErrorAction SilentlyContinue   # stats shown, tokens.py not run
    $cfg = @{}; foreach ($k in $quiet.Keys) { $cfg[$k] = $quiet[$k] }; foreach ($k in $all[$name].Keys) { $cfg[$k] = $all[$name][$k] }
    $mood = $cfg._mood; $cfg.Remove('_mood')
    $hide = $cfg._hide; $cfg.Remove('_hide')
    $sett = $cfg._settings; $cfg.Remove('_settings')
    if ($mood) {
        $w = Join-Path $root 'widget.ps1'
        $t = [System.IO.File]::ReadAllText($w)
        [System.IO.File]::WriteAllText($w, ([regex]::new('(?m)^Update-Texts\r?$')).Replace($t, "Update-Texts`r`n. (Join-Path `$script:Root 'prof-hook.ps1')`r`n`$script:Mz.force = '$mood'`r`n`$win.add_ContentRendered({ `"ui=`$([AppDomain]::GetCurrentThreadId()) tier `$([System.Windows.Media.RenderCapability]::Tier -shr 16) mode `$(([System.Windows.Interop.HwndSource]::FromVisual(`$win)).CompositionTarget.RenderMode)`" | Out-File (Join-Path `$script:Root 'tier.txt') })$(if ($sett) { "`r`n`$win.add_ContentRendered({ Show-Settings })" })$(if ($hide) { "`r`n`$win.add_ContentRendered({ `$win.Hide() })" })", 1), (New-Object System.Text.UTF8Encoding $true))
    }
    $cfg | ConvertTo-Json | Out-File (Join-Path $root 'config.json') -Encoding utf8
    # Where the UI thread's time goes, by dispatcher priority: Render = layout and drawing
    # commands, Background = timers (the mascot's, the refresh), Input, Normal = the rest.
    @'
Add-Type -ReferencedAssemblies WindowsBase -TypeDefinition @"
using System; using System.Diagnostics; using System.Collections.Generic; using System.Windows.Threading;
public static class DispProf {
    static Dictionary<DispatcherOperation, long> open = new Dictionary<DispatcherOperation, long>();
    public static Dictionary<string, double> Ms = new Dictionary<string, double>();
    public static Dictionary<string, int> N = new Dictionary<string, int>();
    public static void Hook(Dispatcher d) {
        d.Hooks.OperationStarted += (s, e) => { open[e.Operation] = Stopwatch.GetTimestamp(); };
        d.Hooks.OperationCompleted += (s, e) => { long t; if (!open.TryGetValue(e.Operation, out t)) return; open.Remove(e.Operation);
            string k = e.Operation.Priority.ToString(); double ms = (Stopwatch.GetTimestamp() - t) * 1000.0 / Stopwatch.Frequency;
            double v; Ms.TryGetValue(k, out v); Ms[k] = v + ms; int n; N.TryGetValue(k, out n); N[k] = n + 1; };
        d.Hooks.OperationAborted += (s, e) => { open.Remove(e.Operation); };
    }
    public static string Take() { var l = new List<string>(); foreach (var k in Ms.Keys) l.Add(k + " " + (int)Ms[k] + "ms/" + N[k]); Ms.Clear(); N.Clear(); l.Sort(); return string.Join(", ", l); }
}
"@
[DispProf]::Hook($win.Dispatcher)
$script:ProfTimer = New-Object System.Windows.Threading.DispatcherTimer
$script:ProfTimer.Interval = [TimeSpan]::FromSeconds(20)
# And the refresh (Update-Widget), by the functions it calls.
$script:FT = @{}
foreach ($f in 'Update-Widget', 'Sync-Config', 'Collect-UsageProbe', 'Get-Limits', 'Get-Sessions', 'Update-ClawdSession', 'Set-Skin', 'Set-Theme',
               'Sync-Mascot', 'Update-Advisor', 'Update-Tasks', 'Update-Actions', 'Update-RemoteFeed', 'Update-Badge', 'Update-Settings',
               'Update-History', 'Update-Tokens', 'Update-Sprite', 'Set-TrayIcon', 'Set-Period', 'Step-Sprite', 'Update-SpriteMind', 'Step-Sky', 'Step-SpritePreviews', 'Step-Mascot', 'Step-Hearts', 'Step-Scene', 'Step-Christmas', 'Get-MascotGeo', 'Get-Halves', 'Get-MouseLook', 'Step-MascotAct') {
    $cmd = Get-Command $f -CommandType Function -ErrorAction SilentlyContinue
    if (-not $cmd -or (Test-Path "function:${f}__o")) { continue }   # wrapped twice would call itself
    Set-Item "function:script:${f}__o" $cmd.ScriptBlock
    Set-Item "function:script:$f" ([scriptblock]::Create("`$sw = [Diagnostics.Stopwatch]::StartNew(); try { ${f}__o @args } finally { `$script:FT['$f'] += `$sw.Elapsed.TotalMilliseconds }"))
}
$script:ProfTimer.add_Tick({
    $fn = ($script:FT.GetEnumerator() | Sort-Object Value -Descending | Select-Object -First 8 | ForEach-Object { "$($_.Key) $([int]$_.Value)" }) -join ', '
    $script:FT = @{}
    "20 s: $([DispProf]::Take())`n          refresh ms: $fn" | Out-File (Join-Path $script:Root 'prof.txt') -Append
})
$script:ProfTimer.Start()
# More probes of your own: a script named by CUW_PROF_EXTRA runs here, inside each copy.
if ($env:CUW_PROF_EXTRA) { . $env:CUW_PROF_EXTRA }
'@ | Out-File (Join-Path $root 'prof-hook.ps1') -Encoding utf8
    $env:CUW_READY_FILE = Join-Path $root 'ready.txt'
    $p = Start-Process powershell.exe -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile', '-NonInteractive',
         '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $root 'widget.ps1')`""
    $t = 0; while (-not (Test-Path $env:CUW_READY_FILE) -and $t -lt 60 -and -not $p.HasExited) { Start-Sleep 1; $t++ }
    if ($p.HasExited -or $t -ge 60) {
        "{0,-13} did not start: {1}" -f $name, (Get-Content (Join-Path $root 'widget-error.log') -Tail 2 -ErrorAction SilentlyContinue)
    } else {
        Start-Sleep 12   # first /usage answer, first paint
        # Cycles as well as time: at low load the CPU clocks down, so the same work takes
        # longer and "% of a core" understates a cut. Cycles count the work itself.
        $p.Refresh(); $c1 = $p.TotalProcessorTime.TotalMilliseconds; $y1 = [uint64]0; [void][WinShot]::QueryProcessCycleTime($p.Handle, [ref]$y1)
        $th1 = @{}; foreach ($x in $p.Threads) { try { $th1[$x.Id] = $x.TotalProcessorTime.TotalMilliseconds } catch {} }
        Start-Sleep $Seconds
        $p.Refresh(); $c2 = $p.TotalProcessorTime.TotalMilliseconds; $y2 = [uint64]0; [void][WinShot]::QueryProcessCycleTime($p.Handle, [ref]$y2)
        # Which threads: "ui" is the one that runs the script and layout (the oldest), the rest is WPF's renderer, GC...
        $ui = 0; $tf = Join-Path $root 'tier.txt'; if ((Test-Path $tf) -and (Get-Content $tf -Raw) -match 'ui=(\d+)') { $ui = [int]$Matches[1] }
        $threads = @(foreach ($x in $p.Threads) { try { [pscustomobject]@{ id = $x.Id; ms = $x.TotalProcessorTime.TotalMilliseconds - [double]$th1[$x.Id] } } catch {} }) |
                   Sort-Object ms -Descending
        $alive = @{}; foreach ($x in $p.Threads) { $alive[$x.Id] = 1 }
        $gone  = @($th1.Keys | Where-Object { -not $alive[$_] }).Count
        $born  = @($threads | Where-Object { -not $th1.ContainsKey($_.id) }).Count
        $sum   = ($threads | Measure-Object ms -Sum).Sum
        $threads = $threads | Select-Object -First 4
        $split = "threads now $($alive.Count), born $born, gone $gone, living sum $('{0:0.0}' -f ($sum / ($Seconds * 10)))%: " + ($threads | ForEach-Object { "{0} {1:0.0}%" -f $(if ($_.id -eq $ui) { 'ui' } else { "t$($_.id)" }), ($_.ms / ($Seconds * 10)) }) -join ', '
        if (Get-Process LogonUI -ErrorAction SilentlyContinue) { "          screen locked: the widget pauses its animation, this is the paused cost" }
        "{0,-13} {1,5:0.0}% of one core   {4,4:0} Mcycles/s   {2} MB   ({3})" -f $name, (($c2 - $c1) / ($Seconds * 10)), [math]::Round($p.WorkingSet64 / 1MB), $split, (($y2 - $y1) / 1e6 / $Seconds)
        if (Test-Path (Join-Path $root 'prof.txt')) { "          ui thread, $((Get-Content (Join-Path $root 'prof.txt') -Tail 2) -join "`n")" }
        if (Test-Path (Join-Path $root 'tier.txt')) { "          render $(Get-Content (Join-Path $root 'tier.txt'))" }
        if ($ShotDir) { if (-not [WinShot]::Save([uint32]$p.Id, (Join-Path $ShotDir "$name.png"))) { "          no visible window to capture" } }
        $err = Join-Path $root 'widget-error.log'
        if (Test-Path $err) { "          errors: $(Get-Content $err -Tail 2)" }
    }
    if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force }
    Start-Sleep 1
    Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
}
