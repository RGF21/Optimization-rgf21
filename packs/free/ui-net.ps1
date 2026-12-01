function New-NetTestContent {
    $panel = New-Object Windows.Controls.StackPanel
    $btnText = 'Run test'
    if ($script:NetTest) { $btnText = 'Run again' }
    [void]$panel.Children.Add((New-BannerCard 'Run a connection test' 'Takes about 30 seconds. Close games and big downloads first for a clean result. The busy-line check downloads up to 250 MB from Cloudflare''s speed test, so skip it on a metered connection.' $btnText {
        Start-Work 'action' @{} $false 'net-test'
    }))

    $r = $script:NetTest
    if (-not $r) {
        $t = New-Text 'No results yet.' 13 '#77777F'
        $t.Margin = Th 2 10 0 0
        [void]$panel.Children.Add($t)
        return $panel
    }

    $idle = $r.Internet.Avg
    $inc = $null; $grade = '?'
    if ($r.Load -and $null -ne $r.Load.Avg -and $null -ne $idle) { $inc = [math]::Max(0.0, [double]($r.Load.Avg - $idle)); $grade = Get-BloatGrade $inc }
    $gradeColor = '#4ADE80'
    if ($grade -eq 'B' -or $grade -eq '?') { $gradeColor = '#FBBF24' }
    if ('C', 'D', 'F' -contains $grade) { $gradeColor = '#F87171' }
    $tiles = New-Object Windows.Controls.Primitives.UniformGrid
    $tiles.Columns = 4
    $tiles.Margin = Th 0 14 -10 0
    $pingText = 'no reply'
    if ($null -ne $idle) { $pingText = '{0:N0} ms' -f $idle }
    [void]$tiles.Children.Add((New-NetTile $pingText 'Ping to the internet' (Get-PingColor $idle)))
    $jitColor = '#4ADE80'
    if ($null -eq $r.Internet.Jitter -or $r.Internet.Jitter -gt 5) { $jitColor = '#FBBF24' }
    $jitText = '-'
    if ($null -ne $r.Internet.Jitter) { $jitText = '{0:N1} ms' -f $r.Internet.Jitter }
    [void]$tiles.Children.Add((New-NetTile $jitText 'Jitter' $jitColor))
    $lossColor = '#4ADE80'
    if ($r.Internet.Loss -gt 0) { $lossColor = '#F87171' }
    [void]$tiles.Children.Add((New-NetTile ('{0:N0}%' -f $r.Internet.Loss) 'Packet loss' $lossColor))
    $loadLabel = 'Busy-line grade'
    if ($null -ne $inc) { $loadLabel = 'Busy line: +{0:N0} ms' -f $inc }
    [void]$tiles.Children.Add((New-NetTile $grade $loadLabel $gradeColor))
    [void]$panel.Children.Add($tiles)

    [void]$panel.Children.Add((New-SectionTitle 'Game-server data centers'))
    $list = @($r.Regions | Sort-Object { if ($null -eq $_.Min) { 99999 } else { $_.Min } })
    $maxMs = (@($list | ForEach-Object { $_.Min } | Where-Object { $null -ne $_ }) | Measure-Object -Maximum).Maximum
    if (-not $maxMs) { $maxMs = 1 }
    $card = New-Card
    $card.Padding = Th 18 10 18 10
    $rows = New-Object Windows.Controls.StackPanel
    $first = $true
    foreach ($reg in $list) {
        $row = New-Columns '210', 'Star', '110'
        $row.Margin = Th 0 6 0 6
        $nameP = New-Object Windows.Controls.WrapPanel
        $nameP.VerticalAlignment = 'Center'
        $n = New-Text $reg.Name 13.5 '#F4F4F5' -Bold
        $n.VerticalAlignment = 'Center'
        [void]$nameP.Children.Add($n)
        $a = New-Text "  $($reg.Area)" 12 '#77777F'
        $a.VerticalAlignment = 'Center'
        [void]$nameP.Children.Add($a)
        if ($first -and $null -ne $reg.Min) { [void]$nameP.Children.Add((New-Pill 'Closest' '#12291C' '#4ADE80')) }
        [void]$row.Children.Add($nameP)

        $track = New-Object Windows.Controls.Border
        $track.Height = 8; $track.CornerRadius = [Windows.CornerRadius]::new(4); $track.Background = Brush '#1E1E23'
        $track.VerticalAlignment = 'Center'; $track.Margin = Th 8 0 16 0
        [Windows.Controls.Grid]::SetColumn($track, 1)
        if ($null -ne $reg.Min) {
            $bars = New-Object Windows.Controls.Grid
            $c1 = New-Object Windows.Controls.ColumnDefinition; $c1.Width = [Windows.GridLength]::new([math]::Max(0.02, $reg.Min / $maxMs), 'Star')
            $c2 = New-Object Windows.Controls.ColumnDefinition; $c2.Width = [Windows.GridLength]::new([math]::Max(0.0001, 1 - $reg.Min / $maxMs), 'Star')
            $bars.ColumnDefinitions.Add($c1); $bars.ColumnDefinitions.Add($c2)
            $fill = New-Object Windows.Controls.Border
            $fill.CornerRadius = [Windows.CornerRadius]::new(4); $fill.Background = Brush (Get-PingColor $reg.Min)
            [void]$bars.Children.Add($fill)
            $track.Child = $bars
        }
        [void]$row.Children.Add($track)

        $msText = 'no answer'
        if ($null -ne $reg.Min) { $msText = '{0:N0} ms' -f $reg.Min }
        $ms = New-Text $msText 13.5 (Get-PingColor $reg.Min) -Bold
        $ms.HorizontalAlignment = 'Right'; $ms.VerticalAlignment = 'Center'
        if ($null -ne $reg.Min -and $reg.Loss -gt 0) { $ms.ToolTip = '{0:N0}% of attempts got no answer' -f $reg.Loss }
        [Windows.Controls.Grid]::SetColumn($ms, 2)
        [void]$row.Children.Add($ms)
        [void]$rows.Children.Add($row)
        $first = $false
    }
    $card.Child = $rows
    [void]$panel.Children.Add($card)

    [void]$panel.Children.Add((New-SectionTitle 'What this means'))
    $best = $list | Where-Object { $null -ne $_.Min } | Select-Object -First 1
    if ($best) {
        [void]$panel.Children.Add((New-CheckCard 'ok' ('Closest: {0} ({1}) at {2:N0} ms' -f $best.Name, $best.Area, $best.Min) ("Keep your game's matchmaking region on $($best.Area). In Fortnite: Settings > Game > Matchmaking Region. No setting on your PC can make this distance shorter.")))
    }
    $routerLoss = 0
    if ($r.Router) { $routerLoss = $r.Router.Loss }
    if ($r.Internet.Loss -gt 0 -or $routerLoss -gt 0) {
        $where = 'between your router and the internet. That''s on your provider''s side; if it keeps happening, report it to them.'
        if ($routerLoss -gt 0) { $where = 'already between this PC and your router. Check the network cable, and install the official network driver for your motherboard.' }
        [void]$panel.Children.Add((New-CheckCard 'warn' ('Packet loss: {0:N0}%' -f [math]::Max($r.Internet.Loss, $routerLoss)) "Some packets got lost $where Lost packets are what cause rubber-banding."))
    } else {
        [void]$panel.Children.Add((New-CheckCard 'ok' 'No packet loss' 'Every test packet arrived, to your router and to the internet.'))
    }
    if ($null -ne $r.Internet.Jitter -and $r.Internet.Jitter -gt 5) {
        [void]$panel.Children.Add((New-CheckCard 'warn' ('Jitter: {0:N1} ms' -f $r.Internet.Jitter) 'Your ping jumps around. Something on your PC or network was busy during the test (downloads, streaming, another device). Run the test again with everything else closed.'))
    } elseif ($null -ne $r.Internet.Jitter) {
        [void]$panel.Children.Add((New-CheckCard 'ok' ('Steady connection: jitter {0:N1} ms' -f $r.Internet.Jitter) 'Your ping stays almost the same from one packet to the next.'))
    }
    $routerTip = 'Turn on prioritization or QoS for this PC in your router''s settings (on a FRITZ!Box: Internet > Filters > Prioritization > Real-time applications).'
    if ($null -eq $inc) {
        [void]$panel.Children.Add((New-CheckCard 'info' 'Busy-line check didn''t run' 'The test download didn''t start, so lag spikes under load couldn''t be measured. Try again later.'))
    } else {
        $speed = ''
        if ($r.Load.Mbps) { $speed = ' (download measured at about {0:N0} Mbit/s)' -f $r.Load.Mbps }
        if ('A+', 'A' -contains $grade) {
            [void]$panel.Children.Add((New-CheckCard 'ok' "No lag spikes when your line is busy (grade $grade)" ("Your ping only rose {0:N0} ms while downloading$speed. Downloads in the background won't hurt your game." -f $inc)))
        } elseif ($grade -eq 'B') {
            [void]$panel.Children.Add((New-CheckCard 'info' 'Small lag spikes when your line is busy (grade B)' ("Your ping rose {0:N0} ms while downloading$speed. Fine for most games. $routerTip" -f $inc)))
        } else {
            [void]$panel.Children.Add((New-CheckCard 'warn' "Lag spikes when your line is busy (grade $grade)" ("Your ping rose {0:N0} ms while downloading$speed. That's bufferbloat: anything downloading (updates, another device) makes your game lag. $routerTip Keep downloads off while you play." -f $inc)))
        }
    }
    if ($r.ExitLag) {
        $txt = 'ExitLag sends your game traffic through its own servers, which only helps when your provider''s route is bad.'
        if ($best -and $best.Min -lt 30) { $txt += (' Your direct route is already {0:N0} ms, so it can''t gain much and may add delay.' -f $best.Min) }
        $txt += ' Play a match with it and one without it, and compare the ping in your game''s network stats.'
        [void]$panel.Children.Add((New-CheckCard 'info' 'ExitLag is running' $txt))
    }

    $foot = New-Text ('Tested at {0:HH:mm}. Data centers are Amazon Web Services regions, which Fortnite and many online games run on. Times are measured by opening a connection, so they can read a millisecond or two above in-game ping.' -f $r.Time) 11.5 '#64646D' -Wrap
    $foot.Margin = Th 2 14 0 0
    [void]$panel.Children.Add($foot)
    $panel
}

