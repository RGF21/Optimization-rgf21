$powerKey    = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power'
$approved    = 'Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved'
$highPerf     = '8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c'
$balanced     = '381b4222-f694-41f0-9685-ff5bb260df2e'
$ultimate     = 'e9a42b02-d5df-448d-aa00-03f14749eb61'
$subProcessor = '54533251-82be-4824-96c1-47b60b740d00'
$subDisk      = '0012ee47-9041-4b5d-9b77-535fba8b1442'
$subSleep     = '238c9fa8-0aad-41ed-83f4-97be242c8f20'
$subDisplay   = '7516b95f-f776-4464-8c53-06167f40cc99'
$displayOff   = '3c0bc021-c8a8-4e07-a973-6b14cbcb2b7e'
$sleepAfter   = '29f6c1db-86da-48c5-9fdb-f2b67b1f44da'

function Get-NicClassKey($Nic) {
    $root = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e972-e325-11ce-bfc1-08002be10318}'
    foreach ($k in Get-ChildItem $root -ErrorAction SilentlyContinue) {
        if ((Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue).NetCfgInstanceId -eq $Nic.InterfaceGuid) {
            return Join-Path $root $k.PSChildName
        }
    }
}

# Listing devices is slow, so it's done once per run.
function Get-PresentDevices {
    if ($null -eq $script:presentDevices) { $script:presentDevices = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue) }
    $script:presentDevices
}

function Get-MsiKey([string]$FriendlyName) {
    $dev = Get-PresentDevices | Where-Object { $_.FriendlyName -eq $FriendlyName -and $_.InstanceId -like 'PCI\*' } |
        Select-Object -First 1
    if (-not $dev) { return }
    $key = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($dev.InstanceId)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
    if (Test-Path $key) { $key }
}

# Device keys of your keyboard and mouse that have the
# "Allow the computer to turn off this device" option.
function Get-InputDeviceKeys {
    $ids = Get-PresentDevices | Where-Object { 'Mouse', 'Keyboard' -contains $_.Class } |
        ForEach-Object { [regex]::Match($_.InstanceId, 'VID_[0-9A-F]{4}&PID_[0-9A-F]{4}').Value } |
        Where-Object { $_ } | Sort-Object -Unique
    foreach ($id in $ids) {
        foreach ($d in Get-PresentDevices | Where-Object InstanceId -like "USB\$id*") {
            $params = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters"
            if ((Test-Path $params) -and ((Get-Item $params).GetValueNames() -contains 'EnhancedPowerManagementEnabled')) { $params }
        }
    }
}

function Get-HardwareFacts {
    if ($script:facts) { return $script:facts }
    $cs = Get-CimInstance Win32_ComputerSystem
    $script:facts = @{
        Bluetooth = @(Get-PresentDevices | Where-Object Class -eq 'Bluetooth').Count -gt 0
        Imaging   = @(Get-PresentDevices | Where-Object { 'Camera', 'Image' -contains $_.Class }).Count -gt 0
        Camera    = @(Get-PresentDevices | Where-Object Class -eq 'Camera').Count -gt 0
        Rdp       = (Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' 'fDenyTSConnections') -eq 0
        Layouts   = @(Get-WinUserLanguageList | ForEach-Object { $_.InputMethodTips }).Count
        IsVm      = [string]$cs.Model -match 'Virtual|VMware|KVM|HVM'
        RamGB     = [math]::Round($cs.TotalPhysicalMemory / 1GB)
    }
    $script:facts
}

function Get-PowerCaps {
    Initialize-Native
    $h = [CaliNative]::Hibernation()
    @{ S4 = $h[0]; HiberFile = $h[1] }
}

# Hibernation can be switched when the firmware supports it, or when it was
# switched off before (then Windows reports it as unsupported).
function Test-HibernationSwitchable { (Get-PowerCaps).S4 -or ((Get-RegValue $powerKey 'HibernateEnabled') -eq 0) }

function Get-PathMtu {
    $ErrorActionPreference = 'Continue'
    $test = { param($Size) [bool](ping.exe 1.1.1.1 -f -l $Size -n 1 -w 1000 | Select-String 'bytes=') }
    if (-not (& $test 1200)) { return $null }
    $lo = 1200; $hi = 1472
    while ($lo -lt $hi) {
        $mid = [int][math]::Ceiling(($lo + $hi) / 2)
        if (& $test $mid) { $lo = $mid } else { $hi = $mid - 1 }
    }
    $lo + 28
}

# Per-game Windows GPU preference (stored per exe under $dxKey, HKCU, no admin needed).
# 2 = high performance (the fast / discrete GPU), 1 = power saving (built-in GPU), 0 = Windows decides.
function Get-GamePreference([string]$Exe) {
    if ([string](Get-RegValue $dxKey $Exe) -match 'GpuPreference=(\d+);') { return [int]$Matches[1] }
    0
}

function Get-GameGpuList {
    $out = New-Object System.Collections.ArrayList
    foreach ($exe in (Get-GameMainExes | Sort-Object -Unique)) {
        [void]$out.Add([pscustomobject]@{ Name = [IO.Path]::GetFileNameWithoutExtension($exe); Exe = $exe; Pref = (Get-GamePreference $exe) })
    }
    @($out)
}

# A laptop / hybrid PC has more than one real graphics chip; per-game GPU choice only matters there.
function Test-HybridGpu {   # hardware: read once (pack, Dec 2026)
    if ($null -eq $script:hybridGpu) { $script:hybridGpu = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.PNPDeviceID -like 'PCI\*' }).Count -ge 2 }
    $script:hybridGpu
}

# Dual-CCD Ryzen X3D (7900X3D, 7950X3D, 9900X3D, 9950X3D, 7945HX3D): only one chiplet has the
# 3D V-Cache. AMD's V-Cache driver parks the other chiplet while a game runs, which needs core
# parking, so AMD recommends the Balanced plan there. Single-CCD X3D chips (8 cores or fewer) are not affected.
function Test-DualCcdX3D {   # hardware: read once (pack, Dec 2026)
    if ($null -eq $script:dualCcdX3D) {
        $cpu = @(Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue)[0]
        $script:dualCcdX3D = [bool]($cpu -and [string]$cpu.Name -match 'X3D' -and [int]$cpu.NumberOfCores -gt 8)
    }
    $script:dualCcdX3D
}

function Find-Plan([string]$Name) {
    foreach ($line in powercfg /list) {
        if ($line -match "($guidPattern)\s+\($([regex]::Escape($Name))\)") { return $Matches[1] }
    }
}

$caliPlanName = 'RGF21 Ultimate Performance'
$caliPlanOldName = 'Cali' + ' Ultimate Performance'   # name before the RGF21 rename (renamed on the next Set)
$caliPlanInfo = 'Maximum performance for gaming, made by RGF21.'

# The plan's GUID. Older versions named it "Cali Ultimate Performance" or just "cali".
function Find-CaliPlan {   # one powercfg /list instead of up to three (pack, Dec 2026)
    $list = @(powercfg /list)
    foreach ($n in $caliPlanName, $caliPlanOldName, 'cali') {
        foreach ($line in $list) { if ($line -match "($guidPattern)\s+\($([regex]::Escape($n))\)") { return $Matches[1] } }
    }
}

function Set-CaliPlan {
    $active  = Get-ActiveScheme
    $cali    = Find-CaliPlan
    $display = Get-PowerIndex $active $subDisplay $displayOff
    $sleep   = Get-PowerIndex $active $subSleep $sleepAfter
    if (-not $cali) {
        $ErrorActionPreference = 'Continue'
        $cali = [regex]::Match(((powercfg -duplicatescheme $ultimate 2>$null) -join ' '), $guidPattern).Value
        if (-not $cali) { $cali = [regex]::Match(((powercfg -duplicatescheme $highPerf 2>$null) -join ' '), $guidPattern).Value }
        $ErrorActionPreference = 'Stop'
        if (-not $cali) { throw 'Windows would not create a new power plan.' }
        Write-Log "     Created the $caliPlanName plan."
    }
    powercfg -changename $cali $caliPlanName $caliPlanInfo | Out-Null
    $settings = @(
        @($subProcessor, '893dee8e-2bef-41e0-89c6-b55d0929964c', 100),  # min processor state
        @($subProcessor, 'bc5038f7-23e0-4960-96da-33abaf5935ec', 100),  # max processor state
        @($subProcessor, '0cc5b647-c1df-4637-891a-dec35c318583', 100),  # cores never parked
        @($subProcessor, 'be337238-0d82-4146-a960-4f3749d470c7', 2),    # boost: aggressive
        @($subProcessor, '36687f9e-e3a5-4dbf-b1dc-15eb381c6863', 0),    # energy preference: performance
        @($subProcessor, '36687f9e-e3a5-4dbf-b1dc-15eb381c6864', 0),    # ...and for P-cores on hybrid CPUs
        @($subProcessor, '0cc5b647-c1df-4637-891a-dec35c318584', 100),  # P-cores never parked either
        @($subPcie, 'ee12f906-d277-404b-b6da-e5fa1a576df5', 0),         # PCIe link power saving off
        @($subUsb, '48e6b7a6-50f5-4782-a5d4-53bb8f07e226', 0),          # USB selective suspend off
        @($subUsb, 'd4e98f31-5ffe-4ce1-be31-1b38b384c009', 0),          # USB 3 link power saving off
        @($subDisk, '6738e2c4-e8a5-4a42-b16a-e040e769756e', 0),         # disks never turn off
        @($subProcessor, '3b04d4fd-1cc7-4f23-ab1c-d1337819c4bb', 0),    # no CPU throttle states (Intel)
        @('19cbb8fa-5279-450e-9fac-8a3d5fedd0c1', '12bbebe6-58d6-4636-95bb-3217ef867c1a', 0)  # Wi-Fi at maximum performance
    )
    foreach ($s in $settings) {
        try { Set-PowerIndex $cali $s[0] $s[1] $s[2] $s[2] } catch { }
    }
    # Keep your screen-off and sleep timers.
    if ($display -and $active -ne $cali) { Set-PowerIndex $cali $subDisplay $displayOff $display.AC $display.DC }
    if ($sleep -and $active -ne $cali)   { Set-PowerIndex $cali $subSleep $sleepAfter $sleep.AC $sleep.DC }
    powercfg /setactive $cali | Out-Null
}

function Remove-CaliPlan {
    $cali = Find-CaliPlan
    if (-not $cali) { return }
    if ((Get-ActiveScheme) -eq $cali) {
        $fallback = $highPerf
        if (-not (powercfg /list | Select-String $highPerf)) { $fallback = $balanced }
        powercfg /setactive $fallback | Out-Null
    }
    powercfg /delete $cali | Out-Null
}

# --- Windows Update ------------------------------------------------------------------------
# Total off: stop and disable the update services, point the policy at no server so Windows can
# never find updates, and disable the Update Orchestrator tasks that would re-check. Reversible.
function Get-WuTasks {
    @(Get-ScheduledTask -ErrorAction SilentlyContinue | Where-Object {
        $_.TaskPath -like '\Microsoft\Windows\WindowsUpdate\*' -or $_.TaskPath -like '\Microsoft\Windows\UpdateOrchestrator\*' })
}

