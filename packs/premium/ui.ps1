# UI-side guard for Premium features that don't go through the engine (session, GPU prefs, power, benchmark).
function Assert-Premium {
    if ($script:IsPremium) { return $true }
    Show-Toast 'That is a Premium feature. Open the Premium page to unlock it.' 'warn'
    $false
}

# --- Gaming session: freeze chosen background apps while a game runs --------------------------
# Never touch the shell, system, security software, RGF21 itself or the game.
$SessionNeverPause = @('explorer', 'dwm', 'csrss', 'winlogon', 'services', 'lsass', 'svchost', 'System', 'Idle',
    'audiodg', 'fontdrvhost', 'sihost', 'ctfmon', 'RuntimeBroker', 'SearchHost', 'StartMenuExperienceHost',
    'ShellExperienceHost', 'TextInputHost', 'ApplicationFrameHost', 'SystemSettings', 'LockApp', 'smartscreen',
    'MsMpEng', 'NisSrv', 'SecurityHealthService', 'SecurityHealthSystray', 'cali-tweaks', 'powershell', 'pwsh',
    'conhost', 'WUDFHost', 'dllhost', 'taskhostw', 'wininit', 'spoolsv', 'CaliTimerResolution')

function Suspend-OneProcess([int]$ProcId) {
    $h = [Cali.Proc]::OpenProcess(0x0800, $false, [uint32]$ProcId)
    if ($h -eq [IntPtr]::Zero) { return $false }
    $r = [Cali.Proc]::NtSuspendProcess($h); [void][Cali.Proc]::CloseHandle($h); $r -eq 0
}

# Open apps (with a window) that are safe to pause.
function Get-PausableApps {
    $games = Get-GameProcNames
    $self = [Diagnostics.Process]::GetCurrentProcess().Id
    $byName = @{}
    foreach ($p in Get-Process -ErrorAction SilentlyContinue) {
        if ($p.Id -eq $self) { continue }
        if (-not $p.MainWindowHandle -or $p.MainWindowHandle -eq [IntPtr]::Zero) { continue }
        if ($SessionNeverPause -contains $p.ProcessName -or $games -contains $p.ProcessName) { continue }
        if (-not $byName.ContainsKey($p.ProcessName)) {
            $title = $p.MainWindowTitle; if (-not $title) { $title = $p.ProcessName }
            $byName[$p.ProcessName] = @{ Name = $p.ProcessName; Title = $title }
        }
    }
    @($byName.Values | Sort-Object { $_.Name })
}

function Save-SessionConfig { try { @{ Apps = @($script:SessionApps); Auto = $script:SessionAuto } | ConvertTo-Json | Set-Content -LiteralPath $sessionFile } catch { } }

function Start-GameSession {
    if ($script:SessionActive) { return }
    if (-not (Assert-Premium)) { return }
    $self = [Diagnostics.Process]::GetCurrentProcess().Id
    $script:SessionPaused = @(); $script:SessionActive = $true
    foreach ($name in @($script:SessionApps)) {
        foreach ($p in @(Get-Process -Name $name -ErrorAction SilentlyContinue)) {
            if ($p.Id -eq $self -or $SessionNeverPause -contains $p.ProcessName) { continue }
            $start = 0; try { $start = [long]$p.StartTime.Ticks } catch { }
            if (Suspend-OneProcess $p.Id) {
                # Record each success IMMEDIATELY and persist, so a crash mid-loop strands nothing.
                $script:SessionPaused = @($script:SessionPaused) + ([pscustomobject]@{ Pid = $p.Id; Start = $start; Name = $p.ProcessName })
                Write-SessionActive
            }
        }
    }
    Write-UiLog ("Gaming session on: paused {0} app(s)." -f @($script:SessionPaused).Count)
}

function New-GameSessionContent {
    $panel = New-Object Windows.Controls.StackPanel
    [void]$panel.Children.Add((New-CheckCard 'info' 'Free up your PC while you play' 'Freezes the background apps you choose (a browser, chat, music) while you game, then brings them back exactly where they were. Nothing is closed - just paused. Save anything unsaved in those apps first, since a frozen app can''t respond. Everything resumes when you end the session or close RGF21, and if RGF21 ever closes unexpectedly it resumes them the next time it starts.'))

    $statusCard = New-Card; $statusCard.Padding = Th 18 16 18 16
    $sgc = New-Columns 'Star', 'Auto'
    $ss = New-Object Windows.Controls.StackPanel; $ss.VerticalAlignment = 'Center'
    if ($script:SessionActive) {
        [void]$ss.Children.Add((New-Text ('Session active - {0} app(s) paused' -f @($script:SessionPaused).Count) 15 '#4ADE80' -Bold))
        [void]$ss.Children.Add((New-Text 'Your chosen apps are frozen. Bring them back any time.' 12.5 '#8C8C95'))
    } else {
        [void]$ss.Children.Add((New-Text 'No session running' 15 '#F4F4F5' -Bold))
        [void]$ss.Children.Add((New-Text ('{0} app(s) set to pause.' -f @($script:SessionApps).Count) 12.5 '#8C8C95'))
    }
    [void]$sgc.Children.Add($ss)
    $btn = New-Object Windows.Controls.Button
    $btn.Height = 38; $btn.Padding = Th 18 0 18 0; $btn.VerticalAlignment = 'Center'
    if ($script:SessionActive) { $btn.Style = $window.FindResource('Btn'); $btn.Content = 'Resume everything now'; $btn.Add_Click({ Stop-GameSession; Show-Page 'GameSession' }) }
    else { $btn.Style = $window.FindResource('AccentBtn'); $btn.Content = 'Start session'; $btn.IsEnabled = (@($script:SessionApps).Count -gt 0); $btn.Add_Click({ Start-GameSession; Show-Page 'GameSession' }) }
    [Windows.Controls.Grid]::SetColumn($btn, 1); [void]$sgc.Children.Add($btn)
    $statusCard.Child = $sgc
    [void]$panel.Children.Add($statusCard)

    [void]$panel.Children.Add((New-ActionCard 0xE916 'Start automatically when a game runs' ('RGF21 watches for your installed games and pauses these apps on its own, then resumes them when you quit. Currently ' + $(if ($script:SessionAuto) { 'ON.' } else { 'off.' })) $(if ($script:SessionAuto) { 'Turn off' } else { 'Turn on' }) {
        $script:SessionAuto = -not $script:SessionAuto; Save-SessionConfig
        if (-not $script:SessionAuto -and $script:SessionActive -and $script:SessionByWatcher) { Stop-GameSession }
        Show-Toast $(if ($script:SessionAuto) { 'On. RGF21 will pause your apps when a game starts.' } else { 'Off.' }) 'info'
        Show-Page 'GameSession'
    }))

    [void]$panel.Children.Add((New-SectionTitle 'Apps to pause'))
    $apps = @(Get-PausableApps)
    if (-not $apps) {
        [void]$panel.Children.Add((New-CheckCard 'info' 'No open apps to pause' 'Open the apps you want paused (a browser, Discord, Spotify) then come back and tick them here.'))
        return $panel
    }
    foreach ($a in $apps) {
        $row = New-Card; $row.Padding = Th 14 10 14 10
        $rg = New-Columns 'Auto', 'Star'
        $cb = New-Object Windows.Controls.CheckBox
        $cb.Style = $window.FindResource('Toggle'); $cb.VerticalAlignment = 'Center'; $cb.Margin = Th 0 0 14 0
        $cb.IsChecked = ($script:SessionApps -contains $a.Name); $cb.Tag = $a.Name
        $cb.Add_Click({ param($s, $e)
            $name = $s.Tag
            if ($s.IsChecked) { if ($script:SessionApps -notcontains $name) { $script:SessionApps = @($script:SessionApps) + $name } }
            else { $script:SessionApps = @($script:SessionApps | Where-Object { $_ -ne $name }) }
            Save-SessionConfig
        })
        [void]$rg.Children.Add($cb)
        $tx = New-Object Windows.Controls.StackPanel; [Windows.Controls.Grid]::SetColumn($tx, 1)
        [void]$tx.Children.Add((New-Text $a.Title 13.5 '#F4F4F5' -Bold))
        [void]$tx.Children.Add((New-Text $a.Name 11.5 '#77777F'))
        [void]$rg.Children.Add($tx)
        $row.Child = $rg
        [void]$panel.Children.Add($row)
    }
    $panel
}

# --- Which GPU games use (per-game Windows GPU preference) ------------------------------------
function Set-GamePref([string]$Exe, [int]$N, [string]$Return = 'GameGpu') {
    if (-not (Assert-Premium)) { return }
    $k = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    try {
        if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null }
        $cur = ''
        try { $cur = "$((Get-ItemProperty -Path $k -Name $Exe -ErrorAction Stop).$Exe)" } catch { }
        $cur = $cur -replace 'GpuPreference=\d+;', ''
        if ($N -gt 0) { $cur = "GpuPreference=$N;" + $cur }
        if ($cur) { New-ItemProperty -Path $k -Name $Exe -Value $cur -PropertyType String -Force | Out-Null }
        else { Remove-ItemProperty -Path $k -Name $Exe -ErrorAction SilentlyContinue }
        foreach ($g in $script:GameGpu) { if ($g.Exe -eq $Exe) { $g.Pref = $N } }
        Show-Toast 'Set. Restart the game for it to take effect.' 'ok'
    } catch { Show-Toast "Couldn't change it: $($_.Exception.Message)" 'warn' }
    Show-Page $Return
}

function New-GameGpuCard($g) {
    $card = New-Card; $card.Padding = Th 16 14 16 14
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-Text $g.Name 14.5 '#F4F4F5' -Bold))
    $cur = switch ([int]$g.Pref) { 2 { 'the fast (dedicated) GPU' } 1 { 'the built-in GPU, to save power' } default { 'whichever Windows picks' } }
    $c = New-Text ("Now using: $cur") 12.5 '#8C8C95'; $c.Margin = Th 0 2 0 0
    [void]$sp.Children.Add($c)
    $row = New-Object Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = Th 0 11 0 0
    foreach ($opt in @(@{ n = 2; t = 'High performance' }, @{ n = 0; t = 'Let Windows decide' }, @{ n = 1; t = 'Power saving' })) {
        $b = New-Object Windows.Controls.Button
        $b.Style = $window.FindResource($(if ([int]$g.Pref -eq $opt.n) { 'AccentBtn' } else { 'GhostBtn' }))
        $b.Height = 32; $b.Padding = Th 14 0 14 0; $b.Margin = Th 0 0 8 0
        $b.Content = $opt.t
        $b.Tag = @{ Exe = $g.Exe; N = $opt.n }
        $b.IsEnabled = -not $script:Busy
        $b.Add_Click({ param($s, $e) Set-GamePref $s.Tag.Exe $s.Tag.N })
        [void]$row.Children.Add($b)
    }
    [void]$sp.Children.Add($row)
    $card.Child = $sp
    $card
}