# --- RAM and DNS pages (23 Nov 2026) --------------------------------------------------------------
# Memory (Performance) and DNS (Network). The work runs in the app's background job through
# Invoke-FreeAction (engine.ps1); results come back in $script:PackData.
if (-not $script:RgfMemOpt) { $script:RgfMemOpt = @{ Modified = $false; WorkingSets = $false } }
if (-not $script:RgfMemPick) { $script:RgfMemPick = @{ Free = 0; Standby = 0 } }
if (-not $script:RgfDnsSel) { $script:RgfDnsSel = @{} }
if ($null -eq $script:RgfDnsDoh) { $script:RgfDnsDoh = $false }

function Get-RgfPackData([string]$Key) { if ($script:PackData -is [hashtable]) { $script:PackData[$Key] } }
function Set-RgfPackData([string]$Key, $Value) { if ($script:PackData -isnot [hashtable]) { $script:PackData = @{} }; $script:PackData[$Key] = $Value }

# A row with a switch on the left, a title and a line of text.
function New-RgfToggleRow([string]$Title, [string]$Desc, [bool]$Checked, $Tag, [scriptblock]$OnClick, [bool]$Enabled = $true) {
    $g = New-Columns 'Auto', 'Star'
    $g.Margin = Th 0 6 0 6
    $cb = New-Object Windows.Controls.CheckBox
    $cb.Style = $window.FindResource('Toggle')
    $cb.VerticalAlignment = 'Top'; $cb.Margin = Th 0 1 16 0
    $cb.IsChecked = $Checked; $cb.Tag = $Tag; $cb.IsEnabled = $Enabled -and -not $script:Busy
    $cb.Add_Click($OnClick)
    [void]$g.Children.Add($cb)
    $sp = New-Object Windows.Controls.StackPanel
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Text $Title 13.5 '#F4F4F5' -Bold))
    if ($Desc) { $d = New-Text $Desc 12.5 '#8C8C95' -Wrap; $d.Margin = Th 0 2 0 0; [void]$sp.Children.Add($d) }
    [void]$g.Children.Add($sp)
    $g
}

