# --- Benchmark (free since 4.3.3) -----------------------------------------------------------------
# Moved from the Premium pack so every user can measure before/after. The Premium pack may redefine
# these with the same code; that is harmless.
$PowerModes = @(
    @{ Id = 'perf'; Guid = [guid]'ded574b5-45a0-4f42-8737-46345c09c238'; Name = 'Best performance'
       Desc = 'Full speed for games - the CPU and GPU run flat out, so the laptop gets warmer and the fans spin up. Best while plugged in.' }
    @{ Id = 'bal';  Guid = [guid]::Empty; Name = 'Balanced'
       Desc = 'Windows trades speed against heat and battery on its own. A sensible everyday default.' }
    @{ Id = 'eff';  Guid = [guid]'961cc777-2547-4f9d-8174-7d86181b8a7a'; Name = 'Best power efficiency'
       Desc = 'Coolest, quietest and the longest battery life. Best away from a charger, or when you are not gaming.' }
)

function Get-PowerOverlayId {
    try {
        $g = [guid]::Empty
        if ([Cali.Power]::PowerGetEffectiveOverlayScheme([ref]$g) -eq 0) {
            # $PowerModes includes Balanced as the zero guid, so that is matched above. Anything
            # left here is a vendor or future mode we don't model - don't pretend it's Balanced.
            foreach ($m in $PowerModes) { if ($m.Guid -eq $g) { return $m.Id } }
            return 'unknown'
        }
    } catch { }
    $null
}

# @{ Present; Percent; OnAC } from the battery, or Present=$false if there is none.
function Get-BatteryInfo {
    try {
        $b = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)[0]
        if ($b) { return @{ Present = $true; Percent = [int]$b.EstimatedChargeRemaining; OnAC = ($b.BatteryStatus -ne 1) } }
    } catch { }
    @{ Present = $false; Percent = 0; OnAC = $true }
}

# --- Responsiveness benchmark (#9) -----------------------------------------------------------
# Measures what tuning actually changes - timer precision, scheduling jitter and CPU speed - in a
# background runspace so the window stays responsive. This is NOT in-game FPS (use an in-game FPS
# counter for that); it's a reproducible "how snappy is Windows right now" score for before/after.
$benchScript = {
    $out = @{}
    try {
        Add-Type -Namespace Bench -Name T -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("ntdll.dll")] public static extern int NtQueryTimerResolution(out uint max, out uint min, out uint cur);
'@
        $maxR = 0; $minR = 0; $curR = 0
        [void][Bench.T]::NtQueryTimerResolution([ref]$maxR, [ref]$minR, [ref]$curR)
        $out.TimerMs = [math]::Round($curR / 10000.0, 3)
    } catch { $out.TimerMs = 0 }
    # Scheduling jitter: how close Sleep(1 ms) actually lands, 300 times.
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $samples = New-Object System.Collections.Generic.List[double]
    for ($i = 0; $i -lt 300; $i++) { $t0 = $sw.Elapsed.TotalMilliseconds; [Threading.Thread]::Sleep(1); $samples.Add($sw.Elapsed.TotalMilliseconds - $t0) }
    $out.AvgSleepMs = [math]::Round(($samples | Measure-Object -Average).Average, 3)
    $out.MaxSleepMs = [math]::Round(($samples | Measure-Object -Maximum).Maximum, 3)
    # CPU burst: fixed workload, warmup discarded, best (min) of 5 - the most reproducible.
    try {
        Add-Type -Namespace Bench -Name Cpu -MemberDefinition @'
public static double Burst(long n) { var sw = System.Diagnostics.Stopwatch.StartNew(); double x = 0; for (long j = 0; j < n; j++) { x += System.Math.Sqrt((double)j) * 1.0000001; } sw.Stop(); if (x < 0) System.Console.Write(x); return sw.Elapsed.TotalMilliseconds; }
'@
        [void][Bench.Cpu]::Burst(80000000)
        $runs = 1..5 | ForEach-Object { [Bench.Cpu]::Burst(80000000) }
        $out.CpuMs = [math]::Round((($runs | Measure-Object -Minimum).Minimum), 1)
    } catch { $out.CpuMs = 0 }
    $out
}

function Save-Benchmark { try { @{ Before = $script:BenchBefore; After = $script:BenchAfter; FpsBefore = $script:FpsBefore; FpsAfter = $script:FpsAfter } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $benchFile } catch { } }

function Reset-Benchmark { $script:BenchBefore = $null; $script:BenchAfter = $null; Save-Benchmark; Show-Toast 'Benchmark cleared.' 'info'; Show-Page 'Benchmark' }

function Reset-Fps { $script:FpsBefore = $null; $script:FpsAfter = $null; Save-Benchmark; Show-Toast 'FPS results cleared.' 'info'; Show-Page 'Benchmark' }

function Start-Benchmark([string]$Slot) {
    if ($script:BenchRunning -or $script:FpsCapturing) { return }
    $script:BenchRunning = $true; $script:BenchSlot = $Slot
    Show-Page 'Benchmark'
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($benchScript)
    $script:BenchPs = $ps
    $script:BenchHandle = $ps.BeginInvoke()
    $script:BenchTimer = New-Object Windows.Threading.DispatcherTimer
    $script:BenchTimer.Interval = [TimeSpan]::FromMilliseconds(200)
    $script:BenchTimer.Add_Tick({
        if (-not $script:BenchHandle.IsCompleted) { return }
        $script:BenchTimer.Stop()
        $res = $null
        try { $res = @($script:BenchPs.EndInvoke($script:BenchHandle))[0] } catch { }
        try { $script:BenchPs.Dispose() } catch { }
        if ($res) {
            $obj = [pscustomobject]@{ TimerMs = [double]$res.TimerMs; AvgSleepMs = [double]$res.AvgSleepMs; MaxSleepMs = [double]$res.MaxSleepMs; CpuMs = [double]$res.CpuMs; When = (Get-Date).ToString('d MMM yyyy, HH:mm') }
            if ($script:BenchSlot -eq 'before') { $script:BenchBefore = $obj; $script:BenchAfter = $null } else { $script:BenchAfter = $obj }
            Save-Benchmark
            Show-Toast 'Benchmark done.' 'ok'
        } else { Show-Toast 'The benchmark could not finish.' 'warn' }
        $script:BenchRunning = $false
        Show-Page 'Benchmark'
    })
    $script:BenchTimer.Start()
}