function Test-WuDisabled {
    ([int](Get-RegValue "$pol\WindowsUpdate\AU" 'NoAutoUpdate') -eq 1) -and
    ([int](Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Services\wuauserv' 'Start') -eq 4)
}

function Set-WuDisabled([bool]$On) {
    $wu = "$pol\WindowsUpdate"; $au = "$wu\AU"
    if ($On) {
        try { Stop-Service wuauserv -Force -ErrorAction SilentlyContinue } catch { }
        foreach ($s in 'wuauserv', 'UsoSvc', 'WaaSMedicSvc') { try { Set-ServiceStart $s 'disabled' } catch { } }
        Set-RegValue $au 'NoAutoUpdate' 1 'DWord'
        Set-RegValue $au 'UseWUServer' 1 'DWord'
        Set-RegValue $wu 'WUServer' ' ' 'String'
        Set-RegValue $wu 'WUStatusServer' ' ' 'String'
        Set-RegValue $wu 'DoNotConnectToWindowsUpdateInternetLocations' 1 'DWord'
        foreach ($t in Get-WuTasks) { try { $t | Disable-ScheduledTask -ErrorAction SilentlyContinue | Out-Null } catch { } }
    } else {
        foreach ($s in 'wuauserv', 'UsoSvc', 'WaaSMedicSvc') { try { Set-ServiceStart $s 'demand' } catch { } }
        Set-RegValue $au 'NoAutoUpdate' $null ''
        Set-RegValue $au 'UseWUServer' $null ''
        Set-RegValue $wu 'WUServer' $null ''
        Set-RegValue $wu 'WUStatusServer' $null ''
        Set-RegValue $wu 'DoNotConnectToWindowsUpdateInternetLocations' $null ''
        foreach ($t in Get-WuTasks) { try { $t | Enable-ScheduledTask -ErrorAction SilentlyContinue | Out-Null } catch { } }
        try { Start-Service wuauserv -ErrorAction SilentlyContinue } catch { }
    }
}

# --- Network adapter properties ------------------------------------------------------------
# Optimized (pack, Dec 2026): one PC check used to ask Windows for the network card (Get-NetAdapter +
# Get-NetRoute, in the app's Get-PrimaryNic) about 13 times and for its advanced properties about 8
# times. Both are now read once per job, and read again after anything here changes a property.
# Callers wrap results in @(): a single result comes back unwrapped and has no .Count.
# A missing card is not cached: right after a property change the card restarts and briefly isn't 'Up'.
function Get-PackNic {
    if (-not $script:packNic) { $script:packNic = Get-PrimaryNic }
    $script:packNic
}

function Get-PackNicAdv {
    if ($null -eq $script:packNicAdv) {
        $nic = Get-PackNic
        if (-not $nic) { return @() }   # not cached: the card may come back a moment later
        $script:packNicAdv = @(Get-NetAdapterAdvancedProperty -Name $nic.Name -ErrorAction SilentlyContinue)
    }
    $script:packNicAdv
}

# A property change doesn't change which card is the primary one (name, GUID, PCI path), but it
# restarts the card, so only the property list is read again; the card itself is kept.
function Clear-PackNicCache { $script:packNicAdv = $null }

function Get-NicProps([string[]]$Names) {
    @(Get-PackNicAdv | Where-Object { $Names -contains $_.DisplayName })
}

function Set-NicProps([string[]]$Names, [string[]]$Wanted) {
    try {
        foreach ($p in Get-NicProps $Names) {
            $value = $Wanted | Where-Object { $p.ValidDisplayValues -contains $_ } | Select-Object -First 1
            if ($value -and $p.DisplayValue -ne $value) {
                Set-NetAdapterAdvancedProperty -Name $p.Name -DisplayName $p.DisplayName -DisplayValue $value
            }
        }
    } finally { Clear-PackNicCache }
}

# Same adapter, matched by registry keyword (driver-internal, so it works whatever the driver
# calls the setting and in any Windows language). Used to sweep every power-saving / wake knob.
function Get-NicKwProps([string[]]$Patterns) {
    @(Get-PackNicAdv | Where-Object {
        $k = "$($_.RegistryKeyword)"; [bool](@($Patterns | Where-Object { $k -like $_ })) })
}

function Set-NicKw([string[]]$Patterns, [string]$Value) {
    try {
        foreach ($p in Get-NicKwProps $Patterns) {
            if ("$($p.RegistryValue)" -ne $Value -and $p.ValidRegistryValues -contains $Value) {
                try { Set-NetAdapterAdvancedProperty -Name $p.Name -RegistryKeyword $p.RegistryKeyword -RegistryValue $Value -NoRestart -ErrorAction Stop } catch { }
            }
        }
    } finally { Clear-PackNicCache }
}

function Reset-NicKw([string[]]$Patterns) {
    try {
        foreach ($p in Get-NicKwProps $Patterns) {
            $d = "$($p.RegistryDefaultValue)"
            if ($d -ne '' -and "$($p.RegistryValue)" -ne $d) {
                try { Set-NetAdapterAdvancedProperty -Name $p.Name -RegistryKeyword $p.RegistryKeyword -RegistryValue $d -NoRestart -ErrorAction Stop } catch { }
            }
        }
    } finally { Clear-PackNicCache }
}

# $null when the card has none of these settings, else $true when all are already at $Value.
function Test-NicKw([string[]]$Patterns, [string]$Value) {
    $props = @(Get-NicKwProps $Patterns)
    if (-not $props) { return $null }
    -not @($props | Where-Object { "$($_.RegistryValue)" -ne $Value })
}

# --- Startup apps -----------------------------------------------------------------------------
# Same on/off switches Task Manager uses: a StartupApproved value whose first byte
# is even (on) or odd (off).
function Get-StartupEntries {
    $sources = @(
        @{ Key = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'; Approved = "HKCU:\$approved\Run"; Scope = 'This user' }
        @{ Key = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Run'; Approved = "HKLM:\$approved\Run"; Scope = 'All users' }
        @{ Key = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Run'; Approved = "HKLM:\$approved\Run32"; Scope = 'All users' }
    )
    foreach ($s in $sources) {
        if (-not (Test-Path $s.Key)) { continue }
        $key = Get-Item $s.Key
        foreach ($name in $key.GetValueNames()) {
            # The Windows Security tray icon stays: it's how security warnings reach you.
            if (-not $name -or $name -eq 'SecurityHealth') { continue }
            @{ Name = $name; Command = [string]$key.GetValue($name); Scope = $s.Scope; Approved = $s.Approved; Value = $name }
        }
    }
    $folders = @(
        @{ Dir = [Environment]::GetFolderPath('Startup'); Approved = "HKCU:\$approved\StartupFolder"; Scope = 'This user' }
        @{ Dir = [Environment]::GetFolderPath('CommonStartup'); Approved = "HKLM:\$approved\StartupFolder"; Scope = 'All users' }
    )
    foreach ($f in $folders) {
        if (-not $f.Dir -or -not (Test-Path $f.Dir)) { continue }
        foreach ($file in Get-ChildItem $f.Dir -File -ErrorAction SilentlyContinue | Where-Object Name -ne 'desktop.ini') {
            @{ Name = [IO.Path]::GetFileNameWithoutExtension($file.Name); Command = $file.FullName; Scope = $f.Scope; Approved = $f.Approved; Value = $file.Name }
        }
    }
}

function Test-StartupEnabled($Entry) {
    $v = Get-RegValue $Entry.Approved $Entry.Value
    if ($null -eq $v -or $v.Length -eq 0) { return $true }
    ($v[0] -band 1) -eq 0
}

function Set-StartupEnabled($Entry, [bool]$On) {
    if ($On) { $bytes = [byte[]](2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0) }
    else { $bytes = [byte[]](@(3, 0, 0, 0) + [BitConverter]::GetBytes([DateTime]::Now.ToFileTime())) }
    Set-RegValue $Entry.Approved $Entry.Value $bytes 'Binary'
}

# --- Discord ---------------------------------------------------------------------------------
$discordRoaming  = "$env:APPDATA\discord"
$discordLocal    = "$env:LOCALAPPDATA\Discord"

function Test-DiscordInstalled { (Test-Path $discordSettings) -or (Test-Path "$discordLocal\Update.exe") }

function Get-DiscordSettings {
    if (-not (Test-Path $discordSettings)) { return $null }
    Get-Content $discordSettings -Raw | ConvertFrom-Json
}

# Discord rewrites settings.json when it quits, so it has to be closed before editing.
# Returns $true if it was running.
function Stop-Discord {
    if (-not (Get-Process -Name Discord -ErrorAction SilentlyContinue)) { return $false }
    Get-Process -Name Discord -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
    for ($i = 0; $i -lt 20 -and (Get-Process -Name Discord -ErrorAction SilentlyContinue); $i++) { Start-Sleep -Milliseconds 250 }
    Write-Log '     Closed Discord.'
    $true
}

# Reopens Discord as you, not as admin: Explorer launches its Start Menu shortcut.
function Start-DiscordAsUser {
    $lnk = Get-ChildItem "$env:APPDATA\Microsoft\Windows\Start Menu\Programs" -Recurse -Filter 'Discord.lnk' -ErrorAction SilentlyContinue |
        Sort-Object { $_.FullName.Length } -Descending | Select-Object -First 1
    if (-not $lnk) { Write-Log '     Open Discord again yourself to finish.'; return }
    Start-Process explorer.exe -ArgumentList "`"$($lnk.FullName)`""
    Write-Log '     Reopened Discord.'
}

function Set-DiscordSetting([string]$Name, $Value) {
    if (-not (Test-Path $discordSettings)) { throw 'Discord''s settings file was not found. Open Discord once, then try again.' }
    $wasRunning = Stop-Discord
    $s = Get-Content $discordSettings -Raw | ConvertFrom-Json
    if ($s.PSObject.Properties[$Name]) { $s.$Name = $Value } else { $s | Add-Member -NotePropertyName $Name -NotePropertyValue $Value }
    # No byte-order mark: Discord can't read the file with one.
    [IO.File]::WriteAllText($discordSettings, ($s | ConvertTo-Json -Depth 10), (New-Object Text.UTF8Encoding $false))
    if ($wasRunning) { Start-DiscordAsUser }
}

# Cache, logs, crash reports and old versions left behind by updates. Messages, settings and login stay.
function Clear-DiscordJunk {
    $wasRunning = Stop-Discord
    $total = 0
    foreach ($c in 'Cache', 'Code Cache', 'GPUCache', 'DawnCache', 'DawnGraphiteCache', 'DawnWebGPUCache', 'Crashpad', 'logs') {
        $p = Join-Path $discordRoaming $c
        if (-not (Test-Path -LiteralPath $p)) { continue }
        $size = (Get-ChildItem -LiteralPath $p -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        try { Remove-Item -LiteralPath $p -Recurse -Force -ErrorAction Stop; $total += $size } catch { }
    }
    $apps = @(Get-ChildItem $discordLocal -Directory -Filter 'app-*' -ErrorAction SilentlyContinue |
        Sort-Object { try { [version]($_.Name -replace '^app-', '') } catch { [version]'0.0' } } -Descending)
    foreach ($old in ($apps | Select-Object -Skip 1)) {
        $size = (Get-ChildItem -LiteralPath $old.FullName -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
        try { Remove-Item -LiteralPath $old.FullName -Recurse -Force -ErrorAction Stop; $total += $size; Write-Log "     Removed old version $($old.Name)" } catch { }
    }
    Write-Log ('Discord cleaned up: freed {0:N0} MB.' -f ($total / 1MB))
    if ($wasRunning) { Start-DiscordAsUser }
}

$nvShaderDirs    = "$env:LOCALAPPDATA\NVIDIA\DXCache", "$env:LOCALAPPDATA\NVIDIA\GLCache",
                   "$env:LOCALAPPDATA\NVIDIA Corporation\NV_Cache", "$env:ProgramData\NVIDIA Corporation\NV_Cache"
$nvTaskPattern   = '^(NvTm|NvProfileUpdater|NvDriverUpdateCheck|NvNodeLauncher|NvBatteryBoostCheck|NVIDIA GeForce Experience SelfUpdate|NVIDIA App SelfUpdate)'
$nvExtrasPattern = 'GeForce Experience|NVIDIA App\b|PhysX|FrameView|ShadowPlay|Telemetry|Update Core|Virtual Audio|HD Audio|USBC'

function Test-NvidiaDriver { Test-Path "$env:SystemRoot\System32\nvapi64.dll" }

# One driver setting: its ID, the value when the tweak is on, and how the NVIDIA Control
# Panel names the setting and both values. -Games puts it in your installed games' own
# profiles instead of the global one. A tweak's Nv can list several; they share one target.
# Typed [long]: an untyped number argument keeps its source text, so 0x007BA09E would
# turn into the key "0x0x007BA09E" and the switch would never read as on.
function NvEntry([long]$Id, [long]$On, $Label, $OnText, $OffText, [switch]$Games) {
    if ($Id -lt 0) { $Id += 4294967296 }   # hex literals above 0x7FFFFFFF arrive negative
    if ($On -lt 0) { $On += 4294967296 }
    @{ Id = $Id; On = $On; Label = $Label; OnText = $OnText; OffText = $OffText; Games = [bool]$Games }
}

# The global profile ('global') and your installed games' profiles (by .exe), read once
# per check. $null when there's no NVIDIA driver to read.
function Get-NvProfiles {
    if (-not $script:nvRead) {
        $script:nvRead = $true
        $script:nvProfiles = $null
        if (Test-NvidiaDriver) {
            try { Initialize-Native; $script:nvProfiles = [CaliNv]::Read([string[]]@(Get-GameMainExes)) }
            catch { Write-Log "     Couldn't read the NVIDIA driver settings: $($_.Exception.Message)" }
        }
    }
    $script:nvProfiles
}

function Get-NvGameProfiles {
    $all = Get-NvProfiles
    if (-not $all) { return @() }
    @($all.Keys | Where-Object { $_ -ne 'global' } | Sort-Object | ForEach-Object { $all[$_] })
}

# The profiles a tweak's settings live in: the global one, or the games' own.
function Get-NvTargets($Entries) {
    $all = Get-NvProfiles
    if (-not $all) { return @() }
    if (@($Entries)[0].Games) { return Get-NvGameProfiles }
    @($all['global'])
}

# Profiles where the driver refuses a setting (NVAPI_NOT_SUPPORTED: e.g. "Enable Ansel" in the
# global profile on drivers since ~457). Saved per setting as 'global' or the game's .exe so the
# switch doesn't read as "off" forever; every apply tries them again, so a driver that unlocks
# a setting later is picked up.
$nvLockedFile = Join-Path $env:LOCALAPPDATA 'cali tweaks\nv-locked.json'

function Read-NvLocked {
    $map = @{}
    if (Test-Path -LiteralPath $nvLockedFile) {
        try { foreach ($pr in (Get-Content -LiteralPath $nvLockedFile -Raw | ConvertFrom-Json).PSObject.Properties) { $map[$pr.Name] = @($pr.Value) } } catch { }
    }
    $map
}

function Save-NvLocked($Map) {
    try {
        $dir = Split-Path $nvLockedFile -Parent
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
        $o = New-Object PSObject
        foreach ($k in $Map.Keys) { if (@($Map[$k]).Count) { $o | Add-Member -NotePropertyName $k -NotePropertyValue @($Map[$k]) -Force } }
        $o | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $nvLockedFile -Encoding UTF8
    } catch { }
}

# $true when a profile ('global' or an .exe) is locked for every setting of the tweak.
function Test-NvLocked($Nv, [string]$Target, $Map) {
    foreach ($e in @($Nv)) { if (@($Map['0x{0:X8}' -f $e.Id]) -notcontains $Target) { return $false } }
    $true
}

function Test-NvNotSupported($Err) {
    $text = "$($Err.Exception)"
    if ($Err.Exception.InnerException) { $text += " $($Err.Exception.InnerException.Message)" }
    $text -match 'NVAPI_NOT_SUPPORTED|NVAPI error -104\b'
}

function Test-NvSetting($Nv) {
    $all = Get-NvProfiles
    if (-not $all) { return $null }
    $locked = Read-NvLocked
    if (@($Nv)[0].Games) { $keys = @($all.Keys | Where-Object { $_ -ne 'global' } | Sort-Object) } else { $keys = @('global') }
    $keys = @($keys | Where-Object { -not (Test-NvLocked $Nv $_ $locked) })
    if (-not $keys) { return $null }
    foreach ($k in $keys) {
        $p = $all[$k]
        foreach ($e in @($Nv)) { if ($p['0x{0:X8}' -f $e.Id] -ne $e.On) { return $false } }
    }
    $true
}

# The first change also saves a backup of every NVIDIA setting to $nvBackup. Turning a tweak
# on reads the driver back afterwards, so a value the driver doesn't keep shows as a failure.
# Game settings are written one game at a time: a game profile the driver locks is skipped
# (and remembered) instead of failing the whole tweak.
function Set-NvSetting($Nv, [bool]$On) {
    Initialize-Native
    $entries = @($Nv)
    $ids = [uint32[]]@($entries | ForEach-Object { $_.Id })
    $vals = [uint32[]]@($entries | ForEach-Object { $_.On })
    $locked = Read-NvLocked
    if ($entries[0].Games) { $targets = @(Get-GameMainExes) } else { $targets = @('global') }
    $n = 0; $lockedNow = @()
    foreach ($t in $targets) {
        if ($t -eq 'global') { $exes = $null } else { $exes = [string[]]@($t) }
        try {
            if ($On) { $done = [CaliNv]::Set($exes, $ids, $vals, $nvBackup) } else { $done = [CaliNv]::Reset($exes, $ids, $nvBackup) }
            $n += $done
            if ($done -gt 0) { foreach ($e in $entries) { $k = '0x{0:X8}' -f $e.Id; $locked[$k] = @(@($locked[$k]) | Where-Object { $_ -and $_ -ne $t }) } }
        } catch {
            if (-not (Test-NvNotSupported $_)) { throw }
            $lockedNow += $t
            foreach ($e in $entries) { $k = '0x{0:X8}' -f $e.Id; $locked[$k] = @(@(@($locked[$k]) + $t) | Where-Object { $_ } | Select-Object -Unique) }
        }
    }
    Save-NvLocked $locked
    $script:nvRead = $false
    if ($n -eq 0) {
        if ($lockedNow) {
            if ($entries[0].Games) { throw "Your NVIDIA driver doesn't allow changing '$($entries[0].Label)' for your games, so it stays as NVIDIA set it. Nothing was changed." }
            throw "Your NVIDIA driver doesn't allow changing '$($entries[0].Label)' globally, so it stays as NVIDIA set it. Nothing was changed."
        }
        if (-not $On) { return }
        throw 'None of your installed games has an NVIDIA profile.'
    }
    if ($lockedNow) { Write-Log ("     NVIDIA driver keeps '{0}' locked for {1}; skipped there." -f $entries[0].Label, ($lockedNow -join ', ')) }
    if ($On -and (Test-NvSetting $Nv) -eq $false) { throw 'The NVIDIA driver didn''t keep the new value.' }
}

function Test-NvControlPanel {
    if ($null -eq $script:nvPanel) {
        $script:nvPanel = (Test-Path "$env:ProgramFiles\NVIDIA Corporation\Control Panel Client\nvcplui.exe") -or
            [bool](Get-AppxPackage -Name 'NVIDIACorp.NVIDIAControlPanel' -ErrorAction SilentlyContinue)
    }
    $script:nvPanel
}

# Scheduled tasks that NVIDIA software adds (telemetry, update checks), found by name.
function Get-NvTasks([switch]$Fresh) {
    if ($Fresh) { $all = Get-ScheduledTask -ErrorAction SilentlyContinue } else { $all = (Get-TaskIndex).Values }
    @($all | Where-Object { $_.TaskName -match $nvTaskPattern })
}

# The sound device on the graphics card (HDMI / DisplayPort audio). Optimized (pack, Dec 2026): taken
# from the device list read once per job; the switch's Apply / Revert call Clear-PackDeviceCache so
# the next read sees the change.
function Get-NvAudioDevices {
    @(Get-PresentDevices | Where-Object { $_.Class -eq 'MEDIA' -and $_.InstanceId -like 'HDAUDIO\FUNC_01&VEN_10DE*' })
}

# Forget the device list, so the next read sees devices that were just turned on or off.
function Clear-PackDeviceCache { $script:presentDevices = $null }

# Files a running game holds open are skipped.
function Clear-NvShaderCache {
    $total = 0
    foreach ($dir in $nvShaderDirs) {
        if (-not (Test-Path -LiteralPath $dir)) { continue }
        foreach ($f in Get-ChildItem -LiteralPath $dir -Recurse -Force -File -ErrorAction SilentlyContinue) {
            $size = $f.Length
            try { Remove-Item -LiteralPath $f.FullName -Force -ErrorAction Stop; $total += $size } catch { }
        }
    }
    Write-Log ('NVIDIA shader cache cleared: freed {0:N0} MB. Games rebuild it as you play.' -f ($total / 1MB))
}

# --- AMD -------------------------------------------------------------------------------------
# Radeon drivers keep their settings in the display adapter's class key, one numbered subkey per
# GPU (a Ryzen APU's graphics count too). Radeon Software reads the same values.
$amdClass        = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'

function Get-AmdGpuKeys {   # read once per job: 5 AMD tweaks ask for it (pack, Dec 2026)
    if ($null -eq $script:amdGpuKeys) {
        $script:amdGpuKeys = @(foreach ($k in Get-ChildItem $amdClass -ErrorAction SilentlyContinue) {
            if ($k.PSChildName -notmatch '^\d{4}$') { continue }
            $p = Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue
            if ("$($p.ProviderName)" -match $amdPattern -and "$($p.DriverDesc)" -match 'Radeon|AMD') { Join-Path $amdClass $k.PSChildName }
        })
    }
    $script:amdGpuKeys
}

# Optimized (pack, Dec 2026): uses the app's task list (read once per PC check and again after
# applying) instead of listing every scheduled task on the PC on each of its ~4 calls per check.
function Get-AmdTasks([string]$Pattern, [switch]$Fresh) {
    if ($Fresh) { $all = Get-ScheduledTask -ErrorAction SilentlyContinue } else { $all = (Get-TaskIndex).Values }
    @($all | Where-Object { $_.TaskName -match $Pattern })
}

function Get-AmdAudioDevices {
    @(Get-PresentDevices | Where-Object { $_.Class -eq 'MEDIA' -and $_.InstanceId -like 'HDAUDIO\FUNC_01&VEN_1002*' })
}

# A Radeon Software (UMD) string setting: the driver stores it as UTF-16 text in a binary value.
function AmdText([string]$Text) { [byte[]][Text.Encoding]::Unicode.GetBytes($Text) }

function Get-AmdInfo {
    $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { Test-AmdGpu $_ })
    if (-not $gpus) { return $null }
    # With an APU and a Radeon card, show the card.
    $gpu = $gpus | Sort-Object { [uint64]$_.AdapterRAM } -Descending | Select-Object -First 1
    $keys = @(Get-AmdGpuKeys)
    $software = $null
    foreach ($k in $keys) { $v = Get-RegValue $k 'RadeonSoftwareVersion'; if ($v) { $software = [string]$v; break } }
    $exe = "$env:ProgramFiles\AMD\CNext\CNext\RadeonSoftware.exe"
    if (-not (Test-Path -LiteralPath $exe)) { $exe = $null }
    $bg = (Get-Process -ErrorAction SilentlyContinue | Where-Object {
        $_.Path -like '*\AMD\CNext\*' -or $_.Name -match '^(RadeonSoftware|AMDRSServ|AMDRSSrcExt|amdow|atieclxx|atiesrxx|AUEPMaster|AUEPUF|cncmd|amddvr)$' } |
        Measure-Object WorkingSet64 -Sum).Sum
    @{ Gpu = [string]$gpu.Name; Driver = [string]$gpu.DriverVersion; DriverDate = $gpu.DriverDate; Software = $software
       AppExe = $exe; Keys = $keys.Count; Parts = @(Get-UninstallNames | Where-Object { $_ -match '^AMD' } | Sort-Object -Unique)
       BackgroundMB = [double]$bg / 1MB }
}

# One line of the file: [Section] Key = On when the tweak is on, Off when it's off. $null means
# no line, so Fortnite uses its default. On can be a scriptblock that works the value out.
function IniEntry($Section, $Key, $On, $Off = $null) { @{ S = $Section; K = $Key; On = $On; Off = $Off } }

function Test-FnSetting($Entries) {
    if (-not (Test-Path -LiteralPath $fortniteIni)) { return $null }
    foreach ($e in @($Entries)) { if (-not (Test-IniValue (Get-FnValue $e.S $e.K) (Get-IniWant $e.On))) { return $false } }
    $true
}

# Sets Key in [Section], adding the line or section when missing; $null removes the line.
function Set-IniLine($Lines, [string]$Section, [string]$Key, $Value) {
    $start = -1
    for ($i = 0; $i -lt $Lines.Count; $i++) { if ($Lines[$i].Trim() -eq "[$Section]") { $start = $i; break } }
    if ($start -lt 0) {
        if ($null -eq $Value) { return }
        if ($Lines.Count -and $Lines[$Lines.Count - 1].Trim()) { $Lines.Add('') }
        $Lines.Add("[$Section]"); $Lines.Add("$Key=$Value"); $Lines.Add('')
        return
    }
    $end = $Lines.Count
    for ($i = $start + 1; $i -lt $Lines.Count; $i++) { if ($Lines[$i] -match '^\[.+\]\s*$') { $end = $i; break } }
    $pattern = '^' + [regex]::Escape($Key) + '='
    for ($i = $start + 1; $i -lt $end; $i++) {
        if ($Lines[$i] -match $pattern) {
            if ($null -eq $Value) { $Lines.RemoveAt($i) } else { $Lines[$i] = "$Key=$Value" }
            return
        }
    }
    if ($null -eq $Value) { return }
    $at = $end
    while ($at -gt $start + 1 -and -not $Lines[$at - 1].Trim()) { $at-- }   # above the blank line that ends the section
    $Lines.Insert($at, "$Key=$Value")
}

# Writes the lines back with the file's own encoding and CRLF endings. A locked (read-only)
# file is unlocked for the write and locked again after.
function Write-FnIni($Lines) {
    $bytes = [IO.File]::ReadAllBytes($fortniteIni)
    $enc = New-Object Text.UTF8Encoding $false
    if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) { $enc = [Text.Encoding]::Unicode }
    elseif ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) { $enc = New-Object Text.UTF8Encoding $true }
    $item = Get-Item -LiteralPath $fortniteIni
    $locked = $item.IsReadOnly
    if ($locked) { $item.IsReadOnly = $false }
    try { [IO.File]::WriteAllText($fortniteIni, (($Lines -join "`r`n") + "`r`n"), $enc) }
    finally { if ($locked) { $item.IsReadOnly = $true } }
}

# Fortnite has to be closed, and the first change saves a copy of the file.
function Assert-FnWritable {
    if (-not (Test-Path -LiteralPath $fortniteIni)) { throw $fnMissing }
    if (Test-FortniteRunning) { throw 'Fortnite is open. Close it first: it rewrites this file when it closes and would undo the change.' }
    if (-not (Test-Path -LiteralPath $fnBackup)) {
        New-Item -ItemType Directory -Path (Split-Path $fnBackup) -Force | Out-Null
        Copy-Item -LiteralPath $fortniteIni -Destination $fnBackup
        Write-Log '     Saved a copy of your Fortnite settings first.'
    }
}

function Set-FnSetting($Entries, [bool]$On) {
    Assert-FnWritable
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.AddRange([IO.File]::ReadAllLines($fortniteIni))
    foreach ($e in @($Entries)) {
        $value = Get-IniWant $e.Off
        if ($On) { $value = Get-IniWant $e.On }
        Set-IniLine $lines $e.S $e.K $value
    }
    Write-FnIni $lines
    $script:fnIni = $null
}

# "420.000000" -> "420", "2.700000" -> "2.7"; words stay as they are.
function ConvertTo-FnShort($Value) {
    if ($null -eq $Value) { return '' }
    $d = 0.0; $inv = [Globalization.CultureInfo]::InvariantCulture
    if ([double]::TryParse([string]$Value, [Globalization.NumberStyles]::Float, $inv, [ref]$d)) { return $d.ToString('0.######', $inv) }
    [string]$Value
}

# Settings you pick a value for instead of switching on or off. Every line in Lines gets the
# value (Fmt shapes it for the file); Read and Write handle settings spread over several lines.
# Choices are @(text, value) pairs; Free = @(min, max) also lets you type a number. Rec is the
# competitive pick.
function Get-FnValueDefs {
    $levels = @(@('Low', '0'), @('Medium', '1'), @('High', '2'), @('Epic', '3'))
    $sg = 'ScalabilityGroups'
    @(
        @{ Id = 'fps'; Group = 'Display'; Name = 'FPS limit'; Free = @(20, 1000); Fmt = '{0}.000000'; Lines = @(, @($fnSection, 'FrameRateLimit'))
           Desc = 'The highest frame rate Fortnite renders in matches. Your monitor''s refresh rate is a good start; type any number, or pick Unlimited.'
           Choices = {
               $hz = $null
               try { $hz = Get-MaxRefresh } catch { }
               , @('Unlimited', '0')
               if ($hz) { , @("$hz  (your monitor)", "$hz") }
               foreach ($f in 60, 120, 144, 165, 240, 280, 360, 420, 480, 500) { if ($f -ne $hz) { , @("$f", "$f") } } }
           Rec = { [string](Get-MaxRefresh) } }
        @{ Id = 'lobbyfps'; Group = 'Display'; Name = 'Lobby FPS limit'; Free = @(20, 1000); Fmt = '{0}'; Lines = @(, @($fnSection, 'FrontendFrameRateLimit'))
           Desc = 'The frame rate in the lobby and menus. Lower keeps your PC cooler and quieter between matches; matches aren''t affected.'
           Choices = @(@('30', '30'), @('60', '60'), @('120', '120'), @('144', '144'), @('165', '165'), @('240', '240')) }
        @{ Id = 'window'; Group = 'Display'; Name = 'Window mode'; Rec = '0'
           Lines = @(@($fnSection, 'FullscreenMode'), @($fnSection, 'LastConfirmedFullscreenMode'), @($fnSection, 'PreferredFullscreenMode'))
           Desc = 'Fullscreen gives Fortnite the screen to itself, the most direct path to your monitor. Borderless makes alt-tabbing quicker.'
           Choices = @(@('Fullscreen', '0'), @('Borderless', '1'), @('Windowed', '2')) }
        @{ Id = 'resolution'; Group = 'Display'; Name = 'Resolution'
           Desc = 'The resolution Fortnite runs at. Your monitor''s native one is the sharpest; lower ones give more FPS. Only resolutions your monitor offers are listed.'
           Choices = { Initialize-Native; foreach ($m in [CaliNative]::Modes()) { , @(($m -replace 'x', ' x '), $m) } }
           Read  = { $x = Get-FnValue $fnSection 'ResolutionSizeX'; $y = Get-FnValue $fnSection 'ResolutionSizeY'
                     if ($x -and $y) { '{0}x{1}' -f $x, $y } else { '' } }
           Write = { param($v) $w, $h = $v -split 'x'
                     foreach ($k in 'ResolutionSizeX', 'LastUserConfirmedResolutionSizeX', 'DesiredScreenWidth', 'LastUserConfirmedDesiredScreenWidth') { , @($fnSection, $k, $w) }
                     foreach ($k in 'ResolutionSizeY', 'LastUserConfirmedResolutionSizeY', 'DesiredScreenHeight', 'LastUserConfirmedDesiredScreenHeight') { , @($fnSection, $k, $h) } } }
        @{ Id = 'render'; Group = 'Display'; Name = 'Rendering mode'; Rec = 'performance'
           Desc = 'Performance is Fortnite''s lightweight renderer: the most FPS and the lowest input delay, with simpler graphics. DirectX 12 has the best graphics and DLSS; DirectX 11 sits between them.'
           Choices = @(@('Performance', 'performance'), @('DirectX 11', 'dx11'), @('DirectX 12', 'dx12'))
           Read  = { if ((Get-FnValue 'D3DRHIPreference' 'PreferredFeatureLevel') -eq 'es31') { 'performance' }
                     else { [string](Get-FnValue 'D3DRHIPreference' 'PreferredRHI') } }
           Write = { param($v)
                     if ($v -eq 'performance') { , @('D3DRHIPreference', 'PreferredFeatureLevel', 'es31'); , @('D3DRHIPreference', 'PreferredRHI', $null) }
                     else { , @('D3DRHIPreference', 'PreferredFeatureLevel', $null); , @('D3DRHIPreference', 'PreferredRHI', $v) } } }
        @{ Id = 'reflex'; Group = 'Display'; Name = 'NVIDIA Reflex'; Rec = { if (Test-NvidiaDriver) { '2' } }; Lines = @(, @($fnSection, 'LatencyTweak2'))
           Desc = 'Cuts input delay by keeping the CPU and the graphics card in step; Boost also keeps the card''s clocks up. Needs an NVIDIA card.'
           Choices = @(@('Off', '0'), @('On', '1'), @('On + Boost', '2')) }
        @{ Id = 'res3d'; Group = 'Graphics'; Name = '3D resolution'; Free = @(25, 100); Fmt = '{0}'; Rec = '100'; Lines = @(, @($sg, 'sg.ResolutionQuality'))
           Desc = 'How sharp the 3D world is drawn; menus stay sharp either way. 100% is clearest, lower gives more FPS but a softer picture.'
           Choices = @(@('100%', '100'), @('90%', '90'), @('85%', '85'), @('80%', '80'), @('75%', '75'), @('70%', '70'), @('66%', '66'), @('50%', '50')) }
        @{ Id = 'viewdist'; Group = 'Graphics'; Name = 'View distance'; Lines = @(, @($sg, 'sg.ViewDistanceQuality'))
           Desc = 'How far away buildings and objects are drawn in full detail. Higher costs a little CPU.'
           Choices = @(@('Near', '0'), @('Medium', '1'), @('Far', '2'), @('Epic', '3')) }
        @{ Id = 'textures'; Group = 'Graphics'; Name = 'Textures'; Lines = @(, @($sg, 'sg.TextureQuality')); Choices = $levels
           Desc = 'Surface detail. It mostly uses graphics memory, not FPS: with 8 GB or more, High costs little.' }
        @{ Id = 'shadows'; Group = 'Graphics'; Name = 'Shadows'; Rec = '0'; Lines = @(, @($sg, 'sg.ShadowQuality'))
           Desc = 'Off is the biggest FPS gain in Fortnite, and players standing in shade are easier to see.'
           Choices = @(@('Off', '0'), @('Medium', '1'), @('High', '2'), @('Epic', '3')) }
        @{ Id = 'effects'; Group = 'Graphics'; Name = 'Effects'; Rec = '0'; Lines = @(, @($sg, 'sg.EffectsQuality')); Choices = $levels
           Desc = 'Explosions, smoke and particles. Low gives more FPS and less clutter in fights.' }
        @{ Id = 'post'; Group = 'Graphics'; Name = 'Post processing'; Rec = '0'; Lines = @(, @($sg, 'sg.PostProcessQuality')); Choices = $levels
           Desc = 'Bloom, depth of field and colour effects. Low keeps the picture clean.' }
        @{ Id = 'gamma'; Group = 'Graphics'; Name = 'Brightness'; Free = @(1, 5); Fmt = '{0:0.000000}'; Lines = @(, @($fnSection, 'DisplayGamma'))
           Desc = 'Fortnite''s brightness. 2.2 is the default; higher lifts dark areas, so players in shadow are easier to spot.'
           Choices = @(@('2.2  (default)', '2.2'), @('2.4', '2.4'), @('2.6', '2.6'), @('2.7', '2.7'), @('2.8', '2.8'), @('3.0', '3')) }
    )
}

function Get-FnChoices($Def) {
    if ($Def.Choices -is [scriptblock]) { return @(& $Def.Choices) }
    @($Def.Choices)
}

# Each value setting's current value, its choices (the current value is always one of them)
# and the competitive pick.
function Get-FnValueStates {
    $states = @{}
    if (-not (Test-Path -LiteralPath $fortniteIni)) { return $states }
    foreach ($d in Get-FnValueDefs) {
        try {
            if ($d.Read) { $now = [string](& $d.Read) } else { $now = ConvertTo-FnShort (Get-FnValue $d.Lines[0][0] $d.Lines[0][1]) }
            $choices = @(Get-FnChoices $d)
            if ($now -and -not ($choices | Where-Object { Test-IniValue $_[1] $now })) { $choices += , @("$now  (now)", $now) }
            $states[$d.Id] = @{ Value = $now; Choices = $choices; Rec = (Get-IniWant $d.Rec) }
        } catch { Write-Log "     Couldn't read the Fortnite setting $($d.Name): $($_.Exception.Message)" }
    }
    $states
}

# Writes picked values (id -> value) in one go.
function Set-FnValues([hashtable]$Values) {
    Assert-FnWritable
    $inv = [Globalization.CultureInfo]::InvariantCulture
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.AddRange([IO.File]::ReadAllLines($fortniteIni))
    foreach ($d in Get-FnValueDefs) {
        if (-not $Values.ContainsKey($d.Id)) { continue }
        $v = [string]$Values[$d.Id]
        if ($d.Write) {
            foreach ($w in @(& $d.Write $v)) { Set-IniLine $lines $w[0] $w[1] $w[2] }
        } else {
            $out = $v
            if ($d.Fmt) { $out = [string]::Format($inv, $d.Fmt, [double]::Parse($v, $inv)) }
            foreach ($l in $d.Lines) { Set-IniLine $lines $l[0] $l[1] $out }
        }
        $text = @(@(Get-FnChoices $d) | Where-Object { Test-IniValue $_[1] $v } | ForEach-Object { $_[0] }) | Select-Object -First 1
        if (-not $text) { $text = $v }
        Write-Log ('     {0}: {1}' -f $d.Name, $text)
    }
    Write-FnIni $lines
    $script:fnIni = $null
}

function Get-MaxRefresh {
    Initialize-Native
    $hz = [CaliNative]::Display()[3]
    if (-not $hz) { throw 'Couldn''t read your monitor''s refresh rate.' }
    $hz
}

# What the Fortnite page shows above its switches. $null when the settings file isn't there.
function Get-FortniteInfo {
    if (-not (Test-Path -LiteralPath $fortniteIni)) { return $null }
    $item = Get-Item -LiteralPath $fortniteIni
    $mode = 'Default'
    if ((Get-FnValue 'D3DRHIPreference' 'PreferredFeatureLevel') -eq 'es31') { $mode = 'Performance' }
    elseif ((Get-FnValue 'D3DRHIPreference' 'PreferredRHI') -eq 'dx12') { $mode = 'DirectX 12' }
    elseif ((Get-FnValue 'D3DRHIPreference' 'PreferredRHI') -eq 'dx11') { $mode = 'DirectX 11' }
    $fps = Get-FnValue $fnSection 'FrameRateLimit'
    $fpsText = 'default'
    if ($null -ne $fps) { if ([double]$fps -eq 0) { $fpsText = 'Unlimited' } else { $fpsText = '{0:N0}' -f [double]$fps } }
    $window = @{ '0' = 'Fullscreen'; '1' = 'Borderless'; '2' = 'Windowed' }[[string](Get-FnValue $fnSection 'FullscreenMode')]
    $reflex = @{ '0' = 'Off'; '1' = 'On'; '2' = 'On + Boost' }[[string](Get-FnValue $fnSection 'LatencyTweak2')]
    $hz = $null
    try { $hz = Get-MaxRefresh } catch { }
    $backup = $null
    if (Test-Path -LiteralPath $fnBackup) { $backup = (Get-Item -LiteralPath $fnBackup).LastWriteTime }
    @{ Saved = $item.LastWriteTime; Locked = $item.IsReadOnly; Running = Test-FortniteRunning; Mode = $mode; Fps = $fpsText; MaxHz = $hz
       Window = $window; Reflex = $reflex; Resolution = '{0} x {1}' -f (Get-FnValue $fnSection 'ResolutionSizeX'), (Get-FnValue $fnSection 'ResolutionSizeY')
       Backup = $backup }
}

# What the NVIDIA page shows above its switches. $null without an NVIDIA graphics card.
function Get-NvidiaInfo {
    $gpu = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'NVIDIA' }) | Select-Object -First 1
    if (-not $gpu) { return $null }
    $parts = @(Get-UninstallNames | Where-Object { $_ -match '^NVIDIA' } | Sort-Object -Unique)
    $shader = 0
    foreach ($d in $nvShaderDirs) { $shader += Get-FolderSize $d }
    $left = 0
    foreach ($d in Get-NvLeftoverDirs) { $left += Get-FolderSize $d }
    $backup = $null
    if (Test-Path -LiteralPath $nvBackup) { $backup = (Get-Item -LiteralPath $nvBackup).LastWriteTime }
    $panel = $false
    try { $panel = Test-NvControlPanel } catch { }
    # Memory NVIDIA software uses in the background: containers, the App's overlay, its capture helper.
    $bg = (Get-Process -ErrorAction SilentlyContinue | Where-Object { $_.Path -like '*\NVIDIA Corporation\*' -or $_.Name -like 'NVDisplay.Container*' } |
        Measure-Object WorkingSet64 -Sum).Sum
    $appExe = "$env:ProgramFiles\NVIDIA Corporation\NVIDIA App\CEF\NVIDIA App.exe"
    if (-not (Test-Path -LiteralPath $appExe)) { $appExe = $null }
    @{ Gpu = [string]$gpu.Name; Driver = Format-NvDriverVersion $gpu.DriverVersion; DriverDate = $gpu.DriverDate
       Parts = $parts; Extras = @($parts | Where-Object { $_ -match $nvExtrasPattern }); Panel = $panel; AppExe = $appExe
       ProfileOk = $null -ne (Get-NvProfiles); ShaderMB = $shader / 1MB; LeftoverMB = $left / 1MB; Backup = $backup
       BackgroundMB = [double]$bg / 1MB }
}

# --- The tweaks ---------------------------------------------------------------------------------
# Fields: Id, Cat, Name, Desc, Level (Safe/Moderate/Advanced), Rec (bool or a
# scriptblock), After ('restart', 'signout', 'explorer' or ''), Info (shown under
# Details for custom tweaks), Live (a scriptblock adding measured lines to Details),
# Missing (the note shown when it isn't available), Section (a group within its page) and one of:
#   Reg     - list of RegEntry items, or a scriptblock that returns them
#   Svc     - list of SvcEntry items (on = Disabled)
#   Tasks   - list of @(path, name) scheduled tasks (on = disabled)
#   Power   - @{ Sub; Set; On; Off; Label } on the active power plan
#   Nv      - an NvEntry setting in the NVIDIA driver
#   Ini     - IniEntry lines in Fortnite's GameUserSettings.ini
#   Startup - a startup entry (on = starts with Windows)
#   Detect / Apply / Revert scriptblocks (+ optional Available)
# --- Debloat / uninstaller -----------------------------------------------------------------
# The Remove apps page is a Windows-style uninstaller: it lists every app you can remove - Store
# apps and classic programs alike - and flags the well-known preinstalled bloat as "recommended".
# Store apps come off silently; a classic program's own uninstaller is launched, as Windows does.
$DebloatRules = @(
    @{ Pat = '*ZuneMusic*';           Name = 'Groove Music';         Level = 'Safe';     Desc = 'The old Groove Music player (now Media Player).' }
    @{ Pat = '*ZuneVideo*';           Name = 'Movies and TV';        Level = 'Safe';     Desc = 'The Movies & TV video player.' }
    @{ Pat = '*Clipchamp*';           Name = 'Clipchamp';            Level = 'Safe';     Desc = "Microsoft's built-in video editor." }
    @{ Pat = '*SolitaireCollection*'; Name = 'Solitaire Collection'; Level = 'Safe';     Desc = 'The Microsoft Solitaire Collection, with ads.' }
    @{ Pat = '*GamingApp*';           Name = 'Xbox app';             Level = 'Moderate'; Desc = "The Xbox app. Remove only if you don't use Game Pass." }
    @{ Pat = '*BingWeather*';         Name = 'Weather';              Level = 'Safe';     Desc = 'The MSN Weather app.' }
    @{ Pat = '*BingNews*';            Name = 'News';                 Level = 'Safe';     Desc = 'The MSN News app.' }
    @{ Pat = '*WindowsMaps*';         Name = 'Maps';                 Level = 'Safe';     Desc = 'The Windows Maps app.' }
    @{ Pat = '*Getstarted*';          Name = 'Tips';                 Level = 'Safe';     Desc = 'The Windows Tips app.' }
    @{ Pat = '*GetHelp*';             Name = 'Get Help';             Level = 'Safe';     Desc = 'The Get Help support app.' }
    @{ Pat = '*MicrosoftOfficeHub*';  Name = 'Office';               Level = 'Safe';     Desc = 'The Office hub app that nags you to buy Office (not Office itself).' }
    @{ Pat = '*Todos*';               Name = 'To Do';                Level = 'Safe';     Desc = 'The Microsoft To Do tasks app.' }
    @{ Pat = '*communicationsapps*';  Name = 'Mail and Calendar';    Level = 'Moderate'; Desc = 'The built-in Mail and Calendar app.' }
    @{ Pat = '*Microsoft.People*';    Name = 'People';               Level = 'Safe';     Desc = 'The People contacts app.' }
    @{ Pat = '*YourPhone*';           Name = 'Phone Link';           Level = 'Moderate'; Desc = 'Phone Link, for connecting your phone to Windows.' }
    @{ Pat = '*549981C3F5F10*';       Name = 'Cortana';              Level = 'Safe';     Desc = 'The Cortana voice assistant app.' }
    @{ Pat = '*WindowsFeedbackHub*';  Name = 'Feedback Hub';         Level = 'Safe';     Desc = 'The Feedback Hub for sending Microsoft feedback.' }
    @{ Pat = '*MicrosoftTeams*';      Name = 'Teams (personal)';     Level = 'Safe';     Desc = 'The personal Teams / Chat app.' }
    @{ Pat = '*Copilot*';             Name = 'Copilot';              Level = 'Safe';     Desc = "Microsoft's Copilot AI assistant." }
    @{ Pat = '*BingSearch*';          Name = 'Bing web search';      Level = 'Moderate'; Desc = 'The Bing web results in Start menu search. Removing it keeps search local.' }
    @{ Pat = '*DevHome*';             Name = 'Dev Home';             Level = 'Safe';     Desc = "Microsoft's dashboard for developers. Not needed for gaming." }
    @{ Pat = '*OutlookForWindows*';   Name = 'Outlook (new)';        Level = 'Safe';     Desc = 'The new web-based Outlook that Windows pushes.' }
    @{ Pat = '*MicrosoftFamily*';     Name = 'Family Safety';        Level = 'Safe';     Desc = 'The Microsoft Family parental-controls app.' }
    @{ Pat = '*CrossDevice*';         Name = 'Cross Device';         Level = 'Moderate'; Desc = 'Phone Link / Cross Device helper for linking your phone.' }
    @{ Pat = '*PowerAutomate*';       Name = 'Power Automate';       Level = 'Safe';     Desc = "Microsoft's desktop task-automation tool." }
    @{ Pat = '*QuickAssist*';         Name = 'Quick Assist';         Level = 'Moderate'; Desc = 'The remote-help tool. Remove if you never get remote support.' }
    @{ Pat = 'MSTeams*';              Name = 'Teams (work/school)';  Level = 'Safe';     Desc = 'The new Microsoft Teams (work and school) app.' }
    @{ Pat = '*MixedReality.Portal*'; Name = 'Mixed Reality Portal'; Level = 'Safe';     Desc = 'The discontinued Windows Mixed Reality portal.' }
)

# Turns a bare Store package name into something readable: drop the publisher-hash prefix (the
# part before the last dot) and space out the CamelCase, e.g. B9ECED6F.ArmouryCrate -> Armoury Crate.
function Get-AppxDisplayName($Pkg) {
    $n = "$($Pkg.Name)" -replace '^.*\.', ''
    ($n -creplace '([a-z0-9])([A-Z])', '$1 $2').Trim()
}

# Runtimes, media codecs and plumbing that aren't really apps - hidden to keep the list useful.
$AppxSkip = 'VCLibs', 'NET.Native', 'UI.Xaml', 'Runtime', 'VideoExtension', 'VideoExtensions',
            'ImageExtension', 'WebMediaExtensions', 'WebExperience', 'Framework', 'DesktopAppInstaller',
            'Microsoft.Services', 'Microsoft.Advertising', 'MPEG2', 'DolbyAudio', 'XboxGameCallableUI'

# One flat list of removable apps: Store apps plus classic programs, with known bloat flagged.
function Get-InstalledApps {
    $apps = @()
    foreach ($p in @(Get-AppxPackage -ErrorAction SilentlyContinue)) {
        if ($p.IsFramework -or $p.IsResourcePackage -or $p.NonRemovable -or $p.SignatureKind -eq 'System') { continue }
        if ($AppxSkip | Where-Object { $p.Name -like "*$_*" }) { continue }
        $rule = $DebloatRules | Where-Object { $p.Name -like $_.Pat } | Select-Object -First 1
        $name = if ($rule) { $rule.Name } else { Get-AppxDisplayName $p }
        if (-not $rule -and ($name -match '^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}' -or -not $name)) { continue }
        $apps += @{ Key = 'appx|' + $p.PackageFullName; Kind = 'appx'; Target = "$($p.PackageFullName)"
                    Name = $name; Publisher = "$($p.Publisher -replace '^CN=([^,]+).*', '$1')"
                    Rec = [bool]$rule; Desc = $(if ($rule) { $rule.Desc } elseif ($p.Name -like '*XboxGamingOverlay*' -and (Test-DualCcdX3D)) { $x3dGameBarNote } else { '' }); Level = $(if ($rule) { $rule.Level } else { 'Safe' }) }
    }
    $roots = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
             'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
             'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    $seen = @{}
    foreach ($root in $roots) {
        foreach ($k in @(Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            $p = $null; try { $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction Stop } catch { continue }
            $name = "$($p.DisplayName)".Trim()
            $un = "$($p.QuietUninstallString)"; if (-not $un) { $un = "$($p.UninstallString)" }
            if (-not $name -or -not $un) { continue }
            if ($p.SystemComponent -eq 1 -or $p.ParentKeyName -or "$($p.ReleaseType)" -match 'Update|Hotfix|Security') { continue }
            if ($name -match '^(Update for |Security Update|Hotfix|KB[0-9])') { continue }
            if ($seen[$name.ToLower()]) { continue }; $seen[$name.ToLower()] = $true
            $apps += @{ Key = 'win32|' + $k.PSChildName; Kind = 'win32'; Target = $un
                        Name = $name; Publisher = "$($p.Publisher)"; Rec = $false; Desc = ''; Level = 'Safe' }
        }
    }
    @($apps | Sort-Object { $_.Name.ToLower() })
}

# Deletes temp files older than a day. Files in use are skipped.
function Clear-TempFiles {
    $cutoff = (Get-Date).AddDays(-1)
    $targets = @(
        @{ Name = 'Your temp folder'; Path = $env:TEMP }
        @{ Name = 'Windows temp folder'; Path = "$env:SystemRoot\Temp" }
        @{ Name = 'Old Windows Update downloads'; Path = "$env:SystemRoot\SoftwareDistribution\Download" }
        @{ Name = 'Crash dumps'; Path = "$env:LOCALAPPDATA\CrashDumps" }
        @{ Name = 'Error reports'; Path = "$env:ProgramData\Microsoft\Windows\WER\ReportArchive" }
        @{ Name = 'Queued error reports'; Path = "$env:ProgramData\Microsoft\Windows\WER\ReportQueue" }
    )
    $total = 0
    foreach ($t in $targets) {
        if (-not $t.Path -or -not (Test-Path -LiteralPath $t.Path)) { continue }
        $freed = 0
        foreach ($item in Get-ChildItem -LiteralPath $t.Path -Force -ErrorAction SilentlyContinue) {
            if ($item.LastWriteTime -gt $cutoff) { continue }
            $size = $item.Length
            if ($item.PSIsContainer) {
                $size = (Get-ChildItem -LiteralPath $item.FullName -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
            }
            try { Remove-Item -LiteralPath $item.FullName -Recurse -Force -ErrorAction Stop; $freed += $size } catch { }
        }
        if ($freed -gt 0) { Write-Log ('     {0}: {1:N0} MB' -f $t.Name, ($freed / 1MB)) }
        $total += $freed
    }
    try { Delete-DeliveryOptimizationCache -Force -ErrorAction Stop; Write-Log '     Delivery Optimization cache cleared.' } catch { }
    Write-Log ('Freed {0:N0} MB. Files in use and anything from the last 24 hours were left alone.' -f ($total / 1MB))
}

# Premium-only actions (Start-Work action). Returns $true when it handled $Id.
# --- Game Profiles (app 4.3.5): one-click Competitive (max FPS) profiles --------------------------
# Fortnite: GameUserSettings.ini (same file and backup as the Fortnite switches above).

function Get-FnCompetitiveEntries {
    $s = $fnSection; $sg = 'ScalabilityGroups'
    @(
        (IniEntry $s 'bUseVSync' 'False'), (IniEntry $s 'bUseDynamicResolution' 'False'),
        (IniEntry $s 'bMotionBlur' 'False'), (IniEntry $s 'bShowGrass' 'False'),
        (IniEntry $s 'bIsEnergySavingEnabledIdle' 'False'), (IniEntry $s 'bIsEnergySavingEnabledFocusLoss' 'False'),
        (IniEntry $s 'bUseNanite' 'False'), (IniEntry $s 'FortAntiAliasingMethod' 'Disabled'),
        (IniEntry $s 'DesiredGlobalIlluminationQuality' '0'), (IniEntry $s 'DesiredReflectionQuality' '0'),
        (IniEntry $sg 'sg.AntiAliasingQuality' '0'), (IniEntry $sg 'sg.FoliageQuality' '0'),
        (IniEntry $sg 'sg.GlobalIlluminationQuality' '0'), (IniEntry $sg 'sg.ReflectionQuality' '0'),
        (IniEntry $sg 'sg.ShadingQuality' '0')
    )
}

# Performance mode, view distance Medium, textures/shadows/effects/post processing low or off,
# anti-aliasing, Lumen, Nanite, motion blur and V-Sync off, FPS limit = monitor refresh rate
# (unlimited when it can't be read).
function Set-FortniteCompetitive {
    if (-not (Test-Path -LiteralPath $fortniteIni)) { throw $fnMissing }
    if (Test-FortniteRunning) { throw 'Fortnite is open. Close it first: it rewrites its settings when it closes and would undo the profile.' }
    $fps = '0'
    try { $hz = Get-MaxRefresh; if ($hz) { $fps = [string]$hz } } catch { }
    Write-Log 'Fortnite: applying the Competitive (max FPS) profile...'
    Set-FnValues @{ render = 'performance'; viewdist = '1'; textures = '0'; shadows = '0'; effects = '0'; post = '0'; res3d = '100'; fps = $fps }
    Set-FnSetting (Get-FnCompetitiveEntries) $true
    Write-Log '     V-Sync, dynamic resolution, motion blur, grass, anti-aliasing, Lumen and Nanite: off'
    Write-Log 'Fortnite profile applied. Start Fortnite to play with it; Restore puts your own settings back.'
}

# --- Game Profiles (app 4.3.5+): supported games, detection, one-click profiles -----------------
# Data-driven: add a game by adding one entry to Get-GameCatalog.
#   Store 'epic'  -> detected from the Epic launcher manifests (AppName)
#   Store 'steam' -> detected from Steam's libraries (appmanifest_<AppId>.acf, fully installed)
#   Profile 'fortnite-ini' -> Set-FortniteCompetitive (GameUserSettings.ini, backup + Restore)
#   Profile 'windows'      -> Set-GameWinTweaks: GPU = high performance, fullscreen optimizations
#                             off, high CPU priority; originals saved for the free undo.
#   Profile 'config'       -> Set-GameCfgProfile: the game's own settings file (Cfg), backup + Undo
#                             (see game-profiles-cfg at the end of this file). Procs = process names.
function Get-GameCatalog {
    @(
        @{ Id = 'fortnite'; Name = 'Fortnite'; Store = 'epic'; EpicApp = 'Fortnite'; Profile = 'fortnite-ini'
           ProfileName = 'Competitive (max FPS)'; Glyph = 0xE7FC
           Exe = 'FortniteGame\Binaries\Win64\FortniteClient-Win64-Shipping.exe'
           Play = 'com.epicgames.launcher://apps/fn%3A4fe75bbc5a674f4f9b356b5c90567da5%3AFortnite?action=launch&silent=true'
           Desc = 'Performance mode, view distance Medium, textures, shadows, effects and post processing low or off, anti-aliasing, Lumen, Nanite, motion blur and V-Sync off, FPS limit at your monitor''s refresh rate.' }
        @{ Id = 'robrun'; Name = 'ROB RUN'; Store = 'steam'; AppId = 4262460; Profile = 'windows'
           ProfileName = 'Best performance'; Glyph = 0xE7FC
           Play = 'steam://rungameid/4262460'
           Desc = 'Runs ROB RUN on your fastest graphics card, turns off Windows fullscreen optimizations for it and gives it high CPU priority.'
           Note = 'ROB RUN (Unity 6, Easy Anti-Cheat) keeps its graphics settings in its own undocumented .dat files, so RGF21 does not edit them. For the most FPS, also set the in-game graphics preset to Low and V-Sync off.' }
        @{ Id = 'apex'; Name = 'Apex Legends'; Store = 'steam'; AppId = 1172470; Profile = 'config'
           ProfileName = 'Competitive (max FPS)'; Glyph = 0xE7FC; StoreList = 'Steam or EA app'
           Exe = 'r5apex.exe'; Procs = @('r5apex', 'r5apex_dx12')
           Play = 'steam://rungameid/1172470'
           Cfg = @{ Root = 'savedgames'; Dir = 'Respawn\Apex\local'; File = 'videoconfig.txt'; Format = 'vdf'; Lock = $true }
           Desc = 'V-Sync, anti-aliasing, adaptive resolution, sun and spot shadows, ambient occlusion, volumetric lighting, ragdolls, impact marks and extra effects off. Textures, model detail, resolution and window mode stay as you set them.'
           Note = 'Apex resets edited video settings when it starts unless videoconfig.txt is read-only, so the profile locks it. While it is locked, video changes you make in Apex are not kept; Undo unlocks it and puts your file back.' }
        @{ Id = 'r6siege'; Name = 'Rainbow Six Siege'; Store = 'steam'; AppId = 359550; Profile = 'config'
           ProfileName = 'Competitive (max FPS)'; Glyph = 0xE7FC; StoreList = 'Steam or Ubisoft Connect'
           Exe = 'RainbowSix.exe'; Procs = @('RainbowSix', 'RainbowSix_BE', 'RainbowSix_Vulkan')
           Play = 'steam://rungameid/359550'; PlayNative = 'uplay://launch/635/0'
           Cfg = @{ Root = 'documents'; Dir = 'My Games\Rainbow Six - Siege'; File = 'GameSettings.ini'; AnySub = $true; Format = 'ini' }
           Desc = 'V-Sync, reflections, ambient occlusion, lens effects and depth of field off, quality set to Custom, NVIDIA Reflex on (NVIDIA cards). Shadows stay as you set them, so operator shadows stay visible.'
           Note = 'Siege keeps one settings file per Ubisoft profile on this PC; the profile is applied to each of them. Close Siege and Ubisoft Connect before you apply.' }
        @{ Id = 'rocketleague'; Name = 'Rocket League'; Store = 'epic'; EpicApp = 'Sugar'; AppId = 252950; Profile = 'config'
           ProfileName = 'Competitive (max FPS)'; Glyph = 0xE7FC; StoreList = 'Epic Games or Steam'
           Exe = 'Binaries\Win64\RocketLeague.exe'; Procs = @('RocketLeague')
           Play = 'com.epicgames.launcher://apps/Sugar?action=launch&silent=true'
           Cfg = @{ Root = 'documents'; Dir = 'My Games\Rocket League\TAGame\Config'; File = 'TASystemSettings.ini'; Format = 'ini' }
           Desc = 'V-Sync, motion blur, bloom, lens flares, depth of field, ambient occlusion, light shafts and dynamic shadows off: the Video menu settings that cost FPS without helping you read the ball.' }
        @{ Id = 'overwatch2'; Name = 'Overwatch 2'; Store = 'steam'; AppId = 2357570; Profile = 'config'
           ProfileName = 'Competitive (max FPS)'; Glyph = 0xE7FC; StoreList = 'Steam or Battle.net'
           Exe = 'Overwatch.exe'; Procs = @('Overwatch')
           Play = 'steam://rungameid/2357570'; PlayNative = 'battlenet://Pro'
           Cfg = @{ Root = 'documents'; Dir = 'Overwatch\Settings'; File = 'Settings_v0.ini'; Format = 'ini' }
           Desc = 'V-Sync, triple buffering, dynamic render scale, anti-aliasing, shadows, reflections and ambient occlusion off; effects, lighting, fog and model detail Low; NVIDIA Reflex on (NVIDIA cards). Textures and your frame rate cap stay as you set them.'
           Note = 'Overwatch can also sync settings from your Battle.net account. If a value comes back after you log in, apply the profile again with the game closed.' }
    )
}

# Apps before 4.3.6 don't define $gpBackupDir; fall back to the same folder.
function Get-GpBackupDir { if ($gpBackupDir) { return $gpBackupDir }; Join-Path $env:LOCALAPPDATA 'cali tweaks\game-profiles' }

function Get-EpicInstalls {
    $out = @{}
    $man = Join-Path $env:ProgramData 'Epic\EpicGamesLauncher\Data\Manifests'
    foreach ($f in @(Get-ChildItem -LiteralPath $man -Filter '*.item' -File -ErrorAction SilentlyContinue)) {
        try {
            $j = [IO.File]::ReadAllText($f.FullName) | ConvertFrom-Json
            foreach ($n in @($j.AppName, $j.MainGameAppName)) { if ($n -and $j.InstallLocation -and (Test-Path -LiteralPath $j.InstallLocation)) { $out[[string]$n] = [string]$j.InstallLocation } }
        } catch { }
    }
    $dat = Join-Path $env:ProgramData 'Epic\UnrealEngineLauncher\LauncherInstalled.dat'
    if (Test-Path -LiteralPath $dat) {
        try {
            foreach ($i in @(([IO.File]::ReadAllText($dat) | ConvertFrom-Json).InstallationList)) {
                if ($i.AppName -and -not $out.ContainsKey([string]$i.AppName) -and $i.InstallLocation -and (Test-Path -LiteralPath $i.InstallLocation)) { $out[[string]$i.AppName] = [string]$i.InstallLocation }
            }
        } catch { }
    }
    $out
}

function Get-SteamLibraries {
    $roots = @()
    foreach ($k in 'HKCU:\Software\Valve\Steam', 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam', 'HKLM:\SOFTWARE\Valve\Steam') {
        try { $p = Get-ItemProperty -LiteralPath $k -ErrorAction Stop; foreach ($v in @($p.SteamPath, $p.InstallPath)) { if ($v) { $roots += (([string]$v) -replace '/', '\') } } } catch { }
    }
    foreach ($pf in @(${env:ProgramFiles(x86)}, $env:ProgramFiles)) { if ($pf) { $roots += (Join-Path $pf 'Steam') } }
    foreach ($d in @(Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue)) { foreach ($n in 'SteamLibrary', 'Steam', 'Games\Steam', 'Games\SteamLibrary') { $roots += (Join-Path $d.Root $n) } }
    $libs = New-Object Collections.Generic.List[string]
    foreach ($root in $roots) {
        if (-not $root -or -not (Test-Path -LiteralPath (Join-Path $root 'steamapps'))) { continue }
        if (-not ($libs | Where-Object { $_ -ieq $root })) { $libs.Add($root) }
        foreach ($vdf in (Join-Path $root 'steamapps\libraryfolders.vdf'), (Join-Path $root 'config\libraryfolders.vdf')) {
            if (-not (Test-Path -LiteralPath $vdf)) { continue }
            foreach ($m in [regex]::Matches([IO.File]::ReadAllText($vdf), '"path"\s+"([^"]+)"', 'IgnoreCase')) {
                $p = $m.Groups[1].Value -replace '\\\\', '\'
                if ((Test-Path -LiteralPath (Join-Path $p 'steamapps')) -and -not ($libs | Where-Object { $_ -ieq $p })) { $libs.Add($p) }
            }
        }
    }
    @($libs)
}

# Name match that ignores case, spaces and punctuation ("ROB RUN" = "Rob Run" = "robrun").
function Get-GpKey([string]$s) { ([string]$s).ToLowerInvariant() -replace '[^a-z0-9]', '' }

# Steam: appmanifest by appid, then by game name, in every library; then a steamapps\common folder
# with the game's name. Any manifest whose folder exists counts (updating games included).
function Get-SteamInstall([int]$AppId, [string]$Name) {
    $key = Get-GpKey $Name
    $libs = @(Get-SteamLibraries)
    foreach ($lib in $libs) {
        $acf = Join-Path $lib "steamapps\appmanifest_$AppId.acf"
        if (-not (Test-Path -LiteralPath $acf)) { continue }
        $dir = [regex]::Match([IO.File]::ReadAllText($acf), '"installdir"\s+"([^"]+)"', 'IgnoreCase').Groups[1].Value
        if ($dir) { $p = Join-Path $lib "steamapps\common\$dir"; if (Test-Path -LiteralPath $p) { return $p } }
    }
    foreach ($lib in $libs) {
        foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $lib 'steamapps') -Filter 'appmanifest_*.acf' -File -ErrorAction SilentlyContinue)) {
            try {
                $t = [IO.File]::ReadAllText($f.FullName)
                $n = [regex]::Match($t, '"name"\s+"([^"]+)"', 'IgnoreCase').Groups[1].Value
                $dir = [regex]::Match($t, '"installdir"\s+"([^"]+)"', 'IgnoreCase').Groups[1].Value
                if ($dir -and ((Get-GpKey $n) -eq $key -or (Get-GpKey $dir) -eq $key)) {
                    $p = Join-Path $lib "steamapps\common\$dir"; if (Test-Path -LiteralPath $p) { return $p }
                }
            } catch { }
        }
        foreach ($d in @(Get-ChildItem -LiteralPath (Join-Path $lib 'steamapps\common') -Directory -ErrorAction SilentlyContinue)) {
            if ((Get-GpKey $d.Name) -eq $key) { return $d.FullName }
        }
    }
    $null
}

# Programs and Features: "Steam App <id>" keys and DisplayName matches (64-bit, 32-bit, per-user).
function Find-GameUninstall($Game) {
    $key = Get-GpKey $Game.Name
    foreach ($root in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall') {
        foreach ($p in @(Get-ItemProperty -Path "$root\*" -ErrorAction SilentlyContinue)) {
            $hit = ($Game.AppId -and $p.PSChildName -ieq "Steam App $($Game.AppId)") -or ($p.DisplayName -and (Get-GpKey $p.DisplayName) -eq $key)
            if (-not $hit) { continue }
            $loc = [string]$p.InstallLocation
            if (-not $loc -and $p.DisplayIcon) { $ico = ([string]$p.DisplayIcon -split ',')[0].Trim('"'); if ($ico -match '\.exe$') { $loc = Split-Path $ico } }
            if (-not $loc -or -not (Test-Path -LiteralPath $loc)) { $loc = $null }
            return @{ Path = $loc; Source = 'Programs and Features'; Steam = ($p.PSChildName -like 'Steam App *') }
        }
    }
    $null
}

# Start menu and desktop shortcuts: Steam's own .url shortcuts (Start Menu\Programs\Steam\<Game>.url,
# URL=steam://rungameid/<appid>) matched by appid or by name, then .lnk/.url files named like the game.
# A Steam shortcut's appid is then resolved to its install folder through appmanifest_<appid>.acf.
function Find-GameShortcut($Game) {
    $key = Get-GpKey $Game.Name
    $roots = @((Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs\Steam'), (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs\Steam'),
               (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'), (Join-Path $env:ProgramData 'Microsoft\Windows\Start Menu\Programs'),
               [Environment]::GetFolderPath('Desktop'), (Join-Path $env:PUBLIC 'Desktop'))
    foreach ($r in $roots) {
        if (-not $r -or -not (Test-Path -LiteralPath $r)) { continue }
        foreach ($f in @(Get-ChildItem -LiteralPath $r -Recurse -File -Include '*.url', '*.lnk' -ErrorAction SilentlyContinue)) {
            $nameHit = (Get-GpKey $f.BaseName) -eq $key
            if ($f.Extension -ieq '.url') {
                $url = ''
                try { $url = [regex]::Match([IO.File]::ReadAllText($f.FullName), '(?im)^\s*URL\s*=\s*(.+?)\s*$').Groups[1].Value } catch { }
                $m = [regex]::Match($url, '(?i)^steam://rungameid/(\d+)')
                $idHit = $m.Success -and $Game.AppId -and ([int64]$m.Groups[1].Value -eq [int64]$Game.AppId)
                if (-not ($nameHit -or $idHit)) { continue }
                if ($m.Success) {
                    $appid = [int]$m.Groups[1].Value
                    return @{ Path = (Get-SteamInstall $appid $Game.Name); Play = "steam://rungameid/$appid"; Source = 'Steam'; Steam = $false; AppId = $appid }
                }
                return @{ Path = $null; Play = $(if ($url) { $url } else { $f.FullName }); Source = 'Start menu shortcut'; Steam = $false }
            }
            if (-not $nameHit) { continue }
            $exe = $null
            try { $exe = (New-Object -ComObject WScript.Shell).CreateShortcut($f.FullName).TargetPath } catch { }
            $dir = $null; if ($exe -and $exe -match '(?i)\.exe$' -and (Test-Path -LiteralPath $exe)) { $dir = Split-Path $exe }
            return @{ Path = $dir; Exe = $(if ($dir) { $exe }); Play = $f.FullName; Source = 'Start menu shortcut'; Steam = $false }
        }
    }
    $null
}

# Microsoft Store / Xbox app packages.
function Find-GameAppx($Game) {
    $key = Get-GpKey $Game.Name
    try {
        foreach ($p in @(Get-AppxPackage -ErrorAction Stop)) {
            if ((Get-GpKey $p.Name) -like "*$key*") {
                return @{ Path = $p.InstallLocation; Play = "shell:AppsFolder\$($p.PackageFamilyName)!App"; Source = 'Microsoft Store'; Steam = $false }
            }
        }
    } catch { }
    $null
}

# A Unity game's own exe sits next to its <Name>_Data folder (launchers like the anti-cheat
# bootstrapper don't have one).
function Find-GameExe([string]$Dir, [string]$Rel) {
    if (-not $Dir) { return $null }
    if ($Rel) { $p = Join-Path $Dir $Rel; if (Test-Path -LiteralPath $p) { return $p } }
    foreach ($e in @(Get-ChildItem -LiteralPath $Dir -Filter '*.exe' -File -ErrorAction SilentlyContinue)) {
        if (Test-Path -LiteralPath (Join-Path $Dir ($e.BaseName + '_Data'))) { return $e.FullName }
    }
    $null
}

# Where a catalog game is installed: its store first, then Programs and Features, shortcuts, Store apps.
function Find-GameInstall($g) {
    if ($g.Store -eq 'epic') {
        if ($null -eq $script:GpEpic) { $script:GpEpic = Get-EpicInstalls }
        foreach ($k in @($script:GpEpic.Keys)) { if ($k -ieq $g.EpicApp) { return @{ Path = $script:GpEpic[$k]; Play = $g.Play; Source = 'Epic Games' } } }
    }
    if ($g.Store -eq 'steam') {
        $p = Get-SteamInstall $g.AppId $g.Name
        if ($p) { return @{ Path = $p; Play = $g.Play; Source = 'Steam' } }
    }
    foreach ($finder in 'Find-GameShortcut', 'Find-GameUninstall', 'Find-GameAppx') {
        $r = & $finder $g
        if (-not $r) { continue }
        if ($r.Steam -or -not $r.Play) { $r.Play = $g.Play }
        return $r
    }
    # Config-file games (Ubisoft Connect, Battle.net, EA app installs): their settings file proves it.
    if ($g.Cfg -and @(Get-GameCfgFiles $g).Count) {
        $play = $g.Play; if ($g.PlayNative) { $play = $g.PlayNative }
        return @{ Path = $null; Play = $play; Source = 'its settings file' }
    }
    $null
}

# The supported games installed on this PC, each with Path, Exe, Play, Source, Running and HasUndo.
# Detection is cached for 20 seconds so moving around the page stays quick.
function Get-InstalledGames {
    $now = [DateTime]::UtcNow
    if (-not $script:GpCache -or ($now - $script:GpCacheAt).TotalSeconds -gt 20) {
        $script:GpEpic = $null
        $found = @()
        foreach ($g in Get-GameCatalog) {
            $r = $null
            try { $r = Find-GameInstall $g } catch { }
            if (-not $r) { continue }
            $x = $g.Clone()
            $x.Path = $r.Path; $x.Play = $r.Play; $x.Source = $r.Source
            $x.Exe = $r.Exe; if (-not $x.Exe) { $x.Exe = Find-GameExe $r.Path $g.Exe }
            $found += $x
        }
        $script:GpCache = $found; $script:GpCacheAt = $now
    }
    foreach ($x in $script:GpCache) {
        $x.Running = $false
        if ($x.Exe) { $x.Running = [bool](Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($x.Exe)) -ErrorAction SilentlyContinue) }
        if (-not $x.Running -and $x.Procs) { $x.Running = Test-GameCfgRunning $x }
        $x.HasUndo = Test-Path -LiteralPath (Join-Path (Get-GpBackupDir) "$($x.Id).json")
        if ($x.Cfg) {
            $x.HasCfg = [bool]@(Get-GameCfgFiles $x).Count
            if (Test-Path -LiteralPath (Join-Path (Get-GameCfgBackupDir $x.Id) 'files.json')) { $x.HasUndo = $true }
        }
    }
    @($script:GpCache)
}

function Get-RegOriginal([string]$Path, [string]$Name, [string]$Kind) {
    $had = $false; $val = $null
    try { $p = Get-ItemProperty -LiteralPath $Path -Name $Name -ErrorAction Stop; $had = $true; $val = $p.$Name } catch { }
    @{ Path = $Path; Name = $Name; Kind = $Kind; Had = $had; Value = $val }
}

function Set-GameWinTweaks($Game) {
    if (-not $Game.Exe) { throw "Found $($Game.Name) ($($Game.Source)) but not its game folder, so the profile can't be applied yet. In Steam, check Manage > Browse local files, then open this page again." }
    if ($Game.Running) { throw "$($Game.Name) is open. Close it first, then apply the profile." }
    $exe = $Game.Exe; $name = [IO.Path]::GetFileName($exe)
    $gpu = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    $fso = 'HKCU:\Software\Microsoft\Windows NT\CurrentVersion\AppCompatFlags\Layers'
    $ifeo = "HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\$name\PerfOptions"
    $file = Join-Path (Get-GpBackupDir) "$($Game.Id).json"
    if (-not (Test-Path -LiteralPath $file)) {
        New-Item -ItemType Directory -Path (Get-GpBackupDir) -Force | Out-Null
        $orig = @((Get-RegOriginal $gpu $exe 'String'), (Get-RegOriginal $fso $exe 'String'), (Get-RegOriginal $ifeo 'CpuPriorityClass' 'DWord'))
        [IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject $orig -Depth 4))
        Write-Log '     Saved your current Windows settings for this game first (Undo puts them back).'
    }
    Write-Log "$($Game.Name): applying the $($Game.ProfileName) profile..."
    New-Item -Path $gpu -Force -ErrorAction SilentlyContinue | Out-Null
    Set-ItemProperty -LiteralPath $gpu -Name $exe -Value 'GpuPreference=2;' -Type String -Force
    Write-Log '     Graphics card: high performance'
    New-Item -Path $fso -Force -ErrorAction SilentlyContinue | Out-Null
    $cur = ''; try { $cur = [string](Get-ItemProperty -LiteralPath $fso -Name $exe -ErrorAction Stop).$exe } catch { }
    $flags = @(($cur -replace '^~\s*', '') -split '\s+' | Where-Object { $_ -and $_ -ne 'DISABLEDXMAXIMIZEDWINDOWEDMODE' }) + 'DISABLEDXMAXIMIZEDWINDOWEDMODE'
    Set-ItemProperty -LiteralPath $fso -Name $exe -Value ('~ ' + ($flags -join ' ')) -Type String -Force
    Write-Log '     Fullscreen optimizations: off'
    try {
        New-Item -Path $ifeo -Force -ErrorAction Stop | Out-Null
        Set-ItemProperty -LiteralPath $ifeo -Name 'CpuPriorityClass' -Value 3 -Type DWord -Force
        Write-Log '     CPU priority: high'
    } catch { Write-Log "     CPU priority: skipped ($($_.Exception.Message))" }
    Write-Log "$($Game.Name) profile applied. Press Play to start the game."
}

function Invoke-GameProfile([string]$GameId) {
    $g = @(Get-InstalledGames | Where-Object { $_.Id -eq $GameId }) | Select-Object -First 1
    if (-not $g) { throw 'That game is not installed on this PC.' }
    if ($g.Profile -eq 'fortnite-ini') { Set-FortniteCompetitive }
    elseif ($g.Profile -eq 'config') { Set-GameCfgProfile $g }
    else { Set-GameWinTweaks $g }
}

function Invoke-PremiumAction([string]$Id) {
    if ($Id -like 'gpuclean-full|*' -or $Id -like 'gpuclean-remove|*') { Invoke-GcPremium $Id; return $true }   # gpuclean hook
    if ($Id -eq 'fn-competitive')  { Set-FortniteCompetitive; $sync.After['recheck'] = $true; return $true }
    if ($Id -like 'gp-apply:*')    { Invoke-GameProfile $Id.Substring(9); $sync.After['recheck'] = $true; return $true }
    if ($Id -like 'gp-restore:*' -and $Id.Substring(11) -match '^[a-z0-9-]+$' -and (Test-Path -LiteralPath (Join-Path (Get-GameCfgBackupDir $Id.Substring(11)) 'files.json'))) {
        Restore-GameCfg $Id.Substring(11); $sync.After['recheck'] = $true; return $true
    }
    if ($Id -like 'uninstall|*') {
        $rest = $Id.Substring($Id.IndexOf('|') + 1)
        $kind = $rest.Substring(0, $rest.IndexOf('|')); $target = $rest.Substring($rest.IndexOf('|') + 1)
        if ($kind -eq 'appx') {
            Write-Log 'Removing the app...'
            @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.PackageFullName -eq $target }) | Remove-AppxPackage -ErrorAction Stop
            Write-Log 'App removed.'
            $sync.After['recheck'] = $true
        } else {
            $cmd = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($target))
            Write-Log "Opening the program's own uninstaller..."
            Start-Process -FilePath cmd.exe -ArgumentList ('/c ' + $cmd)
            Write-Log 'Follow the steps in the uninstaller, then use Check my PC again.'
        }
        return $true
    }
    if ($Id -eq 'uninstall-rec') {
        $present = @()
        foreach ($r in $DebloatRules) { foreach ($p in @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.Name -like $r.Pat })) { $present += $p } }
        $present = @($present | Sort-Object PackageFullName -Unique)
        $sync.Phase = 'Removing'; $sync.Total = [math]::Max(1, $present.Count); $sync.Current = 0
        foreach ($p in $present) {
            $sync.CurrentName = (Get-AppxDisplayName $p)
            Write-Log "Removing $($p.Name)..."
            try { $p | Remove-AppxPackage -ErrorAction Stop; $sync.Ok++ } catch { [void]$sync.Failed.Add("$($p.Name): $($_.Exception.Message)"); Write-Log "     FAILED: $($_.Exception.Message)" }
            $sync.Current++
        }
        Write-Log ('Removed {0} app(s).' -f $sync.Ok)
        $sync.After['recheck'] = $true
        return $true
    }
    # A batch of apps ticked on the Remove apps page: "kind b64(target) b64(name)" lines.
    if ($Id -like 'uninstall-multi|*') {
        $lines = @([Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($Id.Substring($Id.IndexOf('|') + 1))) -split "`n" | Where-Object { $_ })
        $sync.Phase = 'Removing'; $sync.Total = [math]::Max(1, $lines.Count); $sync.Current = 0
        foreach ($ln in $lines) {
            $f = $ln -split ' '
            $kind = $f[0]
            $target = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($f[1]))
            $name = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($f[2]))
            $sync.CurrentName = $name
            try {
                if ($kind -eq 'appx') {
                    @(Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.PackageFullName -eq $target }) | Remove-AppxPackage -ErrorAction Stop
                    Write-Log "Removed $name."
                } else {
                    Start-Process -FilePath cmd.exe -ArgumentList ('/c ' + $target)
                    Write-Log "Opened the uninstaller for $name."
                }
                $sync.Ok++
            } catch { [void]$sync.Failed.Add("$name`: $($_.Exception.Message)"); Write-Log "     FAILED: $name" }
            $sync.Current++
        }
        Write-Log ('Removed {0} app(s).' -f $sync.Ok)
        $sync.After['recheck'] = $true
        return $true
    }
    switch ($Id) {
        'clean-temp'       { Write-Log 'Cleaning temporary files...'; Clear-TempFiles }
        'flush-dns'        { Clear-DnsClientCache; Write-Log 'DNS cache cleared.' }
        'restart-explorer' { Stop-Process -Name explorer -Force; Write-Log 'Explorer restarted.' }
        'discord-clean'    { Write-Log 'Cleaning up Discord...'; Clear-DiscordJunk }
        'nv-shader-cache'  { Clear-NvShaderCache; $sync.Nvidia = Get-NvidiaInfo }
        'nv-leftovers'     { Clear-NvLeftovers; $sync.Nvidia = Get-NvidiaInfo }
        default { return $false }
    }
    $true
}

# Startup apps: one switch per app that starts with Windows (the Startup page).
function Get-PackDynamicTweaks {
    $list = @()
    foreach ($e in Get-StartupEntries) {
        $id = 'startup-' + (($e.Approved.Substring(0, 4) + ($e.Approved -replace '^.*\\', '') + $e.Value) -replace '[^A-Za-z0-9]', '').ToLower()
        $list += @{ Id = $id; Cat = 'Startup'; Kind = 'startup'; Name = $e.Name; Desc = $e.Command; Level = $e.Scope; Rec = $false; Startup = $e }
    }
    $list
}

# --- Audio (4.4.1): vendor sound overlays, unused sound devices --------------------------------
# Nahimic (A-Volute), ASUS Sonic Studio / Sonic Radar, SteelSeries Sonar: their background services and
# startup entries are stopped / disabled. Drivers and the sound effects packages stay installed.
$audioOverlayRe = 'Nahimic|A-Volute|Sonic ?Studio|Sonic ?Radar|SonicSuite|SteelSeries ?Sonar'
$audioOverlayFile = Join-Path $env:LOCALAPPDATA 'cali tweaks\audio-overlays-previous.json'
function Get-AudioOverlayServices {
    @(Get-CimInstance Win32_Service -ErrorAction SilentlyContinue | Where-Object { "$($_.Name) $($_.DisplayName) $($_.PathName)" -match $audioOverlayRe })
}
function Get-AudioOverlayStartup { @(Get-StartupEntries | Where-Object { "$($_.Name) $($_.Command)" -match $audioOverlayRe }) }
function Test-AudioOverlaysPresent { (@(Get-AudioOverlayServices).Count + @(Get-AudioOverlayStartup).Count) -gt 0 }
function Test-AudioOverlaysOff {
    foreach ($s in Get-AudioOverlayServices) { if ($s.StartMode -ne 'Disabled') { return $false } }
    foreach ($e in Get-AudioOverlayStartup) { if (Test-StartupEnabled $e) { return $false } }
    $true
}
function Disable-AudioOverlays {
    $prev = @{ services = @{}; startup = @() }
    try { $j = Get-Content -LiteralPath $audioOverlayFile -Raw -ErrorAction Stop | ConvertFrom-Json; foreach ($p in $j.services.PSObject.Properties) { $prev.services[$p.Name] = $p.Value }; $prev.startup = @($j.startup) } catch { }
    foreach ($s in Get-AudioOverlayServices) {
        if ($s.StartMode -eq 'Disabled') { continue }
        if (-not $prev.services.ContainsKey($s.Name)) { $prev.services[$s.Name] = [string]$s.StartMode }
        Stop-Service -Name $s.Name -Force -ErrorAction SilentlyContinue
        Set-Service -Name $s.Name -StartupType Disabled
        Write-Log "     Stopped and disabled: $($s.DisplayName)"
    }
    foreach ($e in Get-AudioOverlayStartup) {
        if (-not (Test-StartupEnabled $e)) { continue }
        Set-StartupEnabled $e $false
        if ($prev.startup -notcontains $e.Value) { $prev.startup += $e.Value }
        Write-Log "     Startup off: $($e.Name)"
    }
    $dir = Split-Path $audioOverlayFile -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [IO.File]::WriteAllText($audioOverlayFile, ($prev | ConvertTo-Json -Depth 4 -Compress), [Text.Encoding]::ASCII)
}
function Enable-AudioOverlays {
    $prev = $null
    try { $prev = Get-Content -LiteralPath $audioOverlayFile -Raw -ErrorAction Stop | ConvertFrom-Json } catch { }
    foreach ($s in Get-AudioOverlayServices) {
        $mode = 'Automatic'
        if ($prev -and $prev.services -and $prev.services.($s.Name)) { $mode = [string]$prev.services.($s.Name) }
        $type = switch -Regex ($mode) { '^Auto' { 'Automatic' } '^Manual' { 'Manual' } '^Disabled' { 'Disabled' } default { 'Automatic' } }
        if ($s.StartMode -eq 'Disabled' -and $type -ne 'Disabled') { Set-Service -Name $s.Name -StartupType $type; if ($type -eq 'Automatic') { Start-Service -Name $s.Name -ErrorAction SilentlyContinue } }
    }
    $names = if ($prev) { @($prev.startup) } else { @() }
    foreach ($e in Get-AudioOverlayStartup) { if (-not $prev -or $names -contains $e.Value) { Set-StartupEnabled $e $true } }
    Remove-Item -LiteralPath $audioOverlayFile -Force -ErrorAction SilentlyContinue
}

# Unused sound devices: every active playback / recording device that is not a default one (and not
# Bluetooth, which comes and goes) is disabled like "Disable" in the Sound control panel. The list is
# saved so Off re-enables exactly those. Uses the free pack's RgfAudio helper.
$audioUnusedFile = Join-Path $env:LOCALAPPDATA 'cali tweaks\audio-unused-devices.json'
function Get-AudioUnusedCandidates {
    Initialize-AudioNative
    $keep = @(foreach ($flow in 0, 1) { foreach ($role in 0, 1, 2) { [RgfAudio]::DefaultId($flow, $role) } }) | Where-Object { $_ }
    foreach ($flow in 0, 1) {
        foreach ($id in @([RgfAudio]::ActiveIds($flow))) {
            if ($keep -contains $id) { continue }
            $name = [string][RgfAudio]::FriendlyName($id)
            if ($name -match 'Bluetooth|Hands-?Free|AirPods|Buds') { continue }
            @{ Id = $id; Name = $name; Flow = $flow }
        }
    }
}
function Test-AudioUnusedOff {
    if (-not (Test-Path -LiteralPath $audioUnusedFile)) { return $false }
    @(Get-AudioUnusedCandidates).Count -eq 0
}
function Disable-AudioUnused {
    $saved = @()
    try { $saved = @((Get-Content -LiteralPath $audioUnusedFile -Raw -ErrorAction Stop | ConvertFrom-Json).ids) } catch { }
    $dir = Split-Path $audioUnusedFile -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    foreach ($d in @(Get-AudioUnusedCandidates)) {
        if ($saved -notcontains $d.Id) { $saved += $d.Id }
        [IO.File]::WriteAllText($audioUnusedFile, (@{ ids = @($saved) } | ConvertTo-Json -Compress), [Text.Encoding]::ASCII)
        [RgfAudio]::SetVisible($d.Id, $false)
        Write-Log "     Disabled: $($d.Name)"
    }
    if (-not (Test-Path -LiteralPath $audioUnusedFile)) { [IO.File]::WriteAllText($audioUnusedFile, '{"ids":[]}', [Text.Encoding]::ASCII) }
}
function Enable-AudioUnused {
    $saved = @()
    try { $saved = @((Get-Content -LiteralPath $audioUnusedFile -Raw -ErrorAction Stop | ConvertFrom-Json).ids) } catch { }
    if ($saved.Count) { Initialize-AudioNative }
    foreach ($id in $saved) { try { [RgfAudio]::SetVisible([string]$id, $true) } catch { Write-Log "     Could not enable a sound device: $($_.Exception.Message)" } }
    Remove-Item -LiteralPath $audioUnusedFile -Force -ErrorAction SilentlyContinue
}

# --- Device Manager (23 Nov 2026): unused system devices -----------------------------------------
# Software and legacy devices a gaming PC never uses, matched by stable instance IDs and only when present:
# Microsoft Kernel Debug Network Adapter (ROOT\KDNIC, skipped while kernel debugging is on), System speaker
# (ACPI\PNP0800, the motherboard beeper), Composite Bus Enumerator (ROOT\COMPOSITEBUS, phones/cameras over
# Wi-Fi or Bluetooth MTP) and Remote Desktop Device Redirector Bus (ROOT\RDPBUS, only while Remote Desktop
# into this PC is off). Devices already disabled are left alone. The instance IDs this switch disabled are
# saved, and Off enables exactly those again.
$devmgrFile = Join-Path $env:LOCALAPPDATA 'cali tweaks\devmgr-disabled.json'
function Get-DevmgrCandidates {
    $patterns = @('ROOT\COMPOSITEBUS\*', 'ACPI\PNP0800\*')
    $boot = [string](Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control' -Name SystemStartOptions -ErrorAction SilentlyContinue).SystemStartOptions
    if ($boot -notmatch '(^|\s)DEBUG(\s|=|$)') { $patterns += 'ROOT\KDNIC\*' }
    $rdp = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server' -Name fDenyTSConnections -ErrorAction SilentlyContinue).fDenyTSConnections
    if ($rdp -ne 0) { $patterns += 'ROOT\RDPBUS\*' }
    @(Get-PnpDevice -PresentOnly -Class System, Net -ErrorAction SilentlyContinue | Where-Object {
        $id = [string]$_.InstanceId
        @($patterns | Where-Object { $id -like $_ }).Count -gt 0
    })
}
function Read-DevmgrSaved {
    $s = @{ ids = @(); skip = @() }
    try { $j = Get-Content -LiteralPath $devmgrFile -Raw -ErrorAction Stop | ConvertFrom-Json; $s.ids = @($j.ids | Where-Object { $_ }); $s.skip = @($j.skip | Where-Object { $_ }) } catch { }
    $s
}
function Save-DevmgrSaved($Saved) {
    $dir = Split-Path $devmgrFile -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [IO.File]::WriteAllText($devmgrFile, (@{ ids = @($Saved.ids); skip = @($Saved.skip) } | ConvertTo-Json -Compress), [Text.Encoding]::ASCII)
}
function Test-DevmgrUnusedOff {
    if (-not (Test-Path -LiteralPath $devmgrFile)) { return $false }
    $skip = @((Read-DevmgrSaved).skip)
    foreach ($d in Get-DevmgrCandidates) {
        if ($skip -contains [string]$d.InstanceId) { continue }
        if ([int]$d.ConfigManagerErrorCode -ne 22) { return $false }   # 22 = disabled in Device Manager
    }
    $true
}
function Disable-DevmgrUnused {
    $saved = Read-DevmgrSaved
    Save-DevmgrSaved $saved
    foreach ($d in Get-DevmgrCandidates) {
        $id = [string]$d.InstanceId
        if ([int]$d.ConfigManagerErrorCode -eq 22) { continue }   # already disabled (by you or by us): leave it
        if ($saved.ids -notcontains $id) { $saved.ids += $id }
        Save-DevmgrSaved $saved   # saved before disabling, so Off can always undo it
        try {
            Disable-PnpDevice -InstanceId $id -Confirm:$false -ErrorAction Stop
            Write-Log "     Disabled: $($d.FriendlyName)"
        } catch {
            $saved.ids = @($saved.ids | Where-Object { $_ -ne $id })
            if ($saved.skip -notcontains $id) { $saved.skip += $id }
            Save-DevmgrSaved $saved
            Write-Log "     Windows would not disable $($d.FriendlyName): $($_.Exception.Message)"
        }
    }
}
function Enable-DevmgrUnused {
    $ids = @()
    try { $ids = @((Get-Content -LiteralPath $devmgrFile -Raw -ErrorAction Stop | ConvertFrom-Json).ids | Where-Object { $_ }) } catch { }
    foreach ($id in $ids) {
        $d = Get-PnpDevice -InstanceId ([string]$id) -ErrorAction SilentlyContinue
        if (-not $d -or [int]$d.ConfigManagerErrorCode -ne 22) { continue }
        try {
            Enable-PnpDevice -InstanceId ([string]$id) -Confirm:$false -ErrorAction Stop
            Write-Log "     Enabled again: $($d.FriendlyName)"
        } catch { Write-Log "     Could not enable $($d.FriendlyName): $($_.Exception.Message)" }
    }
    Remove-Item -LiteralPath $devmgrFile -Force -ErrorAction SilentlyContinue
}

# --- Services Windows locks -----------------------------------------------------------------
# Windows 11 refuses to change how some services start, even for an administrator:
# "sc config" ends with "ChangeServiceConfig FAILED 5: Access is denied" (e.g. embeddedmode on
# 23H2). Such a service is remembered for this Windows build so its switch shows as unavailable
# with a plain message instead of failing on every apply. A Windows update clears the list, so a
# build that unlocks the service is picked up.
$svcLockedFile = Join-Path $env:LOCALAPPDATA 'cali tweaks\svc-locked.json'

function Get-SvcBuild {
    try { [string](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop).CurrentBuild } catch { '' }
}

function Read-SvcLocked {
    if (-not (Test-Path -LiteralPath $svcLockedFile)) { return @() }
    try {
        $o = Get-Content -LiteralPath $svcLockedFile -Raw | ConvertFrom-Json
        if ([string]$o.build -ne (Get-SvcBuild)) { return @() }
        @($o.names | Where-Object { $_ })
    } catch { @() }
}

function Add-SvcLocked([string]$Name) {
    try {
        $names = @(@(Read-SvcLocked) + $Name | Sort-Object -Unique)
        $dir = Split-Path $svcLockedFile -Parent
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
        @{ build = (Get-SvcBuild); names = $names } | ConvertTo-Json -Depth 3 | Set-Content -LiteralPath $svcLockedFile -Encoding UTF8
    } catch { }
}

# $true when the service exists and Windows hasn't refused to change it on this build.
function Test-SvcUsable([string]$Name) {
    [bool](Get-Service -Name $Name -ErrorAction SilentlyContinue) -and (@(Read-SvcLocked) -notcontains $Name)
}

# Sets a service's start type. Returns $false (and remembers the service) when Windows locks it;
# any other failure is still reported.
function Set-SvcLockable([string]$Name, [string]$Mode) {
    $ErrorActionPreference = 'Continue'
    $out = sc.exe config $Name start= $Mode 2>&1
    if ($LASTEXITCODE -eq 0) { return $true }
    if ($LASTEXITCODE -eq 5) {
        Add-SvcLocked $Name
        Write-Log '     Windows locks this service on this PC, so it was left as it is. It only starts when something needs it.'
        return $false
    }
    throw "$Name`: $(($out | Out-String).Trim())"
}

# --- Interrupts (23 Nov 2026): GPU / USB interrupt affinity, GPU MSI mode ---------------------------
# BEGIN rgf21-irq-affinity
# Microsoft "Interrupt Affinity": Enum\<device>\Device Parameters\Interrupt Management\Affinity Policy,
# DevicePolicy 4 = IrqPolicySpecifiedProcessors, AssignmentSetOverride = KAFFINITY mask (REG_BINARY, 8 bytes,
# little endian). Only on PCs with one processor group (64 or fewer logical CPUs), 4+ physical cores and no VM.
# The core that holds CPU 0 (and its SMT sibling) is never used; on hybrid Intel CPUs only P-cores are used.
# The previous values are saved once to %LOCALAPPDATA%\cali tweaks\irq-<kind>-previous.json; Revert puts them
# back exactly and deletes the Affinity Policy key when it did not exist before.
$irqCpuCs = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class RgfCpuTopo {
    [DllImport("kernel32.dll", SetLastError = true)]
    static extern bool GetLogicalProcessorInformationEx(int relation, IntPtr buffer, ref int length);
    [DllImport("kernel32.dll")]
    static extern ushort GetActiveProcessorGroupCount();
    public static int GroupCount() { return GetActiveProcessorGroupCount(); }
    // One row per physical core: { group, mask, efficiency class, flags (1 = SMT) }
    public static List<ulong[]> Cores() {
        List<ulong[]> list = new List<ulong[]>();
        int len = 0;
        GetLogicalProcessorInformationEx(0, IntPtr.Zero, ref len);
        if (len <= 0) return list;
        IntPtr buf = Marshal.AllocHGlobal(len);
        try {
            if (!GetLogicalProcessorInformationEx(0, buf, ref len)) return list;
            int off = 0;
            while (off + 8 <= len) {
                IntPtr p = new IntPtr(buf.ToInt64() + off);
                int rel = Marshal.ReadInt32(p, 0);
                int size = Marshal.ReadInt32(p, 4);
                if (size <= 0) break;
                if (rel == 0) {
                    ulong flags = Marshal.ReadByte(p, 8);
                    ulong eff = Marshal.ReadByte(p, 9);
                    int groups = (ushort)Marshal.ReadInt16(p, 30);
                    for (int g = 0; g < groups; g++) {
                        ulong mask = (ulong)Marshal.ReadInt64(p, 32 + g * 16);
                        ulong grp = (ushort)Marshal.ReadInt16(p, 40 + g * 16);
                        list.Add(new ulong[] { grp, mask, eff, flags });
                    }
                }
                off += size;
            }
        } finally { Marshal.FreeHGlobal(buf); }
        return list;
    }
}
'@
function Initialize-IrqNative { if (-not ('RgfCpuTopo' -as [type])) { if (Get-Command Add-RgfType -ErrorAction SilentlyContinue) { Add-RgfType $irqCpuCs 'RgfCpuTopo' } else { Add-Type -TypeDefinition $irqCpuCs } } }

# Physical cores of processor group 0, sorted by their first logical CPU. Empty when unsure (2+ groups, error).
function Get-IrqCores {
    if ($null -ne $script:irqCores) { return $script:irqCores }
    $list = @()
    try {
        Initialize-IrqNative
        if ([RgfCpuTopo]::GroupCount() -eq 1) {
            $list = @(foreach ($c in [RgfCpuTopo]::Cores()) {
                $mask = [uint64]$c[1]; $first = -1; $n = 0
                for ($i = 0; $i -lt 64; $i++) { if ((($mask -shr $i) -band 1) -eq 1) { $n++; if ($first -lt 0) { $first = $i } } }
                if ([uint64]$c[0] -eq 0 -and $first -ge 0) { [pscustomobject]@{ First = $first; Mask = $mask; Eff = [int]$c[2]; Threads = $n } }
            }) | Sort-Object First
        }
    } catch { $list = @() }
    $script:irqCores = @($list)
    $script:irqCores
}

# Which logical CPU the GPU and the mouse/keyboard USB controller get (-1 = none, Why = the reason).
function Get-IrqPlan {
    if ($script:irqPlan) { return $script:irqPlan }
    $plan = @{ Gpu = -1; Usb = -1; Why = '' }
    $cores = @(Get-IrqCores)
    if ((Get-HardwareFacts).IsVm) { $plan.Why = 'This is a virtual machine.' }
    elseif ($cores.Count -lt 4) { $plan.Why = 'Needs a CPU with 4 or more cores and 64 or fewer threads.' }
    else {
        $rest = @($cores | Where-Object { (([uint64]$_.Mask) -band 1) -eq 0 })
        $top = ($rest | Measure-Object -Property Eff -Maximum).Maximum
        $fast = @($rest | Where-Object { $_.Eff -eq $top })
        if ($fast.Count -ge 1) { $plan.Gpu = $fast[0].First }
        if ($fast.Count -ge 2) { $plan.Usb = $fast[1].First }
    }
    $script:irqPlan = $plan
    $plan
}

# Working PCI graphics cards (on laptops with two GPUs: both).
function Get-IrqGpus { @(Get-PresentDevices | Where-Object { $_.Class -eq 'Display' -and $_.InstanceId -like 'PCI\*' -and $_.Status -eq 'OK' }) }

# The PCI USB controllers your mouse and keyboard are plugged into (walks up the device tree).
function Get-IrqUsbControllers {
    if ($null -ne $script:irqUsb) { return $script:irqUsb }
    $found = @{}
    foreach ($d in Get-PresentDevices | Where-Object { 'Mouse', 'Keyboard' -contains $_.Class }) {
        $id = [string]$d.InstanceId
        for ($n = 0; $n -lt 15 -and $id; $n++) {
            if ($id -like 'PCI\*') { $found[$id] = $true; break }
            $id = [string](Get-PnpDeviceProperty -InstanceId $id -KeyName 'DEVPKEY_Device_Parent' -ErrorAction SilentlyContinue).Data
        }
    }
    $script:irqUsb = @(Get-PresentDevices | Where-Object { $found.ContainsKey([string]$_.InstanceId) -and $_.Class -eq 'USB' -and $_.Status -eq 'OK' })
    $script:irqUsb
}

# True when the PCI device can use MSI or MSI-X (DEVPKEY_PciDevice_InterruptSupport: 2 = MSI, 4 = MSI-X).
function Test-IrqMsiCapable([string]$InstanceId) {
    $p = Get-PnpDeviceProperty -InstanceId $InstanceId -KeyName 'DEVPKEY_PciDevice_InterruptSupport' -ErrorAction SilentlyContinue
    [bool]($p -and $null -ne $p.Data -and (([int]$p.Data) -band 6))
}

function Get-IrqBackupFile([string]$Kind) { Join-Path $env:LOCALAPPDATA "cali tweaks\irq-$Kind-previous.json" }
function Get-IrqPolicyKey([string]$InstanceId) { "HKLM:\SYSTEM\CurrentControlSet\Enum\$InstanceId\Device Parameters\Interrupt Management\Affinity Policy" }

function Read-IrqBackup([string]$Kind) {
    $file = Get-IrqBackupFile $Kind
    if (-not (Test-Path -LiteralPath $file)) { return @() }
    $j = Get-Content -LiteralPath $file -Raw | ConvertFrom-Json
    @(foreach ($x in $j) { $x })
}

function Get-IrqValue([string]$Key, [string]$Name) {
    $o = [ordered]@{ N = $Name; Had = $false; Kind = ''; Value = $null }
    if (Test-Path -LiteralPath $Key) {
        $k = Get-Item -LiteralPath $Key
        if ($k.GetValueNames() -contains $Name) {
            $o.Had = $true; $o.Kind = [string]$k.GetValueKind($Name); $v = $k.GetValue($Name)
            if ($v -is [byte[]]) { $o.Value = [Convert]::ToBase64String($v) } else { $o.Value = $v }
        }
    }
    $o
}

# Pins the interrupts of $Devices to logical CPU $Cpu. Saves the old values first (once).
function Set-IrqAffinity([string]$Kind, $Devices, [int]$Cpu) {
    $Devices = @($Devices)
    if ($Cpu -lt 1) { throw "No safe CPU core for this on this PC ($((Get-IrqPlan).Why)), so nothing was changed." }
    if (-not $Devices) { throw 'No matching device was found, so nothing was changed.' }
    $mask = [BitConverter]::GetBytes(([uint64]1) -shl $Cpu)
    $set = [Convert]::ToBase64String($mask)
    $saved = @(Read-IrqBackup $Kind)
    $ids = @($Devices | ForEach-Object { [string]$_.InstanceId })
    $all = @($saved | Where-Object { $ids -notcontains [string]$_.Id })
    foreach ($d in $Devices) {
        $key = Get-IrqPolicyKey $d.InstanceId
        $old = @($saved | Where-Object { [string]$_.Id -eq [string]$d.InstanceId }) | Select-Object -First 1
        if ($old) { $vals = @($old.Values); $existed = [bool]$old.KeyExisted }
        else { $vals = @((Get-IrqValue $key 'DevicePolicy'), (Get-IrqValue $key 'AssignmentSetOverride')); $existed = [bool](Test-Path -LiteralPath $key) }
        $all += [pscustomobject][ordered]@{ Id = [string]$d.InstanceId; Name = [string]$d.FriendlyName; KeyExisted = $existed; Values = $vals; Set = $set; Cpu = $Cpu }
    }
    $file = Get-IrqBackupFile $Kind
    New-Item -ItemType Directory -Path (Split-Path $file) -Force | Out-Null
    [IO.File]::WriteAllText($file, (ConvertTo-Json -InputObject @($all) -Depth 6))
    foreach ($d in $Devices) {
        $key = Get-IrqPolicyKey $d.InstanceId
        if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
        New-ItemProperty -LiteralPath $key -Name 'DevicePolicy' -Value 4 -PropertyType DWord -Force | Out-Null
        New-ItemProperty -LiteralPath $key -Name 'AssignmentSetOverride' -Value ([byte[]]$mask) -PropertyType Binary -Force | Out-Null
        Write-Log "     $($d.FriendlyName): interrupts on CPU $Cpu"
    }
}

# True when every saved device that is still here has exactly the values this tweak set.
function Test-IrqAffinity([string]$Kind) {
    try { $saved = @(Read-IrqBackup $Kind) } catch { return $false }
    if (-not $saved) { return $false }
    $present = @(Get-PresentDevices | ForEach-Object { [string]$_.InstanceId })
    $hit = 0
    foreach ($e in $saved) {
        if ($present -notcontains [string]$e.Id) { continue }
        $key = Get-IrqPolicyKey $e.Id
        if (-not (Test-Path -LiteralPath $key)) { return $false }
        $k = Get-Item -LiteralPath $key
        if ($k.GetValueNames() -notcontains 'DevicePolicy' -or $k.GetValueNames() -notcontains 'AssignmentSetOverride') { return $false }
        if ([int]$k.GetValue('DevicePolicy') -ne 4) { return $false }
        $v = $k.GetValue('AssignmentSetOverride')
        if ($v -isnot [byte[]] -or [Convert]::ToBase64String($v) -ne [string]$e.Set) { return $false }
        $hit++
    }
    $hit -gt 0
}

# Puts back exactly what was there before (deletes the Affinity Policy key if it did not exist).
function Restore-IrqAffinity([string]$Kind) {
    $file = Get-IrqBackupFile $Kind
    if (-not (Test-Path -LiteralPath $file)) { return }
    foreach ($e in @(Read-IrqBackup $Kind)) {
        $key = Get-IrqPolicyKey $e.Id
        if (-not (Test-Path -LiteralPath (Split-Path (Split-Path $key)))) { continue }   # device gone from Windows
        if (-not [bool]$e.KeyExisted) {
            if (Test-Path -LiteralPath $key) { Remove-Item -LiteralPath $key -Recurse -Force }
        } else {
            foreach ($v in @($e.Values)) {
                if ([bool]$v.Had) {
                    $val = $v.Value
                    if ([string]$v.Kind -eq 'Binary') { $val = [byte[]][Convert]::FromBase64String([string]$v.Value) }
                    if (-not (Test-Path -LiteralPath $key)) { New-Item -Path $key -Force | Out-Null }
                    New-ItemProperty -LiteralPath $key -Name $v.N -Value $val -PropertyType ([string]$v.Kind) -Force | Out-Null
                } elseif (Test-Path -LiteralPath $key) { Remove-ItemProperty -LiteralPath $key -Name $v.N -ErrorAction SilentlyContinue }
            }
        }
        Write-Log "     $($e.Name): interrupts back to the Windows setting"
    }
    Remove-Item -LiteralPath $file -Force
}

# Details panel: which devices and which CPU.
function Get-IrqLive([string]$Kind) {
    $plan = Get-IrqPlan
    if ($Kind -eq 'gpu') { $devs = Get-IrqGpus; $cpu = $plan.Gpu } else { $devs = Get-IrqUsbControllers; $cpu = $plan.Usb }
    $cores = @(Get-IrqCores)
    $hybrid = @($cores | Select-Object -ExpandProperty Eff -Unique).Count -gt 1
    if ($cpu -lt 1) { return "Not used on this PC: $($plan.Why)" }
    "Chosen CPU: $cpu (logical processor number; CPU 0 and its twin thread are never used$(if ($hybrid) { '; P-cores only' }))"
    foreach ($d in @($devs)) { "Device: $($d.FriendlyName)" }
}
# END rgf21-irq-affinity

# --- USB host controllers (xHCI), 23 Nov 2026 ------------------------------------------------------
# BEGIN rgf21-xhci
# Windows' own USB 3 drivers (USBXHCI = the controller, USBHUB3 = root and external hubs) are KMDF drivers:
# Device Manager's "Allow the computer to turn off this device to save power" is their
# Device Parameters\WDF\IdleInWorkingState (0 = never idles). Devices on any other driver are left alone.
function Get-XhciIdleKeys {
    if ($null -ne $script:xhciKeys) { return $script:xhciKeys }
    $keys = @()
    foreach ($d in Get-PresentDevices | Where-Object { $_.Class -eq 'USB' -and $_.Status -eq 'OK' -and ($_.InstanceId -like 'PCI\*' -or $_.InstanceId -like 'USB\*') }) {
        $base = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)"
        $svc = [string](Get-RegValue $base 'Service')
        if (('USBXHCI', 'USBHUB3' -contains $svc) -and (Test-Path -LiteralPath "$base\Device Parameters")) { $keys += "$base\Device Parameters\WDF" }
    }
    $script:xhciKeys = @($keys)
    $script:xhciKeys
}

# Details panel: each USB controller, its driver and whether it uses MSI interrupts (status only).
function Get-XhciLive {
    foreach ($d in Get-PresentDevices | Where-Object { $_.Class -eq 'USB' -and $_.InstanceId -like 'PCI\*' }) {
        $svc = [string](Get-RegValue "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)" 'Service')
        $mode = 'unknown'
        try {
            $wid = ([string]$d.InstanceId) -replace '\\', '\\'
            $irqs = @(Get-CimInstance -Query "ASSOCIATORS OF {Win32_PnPEntity.DeviceID='$wid'} WHERE ResultClass = Win32_IRQResource" -ErrorAction Stop)
            if ($irqs.Count) {
                $msi = @($irqs | Where-Object { [double]$_.IRQNumber -lt 0 -or [double]$_.IRQNumber -gt 255 }).Count
                $mode = $(if ($msi) { "MSI, $msi message(s)" } else { 'line-based IRQ (old style)' })
            }
        } catch { }
        "$($d.FriendlyName) (driver $(if ($svc) { $svc } else { 'none' })): interrupts $mode"
    }
}
# END rgf21-xhci

# --- Startup: lower background apps and services (23 Nov 2026) -------------------------------------
# BEGIN rgf21-startup-lower
# Two parts, both undone exactly by Disable-StartupLowering:
# 1. Image File Execution Options\<exe>\PerfOptions CpuPriorityClass / IoPriority for a vetted list of
#    background helpers (updaters, telemetry, sync, vendor lighting). Windows applies these every time
#    the program starts. CpuPriorityClass 1 = Idle, 5 = Below normal; IoPriority 0 = Very low, 1 = Low.
#    Only programs found on this PC, and never one whose PerfOptions someone else already set.
# 2. Scheduled task \RGF21\RGF21 Lower Background (SYSTEM, highest, hidden, 60 s after startup and after
#    sign-in) runs %ProgramData%\RGF21\lower-background.ps1 (folder: SYSTEM/Administrators only, Users
#    read). It lowers the same programs if they are already running at Normal priority, plus the svchost
#    processes that host only telemetry/maintenance services (svchost.exe itself never gets IFEO).
# 3. Third-party updater services and telemetry that start Automatically are moved to Automatic (Delayed
#    Start), so they start ~2 minutes after boot instead of during it. Never Disabled; services that are
#    already Manual, Disabled or Delayed are left alone (so no clash with the Services switches).
# Previous values: %ProgramData%\RGF21\startup-lower-previous.json.
# Never touched: anti-cheat, audio, network/VPN (ExitLag), Windows Update, Defender, input, GPU drivers,
# NVIDIA/AMD driver containers (overlay, recording), Steam, Discord (own switch), games, Xbox services.
$rgfLowerDir = Join-Path $env:ProgramData 'RGF21'
$rgfLowerScript = Join-Path $env:ProgramData 'RGF21\lower-background.ps1'
$rgfLowerLog = Join-Path $env:ProgramData 'RGF21\lower-background.log'
$rgfLowerBackup = Join-Path $env:ProgramData 'RGF21\startup-lower-previous.json'
$rgfLowerTaskPath = '\RGF21\'
$rgfLowerTaskName = 'RGF21 Lower Background'
$rgfLowerIfeo = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options'
$rgfLowerExes = @(
    @{ Exe = 'SearchIndexer.exe';         Cpu = 5; Io = 1; Why = 'Windows Search indexer';            Paths = @("$env:SystemRoot\System32\SearchIndexer.exe") }
    @{ Exe = 'CompatTelRunner.exe';       Cpu = 1; Io = 0; Why = 'Windows compatibility telemetry';   Paths = @("$env:SystemRoot\System32\CompatTelRunner.exe") }
    @{ Exe = 'DeviceCensus.exe';          Cpu = 1; Io = 0; Why = 'Windows device telemetry';          Paths = @("$env:SystemRoot\System32\DeviceCensus.exe") }
    @{ Exe = 'OneDrive.exe';              Cpu = 5; Io = 1; Why = 'OneDrive sync';                     Paths = @("$env:LOCALAPPDATA\Microsoft\OneDrive\OneDrive.exe", "$env:ProgramFiles\Microsoft OneDrive\OneDrive.exe", "${env:ProgramFiles(x86)}\Microsoft OneDrive\OneDrive.exe") }
    @{ Exe = 'MicrosoftEdgeUpdate.exe';   Cpu = 1; Io = 0; Why = 'Edge updater';                      Paths = @("${env:ProgramFiles(x86)}\Microsoft\EdgeUpdate\MicrosoftEdgeUpdate.exe") }
    @{ Exe = 'GoogleUpdate.exe';          Cpu = 1; Io = 0; Why = 'Google (Chrome) updater';           Paths = @("${env:ProgramFiles(x86)}\Google\Update\GoogleUpdate.exe", "$env:ProgramFiles\Google\Update\GoogleUpdate.exe", "$env:LOCALAPPDATA\Google\Update\GoogleUpdate.exe") }
    @{ Exe = 'AdobeARM.exe';              Cpu = 1; Io = 0; Why = 'Adobe updater';                     Paths = @("${env:ProgramFiles(x86)}\Common Files\Adobe\ARM\*\AdobeARM.exe", "$env:ProgramFiles\Common Files\Adobe\ARM\*\AdobeARM.exe") }
    @{ Exe = 'armsvc.exe';                Cpu = 1; Io = 0; Why = 'Adobe updater service';             Paths = @("${env:ProgramFiles(x86)}\Common Files\Adobe\ARM\*\armsvc.exe", "$env:ProgramFiles\Common Files\Adobe\ARM\*\armsvc.exe") }
    @{ Exe = 'OfficeClickToRun.exe';      Cpu = 5; Io = 1; Why = 'Microsoft Office updater';          Paths = @("$env:ProgramFiles\Common Files\microsoft shared\ClickToRun\OfficeClickToRun.exe") }
    @{ Exe = 'AUEPMaster.exe';            Cpu = 1; Io = 0; Why = 'AMD User Experience telemetry';     Paths = @("$env:ProgramFiles\AMD\*\AUEPMaster.exe", "$env:ProgramFiles\AMD\*\*\AUEPMaster.exe") }
    @{ Exe = 'AUEPUF.exe';                Cpu = 1; Io = 0; Why = 'AMD User Experience telemetry';     Paths = @("$env:ProgramFiles\AMD\*\AUEPUF.exe", "$env:ProgramFiles\AMD\*\*\AUEPUF.exe") }
    @{ Exe = 'lghub_updater.exe';         Cpu = 1; Io = 0; Why = 'Logitech G HUB updater';            Paths = @("$env:ProgramFiles\LGHUB\lghub_updater.exe") }
    @{ Exe = 'LightingService.exe';       Cpu = 5; Io = 1; Why = 'ASUS Aura RGB lighting';            Paths = @("${env:ProgramFiles(x86)}\LightingService\LightingService.exe", "$env:ProgramFiles\LightingService\LightingService.exe") }
    @{ Exe = 'RazerCentralService.exe';   Cpu = 5; Io = 1; Why = 'Razer Central (login and updates)'; Paths = @("${env:ProgramFiles(x86)}\Razer\Razer Services\Razer Central\RazerCentralService.exe", "$env:ProgramFiles\Razer\Razer Services\Razer Central\RazerCentralService.exe") }
)
$rgfLowerSvchost = @('DiagTrack', 'dmwappushservice', 'TrkWks', 'MapsBroker', 'PcaSvc', 'WerSvc', 'SysMain', 'lfsvc')
$rgfLowerDelayed = @('DiagTrack', 'edgeupdate', 'gupdate', 'GoogleUpdaterService*', 'GoogleUpdaterInternalService*', 'AdobeARMservice', 'LGHUBUpdaterService', 'brave', 'dbupdate')

function Test-StartupLowerExePresent($e) {
    foreach ($p in @($e.Paths)) { if (@(Get-Item -Path $p -ErrorAction SilentlyContinue).Count -gt 0) { return $true } }
    [bool](Get-Process -Name ([IO.Path]::GetFileNameWithoutExtension($e.Exe)) -ErrorAction SilentlyContinue)
}

function Get-StartupLowerSvcCandidates {
    $out = @()
    foreach ($pat in $rgfLowerDelayed) {
        foreach ($s in @(Get-Service -Name $pat -ErrorAction SilentlyContinue)) {
            $k = "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.Name)"
            $p = Get-ItemProperty -LiteralPath $k -ErrorAction SilentlyContinue
            if ($p -and [int]$p.Start -eq 2 -and [int]$p.DelayedAutostart -ne 1 -and (@(Read-SvcLocked) -notcontains $s.Name)) { $out += $s.Name }
        }
    }
    @($out | Sort-Object -Unique)
}

function Read-StartupLowerBackup {
    if (-not (Test-Path -LiteralPath $rgfLowerBackup)) { return $null }
    try { Get-Content -LiteralPath $rgfLowerBackup -Raw | ConvertFrom-Json } catch { $null }
}

# Folder only SYSTEM and Administrators can change (Users may read), owned by Administrators.
function Set-StartupLowerAcl([string]$Path, [bool]$IsDir) {
    $sys = New-Object Security.Principal.SecurityIdentifier 'S-1-5-18'
    $adm = New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-544'
    $usr = New-Object Security.Principal.SecurityIdentifier 'S-1-5-32-545'
    if ($IsDir) {
        $acl = New-Object Security.AccessControl.DirectorySecurity
        $inh = [Security.AccessControl.InheritanceFlags]'ContainerInherit, ObjectInherit'
        $none = [Security.AccessControl.PropagationFlags]::None
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule $sys, 'FullControl', $inh, $none, 'Allow'))
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule $adm, 'FullControl', $inh, $none, 'Allow'))
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule $usr, 'ReadAndExecute', $inh, $none, 'Allow'))
    } else {
        $acl = New-Object Security.AccessControl.FileSecurity
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule $sys, 'FullControl', 'Allow'))
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule $adm, 'FullControl', 'Allow'))
        $acl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule $usr, 'ReadAndExecute', 'Allow'))
    }
    $acl.SetAccessRuleProtection($true, $false)
    $acl.SetOwner($adm)
    Set-Acl -LiteralPath $Path -AclObject $acl
}