function New-GameGpuContent {
    $panel = New-Object Windows.Controls.StackPanel
    [void]$panel.Children.Add((New-CheckCard 'info' 'For PCs with two graphics chips' 'Gaming laptops have a slow built-in graphics chip and a faster dedicated card. Windows sometimes runs a game on the slow one. Set a game to "High performance" to force the fast card. Restart the game after changing it.'))
    if (-not $script:Hybrid) {
        [void]$panel.Children.Add((New-CheckCard 'ok' 'This PC has one graphics card' 'There is only one GPU here, so Windows always uses it and this setting changes nothing. It mainly helps gaming laptops.'))
    }
    $games = @($script:GameGpu)
    if (-not $games -or $games.Count -eq 0) {
        [void]$panel.Children.Add((New-CheckCard 'info' 'No games found yet' 'RGF21 looks in your Steam, Epic, EA, Riot, Ubisoft, Battle.net and GOG folders. Install a game there, then press Check again on the Overview.'))
        return $panel
    }
    [void]$panel.Children.Add((New-SectionTitle "$($games.Count) game(s) found"))
    foreach ($g in $games) { [void]$panel.Children.Add((New-GameGpuCard $g)) }
    $panel
}

# --- Maintained game profiles (#14) ----------------------------------------------------------
# Curated competitive settings you apply in each game's OWN menu. RGF21 never edits the files of
# anti-cheat games (a ban risk); the PC-side things it CAN do safely (fast-GPU, launch options)
# are offered here. Settings reflect common competitive consensus; keep them conservative.
$GameProfiles = @(
    @{ Id = 'valorant'; Name = 'Valorant'; Exe = 'VALORANT.exe'
        Anti = 'Riot Vanguard (kernel-level anti-cheat)'
        Menu = 'In Valorant: Settings (gear, top-right) > Video'
        Launch = $null
        Groups = @(
            @{ Title = 'General'; Items = @(
                @{ N = 'Limit FPS Always'; V = 'On - set to your monitor refresh rate, or a little higher'; Why = 'Steadier frame pacing and more consistent input lag than running uncapped.' }
                @{ N = 'NVIDIA Reflex Low Latency'; V = 'On + Boost'; Why = 'The biggest input-latency win Valorant offers (needs an NVIDIA GPU).' }
                @{ N = 'VSync'; V = 'Off'; Why = 'VSync adds a frame or two of delay.' }
                @{ N = 'Multithreaded Rendering'; V = 'On'; Why = 'Spreads rendering across CPU cores for higher, steadier FPS.' }
            ) }
            @{ Title = 'Graphics Quality'; Items = @(
                @{ N = 'Material / Texture / Detail / UI Quality'; V = 'Low'; Why = 'Flatter surfaces make enemies easier to pick out and lift FPS.' }
                @{ N = 'Bloom, Distortion, Cast Shadows, First Person Shadows'; V = 'Off'; Why = 'Removes glare and shadow clutter around players.' }
                @{ N = 'Anti-Aliasing'; V = 'MSAA 2x (or Off for the most FPS)'; Why = 'Light smoothing with little cost; off if you need every frame.' }
            ) }
        ) }
    @{ Id = 'cs2'; Name = 'Counter-Strike 2'; Exe = 'cs2.exe'
        Anti = 'VAC (config files and Steam launch options are allowed)'
        Menu = 'In CS2: Settings > Video, and Settings > Game'
        Launch = '-novid -console'
        LaunchWhere = 'Steam > right-click Counter-Strike 2 > Properties > Launch Options'
        Groups = @(
            @{ Title = 'Video'; Items = @(
                @{ N = 'Display Mode'; V = 'Fullscreen'; Why = 'Most direct path to the screen, lowest latency.' }
                @{ N = 'NVIDIA Reflex Low Latency'; V = 'Enabled + Boost'; Why = 'Cuts input latency when your GPU is working hard.' }
                @{ N = 'VSync / Triple-Monitor'; V = 'Off'; Why = 'VSync adds delay.' }
                @{ N = 'Max FPS (fps_max)'; V = '0 (uncapped), or your Hz for steadier pacing'; Why = 'Uncapped for peak FPS; a cap can pace frames more evenly.' }
            ) }
            @{ Title = 'Advanced Video'; Items = @(
                @{ N = 'Boost Player Contrast'; V = 'Enabled'; Why = 'Makes enemy models stand out from the background.' }
                @{ N = 'Shadow / Model / Texture / Shader Detail'; V = 'Low'; Why = 'Higher, steadier FPS with no competitive downside.' }
                @{ N = 'Ambient Occlusion'; V = 'Disabled'; Why = 'Removes soft shading that can hide players.' }
            ) }
        ) }
    @{ Id = 'apex'; Name = 'Apex Legends'; Exe = 'r5apex.exe'
        Anti = 'Easy Anti-Cheat - do not use outside config tools'
        Menu = 'In Apex: Settings > Video'
        Launch = '+fps_max 0'
        LaunchWhere = 'Steam/EA App > Apex Legends > Properties/Settings > Launch Options (set an FPS cap to your Hz instead of 0 if you prefer steadier pacing)'
        Groups = @(
            @{ Title = 'Video'; Items = @(
                @{ N = 'V-Sync'; V = 'Disabled'; Why = 'Removes added latency.' }
                @{ N = 'NVIDIA Reflex'; V = 'Enabled + Boost'; Why = 'Lower, more consistent input lag.' }
                @{ N = 'Adaptive Resolution FPS Target'; V = '0'; Why = 'Stops the game quietly lowering your resolution.' }
                @{ N = 'Texture Streaming Budget'; V = 'Set to your GPU''s VRAM (None/Low if under 6 GB)'; Why = 'Avoids stutter from running out of video memory.' }
            ) }
            @{ Title = 'Model / Effects detail'; Items = @(
                @{ N = 'Model Detail, Effects, Impact Marks'; V = 'Low / Disabled'; Why = 'Cleaner picture, higher FPS.' }
                @{ N = 'Sun Shadow Coverage & Detail, Volumetric Lighting'; V = 'Low / Disabled'; Why = 'Big FPS gains from the heaviest lighting work.' }
            ) }
        ) }
    @{ Id = 'ow2'; Name = 'Overwatch 2'; Exe = 'Overwatch.exe'
        Anti = 'Blizzard anti-cheat - change settings in-game only'
        Menu = 'In Overwatch 2: Options > Video'
        Launch = $null
        Groups = @(
            @{ Title = 'Details'; Items = @(
                @{ N = 'Limit FPS'; V = 'Custom - your monitor Hz or higher'; Why = 'Steady frame pacing; avoids the CPU running hotter than it needs to.' }
                @{ N = 'VSync & Triple Buffering'; V = 'Off'; Why = 'Both add input delay.' }
                @{ N = 'Reduce Buffering'; V = 'On'; Why = 'Trims queued frames for snappier aim.' }
                @{ N = 'NVIDIA Reflex'; V = 'Enabled + Boost'; Why = 'Lowest input latency on NVIDIA cards.' }
                @{ N = 'Graphics Quality / Render Scale'; V = 'Low preset, Render Scale 100%'; Why = 'High FPS while keeping a sharp, native image.' }
            ) }
        ) }
    @{ Id = 'warzone'; Name = 'Call of Duty: Warzone'; Exe = 'cod.exe'
        Anti = 'Ricochet (kernel-level) - never edit its files from outside'
        Menu = 'In the game: Settings > Graphics'
        Launch = $null
        Groups = @(
            @{ Title = 'Display & latency'; Items = @(
                @{ N = 'V-Sync (all)'; V = 'Off'; Why = 'Removes latency.' }
                @{ N = 'NVIDIA Reflex Low Latency'; V = 'Enabled + Boost'; Why = 'Large input-latency reduction.' }
                @{ N = 'Max FPS (Gameplay)'; V = 'Your monitor Hz (or a touch higher)'; Why = 'Steady pacing and cooler, quieter hardware.' }
            ) }
            @{ Title = 'Quality'; Items = @(
                @{ N = 'Shadow Quality, Screen-Space Reflections'; V = 'Low / Off'; Why = 'The heaviest effects for the least competitive value.' }
                @{ N = 'Upscaling (DLSS / FSR)'; V = 'Quality or Balanced if you need more FPS'; Why = 'Recovers FPS with little loss of clarity.' }
            ) }
        ) }
    @{ Id = 'rl'; Name = 'Rocket League'; Exe = 'RocketLeague.exe'
        Anti = 'No kernel anti-cheat - launch options are fine'
        Menu = 'In Rocket League: Settings > Video'
        Launch = '-nomovie'
        LaunchWhere = 'Steam > right-click Rocket League > Properties > Launch Options (Epic: Settings > Rocket League > extra command line arguments)'
        Groups = @(
            @{ Title = 'Video'; Items = @(
                @{ N = 'V-Sync'; V = 'Off'; Why = 'Removes latency; use an FPS cap instead.' }
                @{ N = 'Frame Rate'; V = 'Cap to your Hz (or up to 250)'; Why = 'Smooth, consistent physics feel.' }
                @{ N = 'Render Quality / Detail'; V = 'High Performance / Performance'; Why = 'Maximum FPS for the clearest reads on the ball.' }
                @{ N = 'Dynamic Shadows, Light Shafts, Ambient Occlusion, Depth of Field, Bloom, Motion Blur'; V = 'Off'; Why = 'All visual noise with an FPS cost.' }
            ) }
        ) }
    @{ Id = 'r6'; Name = 'Rainbow Six Siege'; Exe = 'RainbowSix.exe'
        Anti = 'BattlEye - change settings in-game only'
        Menu = 'In Siege: Options > Display and Options > Graphics'
        Launch = $null
        Groups = @(
            @{ Title = 'Display'; Items = @(
                @{ N = 'V-Sync'; V = 'Off'; Why = 'Removes added latency.' }
                @{ N = 'Frame Rate Limit'; V = 'Your monitor Hz'; Why = 'Steady pacing without overworking the GPU.' }
                @{ N = 'Render Scaling'; V = '100'; Why = 'Native sharpness; do not undershoot it for FPS.' }
            ) }
            @{ Title = 'Graphics'; Items = @(
                @{ N = 'Texture / Shadow / Reflection Quality'; V = 'Low (textures to taste if you have VRAM)'; Why = 'High FPS; low shadows also reduce places enemies blend in.' }
                @{ N = 'Lens Effects, Lens Flares, Depth of Field'; V = 'Off'; Why = 'Removes glare that hides enemies.' }
            ) }
        ) }
)