# Positive percent = improvement. Responsiveness metrics are lower-is-better (default);
# FPS metrics are higher-is-better (-Higher flips the direction).
function Format-BenchDelta([double]$Before, [double]$After, [switch]$Higher) {
    if ($Before -le 0) { return @{ Text = ''; Status = 'info' } }
    $pct = if ($Higher) { [math]::Round((($After - $Before) / $Before) * 100) } else { [math]::Round((($Before - $After) / $Before) * 100) }
    if ($pct -ge 3) { return @{ Text = "$pct% better"; Status = 'ok' } }
    if ($pct -le -3) { return @{ Text = ("{0}% worse" -f [math]::Abs($pct)); Status = 'warn' } }
    @{ Text = 'about the same'; Status = 'info' }
}

function New-BenchRow($row) {
    $b = $script:BenchBefore; $a = $script:BenchAfter
    $fmt = { param($v) if ($row.Dec -eq 0) { [string][int][math]::Round($v) } else { [string][math]::Round($v, $row.Dec) } }
    $card = New-Card; $card.Padding = Th 16 12 16 12
    $g = New-Columns 'Star', 'Auto'
    $sp = New-Object Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
    [void]$sp.Children.Add((New-Text $row.Name 13.5 '#F4F4F5' -Bold))
    [void]$sp.Children.Add((New-Text $row.Sub 11.5 '#8C8C95' -Wrap))
    [void]$g.Children.Add($sp)
    $right = New-Object Windows.Controls.StackPanel; $right.Orientation = 'Horizontal'; $right.VerticalAlignment = 'Center'; [Windows.Controls.Grid]::SetColumn($right, 1)
    if ($b) {
        [void]$right.Children.Add((New-Text ((& $fmt ([double]$b.($row.Key))) + $row.Unit) 14 '#CFCFD6' -Bold))
    }
    if ($b -and $a) {
        $ar = New-Text '  ->  ' 13 '#64646D'; $ar.VerticalAlignment = 'Center'; [void]$right.Children.Add($ar)
    }
    if ($a) {
        [void]$right.Children.Add((New-Text ((& $fmt ([double]$a.($row.Key))) + $row.Unit) 14 '#F4F4F5' -Bold))
    }
    if ($b -and $a) {
        $d = Format-BenchDelta ([double]$b.($row.Key)) ([double]$a.($row.Key))
        if ($d.Text) {
            $pc = switch ($d.Status) { 'ok' { @{ bg = '#12261A'; fg = '#5FD08A' } } 'warn' { @{ bg = '#2A1612'; fg = '#E9B04B' } } default { @{ bg = '#0F2236'; fg = '#60A5FA' } } }
            [void]$right.Children.Add((New-Pill $d.Text $pc.bg $pc.fg))
        }
    }
    [void]$g.Children.Add($right)
    $card.Child = $g
    $card
}

function New-BenchmarkContent {
    $panel = New-Object Windows.Controls.StackPanel
    [void]$panel.Children.Add((New-CheckCard 'info' 'See what tuning did for your PC' 'Two ways to measure. The quick test below checks the things tuning changes - how finely Windows keeps time, how snappy it responds, and raw CPU speed. Below that, "In-game FPS" records your real frame rate while you actually play. Both keep a before and an after so you can see the difference.'))
    [void]$panel.Children.Add((New-CheckCard 'info' 'For a fair comparison' 'Run "before", then apply your tweaks, then run "after" - and keep the PC in the same state both times (same power mode, charger plugged in, no big downloads or other apps busy). For FPS, use the same game, same spot and same graphics settings each time.'))
    [void]$panel.Children.Add((New-SectionTitle 'Quick responsiveness test'))

    # Actions
    $card = New-Card; $card.Padding = Th 18 16 18 16
    if ($script:BenchRunning) {
        $sp = New-Object Windows.Controls.StackPanel
        [void]$sp.Children.Add((New-Text ('Measuring "' + $script:BenchSlot + '"...') 15 '#FF8D96' -Bold))
        [void]$sp.Children.Add((New-Text 'A few seconds - the window may use the CPU hard during the burst test.' 12.5 '#8C8C95'))
        $card.Child = $sp
    } else {
        $row = New-Object Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'
        $b1 = New-Object Windows.Controls.Button
        $b1.Style = $window.FindResource('AccentBtn'); $b1.Content = $(if ($script:BenchBefore) { 'Re-measure "before"' } else { 'Measure "before"' }); $b1.Height = 38; $b1.Padding = Th 18 0 18 0; $b1.Margin = Th 0 0 10 0
        $b1.Add_Click({ Start-Benchmark 'before' })
        [void]$row.Children.Add($b1)
        $b2 = New-Object Windows.Controls.Button
        $b2.Style = $window.FindResource('Btn'); $b2.Content = 'Measure "after"'; $b2.Height = 38; $b2.Padding = Th 18 0 18 0; $b2.Margin = Th 0 0 10 0
        $b2.IsEnabled = [bool]$script:BenchBefore
        $b2.Add_Click({ Start-Benchmark 'after' })
        [void]$row.Children.Add($b2)
        if ($script:BenchBefore -or $script:BenchAfter) {
            $b3 = New-Object Windows.Controls.Button
            $b3.Style = $window.FindResource('GhostBtn'); $b3.Content = 'Reset'; $b3.Height = 38; $b3.Padding = Th 16 0 16 0
            $b3.Add_Click({ Reset-Benchmark })
            [void]$row.Children.Add($b3)
        }
        $card.Child = $row
    }
    [void]$panel.Children.Add($card)

    if (-not $script:BenchBefore -and -not $script:BenchRunning) {
        [void]$panel.Children.Add((New-CheckCard 'info' 'Start with "before"' 'Measure "before" first to set your baseline. Then apply tweaks or a preset and measure "after" to see the difference.'))
    } else {
        $rows = @(
            @{ Name = 'Timer precision'; Sub = 'How finely Windows'' clock ticks. Lower is better - games and FPS caps keep steadier time.'; Key = 'TimerMs'; Unit = ' ms'; Dec = 2 }
            @{ Name = 'Typical responsiveness'; Sub = 'Average delay on a 1 ms wait. Lower feels snappier.'; Key = 'AvgSleepMs'; Unit = ' ms'; Dec = 2 }
            @{ Name = 'Worst stall'; Sub = 'The longest hitch during the test. Lower is smoother.'; Key = 'MaxSleepMs'; Unit = ' ms'; Dec = 2 }
            @{ Name = 'CPU burst'; Sub = 'Time for a fixed workload - the best of several runs. Varies with your power mode and background load, so compare before/after in the same state and treat small differences as noise.'; Key = 'CpuMs'; Unit = ' ms'; Dec = 0 }
        )
        $when = if ($script:BenchAfter) { 'before ' + $script:BenchBefore.When + '  ->  after ' + $script:BenchAfter.When } else { 'baseline measured ' + $script:BenchBefore.When }
        [void]$panel.Children.Add((New-SectionTitle 'Responsiveness results'))
        [void]$panel.Children.Add((New-Text $when 11.5 '#77777F'))
        foreach ($r in $rows) { [void]$panel.Children.Add((New-BenchRow $r)) }
        if ($script:BenchBefore -and -not $script:BenchAfter) {
            [void]$panel.Children.Add((New-CheckCard 'ok' 'Baseline saved' 'Now apply your tweaks (or a preset on the Presets page), come back and press "Measure after" to see the change.'))
        }
    }

    Add-FpsSection $panel
    $panel
}