# The script the task runs (as SYSTEM). Only lowers processes that are at Normal priority right now.
function Get-StartupLowerScriptText {
    $exes = ($rgfLowerExes | ForEach-Object { "@('{0}',{1},{2})" -f ([IO.Path]::GetFileNameWithoutExtension($_.Exe)), $_.Cpu, $_.Io }) -join ', '
    $svcs = ($rgfLowerSvchost | ForEach-Object { "'$_'" }) -join ', '
    $t = @'
    # RGF21: lowers background helpers at startup. Created by the RGF21 app; turn the switch off in RGF21 to remove it.
    $ErrorActionPreference = 'SilentlyContinue'
    $exes = @(__EXES__)
    $svcs = @(__SVCS__)
    Add-Type -TypeDefinition 'using System; using System.Runtime.InteropServices; public static class RgfLower { [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint a, bool i, int p); [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h); [DllImport("kernel32.dll")] static extern uint GetPriorityClass(IntPtr h); [DllImport("kernel32.dll")] static extern bool SetPriorityClass(IntPtr h, uint c); [DllImport("ntdll.dll")] static extern int NtSetInformationProcess(IntPtr h, int c, ref int v, int l); public static string Lower(int pid, uint cls, int io) { IntPtr h = OpenProcess(0x1200, false, pid); if (h == IntPtr.Zero) return "no access"; try { if (GetPriorityClass(h) != 0x20) return "already lowered or set elsewhere"; SetPriorityClass(h, cls); int v = io; NtSetInformationProcess(h, 33, ref v, 4); return "lowered"; } finally { CloseHandle(h); } } }'
    $cls = @{ 1 = [uint32]0x40; 5 = [uint32]0x4000 }
    $log = @("RGF21 lower background: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')")
    foreach ($e in $exes) {
        foreach ($p in @(Get-Process -Name $e[0])) { $log += "$($e[0]) ($($p.Id)): $([RgfLower]::Lower($p.Id, $cls[[int]$e[1]], [int]$e[2]))" }
    }
    $all = @(Get-CimInstance Win32_Service -Filter 'State = ''Running''')
    foreach ($g in ($all | Where-Object { $_.ProcessId -gt 0 } | Group-Object ProcessId)) {
        $names = @($g.Group | ForEach-Object { $_.Name })
        if (@($names | Where-Object { $svcs -notcontains $_ }).Count -eq 0) {
            $log += "svchost $($names -join ',') ($($g.Name)): $([RgfLower]::Lower([int]$g.Name, [uint32]0x4000, 0))"
        }
    }
    Set-Content -LiteralPath (Join-Path $env:ProgramData 'RGF21\lower-background.log') -Value $log -Encoding ASCII
'@
    (($t -replace '__EXES__', $exes) -replace '__SVCS__', $svcs) -replace '(?m)^    ', ''
}