function New-RgfButton([string]$Text, [string]$Style, [scriptblock]$OnClick, $Tag = $null) {
    $b = New-Object Windows.Controls.Button
    $b.Style = $window.FindResource($Style); $b.Content = $Text; $b.MinWidth = 96; $b.Height = 34
    $b.Padding = Th 16 0 16 0; $b.Margin = Th 10 0 0 0; $b.VerticalAlignment = 'Center'
    $b.Tag = $Tag; $b.IsEnabled = -not $script:Busy
    $b.Add_Click($OnClick)
    $b
}

function New-RgfCombo($Choices, $Selected, [scriptblock]$OnChange) {
    $c = New-Object Windows.Controls.ComboBox
    $c.Style = $window.FindResource('Combo')
    $c.Width = 210; $c.VerticalAlignment = 'Center'; $c.IsEnabled = -not $script:Busy
    foreach ($x in $Choices) {
        $i = New-Object Windows.Controls.ComboBoxItem
        $i.Content = $x[0]; $i.Tag = $x[1]
        [void]$c.Items.Add($i)
        if ("$($x[1])" -eq "$Selected") { $c.SelectedItem = $i }
    }
    if (-not $c.SelectedItem -and $c.Items.Count) { $c.SelectedIndex = 0 }
    $c.Add_SelectionChanged($OnChange)
    $c
}