# Where PresentMon.exe may live: next to the running exe (installed copy), next to the .cmd (dev
# run), or in the app's data folder (the auto-downloaded copy). ONE exact filename only - never a
# wildcard, so a planted "PresentMon-evil.exe" is ignored.
function Get-PresentMonPaths {
    $dirs = New-Object System.Collections.Generic.List[string]
    try { if ($SelfPath) { $dirs.Add([IO.Path]::GetDirectoryName($SelfPath)) } } catch { }
    try { if ($PSCommandPath) { $dirs.Add([IO.Path]::GetDirectoryName($PSCommandPath)) } } catch { }
    try { if ($DataDir) { $dirs.Add($DataDir) } } catch { }
    $out = New-Object System.Collections.Generic.List[string]
    foreach ($d in $dirs) {
        if (-not $d) { continue }
        $exact = Join-Path $d 'PresentMon.exe'
        if ((Test-Path -LiteralPath $exact) -and -not $out.Contains($exact)) { $out.Add($exact) }
    }
    $out
}

# The app runs elevated, so we only launch PresentMon.exe if it is really Intel's: a valid
# Authenticode signature whose publisher is Intel. Fails closed, and skips a bad copy in favour of
# a good one (so a verified download is used even if an unsigned file sits beside the exe).
# Returns @{ Status = 'ok' | 'missing' | 'untrusted'; Path }.
function Get-TrustedPresentMon {
    $paths = @(Get-PresentMonPaths)
    if (-not $paths.Count) { $script:PmCheck = $null; return @{ Status = 'missing'; Path = $null } }
    $key = ($paths -join '|')
    if ($script:PmCheck -and $script:PmCheck.Key -eq $key) { return $script:PmCheck }
    foreach ($path in $paths) {
        try {
            $sig = Get-AuthenticodeSignature -LiteralPath $path -ErrorAction Stop
            if ($sig.Status -eq 'Valid' -and [string]$sig.SignerCertificate.Subject -match 'Intel Corporation') {
                $script:PmCheck = @{ Status = 'ok'; Path = $path; Key = $key }; return $script:PmCheck
            }
        } catch { }
    }
    $script:PmCheck = @{ Status = 'untrusted'; Path = $paths[0]; Key = $key }
    $script:PmCheck
}

# PresentMon console, Intel's official signed GitHub release. Downloaded on demand so that shipping
# just the .cmd is enough - verified by signature before it is ever run (see Get-TrustedPresentMon).
$pmUrl = 'https://github.com/GameTechDev/PresentMon/releases/download/v2.6.0/PresentMon-2.6.0-x64.exe'
$pmInstallScript = {
    param($Url, $Dest)
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $dir = [IO.Path]::GetDirectoryName($Dest)   # Split-Path can be ambiguous in a bare runspace
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
        $tmp = "$Dest.download"
        Invoke-WebRequest -Uri $Url -OutFile $tmp -UseBasicParsing -TimeoutSec 120
        # Verify it is validly Intel-signed BEFORE putting it where the app would run it.
        $sig = Get-AuthenticodeSignature -LiteralPath $tmp
        if ($sig.Status -ne 'Valid' -or [string]$sig.SignerCertificate.Subject -notmatch 'Intel Corporation') {
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
            return @{ Ok = $false; Msg = 'The download was not a valid, Intel-signed PresentMon, so nothing was installed.' }
        }
        Move-Item -LiteralPath $tmp -Destination $Dest -Force
        return @{ Ok = $true; Msg = 'Capture tool installed and verified.' }
    } catch { return @{ Ok = $false; Msg = "Download failed: $($_.Exception.Message)" } }
}