function Enable-StartupLowering {
    $old = Read-StartupLowerBackup
    $ifeo = @(); $svc = @()
    if ($old) { $ifeo = @($old.ifeo | Where-Object { $_ }); $svc = @($old.svc | Where-Object { $_ }) }
    if (-not (Test-Path -LiteralPath $rgfLowerDir)) { New-Item -ItemType Directory -Force $rgfLowerDir | Out-Null }
    Set-StartupLowerAcl $rgfLowerDir $true
    # 1. Per-program priority (IFEO PerfOptions)
    foreach ($e in $rgfLowerExes) {
        if (@($ifeo | Where-Object { $_.Exe -eq $e.Exe }).Count) { continue }
        if (-not (Test-StartupLowerExePresent $e)) { continue }
        $exeKey = Join-Path $rgfLowerIfeo $e.Exe; $perf = Join-Path $exeKey 'PerfOptions'
        $cur = Get-ItemProperty -LiteralPath $perf -ErrorAction SilentlyContinue
        if ($cur -and ($null -ne $cur.CpuPriorityClass -or $null -ne $cur.IoPriority)) { Write-Log "     $($e.Exe): priority already set by something else, left alone"; continue }
        $rec = [ordered]@{ Exe = $e.Exe; KeyExisted = (Test-Path -LiteralPath $exeKey); PerfExisted = (Test-Path -LiteralPath $perf); Cpu = $e.Cpu; Io = $e.Io }
        $ifeo += [pscustomobject]$rec
        @{ v = 1; ifeo = $ifeo; svc = $svc } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $rgfLowerBackup -Encoding ASCII
        if (-not (Test-Path -LiteralPath $perf)) { New-Item -Path $perf -Force | Out-Null }
        New-ItemProperty -LiteralPath $perf -Name CpuPriorityClass -Value $e.Cpu -PropertyType DWord -Force | Out-Null
        New-ItemProperty -LiteralPath $perf -Name IoPriority -Value $e.Io -PropertyType DWord -Force | Out-Null
        Write-Log "     $($e.Exe) ($($e.Why)): $(if ($e.Cpu -eq 1) { 'low' } else { 'below normal' }) priority"
    }
    # 2. Updater/telemetry services: Automatic -> Automatic (Delayed Start)
    foreach ($n in @(Get-StartupLowerSvcCandidates)) {
        if (@($svc | Where-Object { $_.N -eq $n }).Count) { continue }
        $svc += [pscustomobject]@{ N = $n; Start = 2; Delayed = 0 }
        @{ v = 1; ifeo = $ifeo; svc = $svc } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $rgfLowerBackup -Encoding ASCII
        if (Set-SvcLockable $n 'delayed-auto') { Write-Log "     Service $n`: starts a little after Windows (Automatic, Delayed Start)" }
        else { $svc = @($svc | Where-Object { $_.N -ne $n }) }
    }
    @{ v = 1; ifeo = $ifeo; svc = $svc } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $rgfLowerBackup -Encoding ASCII
    Set-StartupLowerAcl $rgfLowerBackup $false
    # 3. Startup task + script
    if (Test-Path -LiteralPath $rgfLowerScript) { Remove-Item -LiteralPath $rgfLowerScript -Force }
    Set-Content -LiteralPath $rgfLowerScript -Value (Get-StartupLowerScriptText) -Encoding ASCII
    Set-StartupLowerAcl $rgfLowerScript $false
    $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $act = New-ScheduledTaskAction -Execute $ps -Argument "-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$rgfLowerScript`""
    $t1 = New-ScheduledTaskTrigger -AtStartup; $t1.Delay = 'PT60S'
    $t2 = New-ScheduledTaskTrigger -AtLogOn; $t2.Delay = 'PT60S'
    $pr = New-ScheduledTaskPrincipal -UserId 'S-1-5-18' -LogonType ServiceAccount -RunLevel Highest
    $st = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -Hidden -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 5)
    Register-ScheduledTask -TaskPath $rgfLowerTaskPath -TaskName $rgfLowerTaskName -Action $act -Trigger @($t1, $t2) -Principal $pr -Settings $st -Description 'RGF21: lowers the priority of background updaters, telemetry and sync apps after Windows starts. Turn it off in RGF21 (Services page).' -Force | Out-Null
    Write-Log "     Startup task added: Task Scheduler > RGF21 > $rgfLowerTaskName (runs 1 minute after startup and sign-in)"
    try { Start-ScheduledTask -TaskPath $rgfLowerTaskPath -TaskName $rgfLowerTaskName } catch { }
}