# --- Memory page ---
function Format-RgfMb($Mb) { if ($Mb -lt 0) { return '-' }; if ($Mb -ge 1024) { '{0:N1} GB' -f ($Mb / 1024) } else { '{0:N0} MB' -f $Mb } }
function Get-RgfMemColors($m) {
    $use = '#4ADE80'; if ($m.Load -ge 90) { $use = '#F87171' } elseif ($m.Load -ge 75) { $use = '#FBBF24' }
    $free = '#4ADE80'; if ($m.FreeMB -lt 512) { $free = '#F87171' } elseif ($m.FreeMB -lt 1024) { $free = '#FBBF24' }
    @{ Use = $use; Free = $free }
}
function Update-RgfMemTiles {
    if ($script:Page -ne 'Memory' -or $script:SearchActive -or -not $script:RgfMemTiles) { if ($script:RgfMemTimer) { $script:RgfMemTimer.Stop() }; return }
    if ($script:Busy) { return }
    try { $m = Get-RgfMemInfo } catch { $script:RgfMemTimer.Stop(); return }
    $c = Get-RgfMemColors $m
    $set = { param($k, $v, $col) $t = $script:RgfMemTiles[$k]; if ($t) { $t.Text = $v; if ($col) { $t.Foreground = Brush $col } } }
    & $set 'Use' ('{0}%' -f $m.Load) $c.Use
    & $set 'Standby' (Format-RgfMb $m.StandbyMB) $null
    & $set 'Free' (Format-RgfMb $m.FreeMB) $c.Free
    & $set 'Modified' (Format-RgfMb $m.ModifiedMB) $null
}

function New-MemoryContent {
    $panel = New-Object Windows.Controls.StackPanel
    try { Add-RgfMemoryContent $panel }
    catch {
        [void]$panel.Children.Add((New-CheckCard 'warn' 'This page couldn''t load' $_.Exception.Message))
        if (Get-Command Send-BugReport -ErrorAction SilentlyContinue) { Send-BugReport 'Page' 'Memory' $_.Exception.Message $_.ScriptStackTrace }
    }
    $panel
}