# Download PresentMon into the data folder in the background, then re-check trust and re-render.
function Install-PresentMon {
    if ($script:PmInstalling) { return }
    $script:PmInstalling = $true
    Show-Page 'Benchmark'
    $dest = Join-Path $DataDir 'PresentMon.exe'
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($pmInstallScript).AddArgument($pmUrl).AddArgument($dest)
    $script:PmPs = $ps
    $script:PmHandle = $ps.BeginInvoke()
    $script:PmTimer = New-Object Windows.Threading.DispatcherTimer
    $script:PmTimer.Interval = [TimeSpan]::FromMilliseconds(300)
    $script:PmTimer.Add_Tick({
        if (-not $script:PmHandle.IsCompleted) { return }
        $script:PmTimer.Stop()
        $res = $null; try { $res = @($script:PmPs.EndInvoke($script:PmHandle))[0] } catch { }
        try { $script:PmPs.Dispose() } catch { }
        $script:PmCheck = $null   # force a fresh trust check against the new file
        $script:PmInstalling = $false
        if ($res -and $res.Ok) { Show-Toast 'FPS capture tool installed and verified.' 'ok'; Write-UiLog 'Downloaded Intel PresentMon and verified its signature.' }
        else { Show-Toast $(if ($res) { $res.Msg } else { 'Download failed.' }) 'warn' }
        Show-Page 'Benchmark'
    })
    $script:PmTimer.Start()
}

# Running processes we could capture: known games first, then any other windowed app (an
# unlisted game), each as { Name; Exe; Title; Known; Path }. Shells/system/cali are excluded.
function Get-FpsCandidates {
    $self = [Diagnostics.Process]::GetCurrentProcess().Id
    $known = @(Get-GameProcNames)
    $out = New-Object System.Collections.Generic.List[object]
    $seen = @{}
    $procs = @(Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Id -ne $self })
    $mk = {
        param($p, $isKnown)
        $title = $p.MainWindowTitle; if (-not $title) { $title = $p.ProcessName }
        $path = $null; try { $path = $p.Path } catch { }
        [pscustomobject]@{ Name = $p.ProcessName; Exe = $p.ProcessName + '.exe'; Title = $title; Known = $isKnown; Path = $path }
    }
    foreach ($p in $procs) {
        if ($known -notcontains $p.ProcessName) { continue }
        if ($seen.ContainsKey($p.ProcessName)) { continue }
        $seen[$p.ProcessName] = $true
        $out.Add((& $mk $p $true))
    }
    foreach ($p in $procs) {
        if (-not $p.MainWindowHandle -or $p.MainWindowHandle -eq [IntPtr]::Zero) { continue }
        if ($seen.ContainsKey($p.ProcessName)) { continue }
        if ($SessionNeverPause -contains $p.ProcessName) { continue }
        $seen[$p.ProcessName] = $true
        $out.Add((& $mk $p $false))
    }
    @($out)
}

function ConvertTo-Dbl([string]$s, [ref]$d) {
    [double]::TryParse($s, [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, $d)
}

# Parse a PresentMon CSV into average FPS, 1%-low FPS and a frame-time spread. Columns are
# matched by header name (case-insensitive) so it survives PresentMon version changes.
function Get-FpsFromCsv([string]$Path) {
    try {
        if (-not (Test-Path -LiteralPath $Path)) { return $null }
        $lines = @(Get-Content -LiteralPath $Path -ErrorAction Stop)
        if ($lines.Count -lt 2) { return @{ Frames = 0 } }
        $hdr = $lines[0].Split(',')
        $idx = @{}
        for ($i = 0; $i -lt $hdr.Count; $i++) { $idx[$hdr[$i].Trim().Trim('"').ToLower()] = $i }
        $ftCol = -1
        foreach ($cand in @('msbetweenpresents', 'frametime', 'msbetweendisplaychange')) { if ($idx.ContainsKey($cand)) { $ftCol = $idx[$cand]; break } }
        $busyCol = if ($idx.ContainsKey('mscpubusy')) { $idx['mscpubusy'] } else { -1 }
        $waitCol = if ($idx.ContainsKey('mscpuwait')) { $idx['mscpuwait'] } else { -1 }
        $fts = New-Object System.Collections.Generic.List[double]
        for ($r = 1; $r -lt $lines.Count; $r++) {
            if (-not $lines[$r]) { continue }
            $c = $lines[$r].Split(',')
            $v = $null; $d = 0.0
            if ($ftCol -ge 0 -and $ftCol -lt $c.Count -and (ConvertTo-Dbl $c[$ftCol] ([ref]$d))) { $v = $d }
            if ($null -eq $v -and $busyCol -ge 0 -and $waitCol -ge 0 -and $busyCol -lt $c.Count -and $waitCol -lt $c.Count) {
                $b = 0.0; $w = 0.0
                if ((ConvertTo-Dbl $c[$busyCol] ([ref]$b)) -and (ConvertTo-Dbl $c[$waitCol] ([ref]$w))) { $v = $b + $w }
            }
            if ($null -ne $v -and $v -gt 0.01 -and $v -lt 10000) { $fts.Add($v) }
        }
        if ($fts.Count -lt 30) { return @{ Frames = $fts.Count } }
        $arr = $fts.ToArray()
        $mean = ($arr | Measure-Object -Average).Average
        $avgFps = if ($mean -gt 0) { 1000.0 / $mean } else { 0 }
        $sorted = [double[]]$arr; [Array]::Sort($sorted)
        $n = $sorted.Length
        $p99i = [int][math]::Ceiling(0.99 * $n) - 1; if ($p99i -lt 0) { $p99i = 0 }; if ($p99i -ge $n) { $p99i = $n - 1 }
        $p50i = [int][math]::Floor(0.50 * $n); if ($p50i -ge $n) { $p50i = $n - 1 }
        $p99 = $sorted[$p99i]; $p50 = $sorted[$p50i]
        $lowFps = if ($p99 -gt 0) { 1000.0 / $p99 } else { 0 }
        $spread = $p99 - $p50; if ($spread -lt 0) { $spread = 0 }
        @{ AvgFps = [math]::Round($avgFps, 1); LowFps = [math]::Round($lowFps, 1); SpreadMs = [math]::Round($spread, 2); Frames = $fts.Count }
    } catch { $null }
}

# Conditions a capture was taken under - stored with each result so before/after are comparable.
function Get-CaptureEnv {
    $pm = 'n/a'
    try { $id = Get-PowerOverlayId; if ($id) { $m = @($PowerModes | Where-Object { $_.Id -eq $id })[0]; if ($m) { $pm = $m.Name } } } catch { }
    $bat = Get-BatteryInfo
    $ac = if (-not $bat.Present) { 'desktop (AC)' } elseif ($bat.OnAC) { 'plugged in' } else { 'on battery' }
    $w = 0; $h = 0; $hz = 0
    try {
        $vc = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.CurrentHorizontalResolution -gt 0 })
        if ($vc.Count) { $w = [int]$vc[0].CurrentHorizontalResolution; $h = [int]$vc[0].CurrentVerticalResolution; $hz = [int]$vc[0].CurrentRefreshRate }
    } catch { }
    @{ PowerMode = $pm; AcText = $ac; ResW = $w; ResH = $h; Refresh = $hz }
}