function Test-StartupLowering {
    [bool](Get-ScheduledTask -TaskPath $rgfLowerTaskPath -TaskName $rgfLowerTaskName -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath $rgfLowerBackup)
}

function Disable-StartupLowering {
    try { Unregister-ScheduledTask -TaskPath $rgfLowerTaskPath -TaskName $rgfLowerTaskName -Confirm:$false -ErrorAction Stop } catch { }
    try {
        $sch = New-Object -ComObject Schedule.Service; $sch.Connect()
        $f = $sch.GetFolder('\RGF21')
        if ($f.GetTasks(1).Count -eq 0 -and $f.GetFolders(0).Count -eq 0) { $sch.GetFolder('\').DeleteFolder('RGF21', 0) }
    } catch { }
    $b = Read-StartupLowerBackup
    if ($b) {
        foreach ($e in @($b.ifeo | Where-Object { $_ })) {
            $exeKey = Join-Path $rgfLowerIfeo ([string]$e.Exe); $perf = Join-Path $exeKey 'PerfOptions'
            $cur = Get-ItemProperty -LiteralPath $perf -ErrorAction SilentlyContinue
            if ($cur) {
                if ($null -ne $cur.CpuPriorityClass -and [int]$cur.CpuPriorityClass -eq [int]$e.Cpu) { Remove-ItemProperty -LiteralPath $perf -Name CpuPriorityClass -ErrorAction SilentlyContinue }
                if ($null -ne $cur.IoPriority -and [int]$cur.IoPriority -eq [int]$e.Io) { Remove-ItemProperty -LiteralPath $perf -Name IoPriority -ErrorAction SilentlyContinue }
            }
            foreach ($k in @(@{ K = $perf; Had = [bool]$e.PerfExisted }, @{ K = $exeKey; Had = [bool]$e.KeyExisted })) {
                $it = Get-Item -LiteralPath $k.K -ErrorAction SilentlyContinue
                if (-not $k.Had -and $it -and $it.ValueCount -eq 0 -and $it.SubKeyCount -eq 0) { Remove-Item -LiteralPath $k.K -Force -ErrorAction SilentlyContinue }
            }
            Write-Log "     $($e.Exe): normal priority again (after a restart)"
        }
        foreach ($s in @($b.svc | Where-Object { $_ })) {
            $k = "HKLM:\SYSTEM\CurrentControlSet\Services\$($s.N)"
            $p = Get-ItemProperty -LiteralPath $k -ErrorAction SilentlyContinue
            if (-not $p -or [int]$p.Start -ne 2 -or [int]$p.DelayedAutostart -ne 1) { continue }   # gone, or changed since
            if (Set-SvcLockable ([string]$s.N) 'auto') {
                try { Set-ItemProperty -LiteralPath $k -Name DelayedAutostart -Value ([int]$s.Delayed) -Type DWord -ErrorAction Stop } catch { }
                Write-Log "     Service $($s.N): back to Automatic"
            }
        }
    }
    foreach ($f in @($rgfLowerScript, $rgfLowerLog, $rgfLowerBackup)) { if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force -ErrorAction SilentlyContinue } }
    if ((Test-Path -LiteralPath $rgfLowerDir) -and -not @(Get-ChildItem -LiteralPath $rgfLowerDir -Force -ErrorAction SilentlyContinue).Count) { Remove-Item -LiteralPath $rgfLowerDir -Force -ErrorAction SilentlyContinue }
}

# Details panel: what it changes on this PC.
function Get-StartupLowerLive {
    $b = Read-StartupLowerBackup
    if ($b) {
        foreach ($e in @($b.ifeo | Where-Object { $_ })) { "Lowered: $($e.Exe)" }
        foreach ($s in @($b.svc | Where-Object { $_ })) { "Delayed start: service $($s.N)" }
        if (Test-Path -LiteralPath $rgfLowerLog) { "Last startup run: $(@(Get-Content -LiteralPath $rgfLowerLog -TotalCount 1))" }
    } else {
        $found = @($rgfLowerExes | Where-Object { Test-StartupLowerExePresent $_ } | ForEach-Object { $_.Exe })
        "Found on this PC: $(if ($found.Count) { $found -join ', ' } else { 'none of the listed apps' })"
        $sv = @(Get-StartupLowerSvcCandidates)
        "Services that would get Delayed Start: $(if ($sv.Count) { $sv -join ', ' } else { 'none' })"
    }
}
# END rgf21-startup-lower

# --- RAM auto-clean (23 Nov 2026) -----------------------------------------------------------------
# A tiny Windows service (like ISLC's background mode, without a window): every IntervalSec seconds
# it reads the memory lists, and purges the standby list only when free memory is below FreeBelowMB
# AND the standby list is above StandbyAboveMB, at most once every CooldownSec seconds. Settings and
# its counters live in HKLM\SOFTWARE\RGF21\MemoryCleaner (admins only). Below-normal priority, one
# sleeping thread: no measurable CPU. Turning it off (free engine, Uninstall-RgfMemAuto) removes the
# service, the exe and the settings. Built with the C# compiler that comes with Windows, into
# Program Files, which only admins can change. RGFNS is replaced by a unique name at each build.
$rgfMemSvcCs = @'
using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.ServiceProcess;
using System.Threading;
using Microsoft.Win32;

namespace RGFNS {
public class RgfMemoryCleaner : ServiceBase {
    [StructLayout(LayoutKind.Sequential)] struct LUID { public uint Low; public int High; }
    [StructLayout(LayoutKind.Sequential)] struct TP { public uint Count; public LUID Luid; public uint Attr; }
    [DllImport("advapi32.dll", SetLastError = true)] static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool LookupPrivilegeValue(string system, string name, out LUID luid);
    [DllImport("advapi32.dll", SetLastError = true)] static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref TP state, uint len, IntPtr prev, IntPtr retLen);
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("ntdll.dll")] static extern int NtQuerySystemInformation(int cls, IntPtr buf, int len, out int retLen);
    [DllImport("ntdll.dll")] static extern int NtSetSystemInformation(int cls, ref int cmd, int len);

    const string KeyPath = @"SOFTWARE\RGF21\MemoryCleaner";
    readonly ManualResetEvent stop = new ManualResetEvent(false);
    Thread worker;

    public RgfMemoryCleaner() { ServiceName = "RGF21MemoryCleaner"; CanStop = true; CanShutdown = true; }

    static void Enable(string name) {
        IntPtr token;
        if (!OpenProcessToken(GetCurrentProcess(), 0x28, out token)) return;
        try { TP tp = new TP(); tp.Count = 1; tp.Attr = 2; if (LookupPrivilegeValue(null, name, out tp.Luid)) AdjustTokenPrivileges(token, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero); }
        finally { CloseHandle(token); }
    }

    // MB free (free + zero lists) and MB on standby; false if Windows didn't answer.
    static bool Lists(out long freeMb, out long standbyMb) {
        freeMb = -1; standbyMb = -1;
        int n = IntPtr.Size, size = 22 * n, got;
        IntPtr buf = Marshal.AllocHGlobal(size);
        try {
            if (NtQuerySystemInformation(80, buf, size, out got) != 0) return false;
            long page = Environment.SystemPageSize, standby = 0;
            long free = Marshal.ReadIntPtr(buf, 0).ToInt64() + Marshal.ReadIntPtr(buf, n).ToInt64();
            for (int i = 0; i < 8; i++) standby += Marshal.ReadIntPtr(buf, (5 + i) * n).ToInt64();
            freeMb = free * page / 1048576; standbyMb = standby * page / 1048576;
            return true;
        } finally { Marshal.FreeHGlobal(buf); }
    }

    static int Setting(RegistryKey k, string name, int def, int min, int max) {
        try { object v = k == null ? null : k.GetValue(name); int x = v == null ? def : Convert.ToInt32(v); return Math.Max(min, Math.Min(max, x)); }
        catch { return def; }
    }

    void Loop() {
        try { Process.GetCurrentProcess().PriorityClass = ProcessPriorityClass.BelowNormal; } catch { }
        Enable("SeProfileSingleProcessPrivilege");
        DateTime last = DateTime.MinValue;
        int interval = 5;
        while (!stop.WaitOne(interval * 1000)) {
            try {
                int freeBelow, standbyAbove, cooldown;
                using (RegistryKey k = Registry.LocalMachine.OpenSubKey(KeyPath)) {
                    freeBelow = Setting(k, "FreeBelowMB", 1024, 128, 262144);
                    standbyAbove = Setting(k, "StandbyAboveMB", 1024, 128, 262144);
                    interval = Setting(k, "IntervalSec", 5, 2, 60);
                    cooldown = Setting(k, "CooldownSec", 30, 10, 3600);
                }
                long freeMb, standbyMb;
                if (!Lists(out freeMb, out standbyMb)) continue;
                if (freeMb >= freeBelow || standbyMb <= standbyAbove) continue;
                if ((DateTime.UtcNow - last).TotalSeconds < cooldown) continue;
                int cmd = 4;   // MemoryPurgeStandbyList
                if (NtSetSystemInformation(80, ref cmd, 4) != 0) { Enable("SeProfileSingleProcessPrivilege"); continue; }
                last = DateTime.UtcNow;
                Thread.Sleep(300);
                long after, sb;
                Lists(out after, out sb);
                using (RegistryKey k = Registry.LocalMachine.CreateSubKey(KeyPath)) {
                    int count = Setting(k, "Cleans", 0, 0, int.MaxValue - 1);
                    k.SetValue("Cleans", count + 1, RegistryValueKind.DWord);
                    k.SetValue("LastClean", DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss"), RegistryValueKind.String);
                    k.SetValue("LastFreedMB", (int)Math.Max(0, after - freeMb), RegistryValueKind.DWord);
                }
            } catch { }
        }
    }

    protected override void OnStart(string[] args) { worker = new Thread(Loop); worker.IsBackground = true; worker.Start(); }
    protected override void OnStop() { stop.Set(); if (worker != null) worker.Join(3000); }
    protected override void OnShutdown() { OnStop(); }

    public static void Main() {
        if (Environment.UserInteractive) {   // started by hand: show the numbers, then quit
            Enable("SeProfileSingleProcessPrivilege");
            long f, s;
            if (Lists(out f, out s)) Console.WriteLine("Free memory: {0} MB, standby list: {1} MB", f, s);
            else Console.WriteLine("Run as administrator to read the memory lists.");
            return;
        }
        ServiceBase.Run(new RgfMemoryCleaner());
    }
}
}
'@
$rgfMemSvcVersion = 1