function Add-RgfMemoryContent($panel) {
    $m = $null
    try { $m = Get-RgfMemInfo } catch { $m = Get-RgfPackData 'MemInfo' }
    $script:RgfMemTiles = @{}
    if ($m) {
        $c = Get-RgfMemColors $m
        $tiles = New-Object Windows.Controls.Primitives.UniformGrid
        $tiles.Columns = 4; $tiles.Margin = Th 0 0 -10 0
        foreach ($t in @(
            @('Use', ('{0}%' -f $m.Load), ('In use of {0}' -f (Format-RgfMb $m.TotalMB)), $c.Use),
            @('Free', (Format-RgfMb $m.FreeMB), 'Free right now', $c.Free),
            @('Standby', (Format-RgfMb $m.StandbyMB), 'Standby cache', '#60A5FA'),
            @('Modified', (Format-RgfMb $m.ModifiedMB), 'Waiting to be written', '#A1A1AA'))) {
            $tile = New-NetTile $t[1] $t[2] $t[3]
            $script:RgfMemTiles[$t[0]] = $tile.Child.Children[0]
            [void]$tiles.Children.Add($tile)
        }
        [void]$panel.Children.Add($tiles)
        if (-not $m.Lists) {
            [void]$panel.Children.Add((New-CheckCard 'info' 'Windows didn''t share the standby numbers' 'Free memory shows what Windows calls Available. Cleaning still works.'))
        }
    }
    if (-not $script:RgfMemTimer) {
        $script:RgfMemTimer = New-Object Windows.Threading.DispatcherTimer
        $script:RgfMemTimer.Interval = [TimeSpan]::FromSeconds(3)
        $script:RgfMemTimer.Add_Tick({ Update-RgfMemTiles })
    }
    $script:RgfMemTimer.Start()

    [void]$panel.Children.Add((New-Object Windows.Controls.Border -Property @{ Height = 12 }))
    [void]$panel.Children.Add((New-BannerCard 'Clean RAM now' 'Empties the standby list: files Windows keeps in RAM in case they are needed again. It''s the same Windows call ISLC and Mem Reduct use. Nothing you have open is closed.' 'Clean RAM' {
        Start-Work 'action' @{} $false ('mem-clean|{0}|{1}' -f [int][bool]$script:RgfMemOpt.Modified, [int][bool]$script:RgfMemOpt.WorkingSets)
    }))

    $r = Get-RgfPackData 'MemClean'
    if ($r) {
        $detail = 'Free memory went from {0} to {1}. Standby cache: {2} to {3}.' -f (Format-RgfMb $r.Before.FreeMB), (Format-RgfMb $r.After.FreeMB), (Format-RgfMb $r.Before.StandbyMB), (Format-RgfMb $r.After.StandbyMB)
        if ($r.FreedMB -ge 100) { [void]$panel.Children.Add((New-CheckCard 'ok' ('Freed {0:N0} MB at {1:HH:mm}' -f $r.FreedMB, $r.Time) $detail)) }
        else { [void]$panel.Children.Add((New-CheckCard 'info' ('Only {0:N0} MB to free at {1:HH:mm}' -f $r.FreedMB, $r.Time) ($detail + ' Windows wasn''t holding much spare cache, so your PC didn''t need a clean.'))) }
    }

    $opt = New-Card
    $os = New-Object Windows.Controls.StackPanel
    [void]$os.Children.Add((New-Text 'Advanced' 12 '#6E6E78' -Bold))
    [void]$os.Children.Add((New-RgfToggleRow 'Also write out the modified list' 'Saves changed memory pages to disk first, so more can be freed. Causes a short burst of disk activity.' ([bool]$script:RgfMemOpt.Modified) 'Modified' { param($s, $e) $script:RgfMemOpt.Modified = [bool]$s.IsChecked }))
    [void]$os.Children.Add((New-RgfToggleRow 'Also trim every app''s memory (working sets)' 'Advanced, and usually worse: apps and games then read their memory back from disk, which can cause a hitch. Only for a quick look at how much RAM apps really need.' ([bool]$script:RgfMemOpt.WorkingSets) 'WorkingSets' { param($s, $e) $script:RgfMemOpt.WorkingSets = [bool]$s.IsChecked }))
    $opt.Child = $os
    [void]$panel.Children.Add($opt)

    # Automatic cleaning (Premium installs the service; turning it off is free).
    [void]$panel.Children.Add((New-SectionTitle 'Automatic cleaning (Premium)'))
    $st = Get-RgfMemAutoState
    $rule = 'Checks every {0} seconds and cleans the standby list only when free memory is below {1} and the standby cache is above {2}, at most once every {3} seconds.' -f $st.IntervalSec, (Format-RgfMb $st.FreeBelowMB), (Format-RgfMb $st.StandbyAboveMB), $st.CooldownSec
    if ($st.Running) {
        $txt = $rule
        if ($st.Cleans) { $txt += ' Cleaned {0:N0} time(s) so far; last at {1} ({2:N0} MB freed).' -f $st.Cleans, $st.LastClean, $st.LastFreedMB }
        else { $txt += ' It hasn''t needed to clean yet.' }
        [void]$panel.Children.Add((New-CheckCard 'ok' 'Automatic cleaning is on' ($txt + ' It runs as the "RGF21 Memory Cleaner" service and uses no measurable CPU.')))
    } elseif ($st.Installed) {
        [void]$panel.Children.Add((New-CheckCard 'warn' 'Automatic cleaning is installed but not running' 'Turn it on again below, or turn it off to remove it.'))
    } else {
        [void]$panel.Children.Add((New-CheckCard 'info' 'Automatic cleaning is off' 'Nothing runs in the background. Turn it on below to clean only when free memory runs low.'))
    }
    if ($script:IsPremium) {
        $total = 16384
        if ($m -and $m.TotalMB -gt 0) { $total = $m.TotalMB }
        $half = [int]([math]::Round($total / 2 / 512) * 512)
        $freeChoices = @(@('1 GB (ISLC default)', 1024), @('2 GB', 2048), @('3 GB', 3072), @('4 GB', 4096))
        if (@(1024, 2048, 3072, 4096) -notcontains $half) { $freeChoices += , @(('Half of my RAM ({0})' -f (Format-RgfMb $half)), $half) }
        if (-not $script:RgfMemPick.Free) { $script:RgfMemPick.Free = $st.FreeBelowMB }
        if (-not $script:RgfMemPick.Standby) { $script:RgfMemPick.Standby = $st.StandbyAboveMB }
        if (@($freeChoices | ForEach-Object { $_[1] }) -notcontains $script:RgfMemPick.Free) { $freeChoices += , @((Format-RgfMb $script:RgfMemPick.Free), $script:RgfMemPick.Free) }
        $sbChoices = @(@('512 MB', 512), @('1 GB (ISLC default)', 1024), @('2 GB', 2048))
        if (@(512, 1024, 2048) -notcontains $script:RgfMemPick.Standby) { $sbChoices += , @((Format-RgfMb $script:RgfMemPick.Standby), $script:RgfMemPick.Standby) }

        $card = New-Card
        $cs = New-Object Windows.Controls.StackPanel
        foreach ($row in @(
            @('Clean when free memory is below', 'Higher cleans earlier. Most PCs: 1 GB. If you still stutter, try half of your RAM.', $freeChoices, $script:RgfMemPick.Free, { param($s, $e) if ($s.SelectedItem) { $script:RgfMemPick.Free = [int]$s.SelectedItem.Tag } }),
            @('and the standby cache is above', 'Stops it cleaning when there is little to gain.', $sbChoices, $script:RgfMemPick.Standby, { param($s, $e) if ($s.SelectedItem) { $script:RgfMemPick.Standby = [int]$s.SelectedItem.Tag } }))) {
            $g = New-Columns 'Star', 'Auto'
            $g.Margin = Th 0 4 0 8
            $sp = New-Object Windows.Controls.StackPanel
            $sp.VerticalAlignment = 'Center'
            [void]$sp.Children.Add((New-Text $row[0] 13.5 '#F4F4F5' -Bold))
            $d = New-Text $row[1] 12.5 '#8C8C95' -Wrap; $d.Margin = Th 0 2 16 0
            [void]$sp.Children.Add($d)
            [void]$g.Children.Add($sp)
            $combo = New-RgfCombo $row[2] $row[3] $row[4]
            [Windows.Controls.Grid]::SetColumn($combo, 1)
            [void]$g.Children.Add($combo)
            [void]$cs.Children.Add($g)
        }
        $btns = New-Object Windows.Controls.StackPanel
        $btns.Orientation = 'Horizontal'; $btns.HorizontalAlignment = 'Right'; $btns.Margin = Th 0 6 0 0
        $onText = $(if ($st.Running) { 'Save' } else { 'Turn on' })
        if ($st.Installed) { [void]$btns.Children.Add((New-RgfButton 'Turn off' 'GhostBtn' { Start-Work 'action' @{} $false 'mem-auto-off' })) }
        [void]$btns.Children.Add((New-RgfButton $onText 'AccentBtn' { Start-Work 'action' @{} $false ('mem-auto-on|{0}|{1}' -f [int]$script:RgfMemPick.Free, [int]$script:RgfMemPick.Standby) }))
        [void]$cs.Children.Add($btns)
        $card.Child = $cs
        [void]$panel.Children.Add($card)
    } else {
        if ($st.Installed) { [void]$panel.Children.Add((New-ActionCard 0xE711 'Turn automatic cleaning off' 'Removes the RGF21 Memory Cleaner service and its settings. Works without Premium.' 'Turn off' { Start-Work 'action' @{} $false 'mem-auto-off' })) }
        [void]$panel.Children.Add((New-ActionCard 0xE72E 'Clean automatically with Premium' 'A tiny background service (no window, no measurable CPU) cleans the standby list for you, only when free memory runs low - like ISLC, without keeping an app open.' 'Get Premium' { Show-Unlock }))
    }

    [void]$panel.Children.Add((New-SectionTitle 'Good to know'))
    [void]$panel.Children.Add((New-CheckCard 'info' 'It fixes stutter, it isn''t an FPS booster' 'Windows keeps recently used files in RAM as a standby cache and normally frees it by itself. On PCs with 8 or 16 GB, a game can run out of free memory before Windows does, which shows up as stutter and 1% low drops. Cleaning the standby list early prevents that. With plenty of free RAM, cleaning changes nothing, and average FPS doesn''t go up.'))
}

