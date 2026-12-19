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
    nomascot      = @{ showMascot = $false; showSky = $false }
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
        [System.IO.File]::WriteAllText($w, ([regex]::new('(?m)^Update-Texts\r?$')).Replace($t, "Update-Texts`r`n`$script:Mz.force = '$mood'$(if ($sett) { "`r`n`$win.add_ContentRendered({ Show-Settings })" })$(if ($hide) { "`r`n`$win.add_ContentRendered({ `$win.Hide() })" })", 1), (New-Object System.Text.UTF8Encoding $true))
    }
    $cfg | ConvertTo-Json | Out-File (Join-Path $root 'config.json') -Encoding utf8
    $env:CUW_READY_FILE = Join-Path $root 'ready.txt'
    $p = Start-Process powershell.exe -PassThru -WindowStyle Hidden -ArgumentList '-NoProfile', '-NonInteractive',
         '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $root 'widget.ps1')`""
    $t = 0; while (-not (Test-Path $env:CUW_READY_FILE) -and $t -lt 60 -and -not $p.HasExited) { Start-Sleep 1; $t++ }
    if ($p.HasExited -or $t -ge 60) {
        "{0,-13} did not start: {1}" -f $name, (Get-Content (Join-Path $root 'widget-error.log') -Tail 2 -ErrorAction SilentlyContinue)
    } else {
        Start-Sleep 12   # first /usage answer, first paint
        $p.Refresh(); $c1 = $p.TotalProcessorTime.TotalMilliseconds
        Start-Sleep $Seconds
        $p.Refresh(); $c2 = $p.TotalProcessorTime.TotalMilliseconds
        "{0,-13} {1,5:0.0}% of one core   {2} MB" -f $name, (($c2 - $c1) / ($Seconds * 10)), [math]::Round($p.WorkingSet64 / 1MB)
        if ($ShotDir) { if (-not [WinShot]::Save([uint32]$p.Id, (Join-Path $ShotDir "$name.png"))) { "          no visible window to capture" } }
        $err = Join-Path $root 'widget-error.log'
        if (Test-Path $err) { "          errors: $(Get-Content $err -Tail 2)" }
    }
    if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force }
    Start-Sleep 1
    Remove-Item $root -Recurse -Force -ErrorAction SilentlyContinue
}