# Turns automatic cleaning on (or saves new limits when it is already on).
function Install-RgfMemCleaner([int]$FreeBelowMB = 1024, [int]$StandbyAboveMB = 1024) {
    $FreeBelowMB = [math]::Max(256, [math]::Min(65536, $FreeBelowMB))
    $StandbyAboveMB = [math]::Max(256, [math]::Min(65536, $StandbyAboveMB))
    Set-RegValue $rgfMemKey 'FreeBelowMB' $FreeBelowMB 'DWord'
    Set-RegValue $rgfMemKey 'StandbyAboveMB' $StandbyAboveMB 'DWord'
    Set-RegValue $rgfMemKey 'IntervalSec' 5 'DWord'
    Set-RegValue $rgfMemKey 'CooldownSec' 30 'DWord'
    $svc = Get-Service -Name $rgfMemSvc -ErrorAction SilentlyContinue
    $built = [int](Get-RegValue $rgfMemKey 'Version')
    if ($svc -and (Test-Path -LiteralPath $rgfMemExe) -and $built -eq $rgfMemSvcVersion) {
        if ($svc.Status -ne 'Running') { Start-Service -Name $rgfMemSvc }
        Write-Log ('Automatic RAM cleaning is on: when free memory is below {0:N0} MB and the standby list is above {1:N0} MB.' -f $FreeBelowMB, $StandbyAboveMB)
        return
    }
    if ($svc) { Stop-Service -Name $rgfMemSvc -Force -ErrorAction SilentlyContinue }
    $dir = Split-Path $rgfMemExe
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    if (Test-Path -LiteralPath $rgfMemExe) { Remove-Item -LiteralPath $rgfMemExe -Force }
    $src = $rgfMemSvcCs.Replace('RGFNS', 'RgfMem' + [Guid]::NewGuid().ToString('N').Substring(0, 10))
    Add-Type -TypeDefinition $src -OutputAssembly $rgfMemExe -OutputType ConsoleApplication -ReferencedAssemblies 'System.ServiceProcess'
    if (-not (Test-Path -LiteralPath $rgfMemExe)) { throw 'Windows couldn''t build the memory cleaner service.' }
    if (-not $svc) {
        New-Service -Name $rgfMemSvc -BinaryPathName "`"$rgfMemExe`"" -DisplayName 'RGF21 Memory Cleaner' -StartupType Automatic `
            -Description 'Empties the Windows standby list only when free memory runs low, to prevent stutter on PCs with little RAM. Installed by RGF21; turn it off in RGF21 > Memory.' | Out-Null
    }
    $ErrorActionPreference = 'Continue'
    sc.exe config $rgfMemSvc start= delayed-auto | Out-Null
    sc.exe failure $rgfMemSvc reset= 86400 actions= restart/10000/restart/10000/none/0 | Out-Null
    $ErrorActionPreference = 'Stop'
    Set-RegValue $rgfMemKey 'Version' $rgfMemSvcVersion 'DWord'
    Start-Service -Name $rgfMemSvc
    if ((Get-Service -Name $rgfMemSvc).Status -ne 'Running') { throw 'The memory cleaner was installed but didn''t start.' }
    Write-Log ('Automatic RAM cleaning is on: when free memory is below {0:N0} MB and the standby list is above {1:N0} MB.' -f $FreeBelowMB, $StandbyAboveMB)
}
# END rgf21-ram-auto