function Format-CaptureEnv($slot) {
    $parts = @()
    if ([int]$slot.ResW -gt 0) { $parts += ('{0}x{1}' -f [int]$slot.ResW, [int]$slot.ResH) }
    if ([int]$slot.Refresh -gt 0) { $parts += ('{0} Hz' -f [int]$slot.Refresh) }
    if ($slot.AcText) { $parts += [string]$slot.AcText }
    if ($slot.PowerMode -and $slot.PowerMode -ne 'n/a') { $parts += [string]$slot.PowerMode }
    if ([int]$slot.Secs -gt 0) { $parts += ('{0}s' -f [int]$slot.Secs) }
    ($parts -join '  -  ')
}

function Test-FpsEnvMatch($b, $a) {
    if (-not $b -or -not $a) { return $true }
    ([int]$b.ResW -eq [int]$a.ResW -and [int]$b.ResH -eq [int]$a.ResH -and [int]$b.Refresh -eq [int]$a.Refresh -and [string]$b.PowerMode -eq [string]$a.PowerMode -and [string]$b.AcText -eq [string]$a.AcText)
}

# Repeatability: a slot holds one run OR several. Report the median and keep the spread so a
# small before/after difference can be called out as normal run-to-run variation, not a win.
function Get-FpsRunCount($slot) {
    if (-not $slot) { return 0 }
    if ($slot.Runs) { return @($slot.Runs).Count }
    if ($null -ne $slot.AvgFps) { return 1 }
    0
}

function Get-FpsRunStats($slot, [string]$key) {
    if (-not $slot) { return $null }
    $vals = @()
    if ($slot.Runs) { foreach ($rn in @($slot.Runs)) { $vals += [double]$rn.$key } }
    elseif ($null -ne $slot.$key) { $vals += [double]$slot.$key }
    $vals = @($vals | Where-Object { $_ -gt 0 })
    if (-not $vals.Count) { return $null }
    $sorted = @($vals | Sort-Object); $n = $sorted.Count
    $med = if ($n % 2) { $sorted[[int](($n - 1) / 2)] } else { ($sorted[$n / 2 - 1] + $sorted[$n / 2]) / 2.0 }
    @{ Median = $med; Min = $sorted[0]; Max = $sorted[$n - 1]; N = $n }
}

# Compare before/after medians. "too close to call" when the runs overlap (>=2 each) or the
# change is under the threshold (looser when we only have a single run and can't see variation).
function Format-FpsCompare($b, $a, [string]$key, [bool]$Higher) {
    $bs = Get-FpsRunStats $b $key; $as = Get-FpsRunStats $a $key
    if (-not $bs -or -not $as -or $bs.Median -le 0) { return @{ Text = ''; Status = 'info' } }
    $pct = if ($Higher) { [math]::Round((($as.Median - $bs.Median) / $bs.Median) * 100) } else { [math]::Round((($bs.Median - $as.Median) / $bs.Median) * 100) }
    $enough = ($bs.N -ge 2 -and $as.N -ge 2)
    $overlap = ($bs.Min -le $as.Max -and $as.Min -le $bs.Max)
    if ($enough -and $overlap) { return @{ Text = 'too close to call'; Status = 'info' } }
    $thresh = if ($enough) { 3 } else { 5 }
    if ($pct -ge $thresh) { return @{ Text = "$pct% better"; Status = 'ok' } }
    if ($pct -le (-$thresh)) { return @{ Text = ("{0}% worse" -f [math]::Abs($pct)); Status = 'warn' } }
    @{ Text = 'too close to call'; Status = 'info' }
}