function New-ProfileSettingRow($item) {
    $row = New-Card; $row.Padding = Th 14 11 14 11
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-Text $item.N 13.5 '#F4F4F5' -Bold))
    $v = New-Text ("Set to: " + $item.V) 12.5 '#8FD6A6' -Wrap; $v.Margin = Th 0 3 0 0
    [void]$sp.Children.Add($v)
    $w = New-Text $item.Why 12 '#8C8C95' -Wrap; $w.Margin = Th 0 3 0 0
    [void]$sp.Children.Add($w)
    $row.Child = $sp
    $row
}

# Reuse the per-game GPU preference list to tell whether a profile's game is installed.
function Find-ProfileGame([string]$Exe) {
    foreach ($g in @($script:GameGpu)) {
        if ([IO.Path]::GetFileName($g.Exe) -ieq $Exe) { return $g }
    }
    $null
}

function New-ProfilesContent {
    $panel = New-Object Windows.Controls.StackPanel
    [void]$panel.Children.Add((New-CheckCard 'info' 'Curated competitive settings' 'A solid starting point of well-known competitive settings for each game (last reviewed November 2026) that you can tweak to taste. You change these in the game''s own menu. RGF21 never edits the files of anti-cheat games, so it adds no anti-cheat risk of its own - but always follow each game''s own rules. The PC-side bits RGF21 can do safely (fast GPU, launch options) are here too.'))

    if (-not $script:ProfileSel) { $script:ProfileSel = $GameProfiles[0].Id }

    # Game selector row (wrapping buttons).
    $wrap = New-Object Windows.Controls.WrapPanel; $wrap.Margin = Th 0 6 0 4
    foreach ($p in $GameProfiles) {
        $b = New-Object Windows.Controls.Button
        $b.Style = $window.FindResource($(if ($p.Id -eq $script:ProfileSel) { 'AccentBtn' } else { 'GhostBtn' }))
        $b.Height = 34; $b.Padding = Th 15 0 15 0; $b.Margin = Th 0 0 8 8
        $b.Content = $p.Name; $b.Tag = $p.Id
        $b.Add_Click({ param($s, $e) $script:ProfileSel = $s.Tag; Show-Page 'Profiles' })
        [void]$wrap.Children.Add($b)
    }
    [void]$panel.Children.Add($wrap)

    $prof = @($GameProfiles | Where-Object { $_.Id -eq $script:ProfileSel })[0]
    if (-not $prof) { return $panel }

    # Header card: name, anti-cheat note, where to find the menu.
    $head = New-Card; $head.Padding = Th 18 16 18 16
    $hg = New-Columns 'Auto', 'Star'
    $badge = New-IconBadge 0xE7FC '#FFA1A8' '#2A1115' 40; $badge.Margin = Th 0 0 14 0
    [void]$hg.Children.Add($badge)
    $ht = New-Object Windows.Controls.StackPanel; [Windows.Controls.Grid]::SetColumn($ht, 1)
    [void]$ht.Children.Add((New-Text $prof.Name 17 '#F4F4F5' -Bold))
    [void]$ht.Children.Add((New-Text $prof.Menu 12.5 '#8C8C95' -Wrap))
    $anti = New-Text ("Anti-cheat: " + $prof.Anti) 11.5 '#C9A24B' -Wrap; $anti.Margin = Th 0 4 0 0
    [void]$ht.Children.Add($anti)
    [void]$hg.Children.Add($ht)
    $head.Child = $hg
    [void]$panel.Children.Add($head)

    # Fast-GPU action: only when this PC has two GPUs and we found the game installed.
    if ($script:Hybrid) {
        $found = Find-ProfileGame $prof.Exe
        if ($found) {
            $onFast = ([int]$found.Pref -eq 2)
            $desc = if ($onFast) { 'This game is already set to run on your fast dedicated GPU.' } else { 'On this laptop, make Windows run ' + $prof.Name + ' on the fast dedicated GPU instead of the slow built-in one.' }
            $ac = New-ActionCard 0xE7F4 'Run on the fast GPU' $desc $(if ($onFast) { 'Done' } else { 'Use fast GPU' }) {
                param($s)
                Set-GamePref $s.Tag 2 'Profiles'
            } $found.Exe
            if ($onFast) { $ac.IsEnabled = $false }
            [void]$panel.Children.Add($ac)
        } else {
            [void]$panel.Children.Add((New-ActionCard 0xE7F4 'Run on the fast GPU' ("RGF21 did not find this game in your launchers. Open the ""{0}"" page to set any installed game to the fast dedicated GPU." -f [string](@($Pages | Where-Object { $_.Id -eq 'GameGpu' } | Select-Object -First 1).Title)) 'Open GPU page' { Show-Page 'GameGpu' }))
        }
    }

    # Launch options (only where safe and real).
    if ($prof.Launch) {
        $lc = New-Card; $lc.Padding = Th 16 14 16 14
        $ls = New-Object Windows.Controls.StackPanel
        [void]$ls.Children.Add((New-Text 'Launch options' 13.5 '#F4F4F5' -Bold))
        $box = New-Object Windows.Controls.TextBox
        $box.Text = $prof.Launch; $box.IsReadOnly = $true; $box.FontFamily = New-Object Windows.Media.FontFamily('Consolas')
        $box.FontSize = 13; $box.Background = Brush '#0C0C0F'; $box.Foreground = Brush '#9FE6B5'
        $box.BorderBrush = Brush '#26262C'; $box.BorderThickness = Th 1 1 1 1; $box.Padding = Th 10 7 10 7; $box.Margin = Th 0 8 0 8
        [void]$ls.Children.Add($box)
        if ($prof.LaunchWhere) { [void]$ls.Children.Add((New-Text $prof.LaunchWhere 12 '#8C8C95' -Wrap)) }
        $cb = New-Object Windows.Controls.Button
        $cb.Style = $window.FindResource('GhostBtn'); $cb.Content = 'Copy'; $cb.Height = 30; $cb.Padding = Th 16 0 16 0; $cb.Margin = Th 0 10 0 0; $cb.HorizontalAlignment = 'Left'
        $cb.Tag = $prof.Launch
        $cb.Add_Click({ param($s, $e) try { [Windows.Clipboard]::SetText($s.Tag); Show-Toast 'Launch options copied.' 'ok' } catch { Show-Toast 'Could not copy - select the text and copy it.' 'warn' } })
        [void]$ls.Children.Add($cb)
        $lc.Child = $ls
        [void]$panel.Children.Add($lc)
    }

    # The curated settings, grouped.
    foreach ($grp in $prof.Groups) {
        [void]$panel.Children.Add((New-SectionTitle $grp.Title))
        foreach ($it in $grp.Items) { [void]$panel.Children.Add((New-ProfileSettingRow $it)) }
    }
    $panel
}

# --- Laptop power: battery and heat (#17) ----------------------------------------------------
# The three Windows "Power Mode" overlays. Setting one is instant and reversible - it changes the
# live power mode only, never the saved power plan - so there is nothing to back up or undo.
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

function Set-PowerOverlay([guid]$G, [string]$Label) {
    if (-not (Assert-Premium)) { return }
    try {
        if ([Cali.Power]::PowerSetActiveOverlayScheme($G) -eq 0) { Show-Toast ("Power mode: " + $Label) 'ok' }
        else { Show-Toast 'Windows would not change the power mode.' 'warn' }
    } catch { Show-Toast "Couldn't change the power mode: $($_.Exception.Message)" 'warn' }
    Show-Page 'LaptopPower'
}

# @{ Present; Percent; OnAC } from the battery, or Present=$false if there is none.
function Get-BatteryInfo {
    try {
        $b = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)[0]
        if ($b) { return @{ Present = $true; Percent = [int]$b.EstimatedChargeRemaining; OnAC = ($b.BatteryStatus -ne 1) } }
    } catch { }
    @{ Present = $false; Percent = 0; OnAC = $true }
}

function New-PowerModeCard($mode, [string]$activeId) {
    $active = ($mode.Id -eq $activeId)
    $card = New-Card; $card.Padding = Th 16 14 16 14
    if ($active) { $card.BorderBrush = Brush '#F23A4C'; $card.BorderThickness = Th 1 1 1 1 }
    $g = New-Columns 'Star', 'Auto'
    $sp = New-Object Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
    $titleRow = New-Object Windows.Controls.StackPanel; $titleRow.Orientation = 'Horizontal'
    [void]$titleRow.Children.Add((New-Text $mode.Name 14.5 $(if ($active) { '#FF8D96' } else { '#F4F4F5' }) -Bold))
    if ($active) { [void]$titleRow.Children.Add((New-Pill 'In use' '#2A1115' '#FF8D96')) }
    [void]$sp.Children.Add($titleRow)
    $d = New-Text $mode.Desc 12.5 '#8C8C95' -Wrap; $d.Margin = Th 0 3 0 0
    [void]$sp.Children.Add($d)
    [void]$g.Children.Add($sp)
    if (-not $active) {
        $b = New-Object Windows.Controls.Button
        $b.Style = $window.FindResource('Btn'); $b.Content = 'Use this'; $b.MinWidth = 92
        $b.VerticalAlignment = 'Center'; $b.Margin = Th 14 0 0 0
        $b.Tag = @{ Guid = $mode.Guid; Name = $mode.Name }
        $b.Add_Click({ param($s, $e) Set-PowerOverlay $s.Tag.Guid $s.Tag.Name })
        [Windows.Controls.Grid]::SetColumn($b, 1)
        [void]$g.Children.Add($b)
    }
    $card.Child = $g
    $card
}

function New-LaptopPowerContent {
    $panel = New-Object Windows.Controls.StackPanel
    [void]$panel.Children.Add((New-CheckCard 'info' 'The quick speed, heat and battery trade-off' 'Windows'' Power Mode is the fastest way to balance performance against heat, fan noise and battery life. Switching is instant and completely reversible - it changes only the live power mode, not your saved power plan, so there''s nothing to undo.'))

    $bat = Get-BatteryInfo
    $active = Get-PowerOverlayId
    if (-not $active) {
        [void]$panel.Children.Add((New-CheckCard 'warn' 'Power Mode not available' 'This PC doesn''t expose the Windows Power Mode slider (some desktops and vendor-managed laptops don''t). Use your laptop maker''s app, or the Power page, instead.'))
        return $panel
    }

    # Status line: battery + where its power is coming from.
    if ($bat.Present) {
        $where = if ($bat.OnAC) { 'Plugged in' } else { 'On battery' }
        $st = if ($bat.OnAC) { 'ok' } else { 'info' }
        [void]$panel.Children.Add((New-CheckCard $st ("$where - battery at $($bat.Percent)%") $(if ($bat.OnAC) { 'Great for gaming: with the charger connected you can use Best performance without draining the battery.' } else { 'Running on battery. Best performance will play hardest but empties the battery fast; Best power efficiency lasts longest.' })))
    }

    if ($active -eq 'unknown') {
        [void]$panel.Children.Add((New-CheckCard 'info' 'Custom or unknown power mode' 'Your PC is on a power mode RGF21 doesn''t recognise - usually one set by your laptop maker''s app. None of the three below is marked in use. Pick one to switch to a standard Windows mode, or leave it as it is.'))
    }

    [void]$panel.Children.Add((New-SectionTitle 'Power mode'))
    foreach ($m in $PowerModes) { [void]$panel.Children.Add((New-PowerModeCard $m $active)) }

    # A gentle, situational nudge.
    $tip = $null
    if ($bat.Present -and -not $bat.OnAC -and $active -eq 'perf') { $tip = 'You''re on Best performance while on battery - expect it to drain quickly. Switch to Balanced or Best power efficiency to stretch it out.' }
    elseif ($bat.Present -and $bat.OnAC -and $active -eq 'eff') { $tip = 'You''re plugged in but on Best power efficiency. For gaming, Best performance will give you noticeably more frames.' }
    if ($tip) { [void]$panel.Children.Add((New-CheckCard 'info' 'Tip' $tip)) }

    [void]$panel.Children.Add((New-ActionCard 0xE713 'Want finer control?' 'For per-app tuning, undervolting or custom fan curves, use your laptop maker''s app (Armoury Crate, Legion/Lenovo Vantage, MSI Center, etc.). RGF21''s Power page also has the Ultimate Performance plan and latency-focused power tweaks.' 'Open Power page' { Show-Page 'Power' }))
    $panel
}