# --- DNS page ---
function Get-RgfDnsAdaptersCached {
    $a = Get-RgfPackData 'DnsAdapters'
    if ($null -eq $a -or -not $script:RgfDnsAt -or ((Get-Date) - $script:RgfDnsAt).TotalSeconds -gt 30) {
        $a = @(Get-RgfDnsAdapters)
        Set-RgfPackData 'DnsAdapters' $a
        $script:RgfDnsAt = Get-Date
    }
    @($a)
}
function Get-RgfDnsPicked { @(Get-RgfDnsAdaptersCached | Where-Object { $script:RgfDnsSel[$_.Guid] }) }
function Get-RgfDnsLabel($Adapter) {
    $cur = Get-RgfDnsCurrent $Adapter
    $ips = (@($Adapter.Now4) + @($Adapter.Now6) | Select-Object -First 3) -join ', '
    if ($cur -eq 'auto') { if ($ips) { return "Automatic ($ips)" } else { return 'Automatic' } }
    if ($cur -eq 'custom') { return "Typed by hand ($ips)" }
    "$((Get-RgfDnsProvider $cur).Name) ($ips)"
}

function New-DnsContent {
    $panel = New-Object Windows.Controls.StackPanel
    try { Add-RgfDnsContent $panel }
    catch {
        [void]$panel.Children.Add((New-CheckCard 'warn' 'This page couldn''t load' $_.Exception.Message))
        if (Get-Command Send-BugReport -ErrorAction SilentlyContinue) { Send-BugReport 'Page' 'Dns' $_.Exception.Message $_.ScriptStackTrace }
    }
    $panel
}