function Start-FpsCapture([string]$Slot, [string]$ProcName, [string]$GameLabel) {
    if ($script:FpsCapturing -or $script:BenchRunning) { return }
    if (-not $ProcName) { Show-Toast 'No game selected.' 'warn'; return }
    # Verify the capture tool is really Intel's before running it elevated - fail closed.
    $check = Get-TrustedPresentMon
    if ($check.Status -eq 'missing') { Show-Toast 'FPS capture tool not found.' 'warn'; return }
    if ($check.Status -ne 'ok') { Show-Toast 'Could not verify the capture tool - not launching it.' 'warn'; return }
    $pm = $check.Path
    $exe = if ($ProcName.ToLower().EndsWith('.exe')) { $ProcName } else { $ProcName + '.exe' }
    # Same game across before/after: refuse an "after" on a different exe than the baseline.
    if ($Slot -eq 'after') {
        if (-not $script:FpsBefore) { Show-Toast 'Record "before" first.' 'warn'; return }
        if (([string]$script:FpsBefore.Exe).ToLower() -ne $exe.ToLower()) {
            Show-Toast ('Your baseline is ' + $script:FpsBefore.Game + '. Record "before" to start a fresh comparison.') 'warn'; return
        }
    }
    $path = $null
    try { $path = (@(Get-Process -Name $ProcName -ErrorAction SilentlyContinue) | ForEach-Object { try { $_.Path } catch { } } | Where-Object { $_ } | Select-Object -First 1) } catch { }
    $script:FpsPendingPath = $path
    $script:FpsPendingEnv = Get-CaptureEnv
    $script:FpsCsv = Join-Path $DataDir 'fps-capture.csv'
    try { Remove-Item -LiteralPath $script:FpsCsv -Force -ErrorAction SilentlyContinue } catch { }
    $argList = @('--process_name', $exe, '--timed', [string]$script:FpsSecs, '--terminate_after_timed',
        '--terminate_on_proc_exit', '--stop_existing_session', '--no_console_stats',
        '--output_file', ('"' + $script:FpsCsv + '"'))
    try {
        $script:FpsProc = Start-Process -FilePath $pm -ArgumentList $argList -WindowStyle Hidden -PassThru -ErrorAction Stop
    } catch { Show-Toast 'Could not start the capture tool.' 'warn'; return }
    $script:FpsCapturing = $true; $script:FpsSlot = $Slot; $script:FpsGame = $GameLabel; $script:FpsExe = $exe; $script:FpsError = $null
    $script:FpsEndAt = (Get-Date).AddSeconds($script:FpsSecs)
    $script:FpsKillAt = (Get-Date).AddSeconds($script:FpsSecs + 20)
    Show-Page 'Benchmark'
    $script:FpsTimer = New-Object Windows.Threading.DispatcherTimer
    $script:FpsTimer.Interval = [TimeSpan]::FromMilliseconds(500)
    $script:FpsTimer.Add_Tick({
        $done = $false
        try { $done = ($script:FpsProc -and $script:FpsProc.HasExited) } catch { $done = $true }
        if (-not $done -and (Get-Date) -gt $script:FpsKillAt) { Stop-FpsCapture; $done = $true; $script:FpsTimedOut = $true }
        if (-not $done) {
            $left = [int][math]::Ceiling(($script:FpsEndAt - (Get-Date)).TotalSeconds); if ($left -lt 0) { $left = 0 }
            if ($script:FpsCountLabel) { try { $script:FpsCountLabel.Text = "Recording $($script:FpsGame)...  $left s left - keep playing." } catch { } }
            return
        }
        $script:FpsTimer.Stop()
        Start-Sleep -Milliseconds 200
        $res = Get-FpsFromCsv $script:FpsCsv
        $script:FpsCapturing = $false
        if ($res -and $res.ContainsKey('AvgFps') -and $res.Frames -ge 30) {
            $run = @{ AvgFps = [double]$res.AvgFps; LowFps = [double]$res.LowFps; SpreadMs = [double]$res.SpreadMs; Frames = [int]$res.Frames }
            $now = (Get-Date).ToString('d MMM yyyy, HH:mm')
            $existing = if ($script:FpsSlot -eq 'before') { $script:FpsBefore } else { $script:FpsAfter }
            $append = ($existing -and ([string]$existing.Exe).ToLower() -eq $script:FpsExe.ToLower())
            if ($append) {
                $slotObj = [pscustomobject]@{ Exe = $existing.Exe; ExePath = $existing.ExePath; Game = $existing.Game; Runs = (@($existing.Runs) + $run);
                    PowerMode = $existing.PowerMode; AcText = $existing.AcText; ResW = $existing.ResW; ResH = $existing.ResH; Refresh = $existing.Refresh; Secs = $existing.Secs; When = $now }
            } else {
                $ev = $script:FpsPendingEnv
                $slotObj = [pscustomobject]@{ Exe = $script:FpsExe; ExePath = $script:FpsPendingPath; Game = $script:FpsGame; Runs = @($run);
                    PowerMode = $ev.PowerMode; AcText = $ev.AcText; ResW = $ev.ResW; ResH = $ev.ResH; Refresh = $ev.Refresh; Secs = $script:FpsSecs; When = $now }
            }
            if ($script:FpsSlot -eq 'before') { $script:FpsBefore = $slotObj; if (-not $append) { $script:FpsAfter = $null } }
            else { $script:FpsAfter = $slotObj }
            Save-Benchmark
            Show-Toast $(if ($append) { 'Run added.' } else { 'FPS captured.' }) 'ok'
        } else {
            $script:FpsError = 'no-frames'
            Show-Toast 'No frames recorded - make sure the game was running and on screen.' 'warn'
        }
        Show-Page 'Benchmark'
    })
    $script:FpsTimer.Start()
}

# Big numbers are the median across runs; the pill calls the change real or "too close to call".
function New-FpsRow($row) {
    $bs = Get-FpsRunStats $script:FpsBefore $row.Key
    $as = Get-FpsRunStats $script:FpsAfter $row.Key
    $fmt = { param($v) if ($row.Dec -eq 0) { [string][int][math]::Round($v) } else { [string][math]::Round($v, $row.Dec) } }
    $card = New-Card; $card.Padding = Th 16 12 16 12
    $g = New-Columns 'Star', 'Auto'
    $sp = New-Object Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
    [void]$sp.Children.Add((New-Text $row.Name 13.5 '#F4F4F5' -Bold))
    [void]$sp.Children.Add((New-Text $row.Sub 11.5 '#8C8C95' -Wrap))
    [void]$g.Children.Add($sp)
    $right = New-Object Windows.Controls.StackPanel; $right.Orientation = 'Horizontal'; $right.VerticalAlignment = 'Center'; [Windows.Controls.Grid]::SetColumn($right, 1)
    if ($bs) { [void]$right.Children.Add((New-Text ((& $fmt $bs.Median) + $row.Unit) 14 '#CFCFD6' -Bold)) }
    if ($bs -and $as) { $ar = New-Text '  ->  ' 13 '#64646D'; $ar.VerticalAlignment = 'Center'; [void]$right.Children.Add($ar) }
    if ($as) { [void]$right.Children.Add((New-Text ((& $fmt $as.Median) + $row.Unit) 14 '#F4F4F5' -Bold)) }
    if ($bs -and $as) {
        $d = Format-FpsCompare $script:FpsBefore $script:FpsAfter $row.Key ([bool]$row.Higher)
        if ($d.Text) {
            $pc = switch ($d.Status) { 'ok' { @{ bg = '#12261A'; fg = '#5FD08A' } } 'warn' { @{ bg = '#2A1612'; fg = '#E9B04B' } } default { @{ bg = '#0F2236'; fg = '#60A5FA' } } }
            [void]$right.Children.Add((New-Pill $d.Text $pc.bg $pc.fg))
        }
    }
    [void]$g.Children.Add($right)
    $card.Child = $g
    $card
}