# --- Comparable presets (#19) ----------------------------------------------------------------
# Named bundles you can compare and pick from. A preset only SELECTS its switches (adds them to
# the review list) - it never turns anything off, and nothing changes until you press Apply, which
# makes a restore point first. Built on the same Set-Preset machinery as "Recommended".
function New-PresetCard($p) {
    $count = 0
    foreach ($t in $Tweaks) {
        if ($t.Kind -eq 'startup' -or $null -eq $script:State[$t.Id]) { continue }
        if ((& $p.Want $t) -and -not [bool]$script:Ui[$t.Id].Check.IsChecked) { $count++ }
    }
    $card = New-Card; $card.Padding = Th 18 15 18 15
    $g = New-Columns 'Auto', 'Star', 'Auto'
    $badge = New-IconBadge $p.Glyph '#FF8D96' '#2A1115' 40; $badge.Margin = Th 0 0 16 0
    [void]$g.Children.Add($badge)
    $sp = New-Object Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'; [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Text $p.Name 15 '#F4F4F5' -Bold))
    $d = New-Text $p.Desc 12.5 '#93939C' -Wrap; $d.Margin = Th 0 3 0 0
    [void]$sp.Children.Add($d)
    $cnt = if ($count) { New-Text ("Selects $count switch(es) that are off" ) 11.5 '#FF8D96' } else { New-Text 'Everything in this preset is already on' 11.5 '#5FD08A' }
    $cnt.Margin = Th 0 6 0 0
    [void]$sp.Children.Add($cnt)
    [void]$g.Children.Add($sp)
    $b = New-Object Windows.Controls.Button
    $b.VerticalAlignment = 'Center'; $b.Margin = Th 16 0 0 0; $b.MinWidth = 96
    if ($count) {
        $b.Style = $window.FindResource('AccentBtn'); $b.Content = 'Select'
        $b.Tag = $p.Want
        $b.Add_Click({ param($s, $e) Set-Preset $s.Tag; Show-Page 'Presets' })
    } else {
        $b.Style = $window.FindResource('Btn'); $b.Content = 'All on'; $b.IsEnabled = $false
    }
    [Windows.Controls.Grid]::SetColumn($b, 2)
    [void]$g.Children.Add($b)
    $card.Child = $g
    $card
}

# Dual-CCD Ryzen X3D: AMD's V-Cache driver uses Xbox Game Bar's game detection to park the chiplet without
# the V-Cache, so presets never pick the switches that turn Game Bar / Game DVR / Xbox services off there
# (same rule as the power plan). game-dvr is the free pack's background-recording switch.
function Test-X3dGameBarKeep($t) {
    if ($t.Id -notin @('svc-xbox', 'game-dvr')) { return $false }
    try { [bool](Test-DualCcdX3D) } catch { $false }
}

function New-PresetsContent {
    $panel = New-Object Windows.Controls.StackPanel
    [void]$panel.Children.Add((New-CheckCard 'info' 'Pick a starting point' 'Each preset is a ready-made bundle of switches for a different goal. Compare them below and pick one - it just ticks its switches for you to review. Nothing changes until you press Apply at the bottom, and presets only turn things ON, never off, so they can''t undo anything.'))

    $presets = @(
        @{ Glyph = 0xEA18; Name = 'Safe starter'
           Desc = 'The gentlest set - only the safe, fully reversible basics we recommend for your PC. A great first step if you want to be careful.'
           Want = { param($t) [bool]$script:Rec[$t.Id] -and $t.Level -eq 'Safe' -and -not (Test-X3dGameBarKeep $t) } }
        @{ Glyph = 0xEC4A; Name = 'Balanced (recommended)'
           Desc = 'Everything RGF21 recommends for your hardware - the all-round pick for most gamers. The same as pressing "Select recommended".'
           Want = { param($t) [bool]$script:Rec[$t.Id] -and -not (Test-X3dGameBarKeep $t) } }
        @{ Glyph = 0xE945; Name = 'Max FPS (esports)'
           Desc = 'Goes further for the lowest latency and the most frames: trims background work and visual extras across your GPU, Windows, network and input. Leaves your security settings alone.'
           Want = { param($t)
               if ($t.Id -in @('wu-off', 'uac-off', 'mem-integrity', 'defender-game-exclusions', 'nv-fps-cap', 'maintenance-off', 'auto-hdr-off')) { return $false }
               if (Test-X3dGameBarKeep $t) { return $false }   # dual-CCD Ryzen X3D: keep Game Bar working
               if ($t.Id -eq 'cali-plan' -and -not [bool]$script:Rec[$t.Id]) { return $false }   # dual-CCD Ryzen X3D: keep Balanced
               if ($t.Cat -in @('Gaming', 'NVIDIA', 'AMD', 'Responsiveness', 'Power', 'Input', 'Network')) { return ($t.Level -ne 'Advanced') }
               if ($t.Cat -eq 'Interrupts') { return ($t.Level -ne 'Advanced' -and ([bool]$script:Rec[$t.Id] -or $t.Level -eq 'Safe')) }   # app 4.4.2 page
               if ($t.Cat -in @('System', 'Services')) { return [bool]$script:Rec[$t.Id] }
               $false } }
        @{ Glyph = 0xE74D; Name = 'Privacy and clean'
           Desc = 'Stops Windows collecting data about you and strips out ads, suggestions, Bing, Widgets and Copilot. Doesn''t touch performance.'
           Want = { param($t) ($t.Cat -in @('Privacy', 'Ads')) -and $t.Level -ne 'Advanced' } }
    )
    foreach ($p in $presets) { [void]$panel.Children.Add((New-PresetCard $p)) }

    [void]$panel.Children.Add((New-CheckCard 'info' 'Mix and match' 'Presets add to each other - you can pick more than one, or select a preset and then fine-tune the individual switches on any page before applying. Each page''s own "defaults" button clears that page again.'))
    $panel
}

# --- Responsiveness benchmark (#9) (free since app 4.3.3: the same code is in the app; kept here for older apps) -----------------------------------------------------------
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

# --- Remove apps (built-in uninstaller) ----------------------------------------------------
# Updates the "N selected" text and the Remove button as the tick boxes change.
function Update-DebloatSelection {
    if (-not $script:DebloatChecks) { return }
    $n = @($script:DebloatChecks | Where-Object { $_.IsChecked }).Count
    if ($script:DebloatSelText) { $script:DebloatSelText.Text = T ('{0} selected' -f $n) }
    if ($script:DebloatRemoveBtn) {
        $script:DebloatRemoveBtn.IsEnabled = ($n -gt 0) -and -not $script:Busy
        $script:DebloatRemoveBtn.Content = T ('Remove selected ({0})' -f $n)
    }
}

# Removes every ticked app in one go (Store apps silently, programs via their own uninstaller).
function Start-RemoveSelected {
    if ($script:Busy -or -not $script:DebloatChecks) { return }
    $apps = @($script:DebloatChecks | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag })
    if (-not $apps) { return }
    $script:PendingUninstallList = $apps
    Show-Dialog ('Remove {0} app(s)?' -f $apps.Count) 'The apps you ticked will be removed. Store apps come off right away and can be reinstalled from the Microsoft Store; any classic programs open their own uninstaller.' 'Remove them' 'Cancel' {
        $list = $script:PendingUninstallList; if (-not $list) { return }
        Write-UiLog ('Removing {0} app(s)...' -f $list.Count)
        $payload = ($list | ForEach-Object {
            $tb = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($_.Target)"))
            $nb = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($_.Name)"))
            "$($_.Kind) $tb $nb" }) -join "`n"
        $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($payload))
        Start-Work 'action' @{} $false ("uninstall-multi|$b64")
    }
}

# One app line: a tick box, icon, name with Store app / Program / Recommended / Moderate pills,
# and the publisher or blurb. Recommended apps come pre-ticked. Clicking the row toggles the box.
function New-DebloatRow($App) {
    $row = New-Columns 'Auto', 'Auto', 'Star'
    $row.Margin = Th 8 9 10 9
    $row.Background = Brush '#00000000'; $row.Cursor = [Windows.Input.Cursors]::Hand
    $cb = New-Object Windows.Controls.CheckBox
    $cb.VerticalAlignment = 'Center'; $cb.Margin = Th 2 0 12 0
    $cb.LayoutTransform = New-Object Windows.Media.ScaleTransform 1.25, 1.25
    $cb.IsChecked = [bool]$App.Rec
    $cb.Tag = $App
    $cb.Add_Checked({ Update-DebloatSelection }); $cb.Add_Unchecked({ Update-DebloatSelection })
    [void]$script:DebloatChecks.Add($cb)
    [void]$row.Children.Add($cb)
    $badge = New-IconBadge 0xE896 '#FF8D96' '#2A1115' 28
    $badge.Margin = Th 0 0 12 0; $badge.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($badge, 1)
    [void]$row.Children.Add($badge)
    $mid = New-Object Windows.Controls.StackPanel
    $mid.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($mid, 2)
    $head = New-Object Windows.Controls.WrapPanel
    $nm = New-Text $App.Name 13.5 '#F4F4F5' -Bold
    $nm.VerticalAlignment = 'Center'
    [void]$head.Children.Add($nm)
    if ($App.Kind -eq 'appx') { [void]$head.Children.Add((New-Pill 'Store app' '#16233A' '#8FB6FF')) }
    else { [void]$head.Children.Add((New-Pill 'Program' '#1F1F25' '#A1A1AA')) }
    if ($App.Rec) { [void]$head.Children.Add((New-Pill 'Recommended' '#12291C' '#4ADE80')) }
    if ($App.Level -eq 'Moderate') { [void]$head.Children.Add((New-Pill 'Moderate' '#2E240F' '#FBBF24')) }
    [void]$mid.Children.Add($head)
    $sub = if ($App.Desc) { $App.Desc } elseif ($App.Publisher) { $App.Publisher } else { '' }
    if ($sub) { $d = New-Text $sub 12 '#8C8C95' -Wrap; $d.Margin = Th 0 3 0 0; [void]$mid.Children.Add($d) }
    [void]$row.Children.Add($mid)
    $row.Tag = $cb
    $row.Add_MouseLeftButtonUp({ param($s, $e) if ($e.OriginalSource -isnot [Windows.Controls.Primitives.ToggleButton]) { $s.Tag.IsChecked = -not $s.Tag.IsChecked } })
    $row
}