function Add-RgfDnsContent($panel) {
    if ($script:RgfDnsFresh) { $script:RgfDnsAt = Get-Date; $script:RgfDnsFresh = $false }
    $adapters = @(Get-RgfDnsAdaptersCached)
    foreach ($a in $adapters) { if (-not $script:RgfDnsSel.ContainsKey($a.Guid)) { $script:RgfDnsSel[$a.Guid] = [bool]$a.Default } }
    $test = Get-RgfPackData 'DnsTest'
    $picked = @($adapters | Where-Object { $script:RgfDnsSel[$_.Guid] })
    $inUse = @($picked | ForEach-Object { Get-RgfDnsCurrent $_ } | Select-Object -Unique)

    [void]$panel.Children.Add((New-SectionTitle 'Your connection'))
    $card = New-Card
    $cs = New-Object Windows.Controls.StackPanel
    if (-not $adapters) { [void]$cs.Children.Add((New-Text 'No connected network adapter found.' 13 '#93939C')) }
    foreach ($a in $adapters) {
        $desc = Get-RgfDnsLabel $a
        if ($a.Virtual) { $desc += '. Looks like a VPN or virtual adapter (ExitLag, WireGuard...), so it is left alone unless you switch it on.' }
        [void]$cs.Children.Add((New-RgfToggleRow ("{0}  -  {1}" -f $a.Name, $a.Desc) $desc ([bool]$script:RgfDnsSel[$a.Guid]) $a.Guid { param($s, $e) $script:RgfDnsSel[[string]$s.Tag] = [bool]$s.IsChecked }))
    }
    $doh = Test-RgfDohSupported
    $dohDesc = 'Uses DNS over HTTPS, so your provider or a public Wi-Fi can''t read or change your lookups. Falls back to normal DNS on networks that block it. Applies when you pick a DNS below (not Automatic).'
    if (-not $doh) { $dohDesc = 'Needs Windows 11.' }
    $sep = New-Object Windows.Controls.Border
    $sep.Height = 1; $sep.Background = Brush '#24242A'; $sep.Margin = Th 0 8 0 8
    [void]$cs.Children.Add($sep)
    [void]$cs.Children.Add((New-RgfToggleRow 'Encrypted DNS when possible' $dohDesc ($doh -and [bool]$script:RgfDnsDoh) 'doh' { param($s, $e) $script:RgfDnsDoh = [bool]$s.IsChecked } $doh))
    $card.Child = $cs
    [void]$panel.Children.Add($card)

    [void]$panel.Children.Add((New-BannerCard 'Find the fastest DNS for you' 'Asks every DNS below, and the one you use now, the same 15 questions and shows the typical answer time. Takes about 10 seconds.' $(if ($test) { 'Test again' } else { 'Test speed' }) {
        Start-Work 'action' @{} $false 'dns-test'
    }))
    if ($test) {
        $rows = @($test.Rows | Sort-Object { if ($null -eq $_.Median) { 99999 } else { $_.Median } })
        $tc = New-Card
        $tc.Padding = Th 18 10 18 10
        $ts = New-Object Windows.Controls.StackPanel
        foreach ($row in $rows) {
            $g = New-Columns 'Star', '120'
            $g.Margin = Th 0 5 0 5
            $np = New-Object Windows.Controls.WrapPanel
            $n = New-Text $row.Name 13.5 '#F4F4F5' -Bold
            [void]$np.Children.Add($n)
            if ($row.Id -eq $test.Best) { [void]$np.Children.Add((New-Pill 'Fastest' '#12291C' '#4ADE80')) }
            if ($inUse -contains $row.Id -or $row.Id -eq 'current') { [void]$np.Children.Add((New-Pill 'In use' '#0F2236' '#60A5FA')) }
            [void]$g.Children.Add($np)
            $col = '#4ADE80'; $txt = 'no answer'
            if ($null -eq $row.Median) { $col = '#F87171' } else {
                $txt = '{0:N0} ms' -f $row.Median
                if ($row.Median -gt 60) { $col = '#F87171' } elseif ($row.Median -gt 25) { $col = '#FBBF24' }
            }
            $ms = New-Text $txt 13.5 $col -Bold
            $ms.HorizontalAlignment = 'Right'
            if ($row.Answered -lt $row.Sent) { $ms.ToolTip = '{0} of {1} questions answered' -f $row.Answered, $row.Sent }
            [Windows.Controls.Grid]::SetColumn($ms, 1)
            [void]$g.Children.Add($ms)
            [void]$ts.Children.Add($g)
        }
        $tc.Child = $ts
        [void]$panel.Children.Add($tc)
        $best = $rows | Where-Object { $_.Id -eq $test.Best } | Select-Object -First 1
        $mine = @($rows | Where-Object { $_.Id -eq 'current' -or $inUse -contains $_.Id } | Where-Object { $null -ne $_.Median } | Sort-Object { $_.Median }) | Select-Object -First 1
        if ($best) {
            if ($mine -and $mine.Id -eq $best.Id) {
                [void]$panel.Children.Add((New-CheckCard 'ok' "You already use the fastest: $($best.Name)" 'Nothing to change.'))
            } elseif ($mine -and ($mine.Median - $best.Median) -lt 3) {
                [void]$panel.Children.Add((New-CheckCard 'ok' 'Your current DNS is already about as fast' ('{0} answered in {1:N0} ms, yours in {2:N0} ms. Switching wouldn''t make a difference you can feel; pick one below only if you want its filtering or privacy.' -f $best.Name, $best.Median, $mine.Median)))
            } else {
                [void]$panel.Children.Add((New-CheckCard 'info' "Recommended: $($best.Name)" ('It answered fastest here ({0:N0} ms). Press Use next to it below.' -f $best.Median)))
            }
        }
    }

    [void]$panel.Children.Add((New-SectionTitle 'Choose a DNS'))
    foreach ($p in $rgfDnsList) {
        $c = New-Card
        $c.Padding = Th 20 14 20 14
        $g = New-Columns 'Star', 'Auto'
        $sp = New-Object Windows.Controls.StackPanel
        $head = New-Object Windows.Controls.WrapPanel
        [void]$head.Children.Add((New-Text $p.Name 14.5 '#F4F4F5' -Bold))
        if ($picked.Count -and $inUse.Count -eq 1 -and $inUse[0] -eq $p.Id) { [void]$head.Children.Add((New-Pill 'In use' '#0F2236' '#60A5FA')) }
        if ($test -and $test.Best -eq $p.Id) { [void]$head.Children.Add((New-Pill 'Fastest' '#12291C' '#4ADE80')) }
        if ($p.Id -eq 'auto') { [void]$head.Children.Add((New-Pill 'Windows default' '#1F1F25' '#A1A1AA')) }
        [void]$sp.Children.Add($head)
        $d = New-Text $p.Note 13 '#93939C' -Wrap
        $d.Margin = Th 0 3 0 0
        [void]$sp.Children.Add($d)
        if ($p.V4.Count) {
            $ip = New-Text ((@($p.V4) -join '  ') + '     IPv6: ' + (@($p.V6) -join '  ')) 11.5 '#64646D' -Wrap
            $ip.Margin = Th 0 4 0 0
            [void]$sp.Children.Add($ip)
        }
        [void]$g.Children.Add($sp)
        $btn = New-RgfButton 'Use' 'Btn' {
            param($s, $e)
            $guids = @(Get-RgfDnsPicked | ForEach-Object { $_.Guid })
            if (-not $guids) { Show-Toast 'Switch on at least one network adapter at the top first.' 'warn'; return }
            $script:RgfDnsFresh = $true
            Start-Work 'action' @{} $false ('dns-set|{0}|{1}|{2}' -f [string]$s.Tag, [int][bool]$script:RgfDnsDoh, ($guids -join ','))
        } $p.Id
        [Windows.Controls.Grid]::SetColumn($btn, 1)
        [void]$g.Children.Add($btn)
        $c.Child = $g
        [void]$panel.Children.Add($c)
    }

    if (Test-RgfDnsBackup) {
        [void]$panel.Children.Add((New-ActionCard 0xE7A7 'Put back my old DNS' 'RGF21 saved exactly what each adapter had before its first change. This puts all of it back, including encrypted DNS settings.' 'Put back' {
            $script:RgfDnsFresh = $true
            Start-Work 'action' @{} $false 'dns-restore'
        }))
    }
    [void]$panel.Children.Add((New-SectionTitle 'Good to know'))
    [void]$panel.Children.Add((New-CheckCard 'info' 'DNS doesn''t change your ping in games' 'DNS only turns names (websites, launchers, matchmaking) into addresses, once, before you connect. A faster DNS makes pages and launchers start a little quicker; the filtering ones block bad sites. Your in-game ping stays the same - see the Connection test for that.'))
}
# END rgf21-ram-dns-ui