function Add-FpsSection($panel) {
    [void]$panel.Children.Add((New-SectionTitle 'In-game FPS (real gameplay)'))
    $check = Get-TrustedPresentMon

    # Tool missing or not a verified Intel-signed copy: offer a one-time verified auto-download.
    if ($check.Status -ne 'ok') {
        if ($script:PmInstalling) {
            [void]$panel.Children.Add((New-CheckCard 'info' 'Getting the capture tool...' 'Downloading Intel PresentMon (about 1 MB) and checking its signature. This takes a few seconds.'))
        } else {
            if ($check.Status -eq 'missing') {
                [void]$panel.Children.Add((New-CheckCard 'info' 'One-time setup for real FPS' 'Recording real FPS uses Intel PresentMon (open-source, admin-only). It isn''t on this PC yet. Download it once below - RGF21 fetches it straight from Intel''s official GitHub release and verifies the signature before it is ever run. (Installed copies already include it; this is mainly for running the plain .cmd.)'))
            } else {
                [void]$panel.Children.Add((New-CheckCard 'warn' 'Could not verify the capture tool' 'The PresentMon copy found here isn''t validly signed by Intel, so FPS capture is off. Download a fresh, verified copy below - the unsigned one is left untouched and never run.'))
            }
            [void]$panel.Children.Add((New-ActionCard 0xE896 'Download the FPS capture tool' 'From github.com/GameTechDev/PresentMon (Intel, MIT, about 1 MB). Signature-checked before use, and saved in the app''s data folder.' 'Download' { Install-PresentMon }))
        }
        if ($script:FpsBefore -or $script:FpsAfter) { Add-FpsResults $panel }
        return
    }

    [void]$panel.Children.Add((New-CheckCard 'info' 'Records your real frame rate' ("Start a game, come back and record for {0} seconds while you play. RGF21 reads the frames your GPU actually shows (via Intel PresentMon, open-source and admin-only), then reports average FPS, your 1% lows and frame-time smoothness. For a reliable result record two or three times on each side - FPS varies run to run. Some antivirus tools are cautious about frame-capture tools; this one is signed by Intel and only reads, it changes nothing." -f $script:FpsSecs)))

    $card = New-Card; $card.Padding = Th 18 16 18 16
    if ($script:FpsCapturing) {
        $sp = New-Object Windows.Controls.StackPanel
        $hdr = New-Text ('Recording ' + $script:FpsGame + '...') 15 '#FF8D96' -Bold
        [void]$sp.Children.Add($hdr)
        $lbl = New-Text ("Keep playing - {0} seconds. Do not minimise the game." -f $script:FpsSecs) 12.5 '#8C8C95' -Wrap
        $script:FpsCountLabel = $lbl
        [void]$sp.Children.Add($lbl)
        $card.Child = $sp
        [void]$panel.Children.Add($card)
        Add-FpsResults $panel
        return
    }

    $cands = @(Get-FpsCandidates)
    if ($cands.Count -eq 0) {
        $sp = New-Object Windows.Controls.StackPanel
        [void]$sp.Children.Add((New-Text 'No game detected' 14 '#F4F4F5' -Bold))
        [void]$sp.Children.Add((New-Text 'Launch the game you want to measure, then come back to this page. If your game still is not found, bring it to the front first.' 12.5 '#8C8C95' -Wrap))
        $card.Child = $sp
        [void]$panel.Children.Add($card)
        if ($script:FpsBefore -or $script:FpsAfter) { Add-FpsResults $panel }
        return
    }

    # Keep the pick valid; default to the baseline's game when it is running, else the first.
    if (-not ($cands | Where-Object { $_.Name -eq $script:FpsPick })) {
        $def = $cands[0].Name
        if ($script:FpsBefore) { $bn = [IO.Path]::GetFileNameWithoutExtension([string]$script:FpsBefore.Exe); if ($cands | Where-Object { $_.Name -eq $bn }) { $def = $bn } }
        $script:FpsPick = $def
    }
    $pickExe = $script:FpsPick + '.exe'
    $sameAsBefore = ($script:FpsBefore -and ([string]$script:FpsBefore.Exe).ToLower() -eq $pickExe.ToLower())

    $sp = New-Object Windows.Controls.StackPanel
    if ($cands.Count -gt 1) {
        [void]$sp.Children.Add((New-Text 'Which game?' 12.5 '#A7A7AE' -Bold))
        $wrap = New-Object Windows.Controls.WrapPanel; $wrap.Margin = Th 0 6 0 8
        foreach ($cd in $cands) {
            $gb = New-Object Windows.Controls.Button
            $gb.Style = $window.FindResource($(if ($cd.Name -eq $script:FpsPick) { 'AccentBtn' } else { 'GhostBtn' }))
            $gb.Height = 32; $gb.Padding = Th 13 0 13 0; $gb.Margin = Th 0 0 8 8
            $gb.Content = $(if ($cd.Known) { $cd.Name } else { $cd.Name + '  (?)' })
            $gb.Tag = $cd.Name
            $gb.Add_Click({ param($s, $e) $script:FpsPick = $s.Tag; Show-Page 'Benchmark' })
            [void]$wrap.Children.Add($gb)
        }
        [void]$sp.Children.Add($wrap)
    } else {
        [void]$sp.Children.Add((New-Text ('Game: ' + $cands[0].Name) 13 '#CFCFD6' -Bold))
        [void]$sp.Children.Add((New-Text $cands[0].Title 11.5 '#8C8C95' -Wrap))
    }

    $row = New-Object Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = Th 0 10 0 0
    $b1 = New-Object Windows.Controls.Button
    $b1.Style = $window.FindResource('AccentBtn'); $b1.Content = $(if ($sameAsBefore) { 'Record "before" again' } else { 'Record "before"' }); $b1.Height = 38; $b1.Padding = Th 18 0 18 0; $b1.Margin = Th 0 0 10 0
    $b1.Tag = $script:FpsPick
    $b1.Add_Click({ param($s, $e) $n = $s.Tag; Start-FpsCapture 'before' $n $n })
    [void]$row.Children.Add($b1)
    $b2 = New-Object Windows.Controls.Button
    $b2.Style = $window.FindResource('Btn'); $b2.Content = $(if ($sameAsBefore -and $script:FpsAfter) { 'Record "after" again' } else { 'Record "after"' }); $b2.Height = 38; $b2.Padding = Th 18 0 18 0; $b2.Margin = Th 0 0 10 0
    $b2.IsEnabled = [bool]$sameAsBefore
    $b2.Tag = $script:FpsPick
    $b2.Add_Click({ param($s, $e) $n = $s.Tag; Start-FpsCapture 'after' $n $n })
    [void]$row.Children.Add($b2)
    if ($script:FpsBefore -or $script:FpsAfter) {
        $b3 = New-Object Windows.Controls.Button
        $b3.Style = $window.FindResource('GhostBtn'); $b3.Content = 'Reset'; $b3.Height = 38; $b3.Padding = Th 16 0 16 0
        $b3.Add_Click({ Reset-Fps })
        [void]$row.Children.Add($b3)
    }
    [void]$sp.Children.Add($row)
    # If a baseline exists for a different game, say how to record "after" or start fresh.
    if ($script:FpsBefore -and -not $sameAsBefore) {
        $note = New-Text ('Your baseline is ' + $script:FpsBefore.Game + '. Pick it above to record "after", or record "before" to start a fresh comparison with ' + $script:FpsPick + '.') 11.5 '#E9B04B' -Wrap
        $note.Margin = Th 0 10 0 0
        [void]$sp.Children.Add($note)
    }
    $card.Child = $sp
    [void]$panel.Children.Add($card)

    if ($script:FpsError -eq 'no-frames') {
        [void]$panel.Children.Add((New-CheckCard 'warn' 'Nothing was recorded last time' 'The game needs to be running and drawing on screen during the capture. If it was, your antivirus may be blocking the capture tool - allow PresentMon.exe, or try again with the game in the foreground.'))
    }
    Add-FpsResults $panel
}