function New-DebloatContent {
    $panel = New-Object Windows.Controls.StackPanel
    if ($null -eq $script:Apps) {
        [void]$panel.Children.Add((New-CheckCard 'info' 'Scanning your apps' 'Reading the apps installed on this PC. One moment...'))
        return $panel
    }
    # Recommended (bloat) first, then the rest A-Z. Recommended come pre-ticked.
    $apps = @($script:Apps | Sort-Object @{ Expression = { -[int][bool]$_.Rec } }, @{ Expression = { $_.Name.ToLower() } })
    $script:DebloatChecks = New-Object System.Collections.ArrayList

    # Search box
    $sw = New-Object Windows.Controls.Grid
    $sw.Margin = Th 0 0 0 12
    $sb = New-Object Windows.Controls.TextBox
    $sb.Style = $window.FindResource('Search'); $sb.Height = 42; $sb.Text = [string]$script:DebloatFilter
    $gl = New-Glyph 0xE721 14 '#64646D'; $gl.IsHitTestVisible = $false; $gl.HorizontalAlignment = 'Left'; $gl.VerticalAlignment = 'Center'; $gl.Margin = Th 12 0 0 0
    $hint = New-Text 'Search your apps...' 13.5 '#5F5F68'; $hint.IsHitTestVisible = $false; $hint.VerticalAlignment = 'Center'; $hint.Margin = Th 34 0 0 0
    $hint.Visibility = $(if ($sb.Text) { 'Collapsed' } else { 'Visible' })
    $script:DebloatHint = $hint
    [void]$sw.Children.Add($sb); [void]$sw.Children.Add($gl); [void]$sw.Children.Add($hint)
    [void]$panel.Children.Add($sw)

    # Action bar: selection count + Recommended / Clear + Remove selected
    $bar = New-Columns 'Auto', 'Auto', 'Auto', 'Star', 'Auto'
    $bar.Margin = Th 2 0 2 12
    $script:DebloatSelText = New-Text '0 selected' 13 '#A1A1AA'
    $script:DebloatSelText.VerticalAlignment = 'Center'; $script:DebloatSelText.Margin = Th 0 0 16 0
    [void]$bar.Children.Add($script:DebloatSelText)
    $recBtn = New-Object Windows.Controls.Button
    $recBtn.Style = $window.FindResource('GhostBtn'); $recBtn.Content = 'Recommended'; $recBtn.Height = 32; $recBtn.Margin = Th 0 0 8 0
    $recBtn.Add_Click({ foreach ($c in $script:DebloatChecks) { $c.IsChecked = [bool]$c.Tag.Rec } })
    [Windows.Controls.Grid]::SetColumn($recBtn, 1); [void]$bar.Children.Add($recBtn)
    $clrBtn = New-Object Windows.Controls.Button
    $clrBtn.Style = $window.FindResource('GhostBtn'); $clrBtn.Content = 'Clear'; $clrBtn.Height = 32
    $clrBtn.Add_Click({ foreach ($c in $script:DebloatChecks) { $c.IsChecked = $false } })
    [Windows.Controls.Grid]::SetColumn($clrBtn, 2); [void]$bar.Children.Add($clrBtn)
    $script:DebloatRemoveBtn = New-Object Windows.Controls.Button
    $script:DebloatRemoveBtn.Style = $window.FindResource('AccentBtn'); $script:DebloatRemoveBtn.Content = 'Remove selected'; $script:DebloatRemoveBtn.Height = 38; $script:DebloatRemoveBtn.MinWidth = 170
    $script:DebloatRemoveBtn.Add_Click({ Start-RemoveSelected })
    [Windows.Controls.Grid]::SetColumn($script:DebloatRemoveBtn, 4); [void]$bar.Children.Add($script:DebloatRemoveBtn)
    [void]$panel.Children.Add($bar)

    $tip = New-Text 'Tick the apps to remove, then Remove selected. The bloatware we recommend is already ticked.' 12.5 '#84848D' -Wrap
    $tip.Margin = Th 2 0 0 12
    [void]$panel.Children.Add($tip)

    # The apps, one tickable row each
    $script:DebloatRows = New-Object System.Collections.ArrayList
    $listCard = New-Card; $listCard.Padding = Th 6 4 6 4
    $ls = New-Object Windows.Controls.StackPanel
    $f = $true
    foreach ($a in $apps) {
        $holder = New-Object Windows.Controls.StackPanel
        if (-not $f) { Add-Separator $holder }
        $f = $false
        [void]$holder.Children.Add((New-DebloatRow $a))
        [void]$ls.Children.Add($holder)
        [void]$script:DebloatRows.Add(@{ El = $holder; Name = $a.Name.ToLower(); Pub = "$($a.Publisher)".ToLower() })
    }
    $listCard.Child = $ls
    [void]$panel.Children.Add($listCard)

    $sb.Add_TextChanged({ param($s, $e) $script:DebloatFilter = $s.Text; Update-DebloatFilter })
    Update-DebloatFilter
    Update-DebloatSelection
    $panel
}

# Shows or hides apps to match the search box; a plain function so $script: stays the real scope.
function Update-DebloatFilter {
    if (-not $script:DebloatRows) { return }
    $q = ([string]$script:DebloatFilter).Trim().ToLower()
    if ($script:DebloatHint) { $script:DebloatHint.Visibility = $(if ($q) { 'Collapsed' } else { 'Visible' }) }
    foreach ($r in $script:DebloatRows) { $r.El.Visibility = $(if (-not $q -or $r.Name.Contains($q) -or $r.Pub.Contains($q)) { 'Visible' } else { 'Collapsed' }) }
}

# Added straight to the page (not into a sub-panel), because the switch cards are
# shared with search and can only have one parent.
function Add-DiscordContent {
    if (-not (Test-DiscordInstalled)) {
        [void]$ContentPanel.Children.Add((New-CheckCard 'info' 'Discord isn''t installed' 'You can install it from the Install page.'))
        return
    }
    [void]$ContentPanel.Children.Add((New-SectionTitle 'Privacy'))
    [void]$ContentPanel.Children.Add((New-CheckCard 'ok' 'Nothing about you is sent' 'RGF21 does not send your PC specs, IP, location or Discord account anywhere. Connecting Discord is only used to unlock the app on this PC.'))

    [void]$ContentPanel.Children.Add((New-SectionTitle 'Switches'))
    foreach ($t in @($Tweaks | Where-Object Cat -eq 'Discord')) { Add-Detached $ContentPanel $script:Ui[$t.Id].Card }

    [void]$ContentPanel.Children.Add((New-SectionTitle 'Clean up'))
    [void]$ContentPanel.Children.Add((New-ActionCard 0xE74D 'Clean up Discord' 'Deletes Discord''s cache, logs, crash reports and old versions left behind by updates. Your messages, servers, settings and login stay. If Discord is open, it closes and reopens (you''ll drop out of any voice call).' 'Clean' {
        Show-Dialog 'Clean up Discord?' 'Discord''s cache, logs, crash reports and old versions get deleted. Your messages, settings and login stay. If Discord is open it closes and reopens, so you''ll drop out of any voice call.' 'Clean' 'Cancel' {
            Write-UiLog 'Cleaning up Discord...'
            Start-Work 'action' @{} $false 'discord-clean'
        }
    }))

    [void]$ContentPanel.Children.Add((New-SectionTitle 'Change these inside Discord'))
    [void]$ContentPanel.Children.Add((New-ActionCard 0xE7FC 'Turn off the in-game overlay' 'User Settings > Game Overlay > turn off "Enable in-game overlay". The overlay hooks into every game you start and can cost FPS or upset anti-cheat. Discord keeps this setting in your account, so it can only be changed in Discord.' '' $null))
    [void]$ContentPanel.Children.Add((New-ActionCard 0xE720 'Noise suppression only if you need it' 'User Settings > Voice & Video > Noise suppression. Krisp uses CPU the whole time you''re in a call; set it to None if your mic is clean.' '' $null))
    [void]$ContentPanel.Children.Add((New-ActionCard 0xE7B5 'Starting with Windows' 'Whether Discord opens when you sign in is on the Startup apps page.' 'Open' {
        Open-Page 'Startup'
    }))
}

# --- NVIDIA page ---
function New-NvidiaHero($nv) {
    $card = New-Card
    $card.Padding = Th 20 18 20 18
    $g = New-Columns 'Auto', 'Star', 'Auto'
    $badge = New-IconBadge 0xE7F4 '#76B900' '#172310' 46
    $badge.Margin = Th 0 0 18 0
    [void]$g.Children.Add($badge)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Text $nv.Gpu 17 '#FFFFFF' -Bold))
    $line = "Driver $($nv.Driver)"
    if ($nv.DriverDate) { $line += ', released ' + $nv.DriverDate.ToString('d MMM yyyy') }
    $d = New-Text $line 13 '#93939C'
    $d.Margin = Th 0 3 0 0
    [void]$sp.Children.Add($d)
    $what = ''
    if ($nv.Parts) {
        $parts = @($nv.Parts | Sort-Object { $_ -notmatch 'Graphics Driver' }, { $_ })   # the driver first
        $what = 'Installed: ' + (@($parts | Select-Object -First 3) -join ', ')
        if ($parts.Count -gt 3) { $what += " and $($parts.Count - 3) more NVIDIA parts" }
        $what += '.'
    }
    if (-not $nv.Panel) { $what += ' No NVIDIA Control Panel, and you don''t need one: this page writes the settings into the driver directly.' }
    $w = New-Text $what.Trim() 12.5 '#77777F' -Wrap
    $w.Margin = Th 0 6 0 0
    [void]$sp.Children.Add($w)
    [void]$g.Children.Add($sp)
    if ($nv.Extras) { $pill = New-Pill ('{0} extra(s) installed' -f $nv.Extras.Count) '#2E240F' '#FBBF24' }
    else { $pill = New-Pill 'Lean driver' '#12291C' '#4ADE80' }
    $pill.Margin = Th 16 0 0 0
    [Windows.Controls.Grid]::SetColumn($pill, 2)
    [void]$g.Children.Add($pill)
    $card.Child = $g
    $card
}