# >>> gpuclean premium (app 4.4.2, 23 Nov 2026)
# --- Clean GPU driver reinstall (Premium, app 4.4.2 page "Clean driver install") -------------
# One click: everything is downloaded and signature-checked FIRST (DDU, and the NVIDIA driver or
# the AMD/Intel installer the person picked), then a restore point, then Windows Update is paused
# from adding its own driver, DDU removes the old driver in silent mode (normal Windows, no Safe
# Mode: Safe Mode can lock out people who only use a PIN), and the new driver goes on. NVIDIA is
# installed silently; AMD's and Intel's installers have no supported silent mode, so RGF21 opens
# the official one and Windows Update stays paused until the person says it finished. Uses the
# free pack's helpers (Get-GcDdu, Save-GcNvPackage, Set-GcWuBlock ...).
function Invoke-GcDdu([string]$Vendor, [bool]$RemoveApp, [string]$Exe) {
    $ddArgs = @('-Silent', '-NoSafeModeMsg', '-NoRestorePoint')
    switch ($Vendor) {
        'NVIDIA' { $ddArgs += '-CleanNvidia', '-RemoveNvidiaCache'; if ($RemoveApp) { $ddArgs += '-RemoveGFE' } }
        'AMD'    { $ddArgs += '-CleanAmd', '-RemoveCrimsonCache'; if ($RemoveApp) { $ddArgs += '-RemoveAMDCP' } }
        'Intel'  { $ddArgs += '-CleanIntel'; if ($RemoveApp) { $ddArgs += '-RemoveINTELCP' } }
        default  { Stop-Gc "unknown graphics brand '$Vendor'." }
    }
    Write-Log "     Removing the old $Vendor driver with DDU (silent, usually 1 to 3 minutes). The screen goes black or low resolution for a moment - that is normal."
    $p = Start-Process -FilePath $Exe -ArgumentList $ddArgs -WorkingDirectory (Split-Path $Exe) -PassThru
    if (-not $p.WaitForExit(20 * 60000)) { throw 'DDU did not finish within 20 minutes.' }
    $still = @(Get-GcGpus | Where-Object { $_.Vendor -eq $Vendor -and -not $_.Basic })
    if ($still.Count) { Write-Log '     DDU finished. Windows still shows the old driver until the restart; the new one installs over it.' }
    else { Write-Log '     Old driver removed (Windows uses its basic display driver for now).' }
}

function Invoke-GcPremium([string]$Id) {
    $a = ConvertFrom-GcActionId $Id
    $vendor = $a.Vendor
    $full = $a.Kind -eq 'gpuclean-full'
    $sync.Phase = $(if ($full) { 'Clean reinstall' } else { 'Removing the old driver' })
    $sync.Total = $(if ($full) { 5 } else { 4 }); $sync.Current = 0
    $blocked = $false
    try {
        Test-GcCanStart $vendor
        $gpu = @(Get-GcGpus | Where-Object Vendor -eq $vendor) | Select-Object -First 1
        if ($vendor -eq 'Intel' -and (-not $gpu.Discrete -or (Test-GcLaptop))) {
            Stop-Gc 'Intel graphics built into the processor, and laptops, get their driver from the PC maker; RGF21 only swaps Intel Arc desktop cards.'
        }
        # 1. Everything downloaded and checked before anything changes.
        $sync.CurrentName = 'Downloading and checking'
        $ddu = Get-GcDdu
        $pkg = $null
        if ($full -and $vendor -eq 'NVIDIA') { $pkg = Save-GcNvPackage ($a.Opt['physx'] -ne '0') ($a.Opt['hda'] -eq '1') }
        if ($full -and $vendor -ne 'NVIDIA') {
            if (-not $a.Path -or -not (Test-Path -LiteralPath $a.Path)) { Stop-Gc "pick the $vendor installer you downloaded first. Nothing was changed." }
            $org = $(if ($vendor -eq 'AMD') { 'Advanced Micro Devices' } else { 'Intel Corporation' })
            $p = Get-GcSignerProblem $a.Path $org
            if ($p) { Stop-Gc "that installer was NOT used because $p. Nothing was changed." }
            Write-Log "     Installer signature OK ($org)."
        }
        $sync.Current++
        # 2. Restore point.
        $sync.CurrentName = 'Restore point'
        if (-not (Invoke-GcRestorePoint $a)) { return }
        $sync.Current++
        # 3. Pause Windows Update's drivers, 4. remove the old driver.
        Save-GcLastGpu $gpu
        Set-GcWuBlock; $blocked = $true
        $sync.Current++
        $sync.CurrentName = 'Removing the old driver'
        Invoke-GcDdu $vendor ($a.Opt['app'] -eq '1') $ddu
        $sync.Current++
        $sync.After['restart'] = $true; $sync.After['recheck'] = $true
        if (-not $full) {
            $sync.GcResult = @{ Title = 'Old driver removed'; Text = "The $vendor driver is gone and Windows uses its basic display driver for now (low resolution is normal). Windows Update is paused from putting a driver back. Next: install the new driver on this page (or run your installer), then restart." }
            Write-Log "Done: old $vendor driver removed. Install the new driver next, then restart."
            return
        }
        # 5. The new driver.
        $sync.CurrentName = 'Installing the new driver'
        if ($vendor -eq 'NVIDIA') {
            try { Install-GcNvPackage $pkg }
            catch { $null = Restore-GcWuBlock; throw "the new driver did not install ($($_.Exception.Message)). Windows Update may add a working driver again; or press Install clean driver to try again." }
            $null = Restore-GcWuBlock
            $sync.Current++
            $sync.GcResult = @{ Title = 'Clean reinstall done'; Text = "The old NVIDIA driver was removed with DDU and NVIDIA $($pkg.Version) is installed with only the display driver - no GeForce Experience, NVIDIA App or telemetry. Restart your PC to finish." }
            Write-Log "Done: clean reinstall of NVIDIA $($pkg.Version). Restart your PC to finish."
        } else {
            Write-Log "     Opening the official $vendor installer. Choose the smallest install (AMD: Driver Only or Minimal; Intel: tick Clean install) and let it finish."
            Start-Process -FilePath $a.Path -WorkingDirectory (Split-Path $a.Path)
            $sync.Current++
            $sync.GcResult = @{ Title = "Finish in the $vendor installer"; Text = "The old driver is removed and the official $vendor installer is open. Pick the smallest install (AMD: Driver Only or Minimal), let it finish, then come back here and press 'Turn back on' so Windows Update may install drivers again. Restart when it asks." }
            Write-Log "Done: old $vendor driver removed and the $vendor installer is open. Finish it, then restart."
        }
    } catch {
        $m = "$($_.Exception.Message)"
        if ($m -like 'gc:*') { $m = $m.Substring(3).Trim(); Write-Log "Couldn't finish: $m" } else { Write-Log "FAILED: $m" }
        # Never leave the PC without a driver AND without Windows Update's: put Windows Update back.
        if ($blocked) { try { $null = Restore-GcWuBlock } catch { } }
        $sync.GcResult = @{ Title = $(if ($full) { 'Clean reinstall stopped' } else { 'Driver not removed' }); Text = $m }
    }
}
# <<< gpuclean premium

# --- New Premium tweaks (Nov 2026) -------------------------------------------------------------
# Shown on the Game Bar card of the uninstaller on dual-CCD Ryzen X3D (see Test-DualCcdX3D).
$x3dGameBarNote = "Keep this on dual-chiplet Ryzen X3D: AMD's 3D V-Cache driver uses Game Bar to spot games and park the chiplet without the V-Cache."

# nv-fps-cap: NVIDIA "Max Frame Rate" (Frame Rate Limiter V3, driver setting 0x10835002) in the
# global profile, just under the monitor's refresh rate with the rule NVIDIA Reflex uses:
# cap = refresh - refresh^2 / 3600   (60 -> 59, 144 -> 138, 165 -> 157, 240 -> 224, 360 -> 324).
# The value the global profile had before (or "none") is saved once in originals.json, and Undo puts
# exactly that back.
$nvFpsCapId = 0x10835002

function Get-NvFpsCapValue {
    $hz = [double](Get-MaxRefresh)
    if ($hz -lt 50 -or $hz -gt 1000) { throw "Unexpected monitor refresh rate ($hz Hz)." }
    [long][Math]::Floor($hz - ($hz * $hz / 3600))
}

# Built here rather than with NvEntry: the server's undo list only follows helper names with a dash,
# so Detect and Revert (which Undo after Premium ends still runs) must not depend on NvEntry.
function New-NvFpsCapEntry([long]$On) {
    @{ Id = [long]$nvFpsCapId; On = $On; Label = 'Max frame rate'; OnText = 'Just under your refresh rate'; OffText = 'Off'; Games = $false }
}

function Get-NvFpsCapEntry { New-NvFpsCapEntry (Get-NvFpsCapValue) }

function Set-NvFpsCap {
    $cap = Get-NvFpsCapValue
    $d = Read-Originals
    $k = 'nv|global|0x10835002'
    if (-not $d.ContainsKey($k)) {
        $all = Get-NvProfiles
        if (-not $all) { throw "Couldn't read the NVIDIA driver settings." }
        $cur = $all['global']['0x10835002']
        $d[$k] = @{ absent = ($null -eq $cur); v = $cur }
        if (-not (Write-Originals)) { $d.Remove($k); throw 'Could not save the undo snapshot, so nothing was changed.' }
    }
    Set-NvSetting (New-NvFpsCapEntry $cap) $true
    Write-Log "     Frame cap set to $cap FPS."
}

function Restore-NvFpsCap {
    $d = Read-Originals
    $k = 'nv|global|0x10835002'
    $o = $null
    if ($d.ContainsKey($k)) { $o = $d[$k] }
    if ($o -and -not $o.absent -and [long]$o.v -gt 0) {
        Set-NvSetting (New-NvFpsCapEntry ([long]$o.v)) $true
        Write-Log "     Frame cap back to your previous $([long]$o.v) FPS."
    } else {
        Set-NvSetting (New-NvFpsCapEntry 0) $false
    }
    if ($d.ContainsKey($k)) { $d.Remove($k); $null = Write-Originals }
}

# auto-hdr-off: AutoHDREnable=0 in the per-user DirectX settings string ($dxKey, the app's
# "SwapEffectUpgradeEnable=1;VRROptimizeEnable=1;" value). The app's Set-DxToken can only write =1 or
# remove a one-digit token, so these keep its format but write any value and keep every other token.
# The token's previous state (absent or its exact text) is saved once in originals.json.
function Get-DxTokenValue([string]$Token) {
    $s = [string](Get-RegValue $dxKey 'DirectXUserGlobalSettings')
    $m = [regex]::Match($s, '(?:^|;)' + [regex]::Escape($Token) + '=([^;]*);')
    if ($m.Success) { return $m.Groups[1].Value }
    $null
}

function Set-DxTokenValue([string]$Token, $Value) {
    $s = [string](Get-RegValue $dxKey 'DirectXUserGlobalSettings')
    $s = [regex]::Replace($s, '(^|;)' + [regex]::Escape($Token) + '=[^;]*;', '$1')
    if ($null -ne $Value) { $s += "$Token=$Value;" }
    if ($s) { Set-RegValue $dxKey 'DirectXUserGlobalSettings' $s 'String' } else { Set-RegValue $dxKey 'DirectXUserGlobalSettings' $null 'String' }
}

# Windows 11 with an HDR-capable display (the free pack's Test-HdrDisplay), or already applied so Undo works.
function Test-AutoHdrOffAvailable {
    if ((Get-DxTokenValue 'AutoHDREnable') -eq '0') { return $true }
    if ([Environment]::OSVersion.Version.Build -lt 22000) { return $false }
    if (-not (Get-Command Test-HdrDisplay -ErrorAction SilentlyContinue)) { return $false }
    [bool](Test-HdrDisplay)
}

function Set-AutoHdrOff {
    $d = Read-Originals
    $k = 'dx|AutoHDREnable'
    if (-not $d.ContainsKey($k)) {
        $cur = Get-DxTokenValue 'AutoHDREnable'
        $d[$k] = @{ absent = ($null -eq $cur); v = $cur }
        if (-not (Write-Originals)) { $d.Remove($k); throw 'Could not save the undo snapshot, so nothing was changed.' }
    }
    Set-DxTokenValue 'AutoHDREnable' '0'
}

function Restore-AutoHdr {
    $d = Read-Originals
    $k = 'dx|AutoHDREnable'
    if ($d.ContainsKey($k) -and -not $d[$k].absent) { Set-DxTokenValue 'AutoHDREnable' ([string]$d[$k].v) }   # exactly what you had
    else { Set-DxTokenValue 'AutoHDREnable' $null }   # there was no token (or no snapshot): Windows default
    if ($d.ContainsKey($k)) { $d.Remove($k); $null = Write-Originals }
}

# >>> game-profiles-cfg (2026-11-29): Apex Legends, Rainbow Six Siege, Rocket League, Overwatch 2
# Same idea as the Fortnite profile: the game's own settings file, changed only while the game is
# closed, and a copy of every file is saved before the first change (Undo puts the copies back,
# read-only flag included). Only keys that are already in the file are changed, so unknown keys,
# comments and the order stay as they are, and the file keeps its encoding and line endings.
#   Format 'vdf' -> Apex videoconfig.txt lines:  "setting.key"<tabs>"value"
#   Format 'ini' -> [Section] Key=Value (Siege, Rocket League) or Key = "value" (Overwatch 2);
#                   the section in an entry is a regex (Overwatch's [Render.13] number can change).
# Paths (checked against PCGamingWiki and community guides, Nov 2026):
#   Apex   %USERPROFILE%\Saved Games\Respawn\Apex\local\videoconfig.txt
#   Siege  Documents\My Games\Rainbow Six - Siege\<profile id>\GameSettings.ini (one per Ubisoft profile)
#   RL     Documents\My Games\Rocket League\TAGame\Config\TASystemSettings.ini
#   OW2    Documents\Overwatch\Settings\Settings_v0.ini
# Documents is the real known folder (OneDrive-redirected or moved Documents included).

function Get-GpDocuments {
    $out = @()
    try { $d = [Environment]::GetFolderPath('MyDocuments'); if ($d) { $out += $d } } catch { }
    $u = Join-Path $env:USERPROFILE 'Documents'
    if (-not ($out | Where-Object { $_ -ieq $u })) { $out += $u }
    $out
}

function Get-GpSavedGames {
    $out = @()
    try {
        $p = (Get-ItemProperty -LiteralPath 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\User Shell Folders' -ErrorAction Stop).'{4C5C32FF-BB9D-43B0-B5B4-2D72E54EAAA4}'
        if ($p) { $out += [Environment]::ExpandEnvironmentVariables([string]$p) }
    } catch { }
    $u = Join-Path $env:USERPROFILE 'Saved Games'
    if (-not ($out | Where-Object { $_ -ieq $u })) { $out += $u }
    $out
}

# Every settings file of a catalog game that exists on this PC (Siege: one per Ubisoft profile folder).
function Get-GameCfgFiles($Game) {
    $c = $Game.Cfg
    if (-not $c) { return @() }
    $roots = @(Get-GpDocuments); if ($c.Root -eq 'savedgames') { $roots = @(Get-GpSavedGames) }
    $found = New-Object Collections.Generic.List[string]
    foreach ($r in $roots) {
        $dir = Join-Path $r $c.Dir
        if (-not (Test-Path -LiteralPath $dir -PathType Container)) { continue }
        $cands = @(Join-Path $dir $c.File)
        if ($c.AnySub) { $cands = @(Get-ChildItem -LiteralPath $dir -Directory -Force -ErrorAction SilentlyContinue | ForEach-Object { Join-Path $_.FullName $c.File }) }
        foreach ($f in $cands) {
            if ((Test-Path -LiteralPath $f -PathType Leaf) -and -not ($found | Where-Object { $_ -ieq $f })) { $found.Add($f) }
        }
    }
    @($found)
}

function Test-GameCfgRunning($Game) {
    if (-not $Game.Procs) { return $false }
    [bool](Get-Process -Name $Game.Procs -ErrorAction SilentlyContinue)
}

# What each profile changes. IniEntry S = section regex ($null for Apex), K = key, On = the value.
# Keys a file doesn't have are skipped (older/newer game versions name some differently).
function Get-GameCfgEntries([string]$Id) {
    $nv = $false; try { $nv = [bool](Test-NvidiaDriver) } catch { }
    switch ($Id) {
        'apex' {
            # videoconfig.txt: V-Sync, anti-aliasing, adaptive resolution, sun/spot shadows,
            # ambient occlusion, volumetric lighting, ragdolls, gibs, impact marks, effects off/low.
            # Textures, model detail, resolution and window mode stay as the player set them.
            @('setting.mat_vsync_mode', 'setting.mat_antialias_mode', 'setting.dvs_enable', 'setting.dvs_supersample_enable',
              'setting.shadow_enable', 'setting.csm_enabled', 'setting.shadow_depth_dimen_min', 'setting.shadow_depth_upres_factor_max',
              'setting.shadow_maxdynamic', 'setting.ssao_enabled', 'setting.volumetric_lighting', 'setting.cl_ragdoll_maxcount',
              'setting.cl_gib_allow', 'setting.r_decals', 'setting.r_createmodeldecals', 'setting.particle_cpu_level',
              'setting.mat_depthfeather_enable') | ForEach-Object { IniEntry $null $_ '0' }
        }
        'r6siege' {
            # GameSettings.ini (Siege X keys first, then the pre-2022 names some files still have).
            # Shadows, textures, LOD and the frame limit stay as the player set them (Low shadows
            # can hide operator shadows).
            (IniEntry 'DISPLAY_SETTINGS' 'VSync' '0')
            (IniEntry 'QUALITY' 'OverallQualityLevelName' 'Custom')
            (IniEntry 'CUSTOM_QUALITY' 'Reflection' '0'), (IniEntry 'CUSTOM_QUALITY' 'AO' '0')
            (IniEntry 'CUSTOM_QUALITY' 'LensEffects' '0'), (IniEntry 'CUSTOM_QUALITY' 'DOF' '0')
            (IniEntry 'QUALITY_SETTINGS' 'QualityPresetName' 'Custom')
            (IniEntry 'CUSTOM_PRESET_SETTINGS' 'Reflection' '0'), (IniEntry 'CUSTOM_PRESET_SETTINGS' 'AO' '0')
            (IniEntry 'CUSTOM_PRESET_SETTINGS' 'LensEffects' '0'), (IniEntry 'CUSTOM_PRESET_SETTINGS' 'DepthOfField' '0')
            (IniEntry 'CUSTOM_PRESET_SETTINGS' 'MotionBlur' '0')
            if ($nv) { IniEntry 'DISPLAY' 'NVReflex' '1' }
        }
        'rocketleague' {
            # TASystemSettings.ini [SystemSettings]: only the keys behind the in-game Video menu,
            # so the game keeps them (it resets the hidden advanced keys at launch).
            @('UseVsync', 'MotionBlur', 'Bloom', 'LensFlares', 'DepthOfField', 'AmbientOcclusion', 'bAllowLightShafts', 'DynamicShadows') |
                ForEach-Object { IniEntry 'SystemSettings' $_ 'False' }
        }
        'overwatch2' {
            # Settings_v0.ini [Render.N]: V-Sync, triple buffering, dynamic render scale,
            # anti-aliasing, shadows, reflections, ambient occlusion off; effects, lighting, fog
            # and model detail Low. Textures and the frame rate cap stay as the player set them.
            $s = 'Render\.\d+'
            @(@('VerticalSyncEnabled', '0'), @('TripleBufferingEnabled', '0'), @('DynamicRenderScale', '0'), @('AADetail', '0'),
              @('DirectionalShadowDetail', '0'), @('LocalReflections', '0'), @('SSLRDetailLevel', '0'), @('SSAODetail', '0'),
              @('SSAOEnabled', '0'), @('EffectsQuality', '1'), @('LightQuality', '1'), @('LocalFogDetail', '1'), @('ModelQuality', '1')) |
                ForEach-Object { IniEntry $s $_[0] $_[1] }
            if ($nv) { IniEntry $s 'ReflexMode' '1' }
        }
    }
}

# The file as lines, with what's needed to write it back byte-for-byte the same way: encoding,
# byte order mark and line ending. Non-UTF-8 bytes are kept as they are (Latin-1 round trip).
function Read-GpCfg([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $enc = $null; $skip = 0
    if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) { $enc = New-Object Text.UnicodeEncoding $false, $true; $skip = 2 }
    elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF) { $enc = New-Object Text.UnicodeEncoding $true, $true; $skip = 2 }
    elseif ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) { $enc = New-Object Text.UTF8Encoding $true; $skip = 3 }
    else {
        $enc = New-Object Text.UTF8Encoding $false, $true
        try { [void]$enc.GetString($bytes) } catch { $enc = [Text.Encoding]::GetEncoding(28591) }
    }
    $text = $enc.GetString($bytes, $skip, $bytes.Length - $skip)
    $eol = "`n"; if ($text.Contains("`r`n")) { $eol = "`r`n" }
    $lines = New-Object Collections.Generic.List[string]
    $lines.AddRange([string[]]($text -split "`r?`n"))
    @{ Path = $Path; Enc = $enc; Bom = ($skip -gt 0); Eol = $eol; Lines = $lines }
}