function Add-FpsResults($panel) {
    if (-not $script:FpsBefore -and -not $script:FpsAfter) { return }
    $rows = @(
        @{ Name = 'Average FPS'; Sub = 'Your typical frame rate while playing. Higher is better.'; Key = 'AvgFps'; Unit = ' FPS'; Dec = 0; Higher = $true }
        @{ Name = '1% low FPS'; Sub = 'The frame rate in your worst moments. Higher means fewer dips and stutters.'; Key = 'LowFps'; Unit = ' FPS'; Dec = 0; Higher = $true }
        @{ Name = 'Frame-time spread'; Sub = 'Gap between a typical frame and your worst frames. Lower is smoother.'; Key = 'SpreadMs'; Unit = ' ms'; Dec = 1; Higher = $false }
    )
    # Capture metadata, visible with each result.
    if ($script:FpsBefore) {
        $bn = Get-FpsRunCount $script:FpsBefore
        [void]$panel.Children.Add((New-Text ('Before: ' + $script:FpsBefore.Game + '  (' + $bn + ' run' + $(if ($bn -ne 1) { 's' }) + ')  -  ' + (Format-CaptureEnv $script:FpsBefore) + '  -  ' + $script:FpsBefore.When) 11.5 '#77777F' -Wrap))
    }
    if ($script:FpsAfter) {
        $an = Get-FpsRunCount $script:FpsAfter
        [void]$panel.Children.Add((New-Text ('After: ' + $script:FpsAfter.Game + '  (' + $an + ' run' + $(if ($an -ne 1) { 's' }) + ')  -  ' + (Format-CaptureEnv $script:FpsAfter) + '  -  ' + $script:FpsAfter.When) 11.5 '#77777F' -Wrap))
    }
    foreach ($r in $rows) { [void]$panel.Children.Add((New-FpsRow $r)) }

    if ($script:FpsBefore -and $script:FpsAfter -and -not (Test-FpsEnvMatch $script:FpsBefore $script:FpsAfter)) {
        [void]$panel.Children.Add((New-CheckCard 'warn' 'Conditions changed between runs' 'The resolution, refresh rate, power mode or charger state was not the same for "before" and "after", so this comparison may not be fair. Match them and record again.'))
    }

    $bn = Get-FpsRunCount $script:FpsBefore; $an = Get-FpsRunCount $script:FpsAfter
    if ($script:FpsBefore -and -not $script:FpsAfter) {
        [void]$panel.Children.Add((New-CheckCard 'ok' 'FPS baseline saved' ('Apply your tweaks, launch the same game at the same spot, then record "after". For a reliable baseline, record "before" ' + $(if ($bn -lt 2) { 'two or three times' } else { 'another run or two' }) + ' - FPS varies run to run.')))
    } elseif ($script:FpsBefore -and $script:FpsAfter) {
        if ($bn -lt 2 -or $an -lt 2) {
            [void]$panel.Children.Add((New-CheckCard 'info' 'Record a few runs for confidence' 'FPS naturally varies from run to run. Record "before" and "after" two or three times each - RGF21 uses the median and only calls a change real when it is larger than that normal variation. These are the numbers measured on your PC, not a guaranteed gain.'))
        } else {
            [void]$panel.Children.Add((New-CheckCard 'info' 'How to read this' 'Numbers shown are the median across your runs. A row marked "too close to call" is within normal run-to-run variation. These are the numbers measured on your PC, not a guaranteed gain.'))
        }
    }
}