# Like Discord, the switch cards go straight onto the page.
function Add-NvidiaContent {
    $nv = $script:Nvidia
    $mine = @($Tweaks | Where-Object Cat -eq 'NVIDIA')
    if ($nv) {
        [void]$ContentPanel.Children.Add((New-NvidiaHero $nv))
        $tiles = New-Object Windows.Controls.Primitives.UniformGrid
        $tiles.Columns = 4
        $tiles.Margin = Th 0 0 -10 0
        foreach ($sec in @(@('Profile', 'low-latency profile'), @('Advanced', 'advanced settings'), @('Debloat', 'debloat switches'))) {
            $list = @($mine | Where-Object { $_.Section -eq $sec[0] -and $null -ne $script:State[$_.Id] })
            $on = @($list | Where-Object { $script:State[$_.Id] }).Count
            $color = '#FF8D96'
            if ($list.Count -and $on -eq $list.Count) { $color = '#4ADE80' }
            [void]$tiles.Children.Add((New-NetTile "$on/$($list.Count)" $sec[1] $color))
        }
        $bgColor = '#4ADE80'
        if ($nv.BackgroundMB -ge 200) { $bgColor = '#FBBF24' }
        [void]$tiles.Children.Add((New-NetTile ('{0:N0} MB' -f $nv.BackgroundMB) 'NVIDIA in the background' $bgColor))
        [void]$ContentPanel.Children.Add($tiles)
        if (-not $nv.ProfileOk) {
            [void]$ContentPanel.Children.Add((New-CheckCard 'warn' 'Couldn''t read the NVIDIA driver settings' 'The low-latency switches need them. Reinstalling the NVIDIA driver usually fixes this.'))
        }
    }

    [void]$ContentPanel.Children.Add((New-SectionTitle 'Low-latency profile'))
    $intro = New-Text 'Saved straight into the NVIDIA driver, in the same place the NVIDIA Control Panel''s "Manage 3D settings" uses. A game picks up a change the next time it starts.' 12.5 '#77777F' -Wrap
    $intro.Margin = Th 2 -4 0 10
    [void]$ContentPanel.Children.Add($intro)
    foreach ($t in @($mine | Where-Object Section -eq 'Profile')) { Add-Detached $ContentPanel $script:Ui[$t.Id].Card }

    [void]$ContentPanel.Children.Add((New-SectionTitle 'Advanced'))
    $adv = New-Text 'Going further. Each one has a trade-off written on its card, so Recommended leaves them alone. Details shows what the driver holds right now.' 12.5 '#77777F' -Wrap
    $adv.Margin = Th 2 -4 0 10
    [void]$ContentPanel.Children.Add($adv)
    foreach ($t in @($mine | Where-Object Section -eq 'Advanced')) { Add-Detached $ContentPanel $script:Ui[$t.Id].Card }

    [void]$ContentPanel.Children.Add((New-SectionTitle 'Driver debloat'))
    foreach ($t in @($mine | Where-Object Section -eq 'Debloat')) { Add-Detached $ContentPanel $script:Ui[$t.Id].Card }
    if ($nv -and $nv.AppExe) {
        [void]$ContentPanel.Children.Add((New-ActionCard 0xE7F4 'If you keep the NVIDIA App' 'Turn off its overlay: Settings > Features > NVIDIA Overlay. The overlay and Instant Replay hook into every game you start. Its Graphics page also has Low Latency Mode with an Ultra option, which this driver doesn''t let other apps set; games with Reflex, like Fortnite, ignore it either way.' 'Open app' {
            Start-Process explorer.exe -ArgumentList "`"$($script:Nvidia.AppExe)`""
        }))
    }
    if ($nv -and $nv.Extras) {
        [void]$ContentPanel.Children.Add((New-ActionCard 0xE7BA 'Extras installed with your driver' (($nv.Extras -join ', ') + '. Games run without them, apart from PhysX in a few older games. Uninstall them in Settings > Apps, or at the next driver update choose Custom install, tick only Graphics Driver and tick "Perform a clean installation".') 'Open Apps' {
            Start-Process 'ms-settings:appsfeatures'
        }))
    }

    [void]$ContentPanel.Children.Add((New-SectionTitle 'Clean up'))
    $size = ''
    if ($nv) { $size = ' Right now it''s {0:N0} MB.' -f $nv.ShaderMB }
    [void]$ContentPanel.Children.Add((New-ActionCard 0xE74D 'Clear the shader cache' ("NVIDIA's store of compiled game shaders.$size Clear it after a driver update if a game stutters or crashes; the first match afterwards can stutter a little while it rebuilds.") 'Clear' {
        Show-Dialog 'Clear the NVIDIA shader cache?' 'Close your games first. They rebuild the cache as you play, so the first match afterwards can stutter a little.' 'Clear' 'Cancel' {
            Write-UiLog 'Clearing the NVIDIA shader cache...'
            Start-Work 'action' @{} $false 'nv-shader-cache'
        }
    }))
    if ($nv -and $nv.LeftoverMB -ge 1) {
        [void]$ContentPanel.Children.Add((New-ActionCard 0xE8B7 'Remove driver installer leftovers' ('The unpacked driver installer in {0}\NVIDIA and old driver downloads: {1:N0} MB that are never used again.' -f $env:SystemDrive, $nv.LeftoverMB) 'Remove' {
            Write-UiLog 'Removing NVIDIA leftovers...'
            Start-Work 'action' @{} $false 'nv-leftovers'
        }))
    }
    if ($nv -and $nv.Backup) {
        [void]$ContentPanel.Children.Add((New-ActionCard 0xE777 'Restore your NVIDIA settings backup' ('Saved on {0:d MMM yyyy, HH:mm}, just before RGF21 first changed a driver setting. Restoring puts every NVIDIA setting back exactly as it was then, game profiles included.' -f $nv.Backup) 'Restore' {
            Show-Dialog 'Restore your NVIDIA settings?' 'Every NVIDIA driver setting goes back to how it was before RGF21 first changed one. Anything changed since, here or in the NVIDIA Control Panel, is undone. Games pick it up the next time they start.' 'Restore' 'Cancel' {
                Write-UiLog 'Restoring your NVIDIA settings backup...'
                Start-Work 'action' @{} $false 'nv-restore'
            }
        }))
    }

    [void]$ContentPanel.Children.Add((New-SectionTitle 'In your games'))
    $reflex = $null
    if ($script:Report) { $reflex = @($script:Report.Checks | Where-Object { $_.Title -eq 'Fortnite: NVIDIA Reflex' }) | Select-Object -First 1 }
    if ($reflex) { [void]$ContentPanel.Children.Add((New-CheckCard $reflex.Status $reflex.Title $reflex.Detail)) }
    [void]$ContentPanel.Children.Add((New-ActionCard 0xE7FC 'NVIDIA Reflex in every game that has it' 'Set it to On + Boost in the game''s video settings. Reflex cuts input delay more than any driver setting, and in those games it takes over from Low latency mode above.' '' $null))
}

# The value in a picker you can type in: the item picked, or the number typed.
# $null when what's typed isn't a number in range.
function Read-ValueCombo($Combo, $Def) {
    $item = $Combo.SelectedItem
    if ($item -and [string]$item.Content -eq $Combo.Text) { return [string]$item.Tag }
    $text = $Combo.Text.Trim()
    if ($text -match '^unlimited') { $text = '0' }
    $m = [regex]::Match($text, '\d+([.,]\d+)?')
    if (-not $m.Success) { return $null }
    $v = [double]::Parse($m.Value.Replace(',', '.'), [Globalization.CultureInfo]::InvariantCulture)
    $known = @($script:FnValues[$Def.Id].Choices | Where-Object { Test-IniValue $_[1] $v }).Count -gt 0
    if (-not $known -and ($v -lt $Def.Free[0] -or $v -gt $Def.Free[1])) { return $null }
    ConvertTo-FnShort $v
}

function Update-ValueCard([string]$Id) {
    $u = $script:ValueUi[$Id]
    if ($u.Invalid) {
        $u.Card.BorderBrush = Brush '#F87171'
        $u.Pending.Child.Text = 'Type a number from {0} to {1}' -f $u.Def.Free[0], $u.Def.Free[1]
        $u.Pending.Visibility = 'Visible'
    } elseif ($script:FnChosen.ContainsKey($Id)) {
        $u.Card.BorderBrush = Brush '#E0192B'
        $u.Pending.Child.Text = 'Will change to ' + (Get-ValueText $Id $script:FnChosen[$Id])
        $u.Pending.Visibility = 'Visible'
    } else {
        $u.Card.BorderBrush = Brush '#24242A'
        $u.Pending.Visibility = 'Collapsed'
    }
}

# A picker changed: $Picked is the item chosen from the list, or $null to read what was typed.
function Update-ValueChoice([string]$Id, $Picked = $null) {
    $u = $script:ValueUi[$Id]
    if (-not $u) { return }
    if ($Picked) { $v = [string]$Picked.Tag } else { $v = Read-ValueCombo $u.Combo $u.Def }
    $u.Invalid = $null -eq $v
    if ($u.Invalid -or (Test-IniValue $script:FnValues[$Id].Value $v)) { $script:FnChosen.Remove($Id) } else { $script:FnChosen[$Id] = $v }
    Update-ValueCard $Id
    Update-Pending
}

# A Fortnite setting with a picker instead of a switch. Built fresh each time the page shows;
# what you picked lives in $script:FnChosen until it's applied.
function New-ValueCard($Def) {
    $st = $script:FnValues[$Def.Id]
    $card = New-Card
    $g = New-Columns 'Star', 'Auto'
    $text = New-Object Windows.Controls.StackPanel
    $text.VerticalAlignment = 'Center'
    $head = New-Object Windows.Controls.WrapPanel
    $title = New-Text $Def.Name 14.5 '#F4F4F5' -Bold
    $title.VerticalAlignment = 'Center'
    [void]$head.Children.Add($title)
    $pending = New-Pill '' '#3A141A' '#FFA1A8'
    $pending.Visibility = 'Collapsed'
    [void]$head.Children.Add($pending)
    [void]$text.Children.Add($head)
    $desc = New-Text $Def.Desc 13 '#93939C' -Wrap
    $desc.Margin = Th 0 5 0 0
    [void]$text.Children.Add($desc)
    [void]$g.Children.Add($text)

    $combo = New-Object Windows.Controls.ComboBox
    $combo.Style = $window.FindResource('Combo')
    $combo.Width = 200; $combo.VerticalAlignment = 'Center'; $combo.Margin = Th 18 0 0 0
    $combo.IsEditable = [bool]$Def.Free
    $combo.Tag = $Def.Id
    if ($Def.Free) { $combo.ToolTip = 'Pick one, or type a number from {0} to {1}' -f $Def.Free[0], $Def.Free[1] }
    foreach ($c in $st.Choices) {
        $item = New-Object Windows.Controls.ComboBoxItem
        $item.Content = $c[0]; $item.Tag = $c[1]
        [void]$combo.Items.Add($item)
    }
    $want = $st.Value
    if ($script:FnChosen.ContainsKey($Def.Id)) { $want = $script:FnChosen[$Def.Id] }
    $match = @($combo.Items | Where-Object { Test-IniValue $_.Tag $want }) | Select-Object -First 1
    if ($match) { $combo.SelectedItem = $match } elseif ($Def.Free -and $want) { $combo.Text = $want }
    [Windows.Controls.Grid]::SetColumn($combo, 1)
    [void]$g.Children.Add($combo)
    $card.Child = $g

    $script:ValueUi[$Def.Id] = @{ Card = $card; Combo = $combo; Pending = $pending; Def = $Def; Invalid = $false }
    $combo.Add_SelectionChanged({ param($s, $e) if ($e.AddedItems.Count) { Update-ValueChoice $s.Tag $e.AddedItems[0] } })
    if ($Def.Free) {
        $combo.Add_LostKeyboardFocus({ param($s, $e) if (-not $s.IsKeyboardFocusWithin) { Update-ValueChoice $s.Tag } })
        $combo.Add_KeyUp({ param($s, $e) if ($e.Key -eq 'Return') { Update-ValueChoice $s.Tag } })
    }
    Update-ValueCard $Def.Id
    $card
}

# Optimize, and Recommended on the Fortnite page: the competitive switches and values.
# Returns how many it picked.
function Select-FortniteRecommended {
    $count = 0
    foreach ($t in @($Tweaks | Where-Object Cat -eq 'Fortnite')) {
        if ($null -eq $script:State[$t.Id] -or -not $script:Rec[$t.Id]) { continue }
        if (-not [bool]$script:Ui[$t.Id].Check.IsChecked) { $script:Ui[$t.Id].Check.IsChecked = $true; $count++ }
        Update-Card $t.Id
    }
    foreach ($id in @($script:FnValues.Keys)) {
        $st = $script:FnValues[$id]
        if (-not $st.Rec -or (Test-IniValue $st.Value $st.Rec)) { continue }
        if (-not ($script:FnChosen.ContainsKey($id) -and (Test-IniValue $script:FnChosen[$id] $st.Rec))) { $script:FnChosen[$id] = $st.Rec; $count++ }
    }
    if ($script:Page -eq 'Fortnite' -and -not $script:SearchActive) { Show-Page 'Fortnite' }
    Update-Pending
    $count
}

function New-FortniteHero($fn) {
    $card = New-Card
    $card.Padding = Th 20 18 20 18
    $g = New-Columns 'Auto', 'Star', 'Auto'
    $badge = New-IconBadge 0xE768 '#7DD3FC' '#0F2236' 46
    $badge.Margin = Th 0 0 18 0
    [void]$g.Children.Add($badge)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Text 'GameUserSettings.ini' 17 '#FFFFFF' -Bold))
    $line = 'Last changed ' + $fn.Saved.ToString('d MMM yyyy, HH:mm')
    if ($fn.Locked) { $line += '  -  locked (read-only)' }
    $d = New-Text $line 13 '#93939C'
    $d.Margin = Th 0 3 0 0
    [void]$sp.Children.Add($d)
    $p = New-Text $fortniteIni 11.5 '#77777F'
    $p.FontFamily = $monoFont; $p.TextTrimming = 'CharacterEllipsis'; $p.Margin = Th 0 6 0 0
    [void]$sp.Children.Add($p)
    [void]$g.Children.Add($sp)
    $buttons = New-Object Windows.Controls.StackPanel
    $buttons.Orientation = 'Horizontal'; $buttons.VerticalAlignment = 'Center'; $buttons.Margin = Th 16 0 0 0
    [Windows.Controls.Grid]::SetColumn($buttons, 2)
    foreach ($b in @(@('Open file', { Start-Process notepad.exe -ArgumentList "`"$fortniteIni`"" }),
                     @('Open folder', { Start-Process explorer.exe -ArgumentList "/select,`"$fortniteIni`"" }))) {
        $btn = New-Object Windows.Controls.Button
        $btn.Style = $window.FindResource('Btn'); $btn.Content = $b[0]; $btn.MinWidth = 96; $btn.Margin = Th 8 0 0 0
        $btn.Add_Click($b[1])
        [void]$buttons.Children.Add($btn)
    }
    [void]$g.Children.Add($buttons)
    $card.Child = $g
    $card
}

# Like Discord and NVIDIA, the switch cards go straight onto the page.
function Add-FortniteContent {
    $fn = $script:Fortnite
    $mine = @($Tweaks | Where-Object Cat -eq 'Fortnite')
    if ($fn) {
        [void]$ContentPanel.Children.Add((New-FortniteHero $fn))
        if ($fn.Running) {
            [void]$ContentPanel.Children.Add((New-CheckCard 'warn' 'Fortnite is open' 'Close Fortnite before you apply: it rewrites this file when it closes and would undo your changes. The switches show what the file holds right now.'))
        }
        $tiles = New-Object Windows.Controls.Primitives.UniformGrid
        $tiles.Columns = 4
        $tiles.Margin = Th 0 0 -10 0
        $good = '#4ADE80'; $plain = '#ECECEF'
        $c = $plain; if ($fn.Mode -eq 'Performance') { $c = $good }
        [void]$tiles.Children.Add((New-NetTile $fn.Mode 'rendering mode' $c))
        $label = 'FPS limit'
        if ($fn.MaxHz) { $label = "FPS limit (monitor: $($fn.MaxHz) Hz)" }
        [void]$tiles.Children.Add((New-NetTile $fn.Fps $label $plain))
        $c = $plain; if ($fn.Window -eq 'Fullscreen') { $c = $good }
        $v = $fn.Window; if (-not $v) { $v = 'Default' }
        [void]$tiles.Children.Add((New-NetTile $v 'window mode' $c))
        $c = $plain; if ($fn.Reflex -eq 'On + Boost') { $c = $good }
        $v = $fn.Reflex; if (-not $v) { $v = 'Default' }
        [void]$tiles.Children.Add((New-NetTile $v 'NVIDIA Reflex' $c))
        [void]$ContentPanel.Children.Add($tiles)

        # Competitive picks: the recommended switches plus the values that have one.
        $recTotal = 0; $recOn = 0
        foreach ($t in $mine) { if ($null -ne $script:State[$t.Id] -and $script:Rec[$t.Id]) { $recTotal++; if ($script:State[$t.Id]) { $recOn++ } } }
        foreach ($st in $script:FnValues.Values) { if ($st.Rec) { $recTotal++; if (Test-IniValue $st.Value $st.Rec) { $recOn++ } } }
        $desc = "$recOn of $recTotal competitive settings are set. Optimize picks the rest and asks before applying; a copy of your settings file is saved first."
        if ($fn.Running) { $desc = 'Close Fortnite first: it rewrites this file when it closes and would undo the changes.' }
        elseif ($recTotal -and $recOn -eq $recTotal) { $desc = "All $recTotal competitive settings are set: your Fortnite is optimized. Everything else below is up to you." }
        $top = New-BannerCard 'Optimize Fortnite' $desc 'Optimize' {
            [void](Select-FortniteRecommended)
            if ((Get-PendingChanges).Count + (Get-PendingValues).Count) { Invoke-Apply }
        } ((-not $fn.Running) -and $recOn -lt $recTotal)
        $top.Margin = Th 0 6 0 8
        [void]$ContentPanel.Children.Add($top)
    }

    # Each section: its value pickers (by Group), then its switches (by Section).
    foreach ($sec in @(@('Display', 'Display'), @('Graphics', 'Graphics'), @('Competitive', 'Gameplay'), @('Extra', 'Extras'))) {
        [void]$ContentPanel.Children.Add((New-SectionTitle $sec[1]))
        if ($sec[0] -eq 'Display') {
            $intro = New-Text 'Pick a value, then apply. Where there''s a text box you can also type your own number. Fortnite reads this file when it starts; for switches, off puts Fortnite''s usual value back.' 12.5 '#77777F' -Wrap
            $intro.Margin = Th 2 -4 0 10
            [void]$ContentPanel.Children.Add($intro)
            if (-not $script:FnValues.Count) { [void]$ContentPanel.Children.Add((New-Text 'Reading your settings...' 13 '#77777F')) }
        }
        foreach ($d in @($FnValueDefs | Where-Object Group -eq $sec[0])) {
            if ($script:FnValues.ContainsKey($d.Id)) { [void]$ContentPanel.Children.Add((New-ValueCard $d)) }
        }
        foreach ($t in @($mine | Where-Object Section -eq $sec[0])) { Add-Detached $ContentPanel $script:Ui[$t.Id].Card }
    }

    if ($fn -and $fn.Backup) {
        [void]$ContentPanel.Children.Add((New-SectionTitle 'Backup'))
        [void]$ContentPanel.Children.Add((New-ActionCard 0xE777 'Restore your original Fortnite settings' ('A copy of GameUserSettings.ini saved on {0:d MMM yyyy, HH:mm}, just before RGF21 first changed it. Restoring puts the whole file back as it was then.' -f $fn.Backup) 'Restore' {
            Show-Dialog 'Restore your Fortnite settings?' 'GameUserSettings.ini goes back to the copy saved before RGF21 first changed it. Anything changed since, here or in Fortnite, is undone. Fortnite must be closed.' 'Restore' 'Cancel' {
                Write-UiLog 'Restoring your Fortnite settings...'
                Start-Work 'action' @{} $false 'fn-restore'
            }
        }))
    }
}

# --- Game Profiles page (app 4.3.5+): the supported games installed on this PC ---------------------
function New-GameHeader([string]$Name, [int]$Glyph, [string]$Fg, [string]$Bg, [string]$Line) {
    $card = New-Card
    $card.Padding = Th 18 14 18 14
    $card.Margin = Th 0 4 0 8
    $g = New-Columns 'Auto', 'Star'
    $badge = New-IconBadge $Glyph $Fg $Bg 40
    $badge.Margin = Th 0 0 16 0
    [void]$g.Children.Add($badge)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Text $Name 18 '#FFFFFF' -Bold))
    $d = New-Text $Line 12.5 '#93939C' -Wrap
    $d.Margin = Th 0 3 0 0
    $d.TextTrimming = 'CharacterEllipsis'
    [void]$sp.Children.Add($d)
    [void]$g.Children.Add($sp)
    $card.Child = $g
    $card
}

function Add-GameProfilesContent {
    $games = @()
    try { $games = @(Get-InstalledGames) } catch { Write-UiLog "Game detection failed: $($_.Exception.Message)" }
    $intro = New-Text 'The supported games installed on this PC. Pick one to see its profile, apply it in one click, then press Play. Close the game first; your current settings are saved before the first change, so you can undo.' 12.5 '#77777F' -Wrap
    $intro.Margin = Th 2 0 0 10
    [void]$ContentPanel.Children.Add($intro)

    if (-not $games.Count) {
        $names = (@(Get-GameCatalog) | ForEach-Object { '{0} ({1})' -f $_.Name, $(if ($_.StoreList) { $_.StoreList } elseif ($_.Store -eq 'epic') { 'Epic Games' } else { 'Steam' }) }) -join ', '
        [void]$ContentPanel.Children.Add((New-CheckCard 'info' 'No supported games found' ("Supported right now: $names. Install one, then open this page again.")))
        return
    }
    if (-not $script:GameSel -or -not ($games | Where-Object { $_.Id -eq $script:GameSel })) { $script:GameSel = $games[0].Id }
    $g = @($games | Where-Object { $_.Id -eq $script:GameSel })[0]

    # Game picker: one button per installed game.
    $pick = New-Object Windows.Controls.WrapPanel
    $pick.Margin = Th 0 0 0 8
    foreach ($x in $games) {
        $btn = New-Object Windows.Controls.Button
        $btn.Style = $window.FindResource($(if ($x.Id -eq $g.Id) { 'AccentBtn' } else { 'Btn' }))
        $btn.Content = $x.Name; $btn.Tag = $x.Id; $btn.Height = 36; $btn.MinWidth = 110; $btn.Margin = Th 0 0 8 0
        $btn.Add_Click({ $script:GameSel = [string]$this.Tag; Show-Page 'Fortnite' })
        [void]$pick.Children.Add($btn)
    }
    [void]$ContentPanel.Children.Add($pick)

    $store = 'Steam'; if ($g.Store -eq 'epic') { $store = 'Epic Games' }
    if ($g.Source -and $g.Source -notin @('Steam', 'Epic Games')) { $store = 'its launcher' }
    [void]$ContentPanel.Children.Add((New-GameHeader $g.Name $g.Glyph '#FCA5A5' '#2A1216' ("Found via $($g.Source)" + $(if ($g.Path) { '  -  ' + $g.Path } else { '' }))))
    $running = [bool]$g.Running
    if ($g.Id -eq 'fortnite') { try { if (Test-FortniteRunning) { $running = $true } } catch { } }
    if ($running) {
        [void]$ContentPanel.Children.Add((New-CheckCard 'warn' "$($g.Name) is open" "Close $($g.Name) before you apply: the profile can't change a running game."))
    }
    $ready = -not $running
    if ($g.Profile -eq 'fortnite-ini' -and -not $HasFortnite) { $ready = $false }
    if ($g.Profile -eq 'config' -and -not $g.HasCfg) { $ready = $false }
    if ($g.Profile -eq 'windows' -and -not $g.Exe) { $ready = $false; $g.Desc = "Found $($g.Name) via $($g.Source), but not its game folder yet, so only Play is available. If Steam is still installing or updating it, open this page again when it's done." }
    $desc = $g.Desc
    if ($g.Profile -eq 'fortnite-ini' -and -not $HasFortnite) { $desc = 'Start Fortnite once so it creates its settings file, then come back here.' }
    if ($g.Profile -eq 'config' -and -not $g.HasCfg) { $desc = "Start $($g.Name) once so it creates its settings file, close it, then come back here." }
    $b = New-BannerCard ("{0}: {1}" -f $g.Name, $g.ProfileName) $desc 'Apply profile' {
        $sel = @(Get-InstalledGames | Where-Object { $_.Id -eq $script:GameSel })[0]
        if (-not $sel) { return }
        Show-Dialog ("Apply the {0} profile?" -f $sel.Name) ("{0} Your current settings are saved first, so you can undo. {1} must be closed." -f $sel.Desc, $sel.Name) 'Apply' 'Cancel' {
            Write-UiLog 'Applying the game profile...'
            Start-Work 'action' @{} $false ('gp-apply:' + $script:GameSel)
        }
    } $ready
    $b.Margin = Th 0 6 0 8
    [void]$ContentPanel.Children.Add($b)

    [void]$ContentPanel.Children.Add((New-ActionCard 0xE768 ("Play {0}" -f $g.Name) ("Opens {0} and starts the game." -f $store) 'Play' {
        $sel = @(Get-InstalledGames | Where-Object { $_.Id -eq $script:GameSel })[0]
        if ($sel) { try { Start-Process $sel.Play } catch { Write-UiLog "Couldn't start the game: $($_.Exception.Message)" } }
    }))
    if ($g.Note) {
        $note = New-Text $g.Note 12 '#77777F' -Wrap
        $note.Margin = Th 2 4 0 10
        [void]$ContentPanel.Children.Add($note)
    }
    if ($g.HasUndo) {
        $undoText = 'Puts the Windows settings this profile changed for the game back to how they were before.'
        if ($g.Profile -eq 'config') { $undoText = 'Puts back the copy of the game''s settings file saved before the first change (read-only flag included).' }
        [void]$ContentPanel.Children.Add((New-ActionCard 0xE777 ("Undo the {0} profile" -f $g.Name) $undoText 'Undo' {
            Write-UiLog 'Undoing the game profile...'
            Start-Work 'action' @{} $false ('gp-restore:' + $script:GameSel)
        }))
    }
    if ($g.Id -eq 'fortnite' -and $HasFortnite) {
        [void]$ContentPanel.Children.Add((New-SectionTitle 'All Fortnite settings'))
        Add-FortniteContent
    }
}

function New-AmdHero($amd) {
    $card = New-Card
    $card.Padding = Th 22 20 22 20
    $card.Background = New-GradientBrush '#2A0E11' '#121215'
    $card.BorderBrush = Brush '#5C1B24'
    $g = New-Columns 'Auto', 'Star', 'Auto'
    $badge = New-IconBadge 0xE7F4 '#FFFFFF' '#ED1C24' 48
    $badge.Margin = Th 0 0 18 0
    $glow = New-Object Windows.Media.Effects.DropShadowEffect
    $glow.Color = [Windows.Media.ColorConverter]::ConvertFromString('#ED1C24'); $glow.BlurRadius = 22; $glow.ShadowDepth = 0; $glow.Opacity = 0.6
    $badge.Effect = $glow
    [void]$g.Children.Add($badge)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Text $amd.Gpu 18 '#FFFFFF' -Bold))
    $line = "Driver $($amd.Driver)"
    if ($amd.Software) { $line = "Radeon Software $($amd.Software)  -  $line" }
    if ($amd.DriverDate) { $line += ', released ' + $amd.DriverDate.ToString('d MMM yyyy') }
    $d = New-Text $line 13 '#A1A1AA'
    $d.Margin = Th 0 3 0 0
    [void]$sp.Children.Add($d)
    $note = 'These switches write straight into the Radeon driver, no Radeon Software needed. Most take effect after a restart.'
    $w = New-Text $note 12.5 '#77777F' -Wrap
    $w.Margin = Th 0 6 0 0
    [void]$sp.Children.Add($w)
    [void]$g.Children.Add($sp)
    $right = New-Object Windows.Controls.StackPanel
    $right.VerticalAlignment = 'Center'; $right.Margin = Th 16 0 0 0
    [Windows.Controls.Grid]::SetColumn($right, 2)
    $mb = New-Text ('{0:N0} MB' -f $amd.BackgroundMB) 22 $(if ($amd.BackgroundMB -ge 200) { '#FBBF24' } else { '#4ADE80' }) -Bold
    $mb.HorizontalAlignment = 'Right'
    [void]$right.Children.Add($mb)
    $mbl = New-Text 'AMD in the background' 11.5 '#84848D'
    $mbl.HorizontalAlignment = 'Right'
    [void]$right.Children.Add($mbl)
    [void]$g.Children.Add($right)
    $card.Child = $g
    $card
}

function Add-AmdContent {
    $amd = $script:Amd
    if ($amd) {
        $hero = New-AmdHero $amd
        $hero.Margin = Th 0 0 0 12
        [void]$ContentPanel.Children.Add($hero)
    }
    Add-TweakSections 'AMD' ($Pages | Where-Object { $_.Id -eq 'AMD' })
    if ($amd -and $amd.AppExe) {
        [void]$ContentPanel.Children.Add((New-SectionHeader 0xE946 'In Radeon Software' 'Per-game options the driver keeps inside the app.' 0 0))
        [void]$ContentPanel.Children.Add((New-ActionCard 0xE7F4 'Best Radeon Software settings for competitive games' 'Graphics > Radeon Anti-Lag: On (or Anti-Lag 2 where the game supports it). Radeon Chill, Boost and Image Sharpening: Off. Wait for Vertical Refresh: Always off, unless you use FreeSync with an FPS cap. Turn off the in-game overlay under Settings > Preferences if you don''t use it.' 'Open app' {
            Start-Process -FilePath $script:Amd.AppExe
        }))
    }
}

# First visit: ask which card to tune.
function Show-GpuChooser {
    $script:Page = 'GPU'
    $PageIcon.Text = [string][char]0xE7F4
    $gpuTitle = [string](@($Pages | Where-Object { $_.Id -eq 'GPU' } | Select-Object -First 1).Title)
    $PageTitle.Text = $(if ($gpuTitle) { $gpuTitle } else { 'GPU performance' })
    $PageDesc.Text = 'Driver tweaks for your graphics card: lower latency, steadier clocks and less bloat.'
    $HeaderActions.Children.Clear()
    $ContentPanel.Children.Clear()
    $ask = New-Card
    $ask.Padding = Th 24 20 24 20; $ask.Margin = Th 0 0 0 14
    $ask.Background = New-GradientBrush '#1E0F12' '#121215'
    $ask.BorderBrush = Brush '#3A1419'
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-Text 'Which graphics card do you want to tune?' 19 '#FFFFFF' -Bold))
    $found = @('NVIDIA', 'AMD' | Where-Object { $GpuNames[$_] })
    $hint = 'Pick one to see its tweaks. You can switch at the top of this page any time.'
    if ($found.Count -eq 1) { $hint = "We found $($GpuNames[$found[0]]) in this PC. " + $hint }
    $h = New-Text $hint 13 '#A1A1AA' -Wrap
    $h.Margin = Th 0 6 0 0
    [void]$sp.Children.Add($h)
    $ask.Child = $sp
    [void]$ContentPanel.Children.Add($ask)
    [void]$ContentPanel.Children.Add((New-GpuTiles ''))
    Set-Translated $ContentPanel
    $PageTitle.Text = T $PageTitle.Text; $PageDesc.Text = T $PageDesc.Text
    $ContentScroll.ScrollToTop()
    Start-PageFade
}