# Writes the lines back the same way. A read-only file is unlocked for the write and locked again.
function Write-GpCfg($Cfg) {
    $body = $Cfg.Enc.GetBytes(($Cfg.Lines -join $Cfg.Eol))
    $all = New-Object Collections.Generic.List[byte]
    if ($Cfg.Bom) { $all.AddRange([byte[]]$Cfg.Enc.GetPreamble()) }
    $all.AddRange([byte[]]$body)
    $item = Get-Item -LiteralPath $Cfg.Path -Force
    $ro = $item.IsReadOnly
    if ($ro) { $item.IsReadOnly = $false }
    try { [IO.File]::WriteAllBytes($Cfg.Path, $all.ToArray()) }
    finally { if ($ro) { (Get-Item -LiteralPath $Cfg.Path -Force).IsReadOnly = $true } }
}

# Sets one existing key. Returns 'changed', 'same' or 'absent' (the key isn't in the file: left alone).
# The value keeps the line's own spacing and quotes.
function Set-GpCfgValue($Cfg, [string]$Format, $Section, [string]$Key, [string]$Value) {
    $lines = $Cfg.Lines
    $k = [regex]::Escape($Key)
    if ($Format -eq 'vdf') {
        $re = New-Object regex ('^(\s*"' + $k + '"\s+")([^"]*)(".*)$'), 'IgnoreCase'
        $from = 0; $to = $lines.Count
    } else {
        $re = New-Object regex ('^(\s*' + $k + '\s*=\s*"?)([^"]*?)("?\s*)$'), 'IgnoreCase'
        $from = -1; $to = $lines.Count
        $secRe = New-Object regex ('^\s*\[(' + $Section + ')\]\s*$'), 'IgnoreCase'
        for ($i = 0; $i -lt $lines.Count; $i++) { if ($secRe.IsMatch($lines[$i])) { $from = $i + 1; break } }
        if ($from -lt 0) { return 'absent' }
        for ($i = $from; $i -lt $lines.Count; $i++) { if ($lines[$i] -match '^\s*\[.+\]\s*$') { $to = $i; break } }
    }
    for ($i = $from; $i -lt $to; $i++) {
        if ($lines[$i] -match '^\s*[;#]') { continue }
        $m = $re.Match($lines[$i])
        if (-not $m.Success) { continue }
        if ($m.Groups[2].Value -ceq $Value) { return 'same' }
        $lines[$i] = $m.Groups[1].Value + $Value + $m.Groups[3].Value
        return 'changed'
    }
    'absent'
}

function Get-GameCfgBackupDir([string]$Id) { Join-Path (Get-GpBackupDir) "$Id-config" }

# ConvertFrom-Json hands a JSON array back as one object in Windows PowerShell 5.1; foreach unrolls it.
function Read-GpJsonList([string]$Path) {
    $out = @()
    foreach ($x in ([IO.File]::ReadAllText($Path) | ConvertFrom-Json)) { $out += $x }
    $out
}

# Copies each settings file once, before the first change (files.json lists the originals,
# their copy and whether they were read-only). Later applies keep the first copies.
function Save-GameCfgBackup($Game, $Files) {
    $dir = Get-GameCfgBackupDir $Game.Id
    $man = Join-Path $dir 'files.json'
    $list = @(); if (Test-Path -LiteralPath $man) { $list = @(Read-GpJsonList $man) }
    $added = $false
    foreach ($f in $Files) {
        if (@($list | Where-Object { [string]$_.Path -ieq $f }).Count) { continue }
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $copy = '{0}-{1}' -f ($list.Count + 1), [IO.Path]::GetFileName($f)
        Copy-Item -LiteralPath $f -Destination (Join-Path $dir $copy) -Force
        $list += [pscustomobject]@{ Path = $f; Copy = $copy; ReadOnly = [bool](Get-Item -LiteralPath $f -Force).IsReadOnly; Saved = (Get-Date).ToString('o') }
        $added = $true
    }
    if ($added) {
        [IO.File]::WriteAllText($man, (ConvertTo-Json -InputObject @($list) -Depth 3))
        Write-Log "     Saved a copy of your $($Game.Name) settings first (Undo puts it back)."
    }
}

function Set-GameCfgProfile($Game) {
    $files = @(Get-GameCfgFiles $Game)
    if (-not $files.Count) { throw "$($Game.Name)'s settings file wasn't found. Start $($Game.Name) once, close it, then try again." }
    if (Test-GameCfgRunning $Game) { throw "$($Game.Name) is open. Close it first: it rewrites its settings file when it closes and would undo the profile." }
    Save-GameCfgBackup $Game $files
    Write-Log "$($Game.Name): applying the $($Game.ProfileName) profile..."
    $entries = @(Get-GameCfgEntries $Game.Id)
    foreach ($f in $files) {
        $cfg = Read-GpCfg $f
        $n = @{ changed = 0; same = 0; absent = 0 }
        foreach ($e in $entries) { $n[(Set-GpCfgValue $cfg $Game.Cfg.Format $e.S $e.K ([string]$e.On))]++ }
        if ($n.changed) { Write-GpCfg $cfg }
        $item = Get-Item -LiteralPath $f -Force
        if ($Game.Cfg.Lock -and -not $item.IsReadOnly) { $item.IsReadOnly = $true; Write-Log '     Settings file set to read-only, so the game keeps these values (Undo unlocks it).' }
        Write-Log ('     {0}: {1} setting(s) changed, {2} already set, {3} not used by this game version' -f $f, $n.changed, $n.same, $n.absent)
    }
    Write-Log "$($Game.Name) profile applied. Start the game to play with it; Undo puts your own settings back."
}

function Restore-GameCfg([string]$GameId) {
    if ($GameId -notmatch '^[a-z0-9-]+$') { throw 'Unknown game.' }
    $dir = Get-GameCfgBackupDir $GameId
    $man = Join-Path $dir 'files.json'
    if (-not (Test-Path -LiteralPath $man)) { throw 'There is nothing to undo for this game.' }
    $g = @(Get-GameCatalog | Where-Object { $_.Id -eq $GameId }) | Select-Object -First 1
    if ($g -and (Test-GameCfgRunning $g)) { throw "$($g.Name) is open. Close it first, then undo." }
    $failed = 0
    foreach ($e in @(Read-GpJsonList $man)) {
        try {
            $src = Join-Path $dir ([IO.Path]::GetFileName([string]$e.Copy))
            if (-not (Test-Path -LiteralPath $src)) { throw 'the saved copy is missing' }
            $dst = [string]$e.Path
            $parent = Split-Path $dst
            if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Path $parent -Force | Out-Null }
            if (Test-Path -LiteralPath $dst) { $it = Get-Item -LiteralPath $dst -Force; if ($it.IsReadOnly) { $it.IsReadOnly = $false } }
            Copy-Item -LiteralPath $src -Destination $dst -Force
            (Get-Item -LiteralPath $dst -Force).IsReadOnly = [bool]$e.ReadOnly
        } catch { $failed++; Write-Log "     Couldn't put back $($e.Path): $($_.Exception.Message)" }
    }
    if ($failed) { throw 'Some settings files could not be put back; the saved copies are kept, so you can try Undo again.' }
    Remove-Item -LiteralPath $dir -Recurse -Force
    $name = $GameId; if ($g) { $name = $g.Name }
    Write-Log "The $name profile is undone: your own settings file is back."
}
# <<< game-profiles-cfg

# >>> wifi-lagfix (2026-11-29): Wi-Fi lag spikes from roaming scans (Premium, Network page)
# A Wi-Fi card that roams aggressively keeps scanning other channels for a better access point,
# which shows up in game as a ping spike every minute or so. The fix sets the card's roaming
# aggressiveness to its lowest level and its preferred band to 5 GHz (6 GHz when the PC is on a
# 6 GHz network right now and the card offers it). Keyword names and values come from the drivers'
# own INF files (Intel Netwtw08/Netwtw6e 24.70, Realtek netrtwlane602 6001.16, MediaTek
# mtkwl6ex 3.6.2):
#   Intel     RoamAggressiveness 0 = Lowest .. 4 = Highest      RoamingPreferredBandType 2 = 5 GHz, 3 = 6 GHz
#   Realtek   RegROAMSensitiveLevel = RSSI threshold: the highest number is Lowest, 127 = Disable (not used)
#             PreferBand 2 = 5G first, 3 = 6G first
#   MediaTek  RoamIndicateTh 1 = Lowest, 0 = Disable (not used) PreferredBand 2 = 5 GHz, 3 = 6 GHz
# Only keywords the card has are touched, only to values its driver lists. The values before the
# first change are saved (per adapter and keyword) and the undo puts exactly those back.
$wifiRoamKw = @('RoamAggressiveness', 'RegROAMSensitiveLevel', 'RoamIndicateTh')
$wifiBandKw = @('RoamingPreferredBandType', 'PreferBand', 'PreferredBand')

# Packs that cache the adapter's property list per check (Clear-PackNicCache) must re-read it after a change.
function Clear-WifiNicCache { if (Get-Command Clear-PackNicCache -ErrorAction SilentlyContinue) { Clear-PackNicCache } }

function Get-WifiLagBackupFile { Join-Path $env:LOCALAPPDATA 'cali tweaks\wifi-lagfix-previous.json' }

# The adapter carrying the internet is Wi-Fi (802.11), not Ethernet.
function Test-WifiActive {
    $nic = Get-PrimaryNic
    if (-not $nic) { return $false }
    ($nic.NdisPhysicalMedium -eq 9) -or ("$($nic.PhysicalMediaType)" -match '802\.11') -or ("$($nic.InterfaceDescription)" -match 'Wi-?Fi|Wireless|WLAN|802\.11')
}

# netsh shows "Band : 6 GHz" (Windows 11) for the current connection; the value is not translated.
function Test-Wifi6GhzNow {
    try { return [bool]((netsh.exe wlan show interfaces 2>$null | Out-String) -match '(?m):\s*6(\.\d+)?\s*GHz\s*$') } catch { }
    $false
}

# The value this keyword should have on this card, or $null when its driver doesn't offer it.
function Get-WifiLagTarget($Prop) {
    $valid = @($Prop.ValidRegistryValues | ForEach-Object { "$_" })
    $want = $null
    switch ("$($Prop.RegistryKeyword)") {
        'RoamAggressiveness' { $want = '0' }
        'RoamIndicateTh'     { $want = '1' }
        'RegROAMSensitiveLevel' {
            $nums = @($valid | Where-Object { $_ -match '^\d+$' -and $_ -ne '127' } | ForEach-Object { [int]$_ } | Sort-Object)
            if ($nums.Count) { $want = [string]$nums[-1] }
        }
        default { $want = '2'; if (($valid -contains '3') -and (Test-Wifi6GhzNow)) { $want = '3' } }
    }
    if ($want -and ($valid -contains $want)) { return $want }
    $null
}

function Get-WifiLagProps { @(Get-NicKwProps ($wifiRoamKw + $wifiBandKw) | Where-Object { $null -ne (Get-WifiLagTarget $_) }) }

function Read-WifiLagBackup {
    $f = Get-WifiLagBackupFile
    $out = @()
    if (Test-Path -LiteralPath $f) { foreach ($x in ([IO.File]::ReadAllText($f) | ConvertFrom-Json)) { $out += $x } }
    $out
}

# On when every roaming/band setting the Wi-Fi card has is at its target. When the PC is not on
# Wi-Fi now but the fix was applied (saved values exist), it still counts as on, so it can be undone.
function Test-WifiLagFix {
    if (-not (Test-WifiActive)) { return (Test-Path -LiteralPath (Get-WifiLagBackupFile)) }
    $props = @(Get-WifiLagProps)
    if (-not $props.Count) { return $false }
    -not @($props | Where-Object { "$($_.RegistryValue)" -ne (Get-WifiLagTarget $_) }).Count
}

function Enable-WifiLagFix {
    if (-not (Test-WifiActive)) { throw 'This PC is not on Wi-Fi right now, so there is nothing to change.' }
    $props = @(Get-WifiLagProps)
    if (-not $props.Count) { throw 'This Wi-Fi card''s driver has no roaming aggressiveness or preferred band setting.' }
    $saved = @(Read-WifiLagBackup)
    $added = $false
    foreach ($p in $props) {
        if (@($saved | Where-Object { $_.Adapter -eq $p.Name -and $_.Keyword -eq $p.RegistryKeyword }).Count) { continue }
        $saved += [pscustomobject]@{ Adapter = [string]$p.Name; Desc = [string]$p.InterfaceDescription; Keyword = [string]$p.RegistryKeyword
                                     Value = "$($p.RegistryValue)"; Display = "$($p.DisplayValue)" }
        $added = $true
    }
    if ($added) {
        $f = Get-WifiLagBackupFile
        New-Item -ItemType Directory -Path (Split-Path $f) -Force | Out-Null
        [IO.File]::WriteAllText($f, (ConvertTo-Json -InputObject @($saved) -Depth 3))
    }
    foreach ($p in $props) {
        $t = Get-WifiLagTarget $p
        Set-NicKw @([string]$p.RegistryKeyword) $t
        Clear-WifiNicCache
        $now = @(Get-NicKwProps @([string]$p.RegistryKeyword))[0]
        if ($now -and "$($now.RegistryValue)" -eq $t) { Write-Log "     $($now.DisplayName): $($now.DisplayValue)" }
        else { Write-Log "     $($p.DisplayName): couldn't change it (the driver refused)." }
    }
}

# Puts back exactly the saved values, on the same adapter even if the PC is on Ethernet now.
# Without saved values (applied by an older pack) it falls back to the driver defaults.
function Disable-WifiLagFix {
    $f = Get-WifiLagBackupFile
    if (-not (Test-Path -LiteralPath $f)) { Reset-NicKw ($wifiRoamKw + $wifiBandKw); return }
    $failed = 0
    foreach ($e in @(Read-WifiLagBackup)) {
        try {
            $ad = Get-NetAdapter -Name ([string]$e.Adapter) -ErrorAction SilentlyContinue
            if (-not $ad -and $e.Desc) { $ad = @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.InterfaceDescription -eq [string]$e.Desc })[0] }
            if (-not $ad) { throw 'the adapter is gone' }
            $cur = Get-NetAdapterAdvancedProperty -Name $ad.Name -RegistryKeyword ([string]$e.Keyword) -ErrorAction Stop
            $v = [string]$e.Value
            if ($v -eq '') { $v = "$($cur.RegistryDefaultValue)" }
            if ($v -ne '' -and "$($cur.RegistryValue)" -ne $v) {
                Set-NetAdapterAdvancedProperty -Name $ad.Name -RegistryKeyword ([string]$e.Keyword) -RegistryValue $v -NoRestart -ErrorAction Stop
            }
        } catch { $failed++; Write-Log "     Couldn't put back $($e.Keyword) on $($e.Adapter): $($_.Exception.Message)" }
    }
    Clear-WifiNicCache
    if ($failed) { throw 'Some Wi-Fi settings could not be put back; the saved values are kept, so you can try again.' }
    Remove-Item -LiteralPath $f -Force
}
# <<< wifi-lagfix

# >>> nvidia-debloat-fix (29 Nov 2026)
# Undoes undocumented NVIDIA driver (nvlddmkm / Resource Manager) registry values that "NVIDIA regs" scripts
# set: power and clock gating, P-states, ASPM, thermal policy, HDCP, DPC queueing and preemption. They are
# not NVIDIA-documented, many date from older GPU generations, and they can hurt frame pacing and input feel on
# current drivers. RGF21 itself never sets them; the old RGF21 OS toolkit's "NVIDIA Regs.bat" did.
# Apply removes every listed value that is present (NVIDIA display class keys, the class root that a broken
# script writes to when it finds no GPU, nvlddmkm and GraphicsDrivers) after saving it to
# %LOCALAPPDATA%\cali tweaks\nv-rm-removed.json. Revert writes exactly those saved values back.
$nvRmBackupFile = Join-Path $env:LOCALAPPDATA 'cali tweaks\nv-rm-removed.json'
$nvRmClassRoot = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
$nvRmNames = @(
    'RmPowerFeature', 'RmPowerFeature2', 'RMHdcpKeyglobZero', 'RMDisablePerIntrDPCQueueing', 'RMGC6Feature',
    'RMGC6Parameters', 'RmFbsrPagedDMA', 'RMDisablePostL2Compression', 'RMDisableLRCCoalescing',
    'RmGpsPsEnablePerCpuCoreDpc', 'RMBandwidthFeature', 'RMBandwidthFeature2', 'RmOptp2LowerMclk',
    'RmOverrideIdleSlowdownSettings', 'ThermalPolicySW1', 'RmLpwrCacheStatsOnD3', 'RmLpwrFgRppg',
    'RMD3Feature', 'RMElcg', 'RM2644249', 'RMBlcg', 'RMElpg', 'RMSlcg', 'RMClkSlowDown', 'RMFspg',
    'RmThermalCacheDisable', 'RmDisableACPI', 'RM303107', 'RMEnableASPMAtLoad', 'RMEnableASPMPublicBits',
    'RMResetPerfMonD4', 'RmFbsrWDDMMode', 'RM592311', 'RMDisableEDC', 'RMElpgStateOnInit',
    'RmPgCtrlDiParameters', 'RmThermPolicyOverride', 'RmThermPolicySwSlowdownOverride', 'RmGpsACPIType',
    'RmGpsCpuUtilPoll', 'RmMIONoPowerOff', 'RMNvLinkControlLinkPM', 'RmEnableNoiseAwarePll',
    'RMDisableOptimalPowerForPadlinkPll', 'RMPexPowerSavings', 'RM2779240', 'RmClkPowerOffDramPllWhenUnused',
    'RMOPSB', 'DisableDynamicPstate', 'RMDidleFeatureGC5', 'RMDisableGpuASPMFlags', 'SlideMCLK',
    'RMForceRtd3D3Hot', 'RMNvlinkUPHYInitControl', 'RmGpsGenoa', 'RM580312', 'RMBug2519005War',
    'RmCeElcgWar1895530', 'RmWar1760398', 'RMLpwrArch', 'RMLpwrEiClient', 'RmLpwrCtrlMsDifrCgParameters',
    'RmDwbMscg', 'RmPgCtrlParameters', 'RmDisableInforomBBX', 'RMGpuOperationMode',
    'RmLpwrCtrlGrRgParameters', 'RmPgCtrlGrParameters', 'DisablePreemption', 'DisableCudaContextPreemption',
    'EnableMidBufferPreemption', 'EnableMidGfxPreemption', 'EnableMidGfxPreemptionVGPU',
    'EnableMidBufferPreemptionForHighTdrTimeout', 'EnableCEPreemption', 'EnableAsyncMidBufferPreemption',
    'EnablePreemption', 'PowerMizerEnable', 'PowerMizerLevel', 'PowerMizerLevelAC', 'PerfLevelSrc',
    'DisableWriteCombining'
)
function Get-NvRmPaths {
    $nvRmClassRoot
    foreach ($k in @(Get-ChildItem -LiteralPath $nvRmClassRoot -ErrorAction SilentlyContinue)) {
        if ($k.PSChildName -notmatch '^\d{4}$') { continue }
        $p = Get-ItemProperty -LiteralPath $k.PSPath -ErrorAction SilentlyContinue
        if ("$($p.ProviderName)" -match 'NVIDIA' -or "$($p.MatchingDeviceId)" -match 'ven_10de') { Join-Path $nvRmClassRoot $k.PSChildName }
    }
    'HKLM:\SYSTEM\CurrentControlSet\Services\nvlddmkm'
    'HKLM:\SYSTEM\CurrentControlSet\Services\nvlddmkm\Parameters'
    'HKLM:\SYSTEM\CurrentControlSet\Services\nvlddmkm\Global\NVTweak'
    'HKLM:\SYSTEM\CurrentControlSet\Services\nvlddmkm\NVAPI'
    'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers'
    'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\Power'
    'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers\Scheduler'
}
function Get-NvRmFound {
    foreach ($path in @(Get-NvRmPaths)) {
        $k = Get-Item -LiteralPath $path -ErrorAction SilentlyContinue
        if (-not $k) { continue }
        $have = @($k.GetValueNames())
        foreach ($n in $nvRmNames) {
            $hit = @($have | Where-Object { $_ -eq $n }) | Select-Object -First 1
            if (-not $hit) { continue }
            $kind = [string]$k.GetValueKind($hit)
            $v = $k.GetValue($hit, $null, 'DoNotExpandEnvironmentNames')
            if ($kind -eq 'Binary') { $v = [Convert]::ToBase64String([byte[]]$v) }
            elseif ($kind -eq 'MultiString') { $v = @($v) }
            elseif ($kind -in 'DWord', 'QWord') { $v = [string]$v }
            [pscustomobject]@{ P = $path; N = [string]$hit; T = $kind; V = $v }
        }
    }
}
function Read-NvRmBackup {
    try { @((Get-Content -LiteralPath $nvRmBackupFile -Raw -ErrorAction Stop | ConvertFrom-Json).values) } catch { @() }
}
function Test-NvRmClean { @(Get-NvRmFound).Count -eq 0 }
function Remove-NvRmTweaks {
    $found = @(Get-NvRmFound)
    $saved = @(Read-NvRmBackup | Where-Object { $_ })
    $dir = Split-Path $nvRmBackupFile -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    foreach ($f in $found) {
        if (-not (@($saved | Where-Object { $_.P -eq $f.P -and $_.N -eq $f.N }).Count)) { $saved += $f }
    }
    [IO.File]::WriteAllText($nvRmBackupFile, (@{ values = @($saved) } | ConvertTo-Json -Depth 5 -Compress), [Text.Encoding]::ASCII)
    $n = 0
    foreach ($f in $found) {
        try { Remove-ItemProperty -LiteralPath $f.P -Name $f.N -Force -ErrorAction Stop; $n++ }
        catch { Write-Log "     Could not remove $($f.N): $($_.Exception.Message)" }
    }
    Write-Log "     Removed $n NVIDIA driver registry value(s). They are saved in $nvRmBackupFile; Undo puts them back. Restart to finish."
}
function Restore-NvRmTweaks {
    $saved = @(Read-NvRmBackup | Where-Object { $_ })
    $n = 0
    foreach ($s in $saved) {
        if (-not (Test-Path -LiteralPath $s.P)) { continue }
        try {
            $v = $s.V
            switch ([string]$s.T) {
                'DWord'       { $x = [int64]$s.V; if ($x -gt [int32]::MaxValue) { $x -= 4294967296 }; $v = [int32]$x }
                'QWord'       { $v = [int64]$s.V }
                'Binary'      { $v = [Convert]::FromBase64String([string]$s.V) }
                'MultiString' { $v = [string[]]@($s.V) }
                default       { $v = [string]$s.V }
            }
            New-ItemProperty -LiteralPath $s.P -Name $s.N -PropertyType $s.T -Value $v -Force -ErrorAction Stop | Out-Null
            $n++
        } catch { Write-Log "     Could not put back $($s.N): $($_.Exception.Message)" }
    }
    Remove-Item -LiteralPath $nvRmBackupFile -Force -ErrorAction SilentlyContinue
    Write-Log "     Put back $n NVIDIA driver registry value(s). Restart to finish."
}
# <<< nvidia-debloat-fix
