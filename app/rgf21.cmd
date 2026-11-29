<# : RGF21 - double-click this file to start it. The whole app is inside this one file.
@echo off
set "SELF=%~f0"
set "SELF=%SELF:'=''%"
rem 4.4.3: not elevated yet - ask for admin here, before PowerShell reads the whole app (it used to read it twice).
if /i not "%~1"=="/elevated" fltmc >nul 2>&1 || (
  start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "try { Start-Process -FilePath '%SELF%' -ArgumentList '/elevated' -Verb RunAs -WindowStyle Hidden -ErrorAction Stop } catch { Add-Type -AssemblyName PresentationFramework; [void][Windows.MessageBox]::Show('RGF21 needs administrator rights to change Windows settings.' + [char]10 + [char]10 + $_.Exception.Message, 'RGF21') }"
  exit /b
)
start "" powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command "& ([scriptblock]::Create([IO.File]::ReadAllText('%SELF%'))) '%SELF%'"
exit /b
#>
param([string]$SelfPath)
<#
  RGF21 (formerly cali tweaks) - a Windows tuning app for gaming PCs. Privacy, ads, gaming,
  NVIDIA, Fortnite, responsiveness, system, power, network, input, Discord,
  services and startup tweaks you switch on and off, plus health checks, an
  installer for game runtimes, a connection test and restore points.

  Every switch shows the real state of the PC. Turning a switch off puts that
  setting back to the Windows (or NVIDIA driver) default. Nothing changes until
  you click Apply, and a restore point is made first.

  To run it: double-click this .cmd file and allow the admin prompt. It needs
  nothing else and works on Windows 10 and 11. The first lines are a tiny
  launcher; everything after them is PowerShell.
#>
$AppVersion = '4.5.1'

# Discord sign-in: the app only opens after you connect a Discord account.
# Make an application at https://discord.com/developers/applications, add
# http://127.0.0.1:53682/callback under OAuth2 > Redirects, and paste its Client ID here.
$DiscordClientId = '1565257415354744832'
$DiscordPort     = 53682
$DiscordRedirect = "http://127.0.0.1:$DiscordPort/callback"

# Premium via Discord: buyers type /premium in our Discord server, the "RGF21" bot sends
# them a Stripe checkout ($10 / month) and records the paid time in ITS database (and gives the
# Premium role in the server). The app asks the bot (POST $PremiumApiUrl with the user's own Discord
# token + this PC's hashed hardware id) at every launch and every $PremiumRecheckHours hours, in the
# background. HARDWARE LOCK: the bot links Premium to the first PC that checks and refuses any other
# PC (hwid_mismatch) until the user runs /resetpc in Discord (once every 30 days). The bot answers
# with a token signed by its private key; the app holds only the PUBLIC key below, so the token can
# be checked but not forged. If the bot can't be reached, a signed token issued in the last
# $PremiumGraceHours hours (for this PC and this Discord account) still counts.
# 4.1: the Premium tweaks, actions and pages are NOT in this file. After the bot confirms Premium,
# the app downloads them from POST $PremiumPackUrl (signed token + this PC's hashed id; the bot checks
# its database again and encrypts the answer for this one request) and keeps them in memory only.
# Offline, the last signed token (max $PremiumGraceHours old) only shows your Premium status - the
# Premium tweaks need the internet. License keys no longer unlock Premium.
$PremiumApiUrl         = 'https://bot.rgf21.com/api/premium/verify'
$PremiumTokenPublicKey = '<RSAKeyValue><Modulus>ti9jxuZ6+o2PrNnzQwxtvV7iHxuqhhCV2ffhSEyKkFISVaDed2uf7yf3wajMNL1mzPmx0dJ6KsbCo9RvxvzDvwQEuU5/n11ADY8nSvxdfTs30u/P9PJ7wtof2KJW+mgo4s75jYNyDh2Dh7s9y7vIRbsE11BF8J0AGVg8RxRxb2WvnLc3+0R8WDC6ndrXRhZee0+sOh0I+/E3/jK+aRd8a7C4uWggcm0nY0s5CDB5Ldjg8am8KYfptzW4h9VD299IrtR11NmjGE9Qgy91iAnWrdI1qnVxtFDq2vPqrBWkX76UW4mmWOBzh/xRvgevmPXL43om2f6A/gMRwFEvAboUMw==</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>'
$HwidSalt              = 'cali-tweaks|hwid|v1'   # never change it: every PC id (and every link) would change
$PremiumGuildId      = '1565275272763277323'   # the RGF21 Discord server (guild) ID (info only)
$PremiumRoleId       = '1572213500095234259'   # the Premium role the RGF21 bot gives (info only)
$DiscordInviteUrl    = 'https://discord.gg/XA2y2KDSkg'   # permanent invite to the RGF21 server
$PremiumBuyUrl       = 'https://rgf21.com/#pricing'   # the Buy Premium button opens the website (Discord login + Stripe checkout)
$PremiumPriceText    = '$10 / month'
$PremiumRecheckHours = 3    # live re-check while the app is open
# Names shown on locked Premium pages (names only - the tweaks come from the server).
$PremiumTeaser = @{
    'AMD' = @('Flip queue size: 1 frame', 'ULPS off (card never powers down)', 'Core clock deep sleep off', 'DMA power gating off', 'Memory stutter mode off', 'AMD telemetry and update tasks off', 'Radeon Software doesn''t start with Windows', 'AMD Crash Defender off', 'AMD External Events Utility off', 'AMD HD Audio off')
    'Discord' = @('Discord hardware acceleration off', 'Discord runs at below-normal priority')
    'Fortnite' = @('Fortnite: Competitive (max FPS) profile', 'ROB RUN: best-performance Windows profile', 'Play button for each installed game', 'V-Sync off', 'Dynamic resolution off', 'Mouse acceleration off', 'Energy saving off', 'Lumen, Nanite and anti-aliasing off', 'Motion blur off', 'Grass off', 'FPS counter on', 'Lobby videos off', '3D headphones', 'Lock the settings file')
    'Interrupts' = @('Graphics card interrupts on their own core', 'Graphics card on MSI interrupts', 'Mouse and keyboard USB on their own core', 'USB controllers and hubs never sleep', 'Network card on MSI interrupts', 'Interrupt moderation off')
    'Input' = @('Mouse acceleration off', 'Mouse Keys shortcut off', 'Keyboard and mouse never sleep', 'Fastest key repeat', 'Alt+Shift language switching off')
    'NVIDIA' = @('Low latency mode: On', 'Power management: prefer maximum performance', 'Preferred refresh rate: highest available', 'Vertical sync: force off', 'Maximum performance everywhere', 'Texture filtering: high performance', 'DLSS: newest model in every game', 'Shader cache: unlimited', 'OpenGL games: 1 frame queued', 'Threaded optimization: On', 'Vulkan and OpenGL present through DirectX', 'NVIDIA telemetry off', 'Ansel off', 'NVIDIA telemetry and update tasks off', 'NVIDIA Control Panel off the desktop menu', 'NVIDIA HD Audio off', 'Remove risky NVIDIA driver registry tweaks', 'NVIDIA App off (stays installed)', 'NVIDIA network service off', 'NVIDIA GameStream service off', 'NVIDIA tray icon off')
    'Network' = @('Match packet size (MTU) to your line', 'Network card: all power saving off', 'Network card: strip to gaming essentials', 'Network card never sleeps', 'Nagle and delayed ACK off', 'No network throttling', 'Network data usage monitor off', 'Game traffic priority (QoS)', 'No uploading updates to other PCs', 'Cap background update downloads', 'LLMNR off')
    'Power' = @('Use the RGF21 Ultimate Performance plan', 'No CPU power throttling', 'USB selective suspend off', 'USB 3 link power saving off', 'PCIe link power saving off', 'Fast Startup off', 'Hibernation off')
    'Responsiveness' = @('Instant menus', 'Window and taskbar animations off', 'Transparency effects off', 'No startup app delay', 'Store apps can''t run in the background', 'Edge doesn''t run in the background')
    'Services' = @('Downloaded Maps Manager', 'Retail demo', 'Error reporting', 'Phone service', 'Parental controls', 'NFC payments and Wallet', 'Distributed link tracking', 'Developer diagnostics', 'Event forwarding and performance logs', 'Windows Insider', 'Media sharing', 'AllJoyn router', 'Smart cards', 'Domain sign-in', 'Offline files', 'Sensors', 'Mobile hotspot', 'Remote management (WinRM)', 'Rarely used network services', 'Embedded mode', 'Hyper-V services', 'Bluetooth', 'Dynamic Lock', 'Camera frame server', 'Scanners and cameras (WIA)', 'Remote Desktop host', 'Printing', 'AutoPlay', 'Location', 'Windows Hello face and fingerprint', 'Network discovery', 'Internet connection sharing', 'Distributed transactions', 'Diagnostic policy', 'Program compatibility assistant', 'Secondary logon', 'SysMain (Superfetch)', 'Windows Search indexing', 'Xbox services')
    'System' = @('Windows Update leaves your drivers alone', 'No surprise update restarts', 'Windows Update off completely', 'UAC prompts off', 'CPU temperature sensor', 'Memory compression off', 'No last-access timestamps', 'No short 8.3 file names', 'Defender scans use at most 20% CPU', 'Memory integrity off')
}
$PremiumGraceHours   = 24   # offline: show Premium status from the last signed token this long
$PremiumPackUrl      = 'https://bot.rgf21.com/api/premium/pack'   # Premium tweaks (memory only, never saved)
$FreePackUrl         = 'https://bot.rgf21.com/api/free/pack'      # free tweaks and tools (memory only, after sign-in)
$PremiumUndoUrl      = 'https://bot.rgf21.com/api/premium/undo'   # undo list for Premium tweaks (no Premium needed)
$PremiumReconfirmMinutes = 10   # applying a Premium tweak re-checks with the bot if the last check is older

# Privacy: the app never sends your PC specs, location or Windows user anywhere. For Premium it sends
# only your Discord sign-in token and a one-way hash of this PC's ids (not the ids) to $PremiumApiUrl.
# Automatic bug reports (Settings, on by default): when something fails, a short redacted report (app
# version, Windows build, the error, the last 40 log lines) goes to $BugReportUrl - see Send-BugReport.

# Premium: without it only the basic pages open; a license key unlocks every page. Keys are signed
# offline with a private key (build\tools\cali-license.ps1); the app holds only the matching PUBLIC
# key below, so a key can be verified but never forged, with no server and no phone-home. Keys can
# be perpetual or dated. Where buyers get a key - set your own store/contact link:
$LicenseRequireMachine = $true   # only accept keys locked to a PC (made with the buyer's PC ID); $false also accepts unlocked keys
$StoreUrl = ''   # e.g. 'https://your-store-link' - empty just tells buyers to contact the seller
$LicensePublicKey = '<RSAKeyValue><Modulus>z3F1TWyiixPJnOl2ASy1PnuHtp060MuN11RD/2hjrc1UMF2MTlwNSwtO12JF3RO6b+Rl6dy5Lf4tr2Aqblu6OOkI7mtc0SOSO2y3L4U05wOnAz9pjGnoWKhZq/Hq8boWhWCTA5N7R5N0lWtMIUaaNontekgzLamq65zESYo2bd03PQtmq0j7nAyDBHTTUOyzbrXfAC3UXcbF2/qSEFjpTpWgGmMQkfvW0odkgmqGD6SBoQF7cid4NDWO2fEEMDq0MZc50ax/vWxgr6EEx3xX7L1pd7p9grSzz8N14Iii/qN2++beX+XxYEj3IfYyIoSNkDb6w9fByGHMd/H7AnPHNQ==</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>'

# --- Admin ---------------------------------------------------------------------------
# Not elevated yet: start this same file again as administrator, then quit.
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole(
    [Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) {
    try {
        if (-not $SelfPath -or -not (Test-Path -LiteralPath $SelfPath)) { throw 'Start RGF21 by double-clicking its .cmd file.' }
        Start-Process -FilePath $SelfPath -Verb RunAs -WindowStyle Hidden
    } catch {
        Add-Type -AssemblyName PresentationFramework
        [void][Windows.MessageBox]::Show("RGF21 needs administrator rights to change Windows settings.`n`n$($_.Exception.Message)", 'RGF21')
    }
    return
}

# --- Startup work in the background (4.4.3) -----------------------------------------------------
# While the rest of the app loads, background threads read the hardware facts the app needs (board
# and disk serials for the hardware id, graphics cards, CPU maker, battery) and open the PowerShell
# runspaces that the first download and the first PC check use, so none of it waits on the window.
$script:HwProbe = $null
try {
    $hpPs = [powershell]::Create()
    [void]$hpPs.AddScript({
        $r = @{}
        try { $r.Board = [string](@(Get-CimInstance Win32_BaseBoard -ErrorAction Stop) | Select-Object -First 1).SerialNumber; $r.BoardOk = $true } catch { }
        try { $r.Vol = [string](Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'" -ErrorAction Stop).VolumeSerialNumber; $r.VolOk = $true } catch { }
        try { $r.Gpus = @(Get-CimInstance Win32_VideoController -ErrorAction Stop); $r.GpusOk = $true } catch { }
        try { $r.CpuMfr = [string](@(Get-CimInstance Win32_Processor -ErrorAction Stop) | Select-Object -First 1).Manufacturer; $r.CpuOk = $true } catch { }
        try { $r.Battery = [int]@(Get-CimInstance Win32_Battery -ErrorAction Stop).Count; $r.BatteryOk = $true } catch { }
        $r
    }.ToString())
    $script:HwProbe = @{ PS = $hpPs; Handle = $hpPs.BeginInvoke(); Result = $null }
} catch { $script:HwProbe = $null }
# The probe's answer (waits for it the first time; @{} if it failed - callers then ask Windows directly).
function Get-HwProbe {
    $p = $script:HwProbe
    if (-not $p) { return @{} }
    if ($null -eq $p.Result) {
        $r = $null
        try {
            if ($p.Handle.AsyncWaitHandle.WaitOne(15000)) { $r = @($p.PS.EndInvoke($p.Handle))[0]; $p.PS.Dispose() }
        } catch { }
        # (not $r.BaseObject: on a hashtable that reads the key 'BaseObject')
        $p.Result = $(if ($r -is [hashtable]) { [hashtable]$r } else { @{} })
    }
    $p.Result
}
# Runspaces opened ahead of time on a background thread. Use-SpareRunspace returns it once open
# (or $null if it failed - the caller then makes one the old way).
function New-SpareRunspace([switch]$Sta) {
    try { $rs = [runspacefactory]::CreateRunspace(); if ($Sta) { $rs.ApartmentState = 'STA' }; $rs.OpenAsync(); $rs } catch { $null }
}
function Use-SpareRunspace($Spare) {
    if (-not $Spare) { return $null }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    while (('BeforeOpen', 'Opening' -contains [string]$Spare.RunspaceStateInfo.State) -and $sw.ElapsedMilliseconds -lt 15000) { Start-Sleep -Milliseconds 5 }
    if ([string]$Spare.RunspaceStateInfo.State -eq 'Opened') { return $Spare }
    try { $Spare.Dispose() } catch { }
    $null
}
$script:SpareFetchRs = New-SpareRunspace          # the free pack download
$script:SpareJobRs   = New-SpareRunspace -Sta     # the first PC check

# --- Engine --------------------------------------------------------------------------
# Everything that reads or changes Windows lives here. The window loads it to get
# the list of tweaks; a background runspace loads it again to do the real work,
# so the window never freezes.
$Engine = {
$ErrorActionPreference = 'Stop'

# 4.4.3: C# helpers are compiled once and kept as a DLL in Program Files (only admins can write
# there), named by a hash of their source, so later starts load them in a few milliseconds instead
# of running the C# compiler each time (about 0.3 to 1 second per helper). Any problem: compiled
# in memory like before.
function Add-RgfType([string]$Source, [string]$TypeName, [string[]]$References = @()) {
    if ($TypeName -as [type]) { return }
    try {
        $sha = [Security.Cryptography.SHA256]::Create()
        try { $key = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes(('{0}|{1}|{2}|{3}' -f $Source, ($References -join ','), [Environment]::Version, [IntPtr]::Size)))) -replace '-', '').Substring(0, 24).ToLower() }
        finally { $sha.Dispose() }
        $dir = Join-Path $env:ProgramFiles 'cali tweaks\types'
        $dll = Join-Path $dir (($TypeName -replace '[^A-Za-z0-9]', '_') + '-' + $key + '.dll')
        if (-not (Test-Path -LiteralPath $dll)) {
            if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
            $tmp = Join-Path $dir ('{0}-{1}.{2}-{3}.tmp.dll' -f ($TypeName -replace '[^A-Za-z0-9]', '_'), $key, [Diagnostics.Process]::GetCurrentProcess().Id, [Threading.Thread]::CurrentThread.ManagedThreadId)
            if ($References.Count) { Add-Type -TypeDefinition $Source -OutputAssembly $tmp -OutputType Library -ReferencedAssemblies $References -ErrorAction Stop }
            else { Add-Type -TypeDefinition $Source -OutputAssembly $tmp -OutputType Library -ErrorAction Stop }
            try { Move-Item -LiteralPath $tmp -Destination $dll -Force -ErrorAction Stop } catch { if (Test-Path -LiteralPath $dll) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue } else { $dll = $tmp } }
        }
        if (-not ($TypeName -as [type])) { Add-Type -Path $dll -ErrorAction Stop }
        if ($TypeName -as [type]) { return }
    } catch { }
    if ($References.Count) { Add-Type -TypeDefinition $Source -ReferencedAssemblies $References } else { Add-Type -TypeDefinition $Source }
}

$pol         = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows'
$upol        = 'HKCU:\Software\Policies\Microsoft\Windows'
$cdm         = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\ContentDeliveryManager'
$adv         = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced'
$sysProf     = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Multimedia\SystemProfile'
$gamesKey    = "$sysProf\Tasks\Games"
$dxKey       = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
$fsKey       = 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem'
$ifeo        = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options'
$accKeys     = 'StickyKeys', 'Keyboard Response', 'ToggleKeys', 'MouseKeys'
$eeeProps    = 'Energy-Efficient Ethernet', 'Advanced EEE', 'Green Ethernet', 'Gigabit Lite', 'Power Saving Mode'
# Every power-saving / wake knob a network driver exposes, matched by registry keyword and set to 0.
# EEE patterns are anchored so they can't catch IEEE11nMode (the 802.11 wireless-mode setting).
$nicPowerKw  = '*EEE', 'EEE*', '*GreenEthernet*', '*GigaLite*', '*SelectiveSuspend*', 'PowerSavingMode', '*UlpMode*', 'ULPMode',
               '*ReduceSpeed*', '*AutoDisableGigabit*', 'EnablePME', 'AutoPowerSaveModeSleep', '*EnergyDetect*', '*PowerDownPll*'
# Features a game never uses that can add latency or spurious wake-ups.
$nicBloatKw  = '*FlowControl*', '*WakeOnMagicPacket*', '*WakeOnPattern*', 'WakeOnLink', 'S5WakeOnLan', '*ModernStandbyWoL*'
$qosPrefix   = 'Gaming QoS - '
$fortniteIni = "$env:LOCALAPPDATA\FortniteGame\Saved\Config\WindowsClient\GameUserSettings.ini"

$guidPattern  = '[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}'
$subPcie      = '501a4d13-42af-4429-9fd1-a8218c268e20'
$subUsb       = '2a737441-1930-4402-8d77-b2bebba308a3'

$nativeCode = @'
using System;
using System.Collections;
using System.Collections.Generic;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;

public static class CaliNative {
    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE {
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
        public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
        public int dmFields, dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
        public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
        public short dmLogPixels;
        public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
        public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplaySettings(string device, int mode, ref DEVMODE dm);

    [DllImport("powrprof.dll")]
    static extern bool GetPwrCapabilities(byte[] caps);

    // Width, height and refresh rate of the main display, plus the highest refresh rate at that resolution.
    public static int[] Display() {
        DEVMODE dm = new DEVMODE();
        dm.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
        if (!EnumDisplaySettings(null, -1, ref dm)) return new int[] { 0, 0, 0, 0 };
        int w = dm.dmPelsWidth, h = dm.dmPelsHeight, hz = dm.dmDisplayFrequency, max = hz;
        for (int i = 0; EnumDisplaySettings(null, i, ref dm); i++) {
            if (dm.dmPelsWidth == w && dm.dmPelsHeight == h && dm.dmDisplayFrequency > max) max = dm.dmDisplayFrequency;
        }
        return new int[] { w, h, hz, max };
    }

    // { firmware supports hibernation (S4), hibernation file present }
    public static bool[] Hibernation() {
        byte[] caps = new byte[256];
        if (!GetPwrCapabilities(caps)) return new bool[] { false, false };
        return new bool[] { caps[6] != 0, caps[8] != 0 };
    }

    // Every resolution the main display offers, largest first, as "1920x1080".
    public static string[] Modes() {
        DEVMODE dm = new DEVMODE();
        dm.dmSize = (short)Marshal.SizeOf(typeof(DEVMODE));
        List<long> seen = new List<long>();
        for (int i = 0; EnumDisplaySettings(null, i, ref dm); i++) {
            long key = (long)dm.dmPelsWidth * 100000 + dm.dmPelsHeight;
            if (dm.dmPelsWidth >= 800 && !seen.Contains(key)) seen.Add(key);
        }
        seen.Sort();
        seen.Reverse();
        List<string> list = new List<string>();
        foreach (long k in seen) list.Add((k / 100000) + "x" + (k % 100000));
        return list.ToArray();
    }

    [DllImport("ntdll.dll")]
    static extern int NtQueryTimerResolution(out uint coarsest, out uint finest, out uint current);

    // The Windows timer step in milliseconds: { coarsest, finest, right now }.
    public static double[] TimerResolution() {
        uint coarsest, finest, current;
        if (NtQueryTimerResolution(out coarsest, out finest, out current) != 0) return new double[] { 0, 0, 0 };
        return new double[] { coarsest / 10000.0, finest / 10000.0, current / 10000.0 };
    }
}

// NVIDIA driver settings (the driver's profile database), through nvapi64.dll, which
// comes with every NVIDIA driver. Functions are looked up by their NVAPI interface IDs;
// the struct sizes and offsets are those of the NVAPI SDK.
public static class CaliNv {
    [DllImport("nvapi64.dll", EntryPoint = "nvapi_QueryInterface", CallingConvention = CallingConvention.Cdecl)]
    static extern IntPtr QueryInterface(uint id);

    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NoArgs();
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int NewSession(out IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int OnSession(IntPtr session);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int GetProfile(IntPtr session, out IntPtr profile);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int OnFile(IntPtr session, IntPtr path);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int FindApp(IntPtr session, IntPtr exe, out IntPtr profile, IntPtr app);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int ProfileInfo(IntPtr session, IntPtr profile, IntPtr info);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int EnumSettings(IntPtr session, IntPtr profile, uint start, ref uint count, IntPtr settings);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int SetSetting(IntPtr session, IntPtr profile, IntPtr setting);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int OnSetting(IntPtr session, IntPtr profile, uint id);
    [UnmanagedFunctionPointer(CallingConvention.Cdecl)] delegate int ErrorText(int status, StringBuilder text);

    const int SettingSize = 12320, SettingVer = SettingSize | (1 << 16);   // NVDRS_SETTING
    const int IdAt = 4100, TypeAt = 4104, ValueAt = 8220;
    const int ProfileSize = 4116, ProfileVer = ProfileSize | (1 << 16);    // NVDRS_PROFILE
    const int AppSize = 12296, AppVer = AppSize | (1 << 16);               // NVDRS_APPLICATION v1
    const int NotFound = -160;                                             // NVAPI_SETTING_NOT_FOUND
    static readonly object Gate = new object();
    static IntPtr session, globalProfile;

    static T Fn<T>(uint id) where T : class {
        IntPtr p = QueryInterface(id);
        if (p == IntPtr.Zero) throw new Exception("this NVIDIA driver is too old to change its settings from here.");
        return Marshal.GetDelegateForFunctionPointer(p, typeof(T)) as T;
    }

    static void Check(int status, string what) {
        if (status == 0) return;
        StringBuilder text = new StringBuilder(64);
        try { Fn<ErrorText>(0x6C2D048C)(status, text); } catch { }
        if (text.Length == 0) text.Append("NVAPI error " + status);
        throw new Exception("Couldn't " + what + " (" + text + ").");
    }

    static IntPtr Zeroed(int bytes) {
        IntPtr p = Marshal.AllocHGlobal(bytes);
        Marshal.Copy(new byte[bytes], 0, p, bytes);
        return p;
    }

    // NvAPI_UnicodeString: a fixed buffer of 2048 UTF-16 characters.
    static IntPtr Unicode(string text) {
        IntPtr p = Zeroed(4096);
        byte[] bytes = Encoding.Unicode.GetBytes(text);
        Marshal.Copy(bytes, 0, p, Math.Min(bytes.Length, 4094));
        return p;
    }

    // The global profile is what the NVIDIA Control Panel calls Global Settings.
    static void Open() {
        Check(Fn<NoArgs>(0x0150E828)(), "load NVAPI");
        Check(Fn<NewSession>(0x0694D52E)(out session), "open the driver settings");
        Check(Fn<OnSession>(0x375DBD6B)(session), "read the driver settings");
        Check(Fn<GetProfile>(0x617BFF9F)(session, out globalProfile), "find the global profile");
    }

    static void Close() {
        if (session != IntPtr.Zero) Fn<OnSession>(0xDAD9CFF8)(session);
        session = IntPtr.Zero;
        globalProfile = IntPtr.Zero;
    }

    static void Save() { Check(Fn<OnSession>(0xFCBC7E14)(session), "save the driver settings"); }

    // A copy of every driver setting, made once before the first change so it can be restored.
    static void Backup(string file) {
        if (string.IsNullOrEmpty(file) || File.Exists(file)) return;
        Directory.CreateDirectory(Path.GetDirectoryName(file));
        IntPtr path = Unicode(file);
        try { Check(Fn<OnFile>(0x2BE25DF8)(session, path), "back up the driver settings"); }
        finally { Marshal.FreeHGlobal(path); }
    }

    // The profile the driver has for an .exe, or zero when it has none.
    static IntPtr AppProfile(string exe) {
        IntPtr name = Unicode(exe), app = Zeroed(AppSize);
        try {
            Marshal.WriteInt32(app, 0, AppVer);
            IntPtr profile;
            return Fn<FindApp>(0xEEE566B2)(session, name, out profile, app) == 0 ? profile : IntPtr.Zero;
        } finally { Marshal.FreeHGlobal(name); Marshal.FreeHGlobal(app); }
    }

    static string ProfileName(IntPtr profile) {
        IntPtr info = Zeroed(ProfileSize);
        try {
            Marshal.WriteInt32(info, 0, ProfileVer);
            return Fn<ProfileInfo>(0x61CD6FD6)(session, profile, info) == 0 ? Marshal.PtrToStringUni(IntPtr.Add(info, 4)) : "";
        } finally { Marshal.FreeHGlobal(info); }
    }

    // A profile's DWORD settings as "0x1057EB71" -> value, plus its "name".
    static Hashtable Settings(IntPtr profile) {
        Hashtable values = new Hashtable();
        values["name"] = ProfileName(profile);
        const int chunk = 32;
        IntPtr buf = Marshal.AllocHGlobal(SettingSize * chunk);
        try {
            for (uint start = 0; ; start += chunk) {
                Marshal.Copy(new byte[SettingSize * chunk], 0, buf, SettingSize * chunk);
                for (int i = 0; i < chunk; i++) Marshal.WriteInt32(buf, i * SettingSize, SettingVer);
                uint count = chunk;
                if (Fn<EnumSettings>(0xAE3039DA)(session, profile, start, ref count, buf) != 0) break;
                for (int i = 0; i < count; i++) {
                    int at = i * SettingSize;
                    if (Marshal.ReadInt32(buf, at + TypeAt) != 0) continue;
                    values[string.Format("0x{0:X8}", (uint)Marshal.ReadInt32(buf, at + IdAt))] = (long)(uint)Marshal.ReadInt32(buf, at + ValueAt);
                }
                if (count < chunk) break;
            }
        } finally { Marshal.FreeHGlobal(buf); }
        return values;
    }

    // null: the global profile. Otherwise the profile of each .exe that has one.
    static List<IntPtr> Targets(string[] exes) {
        List<IntPtr> list = new List<IntPtr>();
        if (exes == null) { list.Add(globalProfile); return list; }
        foreach (string exe in exes) {
            IntPtr p = AppProfile(exe);
            if (p != IntPtr.Zero && !list.Contains(p)) list.Add(p);
        }
        return list;
    }

    // The global profile under "global", and each .exe's own profile under the .exe name
    // (exes the driver has no profile for are left out). A setting that isn't listed
    // is at the driver default.
    public static Hashtable Read(string[] exes) {
        lock (Gate) {
            try {
                Open();
                Hashtable result = new Hashtable();
                result["global"] = Settings(globalProfile);
                foreach (string exe in exes ?? new string[0]) {
                    IntPtr p = AppProfile(exe);
                    if (p != IntPtr.Zero) result[exe] = Settings(p);
                }
                return result;
            } finally { Close(); }
        }
    }

    // Sets DWORD settings in the target profiles and saves them in one go.
    // Returns how many profiles changed.
    public static int Set(string[] exes, uint[] ids, uint[] values, string backupFile) {
        lock (Gate) {
            IntPtr setting = Marshal.AllocHGlobal(SettingSize);
            try {
                Open();
                List<IntPtr> targets = Targets(exes);
                if (targets.Count == 0) return 0;
                Backup(backupFile);
                for (int i = 0; i < ids.Length; i++) {
                    Marshal.Copy(new byte[SettingSize], 0, setting, SettingSize);
                    Marshal.WriteInt32(setting, 0, SettingVer);
                    Marshal.WriteInt32(setting, IdAt, (int)ids[i]);
                    Marshal.WriteInt32(setting, ValueAt, (int)values[i]);
                    foreach (IntPtr p in targets) Check(Fn<SetSetting>(0x577DD202)(session, p, setting), "change the setting");
                }
                Save();
                return targets.Count;
            } finally { Marshal.FreeHGlobal(setting); Close(); }
        }
    }

    // Puts settings in the target profiles back to the driver default and saves.
    public static int Reset(string[] exes, uint[] ids, string backupFile) {
        lock (Gate) {
            try {
                Open();
                List<IntPtr> targets = Targets(exes);
                if (targets.Count == 0) return 0;
                Backup(backupFile);
                foreach (uint id in ids) {
                    foreach (IntPtr p in targets) {
                        int status = Fn<OnSetting>(0x53F0381E)(session, p, id);       // restore the default
                        if (status != 0 && status != NotFound) {
                            status = Fn<OnSetting>(0xE4A26362)(session, p, id);       // or delete the value
                            if (status != NotFound) Check(status, "reset the setting");
                        }
                    }
                }
                Save();
                return targets.Count;
            } finally { Close(); }
        }
    }

    // Replaces every driver setting with the backup.
    public static void Restore(string backupFile) {
        lock (Gate) {
            IntPtr path = Unicode(backupFile);
            try {
                Open();
                Check(Fn<OnFile>(0xD3EDE889)(session, path), "read the backup");
                Save();
            } finally { Marshal.FreeHGlobal(path); Close(); }
        }
    }
}
'@

function Initialize-Native { if (-not ('CaliNative' -as [type])) { Add-RgfType $nativeCode 'CaliNative' } }

function Write-Log([string]$Message) {
    if ($sync -and $sync.Log) { $sync.Log.Enqueue($Message) } else { Write-Host $Message }
}

# --- Registry --------------------------------------------------------------------------
# One registry value: what it is when the tweak is on, and the Windows default
# when it's off ($null = the value doesn't exist). Not named R: that's an alias.
function RegEntry($Path, $Name, $On, $Off, $Type = 'DWord') { @{ P = $Path; N = $Name; On = $On; Off = $Off; T = $Type } }

function Get-RegValue([string]$Path, [string]$Name) {
    if (-not (Test-Path $Path)) { return $null }
    $key = Get-Item $Path
    if ($key.GetValueNames() -contains $Name) { return $key.GetValue($Name) }
    $null
}

function Set-RegValue([string]$Path, [string]$Name, $Value, [string]$Type) {
    if ($null -eq $Value) {
        if (Test-Path $Path) { Remove-ItemProperty -Path $Path -Name $Name -ErrorAction SilentlyContinue }
        return
    }
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    New-ItemProperty -Path $Path -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
}

function Format-RegValue($Value) {
    if ($null -eq $Value) { return 'not set' }
    if ($Value -is [int] -and $Value -lt 0) { return '0x{0:X8}' -f $Value }
    "$Value"
}

# --- Exact-value undo ---------------------------------------------------------------------
# The real value a setting had BEFORE Cali first changed it, saved per machine. Turning a tweak
# off (or Restore) then puts back the user's own value instead of a generic Windows default.
# Captured once only, so re-applying never overwrites the true original.
function Get-OriginalsPath { Join-Path $env:LOCALAPPDATA 'cali tweaks\originals.json' }
function Read-Originals {
    if ($null -ne $script:OrigCache) { return $script:OrigCache }
    $script:OrigCache = @{}
    $p = Get-OriginalsPath
    if (Test-Path -LiteralPath $p) {
        try { foreach ($pr in (Get-Content -LiteralPath $p -Raw | ConvertFrom-Json).PSObject.Properties) { $script:OrigCache[$pr.Name] = $pr.Value } } catch { }
    }
    $script:OrigCache
}
# Returns $true only if the snapshot file was actually written.
function Write-Originals {
    try {
        $d = Read-Originals
        $o = New-Object PSObject
        foreach ($k in $d.Keys) { $o | Add-Member -NotePropertyName $k -NotePropertyValue $d[$k] -Force }
        $dir = Split-Path (Get-OriginalsPath) -Parent
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
        $o | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Get-OriginalsPath) -ErrorAction Stop
        return $true
    } catch { return $false }
}
# Captures the real original value once. If it cannot be PERSISTED, throws - so the caller never
# applies a change whose exact original we failed to save (it would otherwise only revert to a
# generic default, breaking the exact-undo promise).
function Backup-RegOriginal($Path, $Name) {
    $d = Read-Originals
    $k = "reg|$Path|$Name"
    if ($d.ContainsKey($k)) { return }   # already hold the true original - never overwrite it
    $cur = Get-RegValue $Path $Name
    $d[$k] = @{ absent = ($null -eq $cur); v = $cur }
    if (-not (Write-Originals)) {
        $d.Remove($k)   # don't keep an in-memory original we could not write to disk
        throw "Could not save the undo snapshot (is the disk full or read-only?). This change was skipped so it stays exactly reversible."
    }
}
function Restore-RegOriginal($Path, $Name, $Type) {
    $d = Read-Originals
    $k = "reg|$Path|$Name"
    if (-not $d.ContainsKey($k)) { return $false }
    $e = $d[$k]
    if ($e.absent) { Set-RegValue $Path $Name $null $Type } else { Set-RegValue $Path $Name $e.v $Type }
    $true
}

# --- Hardware lookups -------------------------------------------------------------------
function Get-PrimaryNic {
    # Real network cards only - skip loopback, VPN and virtual adapters that can sit at a lower ifIndex.
    $up = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object {
        $_.Status -eq 'Up' -and $_.InterfaceDescription -notmatch 'Loopback|Virtual|VPN|TAP|TUN|Hyper-V|VMware|VirtualBox|Pseudo|WAN Miniport' })
    if (-not $up) { return $null }
    # Prefer the card that carries the default route - the one actually reaching the internet.
    $gw = Get-NetRoute -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1
    if ($gw) { $p = $up | Where-Object { $_.ifIndex -eq $gw.ifIndex } | Select-Object -First 1; if ($p) { return $p } }
    $up | Sort-Object ifIndex | Select-Object -First 1
}

# Reading scheduled tasks one by one is slow, so they're all read once per check.
function Get-TaskIndex {
    if ($null -eq $script:taskIndex) {
        $script:taskIndex = @{}
        foreach ($t in Get-ScheduledTask -ErrorAction SilentlyContinue) { $script:taskIndex[$t.TaskPath + $t.TaskName] = $t }
    }
    $script:taskIndex
}

# Steam library folders (the main one plus any extra drives in libraryfolders.vdf).
function Get-SteamLibraries {
    $main = "${env:ProgramFiles(x86)}\Steam\steamapps"
    if (-not (Test-Path $main)) { return @() }
    $libs = @($main)
    $vdf = Join-Path $main 'libraryfolders.vdf'
    if (Test-Path $vdf) {
        foreach ($m in [regex]::Matches((Get-Content $vdf -Raw), '"path"\s*"([^"]+)"')) {
            $lib = Join-Path ($m.Groups[1].Value -replace '\\\\', '\') 'steamapps'
            if (Test-Path $lib) { $libs += $lib }
        }
    }
    $libs | Sort-Object -Unique
}

# Game .exe names from Epic and Steam. Epic: every .exe next to the launch file
# (covers anti-cheat variants). Steam: .exe files up to 3 folders deep in each game.
function Get-GameExes {
    if ($null -ne $script:gameExes) { return $script:gameExes }
    $exes = @()
    foreach ($m in Get-ChildItem "$env:ProgramData\Epic\EpicGamesLauncher\Data\Manifests" -Filter *.item -ErrorAction SilentlyContinue) {
        try {
            $item = Get-Content $m.FullName -Raw | ConvertFrom-Json
            $dir = Split-Path (Join-Path $item.InstallLocation $item.LaunchExecutable)
            $exes += Get-ChildItem $dir -Filter *.exe -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Name
        } catch { }
    }
    foreach ($lib in Get-SteamLibraries) {
        foreach ($acf in Get-ChildItem $lib -Filter 'appmanifest_*.acf' -ErrorAction SilentlyContinue) {
            $m = [regex]::Match((Get-Content $acf.FullName -Raw), '"installdir"\s*"([^"]+)"')
            if (-not $m.Success -or $m.Groups[1].Value -eq 'Steamworks Shared') { continue }
            $dir = Join-Path $lib ('common\' + $m.Groups[1].Value)
            $exes += Get-ChildItem $dir -Filter *.exe -Recurse -Depth 3 -ErrorAction SilentlyContinue |
                Where-Object { $_.FullName -notmatch '\\(_CommonRedist|redist|directx|dotnet|vcredist|Engine\\Extras|Prereq)' } |
                Select-Object -ExpandProperty Name
        }
    }
    $script:gameExes = @($exes | Sort-Object -Unique)
    $script:gameExes
}

# Only the real game executables: no launchers, anti-cheat starters, installers or crash reporters.
function Get-GameMainExes {
    Get-GameExes | Where-Object { $_ -notmatch 'Launcher|Bootstrap|Crash|Setup|Redist|Uninst|EAC|_BE|BattlEye|Helper|Updater|Prereq|dxsetup|vc_redist|Report|Service' }
}

# Folders where games live, for Defender exclusions. Only ones that exist.
function Get-GameFolders {
    $folders = New-Object System.Collections.Generic.List[string]
    foreach ($p in "$env:ProgramFiles\Epic Games", "$env:ProgramFiles\EA Games", "${env:ProgramFiles(x86)}\Origin Games",
                   "$env:ProgramFiles\Riot Games", "${env:ProgramFiles(x86)}\Battle.net", "${env:ProgramFiles(x86)}\Ubisoft\Ubisoft Game Launcher\games",
                   "${env:ProgramFiles(x86)}\GOG Galaxy\Games") {
        if ($p -and (Test-Path $p)) { $folders.Add((Resolve-Path $p).Path) }
    }
    foreach ($lib in Get-SteamLibraries) {
        $common = Join-Path $lib 'common'
        if (Test-Path $common) { $folders.Add((Resolve-Path $common).Path) }
    }
    $folders | Sort-Object -Unique
}

# DirectX per-user settings live in one string like "SwapEffectUpgradeEnable=1;VRROptimizeEnable=1;".
function Test-DxToken([string]$Token) { [string](Get-RegValue $dxKey 'DirectXUserGlobalSettings') -match "(^|;)$Token=1;" }
function Set-DxToken([string]$Token, [bool]$On) {
    $v = [string](Get-RegValue $dxKey 'DirectXUserGlobalSettings') -replace "$Token=\d;", ''
    if ($On) { $v += "$Token=1;" }
    if ($v) { Set-RegValue $dxKey 'DirectXUserGlobalSettings' $v 'String' } else { Set-RegValue $dxKey 'DirectXUserGlobalSettings' $null 'String' }
}

# --- Power plans --------------------------------------------------------------------------
function Get-ActiveScheme { [regex]::Match((powercfg /getactivescheme), $guidPattern).Value }

function Get-PowerIndex([string]$Scheme, [string]$Sub, [string]$Setting) {
    $ErrorActionPreference = 'Continue'
    $out = powercfg /qh $Scheme $Sub $Setting 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    $hex = @([regex]::Matches(($out -join "`n"), '0x[0-9a-fA-F]{8}') | Select-Object -Last 2)
    if ($hex.Count -lt 2) { return $null }
    @{ AC = [Convert]::ToInt32($hex[0].Value, 16); DC = [Convert]::ToInt32($hex[1].Value, 16) }
}

function Set-PowerIndex([string]$Scheme, [string]$Sub, [string]$Setting, [int]$AC, [int]$DC) {
    $ErrorActionPreference = 'Continue'
    powercfg /setacvalueindex $Scheme $Sub $Setting $AC 2>$null | Out-Null
    $ok = $LASTEXITCODE -eq 0
    powercfg /setdcvalueindex $Scheme $Sub $Setting $DC 2>$null | Out-Null
    if (-not $ok -or $LASTEXITCODE -ne 0) { throw "This power setting isn't available on this PC." }
}

# --- Services ------------------------------------------------------------------------------
# A service + its Windows default start type, for turning the tweak off.
function SvcEntry($Name, $Default) { @{ N = $Name; D = $Default } }

function Set-ServiceStart([string]$Name, [string]$Mode) {
    $ErrorActionPreference = 'Continue'
    $out = sc.exe config $Name start= $Mode
    if ($LASTEXITCODE -ne 0) { throw "$Name`: $(($out | Out-String).Trim())" }
}

# Gives services a few seconds to stop. Any that are still going are disabled
# already, so they stop for good at the next restart.
function Wait-ServiceStop([string[]]$Names) {
    $left = @()
    for ($i = 0; $i -lt 10; $i++) {
        $left = @($Names | Where-Object { $svc = Get-Service -Name $_ -ErrorAction SilentlyContinue; $svc -and $svc.Status -ne 'Stopped' })
        if (-not $left) { return }
        Start-Sleep -Milliseconds 500
    }
    Write-Log ('     {0} will finish stopping after a restart.' -f ($left -join ', '))
    if ($sync -and $sync.After) { $sync.After['restart'] = $true }
}

function Format-StartType([string]$Mode) {
    switch ($Mode) { 'auto' { 'Automatic' } 'delayed-auto' { 'Automatic (delayed)' } 'demand' { 'Manual' } default { $Mode } }
}

$discordSettings = "$env:APPDATA\discord\settings.json"

# --- NVIDIA ----------------------------------------------------------------------------------
# Driver settings live in the NVIDIA driver's profile database: a global profile (what the
# NVIDIA Control Panel shows as "Manage 3D settings > Global Settings") with the games' own
# profiles on top. The app reads and writes it through nvapi64.dll (CaliNv above), so neither
# the Control Panel nor the NVIDIA App is needed.
$nvBackup        = Join-Path $env:LOCALAPPDATA 'cali tweaks\nvidia-settings-backup.bin'
$nvMissing       = 'Couldn''t read the NVIDIA driver settings on this PC. Reinstalling the NVIDIA driver usually fixes this.'

function Get-FolderSize([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return 0 }
    [double](Get-ChildItem -LiteralPath $Path -Recurse -Force -File -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
}

# What driver installs leave behind: the unpacked installer and downloaded drivers.
function Get-NvLeftoverDirs {
    foreach ($d in "$env:SystemDrive\NVIDIA\DisplayDriver", "$env:ProgramData\NVIDIA Corporation\Downloader") {
        if (Test-Path -LiteralPath $d) { $d }
    }
}

function Clear-NvLeftovers {
    $total = 0
    foreach ($dir in Get-NvLeftoverDirs) {
        $size = Get-FolderSize $dir
        try { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction Stop; $total += $size; Write-Log "     Removed $dir" }
        catch { Write-Log "     Couldn't remove $dir ($($_.Exception.Message))" }
    }
    $root = "$env:SystemDrive\NVIDIA"
    if ((Test-Path -LiteralPath $root) -and -not (Get-ChildItem -LiteralPath $root -Force -ErrorAction SilentlyContinue)) {
        Remove-Item -LiteralPath $root -Force -ErrorAction SilentlyContinue
    }
    Write-Log ('NVIDIA leftovers removed: freed {0:N0} MB.' -f ($total / 1MB))
}

# Windows shows NVIDIA driver versions as 32.0.16.2101; NVIDIA calls that 621.01.
function Format-NvDriverVersion([string]$Version) {
    if ($Version -match '\.(\d+)\.(\d+)$') {
        $d = $Matches[1] + $Matches[2]
        if ($d.Length -ge 5) { $d = $d.Substring($d.Length - 5); return '{0}.{1}' -f $d.Substring(0, 3), $d.Substring(3) }
    }
    $Version
}

$amdPattern      = 'Advanced Micro Devices|\bAMD\b|\bATI\b'
$amdMissing      = 'No AMD Radeon driver on this PC.'
# Update checks and the AMD User Experience Program (telemetry).
$amdUpdateTasks  = '^(AMDInstallLauncher|AMDLinkUpdate|ModifyLinkUpdate|AMDAutoUpdate|AUEPLauncher|StartAUEP)'
# Radeon Software and its recorder starting at sign-in.
$amdStartupTasks = '^(StartCN|StartCNBM|StartDVR)$'

function Test-AmdGpu($Gpu) { "$($Gpu.Name)" -match 'Radeon' -or "$($Gpu.AdapterCompatibility)" -match $amdPattern }

# The direct AMD chipset-driver page for this motherboard, e.g. .../chipsets/am5/x870.html. Reads
# the board chipset from Win32_BaseBoard; falls back to AMD's generic page if it can't tell.
function Get-AmdChipsetUrl {
    try {
        $bb = Get-CimInstance Win32_BaseBoard -ErrorAction SilentlyContinue
        $s = "$($bb.Product) $($bb.Manufacturer) $($bb.Version)".ToUpper()
        # Most-specific first, so X670E matches before X670 and B650E before B650.
        $am5 = 'X870E', 'X870', 'X670E', 'X670', 'B850', 'B840', 'B650E', 'B650', 'A620'
        $am4 = 'X570', 'B550', 'A520', 'X470', 'B450', 'X370', 'B350', 'A320'
        foreach ($c in ($am5 + $am4)) {
            if ($s -match [regex]::Escape($c)) {
                $socket = if ($am5 -contains $c) { 'am5' } else { 'am4' }
                return "https://www.amd.com/en/support/downloads/drivers.html/chipsets/$socket/$($c.ToLower()).html"
            }
        }
    } catch { }
    'https://www.amd.com/en/support/download/drivers.html'
}

# --- Timer resolution service ---------------------------------------------------------------------
# A tiny Windows service, built on this PC from the source below (nothing is downloaded), that
# holds the Windows timer at its finest step (0.5 ms on most PCs) from startup on. Since
# Windows 10 2004 one program's timer request only counts for that program; on Windows 11,
# GlobalTimerResolutionRequests = 1 makes it count for the whole PC again (after a restart).
$timerSvc  = 'CaliTimerResolution'
$timerExe  = Join-Path $env:ProgramFiles 'cali tweaks\CaliTimerResolution.exe'
$timerKey  = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\kernel'
# $timerCode (the service source) comes with the free pack from the server.

function Get-TimerNow { Initialize-Native; [CaliNative]::TimerResolution() }

function Test-TimerService {
    $svc = Get-Service -Name $timerSvc -ErrorAction SilentlyContinue
    [bool]$svc -and $svc.Status -eq 'Running' -and $svc.StartType -eq 'Automatic' -and (Get-RegValue $timerKey 'GlobalTimerResolutionRequests') -eq 1
}

# Stops the service and waits for its process to end, so the .exe can be replaced or deleted.
function Stop-TimerService {
    $svc = Get-Service -Name $timerSvc -ErrorAction SilentlyContinue
    if (-not $svc -or $svc.Status -eq 'Stopped') { return }
    Stop-Service -Name $timerSvc -Force -NoWait -ErrorAction SilentlyContinue
    for ($i = 0; $i -lt 20 -and (Get-Service -Name $timerSvc).Status -ne 'Stopped'; $i++) { Start-Sleep -Milliseconds 250 }
    $procId = (Get-CimInstance Win32_Service -Filter "Name='$timerSvc'").ProcessId
    if ($procId) { Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 300 }
}

# Install-TimerService comes with the free pack.

function Uninstall-TimerService {
    if (Get-Service -Name $timerSvc -ErrorAction SilentlyContinue) {
        Stop-TimerService
        $ErrorActionPreference = 'Continue'
        sc.exe delete $timerSvc | Out-Null
        $ErrorActionPreference = 'Stop'
    }
    Set-RegValue $timerKey 'GlobalTimerResolutionRequests' $null 'DWord'
    Remove-Item -LiteralPath $timerExe -Force -ErrorAction SilentlyContinue
    $dir = Split-Path $timerExe
    if ((Test-Path -LiteralPath $dir) -and -not (Get-ChildItem -LiteralPath $dir -Force)) { Remove-Item -LiteralPath $dir -Force }
}

# --- Fortnite ---------------------------------------------------------------------------------
# GameUserSettings.ini: Fortnite reads it when it starts and rewrites it when it closes, so the
# app only changes it while Fortnite is closed. The first change saves a copy to $fnBackup.
$fnBackup  = Join-Path $env:LOCALAPPDATA 'cali tweaks\fortnite-GameUserSettings-backup.ini'
$fnSection = '/Script/FortniteGame.FortGameUserSettings'
$fnMissing = 'Fortnite''s settings file wasn''t found. Start Fortnite once, then check again.'

function Test-FortniteRunning { [bool](Get-Process -Name 'FortniteClient-Win64-Shipping*' -ErrorAction SilentlyContinue) }

# --- Game Profiles: undo for the Windows-level game tweaks ------------------------------------
# The profiles come with the Premium pack. Before the first change it saves every value it touches
# (per game) in $gpBackupDir\<game>.json; undoing stays free and needs no pack.
$gpBackupDir = Join-Path $env:LOCALAPPDATA 'cali tweaks\game-profiles'
function Restore-GameWinTweaks([string]$GameId) {
    if ($GameId -notmatch '^[a-z0-9-]+$') { throw 'Unknown game.' }
    $file = Join-Path $gpBackupDir "$GameId.json"
    if (-not (Test-Path -LiteralPath $file)) { throw 'There is nothing to undo for this game.' }
    $saved = @([IO.File]::ReadAllText($file) | ConvertFrom-Json)
    foreach ($e in $saved) {
        try {
            if (-not (Test-Path -LiteralPath $e.Path)) { if (-not $e.Had) { continue }; New-Item -Path $e.Path -Force | Out-Null }
            if ($e.Had) { Set-ItemProperty -LiteralPath $e.Path -Name $e.Name -Value $e.Value -Type $e.Kind -Force }
            else { Remove-ItemProperty -LiteralPath $e.Path -Name $e.Name -Force -ErrorAction SilentlyContinue }
        } catch { Write-Log "     Couldn't put back $($e.Name): $($_.Exception.Message)" }
    }
    Remove-Item -LiteralPath $file -Force
    Write-Log 'The game profile is undone: Windows settings for that game are back to how they were.'
}

function Get-IniWant($Value) {
    if ($Value -is [scriptblock]) { return [string](& $Value) }
    if ($null -eq $Value) { return $null }
    [string]$Value
}

# Numbers compare as numbers (420 = 420.000000), words without case (true = True).
function Test-IniValue($Have, $Want) {
    if ($null -eq $Want) { return $null -eq $Have }
    if ($null -eq $Have) { return $false }
    $a = 0.0; $b = 0.0; $inv = [Globalization.CultureInfo]::InvariantCulture
    if ([double]::TryParse($Have, [Globalization.NumberStyles]::Float, $inv, [ref]$a) -and
        [double]::TryParse($Want, [Globalization.NumberStyles]::Float, $inv, [ref]$b)) { return $a -eq $b }
    $Have -eq $Want
}

# The file as section -> key -> value (the first one when a key repeats), read once per check.
function Get-FnIni {
    if ($null -eq $script:fnIni) {
        $script:fnIni = @{}
        if (Test-Path -LiteralPath $fortniteIni) {
            $section = ''
            foreach ($line in [IO.File]::ReadAllLines($fortniteIni)) {
                if ($line -match '^\[(.+)\]\s*$') {
                    $section = $Matches[1]
                    if (-not $script:fnIni.ContainsKey($section)) { $script:fnIni[$section] = @{} }
                } elseif ($section -and $line -match '^([^=;][^=]*)=(.*)$' -and -not $script:fnIni[$section].ContainsKey($Matches[1])) {
                    $script:fnIni[$section][$Matches[1]] = $Matches[2]
                }
            }
        }
    }
    $script:fnIni
}

function Get-FnValue([string]$Section, [string]$Key) {
    $ini = Get-FnIni
    if ($ini.ContainsKey($Section)) { return $ini[$Section][$Key] }
    $null
}

function Restore-FnBackup {
    if (-not (Test-Path -LiteralPath $fnBackup)) { throw 'There''s no copy of your Fortnite settings yet.' }
    if (Test-FortniteRunning) { throw 'Fortnite is open. Close it first, then restore.' }
    $item = Get-Item -LiteralPath $fortniteIni -ErrorAction SilentlyContinue
    if ($item -and $item.IsReadOnly) { $item.IsReadOnly = $false }
    Copy-Item -LiteralPath $fnBackup -Destination $fortniteIni -Force
    $script:fnIni = $null
    Write-Log 'Fortnite settings are back to how they were before RGF21 first changed them.'
}

function Get-Tweaks {
    # The free tweaks come from the server (free pack, memory only); the Premium ones from the Premium pack.
    $list = @()
    if (Get-Command Get-FreeTweaks -ErrorAction SilentlyContinue) { $list += @(Get-FreeTweaks) }
    $list += @(Get-PremiumTweaks)   # Premium tweaks from the server pack (memory only), when loaded
    $list
}

# --- Premium pack (delivered by the server, kept in memory only) --------------------------------
# The Premium tweaks, actions and pages are not in this file. The server sends them only to a paid,
# hardware-locked PC (see Start-PackFetch). Its JSON maps back to the same hashtables as above:
# {"$ps": code} -> scriptblock, {"$long": "n"} -> [long], {"$double": "x"} -> [double], {"$bytes": b64}.
function ConvertFrom-PackValue($v) {
    if ($null -eq $v) { return $null }
    if ($v -is [System.Management.Automation.PSCustomObject]) {
        $props = @($v.PSObject.Properties)
        if ($props.Count -eq 1) {
            $pv = [string]$props[0].Value
            switch -CaseSensitive ($props[0].Name) {
                '$ps'     { return [scriptblock]::Create($pv) }
                '$long'   { return [long]$pv }
                '$double' { return [double]::Parse($pv, [Globalization.CultureInfo]::InvariantCulture) }
                '$bytes'  { return ,([Convert]::FromBase64String($pv)) }
            }
        }
        $h = @{}
        foreach ($p in $props) { $h[$p.Name] = ConvertFrom-PackValue $p.Value }
        return $h
    }
    if ($v -is [array]) {
        $a = New-Object System.Collections.ArrayList
        foreach ($x in $v) { [void]$a.Add((ConvertFrom-PackValue $x)) }
        return ,$a.ToArray()
    }
    # PowerShell 7 reads JSON numbers as [long]; keep them [int] like the tweak tables (and PS 5.1) do.
    if ($v -is [long] -and $v -ge [int]::MinValue -and $v -le [int]::MaxValue) { return [int]$v }
    $v
}

# The Premium switches of the loaded pack ($script:PackTweaks = its parsed 'tweaks'); none without one.
# 4.4.2: some pack tweaks show on a page older apps don't have. The pack keeps their old Cat (so 4.4.1
# still shows them where they were); this app moves them by Id, or by the tweak's optional Page field.
function Get-PremiumTweaks {
    if (-not $script:PackTweaks) { return }
    $ownPages = @('Interrupts')   # pages added after 4.4.1 that a pack tweak may name in Page
    $moves = @{ 'gpu-irq-affinity' = 'Interrupts'; 'gpu-msi' = 'Interrupts'; 'usb-irq-affinity' = 'Interrupts'; 'xhci-idle-off' = 'Interrupts'; 'nic-msi' = 'Interrupts'; 'interrupt-moderation' = 'Interrupts' }
    foreach ($x in @($script:PackTweaks)) {
        $t = ConvertFrom-PackValue $x
        if ($t -is [hashtable]) {
            $to = $null
            if ($t.Page -and $ownPages -contains [string]$t.Page) { $to = [string]$t.Page }
            elseif ($moves.ContainsKey([string]$t.Id)) { $to = $moves[[string]$t.Id] }
            if ($to) { $t.Cat = $to }
        }
        $t
    }
    if (Get-Command Get-PackDynamicTweaks -ErrorAction SilentlyContinue) { Get-PackDynamicTweaks }
}

# Loads pack code (functions and data) so the whole app sees it: top-level "function X" and "$x ="
# lines become script-scoped. Returns the names of the functions it defined, to unload them later.
function Import-PackCode([string]$Code) {
    if (-not $Code) { return @() }
    $names = @([regex]::Matches($Code, '(?m)^function\s+(?:script:|global:)?([A-Za-z][\w-]*)') | ForEach-Object { $_.Groups[1].Value })
    $Code = [regex]::Replace($Code, '(?m)^function\s+(?!script:|global:)', 'function script:')
    $Code = [regex]::Replace($Code, '(?m)^\$(?!script:|global:|env:)([A-Za-z_]\w*)(\s*=)', '$script:$1$2')
    $null = . ([scriptblock]::Create($Code))
    $names
}
function Remove-PackCode([string[]]$Names) {
    foreach ($n in @($Names)) { if ($n) { Remove-Item -LiteralPath "function:\$n" -Force -ErrorAction SilentlyContinue } }
}

# Undo without Premium: turns OFF the Premium tweaks still active on this PC. The server's undo list
# holds only revert data (registry names with their defaults, service defaults, revert code), never
# the "on" values. Registry values go back to the exact originals saved when RGF21 first changed them.
function Invoke-PremiumUndo([string]$UndoJson) {
    $m = $UndoJson | ConvertFrom-Json
    if ($m.helpers) { $null = Import-PackCode ([string]$m.helpers) }
    $items = @(foreach ($x in @($m.items)) { ConvertFrom-PackValue $x })
    $sync.Phase = 'Undoing'; $sync.Total = [math]::Max(1, $items.Count + 1); $sync.Current = 0
    $sync.CurrentName = 'Restore point'
    try { [void](New-SafeRestorePoint) } catch { Write-Log "     Restore point skipped: $($_.Exception.Message)" }
    $sync.Current++
    $orig = Read-Originals
    $nv = $false; $fn = $false; $n = 0
    foreach ($t in $items) {
        $sync.CurrentName = $t.Name
        try {
            $did = $false
            if ($t.Available -and -not (& $t.Available)) { $sync.Current++; continue }
            if ($t.Reg) {
                foreach ($e in Get-RegEntries $t) {
                    $k = "reg|$($e.P)|$($e.N)"
                    if (-not $orig.ContainsKey($k)) { continue }   # RGF21 never changed this value
                    $o = $orig[$k]; $cur = Get-RegValue $e.P $e.N
                    $same = $(if ($o.absent) { $null -eq $cur } else { "$cur" -eq "$($o.v)" })
                    if (-not $same -and (Restore-RegOriginal $e.P $e.N $e.T)) { $did = $true }
                }
            } elseif ($t.Svc) {
                foreach ($s in @($t.Svc)) {
                    $svc = Get-Service -Name $s.N -ErrorAction SilentlyContinue
                    if ($svc -and [string]$svc.StartType -eq 'Disabled') {
                        Set-ServiceStart $s.N $s.D
                        if ($s.D -like '*auto') { sc.exe start $s.N | Out-Null }
                        $did = $true
                    }
                }
            } elseif ($t.Tasks) {
                foreach ($x in @($t.Tasks)) {
                    $task = Get-ScheduledTask -TaskPath $x[0] -TaskName $x[1] -ErrorAction SilentlyContinue
                    if ($task -and [string]$task.State -eq 'Disabled') { $task | Enable-ScheduledTask | Out-Null; $did = $true }
                }
            } elseif ($t.Power) {
                $v = Get-PowerIndex 'SCHEME_CURRENT' $t.Power.Sub $t.Power.Set
                if ($v -and ($v.AC -ne $t.Power.Off -or $v.DC -ne $t.Power.Off)) {
                    $scheme = Get-ActiveScheme
                    Set-PowerIndex $scheme $t.Power.Sub $t.Power.Set $t.Power.Off $t.Power.Off
                    powercfg /setactive $scheme | Out-Null
                    $did = $true
                }
            } elseif ($t.Nv) { $nv = $true
            } elseif ($t.Ini) { $fn = $true
            } elseif ($t.Revert -and $t.Detect) {
                if ([bool](& $t.Detect)) { & $t.Revert; $did = $true }
            }
            if ($did) {
                Write-Log "Off  $($t.Name)"; $n++
                if ($t.After) { $sync.After[$t.After] = $true }
            }
        } catch {
            [void]$sync.Failed.Add("$($t.Name): $($_.Exception.Message)")
            Write-Log "     FAILED: $($t.Name): $($_.Exception.Message)"
        }
        $sync.Current++
    }
    if ($nv -and (Test-Path -LiteralPath $nvBackup)) {
        try { Initialize-Native; [CaliNv]::Restore($nvBackup); $n++; Write-Log 'NVIDIA settings are back to how they were before RGF21 first changed them.' }
        catch { Write-Log "     NVIDIA restore skipped: $($_.Exception.Message)" }
    }
    if ($fn -and (Test-Path -LiteralPath $fnBackup)) {
        try { Restore-FnBackup; $n++ } catch { Write-Log "     Fortnite restore skipped: $($_.Exception.Message)" }
    }
    if ($sync.After['explorer']) { Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue }
    $sync.Ok = $n
    Write-Log ('Undo finished: {0} RGF21 change(s) turned off.' -f $n)
    $sync.After['recheck'] = $true
}

# Offline undo (4.3.9): used when the free pack can't be loaded. Runs the encrypted revert-only list saved
# on the last good start (free + Premium switches), then puts back every other registry value RGF21
# saved an original for, and removes the timer resolution service. Needs no server.
function Invoke-OfflineUndo {
    $n = 0
    if ($script:UndoJson) { Invoke-PremiumUndo $script:UndoJson; $n = [int]$sync.Ok }
    $sync.CurrentName = 'Other saved settings'
    $orig = Read-Originals
    foreach ($k in @($orig.Keys)) {
        if ($k -notlike 'reg|*') { continue }
        $parts = $k.Split('|'); if ($parts.Count -lt 3) { continue }
        $path = ($parts[1..($parts.Count - 2)] -join '|'); $name = $parts[-1]
        try {
            $o = $orig[$k]; $cur = Get-RegValue $path $name
            $same = $(if ($o.absent) { $null -eq $cur } else { "$cur" -eq "$($o.v)" })
            if ($same) { continue }
            $type = 'DWord'
            if ($null -ne $cur) { $type = [string](Get-Item $path).GetValueKind($name) }
            elseif ($o.v -is [string]) { $type = 'String' }
            elseif ($o.v -is [array]) { $type = 'MultiString' }
            elseif ($o.v -is [long] -and ($o.v -gt [int]::MaxValue -or $o.v -lt [int]::MinValue)) { $type = 'QWord' }
            if ($type -eq 'Binary' -or $type -eq 'Unknown' -or $type -eq 'None') { continue }
            if (Restore-RegOriginal $path $name $type) { $n++; Write-Log "Off  $path\$name" }
        } catch { [void]$sync.Failed.Add("${path}\${name}: $($_.Exception.Message)") }
    }
    $hasTimer = $false; try { $hasTimer = [bool](Test-TimerService) } catch { }
    if ($hasTimer) {
        $sync.CurrentName = 'Timer resolution service'
        try { Uninstall-TimerService; $n++; Write-Log 'Off  Timer resolution service' } catch { [void]$sync.Failed.Add("Timer resolution service: $($_.Exception.Message)") }
    }
    $sync.Ok = $n
    Write-Log ('Offline undo finished: {0} change(s) turned off.' -f $n)
}

# Device-specific entries are looked up once per run; the paths don't change.
function Get-RegEntries($Tweak) {
    if ($Tweak.Reg -isnot [scriptblock]) { return @($Tweak.Reg) }
    if (-not $Tweak.ContainsKey('Cache')) { $Tweak['Cache'] = @(& $Tweak.Reg) }
    $Tweak['Cache']
}

# $true = on, $false = off, $null = not available on this PC.
function Test-Tweak($Tweak) {
    if ($Tweak.Available -and -not (& $Tweak.Available)) { return $null }
    if ($Tweak.Startup) { return Test-StartupEnabled $Tweak.Startup }
    if ($Tweak.Reg) {
        $entries = Get-RegEntries $Tweak
        if (-not $entries) { return $null }
        foreach ($e in $entries) { if ("$(Get-RegValue $e.P $e.N)" -ne "$($e.On)") { return $false } }
        return $true
    }
    if ($Tweak.Svc) {
        $found = @($Tweak.Svc | Where-Object { Get-Service -Name $_.N -ErrorAction SilentlyContinue })
        if (-not $found) { return $null }
        foreach ($s in $found) { if ((Get-Service -Name $s.N).StartType -ne 'Disabled') { return $false } }
        return $true
    }
    if ($Tweak.Tasks) {
        $index = Get-TaskIndex
        $found = @($Tweak.Tasks | ForEach-Object { $index[$_[0] + $_[1]] } | Where-Object { $_ })
        if (-not $found) { return $null }
        return -not ($found | Where-Object State -ne 'Disabled')
    }
    if ($Tweak.Power) {
        $v = Get-PowerIndex 'SCHEME_CURRENT' $Tweak.Power.Sub $Tweak.Power.Set
        if (-not $v) { return $null }
        return ($v.AC -eq $Tweak.Power.On -and $v.DC -eq $Tweak.Power.On)
    }
    if ($Tweak.Nv) { return Test-NvSetting $Tweak.Nv }
    if ($Tweak.Ini) { return Test-FnSetting $Tweak.Ini }
    [bool](& $Tweak.Detect)
}

function Invoke-Tweak($Tweak, [bool]$On) {
    if ($Tweak.Startup) { Set-StartupEnabled $Tweak.Startup $On; return }
    if ($Tweak.Reg) {
        foreach ($e in Get-RegEntries $Tweak) {
            if ($On) { Backup-RegOriginal $e.P $e.N; Set-RegValue $e.P $e.N $e.On $e.T }
            elseif (-not (Restore-RegOriginal $e.P $e.N $e.T)) { Set-RegValue $e.P $e.N $e.Off $e.T }
        }
        return
    }
    if ($Tweak.Svc) {
        $stopping = @()
        foreach ($s in $Tweak.Svc) {
            $svc = Get-Service -Name $s.N -ErrorAction SilentlyContinue
            if (-not $svc) { continue }
            if ($On) {
                # Disable first, then ask it to stop without waiting: a service that
                # hangs while stopping must never freeze the app.
                Set-ServiceStart $s.N 'disabled'
                if ($svc.Status -ne 'Stopped') {
                    Stop-Service -Name $s.N -Force -NoWait -ErrorAction SilentlyContinue
                    $stopping += $s.N
                }
            } else {
                Set-ServiceStart $s.N $s.D
                if ($s.D -like '*auto') { sc.exe start $s.N | Out-Null }   # returns at once, unlike Start-Service
            }
        }
        if ($stopping) { Wait-ServiceStop $stopping }
        return
    }
    if ($Tweak.Tasks) {
        foreach ($x in $Tweak.Tasks) {
            $task = Get-ScheduledTask -TaskPath $x[0] -TaskName $x[1] -ErrorAction SilentlyContinue
            if (-not $task) { continue }
            if ($On) { $task | Disable-ScheduledTask | Out-Null } else { $task | Enable-ScheduledTask | Out-Null }
        }
        return
    }
    if ($Tweak.Power) {
        $scheme = Get-ActiveScheme
        $value = $Tweak.Power.Off
        if ($On) { $value = $Tweak.Power.On }
        Set-PowerIndex $scheme $Tweak.Power.Sub $Tweak.Power.Set $value $value
        powercfg /setactive $scheme | Out-Null
        return
    }
    if ($Tweak.Nv) { Set-NvSetting $Tweak.Nv $On; return }
    if ($Tweak.Ini) { Set-FnSetting $Tweak.Ini $On; return }
    if ($On) { & $Tweak.Apply } else { & $Tweak.Revert }
}

# What a tweak changes, for the Details panel.
function Get-TweakDetails($Tweak) {
    $lines = @()
    if ($Tweak.Info) { $lines += $Tweak.Info }
    if ($Tweak.Live) { try { $lines += @(& $Tweak.Live) } catch { } }   # measured right now
    if ($Tweak.Startup) {
        $lines += "Command: $($Tweak.Startup.Command)"
        $lines += 'Switch: {0}\{1}' -f ($Tweak.Startup.Approved -replace ':', ''), $Tweak.Startup.Value
    }
    if ($Tweak.Reg) {
        foreach ($e in Get-RegEntries $Tweak) {
            $lines += '{0}\{1} = {2}   (default: {3})' -f ($e.P -replace ':', ''), $e.N, (Format-RegValue $e.On), (Format-RegValue $e.Off)
        }
    }
    if ($Tweak.Svc) {
        foreach ($s in $Tweak.Svc) {
            $svc = Get-Service -Name $s.N -ErrorAction SilentlyContinue
            if ($svc) { $lines += 'Service {0} ({1}) = Disabled   (default: {2})' -f $s.N, $svc.DisplayName, (Format-StartType $s.D) }
        }
    }
    if ($Tweak.Tasks) {
        foreach ($x in $Tweak.Tasks) {
            if ((Get-TaskIndex).ContainsKey($x[0] + $x[1])) { $lines += "Scheduled task $($x[0])$($x[1]) = Disabled" }
        }
    }
    if ($Tweak.Power) {
        $lines += 'Active power plan: {0} = {1}   (default: {2})' -f $Tweak.Power.Label, $Tweak.Power.On, $Tweak.Power.Off
    }
    if ($Tweak.Nv) {
        $entries = @($Tweak.Nv)
        $targets = @(Get-NvTargets $entries)
        $where = 'NVIDIA global profile'
        if ($entries[0].Games) {
            $names = @($targets | ForEach-Object { $_['name'] } | Sort-Object -Unique)
            $where = 'NVIDIA profiles of your games'
            if ($names) { $where = 'NVIDIA game profiles (' + ($names -join ', ') + ')' }
        }
        foreach ($e in $entries) {
            # What the driver holds right now, so you can see the switch did its job.
            $now = 'unknown'
            if ($targets) {
                $v = $targets[0]['0x{0:X8}' -f $e.Id]
                if ($null -eq $v) { $now = 'driver default' } elseif ($v -eq $e.On) { $now = $e.OnText } else { $now = '0x{0:X}' -f $v }
            }
            $lines += '{0}: {1} = {2}   (default: {3}; now: {4})' -f $where, $e.Label, $e.OnText, $e.OffText, $now
        }
    }
    if ($Tweak.Ini) {
        foreach ($e in @($Tweak.Ini)) {
            $want = Get-IniWant $e.On; $off = Get-IniWant $e.Off; $now = Get-FnValue $e.S $e.K
            if ($null -eq $want) { $want = '(no line)' }
            if ($null -eq $off) { $off = 'Fortnite default' }
            if ($null -eq $now) { $now = 'not set' }
            $lines += 'GameUserSettings.ini [{0}] {1} = {2}   (off: {3}; now: {4})' -f ($e.S -replace '^/Script/FortniteGame\.', ''), $e.K, $want, $off, $now
        }
    }
    if (-not $lines) { $lines = @('Nothing to change on this PC.') }
    $lines -join "`n"
}

# --- Install, NVIDIA driver, connection test, health checks: in the free pack (server) ------------

# --- Tools ---------------------------------------------------------------------------------
# Without -Force this skips when Windows already has a restore point from the last 24 hours:
# going back to that one undoes today's changes too, and it keeps the list (and disk) clean.
function New-SafeRestorePoint([switch]$Force) {
    if (-not $Force) {
        try {
            $last = Get-ComputerRestorePoint -ErrorAction Stop | Sort-Object SequenceNumber | Select-Object -Last 1
            if ($last) {
                $when = [Management.ManagementDateTimeConverter]::ToDateTime($last.CreationTime)
                if (((Get-Date) - $when) -lt [TimeSpan]::FromHours(24)) {
                    Write-Log ("Restore point skipped: there is already one from {0:ddd HH:mm}, and it covers these changes too." -f $when)
                    if ($sync) { $sync.RestoreStatus = 'skipped' }
                    return 'skipped'
                }
            }
        } catch { }
    }
    Write-Log 'Creating a restore point (this can take a minute)...'
    $key = 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\SystemRestore'
    $old = $null; $freqChanged = $false
    try {
        Enable-ComputerRestore -Drive "$env:SystemDrive\"
        $old = Get-RegValue $key 'SystemRestorePointCreationFrequency'   # $null if it was absent
        Set-RegValue $key 'SystemRestorePointCreationFrequency' 0 'DWord'   # allow more than one a day
        $freqChanged = $true
        Checkpoint-Computer -Description 'RGF21' -RestorePointType MODIFY_SETTINGS
        Write-Log '     Restore point created.'
        if ($sync) { $sync.RestoreStatus = 'created' }
        return 'created'
    } catch {
        Write-Log "     Could not create a restore point ($($_.Exception.Message))."
        if ($sync) { $sync.RestoreStatus = 'failed' }
        return 'failed'
    } finally {
        # Always put the throttle back to exactly what it was - value or absent - even on failure.
        if ($freqChanged) { try { Set-RegValue $key 'SystemRestorePointCreationFrequency' $old 'DWord' } catch { } }
    }
}

# Restore points on this PC, newest first.
function Get-RestorePointList {
    $types = @{ 0 = 'App installed'; 1 = 'App removed'; 10 = 'Driver installed'; 12 = 'Settings changed'; 13 = 'Cancelled' }
    @(Get-ComputerRestorePoint -ErrorAction Stop | Sort-Object SequenceNumber -Descending | ForEach-Object {
        $type = $types[[int]$_.RestorePointType]
        if (-not $type) { $type = 'System' }
        @{ Seq = [int]$_.SequenceNumber; Desc = [string]$_.Description; Type = $type
           Time = [Management.ManagementDateTimeConverter]::ToDateTime($_.CreationTime) }
    })
}

function Invoke-Action([string]$Id) {
    if ($Id -like 'restore-to:*') {
        $seq = [int]$Id.Split(':')[1]
        Write-Log "Restoring Windows to restore point $seq. The PC will restart in a moment..."
        Restore-Computer -RestorePoint $seq -Confirm:$false
        return
    }
    if ($Id -eq 'offline-undo') { Invoke-OfflineUndo; return }
    if ($Id -eq 'premium-undo') {
        if ($script:UndoJson) { Invoke-PremiumUndo $script:UndoJson } else { Write-Log 'Nothing to undo.' }
        return
    }
    # Premium actions come with the server pack (memory only).
    if (Get-Command Invoke-PremiumAction -ErrorAction SilentlyContinue) { if (Invoke-PremiumAction $Id) { return } }
    if ($Id -like 'uninstall*' -or $Id -like 'gpuclean-full|*' -or $Id -like 'gpuclean-remove|*' -or @('clean-temp', 'flush-dns', 'restart-explorer', 'discord-clean', 'nv-shader-cache', 'nv-leftovers', 'fn-competitive') -contains $Id -or $Id -like 'gp-apply:*' -or $Id -like 'mem-auto-on|*') {
        Write-Log 'Skipped: that is a Premium feature and Premium isn''t loaded.'
        return
    }
    # Free actions come with the free pack (4.4.2: RAM cleaner, DNS picker).
    if (Get-Command Invoke-FreeAction -ErrorAction SilentlyContinue) { if (Invoke-FreeAction $Id) { return } }
    # Clean driver install (4.4.2): the free pack's part; the Premium pack handles gpuclean-full/remove above.
    if ($Id -like 'gpuclean-*' -and (Get-Command Invoke-GpuCleanAction -ErrorAction SilentlyContinue)) { if (Invoke-GpuCleanAction $Id) { return } }
    if ($Id -like 'gp-restore:*') { Restore-GameWinTweaks $Id.Substring(11); $sync.After['recheck'] = $true; return }
    switch ($Id) {
        'premium-locked'   { Write-Log 'Skipped: that is a Premium feature and Premium isn''t active.' }
        'restore-point'    { New-SafeRestorePoint -Force }
        'fn-restore'       { Restore-FnBackup; $sync.After['recheck'] = $true }
        'nv-restore' {
            Initialize-Native
            [CaliNv]::Restore($nvBackup)
            Write-Log 'NVIDIA settings are back to how they were before RGF21 first changed them.'
            $sync.After['recheck'] = $true
        }
        'net-test' {
            Write-Log 'Testing your connection...'
            $r = Test-GameConnection
            $sync.NetTest = $r
            # Sort with a scriptblock: Sort-Object by name can't see hashtable keys.
            $best = @($r.Regions | Where-Object { $null -ne $_.Min } | Sort-Object { $_.Min }) | Select-Object -First 1
            $line = 'Done. Internet {0:N1} ms, jitter {1:N1} ms, loss {2:N0}%.' -f $r.Internet.Avg, $r.Internet.Jitter, $r.Internet.Loss
            if ($best) { $line += ' Closest data center: {0} at {1:N0} ms.' -f $best.Name, $best.Min }
            Write-Log $line
        }
    }
}
}

# --- Background work -----------------------------------------------------------------------
# Runs in its own runspace: applies changes or runs a tool, then re-checks the PC.
$JobScript = {
    param($EngineText, $Mode, $Changes, $RestorePoint, $ActionId, $Values, $LockedCats, $PackCode, $PackTweaksJson, $UndoJson)
    try {
        . ([scriptblock]::Create($EngineText))
        if ($PackCode) { $null = Import-PackCode $PackCode }   # Premium pack, memory only
        if ($PackTweaksJson) { $script:PackTweaks = @(($PackTweaksJson | ConvertFrom-Json).tweaks) }
        $script:UndoJson = $UndoJson
        $tweaks = @(Get-Tweaks)
        if ($Mode -eq 'apply') {
            # Premium gate (engine side): never turn ON a switch on a page Premium hasn't unlocked.
            $todo = @($tweaks | Where-Object { $Changes.ContainsKey($_.Id) -and -not ($Changes[$_.Id] -and @($LockedCats) -contains $_.Cat) })
            $sync.Phase = 'Applying'
            $sync.Total = $todo.Count + [int][bool]$RestorePoint + [int]($Values.Count -gt 0)
            $halt = $false
            if ($RestorePoint) { if ((New-SafeRestorePoint) -eq 'failed') { $halt = $true }; $sync.Current++ }
            if ($halt) { $sync.Halted = $true }   # a risky apply stops here; the UI asks before continuing
            if (-not $halt) {
            foreach ($t in $todo) {
                $on = [bool]$Changes[$t.Id]
                $sync.CurrentName = $t.Name
                if ($on) { Write-Log "On   $($t.Name)" } else { Write-Log "Off  $($t.Name)" }
                try {
                    Invoke-Tweak $t $on
                    if ($t.After) { $sync.After[$t.After] = $true }
                    $sync.Ok++
                } catch {
                    [void]$sync.Failed.Add("$($t.Name): $($_.Exception.Message)")
                    Write-Log "     FAILED: $($_.Exception.Message)"
                }
                $sync.Current++
            }
            if ($Values.Count -and (Get-Command Set-FnValues -ErrorAction SilentlyContinue)) {   # picked Fortnite values (Premium pack), written in one go
                $sync.CurrentName = 'Fortnite settings'
                Write-Log "Set  Fortnite settings ($($Values.Count))"
                try { Set-FnValues $Values; $sync.Ok += $Values.Count }
                catch {
                    [void]$sync.Failed.Add("Fortnite settings: $($_.Exception.Message)")
                    Write-Log "     FAILED: $($_.Exception.Message)"
                }
                $sync.Current++
            }
            if ($sync.After['explorer']) {
                Write-Log 'Restarting Explorer...'
                Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
            }
            }   # end: if (-not $halt)
        }
        if ($Mode -eq 'install') {
            $items = @(Get-InstallItems | Where-Object { $Changes.ContainsKey($_.Id) })
            $sync.Phase = 'Installing'
            $sync.Total = $items.Count
            $sync.Current = 0
            foreach ($it in $items) {
                $sync.CurrentName = $it.Name
                Write-Log "Install: $($it.Name)"
                try { Install-InstallItem $it; $sync.Ok++; Write-Log "     Done: $($it.Name)" }
                catch { [void]$sync.Failed.Add("$($it.Name): $($_.Exception.Message)"); Write-Log "     FAILED: $($_.Exception.Message)" }
                $sync.Current++
            }
        }
        if ($Mode -eq 'action') {
            $sync.Phase = 'Working'
            Invoke-Action $ActionId
            return
        }
        $sync.Phase = 'Checking'
        $sync.Total = $tweaks.Count
        $sync.Current = 0
        $script:taskIndex = $null   # re-read tasks after applying
        $script:nvRead = $false     # and the NVIDIA driver settings
        $script:fnIni = $null       # and Fortnite's settings file
        foreach ($t in $tweaks) {
            $sync.CurrentName = $t.Name
            try { $st = Test-Tweak $t; if ($t.Section -eq 'Retired' -and $st -ne $true) { $st = $null }; $sync.State[$t.Id] = $st } catch { $sync.State[$t.Id] = $null }
            try {
                if ($t.Rec -is [scriptblock]) { $sync.Rec[$t.Id] = [bool](& $t.Rec) } else { $sync.Rec[$t.Id] = [bool]$t.Rec }
            } catch { $sync.Rec[$t.Id] = $false }
            try { $sync.Details[$t.Id] = Get-TweakDetails $t } catch { $sync.Details[$t.Id] = "Couldn't read details: $($_.Exception.Message)" }
            $sync.Current++
        }
        foreach ($it in Get-InstallItems) {
            try { $sync.Install[$it.Id] = Test-InstallItem $it } catch { $sync.Install[$it.Id] = $false }
        }
        if ($PackCode) {   # these checks come with the Premium pack
            try { $sync.Nvidia = Get-NvidiaInfo } catch { Write-Log "NVIDIA check failed: $($_.Exception.Message)" }
            try { $sync.Amd = Get-AmdInfo } catch { Write-Log "AMD check failed: $($_.Exception.Message)" }
            try { $sync.Fortnite = Get-FortniteInfo; $sync.FnValues = Get-FnValueStates } catch { Write-Log "Fortnite check failed: $($_.Exception.Message)" }
            try { $sync.Apps = Get-InstalledApps } catch { Write-Log "App scan failed: $($_.Exception.Message)" }
            try { $sync.GameGpu = Get-GameGpuList } catch { Write-Log "Game GPU scan failed: $($_.Exception.Message)" }
            try { $sync.Hybrid = Test-HybridGpu } catch { $sync.Hybrid = $false }
        }
        $sync.GameGpuReady = $true
        $sync.CurrentName = 'Health checks'
        try { $sync.Report = Get-SystemReport } catch { Write-Log "Health checks failed: $($_.Exception.Message)" }
    } catch {
        Write-Log "Error: $($_.Exception.Message)"
    } finally {
        $sync.Done = $true
    }
}

# The live monitor's sensor reader. It runs as its OWN hidden process (this text is written to
# AppData and started with powershell.exe), never inside the app: the sensor library hooks the
# .NET assembly loader and loads a kernel driver, and inside the app that hook deadlocked the
# PC check. Out here it can stall or crash without the app noticing. It fetches
# LibreHardwareMonitor once (cached), then writes live.json once a second while the Overview
# page wants it (want.txt: 1 = read, 0 = idle, stop = exit) and exits by itself when the app is
# gone. CPU temperature needs the kernel sensor driver, which Windows' vulnerable-driver
# blocklist stops by default (the 'cpu-temp-sensor' tweak); GPU temperature needs no driver.
$MonitorScript = {
    param([int]$ParentPid, [string]$SensorDir)
    $ErrorActionPreference = 'SilentlyContinue'
    $bin      = Join-Path $SensorDir 'bin'
    $main     = Join-Path $bin 'LibreHardwareMonitorLib.dll'
    $liveFile = Join-Path $SensorDir 'live.json'
    $wantFile = Join-Path $SensorDir 'want.txt'
    function Put($o) { try { [IO.File]::WriteAllText($liveFile, ($o | ConvertTo-Json -Compress)) } catch { } }
    function ParentAlive { try { $null = [Diagnostics.Process]::GetProcessById($ParentPid); $true } catch { $false } }
    try { [Diagnostics.Process]::GetCurrentProcess().PriorityClass = 'BelowNormal' } catch { }

    # 1. Make sure the sensor DLLs are on disk (first run downloads ~2 MB from NuGet, then cached).
    if (-not (Test-Path $main)) {
        Put @{ Status = 'setup' }
        try {
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
            New-Item -ItemType Directory -Force $bin | Out-Null
            Add-Type -AssemblyName System.IO.Compression.FileSystem
            $arch = if ([Environment]::Is64BitProcess) { 'win-x64' } else { 'win-x86' }
            $hints = [ordered]@{
                'LibreHardwareMonitorLib'                 = @("runtimes/$arch/lib/net472/LibreHardwareMonitorLib.dll")
                'HidSharp'                                = @('lib/netstandard2.0/HidSharp.dll', 'lib/net35/HidSharp.dll')
                'System.Memory'                           = @('lib/net462/System.Memory.dll', 'lib/netstandard2.0/System.Memory.dll')
                'System.Runtime.CompilerServices.Unsafe'  = @('lib/net462/System.Runtime.CompilerServices.Unsafe.dll', 'lib/netstandard2.0/System.Runtime.CompilerServices.Unsafe.dll')
                'System.Buffers'                          = @('lib/net462/System.Buffers.dll', 'lib/netstandard2.0/System.Buffers.dll')
                'System.Numerics.Vectors'                 = @('lib/net462/System.Numerics.Vectors.dll', 'lib/net46/System.Numerics.Vectors.dll')
            }
            foreach ($name in $hints.Keys) {
                $dll = Join-Path $bin ($name + '.dll')
                if (Test-Path $dll) { continue }
                $tmp = Join-Path $env:TEMP ($name + '_' + [guid]::NewGuid().ToString('N') + '.zip')
                Invoke-WebRequest ('https://www.nuget.org/api/v2/package/' + $name) -OutFile $tmp -UseBasicParsing -MaximumRedirection 5 -TimeoutSec 60
                $ex = $tmp + '_x'
                [IO.Compression.ZipFile]::ExtractToDirectory($tmp, $ex)
                $found = $null
                foreach ($h in $hints[$name]) { $p = Join-Path $ex ($h -replace '/', '\'); if (Test-Path $p) { $found = $p; break } }
                if (-not $found) { $found = (Get-ChildItem $ex -Recurse -Filter ($name + '.dll') | Where-Object { $_.FullName -notmatch '\\ref\\' } | Select-Object -First 1).FullName }
                if ($found) { Copy-Item $found $dll -Force }
                Remove-Item $tmp, $ex -Recurse -Force -ErrorAction SilentlyContinue
            }
        } catch { }
        if (-not (Test-Path $main)) { Put @{ Status = 'nolib' }; return }
    }

    # 2. Load the library and open it (loads the ring0 sensor driver when the blocklist allows).
    # The driver needs admin, which this process inherits from the app. The loader hook is
    # compiled C#, not a PowerShell block: it can be called on any thread at any time.
    if (-not ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { Put @{ Status = 'nolib' }; return }
    try {
        Add-Type -TypeDefinition @'
using System; using System.IO; using System.Reflection;
public static class CaliSensorResolver {
    static string dir;
    public static void Register(string d) { dir = d; AppDomain.CurrentDomain.AssemblyResolve += Resolve; }
    static Assembly Resolve(object sender, ResolveEventArgs e) {
        try {
            string n = new AssemblyName(e.Name).Name;
            if (n.EndsWith(".resources")) return null;
            foreach (Assembly a in AppDomain.CurrentDomain.GetAssemblies()) { if (a.GetName().Name == n) return a; }
            string p = Path.Combine(dir, n + ".dll");
            return File.Exists(p) ? Assembly.LoadFile(p) : null;
        } catch { return null; }
    }
}
'@
        [CaliSensorResolver]::Register($bin)
        [Reflection.Assembly]::LoadFile($main) | Out-Null
        $comp = New-Object LibreHardwareMonitor.Hardware.Computer
        $comp.IsCpuEnabled = $true; $comp.IsGpuEnabled = $true
        $comp.IsMemoryEnabled = $false; $comp.IsMotherboardEnabled = $false; $comp.IsStorageEnabled = $false
        $comp.Open()
    } catch { Put @{ Status = 'nolib'; Err = "$($_.Exception.Message)" }; return }
    $Temp = [LibreHardwareMonitor.Hardware.SensorType]::Temperature
    $Load = [LibreHardwareMonitor.Hardware.SensorType]::Load

    # 3. Read loop: works only while the Overview page wants readings, and ends with the app.
    while (ParentAlive) {
        $want = '1'
        try { $want = ([IO.File]::ReadAllText($wantFile)).Trim() } catch { }
        if ($want -eq 'stop') { break }
        if ($want -ne '0') {
            try {
                $cpuTemp = $null; $cpuLoad = $null; $gpuTemp = $null; $gpuLoad = $null; $gpuName = $null
                foreach ($hw in $comp.Hardware) {
                    $hw.Update()
                    $ht = $hw.HardwareType.ToString()
                    if ($ht -eq 'Cpu') {
                        foreach ($s in $hw.Sensors) {
                            if ($null -eq $s.Value) { continue }
                            if ($s.SensorType -eq $Temp -and ($s.Name -eq 'CPU Package' -or $s.Name -eq 'Core (Tctl/Tdie)' -or $s.Name -eq 'Core Max')) {
                                if ($null -eq $cpuTemp -or $s.Name -eq 'CPU Package' -or $s.Name -eq 'Core (Tctl/Tdie)') { $cpuTemp = [math]::Round([double]$s.Value, 1) }
                            }
                            if ($s.SensorType -eq $Load -and $s.Name -eq 'CPU Total') { $cpuLoad = [math]::Round([double]$s.Value, 1) }
                        }
                    } elseif ($ht -like 'Gpu*') {
                        $discrete = $ht -ne 'GpuIntel'
                        foreach ($s in $hw.Sensors) {
                            if ($null -eq $s.Value) { continue }
                            if ($s.SensorType -eq $Temp -and $s.Name -eq 'GPU Core' -and ($discrete -or $null -eq $gpuTemp)) { $gpuTemp = [math]::Round([double]$s.Value, 1); $gpuName = $hw.Name }
                            if ($s.SensorType -eq $Load -and $s.Name -eq 'GPU Core' -and ($discrete -or $null -eq $gpuLoad)) { $gpuLoad = [math]::Round([double]$s.Value, 1) }
                        }
                    }
                }
                $ramUsed = $null; $ramTotal = $null
                $os = Get-CimInstance Win32_OperatingSystem -ErrorAction SilentlyContinue
                if ($os) { $ramUsed = [math]::Round(($os.TotalVisibleMemorySize - $os.FreePhysicalMemory) / 1MB, 1); $ramTotal = [math]::Round($os.TotalVisibleMemorySize / 1MB, 1) }
                if ($null -eq $cpuLoad) { $cpuLoad = (Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue | Measure-Object LoadPercentage -Average).Average }
                Put @{ Status = $(if ($null -eq $cpuTemp) { 'nocputemp' } else { 'ok' }); CpuTemp = $cpuTemp; CpuLoad = $cpuLoad; GpuTemp = $gpuTemp; GpuLoad = $gpuLoad; GpuName = $gpuName; RamUsed = $ramUsed; RamTotal = $ramTotal }
            } catch { }
        }
        Start-Sleep -Milliseconds 1000
    }
    try { $comp.Close() } catch { }
}

# --- Window ----------------------------------------------------------------------------------
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase
# 4.4.3: the window's three native helpers are one C# file (one compile instead of three), and it
# comes from the type cache (Add-RgfType, defined in the engine), so normally nothing is compiled.
try {
    $fd = @($Engine.Ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.FunctionDefinitionAst] -and $_.Name -eq 'Add-RgfType' })[0]
    if ($fd) { . ([scriptblock]::Create($fd.Extent.Text)) }
} catch { }
#   Dwm   - dark title bar, rounded corners and the app's own taskbar button
#   Proc  - freeze/unfreeze a process (every thread) for the gaming-session feature. Suspending is
#           cleaner than closing: the app picks up exactly where it was when the game ends.
#   Power - Windows Power Mode overlay (the performance slider): read and set it. Instant and fully
#           reversible - it only changes the live power mode, never the saved power plan. (Laptop power page.)
$caliWindowCs = @'
using System;
using System.Runtime.InteropServices;
namespace Cali {
    public static class Dwm {
        [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int value, int size);
        [DllImport("shell32.dll")] public static extern int SetCurrentProcessExplicitAppUserModelID([MarshalAs(UnmanagedType.LPWStr)] string id);
    }
    public static class Proc {
        [DllImport("ntdll.dll")] public static extern uint NtSuspendProcess(IntPtr h);
        [DllImport("ntdll.dll")] public static extern uint NtResumeProcess(IntPtr h);
        [DllImport("kernel32.dll")] public static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
        [DllImport("kernel32.dll")] public static extern bool CloseHandle(IntPtr h);
    }
    public static class Power {
        [DllImport("powrprof.dll")] public static extern uint PowerGetEffectiveOverlayScheme(out System.Guid id);
        [DllImport("powrprof.dll")] public static extern uint PowerSetActiveOverlayScheme(System.Guid id);
    }
}
'@
if (-not ('Cali.Dwm' -as [type])) {
    if (Get-Command Add-RgfType -ErrorAction SilentlyContinue) { Add-RgfType $caliWindowCs 'Cali.Dwm' }
    else { Add-Type -TypeDefinition $caliWindowCs }
}
# The app runs inside powershell.exe: give it its own taskbar button, so it shows its own icon.
try { [void][Cali.Dwm]::SetCurrentProcessExplicitAppUserModelID('CaliTweaks.App') } catch { }

# The app logo (crimson C with a white bolt, transparent background), embedded so the window still has its branding offline:
#   $LogoB64    - 192 px PNG, decoded at the exact pixel size each Image shows it (New-LogoImage)
#   $LogoIcoB64 - multi-size .ico (16/24/32/48/64 px) for the window and taskbar icon
# The window background ($BgUrl / $BgSha256) is downloaded once from rgf21.com, hash-checked, and cached.
$LogoB64 = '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'
$LogoIcoB64 = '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g/8OChT/DQoV/w0KEP8NCg7/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoR/w0KDP8OCTz/DgC+/w4Aw/8NAbL/CgGb/xUKjf8aDaT/GxGZ/xMOM/8QCH//DAC8/wwCmv8OCyL/DgoZ/w0KE/8NCg//DQoN/w0KDP8NCgz/DQoM/w0KDP8NCg7/DQoR/w4KGP8PCxn/EAlH/w8Br/8TBM3/HBaU/wIAdP8UDkH/FQ47/xYPQP8SCnL/DgDL/w8CuP8QCzP/Dwsd/w4KGP8NChH/DQoO/w0KDP8NCgz/DQoM/w0KDf8NCg//DQoT/w4KG/8PCyf/Eg0m/xUPNv8JAZL/YFfI/0M+sv8AALD/FQ5x/xUPRf8VDmT/EQHQ/xEB0f8RC0j/EAsg/w4KHP8NChT/DQoP/w0KDf8NCgz/DQoM/w0KDf8NChD/DQoW/w8KIP8RDCn/DghQ/wwHY/8OCkX/HBVx/8nI3f9HRLT/AgDO/xoSbf8OCk7/FAXG/xYF5/8TC1//EAwj/w8KIf8NChb/DQoQ/w0KDf8NCgz/DQoM/w0KDv8NChH/DgoY/w8LJv8RDSX/EgeF/xEA7v8TCZH/AABe/z83s//19e3/REG1/wAAdf8YDLP/GAjg/xwM8P8WDXn/EAwk/w8LJf8OChj/DQoR/w0KDv8NCgz/DQoM/w0KDv8NChL/DgoX/xAMIf8SDS3/EwxL/xYIwP8QAef/MSbG/2Bepv/V1OT//////2Rfkv8RB3b/IhPf/ycY//8dFJ3/EAsk/xALJ/8OChn/DQoS/w0KDv8NCgz/DQoM/w0KDv8NChD/Dgoi/wwIOv8MCDn/FA07/xEMSP8PCXr/Hhd5/7W0vf//////2djj/8bG0v9BPHD/DQhV/yEZhP8ZEmD/EQst/w8LJf8OChn/DQoS/w0KDv8NCgz/DQoM/w0KD/8NCg3/Dgop/wwCpf8HAXf/EAtA/w0FfP8XCb//DAZx/wAAgP+Xk9v/zczb/wAAcv8RC5b/CQKF/xIMQP8SDDb/EQwx/w8LIv8OChj/DQoR/w0KDv8NCgz/DQoM/w0KDv8NChD/DgsU/xADp/8LAaf/CwhB/xUE5P8aDqL/EgmG/w4Dwv8CAI7/jYfK/3NxsP8BAIr/EgTR/xMNVv8TDi3/EQsr/w8LIP8NChb/DQoQ/w0KDf8NCgz/DQoM/w0KDf8NChD/DgsN/w0Fc/8KAKH/DgGl/xUD4v8QDE3/EQh+/w4BxP8TDlP/BQCS/0xCy/8fGIL/DgDX/w4Hb/8MB07/Dgkr/w4KGf8NChT/DQoP/w0KDf8NCgz/DQoM/w0KDP8NChD/DQsG/w8Haf8NAq//Ewa1/xgIz/8XCcj/EQmG/w8Ayv8TC4z/GAjX/xUD6P8ZEJP/EgHM/xUE2/8gEfj/GBGC/w0JDP8NChT/DQoO/w0KDP8NCgz/DQoM/w0KDP8NChD/DQsC/xAHV/8SAN7/CAc+/w8LMP8hEPL/Fw2l/xEA0f8PB3X/Dws+/xINUf8UDkr/FgbV/xMHp/8QDET/EAtE/wwJC/8NChD/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCg//DAoE/xAKPv8YBPD/FAe8/xcNsv8pGv//HRWn/xIBv/8UBNX/FQqv/xgOwP8QDF7/GQvA/xwM6P8ZEKr/HBO5/xAMRv8MCQX/DQoO/w0KDP8NCgz/DQoM/w0KDP8NCg3/DAoI/xAMIv8YDKH/HhC3/yMXxP8mHLb/FRA3/w8JQv8aDLr/IBLG/yca0/8eF5T/GRF9/yMWyv8nHMv/KyDQ/yEanf8NCg//DQoL/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KC/8MCgL/DAsC/w0LBf8MCgj/DAkR/w4KE/8OCw7/DgsP/w0KDf8OCxP/DgsP/w0LB/8MCgT/DAkC/w0KCf8NCg7/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg//DQoP/w0KEP8NChH/DQoR/w0KE/8NChT/DQoT/w0KE/8NChH/DQoQ/w0KEP8NCg//DQoO/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDv8NCg7/DQoO/w0KDv8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAKAAAACAAAABAAAAAAQAgAAAAAACAEAAAAAAAAAAAAAAAAAAAAAAAAA0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDv8NCg7/DQoO/w0KD/8NCg//DQoP/w0KD/8NCg//DQoO/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg7/DQoO/w0KD/8NChD/DQoQ/w0KEf8NChL/DQoT/w0KE/8NChP/DQoS/w0KEv8NChH/DQoQ/w0KEP8NCg7/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KB/8OCwv/DgsM/w4LDv8OCxD/DgsT/w4LFf8PCxf/DwsX/w4KF/8OChj/DgoV/w4LE/8OCxH/DQoM/w0KDv8NCg//DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NChH/DAgt/woHJv8KByr/Cgcq/woHKf8KByn/Cgco/woHJf8KByr/Dgon/w8LHf8OCiP/Cgcm/woHJP8LBzH/DQoa/w0KD/8NCg//DQoO/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w4LD/8NBYz/BwCM/wUAcf8HAHv/CAGE/wkBh/8KAYj/DAOJ/wsEjv8LBlP/EQwe/w4JOf8HAXT/CQGE/woAnv8MCDj/DQoO/w0KE/8NCg//DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NChH/DQsG/w4HdP8NAL7/DAKp/wsBnP8MAKb/DgDA/xAA0/8SAOD/GAXw/xAHof8QCy7/EQw4/w0Epf8NAKX/DACr/wwHTv8OCxD/DQoW/w0KEf8NCg//DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoO/w0KE/8NCwr/DwlY/w0Ayf8OALn/DgG6/wwCsP8OBZ//Ewig/xYIsP8ZC77/HhLF/xQOVP8SDDL/DgaY/wwAr/8MALj/DQZo/w8LFf8OChv/DQoU/w0KEf8NCg7/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDv8NChD/DQoT/w4KGP8PCx3/Dwdr/w8Bwf8OAMj/EQK+/wcAlf8JBGj/Ew4//xcQP/8XEET/FQ5I/xQOOv8QCIr/DQDA/w4Axf8OBYP/Dwwb/w4KIP8OChj/DQoT/w0KEP8NCg7/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoO/w0KEf8NChb/Dgoc/w8LIv8QDB//EQpN/xAEsP8OA87/SUOh/wsFo/8IAZ//DglY/xMMRv8WD03/FQ5B/xILef8PAcv/EADR/xAFnv8QDCT/Dwsk/w4KHP8NChb/DQoR/w0KD/8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDv8NChD/DQoT/w4KGf8PCx//EAso/xIMMv8UDjH/FxE+/wkEkf9EOND/mpm3/wMBpv8QBcr/EAl7/xIMT/8YEEr/FQ5q/xECz/8SANn/EgW3/xEML/8QCyj/Dwsg/w4KGP8NChP/DQoQ/w0KDv8NCgz/DQoM/w0KDP8NCg3/DQoO/w0KEf8NChX/Dgob/w8LI/8RDCv/Dwo9/wsHS/8LB0r/GBFI/wIAav+intn/s7PE/wIAn/8VBuv/GQ+Q/xIMRv8PDEv/FAXH/xQC4f8VCM3/Egw+/xEMKv8PCyT/Dgob/w0KFf8NChH/DQoO/w0KDf8NCgz/DQoM/w0KDf8NCg7/DQoR/w0KFv8OCh3/Dwso/xENJv8RCW7/DgHD/xADvf8NCln/Dgk5/xsVk//59///sbDF/wYDp/8RBq//FxBq/w4Fkf8XCcX/GAfn/xoM3/8TDE//EQwq/xALJ/8OCh7/DQoX/w0KEv8NCg//DQoN/w0KDP8NCgz/DQoN/w0KD/8NChL/DgoY/w8KH/8QCyr/EQwr/xMLW/8TAeP/FAHh/xADrv8LA5j/AACK/05Ip///////tbPR/w0Lif8TCmb/HQzm/xkI7f8cDeP/HxHu/xQOY/8RDCr/EAsq/w8KH/8OChj/DQoS/w0KD/8NCg3/DQoM/w0KDP8NCg3/DQoP/w0KEv8OChj/Dwse/xELKP8TDDP/Ew04/xQLfv8WBt7/EQHt/ykbzv+BgLz/dnSl/+fm7v//////ycba/yIaW/8SCmb/IhTT/yQV+v8pG///GhOE/xALJ/8QDCz/Dwsg/w4KGP8NChP/DQoP/w0KDf8NCgz/DQoM/w0KDf8NCg//DQoS/w4KGf8OCif/DQks/xAKOf8TDT3/FA49/xMMaP8TDHn/Egp4/4uHpv///////////+7u8//+/vj/zszb/ykjV/8UDVP/IRmP/yIak/8ZEmD/EQsu/xAMKv8PCyD/DgoY/w0KE/8NCg//DQoN/w0KDP8NCgz/DQoN/w0KD/8NChL/DgsV/w0GhP8HAW//BQJU/xMNQv8OCUr/BQNa/xIJnv8WDn3/AABI/1dVnf/8+/f/zs3Y/xkWa/8xLIP/HReS/wMAXf8QCkf/Eww2/xIMNv8SDDP/EAso/w8KH/8OChj/DQoS/w0KD/8NCg3/DQoM/w0KDP8NCg3/DQoO/w0KE/8OCwz/Dwd9/w4Byf8JAoj/Dwo3/w8Jdv8WBOP/GwzW/xAKZv8PBar/AACu/0ZBwP/49/r/YV29/wAAdP8OBJ//DAK9/xEKcP8VDj//Egw9/xEML/8QCyb/Dgod/w0KFv8NChL/DQoP/w0KDf8NCgz/DQoM/w0KDf8NCg7/DQoT/w0LCv8PCV3/DgDL/woBm/8JCC7/EgW7/xcD8P8YEXT/Egp+/wsAwf8UCan/BwOI/0E6qf/Ny+X/JSR9/woDlP8QANb/EQiN/xUPNf8TDTb/EQss/w8LI/8OChv/DQoV/w0KEf8NCg7/DQoN/w0KDP8NCgz/DQoM/w0KDv8NChH/DQoM/w4JPf8LAKr/CwGg/wsFcf8UAOD/FQmv/xAMNf8VDXH/DQDK/w4Gnf8WETr/AgBo/zUm3P9iXpX/DAeF/xIB4P8PBZj/Cggv/wsHPf8PCij/Dwsf/w4KGf8NChP/DQoQ/w0KDv8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KEP8NCgz/Dgou/wwDl/8MApr/EgDa/xUA6/8XB9j/DweD/w8JYf8QAcv/DgOu/xILev8VBs7/DwDt/xoNzP8YEHn/EgDa/xICyf8SBrj/GAzT/xALZf8NChH/DQoY/w0KEf8NCg//DQoN/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoO/w0KDf8OCxv/EQK5/w4Dsv8QCYL/GA57/xkJxf8fDP3/FA2O/xECuv8PAcn/FQ50/xkJwP8dD8P/HhHI/xYQdf8UA87/FAHg/xsL2f8kFef/Ihi7/w4LG/8NChL/DQoQ/w0KDv8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoP/w0LDf8RBKH/FADo/wcFWP8HBwD/FQ5t/yMR//8YEKH/EQOn/xIB4v8MCFH/DQko/w0KN/8PCjb/FA8+/xcHyv8XBeX/DQpG/wsJH/8MCC//DQoX/w0KEP8NCg//DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NChD/DQsE/xMGjv8WAuj/Egef/w8Ihv8ZEK7/KBj+/x8XwP8SBZr/FADw/xEFpf8QCJT/Ewue/xAKmP8NCTL/GAyv/xsI8v8UC6L/EwyP/xYPn/8OClj/CwgA/w0KD/8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KEP8MCgD/Fg1+/xwJ/f8gDvv/JhT//yka//8uIf//Hxl//w4JNv8VBsn/HAj//yEP//8nFv//LR7//xgTjf8aD5T/IxH//ykY//8uHv//MyP//y0i/v8TD1H/DAkF/w0KDv8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KCf8QDCb/EgxN/xUPTv8YElX/GhRd/xoVU/8OChb/DgoU/xAMLv8YEGT/GBJi/xkTZP8cFmr/GhVe/xQPPf8aFGf/GhRh/xsVYP8aFV7/HRdm/xcTT/8MCQj/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/wwKCP8MCgH/DAkC/wsJA/8LCAP/CwgI/w0KFv8OChj/DQoU/wwJC/8MCQv/DAkK/wsICP8LCAj/DAkM/wsJAv8LCAH/CwgA/wsIAP8KCAD/CwgA/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KD/8NChD/DQoQ/w0KEv8NChL/DQoR/w0KEf8NChP/DQoV/w0KFf8NChX/DQoV/w0KE/8NChH/DQoS/w0KEf8OChD/DgoQ/w4KD/8NCg7/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg7/DQoP/w0KD/8NCg//DQoP/w0KD/8NCg7/DQoO/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAACgAAAAwAAAAYAAAAAEAIAAAAAAAgCUAAAAAAAAAAAAAAAAAAAAAAAANCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDv8NCg7/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoN/w0KDf8NCg7/DQoO/w0KDv8NCg7/DQoP/w0KD/8NCg//DQoP/w0KDv8NCg7/DQoO/w0KDv8NCg3/DQoN/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg3/DQoO/w0KD/8NCg//DQoQ/w0KEP8NChD/DQoR/w0KEf8NChH/DQoR/w0KEP8NChD/DQoQ/w0KD/8NCg//DQoO/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoO/w0KDv8NCg//DQoQ/w0KEP8NChH/DQoS/w0KEv8NChP/DQoT/w0KFP8NChT/DQoT/w0KE/8NChL/DQoS/w0KEf8NChD/DQoQ/w0KD/8NCg7/DQoN/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoO/w0KD/8NCg//DQoQ/w0KEf8NChL/DQoT/w0KFP8NChX/DQoW/w0KF/8NChf/DQoX/w4KGP8OChj/DgoX/w4KF/8NChb/DQoV/w0KFP8NChT/DQoT/w0KEv8NChD/DQoP/w0KDv8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg7/DQoI/w4LCP8OCwv/DgsL/w4LDf8OCw7/DgsQ/w4LEv8PCxT/DwsV/w8LF/8PCxj/DwsZ/w8LGf8OChn/Dgoc/w4KG/8OChr/DwsW/w8LFf8OCxT/DgsR/w0LDP8NCg//DQoR/w0KD/8NCg7/DQoN/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDv8NCgn/Dgor/wkGPP8IBTL/CQU5/wkFOP8IBTn/CQU5/wkFOP8JBTj/CQU3/wkFNv8JBTX/CQUz/wkFOv8OCjH/Dwse/w8LIP8PCyD/Cgcy/wgFMf8IBSz/CQYv/woGQ/8MCSP/DQoQ/w0KEv8NChD/DQoP/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KEP8NCgX/DwtE/wsCrv8GAXb/BABk/wUAa/8FAG7/BgFt/wYBbv8GAW7/BgFs/wcBa/8HAmn/CANm/wYBcf8JA2b/EAwj/xALJ/8QCyb/CQRa/wUBXP8IAnT/CgCL/wkAo/8MB0L/DgsN/w0KFf8NChH/DQoQ/w0KDv8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KD/8NCgz/Dwwi/w4Dqf8NALP/CwKg/wgCi/8KAZH/DAGj/w0Brv8OAbj/EAHB/xICyf8UAtD/FgXb/xcKzP8IA3//Dwo5/xEMLP8QDCP/DQh0/wwCqv8NAJ//DQCc/wwApv8MBlX/DgsQ/w0KGP8NChP/DQoR/w0KEP8NCg//DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoO/w0KEP8NChH/DgwV/w4Flv8MALP/DQC2/wwBtP8KAp3/CwCU/wwApP8MALL/DQC6/w8Axf8QAM//EQDV/xgG5/8VCcj/CwdT/xMNMP8SDCr/Dwpo/wwCtP8MAJ//DACf/wwAr/8MBWz/DwsU/w4KG/8OChb/DQoT/w0KEf8NChD/DQoO/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg7/DQoP/w0KEf8NChX/DgsM/xAHiv8NAMX/DQGv/w0Auf8OAcL/DQO0/wwDo/8NA6z/EAO+/xIDyf8TAtP/FgXb/xkI4v8gEPj/GRCs/xIMN/8TDDP/EAtY/w0Etf8MAKv/DACo/wwAuP8LBIL/Dwsa/w4KHv8OChn/DQoW/w0KE/8NChH/DQoP/w0KDv8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg//DQoQ/w0KEv8NChf/DgoS/xAKRv8OArT/DgDI/w4Auf8OALr/DgDE/w8Dxf8QCZT/DQpm/xQOX/8aEmH/GRJk/xkSZv8bE2n/GxRq/xQNQ/8UDTv/EgxK/w4FsP8MALb/DQGx/w0Av/8MA5n/Dwsj/w8LIf8OCh3/DgoY/w0KFf8NChL/DQoQ/w0KD/8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDv8NChD/DQoS/w0KFP8OChf/Dgod/w8LGP8PCzD/DgSS/w8Azv8PAMT/DgC+/xECuf8HAKX/BgCZ/wgDY/8KBkL/FA1A/xUOQP8TDT//Ew0+/xUORf8UDkP/Ew1D/xAIpv8OAML/DQG5/w8Axf8OA67/Dwsu/w8LJP8PCyD/Dgob/w4KF/8NChT/DQoS/w0KEP8NCg7/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KD/8NChD/DQoT/w0KFv8OChr/Dgse/w8LJf8QCyX/EAwm/xAIbP8QAcX/EADS/w0EvP9NSJH/DQmS/wkCvv8NBpb/BwRZ/xAKTf8YEE7/Fg9N/xUOSv8VDkn/FA5B/xEKlf8PAMv/DwDC/xAAzP8PAsL/EAs9/xALJf8PCyT/Dgse/w4KGv8OChb/DQoT/w0KEf8NCg//DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoO/w0KEP8NChL/DQoU/w4KGP8OChz/Dwsh/xALJv8QCy3/EQw0/xINLv8SDE7/Ewes/wYA2f8+NML/oaCv/wUEg/8MAsv/FAe//wkFcv8KBk3/FQ5P/xcPTv8WDk7/FQ5D/xIMgP8RAdL/EADJ/xEA0P8RAtL/EApO/xEMJ/8QCyj/Dwsh/w4KHf8OChj/DQoV/w0KEv8NChD/DQoO/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoP/w0KEP8NChP/DgoW/w4KGv8PCx//Dwsk/xALKv8RDDD/Ew02/xQNPv8VDjz/FQ9B/xgOjP8AAMb/nJbc/7u6xv8DA3n/CwDL/xoI3v8RCZ3/CAVa/xQNUv8XEFH/Fw9J/xINbP8SA9L/EQDQ/xIA0/8TA97/EApi/xIMKP8QCyz/Dwsk/w8LH/8OChr/DgoW/w0KE/8NChD/DQoP/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg7/DQoP/w0KEf8NChP/DgoX/w4KHP8PCyH/EAsn/xEMLf8RCzP/DQg8/w4JPv8OCUH/EQtI/xcQQv8SDGn/Fw2j//Hx+f+1s8j/BwZ7/wkAxf8cCO3/GQ3M/xQNZ/8WDk7/FA5N/xQPXf8UBcz/EgDY/xMC1v8WBuf/Egp6/xIMKf8RDC//EAsn/w8LIf8OChz/DgoY/w0KFP8NChH/DQoP/w0KDv8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg7/DQoP/w0KEv8NChX/DgoZ/w4KHf8PCyP/EAsq/xIMLP8QCkX/CAJ5/wgCdf8IA3X/CARw/xYOVv8cFUn/CgJn/2Ncwv//////trXK/w0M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Ff8NChL/DQoQ/w0KDv8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg7/DQoP/w0KEf8NChX/DwsQ/xAIff8MALj/DwHB/wgCjv8HBSf/EApz/xMB3P8VAuL/Gg7D/xUPSf8WD2//DQG6/wwAtf8OBa//GBB9/x0Ufv8IAIT/XlnB//f37f8tKpP/BgJg/xMGt/8OAML/EAHS/xEKcP8VDjj/Ew06/xMNMv8RDC3/EAsn/w8LIf8OChz/DgoY/w0KFP8NChH/DQoP/w0KDv8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoP/w0KEP8NChX/DgsN/w4JXf8LAKz/DgDA/woCj/8EBSr/EQa2/xIA3v8XB9j/FA9s/xUNQP8YEVz/DwS2/w0Avv8LA7f/EQxY/xQNP/8ZFE//AADA/1JJzf+dnLr/DgxW/xMIr/8PAMv/EQDa/w8IfP8PCi//Dgk6/w4KNP8QCyr/Dwsk/w8LH/8OChr/DgoW/w0KE/8NChD/DQoP/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoO/w0KEP8NChP/DQoN/w4KPf8JA4b/CwCg/w0Bu/8QA7L/EwHR/xQA2/8ZCsj/Cwha/wYERv8VDkr/Egat/w4Axf8NAsX/Dwto/wwHW/8HBGP/GgvD/wQA3/86LtD/NTBj/w8ElP8SANX/EgDb/w4Fkv8GA1D/CARn/wgEcP8NCEL/Dwwc/w4KHv8OChj/DQoU/w0KEf8NChD/DQoO/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KD/8NChL/DQoM/xALNP8OArT/CgR//wsCmf8RANr/EgDg/xQB5f8XBOn/Gwva/xAJkf8JB0v/Ewib/w8Ay/8QAdP/Dgpu/xoOmv8UAef/FQPa/xgG3v8TAfH/EAmB/xYOd/8TAd3/EQDT/xQC2f8YB9v/HQze/yIT7v8TDJH/DAkU/w4KHP8NChb/DQoT/w0KEf8NCg//DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDv8NChD/DQoP/w8MHv8QA7T/EAHQ/w4Gi/8OCIr/GQ6q/xgMp/8WB8//Ggjr/yEO+v8VDpj/EQiB/xAA1f8RANv/DQeD/xgQdv8WBOr/Fwbh/xoK6P8gD/r/GxC//xYQYf8UA9n/EgDY/xQC3f8XBe3/HAv2/yMS//8mGf//Eg5V/w0JDv8NChb/DQoS/w0KEP8NCg7/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDv8NCg//DQoQ/w4MEf8RBZ//EADV/xMD2f8IBXH/EA0j/xIOFv8XEV//Hg3s/yAO8/8ZD7z/EAlv/xEA1v8SAN3/Dgah/xMOQv8XDlz/Fw9d/xwVZ/8dFWn/GhNg/xYQT/8WB8//EwHf/xUF3P8YEIj/HBRx/x0Vcv8gGH3/GRRT/wwJEP8NChT/DQoQ/w0KD/8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg7/DQoR/w0LB/8SB43/EgDY/xYD3P8IBHz/BAMl/wcFKf8QDEH/IRLh/yIS+P8eE9D/EApj/xMBz/8TAN//EAW0/wgHMv8LBzf/CgY5/woFN/8JBTr/Dgk1/xQPNP8YC8H/FgPm/xkI5/8KB07/BgUT/wcEIP8FAxz/CQUe/w4LE/8NChH/DQoP/w0KDv8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoR/w0LA/8TCXX/EwDe/xcD4v8QCJD/CAVY/wkGaP8PCm//JBbl/yUW+P8iGOj/EQxm/xUEyf8SAN7/FATP/wsGcP8LB3P/DAd4/wwHeP8LB3z/CARm/xINJP8ZDqf/FwTt/x0L7v8SC5T/Cgdo/wwIeP8NCXb/Cwd8/woHKP8OCwr/DQoQ/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoQ/wwKAv8TDFz/FwTj/xcF2/8bCeX/Hw3p/yIS6/8kFvH/Jxj0/ygb9/8rIP7/Ew9N/xMFoP8UAe7/FQLf/xsI6v8eDe7/IhHx/yYW8v8qHPj/Fw+u/wkGIv8aEYX/Gwnz/x0M5v8jEvD/Jxjz/yoc8/8tH/T/LiLy/xQPj/8JBwj/DQoL/w0KDv8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoQ/wwJAv8UD0f/HQ34/x0L9f8fDfr/IhH9/yQT//8nGP//Kx3//y8k//8jHIL/DwsZ/w8LKv8TCKL/GQb0/xoJ9f8dDPr/IBD//yQV//8oGv//LCD//xQQfv8YEWD/IhH//yIS/v8lFv//KRr//ysc//8tH///MCL//zIm//8aFY//DAkH/w0KDv8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KCv8QDBz/FQ1j/xQMZf8XEGv/Hhd3/x4Wev8gGX3/IxyH/x8ZaP8OChL/Dgoe/w8LHP8OCx3/GRFz/x4UiP8eFof/HxeL/yAZjf8iGo7/JB2T/x8ae/8UDzX/IBmK/x8Yif8hGoz/IhyM/yMci/8iHIv/IhyK/yMci/8iHI3/EA0h/w0JCP8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCgv/DAkA/wwKAP8MCQD/CwkB/wsJAv8LCQT/CwgE/wsICv8OChn/DgoZ/w4KG/8OChv/DgoP/w0KDf8NCg3/DQoN/w0JDP8MCQv/DAgI/wwJC/8NChP/CwkE/wsJA/8LCQH/CwkA/wsIAP8LCAD/CwgA/woIAP8KCAD/DQoK/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoQ/w0KEf8NChH/DQoS/w0KE/8NChT/DQoV/w0KFf8NChT/DQoU/w0KFv8NChb/Dgoa/w4KGv8OChr/Dgoa/w4KGf8OChn/DgoY/w0KFv8NChP/DQoV/w0KFP8NChP/DQoS/w0KEv8OChH/DgoR/w4KEP8NCg//DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoO/w0KDv8NCg//DQoQ/w0KEP8NChH/DQoR/w0KEv8NChP/DQoT/w0KE/8NChP/DQoT/w0KE/8NChL/DQoS/w0KEf8NChD/DQoQ/w0KD/8NCg7/DQoN/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg3/DQoO/w0KD/8NCg//DQoP/w0KEP8NChD/DQoR/w0KEf8NChH/DQoR/w0KEP8NChD/DQoP/w0KD/8NCg//DQoO/w0KDf8NCg3/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoN/w0KDf8NCg7/DQoO/w0KDv8NCg7/DQoP/w0KD/8NCg//DQoP/w0KDv8NCg7/DQoO/w0KDv8NCg3/DQoN/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAoAAAAQAAAAIAAAAABACAAAAAAAABCAAAAAAAAAAAAAAAAAAAAAAAADQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDv8NCg7/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg7/DQoO/w0KDv8NCg7/DQoP/w0KD/8NCg7/DQoO/w0KD/8NCg//DQoO/w0KDv8NCg7/DQoO/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoO/w0KDv8NCg//DQoP/w0KD/8NCg//DQoQ/w0KEP8NChD/DQoQ/w0KEP8NChD/DQoQ/w0KEP8NCg//DQoP/w0KD/8NCg//DQoO/w0KDv8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg7/DQoO/w0KD/8NCg//DQoQ/w0KEP8NChH/DQoR/w0KEf8NChH/DQoR/w0KEv8NChL/DQoR/w0KEf8NChH/DQoR/w0KEf8NChD/DQoQ/w0KD/8NCg//DQoO/w0KDv8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoN/w0KDv8NCg7/DQoP/w0KD/8NChD/DQoR/w0KEf8NChL/DQoS/w0KE/8NChP/DQoT/w0KFP8NChT/DQoU/w0KFP8NChT/DQoT/w0KE/8NChL/DQoS/w0KEf8NChH/DQoQ/w0KEP8NCg//DQoO/w0KDv8NCg3/DQoN/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoO/w0KDv8NCg//DQoQ/w0KEP8NChH/DQoS/w0KEv8NChP/DQoU/w0KFf8NChX/DgoW/w4KFv8OChb/DgoX/w4KF/8OChb/DgoW/w4KFv8NChX/DQoV/w0KFP8NChP/DQoS/w0KEv8NChH/DQoR/w0KEP8NCg//DQoO/w0KDv8NCg3/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg//DQoP/w0KEP8NChD/DQoR/w0KEv8NChL/DQoT/w0KFP8NChX/DQoX/w4KGP8OChj/DgoZ/w4KGv8OChr/Dgoa/w4KG/8OChv/Dgoa/w4KGf8OChn/DgoY/w4KGP8OChj/DQoX/w0KFf8NChX/DQoU/w0KFP8NChL/DQoQ/w0KEP8NCg7/DQoO/w0KDf8NCg3/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg3/DQoG/w4KC/8OCwz/DgsM/w4LDv8OCw//DgsQ/w4LEf8OCxP/DwsU/w8LFv8PCxf/DwsY/w8LGf8PCxr/Dwsb/w8LG/8PCxv/Dwsb/w4KHv8OCh3/Dgoc/w4KHP8OChr/DwsX/w8LFv8PCxb/DgsV/w4KEv8NCgz/DQoQ/w0KEv8NChH/DQoQ/w0KD/8NCg7/DQoO/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCgz/DgsT/w0JUv8HBEH/BwNC/wgER/8HA0b/BwNH/wcDR/8IA0f/CANH/wgDR/8IA0f/BwNF/wgDRP8IA0T/CANC/wgDQf8IA0H/BwRF/wwIPv8QDB//Dwsi/w8LIf8QDB7/DAkx/wcDQP8HAzv/BgM2/wcENP8IBTz/CQVW/wwILv8NCw//DQoT/w0KEf8NChD/DQoP/w0KDv8NCg3/DQoN/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg7/DQoP/w4MCv8QCI3/CgGk/wYBaf8EAFz/BQBh/wQAY/8EAGL/BQBg/wUAX/8FAF7/BQFd/wQBW/8FAVj/BQFV/wQBU/8EAVL/BAFN/wQAZv8JAnj/EAsn/w8LJv8PCyf/Dwwe/w0ISv8EAFX/BAFL/wYCY/8IAnz/CgGR/wkApf8LBkz/DgsO/w0KFv8NChP/DQoR/w0KEP8NCg//DQoO/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoO/w0KEf8NCgb/EAth/wwAuv8NAav/CQOP/wcCfP8IAYP/CQGN/wsClP8LApv/DAKh/w0DqP8OA6z/EAOx/xEDtf8TBLn/FAa7/xcKxv8RCZ//BQB8/w8JR/8RDCb/EAss/xALI/8PCUX/CgWN/wwDkP8NAZ//DACe/wwAmf8LAKP/CwVd/w8LEP8OChj/DQoV/w0KE/8NChL/DQoQ/w0KD/8NCg7/DQoO/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoO/w0KD/8NChL/DQoI/xAMRv8MAbP/DQCt/w0AuP8MArD/CQKT/wkAjf8LAJ3/DACp/w0AsP8OALn/DgDB/w8AyP8RAND/EgDW/xMA2/8VA+P/Gwvk/w0Gm/8JA2D/Ew0t/xEMMf8RDCv/Dws5/wwGrv8MAKn/DQCc/wwAnP8NAJz/CwCp/woEcv8PCxX/Dgoa/w4KFv8NChX/DQoT/w0KEf8NChD/DQoP/w0KDv8NCg3/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoO/w0KD/8NChD/DQoT/w0KDf8PDC//DgOw/wwAsf8MALD/DAC2/w0Bu/8LA6b/CgKQ/wsAmP8MAKX/DQCt/w0AtP8OALr/EAHD/xEAyv8RAM//FAPV/xgG4f8cDd7/CwaE/xAKN/8SDDT/Egwz/xELMv8NCJv/DAGt/wwAo/8MAKP/DACj/wwAr/8KBIf/Dwsc/w4KHP8OChn/DgoW/w0KFf8NChP/DQoR/w0KEP8NCg//DQoO/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoO/w0KDv8NCg//DQoR/w0KE/8NChP/Dwwd/w8Fqf8NALj/DACz/w0As/8NALf/DgDC/w0DvP8LA6L/CwCf/wsAs/8NAL//DQDG/w4A0f8RANj/EgDe/xQC5v8XBuv/HQv3/xwQ5v8QCl//Ew0z/xIMO/8SDDH/DwmM/w0Ctv8MAKn/DACp/wwAqf8MALX/CgOY/w4LJf8PCx7/Dgoc/w4KGf8OChf/DQoU/w0KEv8NChH/DQoQ/w0KDv8NCg7/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoN/w0KDv8NCg//DQoQ/w0KEv8NChT/DQoY/w8LEv8RCIn/DgDN/w4Auf8OALj/DgC6/w4Auv8PAML/DgLJ/w8GuP8SDJH/EAqO/xUOkf8bEZL/GhCW/xsQmv8cEp//HhSj/yAVpf8kGLT/GxR6/xIMN/8TDT//Ew00/w8Kd/8NA7z/DACw/w0AsP8MALH/DQC5/wsBqv8OCjP/Dwsf/w8LIP8OChv/DgoZ/w4KF/8NChT/DQoS/w0KEf8NCg//DQoO/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDv8NCg//DQoQ/w0KEv8NChP/DQoW/w4KGf8OChr/Dwsj/w4Gd/8PAMX/DwDG/w4Au/8OAL3/DgC+/w4Av/8OAMb/DgSs/woGaf8EA0j/DQlA/xYQOv8WEDn/FQ86/xUPOv8VDzr/FQ44/xUOP/8UDUP/FA1C/xQNOf8QC2X/Dwa9/w0AuP8NAbX/DQG3/w4Avf8MAbr/DglB/xALIP8PCyP/Dwse/w4KG/8OChj/DgoW/w0KFP8NChL/DQoQ/w0KD/8NCg7/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg//DQoP/w0KEf8NChP/DQoV/w4KF/8OChr/Dgoe/w8LH/8PDBr/DwlP/w4Csv8PAND/DwDC/w8Awf8OAMH/EQK0/wgAoP8HALj/DQWd/wUCZv8GA1L/EgtO/xcPSf8VDkn/FQ5K/xUOSv8VDkf/FQ5G/xUORv8VDj//EQxX/xAHuP8OAMD/DgG7/w4Avf8PAML/DwLI/w4IUv8QDCH/Dwsm/w8LIf8PCx7/Dgoa/w4KF/8NChX/DQoS/w0KEf8NCg//DQoO/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg7/DQoP/w0KEP8NChL/DQoU/w4KFv8OChn/Dgoc/w8LH/8PCyT/EAsq/xEMI/8QDDX/EAaO/xAA0v8QAMz/EALG/wsEuv9QS4v/EA19/wQAsf8SBsD/CwWH/wMCWf8MB1H/Fg5N/xcPSv8VDkv/FQ5K/xUOSf8VDkn/Fg5F/xINTP8RCaz/DwDJ/w4Awf8PAMX/EADH/xAB0/8OCGf/EQwj/xALKf8PCyP/Dwsg/w4KHf8OChn/DgoX/w0KFP8NChL/DQoQ/w0KD/8NCg7/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoO/w0KD/8NChH/DQoS/w0KFf8OChj/Dgob/w8LHv8PCyL/EAsm/xALKv8RDDH/Egwx/xINLf8RCWj/EALC/xIB1/8HAMr/OTC2/6als/8KCXH/BQCt/xIE1f8SB7D/BwRt/wUCU/8SC1L/GBBO/xYOTf8WDk3/Fg5L/xYOSv8TDUb/Egya/xABz/8PAMf/EADK/xAAy/8RANr/Dwd7/xEMJv8QCyz/EAsm/w8LIv8PCx//Dgob/w4KGP8NChX/DQoT/w0KEf8NCg//DQoO/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoO/w0KD/8NChD/DQoS/w0KFP8OChb/DgoZ/w4KHP8PCyD/Dwsl/xALKP8QDC3/Egwy/xIMNv8SDTz/Ew40/xMNTf8SB6f/FgPc/wAAwf+VkMn/xMLN/wgGbP8EAKb/EgLZ/xcG0/8QCZD/BAJY/woGU/8WD1L/Fg9O/xYPTv8WDk3/FA1G/xENhf8RAtT/EQDM/xEAzv8RAND/EwLf/xAHj/8RDCr/EQwv/xALKf8PCyX/Dwsh/w4KHf8OChn/DgoX/w0KFP8NChL/DQoQ/w0KD/8NCg7/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDv8NCg//DQoR/w0KEv8NChX/DgoX/w4KG/8PCx//Dwsi/xALJ/8QCyv/EQww/xIMM/8SDTj/Ew08/xQNQv8VDkD/FQ9C/xYOgv8QBdH/Egm4/+7u8P+8us3/Cwps/wQApf8RAtT/FwXm/xkNv/8JBm3/BwNV/xcPVP8WD1D/Fg9Q/xUNSP8SDXH/EwTT/xAA0f8RANL/EgDS/xQD4v8QB6f/EQwv/xEMMf8QCyv/EAsn/w8LIv8PCx7/Dgob/w4KGP8NChX/DQoT/w0KEf8NCg//DQoO/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg7/DQoQ/w0KEf8NChP/DgoW/w4KGf8OChz/Dwsg/w8LJP8QCyn/EQwt/xIMMv8RCzr/Egw//xMMQv8TDEX/FA1J/xUNSf8WD0P/GRJh/wMAq/9gWbr//////7y6zf8QD2//AgCk/xIC0f8XA+j/Hw/i/xQNnv8UDVf/FxBQ/xcQU/8YEE//Ew9g/xUHy/8SANf/EwHV/xMC1/8WBeP/Ewi8/xELOP8SDDL/EQwu/xALKP8PCyT/Dwsg/w4KHP8OChn/DgoW/w0KE/8NChH/DQoQ/w0KD/8NCg3/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg7/DQoP/w0KEP8NChL/DQoU/w4KF/8OChr/Dgod/w8LIf8PCyb/EAsq/xEML/8RDDb/BQNN/wQBUP8EAU7/AwFJ/wIBTv8OCFz/Fw9O/xUPS/8aElL/DgaW/8C+3P//////xMLT/xUUcf8BAKT/EwPQ/xYD5v8bDuP/FA1i/xYOU/8HBE7/CgZE/w0KTP8WCcL/FAHe/xQE2f8VBNv/GAfj/xYKzv8RC0X/Egwx/xEMMf8QCyv/EAsm/w8LIf8OCh7/Dgoa/w4KF/8NChT/DQoS/w0KEP8NCg//DQoO/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoO/w0KD/8NChH/DQoS/w0KFf8OChj/Dgob/w8LH/8PCyP/EAsn/xAMLP8SDDD/Egw7/w8Gl/8OBKf/DgSl/xAEqf8QB6f/CgZq/xgQTf8XEFf/HBNM/w4Gif9BObr/+fr0///////Oy9n/HBp0/wAAoP8TA9P/Fwbk/xQNef8WDlD/Dgp1/wgEYf8FBDb/GA6l/xYE5/8WBt3/Fwff/xoK5P8aDd//EgtV/xIMMf8SDDL/EAws/xALJ/8PCyP/Dwsf/w4KG/8OChj/DQoV/w0KEv8NChH/DQoP/w0KDv8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDv8NCg//DQoR/w0KEv8NChX/DgoY/w4KHP8PCx//Dwsk/xALKP8RDC7/Egwz/xMOM/8TBq7/EgDf/xIA2f8TAOL/Fwbo/wkGXv8FBDX/CQVJ/wcEP/8VEGn/AAC3/6KeyP///////////9jV4P8lInj/AACd/xME3v8VC5H/Fg9E/xoSm/8YBuH/Fwm5/xkMw/8YB+f/GQjh/xkK4/8bC+T/HQ/r/xMMaP8SDC//Egw1/xEMLv8QCyn/Dwsk/w8LIP8OChz/DgoY/w0KFf8NChP/DQoR/w0KD/8NCg7/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg7/DQoP/w0KEf8NChP/DgoW/w4KGf8OCh3/Dwsg/w8LJf8QCyr/EQwv/xIMNv8TDi7/FAmJ/xIA2v8SAM//EgHV/xUD4v8SCZb/CQVx/woEev8IBHL/Dwl3/woCuP8kG6H/8O/w//n5/P//////4N7m/y4re/8AAKX/Fg6p/xcPRv8YEYL/FQTl/xYE5P8YB+f/Ggrk/xwL5v8dDef/Hg7m/yAT9P8UDn//Egwu/xIMNv8RDC//EAsq/w8LJf8PCyH/Dgod/w4KGf8OChb/DQoT/w0KEf8NChD/DQoO/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoO/w0KEP8NChH/DQoT/w4KFv8OChr/Dgod/w8LIf8PCyb/EAsr/xEMMP8SDDb/Ew0y/xMMZv8TAuL/EwHY/xIB1/8SAdr/FAHh/xQC3/8SAdb/CgDE/wgAr/8KAqL/AACH/3dzq///////9/f5///////o5uv/NjSI/wAAi/8dFFf/GhJh/xsPyf8XBuj/GQnh/xsM5v8dDun/HxDr/yAR6v8kF/r/FxCX/xIMLv8SDDj/EQww/xALK/8PCyb/Dwsi/w4LHf8OChr/DgoW/w0KE/8NChH/DQoQ/w0KD/8NCg3/DQoN/w0KDf8NCgz/DQoM/w0KDf8NCg3/DQoN/w0KD/8NChD/DQoR/w0KFP8OChb/Dgoa/w4LHf8PCyH/Dwsm/xALK/8RDDD/Egw1/xMNO/8TDTr/Ewp7/xQE3P8UA+D/EwLY/xIB1f8RANL/EQDG/xwTqP8OCYP/DQlw/wwLY/8QDln/0dDd///////5+Pr//////+7t8v9JRIH/CQBM/xwTVv8aElv/HxWx/x0N7v8dDe3/IBHr/yET7f8iE+v/Jhj7/xsTr/8RDDD/Egw4/xEMMf8QDCv/EAsn/w8LIv8OCx3/Dgoa/w4KF/8NChT/DQoR/w0KEP8NCg//DQoN/w0KDf8NCg3/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg//DQoQ/w0KEf8NChT/DgoX/w4KGv8OCx7/Dwsj/w8LJ/8QDCz/EQwx/xIMNf8TDTv/Ew1A/xQOOv8TDGn/FQjR/xUE6/8UAuX/FQLl/wkA1v9mYLr/5ubr/97c5v/e3eb/2tni/+np7//+/v7//f39//r6+///////9vX3/1pTh/8GAEr/GhJV/xoTUP8iGZH/IxXm/yIU+v8lFvn/Jxn5/yod//8iGc//EQw2/xIMN/8RDDH/EQws/xALJ/8PCyL/Dgse/w4KGv8OChf/DQoU/w0KEv8NChD/DQoO/w0KDv8NCg3/DQoN/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoP/w0KEP8NChH/DQoU/w4KF/8OChr/DgsZ/xAMIP8QDCT/EQ0p/xINLv8TDTP/Ew07/xMNP/8UDUb/FQ4+/xUOWv8cEar/GQ6r/xgLqP8YC6z/CQGV/3x3qP///////////////////////f39//7+/v///////Pz8///////9/f7/amSS/wYAS/8YD1X/GBBJ/yEZbf8pHsX/KyLY/ywj1f8tJdr/KCC+/xMNPf8SDDX/EQwx/xEMLP8QCyf/Dwsi/w4LHv8OChr/DgoX/w0KFP8NChL/DQoQ/w0KDv8NCg7/DQoN/w0KDf8NCgz/DQoM/w0KDf8NCg3/DQoN/w0KD/8NChD/DQoR/w0KFP8OChb/Dgoa/w4LLv8LCCz/DAc2/w0IOf8NCDv/Dgo+/xMNOv8TDT//FA1D/xQNSv8QCkv/EgxJ/xALS/8PCkP/EQxH/xcQV/8FAEn/XlmK//j3+//+/v//+vr7/////v/9/f3/9vf5//38///7+v3//Pv8/////v96dpj/DQdN/xIMVf8PCUz/FhBK/xgRSP8XEEX/Fg9B/xUOPv8TDTv/Egw1/xEMMf8QDCz/EAsn/w8LIv8OCx3/Dgoa/w4KF/8NChT/DQoR/w0KEP8NCg//DQoN/w0KDf8NCg3/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg7/DQoQ/w0KEf8NChP/DQoY/w8LEf8PCn//CQKH/wQBTf8EAFX/BABY/wUCXv8SDD//Ew09/xUOQf8NCFb/AQBa/wAAUf8DAVL/DAZ8/xYNuP8VDnH/Ew5S/wAAQP9GRHX/7u3t///////5+fv//f3+/2hljv8qKVT/MC5j/y8saf84Mn7/Ojah/wsHWv8CAE3/AwBc/w4IXv8WDkn/FA1H/xQMQ/8UDT//Eg06/xIMNf8RDC//EAsr/w8LJv8PCyL/Dgod/w4KGv8OChb/DQoT/w0KEf8NChD/DQoP/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoO/w0KD/8NChH/DQoT/w0KGP8OCg7/EAto/w0Bx/8NBJr/CANa/wQATf8FAWz/EQtC/xQNOv8TDUf/BQJZ/wYDT/8QCX3/GQy8/x4N8/8ZD7L/EwxI/wYEWP8NCH//AABt/zQxjP/g3ub///////z8/v/EwtH/AABa/wAAhv8AAHL/CQNY/wAAo/8LA6T/CwZz/wMBVf8MBmj/Fg9J/xQORv8UDUL/Ew0+/xINOf8SDDT/EQwv/xALKv8PCyX/Dwsh/w4KHf8OChn/DgoW/w0KE/8NChH/DQoQ/w0KDv8NCg3/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDv8NCg//DQoR/w0KEv8NChf/DgoP/xEMT/8NAbr/DgDB/w8Duv8KBXn/BAFv/w4JRP8VDzn/DQhK/w0Hgf8XCb3/GQbm/xkG8P8aDNf/FQ5g/wsHRv8MBJb/DAG6/w8Ft/8AAK7/Ih6c/87M2////////////29rqP8AAKv/Dwik/xIOVv8PB5//CgCz/w0Duv8OB5z/DAZ5/xUOSv8VDkT/FA1B/xMNPP8SDDj/Egwz/xEMLv8QCyn/Dwsk/w8LIP8OChz/DgoZ/w0KFf8NChP/DQoR/w0KD/8NCg7/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg7/DQoP/w0KEP8NChL/DQoW/w0KEf8RDTj/DgKx/w0Atf8OAMT/EAPK/wUBdP8MB0H/Ew03/wwIVf8WCM//FADl/xYD3P8aCej/FxCY/xMNR/8MBYj/DAC2/wsArf8LALD/EAO2/wQAuP8TDqL/uLXQ///////n5uj/GxiK/wUCqv8RDFb/EAeT/wsAt/8NALP/DwDP/w4HrP8TDUf/FQ5D/xMNQP8TDTv/Egw2/xIMMf8QDCz/EAsn/w8LI/8PCx//Dgob/w4KGP8NChX/DQoS/w0KEf8NCg//DQoO/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoO/w0KD/8NChD/DQoS/w0KFP8NCRP/EA0o/w4Fpv8MALX/DgC5/w8Bxv8FAnj/CgY9/w4KM/8QCoL/EwLd/xQC1v8XBOb/Gw/H/xQPWP8XEGD/DQO3/wsAsP8LALL/DQC1/xAEuv8TBsD/DAPG/w0Hrf+enMf//////5uZvv8AAJX/EQxk/xIKgf8NAMH/DgC4/w8AyP8OBL3/EgxO/xUNP/8TDT7/Egw5/xIMNP8RDDD/EAsr/w8LJv8PCyL/Dwod/w4KGv8OChf/DQoU/w0KEv8NChD/DQoP/w0KDv8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg7/DQoQ/w0KEf8NChP/DQkV/xANG/8QB5T/DACy/w0Atf8PAcb/BgJ9/wYDMv8NCjz/Ege9/xIA3P8VAtv/GQni/xgSg/8UDET/GBFY/xAGsP8MALT/DQC2/w0DuP8WEHz/GxJj/x0UaP8dFm7/BwCl/4WAxf////v/Pzuc/wAAY/8XEXP/DgHI/w8Av/8QAMv/EATM/xAMV/8UDTv/Ew08/xIMN/8SDDL/EQwu/xALKP8PCyX/Dwsg/w4KHf8OChn/DgoW/w0KE/8NChH/DQoQ/w0KDv8NCg3/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoO/w0KD/8NChH/DQoT/w0KFv8PCxL/Dwh//wsAr/8NAK3/DwDG/wkDgP8AARP/Dgpv/xIB3P8TANP/FQPl/xoQsv8VD0v/FQ5I/xcQS/8TCqX/DAC8/w4Buf8NAsT/CgZ2/xcPSv8WDVH/GRJI/xsPrf8AAMn/dnLC/87O1P8MCmP/Ew1j/xEFyf8PAMb/EADM/xEC1v8PCmP/FA04/xIMPP8SDDb/Eg0x/xAMKv8QCyf/Dwsi/w8LHv8OChv/DgoY/w0KFf8NChL/DQoR/w0KD/8NCg7/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDv8NCg//DQoQ/w0KEf8NChX/DgoQ/w0ITf8IAYz/CwCo/w0AvP8MA57/CwVw/xIEvf8SANj/FADa/xgI2v8RDl7/BAJD/xMNTf8YEUH/FAuR/w0Aw/8OAL3/DgHL/wsHiP8TDUv/BgNF/wMDNf8UDYf/FwXn/wAAzf9hWcf/Z2SO/woFTP8WC7v/EADP/xAAy/8TAt7/CgZi/wIBL/8DAUf/AwFH/wQBUP8PCjr/EAsh/w8LIf8OCh3/DgoZ/w4KFv8NChT/DQoS/w0KEP8NCg//DQoO/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoO/w0KD/8NChH/DQoU/w0KDP8QC0r/CwST/wkDc/8LAKn/DgDI/xEA1P8TANP/FAHU/xUC2v8XBd//Fwys/woHZP8CAU//DQlC/xYOe/8PAMj/DgC//xAB0P8LBZn/Ew5N/xIJj/8NBJb/FAev/xUD4P8YB97/DADl/y4kqv8ZFEL/FAqo/xIA1/8RAM3/EwHc/xIHn/8OB4X/EAmS/xELk/8RC53/CwZp/w8LHf8PCyD/Dgob/w4KGP8NChX/DQoT/w0KEf8NCg//DQoO/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDv8NCg//DQoQ/w0KE/8NCg3/EAs0/w8BxP8OBKL/CQZn/wwCn/8QANL/EQDY/xIA3f8UAeH/FwTi/xkG7v8eDdr/FQ2U/wQDUf8TDWb/EALH/w8AxP8RANT/DQWu/xIOSf8bDrv/FADq/xYC3v8VBNv/Fgbd/xwK6f8SBtP/DAlJ/xkQjP8SAN3/EQDR/xIA1/8VAuP/GQbr/xwL7v8hD/L/JhX9/xgQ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/f8eF7z/CQYo/w0KBf8NCg//DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDv8MCQr/EQ8c/x4Q2f8dC/z/Hgz3/yAO+v8hEPr/IhL9/yQU/v8mF///KRr//yse//8vJP//JB5//w8LF/8PCyT/Dwsa/xEJef8YB+n/GQbz/xoJ8/8cDPf/Hw77/yER/f8kFf//Jxn//ykb//8rH///EQxx/xQQNP8hEvL/Hw/9/yIS/v8kFf//Jxn//ykb//8qHP//LB7//y4g//8vIf//Myf//yEbxP8MCRj/DQoL/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg7/DQoN/w8MD/8WD2r/Fg2E/xYNgf8YD4b/IhmV/yMamf8kGpz/JR2g/ycgov8qIqv/Ix11/w4KEv8OCh7/Dwsf/w8LIf8NCxP/FQ5i/yEWqf8gFqX/Ihiq/yMarf8lHLD/Jh2y/ygftP8pIbT/KyO7/yMemP8RDSP/JBub/yUcsf8lHa7/Jx6z/yggtP8pIbT/KSKz/ykis/8pIrP/KSGz/ykisP8rJL3/GRVi/wwJBP8NCg7/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DAkB/wwKAP8MCgD/DAoA/w0LA/8NCwX/DQsG/w0LB/8NCgn/DgoK/wwJDf8OChr/Dgoa/w4KG/8OChz/Dgoe/w8LFv8QDBL/EAwT/w8ME/8PDBP/DwwT/w8LEv8OCxH/DgsQ/w4KDv8OChH/DgoY/w4LDP8OCwr/DQsI/w0LB/8NCwb/DQoF/w0KBP8MCgP/DAoC/wwKAv8MCQH/CwkA/w0KCv8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KEP8NChH/DQoR/w0KEv8NChL/DQoT/w0KFP8NChX/DQoV/w0KFv8NChf/DQoW/w4KF/8OChj/DgoY/w4KGf8OChv/Dgkc/w4JHP8OChz/Dgoc/w4KHP8OChv/Dgob/w4KGv8OChn/DQoX/w0KFf8NChb/DQoV/w0KFP8NChP/DQoS/w0KEv8NChH/DQoR/w0KEP8NChD/DQoQ/w0KD/8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCg3/DQoN/w0KDf8NCg7/DQoO/w0KD/8NCg//DQoQ/w0KEf8NChL/DQoS/w0KE/8NChT/DQoV/w0KFf8NChb/DgoW/w4KFv8OChf/DgoX/w4KFv8OChb/DQoW/w0KFv8NChX/DQoU/w0KE/8NChL/DQoS/w0KEf8NChD/DQoQ/w0KD/8NCg7/DQoO/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoN/w0KDf8NCg7/DQoO/w0KD/8NCg//DQoQ/w0KEf8NChH/DQoS/w0KEv8NChL/DQoT/w0KE/8NChT/DQoU/w0KFP8NChT/DQoT/w0KE/8NChL/DQoS/w0KEv8NChH/DQoR/w0KEP8NCg//DQoP/w0KDv8NCg7/DQoN/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg7/DQoO/w0KD/8NCg//DQoQ/w0KEP8NChD/DQoR/w0KEf8NChH/DQoR/w0KEf8NChH/DQoR/w0KEf8NChH/DQoR/w0KEf8NChD/DQoP/w0KD/8NCg//DQoO/w0KDv8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg7/DQoO/w0KDv8NCg//DQoP/w0KD/8NCg//DQoQ/w0KEP8NChD/DQoQ/w0KEP8NChD/DQoP/w0KD/8NCg//DQoP/w0KD/8NCg7/DQoO/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoO/w0KDv8NCg7/DQoO/w0KDv8NCg//DQoP/w0KD/8NCg//DQoO/w0KDv8NCg7/DQoO/w0KDv8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCg3/DQoN/w0KDf8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/w0KDP8NCgz/DQoM/wAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA'
$BgUrl    = 'https://rgf21.com/assets/app/bg-0be7a4500b44.jpg'   # 4.5.1: was ~128 KB of embedded base64. Downloaded once, hash-checked, cached.
$BgSha256 = '0be7a4500b44688d154d15241aa01277ca1ac347d64e22736acf643a6aa716d7'

# Decode a base64 PNG/JPEG into a frozen BitmapImage.
function New-ImageFromB64([string]$B64) {
    if (-not $B64 -or $B64 -like '*___*') { return $null }
    $bytes = [Convert]::FromBase64String($B64)
    $ms = New-Object IO.MemoryStream (, $bytes)
    $bi = New-Object Windows.Media.Imaging.BitmapImage
    $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.StreamSource = $ms; $bi.EndInit(); $bi.Freeze()
    $bi
}

# A crisp logo for an Image shown at $Dip device-independent pixels. Decodes the PNG at the exact
# pixel size for the screen scale ($script:LogoScale, set from the window's DPI once it's shown),
# or uses the matching pre-scaled .ico frame when there is one.
$script:LogoScale = 2.0   # until the real DPI is known: 2x, so 100-200% screens all downscale cleanly
function New-LogoImage([double]$Dip) {
    $px = [int][Math]::Ceiling($Dip * $script:LogoScale)
    try {
        foreach ($f in @(Get-LogoFrames)) { if ($f.PixelWidth -eq $px) { return $f } }
    } catch { }
    if (-not $LogoB64 -or $LogoB64 -like '*___*') { return $null }
    $ms = New-Object IO.MemoryStream (, [Convert]::FromBase64String($LogoB64))
    $bi = New-Object Windows.Media.Imaging.BitmapImage
    $bi.BeginInit(); $bi.CacheOption = 'OnLoad'; $bi.StreamSource = $ms
    if ($px -lt 256) { $bi.DecodePixelWidth = $px }
    $bi.EndInit(); $bi.Freeze()
    $bi
}
# The frames of the embedded .ico, smallest first (cached).
function Get-LogoFrames {
    if ($script:LogoFrames) { return $script:LogoFrames }
    if (-not $LogoIcoB64) { return @() }
    $ms = New-Object IO.MemoryStream (, [Convert]::FromBase64String($LogoIcoB64))
    $dec = New-Object Windows.Media.Imaging.IconBitmapDecoder ($ms, [Windows.Media.Imaging.BitmapCreateOptions]::PreservePixelFormat, [Windows.Media.Imaging.BitmapCacheOption]::OnLoad)
    $script:LogoIconFrame = $dec.Frames[0]
    $script:LogoFrames = @($dec.Frames | Sort-Object PixelWidth)
    $script:LogoFrames
}
# Window and taskbar icon: a frame of the multi-size .ico, so Windows picks the 16/24/32/48/64 px
# frame it needs instead of shrinking one big bitmap.
function New-AppIcon {
    try { [void](Get-LogoFrames); if ($script:LogoIconFrame) { return $script:LogoIconFrame } } catch { }
    try { $img = New-LogoImage 32; if ($img) { return $img } } catch { }
    # Fallback (embedded logo missing): a simple crimson rounded tile.
    $Size = 64
    $dv = New-Object Windows.Media.DrawingVisual; $dc = $dv.RenderOpen()
    $bg = New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString('#E0192B'))
    $dc.DrawRoundedRectangle($bg, $null, (New-Object Windows.Rect 0, 0, $Size, $Size), ($Size / 6), ($Size / 6))
    $dc.Close()
    $bmp = New-Object Windows.Media.Imaging.RenderTargetBitmap $Size, $Size, 96, 96, ([Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($dv); $bmp.Freeze(); $bmp
}
# Puts the logo on every Image that shows it, decoded for the current screen scale.
function Set-LogoImages {
    foreach ($pair in @(@('TitleLogo', 38), @('HeroLogo', 96))) {
        try { $im = $window.FindName($pair[0]); if ($im) { $src = New-LogoImage $pair[1]; if ($src) { $im.Source = $src } } } catch { }
    }
}
# The activity log lives in AppData, so the app works from any folder on any PC.
$DataDir = Join-Path $env:LOCALAPPDATA 'cali tweaks'
if (-not (Test-Path $DataDir)) { New-Item -ItemType Directory -Path $DataDir -Force | Out-Null }
$logFile = Join-Path $DataDir 'activity.log'

# --- Background picture: downloaded once, pinned by SHA-256, cached (4.5.1) ------------------------
# It used to be ~131 KB of base64 inside this file, parsed and decoded on every start. Now this signed
# file only carries the picture's SHA-256 ($BgSha256, next to $BgUrl). The picture comes from rgf21.com
# once, must match that hash, and is kept in the data folder. Offline, a 404, a wrong hash or any
# error: the window keeps its plain background and the next start tries again. Nothing else changes.
# These functions are defined here (right after $DataDir) because the sign-in window uses the
# background before $undoCacheFile is created.
$script:BgImage = $null
$script:BgTargets = New-Object System.Collections.ArrayList
$script:BgLoadStarted = $false
$script:BgJob = $null
$script:BgWatch = $null

function Get-BgCachePath {
    $ext = [IO.Path]::GetExtension(([Uri]$BgUrl).AbsolutePath)
    Join-Path (Join-Path $DataDir 'cache') ('bg-' + $BgSha256.Substring(0, 12) + $ext)
}

function Test-BgFile([string]$Path) {
    if (-not (Test-Path -LiteralPath $Path)) { return $false }
    try { (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash -eq $BgSha256 } catch { $false }   # -eq ignores case
}

# Shows the picture on $Target as soon as it is ready (right away when it is cached).
#   Image element      : Set-AppBackground $img 'Source'
#   existing ImageBrush: Set-AppBackground $brush 'ImageSource'
#   Border/Grid/Window : Set-AppBackground $border 'Background'   (makes a UniformToFill ImageBrush)
#   $AlignmentX        : optional ImageBrush alignment, e.g. 'Right' on the sign-in window
function Set-AppBackground($Target, [string]$Property = 'Source', [double]$Opacity = 1.0, [string]$AlignmentX = '') {
    if (-not $Target -or -not $BgUrl -or -not $BgSha256) { return }
    $entry = @{ Target = $Target; Property = $Property; Opacity = $Opacity; AlignmentX = $AlignmentX }
    if ($script:BgImage) { Set-BgOn $entry; return }
    [void]$script:BgTargets.Add($entry)
    Start-BgLoad
    Start-BgWatch
}

function Set-BgOn($Entry) {
    try {
        if ($Entry.Property -eq 'Background') {
            $b = New-Object Windows.Media.ImageBrush $script:BgImage
            $b.Stretch = [Windows.Media.Stretch]::UniformToFill
            $b.Opacity = $Entry.Opacity
            if ($Entry.AlignmentX) { $b.AlignmentX = $Entry.AlignmentX }
            $b.Freeze()
            $Entry.Target.Background = $b
        } else {
            $Entry.Target.($Entry.Property) = $script:BgImage
        }
    } catch { }
}

function Complete-BgLoad([string]$Path) {
    $fs = $null
    try {
        $fs = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
        $bi = New-Object Windows.Media.Imaging.BitmapImage
        $bi.BeginInit()
        $bi.CacheOption = [Windows.Media.Imaging.BitmapCacheOption]::OnLoad   # read it now, don't keep the file locked
        $bi.StreamSource = $fs
        $bi.EndInit()
        $bi.Freeze()
        $script:BgImage = $bi
    } catch { return } finally { if ($fs) { try { $fs.Dispose() } catch { } } }
    foreach ($e in @($script:BgTargets)) { Set-BgOn $e }
    $script:BgTargets.Clear()
}

# Poll the download on the current UI dispatcher. Sign-in starts the download; the main window
# must watch again on its own dispatcher, or a closed sign-in window would never show the picture.
function Start-BgWatch {
    if ($script:BgImage -or -not $script:BgJob) { return }
    if ($script:BgWatch) { try { $script:BgWatch.Stop() } catch { }; $script:BgWatch = $null }
    $t = New-Object Windows.Threading.DispatcherTimer ([Windows.Threading.DispatcherPriority]::Background)
    $t.Interval = [TimeSpan]::FromMilliseconds(300)
    $t.Add_Tick({
        param($s)
        $j = $script:BgJob
        if ($j -and -not $j.Handle.IsCompleted) { return }
        $s.Stop()
        $script:BgWatch = $null
        if (-not $j) { return }
        $ok = $false
        try { $ok = [bool](@($j.PS.EndInvoke($j.Handle)) | Select-Object -Last 1) } catch { }
        try { $j.PS.Dispose() } catch { }
        $script:BgJob = $null
        if ($ok) { Complete-BgLoad $j.Path }
    })
    $script:BgWatch = $t
    $t.Start()
}

function Start-BgLoad {
    if ($script:BgLoadStarted) { return }
    $script:BgLoadStarted = $true
    $path = Get-BgCachePath
    if (Test-BgFile $path) { Complete-BgLoad $path; return }   # cached: a few ms, no network

    # First start (or a new picture): download on a background thread, check the hash, then show it.
    $ps = [powershell]::Create()
    [void]$ps.AddScript({
        param($Url, $Sha, $Path)
        $tmp = "$Path.part"
        try {
            $u = [Uri]$Url
            if ($u.Scheme -ne 'https' -or $u.Host -ne 'rgf21.com') { throw 'url' }
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            $dir = [IO.Path]::GetDirectoryName($Path)
            [void][IO.Directory]::CreateDirectory($dir)
            $req = [Net.HttpWebRequest]::Create($u)
            $req.Method = 'GET'
            $req.Timeout = 20000
            $req.ReadWriteTimeout = 20000
            $req.UserAgent = 'RGF21'
            $req.AllowAutoRedirect = $true
            $req.MaximumAutomaticRedirections = 3
            $resp = $req.GetResponse()
            try {
                if ($resp.ResponseUri.Scheme -ne 'https' -or $resp.ResponseUri.Host -ne 'rgf21.com') { throw 'redirect' }
                if ($resp.ContentLength -gt 8MB) { throw 'too big' }
                $in = $resp.GetResponseStream()
                $out = [IO.File]::Create($tmp)
                try {
                    $buf = New-Object byte[] 8192
                    $n = [int64]0
                    while (($r = $in.Read($buf, 0, $buf.Length)) -gt 0) {
                        $n += $r
                        if ($n -gt 8MB) { throw 'too big' }
                        $out.Write($buf, 0, $r)
                    }
                } finally { $out.Dispose(); if ($in) { $in.Dispose() } }
            } finally { $resp.Close() }
            if ((Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash -ne $Sha) { throw 'hash' }
            if (Test-Path -LiteralPath $Path) { Remove-Item -LiteralPath $Path -Force }
            Move-Item -LiteralPath $tmp -Destination $Path
            # Drop pictures from older versions.
            Get-ChildItem -LiteralPath $dir -Filter 'bg-*' | Where-Object { $_.FullName -ne $Path } | Remove-Item -Force -ErrorAction SilentlyContinue
            $true
        } catch {
            Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
            $false
        }
    }).AddArgument($BgUrl).AddArgument($BgSha256).AddArgument($path)
    $script:BgJob = @{ PS = $ps; Handle = $ps.BeginInvoke(); Path = $path }
}

# --- Automatic bug reports -------------------------------------------------------------------
# When something that should work fails (a crash, a tweak or install that fails, a download that fails
# its security check, the tweak packs not loading, the wallpaper), the app sends a short report to
# $BugReportUrl so it can be fixed: app version, Windows build, which part failed, the error and the
# last 40 lines of the activity log, with your Windows user name, PC name and user folders removed
# first (the server removes e-mails, IPs, tokens and ids again). Your Discord id is added only when you
# are signed in. It runs in the background with a 5 second timeout and never blocks or slows the app,
# sends at most $BugReportMax reports per session and each problem only once. Off in Settings
# ("Send automatic bug reports").
$BugReportUrl = 'https://bot.rgf21.com/api/bug-report'
$BugReportMax = 5
$SettingsFile = Join-Path $DataDir 'settings.json'
function Get-AppSetting([string]$Name, $Default) {
    try { $j = Get-Content -LiteralPath $SettingsFile -Raw -ErrorAction Stop | ConvertFrom-Json; if ($null -ne $j.$Name) { return $j.$Name } } catch { }
    $Default
}
function Set-AppSetting([string]$Name, $Value) {
    $h = [ordered]@{}
    try { $j = Get-Content -LiteralPath $SettingsFile -Raw -ErrorAction Stop | ConvertFrom-Json; foreach ($pr in $j.PSObject.Properties) { $h[$pr.Name] = $pr.Value } } catch { }
    $h[$Name] = $Value
    try { [IO.File]::WriteAllText($SettingsFile, ($h | ConvertTo-Json -Compress), [Text.Encoding]::ASCII) } catch { }
}
$script:BugReportsOn = $true
try { $script:BugReportsOn = [bool](Get-AppSetting 'BugReports' $true) } catch { }
$script:BugSent = @{}
$script:BugJobs = New-Object Collections.ArrayList
# Removes this PC's user name, PC name and user folders before anything leaves the PC.
function Protect-BugText([string]$Text) {
    if (-not $Text) { return '' }
    $t = $Text -replace '(?i)([a-z]:\\users\\)[^\\/:*?"<>|\r\n]+', '$1%USERNAME%'
    foreach ($v in @($env:USERNAME, $env:COMPUTERNAME, $env:USERDOMAIN) | Where-Object { $_ -and $_.Length -ge 3 }) {
        $t = $t -replace [regex]::Escape($v), '%USER%'
    }
    try { $dn = [string](Get-Variable DiscordName -Scope Script -ValueOnly -ErrorAction Stop); if ($dn.Length -ge 3) { $t = $t -replace [regex]::Escape($dn), '%NAME%' } } catch { }
    $t
}
$bugReportScript = {
    param([string]$Url, [string]$Json)
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $bytes = [Text.Encoding]::UTF8.GetBytes($Json)
        $rq = [Net.HttpWebRequest]::Create($Url)
        $rq.Method = 'POST'; $rq.ContentType = 'application/json'; $rq.Timeout = 5000; $rq.ReadWriteTimeout = 5000
        $rq.UserAgent = 'RGF21-bug-report'; $rq.ContentLength = $bytes.Length
        $st = $rq.GetRequestStream(); $st.Write($bytes, 0, $bytes.Length); $st.Close()
        $rq.GetResponse().Close()
    } catch { }
}
# Fire and forget: never throws, never waits.
function Send-BugReport([string]$Component, [string]$Action, [string]$Message, [string]$Stack = '') {
    try {
        if (-not $script:BugReportsOn -or -not $BugReportUrl -or -not $Message) { return }
        foreach ($j in @($script:BugJobs)) { if ($j.H.IsCompleted) { try { $j.PS.Dispose() } catch { }; $script:BugJobs.Remove($j) } }
        if ($script:BugSent.Count -ge $BugReportMax) { return }
        $first = ([string]$Stack -split "`n" | Where-Object { $_.Trim() } | Select-Object -First 1)
        $key = '{0}|{1}|{2}' -f $Component, ($Message -replace '\d+', '#'), $first
        if ($script:BugSent.ContainsKey($key)) { return }
        $script:BugSent[$key] = Get-Date
        $tail = ''
        try { $tail = (Get-Content -LiteralPath $logFile -Tail 40 -ErrorAction Stop) -join "`n" } catch { }
        $build = ''
        try { $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop; $build = ('{0}.{1} {2}' -f $cv.CurrentBuild, $cv.UBR, $cv.DisplayVersion).Trim() } catch { }
        $body = [ordered]@{
            appVersion = [string]$AppVersion; windowsBuild = $build; component = $Component
            action = (Protect-BugText $Action); errorMessage = (Protect-BugText $Message)
            stack = (Protect-BugText ([string]$Stack)); logTail = (Protect-BugText $tail)
        }
        if ($body.errorMessage.Length -gt 1000) { $body.errorMessage = $body.errorMessage.Substring(0, 1000) }
        if ($body.stack.Length -gt 4000) { $body.stack = $body.stack.Substring(0, 4000) }
        if ($body.logTail.Length -gt 6000) { $body.logTail = $body.logTail.Substring($body.logTail.Length - 6000) }
        try {
            $du = Get-Variable DiscordUser -Scope Script -ValueOnly -ErrorAction Stop
            if ($script:DiscordToken -and $du -and $du.id) { $body.discordId = [string]$du.id }
        } catch { }
        $json = $body | ConvertTo-Json -Compress
        $ps = [PowerShell]::Create()
        [void]$ps.AddScript($bugReportScript.ToString()).AddArgument($BugReportUrl).AddArgument($json)
        [void]$script:BugJobs.Add(@{ PS = $ps; H = $ps.BeginInvoke() })
    } catch { }
}
# "Name: error" lines from a job's failed list -> one report each (dedupe and the cap still apply).
function Send-FailedReports([string]$Component, $Failed) {
    foreach ($f in @($Failed)) {
        $f = [string]$f; $i = $f.IndexOf(': ')
        if ($i -gt 0) { Send-BugReport $Component $f.Substring(0, $i) $f.Substring($i + 2) } else { Send-BugReport $Component '' $f }
    }
}
$sensorDir = Join-Path $DataDir 'sensors'   # cached LibreHardwareMonitor DLLs for the live monitor
$wizardFlag = Join-Path $DataDir 'setup-guide-done.txt'   # set once the beginner guide is finished or skipped
# Gaming session: which background apps to pause while a game runs, and whether to do it automatically.
$sessionFile = Join-Path $DataDir 'game-session.json'
# Which processes are frozen RIGHT NOW (pid + identity). Written as they are suspended so a crash
# or force-close can't leave apps stuck - the next launch reads this and resumes them.
$sessionActiveFile = Join-Path $DataDir 'game-session-active.json'
$script:SessionApps = @()
$script:SessionAuto = $false
try { if (Test-Path -LiteralPath $sessionFile) { $cfg = Get-Content -LiteralPath $sessionFile -Raw | ConvertFrom-Json; $script:SessionApps = @($cfg.Apps); $script:SessionAuto = [bool]$cfg.Auto } } catch { }

# Responsiveness benchmark (#9): a before/after score saved between runs.
$benchFile = Join-Path $DataDir 'benchmark.json'
$script:BenchBefore = $null; $script:BenchAfter = $null
# In-game FPS capture (#9, PresentMon): before/after real-gameplay FPS, saved in the same file.
$script:FpsBefore = $null; $script:FpsAfter = $null
try { if (Test-Path -LiteralPath $benchFile) { $bj = Get-Content -LiteralPath $benchFile -Raw | ConvertFrom-Json; $script:BenchBefore = $bj.Before; $script:BenchAfter = $bj.After; $script:FpsBefore = $bj.FpsBefore; $script:FpsAfter = $bj.FpsAfter } } catch { }

# --- Brand colour --------------------------------------------------------------------------
# The accent is fixed to the logo's crimson (#E0192B family); there is no colour picker any more.
# The old accent.txt setting from earlier versions is simply removed.
try { Remove-Item -LiteralPath (Join-Path $DataDir 'accent.txt') -Force -ErrorAction SilentlyContinue } catch { }
$AppIcon = $null
try { $AppIcon = New-AppIcon } catch { }

# --- Language ------------------------------------------------------------------------------
# The interface is English only. T() and Set-Translated are kept as no-ops (they short-circuit
# on $Lang -eq 'en'), so the many T '...' calls throughout still work and cost nothing.
$Lang = 'en'
$TranslationData = @{}

$Tr = @{}; $TrPatterns = @(); $TrCache = New-Object Collections.Hashtable ([StringComparer]::Ordinal)   # exact case: "Cali" is not "cali"
if ($Lang -ne 'en' -and $TranslationData[$Lang]) {
    try {
        foreach ($p in ($TranslationData[$Lang] | ConvertFrom-Json).PSObject.Properties) {
            $Tr[$p.Name] = $p.Value
            if ($p.Name -match '\{\d\}') {   # a phrase with numbers or names in it
                $rx = '^' + ([regex]::Escape($p.Name) -replace '\\\{(\d)\}', '(?<g$1>.+?)') + '$'
                $TrPatterns += @{ Rx = [regex]::new($rx, 'IgnoreCase'); Out = $p.Value; Len = $p.Name.Length }
            }
        }
        $TrPatterns = @($TrPatterns | Sort-Object { $_.Len } -Descending)
    } catch { $Lang = 'en' }
}

# The text in the chosen language, or the English text when there is no translation.
function T([string]$Text) {
    if ($Lang -eq 'en' -or -not $Text) { return $Text }
    if ($TrCache.ContainsKey($Text)) { return $TrCache[$Text] }
    $out = $Text
    $core = $Text.Trim()
    if ($core) {
        $hit = $Tr[$core]
        if ($null -eq $hit) {
            foreach ($p in $TrPatterns) {
                $m = $p.Rx.Match($core)
                if (-not $m.Success) { continue }
                $hit = $p.Out
                for ($i = 0; $i -lt 10; $i++) { $g = $m.Groups["g$i"]; if ($g.Success) { $hit = $hit.Replace("{$i}", (T $g.Value)) } }
                break
            }
        }
        if ($null -ne $hit) {
            if ($core -ceq $core.ToUpper() -and $core -cne $core.ToLower()) { $hit = $hit.ToUpper() }   # section titles in capitals
            $out = $Text.Substring(0, $Text.Length - $Text.TrimStart().Length) + $hit + $Text.Substring($Text.TrimEnd().Length)
        }
    }
    $TrCache[$Text] = $out
    $out
}

# Translates every text, button and tooltip under a piece of the window.
function Set-Translated($Node) {
    if ($Lang -eq 'en' -or $null -eq $Node) { return }
    if ($Node -is [Windows.Controls.TextBlock]) {
        if ($Node.Inlines.Count -gt 1) { foreach ($r in @($Node.Inlines)) { if ($r -is [Windows.Documents.Run]) { $r.Text = T $r.Text } } }
        else { $x = $Node.Text; $y = T $x; if ($y -cne $x) { $Node.Text = $y } }
    } elseif ($Node -is [Windows.Controls.ContentControl] -and $Node.Content -is [string]) { $Node.Content = T $Node.Content }
    if ($Node -is [Windows.FrameworkElement] -and $Node.ToolTip -is [string]) { $Node.ToolTip = T $Node.ToolTip }
    foreach ($c in [Windows.LogicalTreeHelper]::GetChildren($Node)) { if ($c -is [Windows.DependencyObject]) { Set-Translated $c } }
}

# --- Discord sign-in -----------------------------------------------------------------------
# Nobody gets past this point without connecting Discord. Sign-in is Discord's own OAuth2
# page in the browser; a tiny listener on 127.0.0.1 catches the answer. The session is kept,
# encrypted for this Windows user, so you only sign in again when Discord's token runs out.
Add-Type -AssemblyName System.Security
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
$discordSessionFile = Join-Path $DataDir 'discord-session.dat'

# --- Premium licensing (offline, signed, HARDWARE-LOCKED keys - no server) -------------------
$licenseStore = Join-Path $DataDir 'license.dat'   # the activated key, encrypted to this Windows user

# A stable per-PC fingerprint, shown to the buyer so a key can be locked to their machine. Based on
# the hardware UUID + the Windows MachineGuid, hashed to a short code like A1B2-C3D4-E5F6. It stays
# the same across reboots and updates; it changes on a new PC or a clean Windows install (= new key).
function Get-MachineId {
    if ($script:MachineIdCache) { return $script:MachineIdCache }
    $parts = @()
    try { $parts += [string](Get-CimInstance Win32_ComputerSystemProduct -ErrorAction SilentlyContinue).UUID } catch { }
    try { $parts += [string](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name MachineGuid -ErrorAction SilentlyContinue).MachineGuid } catch { }
    $raw = (($parts | Where-Object { $_ -and $_ -notmatch '^0{8}-0{4}' }) -join '|')
    if (-not $raw) { $raw = "$env:COMPUTERNAME|$env:PROCESSOR_IDENTIFIER" }
    try {
        $sha = [Security.Cryptography.SHA256]::Create()
        $hex = (([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($raw))) -replace '-', '').Substring(0, 12)).ToUpper()
        $script:MachineIdCache = '{0}-{1}-{2}' -f $hex.Substring(0, 4), $hex.Substring(4, 4), $hex.Substring(8, 4)
    } catch { $script:MachineIdCache = 'UNKNOWN' }
    $script:MachineIdCache
}

# Verify a key and return @{ Valid; Name; Tier; Expires; Machine; Reason }.
# Reason: ok | empty | format | signature | expired | machine (locked to a different PC).
function Test-License([string]$Token) {
    $out = @{ Valid = $false; Name = ''; Tier = ''; Expires = ''; Machine = ''; Reason = 'empty' }
    if (-not $Token) { return $out }
    $parts = $Token.Trim().Split('.')
    if ($parts.Count -ne 3 -or $parts[0] -ne 'CALI1') { $out.Reason = 'format'; return $out }
    try {
        $payloadBytes = [Convert]::FromBase64String($parts[1])
        $sig = [Convert]::FromBase64String($parts[2])
        $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
        $rsa.FromXmlString($LicensePublicKey)
        if (-not $rsa.VerifyData($payloadBytes, 'SHA256', $sig)) { $out.Reason = 'signature'; return $out }
        $info = [Text.Encoding]::UTF8.GetString($payloadBytes) | ConvertFrom-Json
        $out.Name = [string]$info.n; $out.Tier = [string]$info.t; $out.Expires = [string]$info.e
        $out.Machine = [string]$info.m
        if ($info.e -and $info.e -ne 'never') {
            $exp = [datetime]::MinValue
            if ([datetime]::TryParse([string]$info.e, [ref]$exp) -and (Get-Date).Date -gt $exp.Date) { $out.Reason = 'expired'; return $out }
        }
        # Hardware lock: a key with a machine id only works on that exact PC; keys without one are refused.
        if ($LicenseRequireMachine -and -not "$($info.m)".Trim()) { $out.Reason = 'unbound'; return $out }
        if ($info.m -and "$($info.m)".Trim() -and "$($info.m)".Trim().ToUpper() -ne (Get-MachineId)) { $out.Reason = 'machine'; return $out }
        $out.Valid = $true; $out.Reason = 'ok'
    } catch { $out.Reason = 'format' }
    $out
}

# Store the activated key encrypted to this Windows account (so it doesn't copy to another PC/user).
function Save-License([string]$Token) {
    try {
        if ($Token) { [IO.File]::WriteAllBytes($licenseStore, [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($Token), $null, 'CurrentUser')) }
        else { Remove-Item -LiteralPath $licenseStore -Force -ErrorAction SilentlyContinue }
    } catch { }
}
function Read-StoredLicenseToken {
    try { if (Test-Path -LiteralPath $licenseStore) { return [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($licenseStore), $null, 'CurrentUser')) } } catch { }
    $null
}
# A plain-text license.lic dropped next to the exe or in the data folder activates on launch.
function Import-LicenseDrop {
    $dirs = @()
    try { if ($SelfPath) { $dirs += [IO.Path]::GetDirectoryName($SelfPath) } } catch { }
    try { if ($PSCommandPath) { $dirs += [IO.Path]::GetDirectoryName($PSCommandPath) } } catch { }
    $dirs += $DataDir
    foreach ($d in $dirs) {
        if (-not $d) { continue }
        $f = Join-Path $d 'license.lic'
        if (Test-Path -LiteralPath $f) {
            try { $tok = (Get-Content -LiteralPath $f -Raw).Trim(); if ((Test-License $tok).Valid) { Save-License $tok; return $tok } } catch { }
        }
    }
    $null
}
function Get-PremiumState {
    $tok = Read-StoredLicenseToken
    $chk = Test-License $tok
    if (-not $chk.Valid) { $drop = Import-LicenseDrop; if ($drop) { $tok = $drop; $chk = Test-License $tok } }
    @{ Premium = [bool]$chk.Valid; License = $chk; Token = $tok }
}
# Activate a pasted/loaded key (returns the Test-License result); clear removes it.
function Activate-License([string]$Token) {
    $chk = Test-License $Token
    if ($chk.Valid) { Save-License ($Token.Trim()); $script:License = $chk; Set-IsPremium }
    $chk
}
function Remove-License { Save-License ''; $script:License = @{ Valid = $false }; Set-IsPremium }

# Premium is unlocked by EITHER the connected Discord account holding the Premium role, OR a valid
# signed license key. Recompute $script:IsPremium from both whenever either changes.
$script:DiscordPremium = $false   # set during the Discord sign-in / restore
$script:DiscordToken = $null
$script:HwidMismatch = $false     # the bot said Premium is linked to another PC
$script:PremiumExpiresAt = 0      # Unix ms from the bot (0 = unknown)
$script:HwidMismatchText = 'Premium is linked to another PC. Run /resetpc in the Discord server to move it here, then press Re-check on the Premium page. You can move it once every 30 days.'
function Set-IsPremium {
    # 4.1: Premium = the bot confirmed it AND the Premium pack is loaded in memory (license keys no longer unlock).
    $script:IsPremium = [bool]$script:DiscordPremium -and [bool]$script:PackLoaded
}

$script:Premium = Get-PremiumState
$script:License = $script:Premium.License
Set-IsPremium

# --- Hardware id (for the Premium hardware lock) ------------------------------------------------
# SHA-256 of a fixed app salt + the Windows MachineGuid + the motherboard serial + the system drive's
# volume serial, as 64 lowercase hex chars. Only this hash leaves the PC. It survives reboots and
# updates; it changes on another PC, a new motherboard, a Windows reinstall or a reformatted C: drive.
function Get-Hwid {
    if ($script:HwidCache) { return $script:HwidCache }
    $guid = ''; $board = ''; $vol = ''
    try { $guid = [string](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Cryptography' -Name MachineGuid -ErrorAction Stop).MachineGuid } catch { }
    $hp = Get-HwProbe   # 4.4.3: read on a background thread at start; same queries, asked again here if that failed
    if ($hp.BoardOk) { $board = [string]$hp.Board }
    else { try { $board = [string](@(Get-CimInstance Win32_BaseBoard -ErrorAction Stop) | Select-Object -First 1).SerialNumber } catch { } }
    if ($hp.VolOk) { $vol = [string]$hp.Vol }
    else { try { $vol = [string](Get-CimInstance Win32_LogicalDisk -Filter "DeviceID='$($env:SystemDrive)'" -ErrorAction Stop).VolumeSerialNumber } catch { } }
    if (-not $guid -and -not $board -and -not $vol) { $guid = "$env:COMPUTERNAME|$env:PROCESSOR_IDENTIFIER" }
    $raw = '{0}|{1}|{2}|{3}' -f $HwidSalt, $guid.Trim().ToLower(), $board.Trim().ToLower(), $vol.Trim().ToLower()
    $sha = [Security.Cryptography.SHA256]::Create()
    try { $script:HwidCache = (([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($raw)))) -replace '-', '').ToLower() } finally { $sha.Clear() }
    $script:HwidCache
}

# Checks a Premium token from the bot: CALIP1.<base64 JSON>.<base64 RSA-SHA256 signature>.
# Valid only if the signature matches our public key, it is for THIS PC and THIS Discord account,
# and it hasn't expired. -Grace also requires it to be issued in the last $PremiumGraceHours hours.
# Returns the claims (d, h, iat, exp, pe) or $null.
function Test-PremiumToken([string]$Token, [string]$DiscordId, [switch]$Grace) {
    if (-not $Token -or -not $PremiumTokenPublicKey) { return $null }
    $parts = $Token.Split('.')
    if ($parts.Count -ne 3 -or $parts[0] -ne 'CALIP1') { return $null }
    try {
        $body = [Convert]::FromBase64String($parts[1]); $sig = [Convert]::FromBase64String($parts[2])
        $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
        try {
            $rsa.FromXmlString($PremiumTokenPublicKey)
            if (-not $rsa.VerifyData($body, 'SHA256', $sig)) { return $null }
        } finally { $rsa.Clear() }
        $c = [Text.Encoding]::UTF8.GetString($body) | ConvertFrom-Json
        $nowS = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        if ([string]$c.h -ne (Get-Hwid)) { return $null }
        if ($DiscordId -and [string]$c.d -ne $DiscordId) { return $null }
        if ([long]$c.exp -le $nowS) { return $null }
        if ($Grace) {
            $age = $nowS - [long]$c.iat
            if ($age -lt -300 -or $age -ge ($PremiumGraceHours * 3600)) { return $null }
        }
        return $c
    } catch { return $null }
}

function Read-DiscordSession {
    try {
        if (-not (Test-Path -LiteralPath $discordSessionFile)) { return $null }
        $bytes = [Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($discordSessionFile), $null, 'CurrentUser')
        $s = [Text.Encoding]::UTF8.GetString($bytes) | ConvertFrom-Json
        if ([datetime]::Parse($s.Expires, $null, 'RoundtripKind') -le (Get-Date).AddMinutes(5)) { return $null }
        $s
    } catch { $null }
}

# PremiumToken = the last signed token from the bot (hardware-locked to this PC). Offline, it keeps
# Premium on for $PremiumGraceHours after it was issued. Scope = the OAuth scopes the token was granted.
function Save-DiscordSession([string]$Token, [int]$ExpiresIn, $User, [bool]$Premium = $false, [string]$PremiumToken = '', [string]$Scope = '') {
    $json = @{ Token = $Token; Expires = (Get-Date).AddSeconds($ExpiresIn).ToString('o'); Id = $User.id; Name = Get-DiscordName $User
               Username = $User.username; Avatar = $User.avatar; Premium = $Premium; Scope = $Scope
               PremiumToken = $(if ($PremiumToken) { $PremiumToken } else { $null }) } | ConvertTo-Json -Compress
    $bytes = [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($json), $null, 'CurrentUser')
    [IO.File]::WriteAllBytes($discordSessionFile, $bytes)
}

# Seconds left on a saved token.
function Get-SessionSecondsLeft($s) { [int]([datetime]::Parse($s.Expires, $null, 'RoundtripKind') - (Get-Date)).TotalSeconds }

# Offline grace: a cached "Premium" only counts with a valid signed token for this PC and account,
# issued in the last $PremiumGraceHours.
function Test-PremiumGrace($s) {
    if (-not $s -or -not $s.Premium -or -not ($s.PSObject.Properties.Name -contains 'PremiumToken') -or -not $s.PremiumToken) { return $false }
    [bool](Test-PremiumToken ([string]$s.PremiumToken) ([string]$s.Id) -Grace)
}

# Does a saved session's token carry the scope the Premium check needs? (identify: the bot reads
# who you are with it). Older sessions without a recorded scope are asked to sign in again.
function Test-SessionScope($s) {
    if (-not $PremiumApiUrl) { return $true }
    $s -and ($s.PSObject.Properties.Name -contains 'Scope') -and ([string]$s.Scope -split '[ +]' -contains 'identify')
}

function Get-DiscordUser([string]$Token) {
    Invoke-RestMethod -Uri 'https://discord.com/api/v10/users/@me' -Headers @{ Authorization = "Bearer $Token" } -TimeoutSec 10 -UseBasicParsing
}

# --- Premium check (background, server-side, hardware-locked) -----------------------------------
# Runs on its own runspace so the window never freezes; a DispatcherTimer only polls IsCompleted.
# Asks the bot: POST $PremiumApiUrl { accessToken, hwid }. The bot reads who you are from Discord with
# your token, looks up your paid time in its own database and checks the PC lock. Answers:
#   ok       200 - Premium yes/no (+ a signed token when yes)
#   mismatch 403 hwid_mismatch - Premium is linked to another PC (/resetpc in Discord moves it)
#   revoked  401 - the Discord token is dead: sign in again
#   unknown  offline, 429, 5xx - falls back to the offline grace
$script:PremiumCheckScript = {
    param($Token, $ApiUrl, $Hwid)
    try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
    $out = @{ State = 'unknown'; User = $null; Premium = $false; Token = $null; ExpiresAt = 0 }
    $body = @{ accessToken = $Token; hwid = $Hwid } | ConvertTo-Json -Compress
    try {
        $r = Invoke-RestMethod -Uri $ApiUrl -Method Post -Body $body -ContentType 'application/json' -TimeoutSec 15 -UseBasicParsing
        $out.State = 'ok'
        $out.Premium = [bool]$r.premium
        $out.Token = [string]$r.token
        $out.ExpiresAt = [long]$r.expiresAt
        $out.User = $r.user
    } catch {
        $resp = $_.Exception.Response
        $code = 0; if ($resp) { try { $code = [int]$resp.StatusCode } catch { } }
        $err = ''; try { $err = [string](($_.ErrorDetails.Message | ConvertFrom-Json).error) } catch { }
        if ($code -eq 403 -or $err -eq 'hwid_mismatch') { $out.State = 'mismatch' }
        elseif ($code -eq 401) { $out.State = 'revoked' }
    }
    $out
}

# -Early (4.4.3): starts the request while the app is still loading; its answer is used once the window
# is up (the next Start-PremiumCheck, from the window's Loaded event, starts polling for it).
function Start-PremiumCheck([scriptblock]$Then = $null, [switch]$Early) {
    if (-not $PremiumApiUrl -or -not $script:DiscordToken) { return }
    if ($script:PremCheck) { if ($Then) { $script:PremCheck.Then = $Then } }   # one at a time
    else {
        $ps = [powershell]::Create()
        [void]$ps.AddScript($script:PremiumCheckScript.ToString()).AddArgument($script:DiscordToken).AddArgument($PremiumApiUrl).AddArgument((Get-Hwid))
        $script:PremCheck = @{ PS = $ps; Handle = $ps.BeginInvoke(); Then = $Then }
    }
    if ($Early) { return }
    if (-not $script:PremPoll) {
        $script:PremPoll = New-Object Windows.Threading.DispatcherTimer
        $script:PremPoll.Interval = [TimeSpan]::FromMilliseconds(100)
        $script:PremPoll.Add_Tick({ Complete-PremiumCheck })
    }
    if (-not $script:PremPoll.IsEnabled) { $script:PremPoll.Start() }
}

function Complete-PremiumCheck {
    $c = $script:PremCheck
    if (-not $c -or -not $c.Handle.IsCompleted) { return }
    $script:PremPoll.Stop(); $script:PremCheck = $null
    $res = $null
    try { $res = $c.PS.EndInvoke($c.Handle) | Select-Object -First 1 } catch { } finally { $c.PS.Dispose() }
    $before = $script:IsPremium
    Set-PremiumResult $res
    if ($res -and $res.State -eq 'ok' -and $script:DiscordPremium -and -not $script:PackLoaded) { Start-PackFetch }
    if (-not $script:PackFetch) { Start-InitialDetect }   # no Premium pack coming: the first PC check needn't wait
    Update-PremiumUi
    # Premium just turned on/off: redraw the page so locked pages open (or lock) right away.
    if ($before -ne $script:IsPremium -and $script:CardQueue -and $script:Page -and -not $script:SearchActive) { Show-Page $script:Page }
    if ($c.Then) { & $c.Then $res }
}

function Set-PremiumResult($res) {
    $s = Read-DiscordSession
    $sid = if ($s) { [string]$s.Id } else { '' }
    if ($res -and $res.State -eq 'ok') {
        $script:HwidMismatch = $false
        $tok = ''
        if ($res.Premium) {
            # Only a token the bot signed for THIS PC and THIS account turns Premium on.
            if (Test-PremiumToken ([string]$res.Token) $sid) { $tok = [string]$res.Token }
            else { try { Write-Log 'Premium answer had no valid signed token for this PC - ignored.' } catch { } }
        }
        $script:DiscordPremium = [bool]$tok
        $script:PremiumExpiresAt = [long]$res.ExpiresAt
        if ($s) {
            $u = if ($res.User -and [string]$res.User.id -eq $sid) { $res.User } else { [pscustomobject]@{ id = $s.Id; username = $s.Username; global_name = $s.Name; avatar = $s.Avatar } }
            try { Save-DiscordSession $s.Token (Get-SessionSecondsLeft $s) $u $script:DiscordPremium $tok ([string]$s.Scope) } catch { }
        }
    } elseif ($res -and $res.State -eq 'mismatch') {
        # Premium is linked to another PC: lock here and drop the cached token so offline grace can't keep it.
        $wasMismatch = [bool]$script:HwidMismatch
        $script:DiscordPremium = $false
        $script:HwidMismatch = $true
        if ($s) {
            $u = [pscustomobject]@{ id = $s.Id; username = $s.Username; global_name = $s.Name; avatar = $s.Avatar }
            try { Save-DiscordSession $s.Token (Get-SessionSecondsLeft $s) $u $false '' ([string]$s.Scope) } catch { }
        }
        if (-not $wasMismatch) { Show-Dialog 'Premium is linked to another PC' $script:HwidMismatchText }
    } elseif ($res -and $res.State -eq 'revoked') {
        # Token revoked/expired: forget it, lock Premium, ask to sign in again.
        $script:DiscordPremium = $false
        $script:DiscordToken = $null
        Remove-Item -LiteralPath $discordSessionFile -Force -ErrorAction SilentlyContinue
        Show-Dialog 'Connect Discord again' 'Your Discord sign-in has run out or was removed. Restart RGF21 and connect Discord again to keep using Premium.' 'Restart now' 'Later' { Restart-CaliTweaks }
    } else {
        $script:DiscordPremium = Test-PremiumGrace $s    # offline: status only (Premium tweaks need the server)
    }
    if ($res -and $res.State -eq 'ok' -and $script:DiscordPremium) { $script:PremiumConfirmedAt = Get-Date; $script:PremiumToken = $tok }
    if (-not $script:DiscordPremium -and $script:Pack) { Remove-PremiumPack 'Premium is not active on this PC' }
    Set-IsPremium
}

# Starts a fresh copy of the app (it shows the Discord sign-in when there's no session) and closes this one.
function Restart-CaliTweaks {
    try { if ($SelfPath -and (Test-Path -LiteralPath $SelfPath)) { Start-Process -FilePath $SelfPath } } catch { }
    $window.Close()
}

# Premium-only actions the engine runs (Start-Work 'action'). Undo/restore actions stay free so a
# lapsed subscriber can always roll back what Premium changed.
$PremiumActions = 'clean-temp', 'flush-dns', 'restart-explorer', 'discord-clean', 'nv-shader-cache', 'nv-leftovers', 'fn-competitive'
function Test-IsPremiumActionId([string]$Id) {
    ($PremiumActions -contains $Id) -or ($Id -like 'gp-apply:*') -or ($Id -like 'gpuclean-full|*') -or ($Id -like 'gpuclean-remove|*') -or ($Id -like 'uninstall|*') -or ($Id -like 'uninstall-multi|*') -or ($Id -eq 'uninstall-rec') -or ($Id -like 'mem-auto-on|*')
}
function Test-PremiumAction([string]$Id) {
    if (Test-PremiumFresh) { return $false }
    Test-IsPremiumActionId $Id
}
# --- Premium pack: fetch, load, unload (4.1) ------------------------------------------------------
# The Premium tweaks, actions and pages live on the server, not in this file. After the bot confirms
# Premium for this PC (Start-PremiumCheck), the app asks POST $PremiumPackUrl with the signed token
# and this PC's hashed id. The server checks its database again, then encrypts the pack to an RSA key
# this app made for that one request and only holds in memory (AES-256 + HMAC-SHA256 inside). The
# pack is kept in memory only - never written to disk - and is dropped when Premium ends, the PC
# doesn't match, or the token is revoked. Offline, Premium status still shows, but Premium tweaks
# can't be loaded or applied: applying one re-confirms with the server when the last check is older
# than $PremiumReconfirmMinutes minutes.
$script:Pack = $null              # @{ Engine; TweaksJson; Functions; Exp; Id; Version } of the loaded pack
$script:PackLoaded = $false
$script:PackTweaks = $null
$script:PackState = ''            # '' | loading | ready | offline | denied | error
$script:PremiumIds = @()          # ids of the Premium switches the pack added to $Tweaks
$script:PremiumConfirmedAt = $null  # last time the server said yes (verify or pack)
$script:PremiumToken = ''         # the last signed token from the bot (memory copy)

# Runs on its own runspace: POST { hwid, pub, ...fields } with an optional Bearer token, then checks
# and decrypts the sealed answer. Returns @{ State = ok|denied|limited|offline|error; Plain; Error }.
$script:SecureFetchScript = {
    param($Url, $Auth, $Fields, $Hwid)
    $out = @{ State = 'error'; Plain = $null; Error = ''; Code = 0 }
    $rsa = $null
    try {
        try { [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12 } catch { }
        try { $rsa = New-Object System.Security.Cryptography.RSACng 2048 } catch { $rsa = $null }
        if (-not $rsa) { $rsa = [Security.Cryptography.RSA]::Create(); try { $rsa.KeySize = 2048 } catch { } }
        $pp = $rsa.ExportParameters($false)
        $body = @{ hwid = $Hwid; pub = @{ n = [Convert]::ToBase64String($pp.Modulus); e = [Convert]::ToBase64String($pp.Exponent) } }
        if ($Fields) { foreach ($k in @($Fields.Keys)) { $body[$k] = $Fields[$k] } }
        $headers = @{}
        if ($Auth) { $headers['Authorization'] = "Bearer $Auth" }
        $r = Invoke-RestMethod -Uri $Url -Method Post -Headers $headers -Body ($body | ConvertTo-Json -Compress) -ContentType 'application/json' -TimeoutSec 30 -UseBasicParsing
        if ([int]$r.v -ne 1 -or -not $r.ek -or -not $r.ct) { throw 'Unexpected answer from the server.' }
        $keys = [byte[]]$rsa.Decrypt([Convert]::FromBase64String([string]$r.ek), [Security.Cryptography.RSAEncryptionPadding]::OaepSHA1)
        if ($keys.Length -ne 64) { throw 'Bad key from the server.' }
        $encKey = [byte[]]$keys[0..31]; $macKey = [byte[]]$keys[32..63]
        $iv = [Convert]::FromBase64String([string]$r.iv); $ct = [Convert]::FromBase64String([string]$r.ct)
        $aad = [Text.Encoding]::UTF8.GetBytes('CALIPACK1|' + [string]$r.nonce + '|' + $Hwid)
        $hm = New-Object System.Security.Cryptography.HMACSHA256 (, $macKey)
        $ms = New-Object System.IO.MemoryStream
        $ms.Write($aad, 0, $aad.Length); $ms.Write($iv, 0, $iv.Length); $ms.Write($ct, 0, $ct.Length)
        $calc = $hm.ComputeHash($ms.ToArray()); $hm.Dispose()
        $given = [Convert]::FromBase64String([string]$r.mac)
        $diff = $calc.Length -bxor $given.Length
        for ($i = 0; $i -lt [Math]::Min($calc.Length, $given.Length); $i++) { $diff = $diff -bor ($calc[$i] -bxor $given[$i]) }
        if ($diff -ne 0) { throw 'The answer from the server was changed on the way.' }
        $aes = [Security.Cryptography.Aes]::Create()
        $aes.Mode = 'CBC'; $aes.Padding = 'PKCS7'; $aes.Key = $encKey; $aes.IV = $iv
        $dec = $aes.CreateDecryptor()
        $gz = $dec.TransformFinalBlock($ct, 0, $ct.Length)
        $dec.Dispose(); $aes.Dispose()
        $zs = New-Object System.IO.Compression.GZipStream ((New-Object System.IO.MemoryStream (, $gz)), [IO.Compression.CompressionMode]::Decompress)
        $sr = New-Object System.IO.StreamReader ($zs, [Text.Encoding]::UTF8)
        $out.Plain = $sr.ReadToEnd(); $sr.Dispose()
        [Array]::Clear($keys, 0, $keys.Length); [Array]::Clear($encKey, 0, 32); [Array]::Clear($macKey, 0, 32)
        $out.State = 'ok'
    } catch {
        $resp = $_.Exception.Response
        if ($resp) { try { $out.Code = [int]$resp.StatusCode } catch { } }
        try { $out.Error = [string](($_.ErrorDetails.Message | ConvertFrom-Json).error) } catch { }
        if (-not $out.Error) { $out.Error = $_.Exception.Message }
        $out.State = $(if ($out.Code -eq 401 -or $out.Code -eq 403) { 'denied' } elseif ($out.Code -eq 429) { 'limited' } elseif ($out.Code -eq 0 -or $out.Code -ge 500) { 'offline' } else { 'error' })
    } finally { if ($rsa) { try { $rsa.Dispose() } catch { } } }
    $out
}

# Polls a background fetch from the UI thread; runs $Done with its result on completion.
# 4.4.3: optional $Runspace (one opened ahead of time) and a 50 ms poll instead of 250 ms.
function Start-SecureFetch([string]$Url, [string]$Auth, [hashtable]$Fields, [scriptblock]$Done, $Runspace = $null) {
    $ps = [powershell]::Create()
    if ($Runspace) { $ps.Runspace = $Runspace }
    [void]$ps.AddScript($script:SecureFetchScript.ToString()).AddArgument($Url).AddArgument($Auth).AddArgument($Fields).AddArgument((Get-Hwid))
    $job = @{ PS = $ps; RS = $Runspace; Handle = $ps.BeginInvoke(); Done = $Done; Finished = $false }
    $t = New-Object Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(50)
    $job.Timer = $t
    $t.Tag = $job
    $t.Add_Tick({
        param($s)
        if ($s.Tag.Handle.IsCompleted) { Complete-SecureFetch $s.Tag }
    })
    $t.Start()
    $job
}
# Hands a finished fetch to its Done block (once). Also called directly when the answer is already there.
function Complete-SecureFetch($j) {
    if ($j.Finished) { return }
    $j.Finished = $true
    $j.Timer.Stop()
    $res = $null
    try { $res = $j.PS.EndInvoke($j.Handle) | Select-Object -First 1 } catch { $res = @{ State = 'error'; Error = $_.Exception.Message } }
    finally { $j.PS.Dispose(); if ($j.RS) { try { $j.RS.Dispose() } catch { } } }
    if (-not $res) { $res = @{ State = 'error'; Error = 'No answer.' } }
    & $j.Done $res
}

# 4.4.2: a retired tweak (Section 'Retired') stays in the packs only so people who applied it can undo it.
# It is shown only while it is still on here; once off it disappears. Older apps hide it through Cpu = 'Retired'.
function Test-RetiredHidden($t) { $t.Section -eq 'Retired' -and -not $script:State[$t.Id] }

# The Premium switches this PC can use (same filter as the free ones).
function Select-PcTweaks($List) {
    @($List | Where-Object { $_ -and ($_.Cat -ne 'NVIDIA' -or $HasNvidia) -and ($_.Cat -ne 'AMD' -or $HasAmd) -and (-not $_.Cpu -or $_.Cpu -eq $CpuVendor -or $_.Section -eq 'Retired') -and ($_.Cat -ne 'Fortnite' -or $HasFortnite) })
}

function Test-PremiumFresh {
    $script:IsPremium -and $script:PremiumConfirmedAt -and ((Get-Date) - $script:PremiumConfirmedAt).TotalMinutes -lt $PremiumReconfirmMinutes
}

function Start-PackFetch {
    if (-not $PremiumPackUrl -or $script:PackFetch -or -not $script:DiscordPremium -or -not $script:PremiumToken) { return }
    $script:PackState = 'loading'; $script:PackTriedAt = Get-Date
    $script:PackFetch = Start-SecureFetch $PremiumPackUrl $script:PremiumToken @{ app = $AppVersion } { param($r) Complete-PackFetch $r }
}

function Complete-PackFetch($r) {
    $script:PackFetch = $null
    if ($r.State -eq 'ok') {
        try { Import-PremiumPack ([string]$r.Plain) }
        catch { $script:PackState = 'error'; Write-UiLog "Premium couldn't be loaded: $($_.Exception.Message)"; Send-BugReport 'Premium pack' 'load' $_.Exception.Message $_.ScriptStackTrace }
    } elseif ($r.State -eq 'denied') {
        $script:PackState = 'denied'
        Write-UiLog 'The server did not confirm Premium for this PC.'
        if ($script:PackLoaded) { Remove-PremiumPack 'the server did not confirm Premium' }
        Start-PremiumCheck
    } else {
        $script:PackState = $(if ($r.State -eq 'offline') { 'offline' } else { 'error' })
        Write-UiLog 'Premium needs an internet connection - could not reach the server.'
    }
    $r = $null
    Start-InitialDetect   # if it was still waiting for the pack (no-op otherwise)
    Update-PremiumUi
    if ($script:CardQueue -and $script:Page -and -not $script:SearchActive) { Show-Page $script:Page }
}

# Loads a decrypted pack: checks it is for this PC and account, defines its code, adds its switches.
function Import-PremiumPack([string]$Plain) {
    $p = $Plain | ConvertFrom-Json
    $s = Read-DiscordSession
    if ([int]$p.v -ne 1) { throw 'This Premium pack needs a newer RGF21.' }
    if ([string]$p.h -ne (Get-Hwid)) { throw 'This Premium pack is for another PC.' }
    if ($s -and [string]$p.d -ne [string]$s.Id) { throw 'This Premium pack is for another Discord account.' }
    if ([long]$p.exp -le [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) { throw 'This Premium pack has expired.' }
    if ($script:Pack) { Remove-PremiumPack -Quiet }
    $names = @(Import-PackCode ([string]$p.engine)) + @(Import-PackCode ([string]$p.ui))
    $script:PackTweaks = @(([string]$p.tweaks | ConvertFrom-Json).tweaks)
    $script:Pack = @{ Engine = [string]$p.engine; TweaksJson = [string]$p.tweaks; Functions = $names; Exp = [long]$p.exp; Id = [string]$p.fetchId; Version = [string]$p.packVersion }
    $new = Select-PcTweaks @(Get-PremiumTweaks)
    # 4.4.3: while the startup cards are still being built, these join that queue (no freeze).
    if ($script:CardQueue -and -not $script:CardsReady) { foreach ($t in $new) { $script:CardQueue.Enqueue($t) } }
    else { foreach ($t in $new) { New-TweakCard $t } }
    $script:PremiumIds = @($new | ForEach-Object { $_.Id })
    $script:Tweaks = @($script:Tweaks | Where-Object { $script:PremiumIds -notcontains $_.Id }) + @($new)
    try { $script:FnValueDefs = @(Get-FnValueDefs) } catch { $script:FnValueDefs = @() }
    $script:PackLoaded = $true; $script:PackState = 'ready'
    $script:UndoCacheDirty = $true   # offline undo also covers the Premium switches (written after the PC check below)
    $script:PremiumConfirmedAt = Get-Date
    Set-IsPremium
    try { $SearchHint.Text = "Search $(@($script:Tweaks | Where-Object { $_.Kind -ne 'startup' -and $_.Section -ne 'Retired' }).Count) tweaks" } catch { }
    Write-UiLog "Premium loaded: $($new.Count) Premium tweaks and every Premium page are ready."
    # Read the state of the new switches: the first PC check does it if it hasn't started yet.
    if ($script:InitialDetectPending) { Start-InitialDetect }
    elseif ($script:Job) { $script:DetectAfterJob = $true }
    else { Start-Work 'detect' }
}

# Drops the pack from memory: Premium ended, the PC doesn't match, or the server said no.
function Remove-PremiumPack([string]$Why = '', [switch]$Quiet) {
    Complete-CardBuild   # 4.4.3: no Premium card may still be waiting to be built
    if ($script:SessionActive) { try { Stop-GameSession } catch { } }
    if ($script:FpsCapturing) { try { Stop-FpsCapture } catch { } }
    $ids = @($script:PremiumIds)
    if ($ids.Count) { $script:Tweaks = @($script:Tweaks | Where-Object { $ids -notcontains $_.Id }) }
    if ($script:Pack) { Remove-PackCode $script:Pack.Functions }
    $script:Pack = $null; $script:PackTweaks = $null; $script:PremiumIds = @()
    $script:FnValueDefs = @(); $script:FnChosen = @{}
    $script:PackLoaded = $false
    if (-not $Quiet) {
        $script:PackState = ''
        Set-IsPremium
        Write-UiLog ('Premium content unloaded' + $(if ($Why) { " ($Why)." } else { '.' }))
        try { $SearchHint.Text = "Search $(@($script:Tweaks | Where-Object { $_.Kind -ne 'startup' -and $_.Section -ne 'Retired' }).Count) tweaks"; Update-Counts; Update-Pending } catch { }
        if ($script:CardQueue -and $script:Page -and -not $script:SearchActive) { Show-Page $script:Page }
    }
}

# Does this piece of work need Premium right now (turning a Premium switch ON, a Premium action)?
function Test-NeedsPremiumConfirm([string]$Mode, $Changes, [string]$ActionId, $Values) {
    if ($Mode -eq 'apply') {
        if ($Values -and $Values.Count) { return $true }
        foreach ($id in @($script:PremiumIds)) { if ($Changes -and $Changes.ContainsKey($id) -and $Changes[$id]) { return $true } }
        return $false
    }
    if ($Mode -eq 'action') { return [bool](Test-IsPremiumActionId $ActionId) }
    $false
}

# Start-Work waited for a fresh server check; carry on now (locked parts are skipped if it failed).
function Resume-DeferredWork {
    $w = $script:DeferredWork; $script:DeferredWork = $null
    if (-not $w) { return }
    Set-Busy $false
    if (-not (Test-PremiumFresh)) {
        Write-UiLog 'Premium could not be confirmed with the server, so Premium changes were skipped.'
        Show-Toast 'Premium needs an internet connection to apply Premium changes.' 'warn'
    }
    Start-Work $w.Mode $w.Changes $w.RestorePoint $w.ActionId $w.Values -Confirmed
}

# "Undo Premium changes": works without Premium. Gets the revert list from the server (signed-in
# Discord account, any plan), then turns off every Premium tweak still on here (restore point first).
function Start-PremiumUndo {
    if ($script:Busy -or $script:UndoFetch) { return }
    if (-not $PremiumUndoUrl -or -not $script:DiscordToken) { Show-Toast 'Connect Discord first, then try again.' 'warn'; return }
    Show-Dialog 'Undo Premium changes?' 'RGF21 gets the undo list from our server (no Premium needed) and turns off every Premium tweak still on here, putting back your own earlier values where it saved them. NVIDIA and Fortnite settings go back to the copies saved before their first change. A restore point is made first.' 'Undo' 'Cancel' {
        Write-UiLog 'Getting the undo list from the server...'
        Set-Busy $true
        $script:UndoFetch = Start-SecureFetch $PremiumUndoUrl '' @{ accessToken = $script:DiscordToken; app = $AppVersion } { param($r) Complete-UndoFetch $r }
    }
}
function Complete-UndoFetch($r) {
    $script:UndoFetch = $null
    Set-Busy $false
    if ($r.State -ne 'ok') {
        Show-Toast 'Could not get the undo list. Check your internet connection and try again.' 'warn'
        Write-UiLog "Undo list not available ($($r.State))."
        return
    }
    $script:PendingUndoJson = [string]$r.Plain
    Write-UiLog 'Turning off Premium changes...'
    Start-Work 'action' @{} $false 'premium-undo'
}

# 4.2.2: does this PC have Premium changes to undo? A small record is written when Premium switches
# are applied ('applied') and after a successful undo ('undone'). Without a record (older versions)
# it looks for what only Premium leaves behind: the NVIDIA / Fortnite backups, or a saved original
# value that no free tweak touches.
function Get-PremiumMarkPath { Join-Path $env:LOCALAPPDATA 'cali tweaks\premium-changes.json' }
function Set-PremiumChangesMark([string]$State) {
    try {
        $p = Get-PremiumMarkPath; $dir = Split-Path $p -Parent
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
        (@{ state = $State; at = (Get-Date).ToString('o'); app = $AppVersion } | ConvertTo-Json -Compress) | Set-Content -LiteralPath $p -Encoding ASCII
    } catch { }
    $script:PremChangesCache = $null
}
function Test-PremiumChangesOnPc {
    if ($null -ne $script:PremChangesCache) { return $script:PremChangesCache }
    $r = $false
    try {
        $p = Get-PremiumMarkPath
        if (Test-Path -LiteralPath $p) {
            $r = ([string]((Get-Content -LiteralPath $p -Raw | ConvertFrom-Json).state) -eq 'applied')
        } elseif ((Test-Path -LiteralPath $nvBackup) -or (Test-Path -LiteralPath $fnBackup)) {
            $r = $true
        } else {
            $orig = Read-Originals
            if ($orig.Count) {
                $free = @{}
                foreach ($t in @($script:Tweaks | Where-Object { @($script:PremiumIds) -notcontains $_.Id })) {
                    if (-not $t.Reg) { continue }
                    try { foreach ($e in Get-RegEntries $t) { $free["reg|$($e.P)|$($e.N)"] = $true } } catch { }
                }
                foreach ($k in @($orig.Keys)) { if (-not $free.ContainsKey($k)) { $r = $true; break } }
            }
        }
    } catch { $r = $false }
    $script:PremChangesCache = $r
    $r
}

function Get-DiscordName($User) { if ($User.global_name) { $User.global_name } else { $User.username } }

# The profile picture on Discord's CDN, or Discord's own default picture when there is none.
function Get-DiscordAvatarUrl($User) {
    if ($User.avatar) { return "https://cdn.discordapp.com/avatars/$($User.id)/$($User.avatar).png?size=128" }
    $index = 0
    try { $index = ([UInt64]$User.id -shr 22) % 6 } catch { }
    "https://cdn.discordapp.com/embed/avatars/$index.png"
}

# The small pages the browser shows during the Discord sign-in (served by the app on 127.0.0.1).
# Kind: wait (spinner) | ok (green check) | err (red cross). Same look as rgf21.com.
function New-SignInHtml([string]$Kind, [string]$Title, [string]$Message, [string]$Script = '') {
    $enc = { param($s) [Net.WebUtility]::HtmlEncode($s) }
    $status = switch ($Kind) {
        'ok'   { '<div class="st"><svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><path d="M5 12.5l4.5 4.5L19 7.5"/></svg></div>' }
        'err'  { '<div class="st"><svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round"><path d="M7 7l10 10M17 7L7 17"/></svg></div>' }
        default { '<div class="spin" role="progressbar" aria-label="Loading"></div>' }
    }
    $hint = switch ($Kind) {
        'ok'   { '<div class="hint">You can close this tab. RGF21 is opening on your PC.</div>' }
        'err'  { '<div class="hint">Go back to the RGF21 window and press <b>Try again</b>.</div>' }
        default { '' }
    }
    $logo = ''
    if ($LogoB64 -and $LogoB64 -notlike '*___*') { $logo = '<img class="logo" alt="RGF21" src="data:image/png;base64,' + $LogoB64 + '">' }
    $ver = ''; if ($AppVersion) { $ver = ' v' + (& $enc $AppVersion) }
    '<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">' +
    '<meta name="color-scheme" content="dark"><title>' + (& $enc $Title) + ' - RGF21</title><style>' +
    '*{box-sizing:border-box}html,body{margin:0;min-height:100%}' +
    'body{min-height:100vh;background:#09090B radial-gradient(1000px 520px at 50% -12%,rgba(224,25,43,.30),rgba(224,25,43,.07) 55%,transparent 80%) no-repeat;color:#ECECEF;' +
    'font:15px/1.55 "Segoe UI Variable Text","Segoe UI",system-ui,-apple-system,sans-serif;display:flex;flex-direction:column;align-items:center;justify-content:center;padding:32px 20px}' +
    '.card{width:100%;max-width:440px;background:rgba(18,18,21,.92);border:1px solid #26262C;border-radius:18px;padding:34px 34px 30px;text-align:center;' +
    'box-shadow:0 30px 80px rgba(0,0,0,.55),inset 0 1px 0 rgba(255,255,255,.03)}' +
    '.logo{width:60px;height:60px;display:block;margin:0 auto 24px;border-radius:14px;box-shadow:0 0 30px rgba(224,25,43,.35)}' +
    '.st{width:58px;height:58px;border-radius:50%;display:flex;align-items:center;justify-content:center;margin:0 auto 18px}' +
    '.ok .st{background:rgba(34,197,94,.12);border:1px solid rgba(74,222,128,.38);color:#4ADE80;box-shadow:0 0 28px rgba(34,197,94,.18)}' +
    '.err .st{background:rgba(224,25,43,.12);border:1px solid rgba(255,95,109,.42);color:#FF6B78;box-shadow:0 0 28px rgba(224,25,43,.2)}' +
    '.spin{width:46px;height:46px;border-radius:50%;border:4px solid #26262C;border-top-color:#E0192B;animation:r .85s linear infinite;margin:4px auto 20px}' +
    '@keyframes r{to{transform:rotate(360deg)}}' +
    'h1{font:650 23px/1.25 "Segoe UI Variable Display","Segoe UI",system-ui,sans-serif;margin:0 0 8px;letter-spacing:-.01em;color:#fff}' +
    'p{margin:0;color:#A1A1AA}.hint{margin-top:22px;padding:12px 14px;border-radius:12px;background:#0F0F12;border:1px solid #222228;color:#8B8B94;font-size:13.5px}.hint b{color:#ECECEF;font-weight:600}' +
    '.foot{margin-top:22px;font-size:12.5px;color:#6E6E78}.foot a{color:#A1A1AA;text-decoration:none}.foot a:hover{color:#fff}' +
    '</style></head><body class="' + $Kind + '"><main class="card">' + $logo + $status +
    '<h1>' + (& $enc $Title) + '</h1><p>' + (& $enc $Message) + '</p>' + $hint + '</main>' +
    '<div class="foot">RGF21' + $ver + ' &#183; <a href="https://rgf21.com/privacy">Privacy</a> &#183; <a href="https://rgf21.com/support">Support</a></div>' +
    $Script + '</body></html>'
}
function Send-SignInPage($Ctx, [string]$Kind, [string]$Title, [string]$Message, [string]$Script = '') {
    $bytes = [Text.Encoding]::UTF8.GetBytes((New-SignInHtml $Kind $Title $Message $Script))
    try {
        $Ctx.Response.ContentType = 'text/html; charset=utf-8'
        $Ctx.Response.Headers['Cache-Control'] = 'no-store'
        $Ctx.Response.ContentLength64 = $bytes.Length
        $Ctx.Response.OutputStream.Write($bytes, 0, $bytes.Length)
        $Ctx.Response.Close()
    } catch { }
}

$DiscordName = $null
$DiscordUser = $null
# No network call before the window: start from the saved session. A cached Premium only counts with
# a signed token for this PC issued in the last $PremiumGraceHours; the live check runs once the window
# is open. A session without a recorded scope is dropped so the sign-in runs again.
$saved = Read-DiscordSession
if ($saved -and -not (Test-SessionScope $saved)) { $saved = $null }
if ($saved) {
    $script:DiscordToken = $saved.Token
    $script:DiscordPremium = Test-PremiumGrace $saved
    $DiscordUser = [pscustomobject]@{ id = $saved.Id; username = $saved.Username; global_name = $saved.Name; avatar = $saved.Avatar }
    $DiscordName = Get-DiscordName $DiscordUser
}
Set-IsPremium

if (-not $DiscordName) {
    # Sign-in window (4.3.8 design): one card that switches between Start, Waiting, Error and Done.
    # The Discord OAuth2 flow itself (implicit grant, scope identify, 127.0.0.1 listener) is unchanged.
    $signInXamlText = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Sign in - RGF21" Width="480" SizeToContent="Height" ResizeMode="NoResize"
        WindowStartupLocation="CenterScreen" Background="#09090B"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13" Foreground="#ECECEF"
        UseLayoutRounding="True" SnapsToDevicePixels="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <Style x:Key="SignBtn" TargetType="Button">
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="Background" Value="#5865F2"/>
      <Setter Property="BorderBrush" Value="#7983F5"/>
      <Setter Property="Height" Value="48"/>
      <Setter Property="Padding" Value="18,0"/>
      <Setter Property="FontSize" Value="14.5"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="1" CornerRadius="10" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.9"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.75"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.45"/></Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True"><Setter TargetName="B" Property="BorderBrush" Value="#FFFFFF"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SoftBtn" TargetType="Button" BasedOn="{StaticResource SignBtn}">
      <Setter Property="Background" Value="#1A1A1F"/>
      <Setter Property="BorderBrush" Value="#2E2E35"/>
      <Setter Property="Foreground" Value="#ECECEF"/>
      <Setter Property="Height" Value="40"/>
      <Setter Property="FontSize" Value="13"/>
    </Style>
    <Style x:Key="LinkBtn" TargetType="Button">
      <Setter Property="Foreground" Value="#A1A1AA"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border Background="Transparent"><ContentPresenter/></Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers>
        <Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="#FFFFFF"/></Trigger>
      </Style.Triggers>
    </Style>
    <Geometry x:Key="DiscordLogo">M107.7,8.07A105.15,105.15,0,0,0,81.47,0a72.06,72.06,0,0,0-3.36,6.83A97.68,97.68,0,0,0,49,6.83,72.37,72.37,0,0,0,45.64,0,105.89,105.89,0,0,0,19.39,8.09C2.79,32.65-1.71,56.6.54,80.21h0A105.73,105.73,0,0,0,32.71,96.36,77.7,77.7,0,0,0,39.6,85.25a68.42,68.42,0,0,1-10.85-5.18c.91-.66,1.8-1.34,2.66-2a75.57,75.57,0,0,0,64.32,0c.87.71,1.76,1.39,2.66,2a68.68,68.68,0,0,1-10.87,5.19,77,77,0,0,0,6.89,11.1A105.25,105.25,0,0,0,126.6,80.22h0C129.24,52.84,122.09,29.11,107.7,8.07ZM42.45,65.69C36.18,65.69,31,60,31,53s5-12.74,11.43-12.74S54,46,53.89,53,48.84,65.69,42.45,65.69Zm42.24,0C78.41,65.69,73.25,60,73.25,53s5-12.74,11.44-12.74S96.23,46,96.12,53,91.08,65.69,84.69,65.69Z</Geometry>
  </Window.Resources>
  <Grid x:Name="SignInRoot" Background="#09090B">
    <Rectangle x:Name="SignInShade" IsHitTestVisible="False">
      <Rectangle.Fill>
        <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
          <GradientStop Color="#C409090B" Offset="0"/>
          <GradientStop Color="#E609090B" Offset="0.55"/>
          <GradientStop Color="#F509090B" Offset="1"/>
        </LinearGradientBrush>
      </Rectangle.Fill>
    </Rectangle>
    <Rectangle IsHitTestVisible="False">
      <Rectangle.Fill>
        <RadialGradientBrush Center="0.5,0" GradientOrigin="0.5,0" RadiusX="0.85" RadiusY="0.5">
          <GradientStop Color="#4DE0192B" Offset="0"/>
          <GradientStop Color="#12E0192B" Offset="0.55"/>
          <GradientStop Color="#00E0192B" Offset="1"/>
        </RadialGradientBrush>
      </Rectangle.Fill>
    </Rectangle>
    <StackPanel Margin="38,36,38,22">
      <Grid HorizontalAlignment="Center">
        <Grid.Effect><DropShadowEffect Color="#E0192B" BlurRadius="34" ShadowDepth="0" Opacity="0.5"/></Grid.Effect>
        <Image x:Name="SignInLogo" Width="76" Height="76" RenderOptions.BitmapScalingMode="HighQuality">
          <Image.Clip><RectangleGeometry Rect="0,0,76,76" RadiusX="18" RadiusY="18"/></Image.Clip>
        </Image>
      </Grid>
      <TextBlock Text="Welcome to RGF21" HorizontalAlignment="Center" FontSize="25" FontWeight="Bold" Foreground="#FFFFFF"
                 FontFamily="Segoe UI Variable Display, Segoe UI" Margin="0,18,0,0"/>
      <TextBlock Text="Windows, tuned for games" HorizontalAlignment="Center" FontSize="13" Foreground="#8B8B94" Margin="0,3,0,0"/>

      <Border Background="#EB121215" BorderBrush="#2A2A31" BorderThickness="1" CornerRadius="16" Padding="26,24,26,22" Margin="0,26,0,0">
        <Border.Effect><DropShadowEffect Color="#000000" BlurRadius="40" ShadowDepth="10" Opacity="0.5"/></Border.Effect>
        <Grid MinHeight="236">
          <!-- Start -->
          <StackPanel x:Name="StartPanel">
            <TextBlock Text="Sign in to continue" FontSize="18" FontWeight="SemiBold" Foreground="#FFFFFF"/>
            <TextBlock Foreground="#A1A1AA" TextWrapping="Wrap" Margin="0,7,0,0" LineHeight="20"
                       Text="RGF21 uses a free Discord sign-in to open the app and to check whether your account has Premium. You only do this once on this PC."/>
            <Button x:Name="ConnectBtn" Style="{StaticResource SignBtn}" Margin="0,20,0,0" AutomationProperties.Name="Sign in with Discord">
              <Button.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
                  <GradientStop Color="#6A75F6" Offset="0"/>
                  <GradientStop Color="#4954D6" Offset="1"/>
                </LinearGradientBrush>
              </Button.Background>
              <Button.Effect><DropShadowEffect Color="#5865F2" BlurRadius="22" ShadowDepth="0" Opacity="0.45"/></Button.Effect>
              <StackPanel Orientation="Horizontal">
                <Path Data="{StaticResource DiscordLogo}" Fill="#FFFFFF" Stretch="Uniform" Width="24" Height="18" VerticalAlignment="Center"/>
                <TextBlock Text="Sign in with Discord" Margin="12,0,0,1" VerticalAlignment="Center"/>
              </StackPanel>
            </Button>
            <Grid Margin="0,16,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <TextBlock Text="&#xE72E;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" Foreground="#77777F" Margin="0,2,9,0" VerticalAlignment="Top"/>
              <StackPanel Grid.Column="1">
                <TextBlock Foreground="#8B8B94" FontSize="12" TextWrapping="Wrap" LineHeight="17"
                           Text="RGF21 only sees your Discord ID, username and avatar. Never your messages, servers or friends."/>
                <Button x:Name="PrivacyBtn" Style="{StaticResource LinkBtn}" Content="Privacy policy" FontSize="12" Foreground="#FF7A85" HorizontalAlignment="Left" Margin="0,3,0,0"/>
              </StackPanel>
            </Grid>
          </StackPanel>

          <!-- Waiting for the browser -->
          <StackPanel x:Name="WaitPanel" Visibility="Collapsed" VerticalAlignment="Center">
            <Grid Width="52" Height="52" HorizontalAlignment="Center" Margin="0,4,0,0">
              <Ellipse Stroke="#26262C" StrokeThickness="4.5"/>
              <Path x:Name="SpinArc" Data="M 26,2.25 A 23.75,23.75 0 0 1 49.75,26" Stroke="#E0192B" StrokeThickness="4.5"
                    StrokeStartLineCap="Round" StrokeEndLineCap="Round" RenderTransformOrigin="0.5,0.5">
                <Path.RenderTransform><RotateTransform Angle="0"/></Path.RenderTransform>
              </Path>
            </Grid>
            <TextBlock Text="Waiting for Discord" FontSize="18" FontWeight="SemiBold" Foreground="#FFFFFF" HorizontalAlignment="Center" Margin="0,16,0,0"/>
            <TextBlock Foreground="#A1A1AA" TextWrapping="Wrap" TextAlignment="Center" Margin="0,6,0,0" LineHeight="20"
                       Text="Approve RGF21 in the browser tab that just opened. This window continues by itself."/>
            <Grid Margin="0,20,0,0">
              <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="10"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>
              <Button x:Name="ReopenBtn" Style="{StaticResource SoftBtn}">
                <StackPanel Orientation="Horizontal">
                  <TextBlock Text="&#xE8A7;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" VerticalAlignment="Center" Margin="0,1,8,0"/>
                  <TextBlock Text="Open browser again" VerticalAlignment="Center"/>
                </StackPanel>
              </Button>
              <Button x:Name="CancelBtn" Grid.Column="2" Style="{StaticResource SoftBtn}" Content="Cancel" Background="Transparent"/>
            </Grid>
          </StackPanel>

          <!-- Something went wrong -->
          <StackPanel x:Name="ErrorPanel" Visibility="Collapsed" VerticalAlignment="Center">
            <Border Width="52" Height="52" CornerRadius="26" Background="#1FE0192B" BorderBrush="#6BFF5F6D" BorderThickness="1" HorizontalAlignment="Center">
              <TextBlock Text="&#xE711;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="18" Foreground="#FF6B78" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <TextBlock x:Name="ErrTitle" Text="Sign-in didn't finish" FontSize="18" FontWeight="SemiBold" Foreground="#FFFFFF" HorizontalAlignment="Center" Margin="0,16,0,0"/>
            <TextBlock x:Name="StatusText" Foreground="#A1A1AA" TextWrapping="Wrap" TextAlignment="Center" Margin="0,6,0,0" LineHeight="20"/>
            <Button x:Name="RetryBtn" Style="{StaticResource SignBtn}" Margin="0,20,0,0">
              <Button.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
                  <GradientStop Color="#6A75F6" Offset="0"/>
                  <GradientStop Color="#4954D6" Offset="1"/>
                </LinearGradientBrush>
              </Button.Background>
              <StackPanel Orientation="Horizontal">
                <Path Data="{StaticResource DiscordLogo}" Fill="#FFFFFF" Stretch="Uniform" Width="24" Height="18" VerticalAlignment="Center"/>
                <TextBlock Text="Try again" Margin="12,0,0,1" VerticalAlignment="Center"/>
              </StackPanel>
            </Button>
          </StackPanel>

          <!-- Signed in -->
          <StackPanel x:Name="DonePanel" Visibility="Collapsed" VerticalAlignment="Center">
            <Border Width="52" Height="52" CornerRadius="26" Background="#1F22C55E" BorderBrush="#614ADE80" BorderThickness="1" HorizontalAlignment="Center">
              <TextBlock Text="&#xE73E;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="20" Foreground="#4ADE80" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <TextBlock x:Name="DoneTitle" Text="You're signed in" FontSize="18" FontWeight="SemiBold" Foreground="#FFFFFF" HorizontalAlignment="Center" Margin="0,16,0,0"/>
            <TextBlock Text="Opening RGF21..." Foreground="#A1A1AA" HorizontalAlignment="Center" Margin="0,6,0,4"/>
          </StackPanel>
        </Grid>
      </Border>

      <Grid Margin="2,18,2,0">
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <TextBlock x:Name="SignInVersion" Foreground="#5E5E68" FontSize="12" VerticalAlignment="Center"/>
        <StackPanel Grid.Column="1" Orientation="Horizontal">
          <Button x:Name="SupportBtn" Style="{StaticResource LinkBtn}" Content="Support" FontSize="12"/>
          <TextBlock Text="&#183;" Foreground="#4A4A52" Margin="8,0" FontSize="12"/>
          <Button x:Name="SiteLinkBtn" Style="{StaticResource LinkBtn}" Content="rgf21.com" FontSize="12"/>
          <TextBlock Text="&#183;" Foreground="#4A4A52" Margin="8,0" FontSize="12"/>
          <Button x:Name="QuitBtn" Style="{StaticResource LinkBtn}" Content="Quit" FontSize="12"/>
        </StackPanel>
      </Grid>
    </StackPanel>
  </Grid>
</Window>
'@
    [xml]$signInXaml = $signInXamlText
    $signIn = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $signInXaml))
    if ($AppIcon) { $signIn.Icon = $AppIcon }
    try { $sl = $signIn.FindName('SignInLogo'); if ($sl) { $sl.Source = New-LogoImage 76 } } catch { }
    try {
        $sr = $signIn.FindName('SignInRoot')
        if ($sr) { Set-AppBackground $sr 'Background' 1.0 'Right' }
    } catch { }
    Set-Translated $signIn
    $ConnectBtn = $signIn.FindName('ConnectBtn')
    $SignInStatus = $signIn.FindName('StatusText')
    $signInPanels = @{ start = $signIn.FindName('StartPanel'); wait = $signIn.FindName('WaitPanel'); error = $signIn.FindName('ErrorPanel'); done = $signIn.FindName('DonePanel') }
    $signInSpin = $signIn.FindName('SpinArc').RenderTransform
    $signIn.FindName('SignInVersion').Text = "RGF21 v$AppVersion"
    $openUrl = { param($u) try { Start-Process $u } catch { } }
    $signIn.FindName('PrivacyBtn').Add_Click({ & $openUrl 'https://rgf21.com/privacy' })
    $signIn.FindName('SupportBtn').Add_Click({ & $openUrl 'https://rgf21.com/support' })
    $signIn.FindName('SiteLinkBtn').Add_Click({ & $openUrl 'https://rgf21.com' })
    $signIn.FindName('QuitBtn').Add_Click({ $signIn.Close() })
    $signIn.Add_SourceInitialized({
        try {
            $on = 1
            [void][Cali.Dwm]::DwmSetWindowAttribute((New-Object Windows.Interop.WindowInteropHelper $signIn).Handle, 20, [ref]$on, 4)
        } catch { }
    })

    # start | wait | error | done. The error text goes in StatusText (kept name), its title in ErrTitle.
    $setSignInState = {
        param([string]$State, [string]$Title = '', [string]$Text = '')
        foreach ($k in @($signInPanels.Keys)) { $signInPanels[$k].Visibility = $(if ($k -eq $State) { 'Visible' } else { 'Collapsed' }) }
        if ($State -eq 'wait') {
            $spin = New-Object Windows.Media.Animation.DoubleAnimation ([double]0), ([double]360), (New-Object Windows.Duration ([TimeSpan]::FromMilliseconds(900)))
            $spin.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
            $signInSpin.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $spin)
        } else { $signInSpin.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $null) }
        if ($State -eq 'error') {
            if (-not $Title) { $Title = "Sign-in didn't finish" }
            $signIn.FindName('ErrTitle').Text = $Title
            $SignInStatus.Text = $Text
        }
        if ($State -eq 'done' -and $Title) { $signIn.FindName('DoneTitle').Text = $Title }
    }

    $auth = @{ Listener = $null; Next = $null; State = $null; Name = $null; Url = $null }
    $authPoll = New-Object Windows.Threading.DispatcherTimer
    $authPoll.Interval = [TimeSpan]::FromMilliseconds(200)
    $stopAuth = {
        $authPoll.Stop()
        if ($auth.Listener) { try { $auth.Listener.Close() } catch { } }
        $auth.Listener = $null
        $auth.Next = $null
        $ConnectBtn.IsEnabled = $true
    }

    $startAuth = {
        if (-not $DiscordClientId) {
            & $setSignInState 'error' 'Sign-in is not set up' 'This copy of RGF21 has no Discord app configured. Download RGF21 again from rgf21.com.'
            return
        }
        try {
            & $stopAuth
            $auth.State = [Guid]::NewGuid().ToString('N')
            $listener = New-Object Net.HttpListener
            $listener.Prefixes.Add("http://127.0.0.1:$DiscordPort/")
            $listener.Start()
            $auth.Listener = $listener
            $auth.Next = $listener.GetContextAsync()
            $scope = 'identify'   # the bot reads who you are with it (GET /users/@me) - nothing else
            $authUrl = 'https://discord.com/oauth2/authorize?client_id={0}&response_type=token&scope={3}&prompt=none&redirect_uri={1}&state={2}' -f $DiscordClientId, [Uri]::EscapeDataString($DiscordRedirect), $auth.State, [Uri]::EscapeDataString($scope)
            $auth.Scope = $scope
            $auth.Url = $authUrl
            Start-Process $authUrl
            $ConnectBtn.IsEnabled = $false
            & $setSignInState 'wait'
            $authPoll.Start()
        } catch {
            & $stopAuth
            & $setSignInState 'error' "Couldn't start the sign-in" "RGF21 couldn't open the sign-in. Close other copies of RGF21 and try again. ($($_.Exception.Message))"
        }
    }
    $ConnectBtn.Add_Click($startAuth)
    $signIn.FindName('RetryBtn').Add_Click($startAuth)
    $signIn.FindName('ReopenBtn').Add_Click({ if ($auth.Url) { & $openUrl $auth.Url } })
    $signIn.FindName('CancelBtn').Add_Click({ & $stopAuth; & $setSignInState 'start' })

    # Discord sends the token after a # in the address, which browsers never send to a server,
    # so /callback hands back a page that forwards it to /token as a normal query string.
    $authPoll.Add_Tick({
        if (-not $auth.Next -or -not $auth.Next.IsCompleted) { return }
        if ($auth.Next.IsFaulted) { & $stopAuth; & $setSignInState 'error' '' 'The connection with your browser was lost. Press Try again.'; return }
        $ctx = $auth.Next.Result
        $auth.Next = $auth.Listener.GetContextAsync()
        $q = $ctx.Request.QueryString
        switch ($ctx.Request.Url.AbsolutePath) {
            '/callback' {
                Send-SignInPage $ctx 'wait' 'Signing you in' 'Hold on a second while RGF21 finishes connecting your Discord account.' "<script>var p=location.hash.slice(1)||location.search.slice(1);location.replace('/token?'+p);</script>"
            }
            '/token' {
                if ($q['state'] -ne $auth.State) { Send-SignInPage $ctx 'err' 'This sign-in link expired' 'It belongs to an older sign-in attempt, so nothing was shared.'; return }
                if ($q['error'] -or -not $q['access_token']) {
                    Send-SignInPage $ctx 'err' 'Sign-in cancelled' 'Discord did not connect, so nothing was shared with RGF21.'
                    & $stopAuth
                    & $setSignInState 'error' 'Sign-in cancelled' 'Discord did not give access, so nothing was shared. Press Try again when you are ready.'
                    return
                }
                try {
                    $user = Get-DiscordUser $q['access_token']
                    $expires = 604800; if ($q['expires_in']) { $expires = [int]$q['expires_in'] }
                    $prem = $false   # Premium is checked with the bot in the background right after the window opens (Start-PremiumCheck)
                    $granted = [string]$q['scope']; if (-not $granted) { $granted = [string]$auth.Scope }
                    Save-DiscordSession $q['access_token'] $expires $user $prem '' $granted
                    $auth.User = $user
                    $auth.Name = Get-DiscordName $user
                    $auth.Token = $q['access_token']
                    $auth.Premium = $prem
                    Send-SignInPage $ctx 'ok' "You're signed in" "Signed in to RGF21 as $($auth.Name)."
                    & $stopAuth
                    & $setSignInState 'done' "Signed in as $($auth.Name)"
                    try { $signIn.Activate() | Out-Null } catch { }
                    $closeSoon = New-Object Windows.Threading.DispatcherTimer
                    $closeSoon.Interval = [TimeSpan]::FromMilliseconds(900)
                    $closeSoon.Add_Tick({ $this.Stop(); $signIn.Close() })
                    $closeSoon.Start()
                } catch {
                    Send-SignInPage $ctx 'err' "Couldn't reach Discord" 'Something went wrong reading your Discord account.'
                    & $stopAuth
                    & $setSignInState 'error' "Couldn't reach Discord" "Check your internet connection, then press Try again. ($($_.Exception.Message))"
                }
            }
            default { $ctx.Response.StatusCode = 404; $ctx.Response.Close() }
        }
    })
    $signIn.Add_Closed({ & $stopAuth })

    [void]$signIn.ShowDialog()
    if (-not $auth.Name) { return }
    $DiscordName = $auth.Name
    $DiscordUser = $auth.User
    $script:DiscordToken = $auth.Token
    $script:DiscordPremium = [bool]$auth.Premium
    Set-IsPremium
}

# --- Free pack (4.3.9): the free tweaks and tools come from the server too ---------------------------
# Like the Premium pack, the free tweak table, the one-click installs, the NVIDIA driver installer,
# the connection test, the health checks and the benchmark are not in this file. After Discord sign-in
# the app asks POST $FreePackUrl with the Discord token and this PC's hashed id; the server checks the
# token with Discord, signs the pack with RGF21's key and encrypts it to an RSA key made for this one
# request. It is verified (signature, this PC, this Discord account) and kept in memory only.
# What stays here: the window, sign-in, the pack loader and the undo core (exact originals, restore
# points and an encrypted revert-only list), so RGF21's changes can be undone even offline.
$script:FreePack = $null
$script:EngineText = $Engine.ToString()
$undoCacheFile = Join-Path $DataDir 'undo-cache.dat'

# Checks the decrypted answer: RGF21's signature over the pack, then that it is for this PC and account.
function Open-FreePack([string]$Plain) {
    $outer = $Plain | ConvertFrom-Json
    $p = [string]$outer.p; $sig = [Convert]::FromBase64String([string]$outer.s)
    $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
    try {
        $rsa.FromXmlString($PremiumTokenPublicKey)
        if (-not $rsa.VerifyData([Text.Encoding]::UTF8.GetBytes($p), 'SHA256', $sig)) { throw 'signature' }
    } finally { $rsa.Clear() }
    $m = $p | ConvertFrom-Json
    if ([int]$m.v -ne 1 -or [string]$m.kind -ne 'free') { throw 'format' }
    if ([string]$m.h -ne (Get-Hwid)) { throw 'pc' }
    if ($DiscordUser -and $DiscordUser.id -and [string]$m.d -ne [string]$DiscordUser.id) { throw 'account' }
    @{ Engine = [string]$m.engine; UiBench = [string]$m.uiBench; UiNet = [string]$m.uiNet; Version = [string]$m.packVersion; FetchId = [string]$m.fetchId }
}

# --- Revert-only cache for offline undo ------------------------------------------------------------
# What it takes to turn every RGF21 switch OFF: registry names with their defaults (the exact originals
# are in originals.json), service defaults, task names, power defaults, and the revert code with the
# helpers it calls. Encrypted for this Windows user (DPAPI). Never the apply code of a tweak.
# The undo-list code, also loaded by the background runspace that writes it (4.4.3).
$UndoCacheCode = {
function ConvertTo-UndoValue($v) {
    if ($null -eq $v) { return $null }
    if ($v -is [scriptblock]) { return @{ '$ps' = $v.ToString() } }
    if ($v -is [byte[]]) { return @{ '$bytes' = [Convert]::ToBase64String($v) } }
    if ($v -is [long]) { return @{ '$long' = [string]$v } }
    if ($v -is [double] -or $v -is [single]) { return @{ '$double' = $v.ToString([Globalization.CultureInfo]::InvariantCulture) } }
    if ($v -is [hashtable]) { $h = @{}; foreach ($k in @($v.Keys)) { $h[[string]$k] = ConvertTo-UndoValue $v[$k] }; return $h }
    if ($v -is [array]) { return ,@(foreach ($x in $v) { ConvertTo-UndoValue $x }) }
    $v
}
function ConvertTo-UndoItem($t) {
    $o = @{ Id = $t.Id; Cat = $t.Cat; Name = $t.Name }
    if ($t.After) { $o.After = $t.After }
    if ($t.Available) { $o.Available = ConvertTo-UndoValue $t.Available }
    if ($t.Reg) {
        # Device-specific entries (network card, GPU) are resolved now, so no tweak code is saved.
        $entries = $null
        try { $entries = @(Get-RegEntries $t) } catch { $entries = $null }
        if ($null -eq $entries) { return $null }
        $o.Reg = @(foreach ($e in $entries) { @{ P = $e.P; N = $e.N; T = $(if ($e.T) { $e.T } else { 'DWord' }); Off = (ConvertTo-UndoValue $e.Off) } })
    } elseif ($t.Svc) { $o.Svc = @(foreach ($s in @($t.Svc)) { @{ N = $s.N; D = $s.D } })
    } elseif ($t.Tasks) { $o.Tasks = @($t.Tasks)
    } elseif ($t.Power) { $o.Power = @{ Sub = $t.Power.Sub; Set = $t.Power.Set; Off = (ConvertTo-UndoValue $t.Power.Off) }
    } elseif ($t.Nv) { $o.Nv = $true
    } elseif ($t.Ini) { $o.Ini = $true
    } elseif ($t.Detect -and $t.Revert) { $o.Detect = ConvertTo-UndoValue $t.Detect; $o.Revert = ConvertTo-UndoValue $t.Revert
    } else { return $null }
    $o
}
# The pack functions/variables the revert code needs, found by name (transitively).
function Get-UndoHelpers([string]$Code, [string]$Wanted) {
    $chunks = @{}; $order = New-Object Collections.Generic.List[string]; $cur = $null
    foreach ($line in ($Code -replace "`r", '') -split "`n") {
        $f = [regex]::Match($line, '^function\s+(?:script:)?([A-Za-z][\w-]*)')
        $v = [regex]::Match($line, '^\$([A-Za-z_]\w*)\s*=')
        if ($f.Success) { $cur = $f.Groups[1].Value } elseif ($v.Success) { $cur = '$' + $v.Groups[1].Value }
        if ($f.Success -or $v.Success) { if (-not $chunks.ContainsKey($cur)) { $chunks[$cur] = New-Object Text.StringBuilder; $order.Add($cur) } }
        if ($cur) { [void]$chunks[$cur].AppendLine($line) }
    }
    $want = New-Object Collections.Generic.HashSet[string]; $queue = New-Object Collections.Generic.Queue[string]
    $queue.Enqueue($Wanted)
    while ($queue.Count) {
        $text = $queue.Dequeue()
        foreach ($m in [regex]::Matches($text, '[A-Za-z]+-[A-Za-z]\w*|\$(?:script:)?([A-Za-z_]\w*)')) {
            $k = $(if ($m.Groups[1].Success) { '$' + $m.Groups[1].Value } else { $m.Value })
            if ($chunks.ContainsKey($k) -and $want.Add($k)) { $queue.Enqueue($chunks[$k].ToString()) }
        }
    }
    (@($order | Where-Object { $want.Contains($_) } | ForEach-Object { $chunks[$_].ToString().TrimEnd() }) -join "`n`n")
}
# Writes the list. $Code = the pack code the revert helpers come from (free pack + Premium pack).
function Save-UndoCacheNow([string]$Code, [string]$App, [string]$File) {
    try {
        Add-Type -AssemblyName System.Security
        $items = @(foreach ($t in @(Get-Tweaks)) { if ($t -and $t.Kind -ne 'startup') { $u = ConvertTo-UndoItem $t; if ($u) { $u } } })
        $json = @{ v = 1; app = $App; at = (Get-Date).ToString('o'); items = $items } | ConvertTo-Json -Depth 12 -Compress
        $helpers = Get-UndoHelpers $Code $json
        $all = @{ v = 1; app = $App; at = (Get-Date).ToString('o'); items = $items; helpers = $helpers } | ConvertTo-Json -Depth 12 -Compress
        $bytes = [Security.Cryptography.ProtectedData]::Protect([Text.Encoding]::UTF8.GetBytes($all), [Text.Encoding]::UTF8.GetBytes('RGF21-undo'), 'CurrentUser')
        $dir = Split-Path $File -Parent
        if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force $dir | Out-Null }
        [IO.File]::WriteAllBytes($File, $bytes)
    } catch { }
}
}
. $UndoCacheCode

# 4.4.3: the list used to be built on the window thread before the window opened (it reads every
# switch's registry entries, some of them by scanning devices). Now it is built on a background
# runspace after the PC check (which has read the same things), and again when the Premium pack loads.
$script:UndoCacheDirty = $false
$script:UndoSave = $null
$script:UndoSaveScript = {
    param($EngineText, $PackCode, $PackTweaksJson, $UndoCode, $Code, $App, $File)
    . ([scriptblock]::Create($EngineText))
    if ($PackCode) { $null = Import-PackCode $PackCode }
    if ($PackTweaksJson) { $script:PackTweaks = @(($PackTweaksJson | ConvertFrom-Json).tweaks) }
    . ([scriptblock]::Create($UndoCode))
    Save-UndoCacheNow $Code $App $File
}
function Save-UndoCache {
    $script:UndoCacheDirty = $false
    if ($script:UndoSave) { $script:UndoCacheDirty = $true; return }   # one at a time; runs again when it ends
    try {
        $code = [string]$script:FreePack.Engine
        $packCode = ''; $packTweaks = ''
        if ($script:Pack -and $script:Pack.Engine) { $code += "`n" + [string]$script:Pack.Engine; $packCode = [string]$script:Pack.Engine; $packTweaks = [string]$script:Pack.TweaksJson }
        $ps = [powershell]::Create()
        [void]$ps.AddScript($script:UndoSaveScript.ToString()).AddArgument($script:EngineText).AddArgument($packCode).AddArgument($packTweaks).AddArgument($UndoCacheCode.ToString()).AddArgument($code).AddArgument($AppVersion).AddArgument($undoCacheFile)
        $script:UndoSave = @{ PS = $ps; Handle = $ps.BeginInvoke() }
        $t = New-Object Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromMilliseconds(500)
        $t.Add_Tick({
            param($s)
            $j = $script:UndoSave
            if ($j -and -not $j.Handle.IsCompleted) { return }
            $s.Stop()
            if ($j) { try { [void]$j.PS.EndInvoke($j.Handle) } catch { } finally { $j.PS.Dispose() } }
            $script:UndoSave = $null
            if ($script:UndoCacheDirty) { Save-UndoCache }
        })
        $t.Start()
    } catch { $script:UndoSave = $null }
}
function Read-UndoCache {
    try {
        if (-not (Test-Path -LiteralPath $undoCacheFile)) { return $null }
        [Text.Encoding]::UTF8.GetString([Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($undoCacheFile), [Text.Encoding]::UTF8.GetBytes('RGF21-undo'), 'CurrentUser'))
    } catch { $null }
}

# --- The loading window (and the offline screen) ---------------------------------------------------
function Show-FreePackLoader {
    # 4.4.3: the download starts before the loading window is built (on a runspace opened at start),
    # and when the answer is there within about half a second the loading window is skipped.
    $st = @{ Fetch = $null; Undo = $null; Relogin = $false; Early = $null; Shown = $false }
    $st.Fetch = Start-SecureFetch $FreePackUrl '' @{ accessToken = $script:DiscordToken; app = $AppVersion } {
        param($r)
        $st.Fetch = $null
        if ($st.Shown) { & $st.OnResult $r } else { $st.Early = $r }
    } (Use-SpareRunspace $script:SpareFetchRs)
    $script:SpareFetchRs = $null
    if ($st.Fetch.Handle.AsyncWaitHandle.WaitOne(600)) { Complete-SecureFetch $st.Fetch }
    if ($st.Early -and $st.Early.State -eq 'ok') {
        try { $script:FreePack = Open-FreePack ([string]$st.Early.Plain); return } catch { }   # a failed check shows its error in the window below
    }
    $loaderXamlText = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="RGF21" Width="460" SizeToContent="Height" ResizeMode="NoResize"
        WindowStartupLocation="CenterScreen" Background="#09090B"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13" Foreground="#ECECEF"
        UseLayoutRounding="True" SnapsToDevicePixels="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <Style x:Key="MainBtn" TargetType="Button">
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="BorderBrush" Value="#F0465A"/>
      <Setter Property="Height" Value="44"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Background">
        <Setter.Value>
          <LinearGradientBrush StartPoint="0,0" EndPoint="0,1"><GradientStop Color="#EA2536" Offset="0"/><GradientStop Color="#C3111F" Offset="1"/></LinearGradientBrush>
        </Setter.Value>
      </Setter>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="10" Padding="16,0">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.9"/></Trigger>
              <Trigger Property="IsPressed" Value="True"><Setter TargetName="B" Property="Opacity" Value="0.75"/></Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter TargetName="B" Property="Opacity" Value="0.45"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="SoftBtn" TargetType="Button" BasedOn="{StaticResource MainBtn}">
      <Setter Property="Background" Value="#1A1A1F"/>
      <Setter Property="BorderBrush" Value="#2E2E35"/>
      <Setter Property="Height" Value="40"/>
      <Setter Property="FontSize" Value="13"/>
    </Style>
    <Style x:Key="LinkBtn" TargetType="Button">
      <Setter Property="Foreground" Value="#A1A1AA"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button"><Border Background="Transparent"><ContentPresenter/></Border></ControlTemplate>
        </Setter.Value>
      </Setter>
      <Style.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter Property="Foreground" Value="#FFFFFF"/></Trigger></Style.Triggers>
    </Style>
  </Window.Resources>
  <Grid Background="#09090B">
    <Rectangle IsHitTestVisible="False">
      <Rectangle.Fill>
        <RadialGradientBrush Center="0.5,0" GradientOrigin="0.5,0" RadiusX="0.85" RadiusY="0.55">
          <GradientStop Color="#40E0192B" Offset="0"/><GradientStop Color="#10E0192B" Offset="0.55"/><GradientStop Color="#00E0192B" Offset="1"/>
        </RadialGradientBrush>
      </Rectangle.Fill>
    </Rectangle>
    <StackPanel Margin="36,34,36,22">
      <Grid HorizontalAlignment="Center">
        <Grid.Effect><DropShadowEffect Color="#E0192B" BlurRadius="30" ShadowDepth="0" Opacity="0.5"/></Grid.Effect>
        <Image x:Name="LoaderLogo" Width="64" Height="64" RenderOptions.BitmapScalingMode="HighQuality">
          <Image.Clip><RectangleGeometry Rect="0,0,64,64" RadiusX="15" RadiusY="15"/></Image.Clip>
        </Image>
      </Grid>
      <Border Background="#EB121215" BorderBrush="#2A2A31" BorderThickness="1" CornerRadius="16" Padding="24,22" Margin="0,22,0,0">
        <StackPanel>
          <Grid x:Name="SpinBox" Width="44" Height="44" HorizontalAlignment="Center" Margin="0,2,0,14">
            <Ellipse Stroke="#26262C" StrokeThickness="4"/>
            <Path x:Name="SpinArc" Data="M 22,2 A 20,20 0 0 1 42,22" Stroke="#E0192B" StrokeThickness="4" StrokeStartLineCap="Round" StrokeEndLineCap="Round" RenderTransformOrigin="0.5,0.5">
              <Path.RenderTransform><RotateTransform Angle="0"/></Path.RenderTransform>
            </Path>
          </Grid>
          <Border x:Name="IconBox" Width="48" Height="48" CornerRadius="24" HorizontalAlignment="Center" Margin="0,0,0,14" BorderThickness="1" Visibility="Collapsed">
            <TextBlock x:Name="IconGlyph" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="18" HorizontalAlignment="Center" VerticalAlignment="Center"/>
          </Border>
          <TextBlock x:Name="LoaderTitle" Text="Loading RGF21" FontSize="18" FontWeight="SemiBold" Foreground="#FFFFFF" HorizontalAlignment="Center" TextAlignment="Center" TextWrapping="Wrap"/>
          <TextBlock x:Name="LoaderText" Text="Getting your tweaks from rgf21.com..." Foreground="#A1A1AA" TextWrapping="Wrap" TextAlignment="Center" Margin="0,6,0,0" LineHeight="20"/>
          <StackPanel x:Name="Actions" Visibility="Collapsed" Margin="0,18,0,0">
            <Button x:Name="RetryBtn" Style="{StaticResource MainBtn}" Content="Try again"/>
            <Button x:Name="UndoBtn" Style="{StaticResource SoftBtn}" Content="Undo RGF21 changes (works offline)" Margin="0,10,0,0"/>
          </StackPanel>
        </StackPanel>
      </Border>
      <Grid Margin="2,16,2,0">
        <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
        <TextBlock x:Name="LoaderVersion" Foreground="#5E5E68" FontSize="12" VerticalAlignment="Center"/>
        <StackPanel Grid.Column="1" Orientation="Horizontal">
          <Button x:Name="RestoreLink" Style="{StaticResource LinkBtn}" Content="System Restore" FontSize="12"/>
          <TextBlock Text="&#183;" Foreground="#4A4A52" Margin="8,0" FontSize="12"/>
          <Button x:Name="StatusLink" Style="{StaticResource LinkBtn}" Content="Support" FontSize="12"/>
          <TextBlock Text="&#183;" Foreground="#4A4A52" Margin="8,0" FontSize="12"/>
          <Button x:Name="QuitLink" Style="{StaticResource LinkBtn}" Content="Quit" FontSize="12"/>
        </StackPanel>
      </Grid>
    </StackPanel>
  </Grid>
</Window>
'@
    $w = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader ([xml]$loaderXamlText)))
    if ($AppIcon) { $w.Icon = $AppIcon }
    try { $w.FindName('LoaderLogo').Source = New-LogoImage 64 } catch { }
    $w.Add_SourceInitialized({ try { $on = 1; [void][Cali.Dwm]::DwmSetWindowAttribute((New-Object Windows.Interop.WindowInteropHelper $w).Handle, 20, [ref]$on, 4) } catch { } })
    $ui = @{}
    foreach ($n in 'SpinBox', 'SpinArc', 'IconBox', 'IconGlyph', 'LoaderTitle', 'LoaderText', 'Actions', 'RetryBtn', 'UndoBtn', 'LoaderVersion', 'RestoreLink', 'StatusLink', 'QuitLink') { $ui[$n] = $w.FindName($n) }
    $ui.LoaderVersion.Text = "RGF21 v$AppVersion"
    $spin = New-Object Windows.Media.Animation.DoubleAnimation ([double]0), ([double]360), (New-Object Windows.Duration ([TimeSpan]::FromMilliseconds(900)))
    $spin.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever
    $show = {
        param([string]$Mode, [string]$Title, [string]$Text)
        $busy = ($Mode -eq 'busy')
        $ui.SpinBox.Visibility = $(if ($busy) { 'Visible' } else { 'Collapsed' })
        if ($busy) { $ui.SpinArc.RenderTransform.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $spin) }
        else { $ui.SpinArc.RenderTransform.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $null) }
        $ui.IconBox.Visibility = $(if ($busy) { 'Collapsed' } else { 'Visible' })
        if ($Mode -eq 'ok') { $ui.IconBox.Background = Brush2 '#1F22C55E'; $ui.IconBox.BorderBrush = Brush2 '#614ADE80'; $ui.IconGlyph.Text = [string][char]0xE73E; $ui.IconGlyph.Foreground = Brush2 '#4ADE80' }
        else { $ui.IconBox.Background = Brush2 '#1FE0192B'; $ui.IconBox.BorderBrush = Brush2 '#6BFF5F6D'; $ui.IconGlyph.Text = [string][char]0xE783; $ui.IconGlyph.Foreground = Brush2 '#FF6B78' }
        $ui.LoaderTitle.Text = $Title; $ui.LoaderText.Text = $Text
        $ui.Actions.Visibility = $(if ($busy) { 'Collapsed' } else { 'Visible' })
    }
    # What to do with the answer (4.4.3: also used for an answer that came before the window).
    $st.OnResult = {
        param($r)
        if ($r.State -eq 'ok') {
            try { $script:FreePack = Open-FreePack ([string]$r.Plain); $w.Close(); return }
            catch { Send-BugReport 'Free pack' 'security check' $_.Exception.Message $_.ScriptStackTrace; & $show 'error' 'Security check failed' "The download from rgf21.com didn't pass RGF21's security check, so it wasn't used. Try again in a moment; if it keeps happening, get help in our Discord."; return }
        }
        $st.Relogin = ($r.State -eq 'denied' -and @('invalid_token', 'no_token') -contains [string]$r.Error)
        $ui.RetryBtn.Content = $(if ($st.Relogin) { 'Sign in again' } else { 'Try again' })
        switch ($r.State) {
            'offline' { & $show 'error' "Can't reach RGF21" 'RGF21 loads its tweaks from rgf21.com each time it starts, so it needs an internet connection. Check your connection, then try again.' }
            'limited' { & $show 'error' 'Too many tries' 'RGF21 was opened too often in a short time. Wait a minute, then try again.' }
            'denied'  { if ($st.Relogin) { & $show 'error' 'Sign in again' 'Your Discord sign-in has run out or was removed. Sign in again to keep using RGF21.' }
                        else { & $show 'error' "RGF21 couldn't load" "The server refused this PC ($($r.Error)). Try again, or get help in our Discord." } }
            default   { Send-BugReport 'Free pack' 'download' ("Server error {0} {1}" -f $r.Code, $r.Error); & $show 'error' "RGF21 couldn't load" "Something went wrong on our side ($($r.Code) $($r.Error)). Try again in a moment." }
        }
    }
    $startFetch = {
        & $show 'busy' 'Loading RGF21' 'Getting your tweaks from rgf21.com...'
        $st.Fetch = Start-SecureFetch $FreePackUrl '' @{ accessToken = $script:DiscordToken; app = $AppVersion } {
            param($r)
            $st.Fetch = $null
            & $st.OnResult $r
        }
    }
    $ui.RetryBtn.Add_Click({
        if ($st.Relogin) {
            Remove-Item -LiteralPath $discordSessionFile -Force -ErrorAction SilentlyContinue
            try { if ($SelfPath -and (Test-Path -LiteralPath $SelfPath)) { Start-Process -FilePath $SelfPath } } catch { }
            $w.Close(); return
        }
        & $startFetch
    })
    $ui.UndoBtn.Add_Click({
        $cache = Read-UndoCache
        if (-not $cache -and -not (Test-Path -LiteralPath (Join-Path $env:LOCALAPPDATA 'cali tweaks\originals.json'))) {
            & $show 'error' 'Nothing to undo' 'This PC has no RGF21 changes saved to undo. You can also use System Restore below.'
            return
        }
        if (-not $cache) { $cache = '{"v":1,"items":[]}' }
        & $show 'busy' 'Undoing RGF21 changes' 'Making a restore point first, then turning RGF21 changes off...'
        $us = [hashtable]::Synchronized(@{})
        $us.Log = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
        $us.After = [hashtable]::Synchronized(@{}); $us.Failed = [Collections.ArrayList]::Synchronized((New-Object Collections.ArrayList))
        $us.State = @{}; $us.Rec = @{}; $us.Details = @{}; $us.Install = @{}
        $us.Ok = 0; $us.Total = 0; $us.Current = 0; $us.Phase = ''; $us.CurrentName = ''; $us.Done = $false
        $rs = [runspacefactory]::CreateRunspace(); $rs.ApartmentState = 'STA'; $rs.Open()
        $rs.SessionStateProxy.SetVariable('sync', $us)
        $ps = [powershell]::Create(); $ps.Runspace = $rs
        [void]$ps.AddScript($JobScript.ToString()).AddArgument($Engine.ToString()).AddArgument('action').AddArgument(@{}).AddArgument($false).AddArgument('offline-undo').AddArgument(@{}).AddArgument([string[]]@()).AddArgument('').AddArgument('').AddArgument([string]$cache)
        $st.Undo = @{ PS = $ps; RS = $rs; H = $ps.BeginInvoke(); Sync = $us }
        $t = New-Object Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromMilliseconds(250)
        $t.Add_Tick({
            param($s)
            $u = $st.Undo
            if ($u.Sync.CurrentName) { $ui.LoaderText.Text = 'Turning off: ' + $u.Sync.CurrentName }
            if (-not $u.H.IsCompleted) { return }
            $s.Stop()
            try { [void]$u.PS.EndInvoke($u.H) } catch { }
            $u.PS.Dispose(); $u.RS.Dispose()
            $fails = @($u.Sync.Failed).Count
            $msg = '{0} change(s) turned off. Restart your PC to finish.' -f [int]$u.Sync.Ok
            if ($fails) { $msg += " $fails couldn't be undone; System Restore can roll back the rest." }
            & $show 'ok' 'RGF21 changes undone' $msg
            $ui.UndoBtn.IsEnabled = $false
        })
        $t.Start()
    })
    $ui.RestoreLink.Add_Click({ try { Start-Process "$env:SystemRoot\System32\rstrui.exe" } catch { } })
    $ui.StatusLink.Add_Click({ try { Start-Process 'https://rgf21.com/support' } catch { } })
    $ui.QuitLink.Add_Click({ $w.Close() })
    $w.Add_ContentRendered({
        $st.Shown = $true
        if ($st.Early) { $r = $st.Early; $st.Early = $null; & $st.OnResult $r }
        elseif (-not $st.Fetch) { & $startFetch }
    })
    & $show 'busy' 'Loading RGF21' 'Getting your tweaks from rgf21.com...'
    [void]$w.ShowDialog()
}
function Brush2([string]$Hex) { [Windows.Media.BrushConverter]::new().ConvertFromString($Hex) }

if (-not $FreePackUrl) { [void][Windows.MessageBox]::Show('This copy of RGF21 has no server address. Download it again from rgf21.com.', 'RGF21'); return }
Start-PremiumCheck -Early   # 4.4.3: ask the bot about Premium while the tweaks download (answer used once the window is up)
Show-FreePackLoader
if (-not $script:FreePack) { return }   # quit, offline or signed out: the main window never opens without the pack
$script:EngineText = $Engine.ToString() + "`n" + $script:FreePack.Engine
# 4.4.3: the app's own engine is already parsed ($Engine): only the free pack's code is parsed here.
. $Engine
. ([scriptblock]::Create([string]$script:FreePack.Engine))

$hp = Get-HwProbe   # 4.4.3: read on a background thread while the app started (same queries)
$gpuList = @(if ($hp.GpusOk) { $hp.Gpus } else { Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue })
$cpuMfr = $(if ($hp.CpuOk) { [string]$hp.CpuMfr } else { [string](@(Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue) | Select-Object -First 1).Manufacturer })
$CpuVendor = switch -Regex ($cpuMfr) { 'Intel' { 'Intel' } 'AMD' { 'AMD' } default { '' } }
$HasNvidia = [bool]($gpuList | Where-Object Name -match 'NVIDIA')
$HasAmd = [bool]($gpuList | Where-Object { Test-AmdGpu $_ })
$HasFortnite = Test-Path -LiteralPath $fortniteIni
$IsLaptop = $(if ($hp.BatteryOk) { [int]$hp.Battery -gt 0 } else { ([int]@(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue).Count -gt 0) })
$script:Tweaks = Select-PcTweaks @(Get-Tweaks)   # free tweaks; Premium ones are added when the pack loads
$script:UndoCacheDirty = $true   # revert-only list for offline undo (encrypted for this Windows user): written in the background after the first PC check
$script:FnValueDefs = @()   # Fortnite values come with the Premium pack
$ErrorActionPreference = 'Continue'   # the engine sets Stop; the window must never die on a stray error

$InstallItems =@(Get-InstallItems | Where-Object { $_.Needs -ne 'NVIDIA' -or $HasNvidia })
$TweakCount = @($Tweaks | Where-Object { $_.Kind -ne 'startup' -and $_.Section -ne 'Retired' }).Count

# Every page belongs to one sidebar group (Tab); the sidebar lists the pages of each group under a
# small header, in this order (4.4.2: regrouped - Home, Performance, Games, Network, Windows, Apps, More).
# Page Ids never change: tweak Cat, saved state and presets all use them.
$Pages = @(
    @{ Id = 'Overview';       Type = 'overview';    Glyph = 0xE80F; Title = 'Overview';                  Tab = 'Overview';     Pill = 'Overview';        Desc = 'Your PC at a glance: how much is tuned, health checks and hardware.' }
    @{ Id = 'Presets';        Type = 'presets';     Glyph = 0xEC4A; Title = 'Presets';                   Tab = 'Overview';     Pill = 'Presets';         Premium = $true; Desc = 'Ready-made bundles for different goals - Safe starter, Balanced, Max FPS and Privacy - that you can compare and apply in one click.' }
    @{ Id = 'Benchmark';      Type = 'benchmark';   Glyph = 0xE916; Title = 'Benchmark';                 Tab = 'Overview';     Pill = 'Benchmark';       Desc = 'Measure how snappy your PC is - timer precision, responsiveness and CPU speed - before and after tuning, and see the difference.' }
    @{ Id = 'Gaming';         Type = 'tweaks';      Glyph = 0xE7FC; Title = 'Game essentials';           Tab = 'Performance';  Pill = 'Essentials';      Desc = 'The core switches that give games priority and lower latency on your GPU.' }
    @{ Id = 'GPU';            Type = 'gpu';         Glyph = 0xE7F4; Title = 'Graphics card';             Tab = 'Performance';  Pill = 'GPU';             Premium = $true; Desc = 'Driver tweaks for your graphics card. Pick NVIDIA or AMD.' }
    @{ Id = 'NVIDIA';         Type = 'nvidia';      Glyph = 0xE7F4; Title = 'Graphics card';             Tab = 'Performance';  Pill = 'GPU';             Premium = $true; Hidden = $true; Desc = 'A low-latency driver profile and a safe NVIDIA debloat: telemetry and update helpers off, while the driver''s display service, power states and scheduling stay as NVIDIA ships them.' }
    @{ Id = 'AMD';            Type = 'amd';         Glyph = 0xE950; Title = 'Graphics card';             Tab = 'Performance';  Pill = 'GPU';             Premium = $true; Hidden = $true; Desc = 'Advanced Radeon driver tweaks: lower latency, steady clocks and a stripped-down Radeon Software. Most need a restart.' }
    @{ Id = 'Interrupts';     Type = 'tweaks';      Glyph = 0xE9D9; Title = 'MSI and interrupts';        Tab = 'Performance';  Pill = 'MSI & IRQ';       Premium = $true; Desc = 'Which CPU core handles your graphics card, your mouse and keyboard USB and your network card, and whether they use MSI interrupts. Advanced: run the Benchmark before and after, and turn a switch off again if anything stutters.' }
    @{ Id = 'Power';          Type = 'tweaks';      Glyph = 0xE945; Title = 'Power';                     Tab = 'Performance';  Pill = 'Power';           Premium = $true; Desc = 'The RGF21 Ultimate Performance plan, and the power saving that adds latency.' }
    @{ Id = 'LaptopPower';    Type = 'laptoppower'; Glyph = 0xE859; Title = 'Battery and heat';          Tab = 'Performance';  Pill = 'Battery';         Premium = $true; Desc = 'Switch the Windows Power Mode to trade speed against heat, fan noise and battery life. Instant and reversible.' }
    @{ Id = 'Input';          Type = 'tweaks';      Glyph = 0xE962; Title = 'Mouse and keyboard';        Tab = 'Performance';  Pill = 'Mouse & keys';    Premium = $true; Desc = 'Raw mouse movement and no accidental pop-ups or sleeping devices.' }
    @{ Id = 'Audio';          Type = 'tweaks';      Glyph = 0xE767; Title = 'Sound';                     Tab = 'Performance';  Pill = 'Sound';           Desc = 'Less delay and no crackle: Windows sound processing, call ducking and sound devices that sleep. Plus a quick check of your output device.' }
    @{ Id = 'Responsiveness'; Type = 'tweaks';      Glyph = 0xEC4A; Title = 'Responsiveness';            Tab = 'Performance';  Pill = 'Snappiness';      Premium = $true; Desc = 'Make Windows feel snappier and keep background apps out of the way.' }
    @{ Id = 'Memory';         Type = 'memory';      Glyph = 0xE9F5; Title = 'Memory (RAM)';              Tab = 'Performance';  Pill = 'Memory';          Desc = 'Clean the standby list now, or let a tiny background service do it only when free memory runs low (Premium). Helps against stutter on PCs with 8-16 GB; it is not an FPS booster.' }
    @{ Id = 'Fortnite';       Type = 'fortnite';    Glyph = 0xE7FC; Title = 'Game profiles';             Tab = 'Games';        Pill = 'Game Profiles';   Premium = $true; Desc = 'One-click best-performance profiles for the supported games installed on this PC (Fortnite, ROB RUN), a Play button, and every Fortnite setting.' }
    @{ Id = 'Profiles';       Type = 'profiles';    Glyph = 0xE7FC; Title = 'Game settings';             Tab = 'Games';        Pill = 'Game settings';   Premium = $true; Desc = 'Curated competitive settings for popular games - Valorant, CS2, Apex, Overwatch 2, Warzone and more - that you apply in each game''s own menu.' }
    @{ Id = 'GameGpu';        Type = 'gamegpu';     Glyph = 0xE7F4; Title = 'GPU per game';              Tab = 'Games';        Pill = 'GPU per game';    Premium = $true; Desc = 'On a laptop with two graphics chips, force each game onto the fast dedicated card instead of the slow built-in one.' }
    @{ Id = 'GameSession';    Type = 'session';     Glyph = 0xE769; Title = 'Game session';              Tab = 'Games';        Pill = 'Session';         Premium = $true; Desc = 'Freeze the background apps you choose while you play, then bring them back exactly as they were when you stop.' }
    @{ Id = 'Discord';        Type = 'discord';     Glyph = 0xE8BD; Title = 'Discord';                   Tab = 'Games';        Pill = 'Discord';         Premium = $true; Desc = 'Make Discord lighter while you play: less GPU and CPU use, no leftover junk.' }
    @{ Id = 'Network';        Type = 'tweaks';      Glyph = 0xE839; Title = 'Network tweaks';            Tab = 'Network';      Pill = 'Tweaks';          Premium = $true; Desc = 'Lower and steadier ping: network card, packet size and traffic priority.' }
    @{ Id = 'Dns';            Type = 'dns';         Glyph = 0xE774; Title = 'DNS';                       Tab = 'Network';      Pill = 'DNS';             Desc = 'Pick the DNS your PC uses - Cloudflare, Google, Quad9, AdGuard, OpenDNS or automatic - test which answers fastest, and put your old one back any time.' }
    @{ Id = 'Connection';     Type = 'nettest';     Glyph = 0xEC05; Title = 'Connection test';           Tab = 'Network';      Pill = 'Connection test'; Desc = 'Ping, jitter and packet loss to your router, the internet and game-server data centers, plus a check for lag spikes when your line is busy.' }
    @{ Id = 'System';         Type = 'tweaks';      Glyph = 0xE950; Title = 'System';                    Tab = 'Windows';      Pill = 'System';          Premium = $true; Desc = 'Deeper Windows settings: updates, memory, file system and Defender.' }
    @{ Id = 'Services';       Type = 'tweaks';      Glyph = 0xE9F5; Title = 'Services';                  Tab = 'Windows';      Pill = 'Services';        Premium = $true; Desc = 'Windows services a gaming PC doesn''t need. On = Disabled. Most only start when needed, so this mainly stops them waking up in the background.' }
    @{ Id = 'Privacy';        Type = 'tweaks';      Glyph = 0xEA18; Title = 'Privacy';                   Tab = 'Windows';      Pill = 'Privacy';         Desc = 'Stop Windows collecting and sending data about how you use your PC.' }
    @{ Id = 'Ads';            Type = 'tweaks';      Glyph = 0xE733; Title = 'Ads and Start';             Tab = 'Windows';      Pill = 'Ads & Start';     Desc = 'Remove ads, suggestions, Bing, Widgets, Copilot and Recall from Windows.' }
    @{ Id = 'Startup';        Type = 'tweaks';      Glyph = 0xE7B5; Title = 'Startup apps';              Tab = 'Windows';      Pill = 'Startup';         Premium = $true; Desc = 'Choose which apps start with Windows. On = starts with Windows. The same switches as Task Manager > Startup apps.' }
    @{ Id = 'Install';        Type = 'install';     Glyph = 0xE896; Title = 'Install apps';              Tab = 'Apps';         Pill = 'Install';         Desc = 'Install the runtimes games need (Visual C++, DirectX, .NET) plus launchers and tools, straight from winget.' }
    @{ Id = 'Debloat';        Type = 'debloat';     Glyph = 0xE74D; Title = 'Remove apps';               Tab = 'Apps';         Pill = 'Remove apps';     Premium = $true; Desc = 'A built-in uninstaller: search every app on this PC and remove it, and clear out the preinstalled Windows bloat in one click.' }
    @{ Id = 'Drivers';        Type = 'drivers';     Glyph = 0xE950; Title = 'Drivers';                   Tab = 'Apps';         Pill = 'Drivers';         Desc = 'See your graphics, network and device drivers, how old they are, and open the official place to update them. To remove an old graphics driver and put a clean new one on, use Clean driver install.' }
    @{ Id = 'GpuClean';       Type = 'gpuclean';    Glyph = 0xE895; Title = 'Clean driver install';      Tab = 'Apps';         Pill = 'Clean driver';    Desc = 'Remove your old graphics driver and install a clean new one without the extras (no GeForce Experience, NVIDIA App or telemetry). Everything is checked first, a restore point is made, and a restart finishes it.' }
    @{ Id = 'Restore';        Type = 'restore';     Glyph = 0xE81C; Title = 'Restore points';            Tab = 'More';         Pill = 'Restore';         Premium = $true; Desc = 'Put Windows back the way it was at an earlier point. Restoring undoes settings, drivers and programs changed since then and restarts your PC; your own files are not touched.' }
    @{ Id = 'Tools';          Type = 'tools';       Glyph = 0xE90F; Title = 'Tools';                     Tab = 'More';         Pill = 'Tools';           Premium = $true; Desc = 'One-click maintenance, restore points and profiles.' }
    @{ Id = 'Settings';       Type = 'settings';    Glyph = 0xE713; Title = 'Settings';                  Tab = 'More';         Pill = 'Settings';        Desc = 'App settings: automatic bug reports and privacy.' }
    @{ Id = 'Activate';       Type = 'activate';    Glyph = 0xE785; Title = 'Premium';                   Tab = 'More';         Pill = 'Premium';         Desc = 'Unlock every page: Premium turns on automatically when your Discord account has it, or enter a license key. Check your status here.' }
)
# Game Profiles (the old Fortnite page) always shows: it lists the supported games installed here.
$Pages = @($Pages | Where-Object { $_.Type -ne 'laptoppower' -or $IsLaptop })
# Pages made of switches: they get counts, a dot for pending changes and the preset buttons.
$SwitchPages = 'tweaks', 'discord', 'nvidia', 'amd', 'fortnite'

# The sidebar groups, in order. Each gathers the pages whose Tab matches.
$Tabs = @(
    @{ Id = 'Overview';    Title = 'Home';        Glyph = 0xE80F }
    @{ Id = 'Performance'; Title = 'Performance'; Glyph = 0xEC4A }
    @{ Id = 'Games';       Title = 'Games';       Glyph = 0xE7FC }
    @{ Id = 'Network';     Title = 'Network';     Glyph = 0xE839 }
    @{ Id = 'Windows';     Title = 'Windows';     Glyph = 0xE770 }
    @{ Id = 'Apps';        Title = 'Apps';        Glyph = 0xE896 }
    @{ Id = 'More';        Title = 'More';        Glyph = 0xE712; Bottom = $true }
)
$script:TabNav   = @{}   # tab id -> its sidebar controls
$script:TabChild = @{}   # tab id -> the page last shown in it
$script:NavSyncing = $false

$ToolList = @(
    @{ Glyph = 0xE81C; Title = 'Create a restore point'; Button = 'Create'; Action = 'restore-point'
       Desc = 'Save a snapshot of your Windows settings that System Restore can go back to.' }
    @{ Glyph = 0xE74D; Title = 'Clean temporary files'; Button = 'Clean'; Action = 'clean-temp'; Confirm = 'Delete temporary files, old Windows Update downloads, crash dumps and error reports older than a day?'
       Desc = 'Temp folders, old Windows Update downloads, crash dumps and error reports older than a day. Your own files and game shader caches are never touched.' }
    @{ Glyph = 0xEC05; Title = 'Test my connection'; Button = 'Open'; Ui = 'goto-connection'
       Desc = 'Ping, jitter and packet loss to game-server data centers, and a check for lag spikes when your line is busy.' }
    @{ Glyph = 0xE968; Title = 'Flush DNS cache'; Button = 'Flush'; Action = 'flush-dns'
       Desc = 'Forgets saved website and server addresses. Helps when a site or game server won''t connect after it moved.' }
    @{ Glyph = 0xE72C; Title = 'Restart Explorer'; Button = 'Restart'; Action = 'restart-explorer'
       Desc = 'Restarts the taskbar, Start menu and File Explorer. Fixes a stuck taskbar and applies some settings without signing out.' }
    @{ Glyph = 0xE777; Title = 'Go back to a restore point'; Button = 'Open'; Ui = 'goto-restore'
       Desc = 'See every restore point on this PC and put Windows back to one if something isn''t right.' }
    @{ Glyph = 0xE74E; Title = 'Export profile'; Button = 'Export'; Ui = 'export'
       Desc = 'Save all your switches to a file, so you can set this or another PC up the same way.' }
    @{ Glyph = 0xE8E5; Title = 'Import profile'; Button = 'Import'; Ui = 'import'
       Desc = 'Load switches from a profile file. You review them before anything is applied.' }
    @{ Glyph = 0xE9D9; Title = 'Check my PC again'; Button = 'Check'; Ui = 'recheck'
       Desc = 'Re-read every setting and run the health checks again.' }
    @{ Glyph = 0xE8B7; Title = 'Open activity log'; Button = 'Open'; Ui = 'open-log'
       Desc = 'Everything this app has changed, with dates and times.' }
    @{ Glyph = 0xE8BD; Title = 'Disconnect Discord'; Button = 'Disconnect'; Ui = 'discord-signout'
       Desc = 'Forget your Discord sign-in on this PC. The app closes, and you connect again next time you open it.' }
)

$xamlText = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="RGF21" Width="1320" Height="880" MinWidth="1100" MinHeight="700"
        WindowStartupLocation="CenterScreen" Background="#0A0A0C"
        FontFamily="Segoe UI Variable Text, Segoe UI" FontSize="13" Foreground="#ECECEF"
        TextOptions.TextFormattingMode="Ideal" TextOptions.TextRenderingMode="ClearType"
        UseLayoutRounding="True" SnapsToDevicePixels="True">
  <WindowChrome.WindowChrome>
    <WindowChrome CaptionHeight="52" ResizeBorderThickness="6" GlassFrameThickness="0" CornerRadius="0" UseAeroCaptionButtons="False"/>
  </WindowChrome.WindowChrome>

  <!-- Design tokens (crimson brand on near-black):
       bg #0A0A0C  sidebar #0E0E11  card #141418  card hover #1A1A1F  border #24242A  hairline #1C1C21
       accent #E0192B  accent light #FF5F6D  accent deep #A80F1E  text #ECECEF / #93939C / #64646D -->
  <Window.Resources>
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="10"/>
      <Setter Property="MinWidth" Value="10"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ScrollBar">
            <Track x:Name="PART_Track" IsDirectionReversed="True" Orientation="{TemplateBinding Orientation}">
              <Track.Thumb>
                <Thumb>
                  <Thumb.Template>
                    <ControlTemplate TargetType="Thumb">
                      <Border x:Name="T" CornerRadius="3" Margin="2" Background="#26262D"/>
                      <ControlTemplate.Triggers>
                        <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="T" Property="Background" Value="#3A3A43"/></Trigger>
                        <Trigger Property="IsDragging" Value="True"><Setter TargetName="T" Property="Background" Value="#4A4A54"/></Trigger>
                      </ControlTemplate.Triggers>
                    </ControlTemplate>
                  </Thumb.Template>
                </Thumb>
              </Track.Thumb>
            </Track>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style TargetType="ToolTip">
      <Setter Property="Background" Value="#1C1C21"/>
      <Setter Property="Foreground" Value="#ECECEF"/>
      <Setter Property="BorderBrush" Value="#2E2E35"/>
      <Setter Property="Padding" Value="10,7"/>
      <Setter Property="FontSize" Value="12"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ToolTip">
            <Border Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1"
                    CornerRadius="8" Padding="{TemplateBinding Padding}" MaxWidth="420">
              <ContentPresenter>
                <ContentPresenter.Resources>
                  <Style TargetType="TextBlock"><Setter Property="TextWrapping" Value="Wrap"/></Style>
                </ContentPresenter.Resources>
              </ContentPresenter>
            </Border>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Switch: 42x24 track, white thumb that slides over a crimson fill -->
    <Style x:Key="Toggle" TargetType="CheckBox">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="CheckBox">
            <Grid Width="42" Height="24" Background="Transparent">
              <Border x:Name="Track" CornerRadius="12" Background="#1C1C21" BorderBrush="#3A3A43" BorderThickness="1"/>
              <Ellipse x:Name="Thumb" Width="16" Height="16" Fill="#A1A1AA" HorizontalAlignment="Left" Margin="4,0,0,0">
                <Ellipse.RenderTransform>
                  <TranslateTransform X="0"/>
                </Ellipse.RenderTransform>
              </Ellipse>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Track" Property="BorderBrush" Value="#5A5A64"/>
                <Setter TargetName="Thumb" Property="Fill" Value="#D4D4DA"/>
              </Trigger>
              <Trigger Property="IsChecked" Value="True">
                <Trigger.EnterActions>
                  <BeginStoryboard>
                    <Storyboard>
                      <DoubleAnimation Storyboard.TargetName="Thumb" Storyboard.TargetProperty="(UIElement.RenderTransform).(TranslateTransform.X)" To="18" Duration="0:0:0.16">
                        <DoubleAnimation.EasingFunction><CubicEase EasingMode="EaseOut"/></DoubleAnimation.EasingFunction>
                      </DoubleAnimation>
                    </Storyboard>
                  </BeginStoryboard>
                </Trigger.EnterActions>
                <Trigger.ExitActions>
                  <BeginStoryboard>
                    <Storyboard>
                      <DoubleAnimation Storyboard.TargetName="Thumb" Storyboard.TargetProperty="(UIElement.RenderTransform).(TranslateTransform.X)" To="0" Duration="0:0:0.16">
                        <DoubleAnimation.EasingFunction><CubicEase EasingMode="EaseOut"/></DoubleAnimation.EasingFunction>
                      </DoubleAnimation>
                    </Storyboard>
                  </BeginStoryboard>
                </Trigger.ExitActions>
                <Setter TargetName="Track" Property="Background">
                  <Setter.Value>
                    <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
                      <GradientStop Color="#EA2536" Offset="0"/>
                      <GradientStop Color="#C8121F" Offset="1"/>
                    </LinearGradientBrush>
                  </Setter.Value>
                </Setter>
                <Setter TargetName="Track" Property="BorderBrush" Value="#F0465A"/>
                <Setter TargetName="Thumb" Property="Fill" Value="#FFFFFF"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.35"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <!-- Buttons: a white overlay (Hi) brightens on hover, so any background set from code still works -->
    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Foreground" Value="#ECECEF"/>
      <Setter Property="Background" Value="#19191E"/>
      <Setter Property="BorderBrush" Value="#2A2A31"/>
      <Setter Property="Height" Value="34"/>
      <Setter Property="Padding" Value="15,0"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Grid>
              <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                      BorderThickness="1" CornerRadius="9"/>
              <Border x:Name="Hi" Background="#FFFFFF" CornerRadius="9" Opacity="0" IsHitTestVisible="False"/>
              <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Hi" Property="Opacity" Value="0.06"/>
                <Setter TargetName="B" Property="BorderBrush" Value="#3C3C45"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Hi" Property="Opacity" Value="0"/>
                <Setter TargetName="B" Property="Opacity" Value="0.8"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="AccentBtn" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Background">
        <Setter.Value>
          <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
            <GradientStop Color="#EA2536" Offset="0"/>
            <GradientStop Color="#C3111F" Offset="1"/>
          </LinearGradientBrush>
        </Setter.Value>
      </Setter>
      <Setter Property="BorderBrush" Value="#F0465A"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Grid>
              <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                      BorderThickness="1" CornerRadius="9">
                <Border.Effect>
                  <DropShadowEffect Color="#E0192B" BlurRadius="16" ShadowDepth="0" Opacity="0.35"/>
                </Border.Effect>
              </Border>
              <Border x:Name="Hi" Background="#FFFFFF" CornerRadius="9" Opacity="0" IsHitTestVisible="False"/>
              <ContentPresenter Margin="{TemplateBinding Padding}" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Hi" Property="Opacity" Value="0.1"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="Hi" Property="Opacity" Value="0"/>
                <Setter TargetName="B" Property="Opacity" Value="0.82"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="GhostBtn" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="BorderBrush" Value="Transparent"/>
      <Setter Property="Foreground" Value="#B4B4BC"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="1" CornerRadius="9" Padding="{TemplateBinding Padding}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="B" Property="Background" Value="#1C1C21"/>
                <Setter TargetName="B" Property="BorderBrush" Value="#2A2A31"/>
                <Setter Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="B" Property="Background" Value="#16161A"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="LinkBtn" TargetType="Button">
      <Setter Property="Foreground" Value="#FF5F6D"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FontSize" Value="12.5"/>
      <Setter Property="FontWeight" Value="Medium"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border Background="Transparent" Padding="{TemplateBinding Padding}">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter Property="Foreground" Value="#FFB1B7"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False">
                <Setter Property="Opacity" Value="0.4"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="CaptionBtn" TargetType="Button">
      <Setter Property="Width" Value="46"/>
      <Setter Property="Height" Value="52"/>
      <Setter Property="Foreground" Value="#A1A1AA"/>
      <Setter Property="Background" Value="Transparent"/>
      <Setter Property="FontFamily" Value="Segoe Fluent Icons, Segoe MDL2 Assets"/>
      <Setter Property="FontSize" Value="10"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" Background="{TemplateBinding Background}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="B" Property="Background" Value="#1C1C21"/>
                <Setter Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="B" Property="Background" Value="#29292F"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="CloseBtn" TargetType="Button" BasedOn="{StaticResource CaptionBtn}">
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="Button">
            <Border x:Name="B" Background="{TemplateBinding Background}">
              <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="B" Property="Background" Value="#C42B1C"/>
                <Setter Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
              <Trigger Property="IsPressed" Value="True">
                <Setter TargetName="B" Property="Background" Value="#A3261A"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Search" TargetType="TextBox">
      <Setter Property="Background" Value="#141417"/>
      <Setter Property="Foreground" Value="#ECECEF"/>
      <Setter Property="BorderBrush" Value="#26262C"/>
      <Setter Property="CaretBrush" Value="#ECECEF"/>
      <Setter Property="Height" Value="32"/>
      <Setter Property="Padding" Value="34,0,64,0"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="TextBox">
            <Border x:Name="B" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}"
                    BorderThickness="1" CornerRadius="10">
              <ScrollViewer x:Name="PART_ContentHost" Margin="{TemplateBinding Padding}" VerticalAlignment="Center"/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="B" Property="BorderBrush" Value="#36363E"/>
              </Trigger>
              <Trigger Property="IsKeyboardFocused" Value="True">
                <Setter TargetName="B" Property="BorderBrush" Value="#E0192B"/>
                <Setter TargetName="B" Property="Background" Value="#101013"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="NavItem" TargetType="ListBoxItem">
      <Setter Property="Foreground" Value="#A9A9B2"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="HorizontalContentAlignment" Value="Stretch"/>
      <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ListBoxItem">
            <Grid>
              <Border x:Name="Bd" Background="Transparent" BorderBrush="Transparent" BorderThickness="1" CornerRadius="9" Padding="12,8" Margin="0,1">
                <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}"/>
              </Border>
              <Border x:Name="Bar" Width="3" Height="16" CornerRadius="1.5" Background="#E0192B"
                      HorizontalAlignment="Left" Margin="0,0,0,0" Visibility="Collapsed"/>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsMouseOver" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="#16161A"/>
                <Setter Property="Foreground" Value="#ECECEF"/>
              </Trigger>
              <Trigger Property="IsSelected" Value="True">
                <Setter TargetName="Bd" Property="Background" Value="#1A0E11"/>
                <Setter TargetName="Bd" Property="BorderBrush" Value="#2E1418"/>
                <Setter TargetName="Bar" Property="Visibility" Value="Visible"/>
                <Setter Property="Foreground" Value="#FFFFFF"/>
              </Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="NavHeader" TargetType="ListBoxItem">
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="IsHitTestVisible" Value="False"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ListBoxItem">
            <ContentPresenter Margin="13,18,0,6"/>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>

    <Style x:Key="Progress" TargetType="ProgressBar">
      <Setter Property="Height" Value="4"/>
      <Setter Property="Foreground" Value="#E62334"/>
      <Setter Property="Background" Value="#1C1C21"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ProgressBar">
            <Grid>
              <Border x:Name="PART_Track" Background="{TemplateBinding Background}" CornerRadius="2"/>
              <Border x:Name="PART_Indicator" Background="{TemplateBinding Foreground}" CornerRadius="2" HorizontalAlignment="Left"/>
            </Grid>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="ComboItem" TargetType="ComboBoxItem">
      <Setter Property="Foreground" Value="#ECECEF"/>
      <Setter Property="Padding" Value="10,6,10,6"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBoxItem">
            <Border x:Name="Bd" Background="Transparent" CornerRadius="6" Padding="{TemplateBinding Padding}">
              <ContentPresenter/>
            </Border>
            <ControlTemplate.Triggers>
              <Trigger Property="IsSelected" Value="True"><Setter TargetName="Bd" Property="Background" Value="#47161D"/></Trigger>
              <Trigger Property="IsHighlighted" Value="True"><Setter TargetName="Bd" Property="Background" Value="#2A2A30"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
    <Style x:Key="Combo" TargetType="ComboBox">
      <Setter Property="Foreground" Value="#ECECEF"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="Height" Value="34"/>
      <Setter Property="ItemContainerStyle" Value="{StaticResource ComboItem}"/>
      <Setter Property="Template">
        <Setter.Value>
          <ControlTemplate TargetType="ComboBox">
            <Grid>
              <ToggleButton Focusable="False" ClickMode="Press" IsChecked="{Binding IsDropDownOpen, Mode=TwoWay, RelativeSource={RelativeSource TemplatedParent}}">
                <ToggleButton.Template>
                  <ControlTemplate TargetType="ToggleButton">
                    <Border x:Name="Bd" Background="#19191E" BorderBrush="#2A2A31" BorderThickness="1" CornerRadius="9">
                      <TextBlock Text="&#xE70D;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="10" Foreground="#96969F"
                                 HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,11,0"/>
                    </Border>
                    <ControlTemplate.Triggers>
                      <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="Bd" Property="BorderBrush" Value="#4D4D57"/></Trigger>
                    </ControlTemplate.Triggers>
                  </ControlTemplate>
                </ToggleButton.Template>
              </ToggleButton>
              <ContentPresenter x:Name="Shown" IsHitTestVisible="False" Margin="12,0,30,0" VerticalAlignment="Center"
                                Content="{TemplateBinding SelectionBoxItem}" ContentTemplate="{TemplateBinding SelectionBoxItemTemplate}"/>
              <TextBox x:Name="PART_EditableTextBox" Visibility="Collapsed" Background="Transparent" BorderThickness="0" Foreground="#ECECEF"
                       CaretBrush="#ECECEF" SelectionBrush="#E0192B" Margin="9,0,30,0" VerticalAlignment="Center" IsReadOnly="{TemplateBinding IsReadOnly}"/>
              <Popup x:Name="PART_Popup" Placement="Bottom" IsOpen="{TemplateBinding IsDropDownOpen}" AllowsTransparency="True" Focusable="False" PopupAnimation="Fade">
                <Border Background="#17171B" BorderBrush="#2A2A31" BorderThickness="1" CornerRadius="10" Margin="0,4,0,0" Padding="4" MaxHeight="320"
                        MinWidth="{Binding ActualWidth, RelativeSource={RelativeSource TemplatedParent}}">
                  <ScrollViewer VerticalScrollBarVisibility="Auto"><ItemsPresenter/></ScrollViewer>
                </Border>
              </Popup>
            </Grid>
            <ControlTemplate.Triggers>
              <Trigger Property="IsEditable" Value="True">
                <Setter TargetName="PART_EditableTextBox" Property="Visibility" Value="Visible"/>
                <Setter TargetName="Shown" Property="Visibility" Value="Hidden"/>
              </Trigger>
              <Trigger Property="IsEnabled" Value="False"><Setter Property="Opacity" Value="0.5"/></Trigger>
            </ControlTemplate.Triggers>
          </ControlTemplate>
        </Setter.Value>
      </Setter>
    </Style>
  </Window.Resources>

  <Border x:Name="Frame" Background="#0A0A0C">
    <Grid>
      <Grid.RowDefinitions>
        <RowDefinition Height="52"/>
        <RowDefinition/>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="30"/>
      </Grid.RowDefinitions>

      <!-- Title bar: the brand sits on the sidebar colour, the plan badge and window buttons on the right -->
      <Grid>
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="264"/>
          <ColumnDefinition/>
          <ColumnDefinition Width="Auto"/>
        </Grid.ColumnDefinitions>
        <Border Background="#0E0E11" BorderBrush="#1C1C21" BorderThickness="0,0,1,1"/>
        <Border Grid.Column="1" Grid.ColumnSpan="2" BorderBrush="#1C1C21" BorderThickness="0,0,0,1"/>
        <StackPanel Orientation="Horizontal" VerticalAlignment="Center" Margin="20,0,0,0">
          <!-- The RGF21 logo already shows the name, so no wordmark next to it (one logo everywhere). -->
          <Image x:Name="TitleLogo" Width="38" Height="38" RenderOptions.BitmapScalingMode="HighQuality" VerticalAlignment="Center" ToolTip="RGF21"/>
          <Border Background="#17171B" BorderBrush="#26262D" BorderThickness="1" CornerRadius="6" Padding="6,1,6,2" Margin="10,1,0,0" VerticalAlignment="Center">
            <TextBlock x:Name="VersionText" FontSize="10.5" Foreground="#8C8C95" FontWeight="SemiBold"/>
          </Border>
        </StackPanel>
        <Grid Grid.Column="1" Width="460" HorizontalAlignment="Center" VerticalAlignment="Center" WindowChrome.IsHitTestVisibleInChrome="True" Visibility="Collapsed">
          <TextBox x:Name="SearchBox" Style="{StaticResource Search}"/>
          <TextBlock Text="&#xE721;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" Foreground="#64646D"
                     IsHitTestVisible="False" Margin="12,0,0,0" VerticalAlignment="Center"/>
          <TextBlock x:Name="SearchHint" IsHitTestVisible="False" Foreground="#5F5F68" Margin="35,0,0,0" VerticalAlignment="Center"/>
          <Border IsHitTestVisible="False" HorizontalAlignment="Right" VerticalAlignment="Center" Margin="0,0,8,0"
                  Background="#1F1F24" BorderBrush="#2E2E35" BorderThickness="1" CornerRadius="5" Padding="6,1,6,2">
            <TextBlock Text="Ctrl+F" FontSize="10.5" Foreground="#84848D"/>
          </Border>
        </Grid>
        <StackPanel Grid.Column="2" Orientation="Horizontal">
          <!-- Plan badge: FREE, or PREMIUM with the time left. Click opens the Premium page. -->
          <Border x:Name="TierBadge" CornerRadius="13" Height="28" Padding="11,0,12,0" Margin="0,0,14,0" VerticalAlignment="Center"
                  Background="#17171B" BorderBrush="#2A2A31" BorderThickness="1" Cursor="Hand"
                  WindowChrome.IsHitTestVisibleInChrome="True" ToolTip="Your plan - click to open Premium">
            <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
              <Ellipse x:Name="TierDot" Width="7" Height="7" Fill="#64646D" VerticalAlignment="Center" Margin="0,0,8,0"/>
              <TextBlock x:Name="TierText" Text="FREE" FontSize="11" FontWeight="Bold" Foreground="#A1A1AA" VerticalAlignment="Center"/>
              <TextBlock x:Name="TierSub" FontSize="11.5" Foreground="#8C8C95" Margin="8,0,0,0" VerticalAlignment="Center"/>
            </StackPanel>
          </Border>
          <Button x:Name="MinBtn" Style="{StaticResource CaptionBtn}" Content="&#xE921;" ToolTip="Minimize"/>
          <Button x:Name="MaxBtn" Style="{StaticResource CaptionBtn}" Content="&#xE922;" ToolTip="Maximize"/>
          <Button x:Name="CloseBtn" Style="{StaticResource CloseBtn}" Content="&#xE8BB;" ToolTip="Close"/>
        </StackPanel>
      </Grid>

      <!-- Body -->
      <Grid Grid.Row="1">
        <Grid.ColumnDefinitions>
          <ColumnDefinition Width="264"/>
          <ColumnDefinition/>
        </Grid.ColumnDefinitions>

        <!-- Sidebar -->
        <Border Background="#0E0E11" BorderBrush="#1C1C21" BorderThickness="0,0,1,0">
          <DockPanel Margin="12,6,12,14">
            <StackPanel DockPanel.Dock="Bottom">
              <Border x:Name="RestartBanner" Visibility="Collapsed" Background="#2A1115" BorderBrush="#5C1B24"
                      BorderThickness="1" CornerRadius="12" Padding="14,12" Margin="0,0,0,10">
                <StackPanel>
                  <TextBlock x:Name="RestartText" TextWrapping="Wrap" Foreground="#FFD5D8"/>
                  <Button x:Name="RestartBtn" Content="Restart now" Style="{StaticResource AccentBtn}"
                          Margin="0,10,0,0" HorizontalAlignment="Left" Height="30"/>
                </StackPanel>
              </Border>
              <!-- Plan card: Premium with the days left and a meter, or a Get Premium prompt -->
              <Border x:Name="PlanCard" CornerRadius="12" Padding="14,12,12,12" Margin="0,0,0,8" BorderThickness="1"
                      BorderBrush="#3A161C" Cursor="Hand" ToolTip="Open Premium">
                <Border.Background>
                  <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                    <GradientStop Color="#2A0F14" Offset="0"/>
                    <GradientStop Color="#141417" Offset="1"/>
                  </LinearGradientBrush>
                </Border.Background>
                <StackPanel>
                  <Grid>
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="Auto"/>
                      <ColumnDefinition/>
                      <ColumnDefinition Width="Auto"/>
                    </Grid.ColumnDefinitions>
                    <Border Width="30" Height="30" CornerRadius="9" VerticalAlignment="Center">
                      <Border.Background>
                        <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                          <GradientStop Color="#F0303F" Offset="0"/>
                          <GradientStop Color="#A80F1E" Offset="1"/>
                        </LinearGradientBrush>
                      </Border.Background>
                      <TextBlock x:Name="PlanIcon" Text="&#xE734;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="14"
                                 Foreground="#FFFFFF" HorizontalAlignment="Center" VerticalAlignment="Center"/>
                    </Border>
                    <StackPanel Grid.Column="1" Margin="11,0,6,0" VerticalAlignment="Center">
                      <TextBlock x:Name="PlanTitle" Text="Free plan" FontSize="13" FontWeight="SemiBold" Foreground="#FFFFFF" TextTrimming="CharacterEllipsis"/>
                      <TextBlock x:Name="PlanSub" Text="Unlock every page" FontSize="11.5" Foreground="#B9A3A6" TextTrimming="CharacterEllipsis"/>
                    </StackPanel>
                    <TextBlock Grid.Column="2" Text="&#xE76C;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="10"
                               Foreground="#8C7A7D" VerticalAlignment="Center"/>
                  </Grid>
                  <Grid x:Name="PlanMeter" Height="4" Margin="0,11,0,1" Visibility="Collapsed">
                    <Grid.ColumnDefinitions>
                      <ColumnDefinition Width="0*"/>
                      <ColumnDefinition Width="1*"/>
                    </Grid.ColumnDefinitions>
                    <Border Grid.ColumnSpan="2" Background="#2E1A1E" CornerRadius="2"/>
                    <Border Background="#E0192B" CornerRadius="2"/>
                  </Grid>
                </StackPanel>
              </Border>
              <!-- Discord account that is signed in (4.2.2: the restore point switch moved to the Apply bar) -->
              <Border Background="#131316" BorderBrush="#222228" BorderThickness="1" CornerRadius="12" Padding="10,9">
                <Grid>
                  <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="Auto"/>
                    <ColumnDefinition/>
                    <ColumnDefinition Width="Auto"/>
                  </Grid.ColumnDefinitions>
                  <Grid Width="34" Height="34" VerticalAlignment="Center">
                    <Ellipse Fill="#5865F2"/>
                    <TextBlock x:Name="DiscordInitial" Foreground="#FFFFFF" FontWeight="SemiBold" FontSize="14"
                               HorizontalAlignment="Center" VerticalAlignment="Center"/>
                    <Ellipse x:Name="DiscordAvatar"/>
                    <Ellipse Width="11" Height="11" Fill="#23A55A" Stroke="#131316" StrokeThickness="2"
                             HorizontalAlignment="Right" VerticalAlignment="Bottom" Margin="0,0,-1,-1"/>
                  </Grid>
                  <StackPanel Grid.Column="1" Margin="10,0,6,0" VerticalAlignment="Center">
                    <TextBlock x:Name="DiscordDisplayName" FontSize="12.5" Foreground="#ECECEF" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
                    <TextBlock x:Name="DiscordUsername" FontSize="11.5" Foreground="#77777F" TextTrimming="CharacterEllipsis"/>
                  </StackPanel>
                  <Button x:Name="DiscordSignOutBtn" Grid.Column="2" Style="{StaticResource GhostBtn}" Width="30" Height="30" Padding="0"
                          VerticalAlignment="Center" ToolTip="Disconnect Discord"
                          FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="13" Content="&#xE7E8;"/>
                </Grid>
              </Border>
              <!-- 4.3.2: Help and About pages removed; support and the website are one click away here -->
              <Grid Margin="0,8,0,0">
                <Grid.ColumnDefinitions>
                  <ColumnDefinition/>
                  <ColumnDefinition/>
                  <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>
                <Button x:Name="SupportBtn" Style="{StaticResource GhostBtn}" Height="30" Padding="6,0" Margin="0,0,4,0"
                        ToolTip="Get help from staff: opens #open-a-ticket in our Discord">
                  <StackPanel Orientation="Horizontal">
                    <TextBlock Text="&#xE8F2;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12" VerticalAlignment="Center"/>
                    <TextBlock Text="Support" Margin="7,0,0,0" FontSize="12" VerticalAlignment="Center"/>
                  </StackPanel>
                </Button>
                <Button x:Name="SiteBtn" Grid.Column="1" Style="{StaticResource GhostBtn}" Height="30" Padding="6,0" Margin="0,0,4,0"
                        ToolTip="Open rgf21.com: your account, billing and downloads">
                  <StackPanel Orientation="Horizontal">
                    <TextBlock Text="&#xE774;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12" VerticalAlignment="Center"/>
                    <TextBlock Text="rgf21.com" Margin="7,0,0,0" FontSize="12" VerticalAlignment="Center"/>
                  </StackPanel>
                </Button>
                <Button x:Name="ReportBtn" Grid.Column="2" Style="{StaticResource GhostBtn}" Width="30" Height="30" Padding="0"
                        ToolTip="Save a support report to attach to your ticket (your name, PC name and IP address are removed)"
                        FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12" Content="&#xE9F9;"/>
              </Grid>
            </StackPanel>
            <ListBox x:Name="NavList" Background="Transparent" BorderThickness="0" Margin="0,4,0,10"
                     ScrollViewer.HorizontalScrollBarVisibility="Disabled"/>
          </DockPanel>
        </Border>

        <Grid Grid.Column="1">
          <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition/>
            <RowDefinition Height="Auto"/>
          </Grid.RowDefinitions>

          <!-- Ambient backdrop: one soft crimson glow in the top-right corner -->
          <Rectangle Grid.RowSpan="3" IsHitTestVisible="False">
            <Rectangle.Fill>
              <RadialGradientBrush Center="0.95,-0.08" GradientOrigin="0.95,-0.08" RadiusX="0.6" RadiusY="0.55">
                <GradientStop Color="#26E0192B" Offset="0"/>
                <GradientStop Color="#0AE0192B" Offset="0.5"/>
                <GradientStop Color="#00E0192B" Offset="1"/>
              </RadialGradientBrush>
            </Rectangle.Fill>
          </Rectangle>

          <!-- Page header -->
          <Grid Margin="40,30,40,22">
            <Grid.ColumnDefinitions>
              <ColumnDefinition Width="Auto"/>
              <ColumnDefinition/>
              <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>
            <Border Width="46" Height="46" CornerRadius="13" VerticalAlignment="Center" Margin="0,0,16,0"
                    Background="#1A0E11" BorderBrush="#3A161C" BorderThickness="1">
              <TextBlock x:Name="PageIcon" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="20"
                         Foreground="#FF5F6D" HorizontalAlignment="Center" VerticalAlignment="Center"/>
            </Border>
            <StackPanel Grid.Column="1" VerticalAlignment="Center">
              <TextBlock x:Name="PageTitle" FontSize="26" FontWeight="SemiBold" Foreground="#FFFFFF"
                         FontFamily="Segoe UI Variable Display, Segoe UI"/>
              <TextBlock x:Name="PageDesc" Foreground="#8C8C95" FontSize="13.5" Margin="0,3,0,0" TextWrapping="Wrap" MaxWidth="760" HorizontalAlignment="Left"/>
            </StackPanel>
            <StackPanel x:Name="HeaderActions" Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center" Margin="16,0,0,0"/>
          </Grid>

          <ScrollViewer Grid.Row="1" x:Name="ContentScroll" VerticalScrollBarVisibility="Auto" Padding="40,0,32,28">
            <StackPanel x:Name="ContentPanel"/>
          </ScrollViewer>

          <!-- Apply bar: a floating card above the content while changes are waiting -->
          <Border Grid.Row="2" x:Name="PendingBar" Visibility="Collapsed" Background="#151013" BorderBrush="#4A1A22"
                  BorderThickness="1" CornerRadius="14" Padding="16,12,14,12" Margin="32,4,32,16">
            <Border.Effect>
              <DropShadowEffect BlurRadius="30" ShadowDepth="0" Opacity="0.55" Color="#000000"/>
            </Border.Effect>
            <Grid>
              <Grid.ColumnDefinitions>
                <ColumnDefinition Width="Auto"/>
                <ColumnDefinition/>
                <ColumnDefinition Width="Auto"/>
              </Grid.ColumnDefinitions>
              <Border Width="34" Height="34" CornerRadius="10" Background="#E0192B" VerticalAlignment="Center">
                <TextBlock x:Name="PendingCount" Foreground="#FFFFFF" FontWeight="Bold" FontSize="13.5"
                           HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
              <StackPanel Grid.Column="1" Margin="14,0,16,0" VerticalAlignment="Center">
                <TextBlock x:Name="PendingTitle" Foreground="#FFFFFF" FontWeight="SemiBold" FontSize="13.5"/>
                <TextBlock x:Name="PendingSub" Foreground="#D89BA1" FontSize="12" TextTrimming="CharacterEllipsis"/>
              </StackPanel>
              <StackPanel Grid.Column="2" Orientation="Horizontal" VerticalAlignment="Center">
                <!-- Restore point switch (4.2.2: moved here from the sidebar; same behaviour, on by default) -->
                <Border x:Name="RestoreOpt" Background="#1C1316" BorderBrush="#3A1A20" BorderThickness="1" CornerRadius="10"
                        Padding="8,0,12,0" Height="36" Margin="0,0,10,0" VerticalAlignment="Center"
                        ToolTip="Makes a Windows restore point before changes to services, drivers, the power plan, or Moderate and Advanced tweaks. At most one a day; simple switches don't need one. To undo a single switch, turn it off and apply again. To roll back everything, click here with the right mouse button to open Windows System Restore.">
                  <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
                    <CheckBox x:Name="RestoreCheck" Style="{StaticResource Toggle}" IsChecked="True" VerticalAlignment="Center"/>
                    <TextBlock Text="Restore point first" Margin="8,0,0,0" FontSize="12" Foreground="#E3CBCF" VerticalAlignment="Center"/>
                  </StackPanel>
                </Border>
                <Button x:Name="DiscardBtn" Content="Discard" Style="{StaticResource GhostBtn}" Margin="0,0,8,0" ToolTip="Undo the switches you changed but haven't applied"/>
                <Button x:Name="ApplyBtn" Content="Apply changes" Style="{StaticResource AccentBtn}" MinWidth="150" Height="36" ToolTip="Apply your changes (Ctrl+S)"/>
              </StackPanel>
            </Grid>
          </Border>
        </Grid>
      </Grid>

      <!-- Activity log drawer -->
      <Border Grid.Row="2" x:Name="ActivityDrawer" Visibility="Collapsed" Height="180" Background="#070708"
              BorderBrush="#1C1C21" BorderThickness="0,1,0,0">
        <TextBox x:Name="LogBox" IsReadOnly="True" Background="Transparent" BorderThickness="0"
                 Foreground="#A1A1AA" FontFamily="Cascadia Mono, Consolas" FontSize="12" CaretBrush="#A1A1AA"
                 TextWrapping="Wrap" VerticalScrollBarVisibility="Auto" Padding="22,8,22,8"/>
      </Border>

      <!-- Status bar: version on the left, work progress on the right -->
      <Border Grid.Row="3" Background="#0E0E11" BorderBrush="#1C1C21" BorderThickness="0,1,0,0">
        <Grid Margin="20,0,16,0">
          <Grid.ColumnDefinitions>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition/>
            <ColumnDefinition Width="Auto"/>
            <ColumnDefinition Width="Auto"/>
          </Grid.ColumnDefinitions>
          <StackPanel Orientation="Horizontal" VerticalAlignment="Center">
            <Ellipse Width="6" Height="6" Fill="#23A55A" VerticalAlignment="Center" Margin="0,0,8,0"/>
            <TextBlock Text="RGF21" FontSize="11.5" Foreground="#8C8C95" VerticalAlignment="Center"/>
            <TextBlock x:Name="FooterVersion" Margin="6,0,0,0" FontSize="11.5" Foreground="#5A5A63" VerticalAlignment="Center"
                       ToolTip="RGF21 - Windows, tuned for games. rgf21.com. Live sensors: LibreHardwareMonitor (MPL 2.0). FPS capture: Intel PresentMon (MIT). Sign-in and payments: Discord and Stripe."/>
          </StackPanel>
          <ProgressBar x:Name="Progress" Grid.Column="2" Style="{StaticResource Progress}" Width="200" Margin="0,0,14,0"
                       Maximum="1" Value="0" Visibility="Collapsed" VerticalAlignment="Center"/>
          <TextBlock x:Name="StatusText" Grid.Column="3" Foreground="#84848D" FontSize="12" VerticalAlignment="Center"/>
        </Grid>
      </Border>

      <!-- Toasts, bottom-right; kept above the Apply bar and activity log by Update-ToastPosition -->
      <StackPanel x:Name="ToastHost" Grid.RowSpan="4" HorizontalAlignment="Right" VerticalAlignment="Bottom"
                  Margin="0,0,24,48" IsHitTestVisible="False"/>

      <!-- Startup intro: covers the window while it opens, then fades away (Hide-Intro) -->
      <Grid x:Name="IntroLayer" Grid.RowSpan="4" Background="#0A0A0C">
        <Rectangle IsHitTestVisible="False">
          <Rectangle.Fill>
            <RadialGradientBrush Center="0.5,0.46" GradientOrigin="0.5,0.46" RadiusX="0.42" RadiusY="0.5">
              <GradientStop Color="#38E0192B" Offset="0"/>
              <GradientStop Color="#0CE0192B" Offset="0.55"/>
              <GradientStop Color="#00E0192B" Offset="1"/>
            </RadialGradientBrush>
          </Rectangle.Fill>
        </Rectangle>
        <StackPanel x:Name="IntroContent" HorizontalAlignment="Center" VerticalAlignment="Center" RenderTransformOrigin="0.5,0.5">
          <StackPanel.RenderTransform><ScaleTransform x:Name="IntroScale" ScaleX="0.94" ScaleY="0.94"/></StackPanel.RenderTransform>
          <Grid Width="140" Height="140" HorizontalAlignment="Center">
            <!-- Two rings that spin in opposite directions around the logo -->
            <Ellipse x:Name="IntroRingA" StrokeThickness="2" RenderTransformOrigin="0.5,0.5" StrokeDashArray="18 10" StrokeDashCap="Round">
              <Ellipse.Stroke>
                <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
                  <GradientStop Color="#FFF23A4C" Offset="0"/>
                  <GradientStop Color="#00F23A4C" Offset="1"/>
                </LinearGradientBrush>
              </Ellipse.Stroke>
              <Ellipse.RenderTransform><RotateTransform x:Name="IntroSpinA"/></Ellipse.RenderTransform>
            </Ellipse>
            <Ellipse Margin="14" StrokeThickness="1" Stroke="#33F23A4C" RenderTransformOrigin="0.5,0.5" StrokeDashArray="2 6">
              <Ellipse.RenderTransform><RotateTransform x:Name="IntroSpinB"/></Ellipse.RenderTransform>
            </Ellipse>
            <Image x:Name="HeroLogo" Width="96" Height="96" RenderTransformOrigin="0.5,0.5" RenderOptions.BitmapScalingMode="HighQuality">
              <Image.RenderTransform><ScaleTransform x:Name="IntroPulse"/></Image.RenderTransform>
              <Image.Effect><DropShadowEffect Color="#E0192B" BlurRadius="40" ShadowDepth="0" Opacity="0.55"/></Image.Effect>
            </Image>
          </Grid>
          <TextBlock HorizontalAlignment="Center" FontSize="34" Margin="0,22,0,0" FontFamily="Segoe UI Variable Display, Segoe UI">
            <Run Text="RGF" FontWeight="Bold" Foreground="#FFFFFF"/><Run Text="21" FontWeight="Bold" Foreground="#FF5F6D"/>
          </TextBlock>
          <TextBlock Text="U L T R A   P E R F O R M A N C E" HorizontalAlignment="Center" FontSize="10.5" FontWeight="SemiBold"
                     Foreground="#8C8C95" Margin="0,6,0,0"/>
          <Grid Width="240" Height="3" Margin="0,30,0,0" ClipToBounds="True">
            <Border Background="#1E1E23" CornerRadius="1.5"/>
            <Border Width="90" CornerRadius="1.5" HorizontalAlignment="Left">
              <Border.Background>
                <LinearGradientBrush StartPoint="0,0" EndPoint="1,0">
                  <GradientStop Color="#00E0192B" Offset="0"/>
                  <GradientStop Color="#FFF23A4C" Offset="0.6"/>
                  <GradientStop Color="#00E0192B" Offset="1"/>
                </LinearGradientBrush>
              </Border.Background>
              <Border.RenderTransform><TranslateTransform x:Name="IntroSweep" X="-90"/></Border.RenderTransform>
            </Border>
          </Grid>
          <TextBlock x:Name="IntroText" HorizontalAlignment="Center" FontSize="12.5" Foreground="#A1A1AA" Margin="0,14,0,0"/>
        </StackPanel>
      </Grid>

      <!-- Review and results sheet (Show-ApplySheet / Show-ResultSheet) -->
      <Grid x:Name="SheetLayer" Grid.RowSpan="4" Visibility="Collapsed" Background="#CC050506">
        <Border x:Name="SheetCard" Width="640" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="0,24,0,24"
                BorderBrush="#2E2E35" BorderThickness="1" CornerRadius="20">
          <Border.Background>
            <LinearGradientBrush StartPoint="0,0" EndPoint="0,1">
              <GradientStop Color="#1C0E12" Offset="0"/>
              <GradientStop Color="#121215" Offset="0.4"/>
            </LinearGradientBrush>
          </Border.Background>
          <Border.Effect>
            <DropShadowEffect BlurRadius="60" ShadowDepth="0" Opacity="0.75" Color="#000000"/>
          </Border.Effect>
          <ScrollViewer x:Name="SheetScroll" VerticalScrollBarVisibility="Auto">
            <StackPanel x:Name="SheetBody" Margin="28,26,28,24"/>
          </ScrollViewer>
        </Border>
      </Grid>

      <!-- Setup guide (the step-by-step wizard for newcomers); its card is built in code -->
      <Grid x:Name="WizardLayer" Grid.RowSpan="4" Visibility="Collapsed" Background="#0A0A0C">
        <Rectangle IsHitTestVisible="False">
          <Rectangle.Fill>
            <RadialGradientBrush Center="0.5,0.4" GradientOrigin="0.5,0.4" RadiusX="0.5" RadiusY="0.6">
              <GradientStop Color="#30E0192B" Offset="0"/>
              <GradientStop Color="#00E0192B" Offset="0.7"/>
            </RadialGradientBrush>
          </Rectangle.Fill>
        </Rectangle>
        <ContentControl x:Name="WizardHost" HorizontalAlignment="Center" VerticalAlignment="Center"/>
      </Grid>

      <!-- Dialog -->
      <Grid x:Name="DialogLayer" Grid.RowSpan="4" Visibility="Collapsed" Background="#B8060709">
        <Border Width="500" HorizontalAlignment="Center" VerticalAlignment="Center" Background="#151518"
                BorderBrush="#2A2A31" BorderThickness="1" CornerRadius="16" Padding="28,24,28,22">
          <Border.Effect>
            <DropShadowEffect BlurRadius="40" ShadowDepth="0" Opacity="0.6" Color="#000000"/>
          </Border.Effect>
          <StackPanel>
            <TextBlock x:Name="DialogTitle" FontSize="18" FontWeight="SemiBold" Foreground="#FFFFFF" TextWrapping="Wrap"/>
            <ScrollViewer MaxHeight="360" VerticalScrollBarVisibility="Auto" Margin="0,10,0,0">
              <TextBlock x:Name="DialogText" TextWrapping="Wrap" Foreground="#B4B4BC" LineHeight="20"/>
            </ScrollViewer>
            <TextBox x:Name="DialogInput" Visibility="Collapsed" Margin="0,16,0,0" Height="42" FontSize="15"
                     Background="#0E0E11" Foreground="#ECECEF" CaretBrush="#ECECEF" BorderBrush="#2E2E35" BorderThickness="1"
                     Padding="13,0,13,0" VerticalContentAlignment="Center"/>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,22,0,0">
              <Button x:Name="DialogCancel" Content="Cancel" Style="{StaticResource GhostBtn}" Margin="0,0,8,0" MinWidth="96"/>
              <Button x:Name="DialogOk" Content="OK" Style="{StaticResource AccentBtn}" MinWidth="110"/>
            </StackPanel>
          </StackPanel>
        </Border>
      </Grid>
    </Grid>
  </Border>
</Window>
'@

[xml]$xaml = $xamlText
$window = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
try { Set-AppBackground $window 'Background' } catch { }
if ($AppIcon) { $window.Icon = $AppIcon }
foreach ($name in 'Frame', 'VersionText', 'SearchBox', 'SearchHint', 'MinBtn', 'MaxBtn', 'CloseBtn', 'RestartBanner', 'RestartText',
                  'RestartBtn', 'RestoreCheck', 'NavList', 'PageIcon', 'PageTitle', 'PageDesc', 'HeaderActions', 'ContentScroll',
                  'ContentPanel', 'PendingBar', 'PendingCount', 'PendingTitle', 'PendingSub', 'DiscardBtn', 'ApplyBtn',
                  'SupportBtn', 'SiteBtn', 'ReportBtn', 'RestoreOpt', 'ActivityDrawer', 'LogBox', 'FooterVersion', 'TierBadge', 'TierText', 'Progress', 'StatusText', 'ToastHost',
                  'DialogLayer', 'DialogTitle', 'DialogText', 'DialogInput', 'DialogCancel', 'DialogOk',
                  'DiscordInitial', 'DiscordAvatar', 'DiscordDisplayName', 'DiscordUsername', 'DiscordSignOutBtn',
                  'TierDot', 'TierSub', 'PlanCard', 'PlanIcon', 'PlanTitle', 'PlanSub', 'PlanMeter',
                  'IntroLayer', 'IntroContent', 'IntroScale', 'IntroSpinA', 'IntroSpinB', 'IntroPulse', 'IntroSweep', 'IntroText', 'SheetLayer', 'SheetCard', 'SheetScroll', 'SheetBody',
                  'WizardLayer', 'WizardHost') {
    Set-Variable -Name $name -Value $window.FindName($name)
}

# Discord profile, bottom-left. The first letter shows until the picture has downloaded,
# and stays if it can't be (offline).
$DiscordDisplayName.Text = $DiscordName
$DiscordUsername.Text = if ($DiscordUser.username) { "@$($DiscordUser.username)" } else { 'Discord' }
$DiscordInitial.Text = ([string]$DiscordName).Substring(0, [Math]::Min(1, ([string]$DiscordName).Length)).ToUpper()
$DiscordDisplayName.ToolTip = "Signed in with Discord as $DiscordName"
try {
    $avatar = New-Object Windows.Media.Imaging.BitmapImage
    $avatar.BeginInit()
    $avatar.UriSource = [Uri](Get-DiscordAvatarUrl $DiscordUser)
    $avatar.DecodePixelWidth = 72
    $avatar.EndInit()
    $DiscordAvatar.Fill = New-Object Windows.Media.ImageBrush $avatar
} catch { }
$DiscordSignOutBtn.Add_Click({ Invoke-Tool @{ Ui = 'discord-signout' } })

# --- Startup intro ---------------------------------------------------------------------------------
function New-Anim([double]$From, [double]$To, [int]$Ms, [switch]$Forever, [switch]$Bounce) {
    $a = New-Object Windows.Media.Animation.DoubleAnimation $From, $To, (New-Duration $Ms)
    if ($Forever) { $a.RepeatBehavior = [Windows.Media.Animation.RepeatBehavior]::Forever }
    if ($Bounce) { $a.AutoReverse = $true }
    $ease = New-Object Windows.Media.Animation.SineEase
    $ease.EasingMode = 'EaseInOut'
    if (-not $Forever -or $Bounce) { $a.EasingFunction = $ease }
    $a
}

function Start-Intro {
    $IntroText.Text = T "Welcome back, $DiscordName"
    $IntroSpinA.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, (New-Anim 0 360 2400 -Forever))
    $IntroSpinB.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, (New-Anim 360 0 6000 -Forever))
    $IntroPulse.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, (New-Anim 1 1.06 900 -Forever -Bounce))
    $IntroPulse.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, (New-Anim 1 1.06 900 -Forever -Bounce))
    $IntroSweep.BeginAnimation([Windows.Media.TranslateTransform]::XProperty, (New-Anim -90 240 1100 -Forever))
    $IntroContent.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim 0 1 500))
    $IntroScale.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, (New-Anim 0.94 1 600))
    $IntroScale.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, (New-Anim 0.94 1 600))
    $t = New-Object Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(800)
    $t.Add_Tick({ param($s) $s.Stop(); $IntroText.Text = T 'Loading your PC...' })
    $t.Start()
    # 4.4.3: the intro is a short welcome (0.45 s), no longer a wait: the tweak cards keep being built
    # in the background after it leaves, and any page that needs them finishes them first.
    $t2 = New-Object Windows.Threading.DispatcherTimer
    $t2.Interval = [TimeSpan]::FromMilliseconds(450)
    $t2.Add_Tick({
        param($s)
        $s.Stop(); Hide-Intro
    })
    $t2.Start()
}

function Hide-Intro {
    $IntroLayer.IsHitTestVisible = $false
    $IntroScale.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, (New-Anim 1 1.08 420))
    $IntroScale.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, (New-Anim 1 1.08 420))
    $fade = New-Anim 1 0 420
    $fade.Add_Completed({
        $IntroLayer.Visibility = 'Collapsed'
        foreach ($tr in $IntroSpinA, $IntroSpinB) { $tr.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, $null) }
        $IntroSweep.BeginAnimation([Windows.Media.TranslateTransform]::XProperty, $null)
        $IntroPulse.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, $null)
        $IntroPulse.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, $null)
    })
    $IntroLayer.BeginAnimation([Windows.UIElement]::OpacityProperty, $fade)
    Start-PageFade
    # First-time users land in the step-by-step setup guide; afterwards they go straight to the app.
    if (-not (Test-Path -LiteralPath $wizardFlag)) { Show-Wizard }
}
if ($AppIcon) { $window.Icon = $AppIcon }
Set-LogoImages

$script:State    = @{}      # tweak id -> $true / $false / $null (not available)
$script:Rec      = @{}      # tweak id -> recommended for this PC
$script:Details  = @{}      # tweak id -> what it changes
$script:Install  = @{}      # install item id -> installed bool
$script:NetTest  = $null    # last connection test result
$script:PackData = @{}       # results free-pack pages get back from the background job (Memory, DNS)
$script:Apps     = $null    # installed apps for the Remove apps (uninstaller) page
$script:DebloatFilter = ''  # the current search text on that page
$script:Nvidia   = $null    # what the NVIDIA page shows above its switches
$script:GameGpu  = $null    # per-game Windows GPU preference list (the Game GPU page)
$script:Hybrid   = $false   # this PC has two graphics chips (laptop-style)
$script:SessionActive = $false   # a gaming session is running (apps paused)
$script:SessionPaused = @()      # process ids currently suspended
$script:SessionByWatcher = $false # the auto-watcher started this session (so it may end it)
$script:ProfileSel = ''     # which game is selected on the Game settings (profiles) page
$script:BenchRunning = $false  # a benchmark run is in progress
$script:BenchSlot = ''      # 'before' or 'after' - which slot the running benchmark fills
$script:Fortnite = $null    # the same for the Fortnite page
$script:FnValues = @{}      # Fortnite value id -> @{ Value; Choices; Rec } as the file holds it
$script:FnChosen = @{}      # Fortnite value id -> the value picked, waiting to be applied
$script:ValueUi  = @{}      # Fortnite value id -> controls
$script:PendingValues = $null
$script:Report   = $null    # health checks and system info
$script:Ui       = @{}      # tweak id -> controls
$script:Nav      = @{}      # page id -> nav controls
$script:Busy     = $false
$script:Job      = $null
$script:Page     = 'Overview'
$script:SearchActive   = $false
$script:DialogAction   = $null
$script:PendingApply   = $null
$script:PendingTool    = $null
$script:PendingRestore = $null
$script:ForceClose     = $false
$script:LastJobMessage = ''
$script:Mon       = @{}      # live-monitor tile controls (CpuVal/CpuSub, GpuVal/GpuSub, RamVal/RamSub)
$script:MonProc   = $null    # the separate sensor process
$script:MonLive   = $null    # its last reading (live.json)
$script:MonWant   = ''       # what it was last told: '1' read, '0' idle, 'stop' exit
$script:MonUiTimer = $null   # UI timer that copies the reading onto the tiles
$script:CardsReady = $false  # tweak cards are built after the window shows (Start-CardBuild)
$iconFont = New-Object Windows.Media.FontFamily 'Segoe Fluent Icons, Segoe MDL2 Assets'
$monoFont = New-Object Windows.Media.FontFamily 'Cascadia Mono, Consolas'
$sync     = [hashtable]::Synchronized(@{})

$VersionText.Text = "v$AppVersion"
$FooterVersion.Text = "v$AppVersion"
# 4.3.2: sidebar footer links (replace the old Help and About pages)
$SupportTicketUrl = 'https://discord.com/channels/1565275272763277323/1572267673809715263'   # #open-a-ticket
if ($SupportBtn) { $SupportBtn.Add_Click({ try { Start-Process $SupportTicketUrl } catch { Open-CaliDiscord } }) }
if ($SiteBtn) { $SiteBtn.Add_Click({ Open-DriverLink 'https://rgf21.com' }) }
if ($ReportBtn) { $ReportBtn.Add_Click({ Save-SupportReport }) }
if ($RestoreOpt) { $RestoreOpt.Add_MouseRightButtonUp({ try { Start-Process "$env:SystemRoot\System32\rstrui.exe" } catch { Show-Toast 'Could not open System Restore.' 'warn' } }) }
$SearchHint.Text = "Search $TweakCount tweaks"

# --- Small UI helpers --------------------------------------------------------------------------
function Brush([string]$Hex) { [Windows.Media.BrushConverter]::new().ConvertFromString($Hex) }
function Th($l, $t, $r, $b) { [Windows.Thickness]::new($l, $t, $r, $b) }
function New-Duration([int]$Ms) { [Windows.Duration]::new([TimeSpan]::FromMilliseconds($Ms)) }

$levelColors = @{
    'Safe'      = @('#12291C', '#4ADE80')
    'Moderate'  = @('#2E240F', '#FBBF24')
    'Advanced'  = @('#341416', '#F87171')
    'This user' = @('#1F1F25', '#A1A1AA')
    'All users' = @('#1F1F25', '#A1A1AA')
}
$statusStyle = @{
    ok   = @{ Glyph = 0xE73E; Fg = '#4ADE80'; Bg = '#12291C' }
    warn = @{ Glyph = 0xE7BA; Fg = '#FBBF24'; Bg = '#2E240F' }
    info = @{ Glyph = 0xE946; Fg = '#60A5FA'; Bg = '#0F2236' }
}

function New-Text([string]$Text, [double]$Size = 13, [string]$Color = '#ECECEF', [switch]$Bold, [switch]$Wrap) {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = $Text; $t.FontSize = $Size; $t.Foreground = Brush $Color
    if ($Bold) { $t.FontWeight = [Windows.FontWeights]::SemiBold }
    if ($Wrap) { $t.TextWrapping = 'Wrap' }
    $t
}

function New-Glyph([int]$Code, [double]$Size, [string]$Color) {
    $t = New-Object Windows.Controls.TextBlock
    $t.Text = [string][char]$Code; $t.FontFamily = $iconFont; $t.FontSize = $Size; $t.Foreground = Brush $Color
    $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'
    $t
}

function New-IconBadge([int]$Code, [string]$Fg, [string]$Bg, [double]$Box = 34) {
    $b = New-Object Windows.Controls.Border
    $b.Width = $Box; $b.Height = $Box; $b.CornerRadius = [Windows.CornerRadius]::new($Box / 3.4)
    $b.Background = Brush $Bg; $b.VerticalAlignment = 'Top'
    $b.Child = New-Glyph $Code ($Box * 0.45) $Fg
    $b
}

function New-Pill([string]$Text, [string]$Bg, [string]$Fg) {
    $b = New-Object Windows.Controls.Border
    $b.CornerRadius = [Windows.CornerRadius]::new(9)
    $b.Padding = Th 8 1 8 2
    $b.Margin = Th 8 0 0 0
    $b.VerticalAlignment = 'Center'
    $b.Background = Brush $Bg
    $b.Child = New-Text $Text 11 $Fg -Bold
    $b
}

function New-Card {
    $card = New-Object Windows.Controls.Border
    $card.CornerRadius = [Windows.CornerRadius]::new(14)
    $card.Background = Brush '#141418'
    $card.BorderBrush = Brush '#24242A'
    $card.BorderThickness = Th 1 1 1 1
    $card.Padding = Th 20 16 20 16
    $card.Margin = Th 0 0 0 10
    $card
}

function New-SectionTitle([string]$Text) {
    $t = New-Text $Text.ToUpper() 11 '#6E6E78' -Bold
    $t.Margin = Th 2 24 0 10
    $t
}

function New-Columns([string[]]$Widths) {
    $g = New-Object Windows.Controls.Grid
    foreach ($w in $Widths) {
        $cd = New-Object Windows.Controls.ColumnDefinition
        if ($w -eq 'Auto') { $cd.Width = [Windows.GridLength]::Auto }
        elseif ($w -ne 'Star') { $cd.Width = [Windows.GridLength]::new([double]$w) }
        $g.ColumnDefinitions.Add($cd)
    }
    $g
}

function Write-UiLog([string]$Message) {
    $line = '[{0:HH:mm:ss}] {1}' -f (Get-Date), $Message
    $LogBox.AppendText($line + "`r`n")
    $LogBox.ScrollToEnd()
    try { Add-Content -Path $logFile -Value ('[{0:yyyy-MM-dd HH:mm:ss}] {1}' -f (Get-Date), $Message) } catch { }
}

# 4.5.1: startup timing in the app log: from powershell.exe start (includes reading + parsing this file) to the first painted window.
$window.Add_ContentRendered({ try { Write-UiLog ("Window shown {0} ms after start" -f [int]((Get-Date) - (Get-Process -Id $PID).StartTime).TotalMilliseconds) } catch { } })

# Small notification in the bottom-right corner that fades away.
function Show-Toast([string]$Text, [string]$Kind = 'ok') {
    $Text = T $Text
    if (-not $Text) { return }
    $st = $statusStyle[$Kind]
    $b = New-Object Windows.Controls.Border
    $b.Background = Brush '#18181C'; $b.BorderBrush = Brush '#2A2A31'; $b.BorderThickness = Th 1 1 1 1
    $b.CornerRadius = [Windows.CornerRadius]::new(12); $b.Padding = Th 12 10 16 10; $b.Margin = Th 0 8 0 0; $b.MaxWidth = 440
    $shadow = New-Object Windows.Media.Effects.DropShadowEffect
    $shadow.BlurRadius = 24; $shadow.ShadowDepth = 0; $shadow.Opacity = 0.5; $shadow.Color = [Windows.Media.Colors]::Black
    $b.Effect = $shadow
    $g = New-Columns 'Auto', 'Star'
    $badge = New-IconBadge $st.Glyph $st.Fg $st.Bg 26
    $badge.Margin = Th 0 0 10 0; $badge.VerticalAlignment = 'Center'
    [void]$g.Children.Add($badge)
    $t = New-Text $Text 13 '#ECECEF' -Wrap
    $t.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($t, 1)
    [void]$g.Children.Add($t)
    $b.Child = $g
    [void]$ToastHost.Children.Add($b)
    $b.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Object Windows.Media.Animation.DoubleAnimation 0, 1, (New-Duration 180)))
    $timer = New-Object Windows.Threading.DispatcherTimer
    $timer.Interval = [TimeSpan]::FromSeconds(5)
    $timer.Tag = $b
    $timer.Add_Tick({ param($s, $e) $s.Stop(); [void]$ToastHost.Children.Remove($s.Tag) })
    $timer.Start()
}

function Start-PageFade {
    $tt = New-Object Windows.Media.TranslateTransform 0, 10
    $ContentPanel.RenderTransform = $tt
    $ContentPanel.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Object Windows.Media.Animation.DoubleAnimation 0, 1, (New-Duration 200)))
    $slide = New-Object Windows.Media.Animation.DoubleAnimation 10, 0, (New-Duration 240)
    $ease = New-Object Windows.Media.Animation.CubicEase
    $ease.EasingMode = 'EaseOut'
    $slide.EasingFunction = $ease
    $tt.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $slide)
}

# A progress ring: background circle plus an arc for the filled part.
function New-Ring([double]$Fraction, [string]$Big, [string]$Small, [string]$Color) {
    $size = 112; $th = 10
    $r = ($size - $th) / 2; $c = $size / 2
    $g = New-Object Windows.Controls.Grid
    $g.Width = $size; $g.Height = $size
    $bg = New-Object Windows.Shapes.Ellipse
    $bg.Stroke = Brush '#232328'; $bg.StrokeThickness = $th
    [void]$g.Children.Add($bg)
    $f = [math]::Max(0.0, [math]::Min(1.0, [double]$Fraction))
    if ($f -ge 0.999) {
        $full = New-Object Windows.Shapes.Ellipse
        $full.Stroke = Brush $Color; $full.StrokeThickness = $th
        [void]$g.Children.Add($full)
    } elseif ($f -gt 0.001) {
        $angle = 2 * [math]::PI * $f
        $fig = New-Object Windows.Media.PathFigure
        $fig.StartPoint = [Windows.Point]::new($c, $c - $r)
        $arc = New-Object Windows.Media.ArcSegment
        $arc.Point = [Windows.Point]::new($c + $r * [math]::Sin($angle), $c - $r * [math]::Cos($angle))
        $arc.Size = [Windows.Size]::new($r, $r)
        $arc.IsLargeArc = $f -gt 0.5
        $arc.SweepDirection = 'Clockwise'
        $fig.Segments.Add($arc)
        $geo = New-Object Windows.Media.PathGeometry
        $geo.Figures.Add($fig)
        $path = New-Object Windows.Shapes.Path
        $path.Data = $geo; $path.Stroke = Brush $Color; $path.StrokeThickness = $th
        $path.StrokeStartLineCap = 'Round'; $path.StrokeEndLineCap = 'Round'
        [void]$g.Children.Add($path)
    }
    $mid = New-Object Windows.Controls.StackPanel
    $mid.HorizontalAlignment = 'Center'; $mid.VerticalAlignment = 'Center'
    $bigT = New-Text $Big 22 '#FFFFFF' -Bold
    $bigT.HorizontalAlignment = 'Center'
    [void]$mid.Children.Add($bigT)
    $smallT = New-Text $Small 11 '#8C8C95'
    $smallT.HorizontalAlignment = 'Center'
    [void]$mid.Children.Add($smallT)
    [void]$g.Children.Add($mid)
    $g
}

# --- Tweak cards ---------------------------------------------------------------------------------
function New-TweakCard($t) {
    $card = New-Card
    $card.Cursor = [Windows.Input.Cursors]::Hand
    $card.Tag = $t.Id
    $grid = New-Columns 'Auto', 'Star', 'Auto'

    # 4.5.0: most tweaks get an Apply / Applied button instead of a switch. The CheckBox below is still the
    # one place that holds "what the user wants" (IsChecked) - Update-Card, the Apply bar, presets, profiles
    # and Discard all read it - but for a button card it is not shown; the button just flips it.
    # Startup apps keep the real switch: that one is a true on/off choice (starts with Windows or not).
    $useBtn = $t.Kind -ne 'startup'
    $cb = New-Object Windows.Controls.CheckBox
    $cb.Style = $window.FindResource('Toggle')
    $cb.VerticalAlignment = 'Top'
    $cb.Margin = Th 0 1 18 0
    $cb.IsEnabled = $false
    $cb.Tag = $t.Id
    if (-not $useBtn) {
        $cb.Add_Click({ param($s, $e) Update-Card $s.Tag; Update-Pending })
        [void]$grid.Children.Add($cb)
    }

    $text = New-Object Windows.Controls.StackPanel
    [Windows.Controls.Grid]::SetColumn($text, 1)
    $head = New-Object Windows.Controls.WrapPanel
    $title = New-Text $t.Name 14.5 '#F4F4F5' -Bold
    $title.VerticalAlignment = 'Center'; $title.TextWrapping = 'Wrap'; $title.MaxWidth = 330   # long names in other languages wrap
    [void]$head.Children.Add($title)
    $lc = $levelColors[$t.Level]
    if ($lc) { [void]$head.Children.Add((New-Pill $t.Level $lc[0] $lc[1])) }
    $recPill = New-Pill 'Recommended' '#12261A' '#5FD08A'   # shown by Update-Card when it's recommended for this PC
    $recPill.Visibility = 'Collapsed'
    [void]$head.Children.Add($recPill)
    if ($t.After -eq 'restart') { [void]$head.Children.Add((New-Pill 'Needs restart' '#1F1F25' '#A1A1AA')) }
    if ($t.After -eq 'signout') { [void]$head.Children.Add((New-Pill 'Sign out' '#1F1F25' '#A1A1AA')) }
    $pending = New-Pill '' '#3A141A' '#FFA1A8'
    $pending.Visibility = 'Collapsed'
    [void]$head.Children.Add($pending)
    [void]$text.Children.Add($head)

    $desc = New-Text $t.Desc 13 '#93939C' -Wrap
    $desc.Margin = Th 0 5 0 0
    if ($t.Kind -eq 'startup') { $desc.FontFamily = $monoFont; $desc.FontSize = 11.5 }
    [void]$text.Children.Add($desc)

    # One concise line of what the switch actually changes, so you don't have to open Details.
    $infoText = ''
    if ($t.Info) { $infoText = "$(if ($t.Info -is [System.Array]) { $t.Info[0] } else { $t.Info })" }
    if ($infoText) {
        $info = New-Object Windows.Controls.TextBlock
        $info.Text = $infoText; $info.FontSize = 11; $info.Foreground = Brush '#6E6E77'; $info.FontFamily = $monoFont
        $info.TextTrimming = 'CharacterEllipsis'; $info.Margin = Th 0 6 0 0
        $info.ToolTip = $infoText
        [void]$text.Children.Add($info)
    }

    $note = New-Text 'Checking...' 12.5 '#64646D' -Wrap
    $note.FontStyle = [Windows.FontStyles]::Italic
    $note.Margin = Th 0 5 0 0
    [void]$text.Children.Add($note)

    $detBorder = New-Object Windows.Controls.Border
    $detBorder.Background = Brush '#0C0C0F'
    $detBorder.CornerRadius = [Windows.CornerRadius]::new(8)
    $detBorder.Padding = Th 12 9 12 9
    $detBorder.Margin = Th 0 10 0 0
    $detBorder.Visibility = 'Collapsed'
    $detBorder.Cursor = [Windows.Input.Cursors]::IBeam
    $detBox = New-Object Windows.Controls.TextBox
    $detBox.IsReadOnly = $true; $detBox.BorderThickness = Th 0 0 0 0; $detBox.Background = Brush '#0C0C0F'
    $detBox.Foreground = Brush '#9E9EA7'; $detBox.CaretBrush = Brush '#9E9EA7'; $detBox.FontFamily = $monoFont
    $detBox.FontSize = 11.5; $detBox.TextWrapping = 'Wrap'
    $detBorder.Child = $detBox
    $detBorder.Add_MouseLeftButtonUp({ param($s, $e) $e.Handled = $true })
    [void]$text.Children.Add($detBorder)
    [void]$grid.Children.Add($text)

    $detBtn = New-Object Windows.Controls.Button
    $detBtn.Style = $window.FindResource('LinkBtn')
    $detBtn.Content = 'Details'
    $detBtn.Tag = $t.Id
    $detBtn.VerticalAlignment = 'Top'
    $detBtn.Margin = Th 14 3 0 0
    $detBtn.ToolTip = 'Show exactly what this tweak changes'
    $detBtn.Add_Click({ param($s, $e) Switch-Details $s.Tag })
    $actBtn = $null
    if ($useBtn) {
        # Right column: the Apply / Applied button, with Details under it.
        $actBtn = New-Object Windows.Controls.Button
        $actBtn.Style = $window.FindResource('Btn')
        $actBtn.Tag = $t.Id
        $actBtn.Height = 30; $actBtn.MinWidth = 96; $actBtn.Padding = Th 12 0 12 0
        $actBtn.FontSize = 12.5; $actBtn.FontWeight = 'SemiBold'
        $actBtn.VerticalAlignment = 'Top'; $actBtn.HorizontalAlignment = 'Right'
        $actBtn.Margin = Th 14 0 0 0
        $actBtn.IsEnabled = $false
        $actBtn.Add_Click({
            param($s, $e)
            $e.Handled = $true
            $u = $script:Ui[$s.Tag]
            if ($script:Busy -or -not $u.Check.IsEnabled) { return }
            $u.Check.IsChecked = -not [bool]$u.Check.IsChecked   # same flip the switch did; the Apply bar does the rest
            Update-Card $s.Tag; Update-Pending
        })
        $actBtn.Add_MouseEnter({ param($s, $e) Update-ActionBtn $s.Tag $true })
        $actBtn.Add_MouseLeave({ param($s, $e) Update-ActionBtn $s.Tag $false })
        $right = New-Object Windows.Controls.StackPanel
        [Windows.Controls.Grid]::SetColumn($right, 2)
        $detBtn.HorizontalAlignment = 'Right'; $detBtn.Margin = Th 14 6 0 0
        [void]$right.Children.Add($actBtn)
        [void]$right.Children.Add($detBtn)
        [void]$grid.Children.Add($right)
    } else {
        [Windows.Controls.Grid]::SetColumn($detBtn, 2)
        [void]$grid.Children.Add($detBtn)
    }
    $card.Child = $grid

    # Clicking anywhere on the card flips the switch.
    $card.Add_MouseLeftButtonUp({
        param($s, $e)
        $u = $script:Ui[$s.Tag]
        if ($script:Busy -or -not $u.Check.IsEnabled) { return }
        $u.Check.IsChecked = -not [bool]$u.Check.IsChecked
        Update-Card $s.Tag; Update-Pending
    })
    $card.Add_MouseEnter({ param($s, $e) $s.Background = Brush '#1A1A1F' })
    $card.Add_MouseLeave({ param($s, $e) $s.Background = Brush '#141418' })

    $script:Ui[$t.Id] = @{ Card = $card; Check = $cb; Btn = $actBtn; Pending = $pending; Rec = $recPill; Note = $note; DetBorder = $detBorder
                          DetBox = $detBox; DetBtn = $detBtn; Tweak = $t }
}

function Switch-Details([string]$Id) {
    $u = $script:Ui[$Id]
    if ($u.DetBorder.Visibility -eq 'Visible') {
        $u.DetBorder.Visibility = 'Collapsed'; $u.DetBtn.Content = 'Details'
    } else {
        $d = $script:Details[$Id]
        if (-not $d) { $d = 'Still checking your PC...' }
        $u.DetBox.Text = $d
        $u.DetBorder.Visibility = 'Visible'; $u.DetBtn.Content = 'Hide'
    }
}

function Update-Card([string]$Id) {
    $u = $script:Ui[$Id]
    if (-not $u) { return }   # card not built yet (4.4.3: they're built in the background at start)
    $state = $script:State[$Id]
    if ($u.Rec) { $u.Rec.Visibility = $(if ($script:Rec[$Id] -and $null -ne $state) { 'Visible' } else { 'Collapsed' }) }
    $isPending = ($null -ne $state) -and ([bool]$u.Check.IsChecked -ne [bool]$state)
    if ($isPending) {
        $u.Card.BorderBrush = Brush '#E0192B'
        $word = 'undo'
        if ([bool]$u.Check.IsChecked) { $word = 'apply' }
        $u.Pending.Child.Text = T "Will $word"
        $u.Pending.Visibility = 'Visible'
    } else {
        $u.Card.BorderBrush = Brush '#24242A'
        $u.Pending.Visibility = 'Collapsed'
    }
    Update-ActionBtn $Id
}

# The Apply / Applied button of a tweak card. It only shows state; the CheckBox ($u.Check) stays the truth.
#   not applied, not picked  -> "Apply"       (outline)
#   not applied, picked      -> "Queued"      (crimson fill; click again to take it out of the queue)
#   applied, not changed     -> "Applied"     (check; hover shows "Undo")
#   applied, undo picked     -> "Undo queued" (crimson fill; click again to keep it)
# Nothing is written to Windows until the Apply bar is used, exactly like the switches before.
function Update-ActionBtn([string]$Id, [bool]$Hover = $false) {
    $u = $script:Ui[$Id]
    if (-not $u -or -not $u.Btn) { return }
    $b = $u.Btn
    $state = $script:State[$Id]; $want = [bool]$u.Check.IsChecked
    $b.IsEnabled = [bool]$u.Check.IsEnabled
    $ck = [string][char]0x2713
    if ($null -eq $state) {
        $text = 'Apply'; $bg = 'Transparent'; $bd = '#3A3A43'; $fg = '#FFFFFF'; $tip = ''
    } elseif (-not [bool]$state -and -not $want) {
        $text = 'Apply'; $bg = 'Transparent'; $bd = '#8C8C95'; $fg = '#FFFFFF'; $tip = 'Add this to the Apply bar'
    } elseif (-not [bool]$state -and $want) {
        $text = 'Queued'; $bg = '#E0192B'; $bd = '#F0465A'; $fg = '#FFFFFF'; $tip = 'Waiting for the Apply bar. Click to take it out.'
    } elseif ([bool]$state -and $want) {
        $text = "$ck Applied"; $bg = '#1C1C21'; $bd = '#3A3A43'; $fg = '#ECECEF'; $tip = 'Already applied on this PC. Hover to undo.'
        if ($Hover) { $text = 'Undo'; $bd = '#E0192B'; $fg = '#FFFFFF'; $tip = 'Put the Windows default back (waits for the Apply bar)' }
    } else {
        $text = 'Undo queued'; $bg = '#E0192B'; $bd = '#F0465A'; $fg = '#FFFFFF'; $tip = 'Waiting for the Apply bar. Click to keep it applied.'
    }
    $b.Content = T $text
    $b.Background = Brush $bg; $b.BorderBrush = Brush $bd; $b.Foreground = Brush $fg
    if ($tip) { $b.ToolTip = $tip } else { $b.ToolTip = $null }
}

function Get-PendingChanges {
    $changes = @{}
    foreach ($t in $Tweaks) {
        $s = $script:State[$t.Id]
        if ($null -eq $s -or -not $script:Ui[$t.Id]) { continue }
        $c = [bool]$script:Ui[$t.Id].Check.IsChecked
        if ($c -ne [bool]$s) { $changes[$t.Id] = $c }
    }
    $changes
}

# Fortnite values picked that differ from the file: id -> value.
function Get-PendingValues {
    $out = @{}
    foreach ($id in $script:FnChosen.Keys) {
        $st = $script:FnValues[$id]
        if ($st -and -not (Test-IniValue $st.Value $script:FnChosen[$id])) { $out[$id] = $script:FnChosen[$id] }
    }
    $out
}

# The bar at the bottom that appears when switches differ from the PC.
function Update-Pending {
    $changes = Get-PendingChanges
    $values = Get-PendingValues
    $n = $changes.Count + $values.Count
    $cats = @()
    foreach ($p in $Pages) {
        if ($SwitchPages -notcontains $p.Type) { continue }
        $has = (@($Tweaks | Where-Object { $_.Cat -eq $p.Id -and $changes.ContainsKey($_.Id) }).Count -gt 0) -or
               ($p.Type -eq 'fortnite' -and $values.Count -gt 0)
        if ($has) { $script:Nav[$p.Id].Dot.Visibility = 'Visible'; $cats += $p.Title }
        else { $script:Nav[$p.Id].Dot.Visibility = 'Collapsed' }
    }
    $script:Nav['GPU'].Dot.Visibility = $(if ('NVIDIA', 'AMD' | Where-Object { $script:Nav[$_].Dot.Visibility -eq 'Visible' }) { 'Visible' } else { 'Collapsed' })
    $cats = @($cats | Select-Object -Unique)
    if ($n -eq 0) {
        $PendingBar.Visibility = 'Collapsed'
    } else {
        if ($PendingBar.Visibility -ne 'Visible') {
            $PendingBar.Visibility = 'Visible'
            $PendingBar.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Object Windows.Media.Animation.DoubleAnimation 0, 1, (New-Duration 160)))
        }
        $PendingCount.Text = "$n"
        if ($n -eq 1) { $PendingTitle.Text = T '1 change ready to apply'; $ApplyBtn.Content = T 'Apply 1 change' }
        else { $PendingTitle.Text = T "$n changes ready to apply"; $ApplyBtn.Content = T "Apply $n changes" }
        $PendingSub.Text = (T 'In') + ' ' + (($cats | ForEach-Object { T $_ }) -join ', ')
    }
    $ApplyBtn.IsEnabled = -not $script:Busy
    $DiscardBtn.IsEnabled = -not $script:Busy
    Update-TabBadges
    Update-ToastPosition
}

function Update-ToastPosition {
    $bottom = 44
    if ($PendingBar.Visibility -eq 'Visible') { $bottom += 84 }
    if ($ActivityDrawer.Visibility -eq 'Visible') { $bottom += 180 }
    $ToastHost.Margin = Th 0 0 24 $bottom
}

function Update-Counts {
    foreach ($p in $Pages) {
        $nav = $script:Nav[$p.Id]
        if (-not $nav) { continue }
        if ($p.Premium -and -not $script:IsPremium) { $nav.Count.Text = ''; continue }   # locked: the PRO badge only
        if ($SwitchPages -contains $p.Type) {
            $inCat = @($Tweaks | Where-Object { $_.Cat -eq $p.Id -and $null -ne $script:State[$_.Id] })
            $on = @($inCat | Where-Object { $script:State[$_.Id] }).Count
            $nav.Count.Text = $(if ($inCat.Count -gt 0) { "$on/$($inCat.Count)" } else { '' })   # never "0/0"
        } elseif ($p.Type -eq 'overview' -and $script:Report) {
            $warn = @($script:Report.Checks | Where-Object { $_.Status -eq 'warn' }).Count
            if ($warn) { $nav.Count.Text = "$warn"; $nav.Count.Foreground = Brush '#FBBF24' } else { $nav.Count.Text = '' }
        }
    }
    $gpuIn = @($Tweaks | Where-Object { ('NVIDIA', 'AMD' -contains $_.Cat) -and $null -ne $script:State[$_.Id] })
    if ($gpuIn.Count -gt 0 -and $script:IsPremium) { $script:Nav['GPU'].Count.Text = '{0}/{1}' -f @($gpuIn | Where-Object { $script:State[$_.Id] }).Count, $gpuIn.Count }
    else { $script:Nav['GPU'].Count.Text = '' }   # was left stale after Premium ended
    Update-TabBadges
}

# --- Header actions -------------------------------------------------------------------------------
function New-HeaderButton([string]$Text, [string]$StyleKey, [scriptblock]$OnClick, [string]$Tip) {
    $b = New-Object Windows.Controls.Button
    $b.Style = $window.FindResource($StyleKey); $b.Content = $Text; $b.Margin = Th 8 0 0 0
    if ($Tip) { $b.ToolTip = $Tip }
    $b.IsEnabled = -not $script:Busy
    $b.Add_Click($OnClick)
    [void]$HeaderActions.Children.Add($b)
}

function Get-RecommendedLeft {
    @($Tweaks | Where-Object { $_.Kind -ne 'startup' -and $null -ne $script:State[$_.Id] -and $script:Rec[$_.Id] -and -not $script:State[$_.Id] }).Count
}

function Set-HeaderActions($p) {
    $HeaderActions.Children.Clear()
    if ($p.Type -eq 'overview') {
        return
        New-HeaderButton 'Check again' 'GhostBtn' { Write-UiLog 'Checking your PC...'; Start-Work 'detect' } 'Re-read every setting and run the health checks again'
        $left = Get-RecommendedLeft
        if ($left -gt 0) {
            New-HeaderButton "Select $left recommended" 'AccentBtn' { Select-Recommended } 'Select every recommended tweak that is not applied yet, on every page'
        }
    } elseif (($SwitchPages -contains $p.Type) -and $p.Id -ne 'Startup') {
        if ($p.Type -eq 'amd') {
            New-HeaderButton 'Driver defaults' 'GhostBtn' { Reset-Section } 'Set every switch on this page back to the AMD driver default. Nothing changes until you apply.'
        } elseif ($p.Type -eq 'nvidia') {
            New-HeaderButton 'Driver defaults' 'GhostBtn' { Reset-Section } 'Set every switch on this page back to the NVIDIA driver default. Nothing changes until you apply.'
        } elseif ($p.Type -eq 'fortnite') {
            New-HeaderButton 'Fortnite defaults' 'GhostBtn' { Reset-Section } 'Set every switch on this page back to Fortnite''s usual value. Nothing changes until you apply.'
        } else {
            New-HeaderButton 'Windows defaults' 'GhostBtn' { Reset-Section } 'Set every switch on this page back to the Windows default. Nothing changes until you apply.'
        }
        New-HeaderButton 'Select all' 'Btn' { Set-Preset { param($t) $t.Level -ne 'Advanced' } $script:Page } 'Select every Safe and Moderate tweak on this page. Advanced ones stay as they are.'
        if ($p.Type -eq 'fortnite') {
            New-HeaderButton 'Recommended' 'AccentBtn' {
                $n = Select-FortniteRecommended
                if ($n) { Show-Toast "Picked $n competitive setting(s). Review the highlighted cards, then apply." 'info' } else { Show-Toast 'Nothing new to pick here.' 'info' }
            } 'Pick the competitive switches and values on this page'
        } else {
            New-HeaderButton 'Recommended' 'AccentBtn' { Set-Preset { param($t) $script:Rec[$t.Id] } $script:Page } 'Select the tweaks recommended for your PC on this page'
        }
    }
}

# --- Pages ------------------------------------------------------------------------------------------
function New-CheckCard([string]$Status, [string]$Title, [string]$Detail) {
    $st = $statusStyle[$Status]
    $card = New-Card
    $card.Padding = Th 16 12 16 12
    $card.Margin = Th 0 0 0 6
    $g = New-Columns 'Auto', 'Star'
    $badge = New-IconBadge $st.Glyph $st.Fg $st.Bg 30
    $badge.Margin = Th 0 0 14 0
    [void]$g.Children.Add($badge)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Text $Title 13.5 '#F4F4F5' -Bold))
    $d = New-Text $Detail 12.5 '#93939C' -Wrap
    $d.Margin = Th 0 2 0 0
    [void]$sp.Children.Add($d)
    [void]$g.Children.Add($sp)
    $card.Child = $g
    $card
}

function New-StatTile([int]$Glyph, [string]$Value, [string]$Label, [string]$Sub, [double]$Fraction, [string]$Color) {
    $card = New-Card
    $card.Padding = Th 18 16 18 16; $card.Margin = Th 0 0 10 0
    $sp = New-Object Windows.Controls.StackPanel
    $top = New-Columns 'Star', 'Auto'
    [void]$top.Children.Add((New-Text $Label.ToUpper() 11 '#77777F' -Bold))
    $icon = New-Glyph $Glyph 14 $Color
    [Windows.Controls.Grid]::SetColumn($icon, 1)
    [void]$top.Children.Add($icon)
    [void]$sp.Children.Add($top)
    $v = New-Text $Value 28 '#FFFFFF' -Bold
    $v.Margin = Th 0 8 0 0
    [void]$sp.Children.Add($v)
    $s = New-Text $Sub 12 '#84848D'
    $s.TextTrimming = 'CharacterEllipsis'
    [void]$sp.Children.Add($s)
    if ($Fraction -ge 0) {
        $m = New-Meter $Fraction $Color 4
        $m.Margin = Th 0 12 0 0
        [void]$sp.Children.Add($m)
    }
    $card.Child = $sp
    $card
}

# --- Live monitor (CPU/GPU temperature and load on the Overview page) -----------------------
function New-MonTile([int]$Glyph, [string]$Key, [string]$Title) {
    $card = New-Card
    $card.Padding = Th 16 14 16 14; $card.Margin = Th 0 0 10 0
    $col = New-Columns 'Auto', 'Star'
    $badge = New-IconBadge $Glyph '#FF8D96' '#2A1115' 34
    $badge.Margin = Th 0 0 12 0
    [void]$col.Children.Add($badge)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Text $Title 10.5 '#77777F' -Bold))
    $val = New-Text '--' 21 '#F4F4F5' -Bold
    $val.Margin = Th 0 1 0 0
    [void]$sp.Children.Add($val)
    $sub = New-Text '' 11.5 '#8C8C95' -Wrap
    $sub.Margin = Th 0 1 0 0
    [void]$sp.Children.Add($sub)
    [void]$col.Children.Add($sp)
    $card.Child = $col
    $script:Mon[$Key + 'Val'] = $val
    $script:Mon[$Key + 'Sub'] = $sub
    $card
}

function Build-MonitorCard {
    $script:Mon = @{}
    $wrap = New-Object Windows.Controls.StackPanel
    $wrap.Margin = Th 0 0 0 12
    [void]$wrap.Children.Add((New-SectionHeader 0xE9D9 'Live monitor' 'Temperature and load, updating live.' 0 0))
    $grid = New-Object Windows.Controls.Primitives.UniformGrid
    $grid.Columns = 3; $grid.Margin = Th 0 0 -10 0
    [void]$grid.Children.Add((New-MonTile 0xE950 'Cpu' 'CPU'))
    [void]$grid.Children.Add((New-MonTile 0xE7F4 'Gpu' 'GPU'))
    [void]$grid.Children.Add((New-MonTile 0xE9F5 'Ram' 'MEMORY'))
    [void]$wrap.Children.Add($grid)
    $wrap
}

function Update-MonitorTiles {
    if (-not $script:Mon -or $script:Mon.Count -eq 0) { return }
    $deg = [string][char]0x00B0
    try {
        $f = Join-Path $sensorDir 'live.json'
        if (Test-Path -LiteralPath $f) { $script:MonLive = [IO.File]::ReadAllText($f) | ConvertFrom-Json }
    } catch { }   # caught the helper mid-write: keep showing the last reading
    $live = $script:MonLive
    if (-not $live) {
        foreach ($k in 'Cpu', 'Gpu', 'Ram') { $script:Mon[$k + 'Val'].Text = '...'; $script:Mon[$k + 'Sub'].Text = '' }
        return
    }
    if ($live.Status -eq 'setup') {
        $script:Mon['CpuVal'].Text = '...'; $script:Mon['CpuSub'].Text = T 'Setting up sensors (one-time download)...'
        foreach ($k in 'Gpu', 'Ram') { $script:Mon[$k + 'Val'].Text = '...'; $script:Mon[$k + 'Sub'].Text = '' }
        return
    }
    if ($live.Status -eq 'nolib') {
        $script:Mon['CpuVal'].Text = '--'; $script:Mon['CpuSub'].Text = T "Sensor library couldn't load."
        foreach ($k in 'Gpu', 'Ram') { $script:Mon[$k + 'Val'].Text = '--'; $script:Mon[$k + 'Sub'].Text = '' }
        return
    }
    if ($null -ne $live.CpuTemp) {
        $script:Mon['CpuVal'].Text = ('{0:N0}' -f $live.CpuTemp) + $deg + 'C'
        $script:Mon['CpuSub'].Text = $(if ($null -ne $live.CpuLoad) { (T '{0}% load') -f [int][math]::Round($live.CpuLoad) } else { '' })
    } else {
        $script:Mon['CpuVal'].Text = $(if ($null -ne $live.CpuLoad) { ('{0:N0}%' -f $live.CpuLoad) } else { '--' })
        $script:Mon['CpuSub'].Text = T 'Temp blocked by Windows. Turn on CPU temperature sensor under System.'
    }
    if ($null -ne $live.GpuTemp) {
        $script:Mon['GpuVal'].Text = ('{0:N0}' -f $live.GpuTemp) + $deg + 'C'
        $script:Mon['GpuSub'].Text = $(if ($null -ne $live.GpuLoad) { (T '{0}% load') -f [int][math]::Round($live.GpuLoad) } else { '' })
    } else {
        $script:Mon['GpuVal'].Text = '--'; $script:Mon['GpuSub'].Text = T 'No GPU sensor.'
    }
    if ($live.RamTotal) {
        $script:Mon['RamVal'].Text = ('{0:N1} / {1:N0} GB' -f $live.RamUsed, $live.RamTotal)
        $script:Mon['RamSub'].Text = (T '{0}% used') -f [int][math]::Round(100 * $live.RamUsed / $live.RamTotal)
    }
}

# Starts the sensor reader as a separate hidden process (see $MonitorScript for why it must
# not live inside the app). It inherits the app's admin rights and exits when the app does.
function Start-MonitorProcess {
    if ($script:MonProc -and -not $script:MonProc.HasExited) { return }
    try {
        if (-not (Test-Path -LiteralPath $sensorDir)) { New-Item -ItemType Directory -Path $sensorDir -Force | Out-Null }
        $file = Join-Path $sensorDir 'monitor.ps1'
        [IO.File]::WriteAllText($file, $MonitorScript.ToString(), [Text.Encoding]::ASCII)
        [IO.File]::WriteAllText((Join-Path $sensorDir 'want.txt'), '1')
        Remove-Item -LiteralPath (Join-Path $sensorDir 'live.json') -Force -ErrorAction SilentlyContinue
        $script:MonLive = $null
        $psi = New-Object Diagnostics.ProcessStartInfo
        $psi.FileName = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        $psi.Arguments = '-NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "{0}" -ParentPid {1} -SensorDir "{2}"' -f $file, [Diagnostics.Process]::GetCurrentProcess().Id, $sensorDir
        $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
        $script:MonProc = [Diagnostics.Process]::Start($psi)
    } catch { Write-UiLog "Live monitor could not start: $($_.Exception.Message)" }
}

# Tells the sensor process what the app wants: '1' read, '0' idle, 'stop' exit.
function Set-MonitorWant([string]$Want) {
    if ($script:MonWant -eq $Want) { return }
    $script:MonWant = $Want
    try { if (Test-Path -LiteralPath $sensorDir) { [IO.File]::WriteAllText((Join-Path $sensorDir 'want.txt'), $Want) } } catch { }
}

function Set-MonitorActive([bool]$On) {
    if ($On) {
        if ($script:MonReady) { Start-MonitorProcess }
        elseif (-not $script:MonStartTimer) {
            # 4.4.3: the sensor process (another PowerShell plus the sensor library) starts 2 s after the
            # window opens, so it doesn't compete with the app's own start.
            $script:MonStartTimer = New-Object Windows.Threading.DispatcherTimer
            $script:MonStartTimer.Interval = [TimeSpan]::FromSeconds(2)
            $script:MonStartTimer.Add_Tick({ param($s) $s.Stop(); $script:MonReady = $true; if ($script:MonWant -eq '1') { Start-MonitorProcess } })
            $script:MonStartTimer.Start()
        }
        Set-MonitorWant '1'
        if (-not $script:MonUiTimer) {
            $script:MonUiTimer = New-Object Windows.Threading.DispatcherTimer
            $script:MonUiTimer.Interval = [TimeSpan]::FromMilliseconds(1000)
            $script:MonUiTimer.Add_Tick({ Update-MonitorTiles })
        }
        Update-MonitorTiles
        $script:MonUiTimer.Start()
    } else {
        Set-MonitorWant '0'
        if ($script:MonUiTimer) { $script:MonUiTimer.Stop() }
    }
}

# --- RGF21 wallpaper (4.4.0) -------------------------------------------------------------------
# "Set RGF21 wallpaper" downloads the picture for this screen size from rgf21.com (HTTPS only),
# checks it really is a JPEG of that size, keeps it in %LOCALAPPDATA%\RGF21 and sets it (Fill).
# The wallpaper you had before is remembered (path, style, and a copy of the picture, because
# Windows overwrites its own TranscodedWallpaper copy), so "Restore previous wallpaper" puts it back.
$WallpaperUrl = 'https://rgf21.com/assets/wallpaper/rgf21-{0}.jpg'
$WallpaperDir = Join-Path $env:LOCALAPPDATA 'RGF21'
$WallpaperPrevFile = Join-Path $WallpaperDir 'wallpaper-previous.json'
$script:WpBusy = $false
$wallpaperJobScript = {
    param($Mode, $UrlTemplate, $Dir)
    $log = New-Object Collections.Generic.List[string]
    $desk = 'HKCU:\Control Panel\Desktop'
    try {
        if (-not ('Rgf.Wp' -as [type])) {
            Add-Type -Namespace Rgf -Name Wp -MemberDefinition '[DllImport("user32.dll", CharSet = CharSet.Unicode, SetLastError = true)] public static extern bool SystemParametersInfo(uint action, uint param, string file, uint flags);'
        }
        if (-not (Test-Path -LiteralPath $Dir)) { New-Item -ItemType Directory -Force -Path $Dir | Out-Null }
        $prevFile = Join-Path $Dir 'wallpaper-previous.json'
        $ours = Join-Path $Dir 'rgf21-wallpaper.jpg'
        $get = { param($n) $k = Get-Item -LiteralPath $desk -ErrorAction SilentlyContinue; if ($k -and ($k.GetValueNames() -contains $n)) { [string]$k.GetValue($n) } else { $null } }
        if ($Mode -eq 'set') {
            # The real pixel size of the biggest screen (not DPI-scaled), mapped to the nearest picture.
            $w = 0; $h = 0
            foreach ($vc in @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue)) {
                if ([int]$vc.CurrentHorizontalResolution -gt $w) { $w = [int]$vc.CurrentHorizontalResolution; $h = [int]$vc.CurrentVerticalResolution }
            }
            $res = '1920x1080'
            if ($w -ge 3200 -or $h -ge 1800) { $res = '3840x2160' } elseif ($w -ge 2304 -or $h -ge 1296) { $res = '2560x1440' }
            $log.Add("Wallpaper: screen ${w}x${h}, using the $res picture.")
            $url = $UrlTemplate -f $res
            if ($url -notmatch '^https://rgf21\.com/assets/wallpaper/rgf21-[0-9]{3,4}x[0-9]{3,4}\.jpg$') { throw "unexpected wallpaper address $url" }
            [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
            $tmp = "$ours.download"
            $log.Add("Wallpaper: downloading $url")
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest -Uri $url -OutFile $tmp -UseBasicParsing -TimeoutSec 60
            # Only a real JPEG of the expected size is used.
            $len = (Get-Item -LiteralPath $tmp).Length
            $fs = [IO.File]::OpenRead($tmp); $head = New-Object byte[] 3; [void]$fs.Read($head, 0, 3); $fs.Close()
            if ($len -lt 10KB -or $len -gt 25MB -or $head[0] -ne 0xFF -or $head[1] -ne 0xD8 -or $head[2] -ne 0xFF) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue; throw 'the download is not a valid picture' }
            Add-Type -AssemblyName System.Drawing
            $img = [Drawing.Image]::FromFile($tmp); $dim = "$($img.Width)x$($img.Height)"; $img.Dispose()
            if ($dim -ne $res) { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue; throw "the picture is $dim, expected $res" }
            # Remember the current wallpaper unless it is already ours (pressing Set twice keeps the real previous one).
            $cur = & $get 'WallPaper'
            if ($cur -ne $ours) {
                $copy = $null
                if ($cur -and (Test-Path -LiteralPath $cur)) {
                    $ext = [IO.Path]::GetExtension($cur); if (-not $ext) { $ext = '.jpg' }
                    $copy = Join-Path $Dir ('wallpaper-previous' + $ext)
                    Copy-Item -LiteralPath $cur -Destination $copy -Force
                }
                @{ Path = $cur; Copy = $copy; Style = (& $get 'WallpaperStyle'); Tile = (& $get 'TileWallpaper'); Saved = (Get-Date).ToString('o') } | ConvertTo-Json | Set-Content -LiteralPath $prevFile -Encoding UTF8
                $log.Add("Wallpaper: saved your current wallpaper so it can be restored ($(if ($cur) { $cur } else { 'solid colour' })).")
            }
            Move-Item -LiteralPath $tmp -Destination $ours -Force
            Set-ItemProperty -LiteralPath $desk -Name WallpaperStyle -Value '10'   # Fill
            Set-ItemProperty -LiteralPath $desk -Name TileWallpaper -Value '0'
            if (-not [Rgf.Wp]::SystemParametersInfo(0x14, 0, $ours, 3)) { throw "Windows refused the wallpaper (error $([Runtime.InteropServices.Marshal]::GetLastWin32Error()))" }
            $log.Add("Wallpaper: RGF21 wallpaper set ($ours, Fill).")
            return @{ Ok = $true; Msg = 'RGF21 wallpaper set.'; Log = $log.ToArray() }
        }
        if ($Mode -eq 'restore') {
            if (-not (Test-Path -LiteralPath $prevFile)) { throw 'no previous wallpaper was saved' }
            $p = Get-Content -LiteralPath $prevFile -Raw | ConvertFrom-Json
            $path = [string]$p.Path
            # Windows' own TranscodedWallpaper was overwritten when ours was set: use the saved copy then.
            if (-not $path -or -not (Test-Path -LiteralPath $path) -or $path -like '*\Themes\TranscodedWallpaper*') {
                if ($p.Copy -and (Test-Path -LiteralPath ([string]$p.Copy))) { $path = [string]$p.Copy } elseif ($path) { $path = '' }
            }
            if ($null -ne $p.Style) { Set-ItemProperty -LiteralPath $desk -Name WallpaperStyle -Value ([string]$p.Style) }
            if ($null -ne $p.Tile) { Set-ItemProperty -LiteralPath $desk -Name TileWallpaper -Value ([string]$p.Tile) }
            if (-not [Rgf.Wp]::SystemParametersInfo(0x14, 0, $path, 3)) { throw "Windows refused the wallpaper (error $([Runtime.InteropServices.Marshal]::GetLastWin32Error()))" }
            Remove-Item -LiteralPath $prevFile -Force -ErrorAction SilentlyContinue
            $log.Add("Wallpaper: previous wallpaper restored ($(if ($path) { $path } else { 'solid colour' })).")
            return @{ Ok = $true; Msg = 'Your previous wallpaper is back.'; Log = $log.ToArray() }
        }
        throw "unknown mode $Mode"
    } catch {
        $log.Add("Wallpaper: FAILED - $($_.Exception.Message)")
        return @{ Ok = $false; Msg = "Wallpaper: $($_.Exception.Message)"; Log = $log.ToArray() }
    }
}

function Start-WallpaperJob([string]$Mode) {
    if ($script:WpBusy) { return }
    $script:WpBusy = $true
    Write-UiLog $(if ($Mode -eq 'set') { 'Setting the RGF21 wallpaper...' } else { 'Restoring your previous wallpaper...' })
    $ps = [PowerShell]::Create()
    [void]$ps.AddScript($wallpaperJobScript).AddArgument($Mode).AddArgument($WallpaperUrl).AddArgument($WallpaperDir)
    $script:WpPs = $ps
    $script:WpHandle = $ps.BeginInvoke()
    $script:WpTimer = New-Object Windows.Threading.DispatcherTimer
    $script:WpTimer.Interval = [TimeSpan]::FromMilliseconds(250)
    $script:WpTimer.Add_Tick({
        if (-not $script:WpHandle.IsCompleted) { return }
        $script:WpTimer.Stop()
        $res = $null; try { $res = @($script:WpPs.EndInvoke($script:WpHandle))[0] } catch { $res = @{ Ok = $false; Msg = "Wallpaper: $($_.Exception.Message)"; Log = @() } }
        try { $script:WpPs.Dispose() } catch { }
        $script:WpBusy = $false
        if ($res) { foreach ($l in @($res.Log)) { if ($l) { Write-UiLog $l } } }
        if ($res -and $res.Ok) { Show-Toast $res.Msg 'ok' } else {
            Show-Toast $(if ($res) { $res.Msg } else { 'Wallpaper change failed.' }) 'warn'
            Send-BugReport 'Wallpaper' 'wallpaper' $(if ($res -and $res.Msg) { [string]$res.Msg } else { 'Wallpaper change failed.' })
        }
        if ($script:Page -eq 'Overview') { Show-Page 'Overview' }
    })
    $script:WpTimer.Start()
}

# "Personalize" on the Overview page.
function New-WallpaperSection {
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-SectionHeader 0xE771 'Personalize' 'Make your desktop RGF21' 0 0))
    $card = New-ActionCard 0xE771 'RGF21 wallpaper' 'A dark RGF21 desktop background in your screen''s resolution (up to 4K), downloaded from rgf21.com. Your current wallpaper is remembered, so you can switch back any time.' 'Set RGF21 wallpaper' { Start-WallpaperJob 'set' }
    [void]$sp.Children.Add($card)
    if (Test-Path -LiteralPath $WallpaperPrevFile) {
        $r = New-ActionCard 0xE7A7 'Previous wallpaper' 'Put back the wallpaper you had before the RGF21 one.' 'Restore previous wallpaper' { Start-WallpaperJob 'restore' }
        $r.Margin = Th 0 10 0 0
        [void]$sp.Children.Add($r)
    }
    if ($script:WpBusy) { foreach ($b in @($card, $r)) { if ($b) { $b.Child.Children[2].IsEnabled = $false } } }
    $sp
}

function New-OverviewContent {
    $panel = New-Object Windows.Controls.StackPanel
    [void]$panel.Children.Add((Build-MonitorCard))
    if (-not $script:Report) {
        $c = New-Card
        $c.Padding = Th 22 20 22 20
        $c.Child = New-Text 'Checking your PC... this takes a few seconds.' 13.5 '#A1A1AA'
        [void]$panel.Children.Add($c)
        return $panel
    }
    $list = @($Tweaks | Where-Object { $_.Kind -ne 'startup' -and $null -ne $script:State[$_.Id] })
    $on = @($list | Where-Object { $script:State[$_.Id] }).Count
    $recLeft = Get-RecommendedLeft
    $checks = @($script:Report.Checks)
    $warns = @($checks | Where-Object { $_.Status -eq 'warn' })
    $okCount = $checks.Count - $warns.Count
    $frac = 0
    if ($list.Count) { $frac = $on / $list.Count }

    # Hero: greeting, how tuned the PC is, and the one button that matters.
    $hour = (Get-Date).Hour
    $hello = 'Good evening'
    if ($hour -lt 12) { $hello = 'Good morning' } elseif ($hour -lt 19) { $hello = 'Good afternoon' }
    $hero = New-Card
    $hero.Padding = Th 28 24 28 24; $hero.Margin = Th 0 0 0 12
    $hero.CornerRadius = [Windows.CornerRadius]::new(16)
    $hero.Background = New-GradientBrush '#3A1218' '#121215'
    $hero.BorderBrush = Brush '#5C1B24'
    $hg = New-Columns 'Star', 'Auto'
    $hs = New-Object Windows.Controls.StackPanel
    $hs.VerticalAlignment = 'Center'
    [void]$hs.Children.Add((New-Text "$hello, $DiscordName" 13 '#FFA1A8' -Bold))
    # Lead with real findings, not a single "optimized" score: a PC isn't "100% done" just
    # because every switch is on - the best setup depends on the PC and the games.
    $big = New-Text '' 29 '#FFFFFF' -Bold
    $big.Margin = Th 0 6 0 0
    if ($warns.Count) {
        $n = New-Object Windows.Documents.Run ('{0} ' -f $warns.Count); $n.Foreground = Brush '#F23A4C'
        $big.Inlines.Add($n)
        $big.Inlines.Add((New-Object Windows.Documents.Run ('thing{0} worth a look' -f $(if ($warns.Count -ne 1) { 's' } else { '' }))))
    } else {
        $big.Inlines.Add((New-Object Windows.Documents.Run 'Your PC looks good'))
    }
    [void]$hs.Children.Add($big)
    if ($warns.Count) {
        $line = '{0}: {1}' -f $warns[0].Title, $warns[0].Detail
        if ($warns.Count -gt 1) { $line = $line.TrimEnd('.') + ('.  Plus {0} more below.' -f ($warns.Count - 1)) }
    } else {
        $line = 'All health checks pass.'
        if ($recLeft) { $line += " $recLeft recommended setting(s) are not applied yet - pick the ones you want below." }
    }
    $sub = New-Text $line 13.5 '#C9C9CF' -Wrap
    $sub.Margin = Th 0 8 0 0; $sub.MaxWidth = 560; $sub.HorizontalAlignment = 'Left'
    [void]$hs.Children.Add($sub)
    $btns = New-Object Windows.Controls.StackPanel
    $btns.Orientation = 'Horizontal'; $btns.Margin = Th 0 18 0 0
    if ($recLeft) {
        $b = New-Object Windows.Controls.Button
        $b.Style = $window.FindResource('AccentBtn'); $b.Content = "Select $recLeft recommended"; $b.Height = 38; $b.Padding = Th 18 0 18 0
        $b.IsEnabled = -not $script:Busy
        $b.Add_Click({ Select-Recommended })
        [void]$btns.Children.Add($b)
    }
    $b2 = New-Object Windows.Controls.Button
    $b2.Style = $window.FindResource('Btn'); $b2.Content = 'Check again'; $b2.Height = 38; $b2.Margin = Th 8 0 0 0
    if (-not $recLeft) { $b2.Margin = Th 0 0 0 0 }
    $b2.IsEnabled = -not $script:Busy
    $b2.Add_Click({ Write-UiLog 'Checking your PC...'; Start-Work 'detect' })
    [void]$btns.Children.Add($b2)
    # One-click way back into the beginner setup guide.
    $b3 = New-Object Windows.Controls.Button
    $b3.Style = $window.FindResource('Btn'); $b3.Content = 'Setup guide'; $b3.Height = 38; $b3.Margin = Th 8 0 0 0
    $b3.IsEnabled = -not $script:Busy
    $b3.Add_Click({ Show-Wizard })
    [void]$btns.Children.Add($b3)
    [void]$hs.Children.Add($btns)
    [void]$hg.Children.Add($hs)
    $recTotalRing = @($list | Where-Object { $script:Rec[$_.Id] }).Count
    $recFracRing = $(if ($recTotalRing) { ($recTotalRing - $recLeft) / $recTotalRing } else { 1 })
    $ring = New-Ring $recFracRing ('{0:N0}%' -f ($recFracRing * 100)) 'rec. applied' '#F23A4C'
    $ring.Margin = Th 24 0 6 0
    $glow = New-Object Windows.Media.Effects.DropShadowEffect
    $glow.Color = [Windows.Media.ColorConverter]::ConvertFromString('#E0192B'); $glow.BlurRadius = 30; $glow.ShadowDepth = 0; $glow.Opacity = 0.55
    $ring.Effect = $glow
    [Windows.Controls.Grid]::SetColumn($ring, 1)
    [void]$hg.Children.Add($ring)
    $hero.Child = $hg
    [void]$panel.Children.Add($hero)

    # Four numbers at a glance.
    $stats = New-Object Windows.Controls.Primitives.UniformGrid
    $stats.Columns = 4; $stats.Margin = Th 0 0 -10 0
    $recTotal = @($list | Where-Object { $script:Rec[$_.Id] }).Count
    $recFrac = 1
    if ($recTotal) { $recFrac = ($recTotal - $recLeft) / $recTotal }
    $hFrac = 1
    if ($checks.Count) { $hFrac = $okCount / $checks.Count }
    $hColor = '#4ADE80'
    if ($warns) { $hColor = '#FBBF24' }
    $pending = (Get-PendingChanges).Count + (Get-PendingValues).Count
    [void]$stats.Children.Add((New-StatTile 0xE9F5 "$on" 'Tweaks applied' "of $($list.Count) available" $frac '#F23A4C'))
    [void]$stats.Children.Add((New-StatTile 0xE734 "$($recTotal - $recLeft)/$recTotal" 'Recommended' $(if ($recLeft) { "$recLeft not applied" } else { 'all applied' }) $recFrac '#FF5F6D'))
    [void]$stats.Children.Add((New-StatTile 0xE9D9 "$okCount/$($checks.Count)" 'Health' $(if ($warns) { "$($warns.Count) need attention" } else { 'all checks pass' }) $hFrac $hColor))
    [void]$stats.Children.Add((New-StatTile 0xE70F "$pending" 'Waiting' $(if ($pending) { 'changes to apply' } else { 'nothing pending' }) -1 '#A1A1AA'))
    [void]$panel.Children.Add($stats)

    # Every tweak page as a tile: progress per area, click to go there.
    [void]$panel.Children.Add((New-SectionHeader 0xE80F 'Your tweaks by area' 'Click an area to open it.' 0 0))
    $areas = New-Object Windows.Controls.Primitives.UniformGrid
    $areas.Columns = 4; $areas.Margin = Th 0 0 -10 0
    foreach ($p in $Pages) {
        if ($SwitchPages -notcontains $p.Type -or $p.Id -eq 'Startup') { continue }
        $mine = @($Tweaks | Where-Object { $_.Cat -eq $p.Id -and $null -ne $script:State[$_.Id] })
        if (-not $mine) { continue }
        $pOn = @($mine | Where-Object { $script:State[$_.Id] }).Count
        $tile = New-Card
        $tile.Padding = Th 16 14 16 14; $tile.Margin = Th 0 0 10 10
        $tile.Cursor = [Windows.Input.Cursors]::Hand
        $tile.Tag = $p.Id
        $tg = New-Columns 'Auto', 'Star'
        $badge = New-IconBadge $p.Glyph '#FF8D96' '#2A1115' 34
        $badge.Margin = Th 0 0 12 0
        [void]$tg.Children.Add($badge)
        $ts = New-Object Windows.Controls.StackPanel
        [Windows.Controls.Grid]::SetColumn($ts, 1)
        $tn = New-Text $p.Title 13.5 '#F4F4F5' -Bold
        $tn.TextTrimming = 'CharacterEllipsis'
        [void]$ts.Children.Add($tn)
        $tc = New-Text "$pOn of $($mine.Count) applied" 12 '#84848D'
        [void]$ts.Children.Add($tc)
        $tm = New-Meter ($pOn / $mine.Count) '#F23A4C' 4
        $tm.Margin = Th 0 8 0 0
        [void]$ts.Children.Add($tm)
        [void]$tg.Children.Add($ts)
        $tile.Child = $tg
        $tile.Add_MouseEnter({ param($s, $e) $s.BorderBrush = Brush '#5C1B24'; $s.Background = Brush '#1A1A1F' })
        $tile.Add_MouseLeave({ param($s, $e) $s.BorderBrush = Brush '#24242A'; $s.Background = Brush '#141418' })
        $tile.Add_MouseLeftButtonUp({ param($s, $e) Open-Page $s.Tag })
        [void]$areas.Children.Add($tile)
    }
    [void]$panel.Children.Add($areas)

    # Health checks and hardware side by side.
    $cols = New-Columns 'Star', 'Star'
    $cols.Margin = Th 0 0 0 0
    $order = @{ warn = 0; info = 1; ok = 2 }

    $hl = New-Object Windows.Controls.StackPanel
    $hl.Margin = Th 0 0 6 0
    [void]$hl.Children.Add((New-SectionHeader 0xE9D9 'Health checks' "$okCount of $($checks.Count) look right" 0 0))
    $hc = New-Card
    $hc.Padding = Th 6 6 6 6
    $hcs = New-Object Windows.Controls.StackPanel
    $first = $true
    foreach ($c in ($checks | Sort-Object { $order[$_.Status] })) {
        $st = $statusStyle[$c.Status]
        $row = New-Columns 'Auto', 'Star'
        $row.Margin = Th 10 10 10 10
        $bd = New-IconBadge $st.Glyph $st.Fg $st.Bg 28
        $bd.Margin = Th 0 0 12 0
        [void]$row.Children.Add($bd)
        $rs = New-Object Windows.Controls.StackPanel
        $rs.VerticalAlignment = 'Center'
        [Windows.Controls.Grid]::SetColumn($rs, 1)
        [void]$rs.Children.Add((New-Text $c.Title 13 '#F4F4F5' -Bold))
        $rd = New-Text $c.Detail 12 '#8C8C95' -Wrap
        $rd.Margin = Th 0 2 0 0
        [void]$rs.Children.Add($rd)
        [void]$row.Children.Add($rs)
        if (-not $first) {
            $sep = New-Object Windows.Controls.Border
            $sep.Height = 1; $sep.Background = Brush '#1F1F24'; $sep.Margin = Th 10 0 10 0
            [void]$hcs.Children.Add($sep)
        }
        $first = $false
        [void]$hcs.Children.Add($row)
    }
    $hc.Child = $hcs
    [void]$hl.Children.Add($hc)
    [void]$cols.Children.Add($hl)

    $hr = New-Object Windows.Controls.StackPanel
    $hr.Margin = Th 6 0 0 0
    [Windows.Controls.Grid]::SetColumn($hr, 1)
    [void]$hr.Children.Add((New-SectionHeader 0xE7F4 'This PC' ('Checked at {0:HH:mm}' -f $script:Report.Time) 0 0))
    $pc = New-Card
    $pc.Padding = Th 6 6 6 6
    $pcs = New-Object Windows.Controls.StackPanel
    $first = $true
    foreach ($i in $script:Report.Info) {
        if (-not $first) {
            $sep = New-Object Windows.Controls.Border
            $sep.Height = 1; $sep.Background = Brush '#1F1F24'; $sep.Margin = Th 10 0 10 0
            [void]$pcs.Children.Add($sep)
        }
        $first = $false
        $row = New-Columns '110', 'Star'
        $row.Margin = Th 12 11 12 11
        $l = New-Text $i.Label.ToUpper() 10.5 '#77777F' -Bold
        $l.VerticalAlignment = 'Top'; $l.Margin = Th 0 2 0 0
        [void]$row.Children.Add($l)
        $v = New-Text $i.Value 13 '#ECECEF' -Wrap
        [Windows.Controls.Grid]::SetColumn($v, 1)
        [void]$row.Children.Add($v)
        [void]$pcs.Children.Add($row)
    }
    $pc.Child = $pcs
    [void]$hr.Children.Add($pc)
    [void]$cols.Children.Add($hr)
    [void]$panel.Children.Add($cols)
    [void]$panel.Children.Add((New-WallpaperSection))
    $panel
}

# Card with an icon, a title, a description and an optional button on the right.
function New-ActionCard([int]$Glyph, [string]$Title, [string]$Desc, [string]$ButtonText, [scriptblock]$OnClick, $Tag = $null) {
    $card = New-Card
    $g = New-Columns 'Auto', 'Star', 'Auto'
    $badge = New-IconBadge $Glyph '#FF8D96' '#2A1115' 38
    $badge.Margin = Th 0 0 16 0
    [void]$g.Children.Add($badge)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Text $Title 14.5 '#F4F4F5' -Bold))
    $d = New-Text $Desc 13 '#93939C' -Wrap
    $d.Margin = Th 0 3 0 0
    [void]$sp.Children.Add($d)
    [void]$g.Children.Add($sp)
    if ($ButtonText) {
        $btn = New-Object Windows.Controls.Button
        $btn.Style = $window.FindResource('Btn'); $btn.Content = $ButtonText; $btn.MinWidth = 96
        $btn.VerticalAlignment = 'Center'; $btn.Margin = Th 16 0 0 0; $btn.IsEnabled = -not $script:Busy
        $btn.Tag = $Tag
        $btn.Add_Click($OnClick)
        [Windows.Controls.Grid]::SetColumn($btn, 2)
        [void]$g.Children.Add($btn)
    }
    $card.Child = $g
    $card
}

# Highlighted card at the top of a page with a main button.
function New-BannerCard([string]$Title, [string]$Desc, [string]$ButtonText, [scriptblock]$OnClick, [bool]$Enabled = $true) {
    $top = New-Card
    $top.Padding = Th 20 16 20 16
    $top.BorderBrush = Brush '#5C1B24'
    $grad = New-Object Windows.Media.LinearGradientBrush
    $grad.StartPoint = [Windows.Point]::new(0, 0); $grad.EndPoint = [Windows.Point]::new(1, 1)
    $grad.GradientStops.Add((New-Object Windows.Media.GradientStop ([Windows.Media.ColorConverter]::ConvertFromString('#2F1217')), 0))
    $grad.GradientStops.Add((New-Object Windows.Media.GradientStop ([Windows.Media.ColorConverter]::ConvertFromString('#1C0D10')), 1))
    $top.Background = $grad
    $g = New-Columns 'Star', 'Auto'
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [void]$sp.Children.Add((New-Text $Title 15 '#FFFFFF' -Bold))
    $d = New-Text $Desc 12.5 '#F4CACD' -Wrap
    $d.Margin = Th 0 3 0 0
    [void]$sp.Children.Add($d)
    [void]$g.Children.Add($sp)
    if ($ButtonText) {
        $b = New-Object Windows.Controls.Button
        $b.Style = $window.FindResource('AccentBtn'); $b.Content = $ButtonText; $b.MinWidth = 130
        $b.VerticalAlignment = 'Center'; $b.Margin = Th 16 0 0 0; $b.IsEnabled = $Enabled -and -not $script:Busy
        $b.Add_Click($OnClick)
        [Windows.Controls.Grid]::SetColumn($b, 1)
        [void]$g.Children.Add($b)
    }
    $top.Child = $g
    $top
}

function Resume-OneProcess([int]$ProcId) {
    $h = [Cali.Proc]::OpenProcess(0x0800, $false, [uint32]$ProcId)
    if ($h -eq [IntPtr]::Zero) { return }
    [void][Cali.Proc]::NtResumeProcess($h); [void][Cali.Proc]::CloseHandle($h)
}
function Get-GameProcNames { @($script:GameGpu | ForEach-Object { [IO.Path]::GetFileNameWithoutExtension($_.Exe) } | Where-Object { $_ }) }
function Test-GameRunning {
    $g = Get-GameProcNames; if (-not $g) { return $false }
    [bool]@(Get-Process -ErrorAction SilentlyContinue | Where-Object { $g -contains $_.ProcessName })
}

# Persist exactly which processes are frozen right now, so an abnormal exit can't strand them.
function Write-SessionActive {
    try {
        if (@($script:SessionPaused).Count) { , @($script:SessionPaused) | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $sessionActiveFile }
        else { Remove-Item -LiteralPath $sessionActiveFile -Force -ErrorAction SilentlyContinue }
    } catch { }
}

function Stop-GameSession {
    foreach ($e in @($script:SessionPaused)) { Resume-OneProcess ([int]$e.Pid) }
    $n = @($script:SessionPaused).Count
    $script:SessionPaused = @(); $script:SessionActive = $false; $script:SessionByWatcher = $false
    Write-SessionActive
    if ($n) { Write-UiLog ("Gaming session off: resumed {0} app(s)." -f $n) }
}

# On launch, resume anything a previous run left frozen (e.g. after a crash or force-close). Only
# resume a pid whose identity still matches (same start time + name), so a reused pid is never touched.
function Recover-FrozenSession {
    $entries = @()
    try { if (Test-Path -LiteralPath $sessionActiveFile) { $entries = @(Get-Content -LiteralPath $sessionActiveFile -Raw | ConvertFrom-Json) } } catch { }
    try { Remove-Item -LiteralPath $sessionActiveFile -Force -ErrorAction SilentlyContinue } catch { }
    if (-not $entries) { return }
    $n = 0
    foreach ($e in $entries) {
        try {
            $p = Get-Process -Id ([int]$e.Pid) -ErrorAction SilentlyContinue
            if (-not $p) { continue }
            $ok = ($p.ProcessName -eq $e.Name)
            if ($e.Start -and [long]$e.Start -ne 0) { try { $ok = $ok -and ($p.StartTime.Ticks -eq [long]$e.Start) } catch { $ok = $false } }
            if ($ok) { Resume-OneProcess ([int]$e.Pid); $n++ }
        } catch { }
    }
    if ($n) { try { Write-Log "Recovered a previous gaming session: resumed $n frozen app(s)." } catch { } }
}
Recover-FrozenSession

# --- Drivers: status and guidance (#18) ------------------------------------------------------
# Read-only. Shows your key drivers and takes you to the official place to update them. RGF21 never
# downloads or installs a driver - the wrong one can break a PC - so every button just opens the
# maker's page, Windows Update or Device Manager.
function Open-DriverLink([string]$U) { try { Start-Process $U } catch { Show-Toast 'Could not open that - do it from your browser or Settings.' 'warn' } }

function Get-GpuUpdateUrl([string]$Name) {
    if ($Name -match 'NVIDIA') { return 'https://www.nvidia.com/Download/index.aspx' }
    if ($Name -match 'Radeon|Advanced Micro|\bAMD\b|\bATI\b') { return 'https://www.amd.com/en/support' }
    if ($Name -match 'Intel') { return 'https://www.intel.com/content/www/us/en/download-center/home.html' }
    'ms-settings:windowsupdate'
}

# A driver row: name, a detail line, a coloured status pill and an action button.
function New-DriverCard([string]$Name, [string]$Detail, [string]$Status, [string]$PillText, [string]$BtnText, [scriptblock]$OnClick, $Tag = $null) {
    $pillCol = switch ($Status) { 'warn' { @{ bg = '#2A1612'; fg = '#E9B04B' } } 'ok' { @{ bg = '#12261A'; fg = '#5FD08A' } } default { @{ bg = '#0F2236'; fg = '#60A5FA' } } }
    $card = New-Card; $card.Padding = Th 16 14 16 14
    $g = New-Columns 'Star', 'Auto'
    $sp = New-Object Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
    $titleRow = New-Object Windows.Controls.StackPanel; $titleRow.Orientation = 'Horizontal'
    [void]$titleRow.Children.Add((New-Text $Name 14 '#F4F4F5' -Bold))
    if ($PillText) { [void]$titleRow.Children.Add((New-Pill $PillText $pillCol.bg $pillCol.fg)) }
    [void]$sp.Children.Add($titleRow)
    if ($Detail) { $d = New-Text $Detail 12.5 '#8C8C95' -Wrap; $d.Margin = Th 0 3 0 0; [void]$sp.Children.Add($d) }
    [void]$g.Children.Add($sp)
    if ($BtnText) {
        $b = New-Object Windows.Controls.Button
        $b.Style = $window.FindResource('Btn'); $b.Content = $BtnText; $b.MinWidth = 96
        $b.VerticalAlignment = 'Center'; $b.Margin = Th 14 0 0 0; $b.Tag = $Tag
        $b.Add_Click($OnClick)
        [Windows.Controls.Grid]::SetColumn($b, 1)
        [void]$g.Children.Add($b)
    }
    $card.Child = $g
    $card
}

function New-DriversContent {
    $panel = New-Object Windows.Controls.StackPanel
    [void]$panel.Children.Add((New-CheckCard 'info' 'Keep your drivers current' 'Old graphics drivers are a common cause of low FPS, stutter and crashes. This page shows your key drivers and opens the official place to update them - this status page never downloads or installs a driver itself. (If you want an automatic NVIDIA driver install, that''s a separate, clearly marked option on the Install page.) Treat these as checks, not verdicts: driver age is a hint rather than proof, and a device with no flagged error can still be on a basic driver - when in doubt, use your GPU or PC maker''s site.'))

    # Graphics drivers (the ones that matter most for games).
    [void]$panel.Children.Add((New-SectionTitle 'Graphics drivers'))
    $gpus = @()
    try { $gpus = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.PNPDeviceID -like 'PCI\*' }) } catch { }
    foreach ($g in $gpus) {
        $ver = [string]$g.DriverVersion
        if ($g.Name -match 'NVIDIA') { $ver = Format-NvDriverVersion $ver }
        $detail = "Driver $ver"
        $status = 'ok'; $pill = 'Up to date'
        if ($g.DriverDate) {
            $days = [int]((Get-Date) - $g.DriverDate).Days
            $detail += ', released ' + $g.DriverDate.ToString('d MMM yyyy')
            if ($days -gt 365) { $status = 'warn'; $pill = 'Over a year old' }
            elseif ($days -gt 180) { $status = 'info'; $pill = "$([int]($days/30)) months old" }
            else { $status = 'ok'; $pill = 'Recent' }
        } else { $pill = '' }
        [void]$panel.Children.Add((New-DriverCard $g.Name $detail $status $pill 'Get latest' { param($s, $e) Open-DriverLink $s.Tag } (Get-GpuUpdateUrl $g.Name)))
    }
    if (-not $gpus) { [void]$panel.Children.Add((New-CheckCard 'info' 'No graphics card found' 'RGF21 could not read a graphics adapter here.')) }
    else { [void]$panel.Children.Add((New-ActionCard 0xE895 'Clean driver install' 'Remove the old graphics driver and install a clean, debloated new one (DDU + only the display driver).' 'Open' { Show-Page 'GpuClean' })) }

    # Network driver (brief - the generic Windows one adds latency).
    try {
        $nic = @(Get-NetAdapter -Physical -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' })[0]
        if ($nic) {
            [void]$panel.Children.Add((New-SectionTitle 'Network driver'))
            $generic = ($nic.DriverProvider -eq 'Microsoft')
            $nd = "$($nic.DriverProvider) driver"
            if ($nic.DriverVersionString) { $nd += ", version $($nic.DriverVersionString)" }
            if ($generic) {
                [void]$panel.Children.Add((New-DriverCard $nic.InterfaceDescription "Windows' generic driver - the official one from your PC or motherboard maker usually lowers latency and adds power options." 'warn' 'Generic' 'Device Manager' { Start-Process devmgmt.msc }))
            } else {
                [void]$panel.Children.Add((New-DriverCard $nic.InterfaceDescription $nd 'ok' 'Official' '' $null))
            }
        }
    } catch { }

    # Device health: anything Windows flags, but NOT the audio devices RGF21 intentionally disables.
    [void]$panel.Children.Add((New-SectionTitle 'Device health'))
    $prob = @()
    try { $prob = @(Get-CimInstance Win32_PnPEntity -Filter 'ConfigManagerErrorCode <> 0 AND ConfigManagerErrorCode <> 22' -ErrorAction SilentlyContinue) } catch { }
    if ($prob.Count) {
        $names = ($prob | Select-Object -First 6 | ForEach-Object { '- ' + $_.Name }) -join "`n"
        if ($prob.Count -gt 6) { $names += "`n- ..." }
        [void]$panel.Children.Add((New-CheckCard 'warn' ("$($prob.Count) device(s) have a driver problem") ("Windows has flagged these in Device Manager:`n$names`n`nOpen Device Manager, right-click each one and choose Update driver, or install it from the maker's site.")))
        [void]$panel.Children.Add((New-ActionCard 0xE975 'Open Device Manager' 'See the flagged devices and update their drivers.' 'Open' { Start-Process devmgmt.msc }))
    } else {
        [void]$panel.Children.Add((New-CheckCard 'ok' 'All devices have working drivers' 'Nothing in Device Manager is flagged with a driver problem (the audio devices RGF21 disables on purpose don''t count).'))
    }

    # Where Windows' own driver updates live.
    [void]$panel.Children.Add((New-SectionTitle 'Update sources'))
    [void]$panel.Children.Add((New-ActionCard 0xE895 'Windows Update' 'Windows delivers many driver and security updates here. Check it regularly - and after a clean Windows install.' 'Open' { Open-DriverLink 'ms-settings:windowsupdate' }))
    if ($IsLaptop) {
        [void]$panel.Children.Add((New-ActionCard 0xE88E 'Laptop chipset and firmware' 'Chipset, Wi-Fi and firmware updates for a laptop come from your laptop maker''s own app or support page (Armoury Crate, Lenovo Vantage, MSI Center, etc.), not from NVIDIA or AMD.' '' $null))
    }
    $panel
}

# --- Clean driver install (4.4.2) ------------------------------------------------------------------
# Remove the old graphics driver and put a clean, debloated new one on. The work is in the packs:
# the free pack reads the card, installs NVIDIA's newest driver with only the display driver and
# opens DDU / NVCleanstall; the Premium pack does the one-click remove (DDU, silent) + reinstall.
# Everything is downloaded and signature-checked before the PC is touched, a restore point comes
# first, and Windows Update is paused from adding its own driver only while the driver is swapped.
$script:GpuClean = $null          # what the last check found (from the free pack's Get-GpuCleanInfo)
$script:GcScanQueued = $false
$script:GcLastId = ''
$script:GcPendingId = ''
$script:GcOpt = @{ physx = $true; hda = $false; app = $false }
$script:GcInstaller = @{ AMD = ''; Intel = '' }

# The page asks for a check once; it starts after the current job (if any) is over.
function Request-GcScan {
    if ($script:GcScanQueued) { return }
    $script:GcScanQueued = $true
    $t = New-Object Windows.Threading.DispatcherTimer
    $t.Interval = [TimeSpan]::FromMilliseconds(400)
    $t.Add_Tick({
        param($s, $e)
        if ($script:Job) { return }   # try again on the next tick
        $s.Stop(); $script:GcScanQueued = $false
        if (-not $script:GpuClean -and $script:Page -eq 'GpuClean' -and -not $script:SearchActive) { Start-Work 'action' @{} $false 'gpuclean-scan' }
    })
    $t.Start()
}

function Get-GcActionId([string]$Kind, [string]$Vendor) {
    $o = $script:GcOpt
    $opt = 'physx={0},hda={1},app={2},rp=1' -f [int][bool]$o.physx, [int][bool]$o.hda, [int][bool]$o.app
    $path = ''
    if ($script:GcInstaller.ContainsKey($Vendor) -and $script:GcInstaller[$Vendor]) { $path = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($script:GcInstaller[$Vendor])) }
    "$Kind|$Vendor|$opt|$path"
}

function Start-GcAction([string]$Id, [string]$Title, [string]$Text, [string]$Ok) {
    $script:GcPendingId = $Id
    Show-Dialog $Title $Text $Ok 'Cancel' { $script:GcLastId = $script:GcPendingId; Write-UiLog "$($DialogTitle.Text)..."; Start-Work 'action' @{} $false $script:GcPendingId }
}

function New-GcToggle([string]$Key, [string]$Title, [string]$Desc) {
    $card = New-Card; $card.Padding = Th 16 12 16 12; $card.Margin = Th 0 0 0 6
    $g = New-Columns 'Star', 'Auto'
    $sp = New-Object Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
    [void]$sp.Children.Add((New-Text $Title 13.5 '#F4F4F5' -Bold))
    $d = New-Text $Desc 12.5 '#93939C' -Wrap; $d.Margin = Th 0 2 0 0
    [void]$sp.Children.Add($d)
    [void]$g.Children.Add($sp)
    $cb = New-Object Windows.Controls.CheckBox
    $cb.Style = $window.FindResource('Toggle'); $cb.IsChecked = [bool]$script:GcOpt[$Key]
    $cb.VerticalAlignment = 'Center'; $cb.Margin = Th 16 0 0 0; $cb.Tag = $Key
    $cb.Add_Click({ param($s, $e) $script:GcOpt[[string]$s.Tag] = [bool]$s.IsChecked })
    [Windows.Controls.Grid]::SetColumn($cb, 1)
    [void]$g.Children.Add($cb)
    $card.Child = $g
    $card
}

# A Premium action card: the real button with Premium, an Unlock button without.
function New-GcPremiumCard([int]$Glyph, [string]$Title, [string]$Desc, [string]$Button, [scriptblock]$OnClick, [bool]$Enabled = $true, $Tag = $null) {
    if (-not $script:IsPremium) { return (New-ActionCard $Glyph "$Title (Premium)" $Desc 'Unlock' { Show-Unlock }) }
    $c = New-ActionCard $Glyph $Title $Desc $Button $OnClick $Tag
    if (-not $Enabled) { foreach ($ch in $c.Child.Children) { if ($ch -is [Windows.Controls.Button]) { $ch.IsEnabled = $false } } }
    $c
}

function Select-GcInstaller([string]$Vendor) {
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = "Pick the $Vendor driver installer you downloaded"
    $dlg.Filter = 'Installer (*.exe)|*.exe'
    $dl = Join-Path $env:USERPROFILE 'Downloads'; if (Test-Path -LiteralPath $dl) { $dlg.InitialDirectory = $dl }
    if (-not $dlg.ShowDialog($window)) { return }
    $org = $(if ($Vendor -eq 'AMD') { 'Advanced Micro Devices' } else { 'Intel Corporation' })
    $why = $null
    try {
        $sig = Get-AuthenticodeSignature -LiteralPath $dlg.FileName -ErrorAction Stop
        if ($sig.Status -ne 'Valid') { $why = "its signature is $($sig.Status)" }
        elseif ([string]$sig.SignerCertificate.Subject -notmatch ('O="?' + [regex]::Escape($org))) { $why = "it is not signed by $org" }
    } catch { $why = 'its signature could not be read' }
    if ($why) { Show-Dialog 'Not an official installer' "RGF21 won't use that file: $why. Download the driver again from the official $Vendor site."; return }
    $script:GcInstaller[$Vendor] = $dlg.FileName
    Write-UiLog "$Vendor installer picked: $([IO.Path]::GetFileName($dlg.FileName)) (signed by $org)."
    Show-Page 'GpuClean'
}

function New-GpuCleanContent {
    $panel = New-Object Windows.Controls.StackPanel
    if (-not (Get-Command Get-GpuCleanInfo -ErrorAction SilentlyContinue)) {
        [void]$panel.Children.Add((New-CheckCard 'info' 'Not ready yet' 'This page needs the newest RGF21 tools from our server. Restart RGF21 to get them.'))
        return $panel
    }
    $info = $script:GpuClean
    if (-not $info) {
        [void]$panel.Children.Add((New-CheckCard 'info' 'Checking your graphics card...' 'Reading your card and driver, and asking NVIDIA for its newest driver. This takes a few seconds.'))
        Request-GcScan
        return $panel
    }
    if ($info.Error) {
        [void]$panel.Children.Add((New-CheckCard 'warn' 'Couldn''t check your graphics card' ("RGF21 could not read your card or driver: $($info.Error)")))
        [void]$panel.Children.Add((New-ActionCard 0xE72C 'Check again' 'Try the check again.' 'Check' { $script:GpuClean = $null; Show-Page 'GpuClean' }))
        return $panel
    }
    [void]$panel.Children.Add((New-CheckCard 'info' 'A clean driver, without the extras' 'An old driver installed over and over leaves files, settings and background apps behind. Here RGF21 removes the old driver and installs a fresh one with only what games need. It downloads and checks everything first, makes a restore point, and your screen will go black or flicker for a moment. A restart finishes it.'))
    if ($info.WuBlocked) {
        $since = $(if ($info.WuSince) { " on $($info.WuSince)" } else { '' })
        [void]$panel.Children.Add((New-BannerCard 'Windows driver updates are paused' "RGF21 paused them$since while your driver was swapped, so Windows can't slip its own driver in. Turn them back on once your new driver is installed." 'Turn back on' { Start-Work 'action' @{} $false 'gpuclean-wu' }))
    }
    if ($info.Vm) {
        [void]$panel.Children.Add((New-CheckCard 'warn' 'This is a virtual machine' 'Graphics drivers in a virtual machine come from the VM software (VMware Tools, Hyper-V, VirtualBox Guest Additions). Nothing to do here.'))
        return $panel
    }
    if ($info.OnBattery) { [void]$panel.Children.Add((New-CheckCard 'warn' 'Plug in your charger' 'A laptop must not run out of battery while its graphics driver is swapped. RGF21 will not start until it is plugged in.')) }
    if ($info.Hybrid) { [void]$panel.Children.Add((New-CheckCard 'warn' 'Laptop with two graphics chips' 'Your laptop has a built-in graphics chip plus a graphics card. Only the card''s driver is swapped, the built-in one keeps your screen on. If your laptop has a MUX switch ("dGPU only", "Ultimate" or "Discrete" mode in Armoury Crate, Vantage, MSI Center...), switch it to Hybrid / Optimus / Standard first and restart.')) }

    $byVendor = [ordered]@{}
    foreach ($g in @($info.Gpus | Sort-Object { -[int][bool]$_.Discrete })) { if ($g.Vendor -and -not $byVendor.Contains($g.Vendor)) { $byVendor[$g.Vendor] = $g } }
    if (-not $byVendor.Count) { [void]$panel.Children.Add((New-CheckCard 'info' 'No NVIDIA, AMD or Intel graphics found' 'RGF21 could not find a graphics card it knows. Get the driver from your PC maker.')) }

    foreach ($v in $byVendor.Keys) {
        $g = $byVendor[$v]
        [void]$panel.Children.Add((New-SectionTitle "$v graphics"))
        $detail = $(if ($g.Basic) { 'No driver right now: Windows uses its basic display driver.' } else { "Driver $($g.Version)" + $(if ($g.Date) { ", released $($g.Date)" } else { '' }) })
        $status = 'info'; $pill = ''
        if ($v -eq 'NVIDIA') {
            if ($info.NvLatest) {
                $detail += ". Newest from NVIDIA: $($info.NvLatest)."
                if ($g.Basic) { $status = 'warn'; $pill = 'No driver' }
                elseif ($g.Version -eq $info.NvLatest) { $status = 'ok'; $pill = 'Newest' }
                else { $status = 'warn'; $pill = 'Update available' }
            } elseif ($info.NvError) { $detail += ". Newest: couldn't check ($($info.NvError))" }
        } elseif ($g.Basic) { $status = 'warn'; $pill = 'No driver' }
        $shown = $(if ($g.Basic) { "$v graphics card" } else { $g.Name })
        [void]$panel.Children.Add((New-DriverCard $shown $detail $status $pill '' $null))

        if ($v -eq 'NVIDIA') {
            $ver = $(if ($info.NvLatest) { $info.NvLatest } else { 'the newest driver' })
            [void]$panel.Children.Add((New-GcToggle 'physx' 'Keep PhysX' 'Some older games (Borderlands 2, Mirror''s Edge, Batman Arkham) need it. Small and harmless.'))
            [void]$panel.Children.Add((New-GcToggle 'hda' 'HDMI / DisplayPort sound' 'Only needed if sound plays through your monitor''s or TV''s speakers. Off = one less audio device.'))
            [void]$panel.Children.Add((New-GcToggle 'app' 'Also remove the NVIDIA App / GeForce Experience' 'Used by Clean reinstall and Remove. Off keeps them (Instant Replay, game filters). The new driver never installs them either way.'))
            [void]$panel.Children.Add((New-GcPremiumCard 0xE895 'Clean reinstall' "Best result, one click: removes the old driver completely with DDU, then installs NVIDIA $ver with only the display driver. Windows Update is paused while it swaps. About 5 to 10 minutes, then one restart." 'Clean reinstall' {
                Start-GcAction (Get-GcActionId 'gpuclean-full' 'NVIDIA') 'Clean reinstall' 'RGF21 will download NVIDIA''s newest driver and DDU and check both, make a restore point, pause Windows Update''s drivers, remove the old driver with DDU and install the new one.

Your screen will go black or flicker and the resolution can drop for a moment - that is normal. Close your games, don''t turn the PC off, and restart when it is done.' 'Start'
            }))
            [void]$panel.Children.Add((New-ActionCard 0xE896 'Install clean driver' "Installs NVIDIA $ver over the old one with NVIDIA's own clean install: only the display driver, no GeForce Experience, NVIDIA App or telemetry. The old driver's settings are reset." 'Install' {
                Start-GcAction (Get-GcActionId 'gpuclean-install' 'NVIDIA') 'Install clean driver' 'RGF21 will download NVIDIA''s newest driver, check its signature, make a restore point and install only the display driver (clean install).

Your screen will flicker or go black for a moment - that is normal. Close your games and restart when it is done.' 'Install'
            }))
            [void]$panel.Children.Add((New-GcPremiumCard 0xE74D 'Remove old driver only' 'Removes the NVIDIA driver with DDU and pauses Windows Update''s drivers, for installing a driver of your choice afterwards. You stay on a basic low-resolution display until then.' 'Remove' {
                Start-GcAction (Get-GcActionId 'gpuclean-remove' 'NVIDIA') 'Remove the NVIDIA driver?' 'RGF21 will make a restore point, pause Windows Update''s drivers and remove the NVIDIA driver with DDU. Your screen goes to a basic low resolution until you install a driver (Install clean driver above, or your own).' 'Remove'
            }))
        } elseif ($v -eq 'AMD' -or ($v -eq 'Intel' -and $g.Discrete -and -not $info.Laptop)) {
            $site = $(if ($v -eq 'AMD') { 'https://www.amd.com/en/support/download/drivers.html' } else { 'https://www.intel.com/content/www/us/en/download/785597/intel-arc-iris-xe-graphics-windows.html' })
            $howTo = $(if ($v -eq 'AMD') { 'In AMD''s installer choose Additional options > Driver Only (or Minimal) for the lightest install.' } else { 'In Intel''s installer tick "Clean install" if it is offered.' })
            [void]$panel.Children.Add((New-CheckCard 'info' "How it works for $v" "$v has no official silent install, so RGF21 removes the old driver and then opens $v's own installer for you. $howTo RGF21 can't read $v's newest version by itself - the official page always has it."))
            [void]$panel.Children.Add((New-ActionCard 0xE774 "1. Get the $v driver" "Opens $v's official driver page. Download the newest driver for your card." 'Open' { param($s, $e) Open-DriverLink $s.Tag } $site))
            $picked = $script:GcInstaller[$v]
            $pd = $(if ($picked) { "Picked: $([IO.Path]::GetFileName($picked)) (official signature checked)." } else { 'Pick the file you just downloaded. RGF21 only uses it if it is officially signed by ' + $v + '.' })
            [void]$panel.Children.Add((New-ActionCard 0xE8E5 '2. Pick the installer' $pd 'Pick file' { param($s, $e) Select-GcInstaller ([string]$s.Tag) } $v))
            [void]$panel.Children.Add((New-GcPremiumCard 0xE895 '3. Clean reinstall' "Removes the old $v driver completely with DDU (Windows Update paused), then opens the installer you picked. When it has finished, turn Windows Update's drivers back on here." 'Clean reinstall' {
                param($s, $e)
                $vn = [string]$s.Tag
                Start-GcAction (Get-GcActionId 'gpuclean-full' $vn) 'Clean reinstall' "RGF21 will download DDU and check it, make a restore point, pause Windows Update's drivers, remove the old $vn driver and open your $vn installer.`n`nYour screen will go black or low resolution for a moment - that is normal. Close your games and finish the installer." 'Start'
            } ([bool]$picked) $v))
            [void]$panel.Children.Add((New-GcPremiumCard 0xE74D 'Remove old driver only' "Removes the $v driver with DDU and pauses Windows Update's drivers, for installing a driver of your choice afterwards." 'Remove' {
                param($s, $e)
                $vn = [string]$s.Tag
                Start-GcAction (Get-GcActionId 'gpuclean-remove' $vn) "Remove the $vn driver?" "RGF21 will make a restore point, pause Windows Update's drivers and remove the $vn driver with DDU. Your screen goes to a basic low resolution until you install a driver." 'Remove'
            } $true $v))
        } else {
            [void]$panel.Children.Add((New-ActionCard 0xE774 'Intel graphics built into the processor' 'Laptop and built-in Intel graphics get the right driver from your PC maker or Intel''s Driver & Support Assistant; RGF21 doesn''t swap them, so your screen always keeps a working driver.' 'Open Intel' { Open-DriverLink 'https://www.intel.com/content/www/us/en/support/detect.html' }))
        }
    }

    [void]$panel.Children.Add((New-SectionTitle 'Do it yourself'))
    [void]$panel.Children.Add((New-ActionCard 0xE90F 'Display Driver Uninstaller (DDU)' 'The tool the pros use to remove a graphics driver completely. RGF21 downloads the newest one from wagnardsoft.com, checks its signature and opens it. Pick GPU and your brand, then Clean and restart.' 'Open DDU' { Start-Work 'action' @{} $false 'gpuclean-ddu' }))
    if ($byVendor.Contains('NVIDIA')) {
        [void]$panel.Children.Add((New-ActionCard 0xE90F 'NVCleanstall (TechPowerUp)' 'Pick exactly which NVIDIA driver parts to install, by hand. RGF21 installs it with winget and opens it. Install clean driver above does the same debloat automatically.' 'Open' { Start-Work 'action' @{} $false 'gpuclean-nvcs' }))
    }
    [void]$panel.Children.Add((New-CheckCard 'info' 'Why not Safe Mode?' 'DDU is most thorough in Safe Mode, but Safe Mode only accepts your Windows password, not a PIN, fingerprint or face, so people who only use a PIN can get stuck. RGF21 runs DDU in normal Windows, which works well for a driver swap. If you want Safe Mode anyway, use Open DDU.'))
    [void]$panel.Children.Add((New-ActionCard 0xE72C 'Check again' "Last checked at $($info.Time)." 'Check' { $script:GpuClean = $null; Show-Page 'GpuClean' }))
    $panel
}

# --- In-game FPS capture (#9, Intel PresentMon) ----------------------------------------------
# PresentMon.exe (MIT, github.com/GameTechDev/PresentMon) ships beside the app's exe and records
# real present events via ETW while a game runs. Optional: if the exe is missing (dev run, or an
# antivirus removed it) the feature just shows a notice and the rest of the app is unaffected.
$script:FpsCapturing = $false
$script:FpsProc = $null
$script:FpsTimer = $null
$script:FpsSlot = $null
$script:FpsGame = $null
$script:FpsCsv = $null
$script:FpsEndAt = $null
$script:FpsKillAt = $null
$script:FpsCountLabel = $null
$script:FpsPick = $null
$script:FpsError = $null
$script:FpsTimedOut = $false
$script:FpsSecs = 20
$script:PmInstalling = $false   # a PresentMon auto-download is in progress

function Stop-FpsCapture {
    try { if ($script:FpsTimer) { $script:FpsTimer.Stop() } } catch { }
    try { if ($script:FpsProc -and -not $script:FpsProc.HasExited) { $script:FpsProc.Kill() } } catch { }
    $script:FpsCapturing = $false
}

# --- Premium / Activate page -----------------------------------------------------------------
# Re-check Premium with the bot for the connected Discord account (handy right after a purchase or /resetpc).
function Recheck-DiscordPremium {
    if (-not $PremiumApiUrl) { Show-Toast 'Discord Premium isn''t set up in this copy.' 'info'; return }
    if (-not $script:DiscordToken) { Show-Toast 'Restart RGF21 and connect Discord first, then try again.' 'info'; return }
    Show-Toast 'Checking your Discord...' 'info'
    Start-PremiumCheck {
        param($res)
        if ($res -and $res.State -eq 'revoked') { return }   # the sign-in-again dialog is already up
        if ($script:Page -eq 'Activate' -and -not $script:SearchActive) { Show-Page 'Activate' }
        if ($res -and $res.State -eq 'mismatch') { Show-Toast 'Premium is linked to another PC. Run /resetpc in our Discord to move it here.' 'warn' }
        elseif ($script:DiscordPremium) { Show-Toast 'Premium is active on this PC - thanks!' 'ok' }
        elseif (-not $res -or $res.State -ne 'ok') { Show-Toast 'Couldn''t reach Discord. Check your internet and try again.' 'warn' }
        else { Show-Toast 'No Premium on your Discord account yet. If you just paid, wait a few seconds and try again.' 'warn' }
    }
}

# "Buy Premium": opens the website (rgf21.com: Discord login -> Stripe checkout). /premium in Discord also works.
function Open-PremiumBuy {
    if ($PremiumBuyUrl) { Open-DriverLink $PremiumBuyUrl }
    elseif ($DiscordInviteUrl) { Open-DriverLink $DiscordInviteUrl }
    elseif ($StoreUrl) { Open-DriverLink $StoreUrl }
    else { Show-Dialog 'Buy Premium' 'Join the RGF21 Discord server and type /premium in any channel. The RGF21 bot sends you a secure Stripe checkout link. After paying, come back here and press Re-check.' }
}

# --- Premium time left ---------------------------------------------------------------------
# When Discord Premium ends (local time): the bot's expiresAt (Unix ms) from the last check, or
# offline the 'pe' claim of the signed token saved for this PC. $null when it isn't known.
function Get-PremiumEnd {
    if (-not $script:DiscordPremium) { return $null }
    $ms = [long]$script:PremiumExpiresAt
    if ($ms -le 0) {
        try {
            $s = Read-DiscordSession
            if ($s -and $s.PremiumToken) {
                $c = Test-PremiumToken ([string]$s.PremiumToken) ([string]$s.Id)
                if ($c -and $c.pe) { $ms = [long]$c.pe * 1000; $script:PremiumExpiresAt = $ms }
            }
        } catch { }
    }
    if ($ms -gt 0) { return [DateTimeOffset]::FromUnixTimeMilliseconds($ms).LocalDateTime }
    $null
}

# '12 days left', '1 day 5 hours left', '7 hours left', 'less than 1 hour left'.
function Format-TimeLeft([TimeSpan]$Left) {
    if ($Left.TotalMinutes -le 0) { return 'ends now' }
    $d = [int][Math]::Floor($Left.TotalDays)
    if ($d -ge 2) { return "$d days left" }
    if ($d -eq 1) {
        $h = [int][Math]::Floor($Left.TotalHours) - 24
        if ($h -le 0) { return '1 day left' }
        return "1 day $h $(if ($h -eq 1) { 'hour' } else { 'hours' }) left"
    }
    $hh = [int][Math]::Floor($Left.TotalHours)
    if ($hh -ge 1) { return "$hh $(if ($hh -eq 1) { 'hour' } else { 'hours' }) left" }
    'less than 1 hour left'
}

# What the plan badge, the sidebar card and the Premium page show.
#   Kind: free | discord | key   Left: '12 days left' / 'Lifetime'   Until: end date text
#   Fraction: time left out of one 31-day period (0..1), or -1 when there's no meter   Lifetime: key never expires
function Get-PremiumStatus {
    $o = @{ Kind = 'free'; Left = ''; Until = ''; Fraction = -1; Lifetime = $false }
    if (-not $script:IsPremium -and -not $script:DiscordPremium) { return $o }   # status shows even while the pack loads / offline
    if ($script:DiscordPremium) {
        $o.Kind = 'discord'
        $end = Get-PremiumEnd
        if ($end) {
            $left = $end - (Get-Date)
            $o.Left = Format-TimeLeft $left
            $o.Until = $end.ToString('d MMM yyyy, HH:mm')
            $o.Fraction = [Math]::Max(0.0, [Math]::Min(1.0, [double]$left.TotalDays / 31.0))
        }
        return $o
    }
    $o.Kind = 'key'
    $L = $script:License
    if (-not $L.Expires -or $L.Expires -eq 'never') { $o.Lifetime = $true; $o.Left = 'Lifetime'; return $o }
    $exp = [datetime]::MinValue
    if ([datetime]::TryParse([string]$L.Expires, [ref]$exp)) {
        $o.Left = Format-TimeLeft ($exp.Date.AddDays(1) - (Get-Date))   # a key works through its last day
        $o.Until = $exp.ToString('d MMM yyyy')
    } else { $o.Left = "until $($L.Expires)" }
    $o
}

# The big card at the top of the Premium page: the plan, the time left and a meter.
function New-PremiumHero($St) {
    $card = New-Card; $card.Padding = Th 24 22 24 22; $card.Margin = Th 0 0 0 12
    $card.BorderBrush = Brush '#4A1A22'
    $card.Background = New-GradientBrush '#2A0F14' '#141418' 1 1
    $g = New-Columns 'Auto', 'Star', 'Auto'
    $logo = New-Object Windows.Controls.Image
    $logo.Width = 64; $logo.Height = 64; $logo.Margin = Th 0 0 20 0; $logo.VerticalAlignment = 'Center'
    [Windows.Media.RenderOptions]::SetBitmapScalingMode($logo, 'HighQuality')
    try { $logo.Source = New-LogoImage 64 } catch { }
    [void]$g.Children.Add($logo)
    $sp = New-Object Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    if ($St.Kind -eq 'free') {
        $title = 'Get Premium'
        $sub = "$PremiumPriceText. Every page and feature, on one PC."
    } elseif ($St.Lifetime) {
        $title = 'Premium - Lifetime'
        $sub = $(if ($script:License.Name) { "Licensed to $($script:License.Name). Every page is unlocked." } else { 'Every page is unlocked on this PC.' })
    } elseif ($St.Left) {
        $title = "Premium - $($St.Left)"
        $sub = $(if ($St.Until) { "Active until $($St.Until). Every page is unlocked." } else { 'Every page is unlocked.' })
    } else {
        $title = 'Premium is active'
        $sub = 'Every page is unlocked on this PC.'
    }
    $t = New-Text $title 24 '#FFFFFF' -Bold; $t.FontFamily = New-Object Windows.Media.FontFamily 'Segoe UI Variable Display, Segoe UI'
    $t.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($t)
    $d = New-Text $sub 13.5 '#C9B5B8' -Wrap; $d.Margin = Th 0 4 0 0
    [void]$sp.Children.Add($d)
    if ($St.Fraction -ge 0) {
        $m = New-Meter $St.Fraction '#E0192B' 6
        $m.Margin = Th 0 14 0 0; $m.MaxWidth = 420; $m.HorizontalAlignment = 'Left'
        [void]$sp.Children.Add($m)
        $mt = New-Text 'Each payment adds 31 days.' 11.5 '#8C7A7D'; $mt.Margin = Th 0 6 0 0
        [void]$sp.Children.Add($mt)
    }
    [void]$g.Children.Add($sp)
    if ($St.Kind -eq 'free') {
        $btn = New-Object Windows.Controls.Button
        $btn.Style = $window.FindResource('AccentBtn'); $btn.Content = 'Buy Premium'; $btn.Height = 40; $btn.MinWidth = 150
        $btn.VerticalAlignment = 'Center'; $btn.Margin = Th 20 0 0 0
        $btn.Add_Click({ Open-PremiumBuy })
        [Windows.Controls.Grid]::SetColumn($btn, 2)
        [void]$g.Children.Add($btn)
    }
    $card.Child = $g
    $card
}

# Settings page (free): automatic bug reports on/off, and what they contain.
function New-SettingsContent {
    $panel = New-Object Windows.Controls.StackPanel
    [void]$panel.Children.Add((New-SectionTitle 'Privacy'))
    $card = New-Card
    $g = New-Columns 'Auto', 'Star', 'Auto'
    $badge = New-IconBadge 0xEBE8 '#FF8D96' '#2A1115' 38
    $badge.Margin = Th 0 0 16 0
    [void]$g.Children.Add($badge)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Text 'Send automatic bug reports' 14.5 '#F4F4F5' -Bold))
    $d = New-Text 'When something fails (a crash, a tweak or install that fails, a download that fails its security check), RGF21 sends a short report so we can fix it: app version, Windows build, what failed, the error and the last lines of the activity log. Your Windows user name, PC name and folders are removed first; your Discord id is added only when you are signed in. No PC specs, files or location. At most 5 per session.' 13 '#93939C' -Wrap
    $d.Margin = Th 0 3 0 0
    [void]$sp.Children.Add($d)
    [void]$g.Children.Add($sp)
    $cb = New-Object Windows.Controls.CheckBox
    $cb.Style = $window.FindResource('Toggle')
    $cb.IsChecked = [bool]$script:BugReportsOn
    $cb.VerticalAlignment = 'Center'; $cb.Margin = Th 16 0 0 0
    $cb.Add_Click({
        param($s, $e)
        $script:BugReportsOn = [bool]$s.IsChecked
        Set-AppSetting 'BugReports' $script:BugReportsOn
        Write-UiLog $(if ($script:BugReportsOn) { 'Automatic bug reports: on' } else { 'Automatic bug reports: off' })
        Show-Toast $(if ($script:BugReportsOn) { 'Automatic bug reports are on. Thanks for helping fix RGF21.' } else { 'Automatic bug reports are off.' }) 'info'
    })
    [Windows.Controls.Grid]::SetColumn($cb, 2)
    [void]$g.Children.Add($cb)
    $card.Child = $g
    [void]$panel.Children.Add($card)
    [void]$panel.Children.Add((New-ActionCard 0xE8A7 'Privacy policy' 'What RGF21 sends, why, and how long it is kept.' 'Open' { try { Start-Process 'https://rgf21.com/privacy' } catch { } }))
    $panel
}

function New-ActivateContent {
    $panel = New-Object Windows.Controls.StackPanel
    $discordOn = [bool]$PremiumApiUrl

    [void]$panel.Children.Add((New-PremiumHero (Get-PremiumStatus)))
    if ($script:DiscordPremium -or $script:IsPremium) {
        if ($script:DiscordPremium -and -not $script:PackLoaded) {
            if ($script:PackState -eq 'loading' -or $script:PremCheck) {
                [void]$panel.Children.Add((New-CheckCard 'info' 'Loading Premium...' 'Your Premium tweaks are coming from our server.'))
            } else {
                [void]$panel.Children.Add((New-CheckCard 'warn' 'Premium needs an internet connection' 'Your plan is active, but the Premium tweaks are delivered by our server each time and could not be loaded. Connect to the internet and press Try again.'))
                [void]$panel.Children.Add((New-ActionCard 0xE72C 'Try again' 'Load Premium from the server now.' 'Try again' { Start-PremiumCheck; Show-Page 'Activate' }))
            }
        }
        if ($script:DiscordPremium) {
            [void]$panel.Children.Add((New-CheckCard 'info' 'Locked to this PC' 'Premium works on one PC at a time. New PC? Type /resetpc in our Discord (once every 30 days).'))
            [void]$panel.Children.Add((New-ActionCard 0xE72C 'Re-check my Discord' 'Refresh Premium now. It also refreshes at launch and every few hours.' 'Re-check' { Recheck-DiscordPremium }))
            [void]$panel.Children.Add((New-CheckCard 'info' 'Your subscription' 'Type /status in our Discord to see your renewal, or /manage to change your card or cancel.'))
        } else {
            [void]$panel.Children.Add((New-ActionCard 0xE74D 'Remove this license from this PC' 'Turns Premium off here, for example before moving your key to another PC.' 'Remove' {
                Show-Dialog 'Remove the license from this PC?' 'This turns Premium off on this PC only. Your license key is not used up - you can paste it here again, or use it on another PC.' 'Remove' 'Cancel' {
                    Remove-License; Update-PremiumUi; Show-Page 'Activate'; Show-Toast 'License removed from this PC.' 'info'
                }
            }))
        }
        return $panel
    }

    if ($discordOn -and $script:HwidMismatch) {
        [void]$panel.Children.Add((New-CheckCard 'warn' 'Premium is linked to another PC' $script:HwidMismatchText))
        [void]$panel.Children.Add((New-ActionCard 0xE72C 'I ran /resetpc' 'Check again now and link Premium to this PC.' 'Re-check' { Recheck-DiscordPremium }))
    }
    if ($discordOn) {
        [void]$panel.Children.Add((New-CheckCard 'info' 'How it works' 'Buy Premium on rgf21.com (or type /premium in our Discord) and pay with Stripe. Premium then unlocks here by itself - press Re-check if you just paid.'))
        if ($script:DiscordToken) {
            [void]$panel.Children.Add((New-ActionCard 0xE72C 'Already paid?' 'Refresh Premium from your Discord account.' 'Re-check' { Recheck-DiscordPremium }))
        }
        if (-not $script:DiscordPremium -and (Test-PremiumChangesOnPc)) {
            [void]$panel.Children.Add((New-ActionCard 0xE7A7 'Undo Premium changes' 'Had Premium before? Turn its tweaks off again on this PC - no Premium needed. A restore point is made first.' 'Undo' { Start-PremiumUndo }))
        }
        return $panel   # 4.1: Premium comes from the server, so offline license keys can't unlock it
    } else {
        [void]$panel.Children.Add((New-CheckCard 'info' 'Unlock Premium' 'Premium opens every page and feature. Enter the license key you were given below. It is checked on this PC only - it works offline, nothing is sent anywhere, and it stays unlocked after you restart.'))
        if ($StoreUrl) {
            [void]$panel.Children.Add((New-ActionCard 0xE719 'Get a license key' 'Buy a key, then come back and paste it below. One-time (perpetual) and dated keys both work.' 'Buy a license' { Open-DriverLink $StoreUrl }))
        } else {
            [void]$panel.Children.Add((New-CheckCard 'info' 'Where to get a key' 'Contact the seller you got RGF21 from for a license key.'))
        }
        [void]$panel.Children.Add((New-SectionTitle 'Enter your license key'))
    }

    # Hardware lock: show this PC's id so the buyer can get a key made just for it.
    $idCard = New-Card; $idCard.Padding = Th 16 12 16 12
    $ig = New-Columns 'Star', 'Auto'
    $isp = New-Object Windows.Controls.StackPanel; $isp.VerticalAlignment = 'Center'
    [void]$isp.Children.Add((New-Text 'This PC''s ID' 12.5 '#8C8C95'))
    $idText = New-Text (Get-MachineId) 16 '#F4F4F5' -Bold; $idText.FontFamily = New-Object Windows.Media.FontFamily('Consolas'); $idText.Margin = Th 0 2 0 0
    [void]$isp.Children.Add($idText)
    [void]$isp.Children.Add((New-Text 'Keys are locked to one PC. Send this ID when you buy, so your key is made for this computer.' 11.5 '#77777F' -Wrap))
    [void]$ig.Children.Add($isp)
    $cpy = New-Object Windows.Controls.Button
    $cpy.Style = $window.FindResource('Btn'); $cpy.Content = 'Copy ID'; $cpy.Height = 34; $cpy.Padding = Th 16 0 16 0; $cpy.VerticalAlignment = 'Center'
    $cpy.Add_Click({ try { [Windows.Clipboard]::SetText((Get-MachineId)); Show-Toast 'PC ID copied.' 'ok' } catch { Show-Toast 'Could not copy - select the ID and copy it.' 'warn' } })
    [Windows.Controls.Grid]::SetColumn($cpy, 1)
    [void]$ig.Children.Add($cpy)
    $idCard.Child = $ig
    [void]$panel.Children.Add($idCard)

    $card = New-Card; $card.Padding = Th 18 16 18 16
    $sp = New-Object Windows.Controls.StackPanel
    $box = New-Object Windows.Controls.TextBox
    $box.AcceptsReturn = $true; $box.TextWrapping = 'Wrap'; $box.Height = 72; $box.VerticalScrollBarVisibility = 'Auto'
    $box.FontFamily = New-Object Windows.Media.FontFamily('Consolas'); $box.FontSize = 12
    $box.Background = Brush '#0C0C0F'; $box.Foreground = Brush '#CFCFD6'; $box.BorderBrush = Brush '#26262C'; $box.BorderThickness = Th 1 1 1 1
    $box.Padding = Th 10 8 10 8
    $script:ActivateBox = $box
    [void]$sp.Children.Add($box)
    $hint = New-Text 'Paste the whole key (it starts with CALI1.), or load a .lic file.' 11.5 '#77777F'; $hint.Margin = Th 0 6 0 0
    [void]$sp.Children.Add($hint)

    $row = New-Object Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = Th 0 12 0 0
    $act = New-Object Windows.Controls.Button
    $act.Style = $window.FindResource('AccentBtn'); $act.Content = 'Activate'; $act.Height = 36; $act.Padding = Th 20 0 20 0; $act.Margin = Th 0 0 10 0
    $act.Add_Click({
        $chk = Activate-License $script:ActivateBox.Text
        if ($chk.Valid) {
            Update-PremiumUi; Show-Page 'Activate'
            Show-Toast ("Premium unlocked" + $(if ($chk.Name) { " - licensed to $($chk.Name)." } else { '.' })) 'ok'
        } else {
            $msg = switch ($chk.Reason) { 'expired' { 'That key has expired. Ask the seller for a new one.' } 'unbound' { 'That key isn''t locked to a PC. Keys must be made for this PC''s ID shown above.' } 'machine' { 'That key is for a different PC. Keys are locked to one computer - get one made for this PC''s ID shown above.' } 'empty' { 'Paste your license key first.' } default { 'That key is not valid. Check you copied all of it.' } }
            Show-Toast $msg 'warn'
        }
    })
    [void]$row.Children.Add($act)
    $load = New-Object Windows.Controls.Button
    $load.Style = $window.FindResource('Btn'); $load.Content = 'Load .lic file'; $load.Height = 36; $load.Padding = Th 16 0 16 0
    $load.Add_Click({
        $dlg = New-Object Microsoft.Win32.OpenFileDialog
        $dlg.Filter = 'License files (*.lic)|*.lic|All files (*.*)|*.*'; $dlg.Title = 'Choose your license file'
        if ($dlg.ShowDialog()) {
            try { $script:ActivateBox.Text = (Get-Content -LiteralPath $dlg.FileName -Raw).Trim() } catch { Show-Toast 'Could not read that file.' 'warn'; return }
            $chk = Activate-License $script:ActivateBox.Text
            if ($chk.Valid) { Update-PremiumUi; Show-Page 'Activate'; Show-Toast ("Premium unlocked" + $(if ($chk.Name) { " - licensed to $($chk.Name)." } else { '.' })) 'ok' }
            elseif ($chk.Reason -eq 'machine') { Show-Toast 'That key is for a different PC. Keys are locked to one computer.' 'warn' }
            elseif ($chk.Reason -eq 'unbound') { Show-Toast 'That key isn''t locked to a PC. Keys must be made for this PC''s ID.' 'warn' }
            elseif ($chk.Reason -eq 'expired') { Show-Toast 'That key has expired.' 'warn' }
            else { Show-Toast 'That file is not a valid license key.' 'warn' }
        }
    })
    [void]$row.Children.Add($load)
    [void]$sp.Children.Add($row)
    $card.Child = $sp
    [void]$panel.Children.Add($card)
    $panel
}

# --- Help and About pages --------------------------------------------------------------------
# Opens the RGF21 Discord server (support and Premium).
function Open-CaliDiscord {
    if ($DiscordInviteUrl) { Open-DriverLink $DiscordInviteUrl }
    else { Show-Toast 'The Discord invite isn''t set in this copy yet.' 'info' }
}

# One short question and answer, with optional buttons on the right (@{ Text; Style; Click }).
function New-FaqCard([string]$Q, [string]$A, $Buttons = @()) {
    $card = New-Card
    $g = New-Columns 'Star', 'Auto'
    $sp = New-Object Windows.Controls.StackPanel; $sp.VerticalAlignment = 'Center'
    [void]$sp.Children.Add((New-Text $Q 14.5 '#F4F4F5' -Bold))
    $a = New-Text $A 13 '#93939C' -Wrap; $a.Margin = Th 0 4 0 0
    [void]$sp.Children.Add($a)
    [void]$g.Children.Add($sp)
    if (@($Buttons).Count) {
        $row = New-Object Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.VerticalAlignment = 'Center'; $row.Margin = Th 16 0 0 0
        foreach ($b in @($Buttons)) {
            $btn = New-Object Windows.Controls.Button
            $btn.Style = $window.FindResource($(if ($b.Style) { $b.Style } else { 'Btn' }))
            $btn.Content = $b.Text; $btn.MinWidth = 96; $btn.Margin = Th 8 0 0 0; $btn.IsEnabled = -not $script:Busy
            $btn.Add_Click($b.Click)
            [void]$row.Children.Add($btn)
        }
        [Windows.Controls.Grid]::SetColumn($row, 1)
        [void]$g.Children.Add($row)
    }
    $card.Child = $g
    $card
}



# Builds a shareable report with personal identifiers stripped out.
function Build-SupportReport {
    $u = [regex]::Escape("$env:USERNAME"); $pcn = [regex]::Escape("$env:COMPUTERNAME")
    # The Discord display name - redacted globally (no word boundaries) so names with spaces,
    # punctuation or non-Latin characters are still caught wherever they appear in the log.
    $dn = ''; try { if ($DiscordName -and "$DiscordName".Trim()) { $dn = [regex]::Escape("$DiscordName".Trim()) } } catch { }
    $redact = {
        param($s)
        if (-not $s) { return $s }
        # PC name first, then username (one can be a substring of the other); \b so we don't cut words.
        $s = [regex]::Replace($s, '\b' + $pcn + '\b', '<pc>', 'IgnoreCase')
        $s = [regex]::Replace($s, '\b' + $u + '\b', '<user>', 'IgnoreCase')
        $s = $s -replace '(\d{1,3}\.){3}\d{1,3}', '<ip>'
        if ($dn) { $s = [regex]::Replace($s, $dn, '<discord>', 'IgnoreCase') }
        $s
    }
    $sb = New-Object Text.StringBuilder
    [void]$sb.AppendLine("RGF21 $AppVersion - support report")
    [void]$sb.AppendLine((Get-Date).ToString('yyyy-MM-dd HH:mm'))
    [void]$sb.AppendLine('Personal details (username, PC name, IP address, Discord) are removed.')
    [void]$sb.AppendLine('')
    if ($script:Report) {
        [void]$sb.AppendLine('== This PC ==')
        foreach ($i in $script:Report.Info) { [void]$sb.AppendLine((& $redact ('{0}: {1}' -f $i.Label, $i.Value))) }
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('== Health checks ==')
        foreach ($c in $script:Report.Checks) { [void]$sb.AppendLine((& $redact ('[{0}] {1}: {2}' -f $c.Status, $c.Title, $c.Detail))) }
        [void]$sb.AppendLine('')
    }
    $list = @($Tweaks | Where-Object { $_.Kind -ne 'startup' -and $null -ne $script:State[$_.Id] })
    $onIds = @($list | Where-Object { $script:State[$_.Id] } | ForEach-Object { $_.Id })
    [void]$sb.AppendLine('== Tweaks ==')
    [void]$sb.AppendLine(('{0} of {1} on.' -f $onIds.Count, $list.Count))
    [void]$sb.AppendLine('On: ' + ($onIds -join ', '))
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('== Recent activity ==')
    try { foreach ($l in (Get-Content -LiteralPath $logFile -Tail 40 -ErrorAction Stop)) { [void]$sb.AppendLine((& $redact $l)) } }
    catch { [void]$sb.AppendLine('(no activity log)') }
    $sb.ToString()
}

# --- Benchmark and FPS capture: in the free pack (server), loaded here -------------------------
. ([scriptblock]::Create([string]$script:FreePack.UiBench))

function Save-SupportReport {
    $report = Build-SupportReport
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.FileName = 'rgf21-support.txt'
    $dlg.Filter = 'Text file (*.txt)|*.txt'
    try { $dlg.InitialDirectory = [Environment]::GetFolderPath('Desktop') } catch { }
    if ($dlg.ShowDialog()) {
        try { [IO.File]::WriteAllText($dlg.FileName, $report); Show-Toast 'Support report saved. Open it to check what it contains before you share it.' 'ok' }
        catch { Show-Toast "Couldn't save the report: $($_.Exception.Message)" 'warn' }
    }
}

function New-ToolsContent {
    $panel = New-Object Windows.Controls.StackPanel
    foreach ($tool in $ToolList) {
        [void]$panel.Children.Add((New-ActionCard $tool.Glyph $tool.Title $tool.Desc $tool.Button { param($s, $e) Invoke-Tool $s.Tag } $tool))
    }
    $panel
}

function Start-Install([string[]]$Ids) {
    if ($script:Busy -or -not $Ids) { return }
    $set = @{}; foreach ($i in $Ids) { $set[$i] = $true }
    Write-UiLog "Installing $($Ids.Count) item(s) with winget..."
    Start-Work 'install' $set
}

function New-InstallContent {
    $panel = New-Object Windows.Controls.StackPanel
    if (-not (Get-WingetPath)) {
        [void]$panel.Children.Add((New-CheckCard 'warn' 'winget is not available' 'This page needs "App Installer" (winget), which comes with Windows 10 and 11. Install or update it from the Microsoft Store, then open this app again.'))
        return $panel
    }
    $missing = @($InstallItems | Where-Object { $_.Rec -and -not $script:Install[$_.Id] })
    $script:MissingEssentials = @($missing | ForEach-Object { $_.Id })
    $desc = 'Everything recommended is already installed.'
    if ($missing) { $desc = 'Not installed yet: ' + (($missing | ForEach-Object { $_.Name }) -join ', ') + '.' }
    [void]$panel.Children.Add((New-BannerCard 'Gaming essentials' $desc 'Install essentials' { Start-Install $script:MissingEssentials } ([bool]$missing)))

    foreach ($cat in 'Runtimes', 'Launchers', 'Apps and tools', 'Drivers') {
        $items = @($InstallItems | Where-Object { $_.Cat -eq $cat })
        if (-not $items) { continue }
        [void]$panel.Children.Add((New-SectionTitle $cat))
        foreach ($it in $items) {
            $installed = [bool]$script:Install[$it.Id]
            $card = New-Card
            $grid = New-Columns 'Auto', 'Star', 'Auto'
            $badge = New-IconBadge $it.Glyph '#FF8D96' '#2A1115' 36
            $badge.Margin = Th 0 0 16 0
            [void]$grid.Children.Add($badge)
            $text = New-Object Windows.Controls.StackPanel
            $text.VerticalAlignment = 'Center'
            [Windows.Controls.Grid]::SetColumn($text, 1)
            $head = New-Object Windows.Controls.WrapPanel
            $title = New-Text $it.Name 14.5 '#F4F4F5' -Bold
            $title.VerticalAlignment = 'Center'
            [void]$head.Children.Add($title)
            if ($it.Rec) { [void]$head.Children.Add((New-Pill 'Recommended' '#12291C' '#4ADE80')) }
            if ($it.Paid) { [void]$head.Children.Add((New-Pill 'Paid service - free trial' '#2A2110' '#FBBF24')) }
            $wrongCpu = $it.Cpu -and $CpuVendor -and $it.Cpu -ne $CpuVendor
            if ($it.Cpu -and $it.Cpu -eq $CpuVendor) { [void]$head.Children.Add((New-Pill 'For your CPU' '#45141B' '#FFA1A8')) }
            [void]$text.Children.Add($head)
            $d = New-Text $it.Desc 13 '#93939C' -Wrap
            $d.Margin = Th 0 4 0 0
            [void]$text.Children.Add($d)
            [void]$grid.Children.Add($text)
            if ($wrongCpu) {
                $chip = New-Pill "Not for this PC ($CpuVendor CPU)" '#1F1F25' '#84848D'
                $chip.Margin = Th 16 0 0 0; $chip.VerticalAlignment = 'Center'
                [Windows.Controls.Grid]::SetColumn($chip, 2)
                [void]$grid.Children.Add($chip)
            } elseif ($installed) {
                $chip = New-Pill 'Installed' '#12291C' '#4ADE80'
                $chip.Margin = Th 16 0 0 0; $chip.VerticalAlignment = 'Center'
                [Windows.Controls.Grid]::SetColumn($chip, 2)
                [void]$grid.Children.Add($chip)
            } else {
                $btn = New-Object Windows.Controls.Button
                $btn.Style = $window.FindResource('Btn'); $btn.Content = 'Install'; $btn.MinWidth = 96
                $btn.VerticalAlignment = 'Center'; $btn.Margin = Th 16 0 0 0; $btn.IsEnabled = -not $script:Busy
                $btn.Tag = $it.Id
                [Windows.Controls.Grid]::SetColumn($btn, 2)
                if ($it.Url) {
                    $btn.Content = 'Get from AMD'; $btn.Tag = $it.Url; $btn.ToolTip = $it.Url
                    $btn.Add_Click({ param($s, $e) Start-Process $s.Tag })
                } else {
                    $btn.Add_Click({ param($s, $e) Start-Install @($s.Tag) })
                }
                [void]$grid.Children.Add($btn)
            }
            $card.Child = $grid
            [void]$panel.Children.Add($card)
        }
    }
    $note = New-Text 'Installs come straight from winget, Microsoft''s package manager. Each one is the official package from the vendor. AMD chipset drivers aren''t on winget, so that button opens AMD''s own download page. ExitLag comes from exitlag.com and only runs if it is signed by ExitLag.' 11.5 '#64646D' -Wrap
    $note.Margin = Th 2 14 0 0
    [void]$panel.Children.Add($note)
    $panel
}

function Request-Restore($Point) {
    if ($script:Busy) { return }
    $script:PendingRestore = $Point
    $when = $Point.Time.ToString('dddd d MMMM yyyy, HH:mm')
    $msg = "Your PC restarts and Windows rolls back to $when (`"$($Point.Desc)`").`n`n" +
           "Settings, drivers and programs changed after that go back, including any RGF21 switches you applied since. " +
           "Your documents, pictures and game saves are not touched.`n`n" +
           'Save anything you have open first. Restoring usually takes 10 to 20 minutes.'
    Show-Dialog "Restore to $($when)?" $msg 'Restore and restart' 'Cancel' {
        $p = $script:PendingRestore
        Write-UiLog ('Restoring to "{0}" from {1:d MMM yyyy HH:mm}. The PC will restart...' -f $p.Desc, $p.Time)
        $script:ForceClose = $true   # the restart must be able to close the app
        Start-Work 'action' @{} $false ("restore-to:$($p.Seq)")
    }
}

function New-RestoreContent {
    $panel = New-Object Windows.Controls.StackPanel
    [void]$panel.Children.Add((New-BannerCard 'Create a restore point now' 'Take a snapshot before you try something, so you can always come back to this exact state.' 'Create' {
        Write-UiLog 'Creating a restore point...'
        Start-Work 'action' @{} $false 'restore-point'
    }))

    [void]$panel.Children.Add((New-SectionTitle 'Restore points on this PC'))
    $points = @(); $problem = $null
    try { $points = @(Get-RestorePointList) } catch { $problem = $_.Exception.Message }
    if ($problem -or -not $points) {
        $msg = 'No restore points yet. Create one above, or apply some switches with "Restore point first" on.'
        if ($problem) { $msg = "Couldn't read restore points ($problem). System Protection may be off for your system drive; creating a restore point above turns it on." }
        [void]$panel.Children.Add((New-CheckCard 'info' 'Nothing to show' $msg))
    }
    $first = $true
    foreach ($p in $points) {
        $card = New-Card
        $grid = New-Columns 'Auto', 'Star', 'Auto'
        $fg = '#96969F'; $bg = '#1E1E23'
        if ($p.Desc -like 'RGF21*' -or $p.Desc -like 'cali tweaks*') { $fg = '#FF8D96'; $bg = '#2A1115' }
        $badge = New-IconBadge 0xE81C $fg $bg 36
        $badge.Margin = Th 0 0 16 0
        [void]$grid.Children.Add($badge)
        $text = New-Object Windows.Controls.StackPanel
        $text.VerticalAlignment = 'Center'
        [Windows.Controls.Grid]::SetColumn($text, 1)
        $head = New-Object Windows.Controls.WrapPanel
        $title = New-Text $p.Time.ToString('dddd d MMMM yyyy, HH:mm') 14.5 '#F4F4F5' -Bold
        $title.VerticalAlignment = 'Center'
        [void]$head.Children.Add($title)
        if ($first) { [void]$head.Children.Add((New-Pill 'Latest' '#3A141A' '#FFA1A8')) }
        [void]$text.Children.Add($head)
        $label = $p.Desc
        if ($p.Desc -like 'RGF21*' -or $p.Desc -like 'cali tweaks*') { $label = 'Made by RGF21 before applying changes' }
        $d = New-Text "$label  -  $($p.Type)" 13 '#93939C' -Wrap
        $d.Margin = Th 0 4 0 0
        [void]$text.Children.Add($d)
        [void]$grid.Children.Add($text)
        $btn = New-Object Windows.Controls.Button
        $btn.Style = $window.FindResource('Btn'); $btn.Content = 'Restore'; $btn.MinWidth = 96
        $btn.VerticalAlignment = 'Center'; $btn.Margin = Th 16 0 0 0; $btn.IsEnabled = -not $script:Busy
        $btn.Tag = $p
        [Windows.Controls.Grid]::SetColumn($btn, 2)
        $btn.Add_Click({ param($s, $e) Request-Restore $s.Tag })
        [void]$grid.Children.Add($btn)
        $card.Child = $grid
        [void]$panel.Children.Add($card)
        $first = $false
    }

    $foot = New-Object Windows.Controls.StackPanel
    $foot.Margin = Th 2 14 0 0
    [void]$foot.Children.Add((New-Text 'Windows keeps restore points for a few weeks and deletes the oldest when space runs low.' 11.5 '#64646D' -Wrap))
    $rstrui = New-Object Windows.Controls.Button
    $rstrui.Style = $window.FindResource('LinkBtn'); $rstrui.Content = 'Open the Windows System Restore window instead'
    $rstrui.HorizontalAlignment = 'Left'; $rstrui.Margin = Th 0 6 0 0
    $rstrui.Add_Click({ Start-Process "$env:SystemRoot\System32\rstrui.exe" })
    [void]$foot.Children.Add($rstrui)
    [void]$panel.Children.Add($foot)
    $panel
}

# --- Fortnite page ---
# How a Fortnite value reads in its picker.
function Get-ValueText([string]$Id, $Value) {
    $st = $script:FnValues[$Id]
    if ($st) { foreach ($c in $st.Choices) { if (Test-IniValue $c[1] $Value) { return ($c[0] -replace '\s+\(now\)$', '') } } }
    if ([string]::IsNullOrEmpty([string]$Value)) { return 'not set' }
    [string]$Value
}

# --- Connection test page ---
function Get-PingColor($Ms) {
    if ($null -eq $Ms) { return '#64646D' }
    if ($Ms -lt 30) { return '#4ADE80' }
    if ($Ms -lt 80) { return '#FBBF24' }
    '#F87171'
}

function New-NetTile([string]$Value, [string]$Label, [string]$Color) {
    $card = New-Card
    $card.Margin = Th 0 0 10 0
    $card.Padding = Th 18 14 18 14
    $sp = New-Object Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-Text $Value 26 $Color -Bold))
    $l = New-Text $Label 12.5 '#8C8C95'
    $l.Margin = Th 0 2 0 0
    [void]$sp.Children.Add($l)
    $card.Child = $sp
    $card
}

# New-NetTestContent and the connection test page: in the free pack (server), loaded here.
. ([scriptblock]::Create([string]$script:FreePack.UiNet))

# --- GPU performance -------------------------------------------------------------------------------
# One sidebar tab for both vendors. The person picks NVIDIA or AMD; the pick is remembered, and the
# NVIDIA and AMD pages behind it work as before.
$gpuChoiceFile = Join-Path $DataDir 'gpu-choice.txt'
$script:GpuChoice = $null
try { $c = (Get-Content -LiteralPath $gpuChoiceFile -ErrorAction Stop | Select-Object -First 1).Trim(); if ('NVIDIA', 'AMD' -contains $c) { $script:GpuChoice = $c } } catch { }
$GpuNames = @{
    NVIDIA = [string](@($gpuList | Where-Object Name -match 'NVIDIA') | Select-Object -First 1).Name
    AMD    = [string](@($gpuList | Where-Object { Test-AmdGpu $_ }) | Select-Object -First 1).Name
}

function Set-GpuChoice([string]$Vendor) {
    $script:GpuChoice = $Vendor
    try { Set-Content -LiteralPath $gpuChoiceFile -Value $Vendor } catch { }
    Show-Page 'GPU'
}

function New-GpuChoiceTile([string]$Vendor, [bool]$Selected, [switch]$Compact) {
    $found = $GpuNames[$Vendor]
    $tile = New-Card
    $tile.Cursor = [Windows.Input.Cursors]::Hand
    $tile.Tag = $Vendor
    $tile.Margin = Th 0 0 10 0
    if ($Compact) { $tile.Padding = Th 14 11 14 11 } else { $tile.Padding = Th 22 22 22 22; $tile.CornerRadius = [Windows.CornerRadius]::new(16) }
    $normalBg = Brush '#141418'; $normalBorder = Brush '#24242A'
    if ($Selected) {
        $tile.Background = New-GradientBrush '#3A1218' '#141417'
        $tile.BorderBrush = Brush '#E0192B'
        $tile.BorderThickness = Th 1.5 1.5 1.5 1.5
    }
    $g = New-Columns 'Auto', 'Star', 'Auto'
    if ($Vendor -eq 'NVIDIA') { $badge = New-IconBadge 0xE7F4 '#76B900' '#172310' $(if ($Compact) { 34 } else { 52 }) }
    else { $badge = New-IconBadge 0xE950 '#FFFFFF' '#ED1C24' $(if ($Compact) { 34 } else { 52 }) }
    $badge.VerticalAlignment = 'Center'; $badge.Margin = Th 0 0 14 0
    [void]$g.Children.Add($badge)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    $title = 'NVIDIA GeForce'
    if ($Vendor -eq 'AMD') { $title = 'AMD Radeon' }
    [void]$sp.Children.Add((New-Text $title $(if ($Compact) { 14 } else { 18 }) '#FFFFFF' -Bold))
    $sub = 'Not found on this PC'
    if ($found) { $sub = $found }
    $st = New-Text $sub $(if ($Compact) { 12 } else { 13 }) $(if ($found) { '#A1A1AA' } else { '#64646D' })
    $st.TextTrimming = 'CharacterEllipsis'
    [void]$sp.Children.Add($st)
    if (-not $Compact) {
        $what = 'Low-latency driver profile, DLSS, shader cache and a safe NVIDIA debloat.'
        if ($Vendor -eq 'AMD') { $what = 'Flip queue, ULPS, clock and power gating, and a Radeon Software debloat.' }
        $wt = New-Text $what 12.5 '#77777F' -Wrap
        $wt.Margin = Th 0 8 0 0
        [void]$sp.Children.Add($wt)
    }
    [void]$g.Children.Add($sp)
    $pill = $null
    if ($Selected) { $pill = New-Pill 'Selected' '#45141B' '#FFA1A8' }
    elseif ($found) { $pill = New-Pill 'Detected' '#12291C' '#4ADE80' }
    if ($pill) {
        $pill.VerticalAlignment = 'Top'
        [Windows.Controls.Grid]::SetColumn($pill, 2)
        [void]$g.Children.Add($pill)
    }
    $tile.Child = $g
    if (-not $Selected) {
        $tile.Add_MouseEnter({ param($s, $e) $s.BorderBrush = Brush '#5C1B24'; $s.Background = Brush '#1A1A1F' })
        $tile.Add_MouseLeave({ param($s, $e) $s.BorderBrush = Brush '#24242A'; $s.Background = Brush '#141418' })
    }
    $tile.Add_MouseLeftButtonUp({ param($s, $e) if (-not $script:Busy) { Set-GpuChoice $s.Tag } })
    $tile
}

function New-GpuTiles([string]$Selected, [switch]$Compact) {
    $grid = New-Object Windows.Controls.Primitives.UniformGrid
    $grid.Columns = 2; $grid.Margin = Th 0 0 -10 0
    foreach ($v in 'NVIDIA', 'AMD') { [void]$grid.Children.Add((New-GpuChoiceTile $v ($v -eq $Selected) -Compact:$Compact)) }
    $grid
}

# Top of the NVIDIA and AMD pages: the vendor switch. $false when that card isn't in this PC.
function Add-GpuSwitcher([string]$Vendor) {
    $label = New-Text 'TUNING FOR' 11 '#77777F' -Bold
    $label.Margin = Th 2 0 0 8
    [void]$ContentPanel.Children.Add($label)
    $tiles = New-GpuTiles $Vendor -Compact
    $tiles.Margin = Th 0 0 -10 14
    [void]$ContentPanel.Children.Add($tiles)
    if ($GpuNames[$Vendor]) { return $true }
    $HeaderActions.Children.Clear()
    $other = 'AMD Radeon'
    if ($Vendor -eq 'AMD') { $other = 'NVIDIA' }
    $name = 'NVIDIA'
    if ($Vendor -eq 'AMD') { $name = 'AMD Radeon' }
    [void]$ContentPanel.Children.Add((New-CheckCard 'info' "No $name graphics card in this PC" "These tweaks only work with an $name driver. Pick $other above if that's the card you have."))
    $false
}

# Open a page from anywhere (Overview tiles); the NVIDIA and AMD pages open through GPU performance.
function Open-Page([string]$Id) {
    $pg = $Pages | Where-Object { $_.Id -eq $Id }
    if ($pg.Hidden) { $script:GpuChoice = $Id; $Id = 'GPU' }
    $item = $script:Nav[$Id].Item
    if ($NavList.SelectedItem -eq $item) { Show-Page $Id } else { $NavList.SelectedItem = $item }
}

# --- Page sections ---------------------------------------------------------------------------------
# How the switches on each page are grouped, in order. Anything not listed lands in "More".
$Sections = @{
    Interrupts = @(
        @{ Title = 'Graphics card'; Glyph = 0xE7F4; Desc = 'Which core handles the card, and MSI mode.'; Ids = 'gpu-irq-affinity', 'gpu-msi' }
        @{ Title = 'USB (xHCI)'; Glyph = 0xE962; Desc = 'The USB controllers and hubs your mouse, keyboard and headset use.'; Ids = 'usb-irq-affinity', 'xhci-idle-off' }
        @{ Title = 'Network card'; Glyph = 0xE839; Desc = 'How the network card signals new packets.'; Ids = 'nic-msi', 'interrupt-moderation' }
    )
    AMD = @(
        @{ Title = 'Latency'; Glyph = 0xEC4A; Desc = 'Fewer frames waiting, no power-down stutter.'; Ids = 'amd-ulps' }
        @{ Title = 'Clocks and power (advanced)'; Glyph = 0xE945; Desc = 'Keep parts of the card awake for steadier frame times. More heat at idle.'; Ids = 'amd-deepsleep', 'amd-powergating', 'amd-stutter' }
        @{ Title = 'Driver debloat'; Glyph = 0xE74D; Desc = 'Telemetry, updaters and helpers Radeon Software adds.'; Ids = 'amd-tasks', 'amd-startup', 'amd-crashdefender', 'amd-external', 'amd-hdaudio' }
    )
    Privacy = @(
        @{ Title = 'Data Microsoft collects'; Glyph = 0xE9D9; Desc = 'Telemetry, tracking tasks and the history Windows keeps about you.'
           Ids = 'telemetry', 'telemetry-svc', 'telemetry-tasks', 'activity', 'tailored' }
        @{ Title = 'Personal data'; Glyph = 0xE72E; Desc = 'Your ad ID, typing, voice and clipboard stay on this PC.'
           Ids = 'ad-id', 'typing', 'online-speech', 'clipboard-cloud' }
        @{ Title = 'Remote access'; Glyph = 0xE774; Desc = 'Who can reach this PC from outside.'; Ids = 'remote-assistance' }
    )
    Ads = @(
        @{ Title = 'Start and search'; Glyph = 0xE721; Desc = 'A clean Start menu and local-only search.'; Ids = 'start-ads', 'bing', 'search-highlights' }
        @{ Title = 'Ads and nags'; Glyph = 0xE7BA; Desc = 'Sponsored apps, lock screen tips and setup reminders.'
           Ids = 'silent-installs', 'lockscreen-ads', 'nags', 'explorer-ads' }
        @{ Title = 'AI and extras'; Glyph = 0xE713; Desc = 'Copilot, Recall, Widgets and OneDrive.'; Ids = 'widgets', 'copilot', 'recall', 'onedrive' }
    )
    Gaming = @(
        @{ Title = 'GPU and display'; Glyph = 0xE7F4; Desc = 'How Windows hands frames to your graphics card.'
           Ids = 'hags', 'windowed-opt', 'vrr-opt', 'shader-cache' }
        @{ Title = 'Game priority'; Glyph = 0xE7FC; Desc = 'Give games the CPU first, with the finest timer.'
           Ids = 'game-mode', 'mmcss', 'fg-boost', 'game-priority', 'timer-resolution' }
        @{ Title = 'In the background'; Glyph = 0xE895; Desc = 'Things that steal frames while you play.'; Ids = 'game-dvr', 'defender-game-exclusions' }
    )
    Audio = @(
        @{ Title = 'Windows sound'; Glyph = 0xE767; Desc = 'Processing that adds delay between the game and your ears.'; Ids = 'audio-enhancements', 'audio-spatial', 'audio-ducking' }
        @{ Title = 'Devices'; Glyph = 0xE7F6; Desc = 'Headsets that never nap and no stray devices taking over.'; Ids = 'audio-usb-power', 'audio-unused-devices' }
        @{ Title = 'Extras'; Glyph = 0xE713; Desc = 'Vendor sound tools that add their own processing.'; Ids = 'audio-oem-overlays' }
    )
    Responsiveness = @(
        @{ Title = 'Interface'; Glyph = 0xEC4A; Desc = 'Menus and windows that react instantly.'; Ids = 'menu-delay', 'animations', 'transparency' }
        @{ Title = 'Background apps'; Glyph = 0xE895; Desc = 'Keep apps you are not using quiet.'; Ids = 'startup-delay', 'background-apps', 'edge-background' }
    )
    System = @(
        @{ Title = 'Windows Update'; Glyph = 0xE895; Desc = 'Updates on your terms.'; Ids = 'wu-off', 'wu-drivers', 'wu-restart' }
        @{ Title = 'Memory and disk'; Glyph = 0xE950; Desc = 'Less work for the CPU and the drive.'; Ids = 'memory-compression', 'last-access', '8dot3' }
        @{ Title = 'Defender'; Glyph = 0xEA18; Desc = 'Protection that stays out of your way.'; Ids = 'defender-cpu' }
    )
    Power = @(
        @{ Title = 'Power plan'; Glyph = 0xE945; Desc = 'Full speed, all the time.'; Ids = 'cali-plan', 'cpu-power-throttle' }
        @{ Title = 'Device power saving'; Glyph = 0xE772; Desc = 'Power saving that adds input and frame latency.'; Ids = 'usb-suspend', 'usb3-lpm', 'pcie-aspm' }
        @{ Title = 'Sleep and startup'; Glyph = 0xE7E8; Desc = 'Clean boots instead of half-hibernated ones.'; Ids = 'fast-startup', 'hibernation' }
    )
    Network = @(
        @{ Title = 'Latency'; Glyph = 0xEC4A; Desc = 'Lower, steadier ping in game.'; Ids = 'mtu', 'nagle', 'qos' }
        @{ Title = 'Network card'; Glyph = 0xE839; Desc = 'Your adapter answers right away and never naps.'
           Ids = 'interrupt-moderation', 'nic-eee', 'nic-debloat', 'nic-sleep', 'nic-msi' }
        @{ Title = 'Background traffic'; Glyph = 0xE895; Desc = 'Stop Windows using your line behind your back.'; Ids = 'ndu', 'do-p2p', 'do-cap', 'llmnr' }
    )
    Input = @(
        @{ Title = 'Mouse'; Glyph = 0xE962; Desc = 'One-to-one aim and a mouse that never sleeps.'; Ids = 'mouse-accel', 'usb-device-power' }
        @{ Title = 'Keyboard'; Glyph = 0xE765; Desc = 'Fast keys and no surprise pop-ups mid-game.'; Ids = 'access-keys', 'key-repeat', 'lang-hotkey' }
    )
    Services = @(
        @{ Title = 'Performance'; Glyph = 0xEC4A; Desc = 'Big background services that cost the most.'; Ids = 'svc-sysmain', 'svc-search', 'svc-xbox', 'svc-hyperv' }
        @{ Title = 'Diagnostics and reporting'; Glyph = 0xE9D9; Desc = 'Logs, error reports and troubleshooting helpers.'
           Ids = 'svc-wer', 'svc-diaghub', 'svc-perflogs', 'svc-diagnostics', 'svc-compat', 'svc-linktracking' }
        @{ Title = 'Devices and hardware'; Glyph = 0xE772; Desc = 'Turn off what this PC doesn''t have or use.'
           Ids = 'svc-phone', 'svc-payments', 'svc-sensors', 'svc-bluetooth', 'svc-dynamiclock', 'svc-camera', 'svc-scanners',
                 'svc-print', 'svc-autoplay', 'svc-location', 'svc-biometrics', 'svc-smartcard' }
        @{ Title = 'Network and sharing'; Glyph = 0xE839; Desc = 'Sharing and remote features most gamers never touch.'
           Ids = 'svc-hotspot', 'svc-rdp', 'svc-netdiscovery', 'svc-ics', 'svc-winrm', 'svc-oldnet', 'svc-alljoyn', 'svc-mediasharing' }
        @{ Title = 'Rarely used features'; Glyph = 0xE713; Desc = 'Leftovers for offices, shops and test builds.'
           Ids = 'svc-maps', 'svc-retaildemo', 'svc-parental', 'svc-insider', 'svc-domain', 'svc-offlinefiles', 'svc-embedded',
                 'svc-msdtc', 'svc-seclogon' }
    )
}

# A card can only sit in one place; take it out of the last page's layout first.
function Add-Detached($Parent, $Child) {
    $old = $Child.Parent
    if ($old -is [Windows.Controls.Panel]) { [void]$old.Children.Remove($Child) }
    elseif ($old -is [Windows.Controls.Decorator]) { $old.Child = $null }
    $Child.Margin = Th 0 0 0 8
    [void]$Parent.Children.Add($Child)
}

function New-GradientBrush([string]$From, [string]$To, [double]$X2 = 1, [double]$Y2 = 1) {
    $g = New-Object Windows.Media.LinearGradientBrush
    $g.StartPoint = [Windows.Point]::new(0, 0); $g.EndPoint = [Windows.Point]::new($X2, $Y2)
    $g.GradientStops.Add((New-Object Windows.Media.GradientStop ([Windows.Media.ColorConverter]::ConvertFromString($From)), 0))
    $g.GradientStops.Add((New-Object Windows.Media.GradientStop ([Windows.Media.ColorConverter]::ConvertFromString($To)), 1))
    $g
}

# Thin rounded bar filled to a fraction.
function New-Meter([double]$Fraction, [string]$Color = '#F23A4C', [double]$Height = 6) {
    $g = New-Object Windows.Controls.Grid
    $g.Height = $Height
    $track = New-Object Windows.Controls.Border
    $track.CornerRadius = [Windows.CornerRadius]::new($Height / 2); $track.Background = Brush '#232328'
    [void]$g.Children.Add($track)
    $f = [math]::Max(0.0, [math]::Min(1.0, [double]$Fraction))
    $cols = New-Columns 'Star', 'Star'
    $cols.ColumnDefinitions[0].Width = [Windows.GridLength]::new($f, 'Star')
    $cols.ColumnDefinitions[1].Width = [Windows.GridLength]::new(1 - $f, 'Star')
    $fill = New-Object Windows.Controls.Border
    $fill.CornerRadius = [Windows.CornerRadius]::new($Height / 2)
    $fill.Background = New-GradientBrush $Color '#960D19' 1 0
    if ($f -gt 0) { [void]$cols.Children.Add($fill) }
    [void]$g.Children.Add($cols)
    $g
}

function New-SectionHeader([int]$Glyph, [string]$Title, [string]$Desc, [int]$On, [int]$Total) {
    $g = New-Columns 'Auto', 'Star', 'Auto'
    $g.Margin = Th 0 20 0 12
    $badge = New-IconBadge $Glyph '#FF8D96' '#2A1115' 32
    $badge.VerticalAlignment = 'Center'; $badge.Margin = Th 0 0 12 0
    $badge.BorderBrush = Brush '#5C1B24'; $badge.BorderThickness = Th 1 1 1 1
    [void]$g.Children.Add($badge)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Text $Title 15 '#FFFFFF' -Bold))
    if ($Desc) { [void]$sp.Children.Add((New-Text $Desc 12 '#84848D')) }
    [void]$g.Children.Add($sp)
    if ($Total) {
        $fg = '#A1A1AA'; $bg = '#1F1F25'
        if ($On -eq $Total) { $fg = '#4ADE80'; $bg = '#12291C' }
        $pill = New-Pill "$On / $Total applied" $bg $fg
        [Windows.Controls.Grid]::SetColumn($pill, 2)
        [void]$g.Children.Add($pill)
    }
    $g
}

# Top of a switch page: how much of it is on, how much is recommended, and the risk mix.
function New-PageSummary($List) {
    $known = @($List | Where-Object { $null -ne $script:State[$_.Id] })
    $on = @($known | Where-Object { $script:State[$_.Id] }).Count
    $rec = @($known | Where-Object { $script:Rec[$_.Id] -and -not $script:State[$_.Id] }).Count
    $card = New-Card
    $card.Padding = Th 22 18 22 18; $card.Margin = Th 0 0 0 4
    $card.Background = New-GradientBrush '#1E0F12' '#121215'
    $card.BorderBrush = Brush '#3A1419'
    $g = New-Columns 'Star', 'Auto'
    $left = New-Object Windows.Controls.StackPanel
    $left.VerticalAlignment = 'Center'
    if ($known.Count) {
        $head = New-Object Windows.Controls.TextBlock
        $head.FontSize = 15; $head.Foreground = Brush '#ECECEF'
        $r1 = New-Object Windows.Documents.Run "$on"; $r1.FontSize = 26; $r1.FontWeight = 'Bold'; $r1.Foreground = Brush '#FFFFFF'
        $r2 = New-Object Windows.Documents.Run " / $($known.Count) applied"; $r2.Foreground = Brush '#A1A1AA'
        $head.Inlines.Add($r1); $head.Inlines.Add($r2)
        [void]$left.Children.Add($head)
        $m = New-Meter ($on / [math]::Max(1, $known.Count))
        $m.Margin = Th 0 10 0 0; $m.Width = 420; $m.HorizontalAlignment = 'Left'
        [void]$left.Children.Add($m)
        $sub = 'Every recommended tweak on this page is applied.'
        if ($rec) { $sub = "$rec recommended tweak(s) not applied yet. Use Recommended at the top to queue them." }
        $s = New-Text $sub 12.5 '#93939C' -Wrap
        $s.Margin = Th 0 8 0 0
        [void]$left.Children.Add($s)
    } else {
        [void]$left.Children.Add((New-Text 'Reading the current state of every setting...' 13 '#8C8C95'))
    }
    [void]$g.Children.Add($left)
    $levels = New-Object Windows.Controls.StackPanel
    $levels.Orientation = 'Horizontal'; $levels.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($levels, 1)
    foreach ($lv in 'Safe', 'Moderate', 'Advanced') {
        $n = @($List | Where-Object { $_.Level -eq $lv }).Count
        if (-not $n) { continue }
        $tile = New-Object Windows.Controls.Border
        $tile.Background = Brush '#0F0F12'; $tile.BorderBrush = Brush '#26262C'; $tile.BorderThickness = Th 1 1 1 1
        $tile.CornerRadius = [Windows.CornerRadius]::new(10); $tile.Padding = Th 14 8 14 9; $tile.Margin = Th 8 0 0 0; $tile.MinWidth = 78
        $ts = New-Object Windows.Controls.StackPanel
        $num = New-Text "$n" 18 $levelColors[$lv][1] -Bold
        $num.HorizontalAlignment = 'Center'
        $lab = New-Text $lv 11 '#84848D'
        $lab.HorizontalAlignment = 'Center'
        [void]$ts.Children.Add($num); [void]$ts.Children.Add($lab)
        $tile.Child = $ts
        [void]$levels.Children.Add($tile)
    }
    [void]$g.Children.Add($levels)
    $card.Child = $g
    $card
}

# Cards two to a row.
function New-CardGrid($Items) {
    $g = New-Columns 'Star', 'Star'
    $g.Margin = Th 0 0 -10 0
    $i = 0
    foreach ($t in $Items) {
        if ($i % 2 -eq 0) {
            $rd = New-Object Windows.Controls.RowDefinition
            $rd.Height = [Windows.GridLength]::Auto
            $g.RowDefinitions.Add($rd)
        }
        $card = $script:Ui[$t.Id].Card
        Add-Detached $g $card
        $card.Margin = Th 0 0 10 10
        [Windows.Controls.Grid]::SetRow($card, [math]::Floor($i / 2))
        [Windows.Controls.Grid]::SetColumn($card, $i % 2)
        $i++
    }
    $g
}

# Sound page: what the default output is, its format, Bluetooth Hands-Free, and old priority settings. Read only.
function Add-AudioChecks {
    $openSound = { try { Start-Process -FilePath "$env:SystemRoot\System32\control.exe" -ArgumentList 'mmsys.cpl,,0' } catch { Show-Toast 'Could not open the Sound settings.' 'warn' } }
    $info = $null
    if (Get-Command Get-AudioOutputInfo -ErrorAction SilentlyContinue) { $info = Get-AudioOutputInfo }
    if (-not $info) {
        [void]$ContentPanel.Children.Add((New-CheckCard 'info' 'Sound output' 'RGF21 could not read your default playback device. Check it in the Sound settings.'))
    } else {
        $fmt = if ($info.Rate) { '{0} Hz{1}' -f $info.Rate, $(if ($info.Bits) { ", $($info.Bits)-bit" } else { '' }) } else { 'unknown format' }
        if ($info.Rate -and $info.Rate -ne 48000) {
            [void]$ContentPanel.Children.Add((New-CheckCard 'warn' "Sound output: $($info.Name) ($fmt)" 'Games play sound at 48000 Hz, so Windows has to convert it for this device, which adds a little delay. Set it to 48000 Hz: Sound settings > Playback > your device > Properties > Advanced > Default Format: 24 bit, 48000 Hz (or 16 bit, 48000 Hz) > OK.'))
            [void]$ContentPanel.Children.Add((New-ActionCard 0xE767 'Set 48000 Hz' 'Opens the Sound settings on the Playback tab. RGF21 does not change the format itself, so only formats your device supports can be picked.' 'Open' $openSound))
        } else {
            $state = if ($info.Rate) { 'ok' } else { 'info' }
            [void]$ContentPanel.Children.Add((New-CheckCard $state "Sound output: $($info.Name)" "Format: $fmt. 48000 Hz is what games use."))
        }
        if ($info.Bluetooth) {
            $t = if ($info.HandsFree) { 'Bluetooth headset in Hands-Free mode' } else { 'Bluetooth headset' }
            [void]$ContentPanel.Children.Add((New-CheckCard 'warn' $t 'When Discord or a game opens the headset microphone, Windows switches a Bluetooth headset to Hands-Free mode: mono sound, 100-300 ms late. For games, use a cable or a 2.4 GHz dongle, or set Discord > Voice > Input Device to another microphone so the headset stays in stereo mode.'))
        }
    }
    $cat = [string](Get-RegValue $gamesKey 'Scheduling Category'); $sep = Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation'
    $old = @()
    if ($cat -eq 'High') { $old += 'Game priority (MMCSS) still uses the High band' }
    if ($sep -eq 38) { $old += 'Longer CPU turns for the game in front is on' }
    if ($old) {
        [void]$ContentPanel.Children.Add((New-CheckCard 'warn' 'Settings that can make sound lag' ("{0}. On Game essentials, apply Game priority (MMCSS) again (it now leaves sound alone) and turn Longer CPU turns off if sound feels late." -f ($old -join '; '))))
        [void]$ContentPanel.Children.Add((New-ActionCard 0xE7FC 'Open Game essentials' 'Where those two switches are.' 'Open' { Show-Page 'Gaming' }))
    }
}

function Add-TweakSections([string]$Id, $Page) {
    $list = @($Tweaks | Where-Object { $_.Cat -eq $Id -and -not (Test-RetiredHidden $_) })
    if (-not $list) {
        [void]$ContentPanel.Children.Add((New-CheckCard 'info' 'Nothing here' 'No apps start with Windows from the Run keys or Startup folders.'))
        return
    }
    [void]$ContentPanel.Children.Add((New-PageSummary $list))
    if ($Id -eq 'Audio') { try { Add-AudioChecks } catch { Write-UiLog "Sound check: $($_.Exception.Message)" } }
    $used = @{}
    $groups = @()
    foreach ($s in @($Sections[$Id])) {
        if (-not $s) { continue }
        $items = @($list | Where-Object { $s.Ids -contains $_.Id })
        foreach ($t in $items) { $used[$t.Id] = $true }
        if ($items) { $groups += , @($s, $items) }
    }
    $rest = @($list | Where-Object { -not $used[$_.Id] })
    if ($rest) {
        $title = 'More'; $desc = ''
        if (-not $groups) { $title = $Page.Title; $desc = '' }
        $groups += , @(@{ Title = $title; Glyph = $Page.Glyph; Desc = $desc }, $rest)
    }
    foreach ($grp in $groups) {
        $s = $grp[0]; $items = $grp[1]
        $known = @($items | Where-Object { $null -ne $script:State[$_.Id] })
        $on = @($known | Where-Object { $script:State[$_.Id] }).Count
        [void]$ContentPanel.Children.Add((New-SectionHeader $s.Glyph $s.Title $s.Desc $on $known.Count))
        [void]$ContentPanel.Children.Add((New-CardGrid $items))
    }
}

# --- Top tabs and sub-page pills -------------------------------------------------------------
# The visible (non-hidden) pages inside a tab, in order - these become the pill row.
function Get-TabPages([string]$TabId) { @($Pages | Where-Object { $_.Tab -eq $TabId -and -not $_.Hidden }) }

# Highlights the tab in the sidebar without re-triggering its click handler.
function Sync-TabSelection([string]$TabId) {
    $script:NavSyncing = $true
    try {
        $tn = $script:TabNav[$TabId]
        if ($tn -and $tn.Item -and $NavList.SelectedItem -ne $tn.Item) { $NavList.SelectedItem = $tn.Item }
        foreach ($k in $script:TabNav.Keys) {
            $script:TabNav[$k].Icon.Foreground = Brush $(if ($k -eq $TabId) { '#F23A4C' } else { '#96969F' })
        }
    } finally { $script:NavSyncing = $false }
}

# Highlights a page's row in the sidebar without re-triggering the click handler.
function Sync-NavSelection([string]$Id) {
    $pg = $Pages | Where-Object { $_.Id -eq $Id }
    $navId = $(if ($pg.Hidden) { 'GPU' } else { $Id })   # NVIDIA/AMD are reached through the GPU row
    $script:NavSyncing = $true
    try {
        $it = $script:Nav[$navId].Item
        if ($it -and $NavList.SelectedItem -ne $it) { $NavList.SelectedItem = $it }
        foreach ($k in $script:Nav.Keys) { if ($script:Nav[$k].Icon) { $script:Nav[$k].Icon.Foreground = Brush $(if ($k -eq $navId) { '#F23A4C' } else { '#96969F' }) } }
    } finally { $script:NavSyncing = $false }
}

# Opens a tab: shows the page it last showed, or its first page.
function Show-Tab([string]$TabId) {
    $pages = @(Get-TabPages $TabId)
    if ($pages.Count -eq 0) { return }
    $child = $script:TabChild[$TabId]
    if (-not $child -or -not ($pages.Id -contains $child)) { $child = $pages[0].Id }
    if ($child) { Show-Page $child }
}

# The pill row shown at the top of a tab that holds more than one page.
function New-PillBar([string]$TabId, [string]$CurrentId) {
    $pages = @(Get-TabPages $TabId)
    if ($pages.Count -lt 2) { return $null }
    $wrap = New-Object Windows.Controls.WrapPanel
    $wrap.Margin = Th 0 0 0 16
    foreach ($pg in $pages) {
        $on = $pg.Id -eq $CurrentId
        $b = New-Object Windows.Controls.Button
        $b.Style = $window.FindResource($(if ($on) { 'AccentBtn' } else { 'GhostBtn' }))
        $b.Height = 32; $b.Padding = Th 15 0 15 0; $b.Margin = Th 0 0 8 8
        $b.Tag = $pg.Id
        $label = $(if ($pg.Pill) { $pg.Pill } else { $pg.Title })
        if ($pg.Premium -and -not $script:IsPremium) { $label += '  (PRO)' }
        $b.Content = $label
        $b.Add_Click({ param($s, $e) Show-Page $s.Tag })
        [void]$wrap.Children.Add($b)
    }
    $wrap
}

# Aggregate count + pending dot on each top tab (from the per-page figures already computed).
function Update-TabBadges {
    if (-not $script:TabNav -or $script:TabNav.Count -eq 0) { return }
    foreach ($tab in $Tabs) {
        $tn = $script:TabNav[$tab.Id]
        if (-not $tn) { continue }
        if ($tab.Id -eq 'Overview') {
            $warn = $(if ($script:Report) { @($script:Report.Checks | Where-Object { $_.Status -eq 'warn' }).Count } else { 0 })
            if ($warn) { $tn.Count.Text = "$warn"; $tn.Count.Foreground = Brush '#FBBF24' } else { $tn.Count.Text = '' }
            continue
        }
        $catIds = @($Pages | Where-Object { $_.Tab -eq $tab.Id }).Id
        $inCat = @($Tweaks | Where-Object { $catIds -contains $_.Cat -and $null -ne $script:State[$_.Id] })
        $on = @($inCat | Where-Object { $script:State[$_.Id] }).Count
        $tn.Count.Text = $(if ($inCat.Count) { "$on/$($inCat.Count)" } else { '' })
        $dot = $false
        foreach ($cid in $catIds) { if ($script:Nav[$cid] -and $script:Nav[$cid].Dot.Visibility -eq 'Visible') { $dot = $true; break } }
        $tn.Dot.Visibility = $(if ($dot) { 'Visible' } else { 'Collapsed' })
    }
}

# Pages whose code comes with the free pack (4.4.2: Memory, DNS). An older pack shows a note instead.
function Add-PackPageContent([string]$Fn) {
    if (Get-Command $Fn -ErrorAction SilentlyContinue) { [void]$ContentPanel.Children.Add((& $Fn)) }
    else { [void]$ContentPanel.Children.Add((New-CheckCard 'info' 'This page is still loading' 'Close RGF21 and open it again to load it.')) }
}

function Show-Page([string]$Id) {
    if ($Id -ne 'Overview') { Complete-CardBuild }   # 4.4.3: cards may still be building (the Overview doesn't use them)
    Set-MonitorActive $false   # pause the live monitor; the Overview re-arms it
    # Premium gate: locked pages show the unlock screen instead of their content.
    $gate = $Pages | Where-Object { $_.Id -eq $Id } | Select-Object -First 1
    if ($gate.Premium -and -not $script:IsPremium) {
        $script:Page = $Id
        Sync-NavSelection $Id
        $PageIcon.Text = [string][char]$gate.Glyph
        $PageTitle.Text = $gate.Title; $PageDesc.Text = $gate.Desc
        Set-HeaderActions $gate; $HeaderActions.Children.Clear()
        $ContentPanel.Children.Clear()
        [void]$ContentPanel.Children.Add((New-PremiumLock $gate))
        Set-Translated $ContentPanel
        $PageTitle.Text = T $PageTitle.Text; $PageDesc.Text = T $PageDesc.Text
        $ContentScroll.ScrollToTop(); Start-PageFade
        return
    }
    if ($Id -eq 'GPU') {
        if (-not $script:GpuChoice) { Show-GpuChooser; return }
        $Id = $script:GpuChoice
    }
    $p = $Pages | Where-Object { $_.Id -eq $Id }
    if (-not $p) { return }
    $script:Page = $Id
    Sync-NavSelection $Id
    $PageIcon.Text = [string][char]$p.Glyph
    $PageTitle.Text = $p.Title
    $PageDesc.Text = $p.Desc
    Set-HeaderActions $p
    $ContentPanel.Children.Clear()
    switch ($p.Type) {
        'overview' { [void]$ContentPanel.Children.Add((New-OverviewContent)); Set-MonitorActive $true }
        'install'  { [void]$ContentPanel.Children.Add((New-InstallContent)) }
        'debloat'  { [void]$ContentPanel.Children.Add((New-DebloatContent)) }
        'restore'  { [void]$ContentPanel.Children.Add((New-RestoreContent)) }
        'discord'  { Add-DiscordContent }
        'nvidia'   { if (Add-GpuSwitcher 'NVIDIA') { Add-NvidiaContent } }
        'amd'      { if (Add-GpuSwitcher 'AMD') { Add-AmdContent } }
        'fortnite' { if (Get-Command Add-GameProfilesContent -ErrorAction SilentlyContinue) { Add-GameProfilesContent } else { Add-FortniteContent } }
        'nettest'{ [void]$ContentPanel.Children.Add((New-NetTestContent)) }
        'memory'   { Add-PackPageContent 'New-MemoryContent' }
        'dns'      { Add-PackPageContent 'New-DnsContent' }
        'tools'    { [void]$ContentPanel.Children.Add((New-ToolsContent)) }
        'gamegpu'  { [void]$ContentPanel.Children.Add((New-GameGpuContent)) }
        'session'  { [void]$ContentPanel.Children.Add((New-GameSessionContent)) }
        'profiles' { [void]$ContentPanel.Children.Add((New-ProfilesContent)) }
        'laptoppower' { [void]$ContentPanel.Children.Add((New-LaptopPowerContent)) }
        'drivers'  { [void]$ContentPanel.Children.Add((New-DriversContent)) }
        'gpuclean' { [void]$ContentPanel.Children.Add((New-GpuCleanContent)) }
        'activate' { [void]$ContentPanel.Children.Add((New-ActivateContent)) }
        'settings' { [void]$ContentPanel.Children.Add((New-SettingsContent)) }
        'presets'  { [void]$ContentPanel.Children.Add((New-PresetsContent)) }
        'benchmark' { [void]$ContentPanel.Children.Add((New-BenchmarkContent)) }
        default    { Add-TweakSections $Id $p }
    }
    Set-Translated $ContentPanel; Set-Translated $HeaderActions
    $PageTitle.Text = T $PageTitle.Text; $PageDesc.Text = T $PageDesc.Text
    $ContentScroll.ScrollToTop()
    Start-PageFade
}

function Show-Search([string]$Query) {
    Complete-CardBuild
    $PageIcon.Text = [string][char]0xE721
    $PageTitle.Text = 'Search'
    $HeaderActions.Children.Clear()
    $ContentPanel.Children.Clear()
    $list = @($Tweaks | Where-Object { ($_.Name -like "*$Query*" -or $_.Desc -like "*$Query*") -and -not (Test-PageLocked $_.Cat) -and -not (Test-RetiredHidden $_) })
    $PageDesc.Text = "$($list.Count) tweak(s) matching `"$Query`""
    foreach ($t in $list) { Add-Detached $ContentPanel $script:Ui[$t.Id].Card }
    if (-not $list) {
        [void]$ContentPanel.Children.Add((New-CheckCard 'info' 'Nothing matches your search' 'Try a shorter word, like "mouse", "telemetry" or "network".'))
    }
    $ContentScroll.ScrollToTop()
}

# --- Dialog --------------------------------------------------------------------------------------------
function Show-Dialog([string]$Title, [string]$Text, [string]$OkText = 'OK', [string]$CancelText = '', [scriptblock]$OnOk = $null, [switch]$ShowInput) {
    $DialogTitle.Text = T $Title
    $DialogText.Text = T $Text
    $DialogOk.Content = T $OkText
    if ($CancelText) { $DialogCancel.Content = T $CancelText; $DialogCancel.Visibility = 'Visible' }
    else { $DialogCancel.Visibility = 'Collapsed' }
    $DialogInput.Text = ''
    $DialogInput.Visibility = $(if ($ShowInput) { 'Visible' } else { 'Collapsed' })
    $script:DialogAction = $OnOk
    $DialogLayer.Visibility = 'Visible'
    $DialogLayer.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Object Windows.Media.Animation.DoubleAnimation 0, 1, (New-Duration 140)))
    if ($ShowInput) { [void]$DialogInput.Focus() } else { [void]$DialogOk.Focus() }
}

function Hide-Dialog {
    $DialogLayer.Visibility = 'Collapsed'
    $DialogInput.Visibility = 'Collapsed'
    $script:DialogAction = $null
}

# --- Subscription (Premium) --------------------------------------------------------------------------
# Is this tweak on a page that Premium unlocks, and is Premium still off?
function Test-PageLocked([string]$CatId) {
    if ($script:IsPremium) { return $false }
    $pg = $Pages | Where-Object { $_.Id -eq $CatId } | Select-Object -First 1
    [bool]$pg.Premium
}

# Ids of the pages Premium hasn't unlocked (empty when Premium is on).
function Get-LockedCats {
    if (Test-PremiumFresh) { return @() }   # pack loaded and the bot said yes in the last few minutes
    @($Pages | Where-Object { $_.Premium } | ForEach-Object { $_.Id })
}

# Opens the Premium (Activate) page, from Ctrl+L or a locked page's button.
function Show-Unlock {
    if ($script:Nav -and $script:Nav['Activate'] -and $script:Nav['Activate'].Item) { $NavList.SelectedItem = $script:Nav['Activate'].Item }
    else { Show-Page 'Activate' }
}

# Shown in place of a premium page's content while Premium is off (or still loading / offline).
function New-PremiumLock($Page) {
    $wrap = New-Object Windows.Controls.StackPanel
    $wrap.Margin = Th 0 48 0 0; $wrap.HorizontalAlignment = 'Center'; $wrap.MaxWidth = 540
    $badge = New-Object Windows.Controls.Border
    $badge.Width = 78; $badge.Height = 78; $badge.CornerRadius = [Windows.CornerRadius]::new(22)
    $badge.Background = New-GradientBrush '#F23A4C' '#960D19'; $badge.HorizontalAlignment = 'Center'
    $glow = New-Object Windows.Media.Effects.DropShadowEffect
    $glow.Color = [Windows.Media.ColorConverter]::ConvertFromString('#E0192B'); $glow.BlurRadius = 32; $glow.ShadowDepth = 0; $glow.Opacity = 0.6
    $badge.Effect = $glow
    $waiting = [bool]$script:DiscordPremium   # paid, but the Premium content isn't loaded (yet)
    $badge.Child = New-Glyph $(if ($waiting) { 0xE895 } else { 0xE72E }) 34 '#FFFFFF'
    [void]$wrap.Children.Add($badge)
    $pill = New-Object Windows.Controls.Border
    $pill.CornerRadius = [Windows.CornerRadius]::new(9); $pill.Padding = Th 10 2 10 3; $pill.Margin = Th 0 16 0 0
    $pill.Background = Brush '#2A1F05'; $pill.HorizontalAlignment = 'Center'
    $pill.Child = New-Text 'PREMIUM' 11 '#FBBF24' -Bold
    [void]$wrap.Children.Add($pill)
    if ($waiting) {
        $loading = ($script:PackState -eq 'loading' -or $script:PremCheck)
        $title = $(if ($loading) { 'Loading Premium...' } else { 'Premium needs an internet connection' })
        $text = $(if ($loading) { 'Your Premium tweaks are coming from our server. This takes a second.' } else { 'Premium tweaks are delivered by our server each time RGF21 starts, so they need the internet. Your plan is still active - connect and press Try again.' })
    } else {
        $title = 'Premium feature'
        $text = "This page is part of RGF21 Premium ($PremiumPriceText). Get it on rgf21.com (or /premium in our Discord) to open this and every other page."
    }
    $t = New-Text $title 25 '#FFFFFF' -Bold; $t.HorizontalAlignment = 'Center'; $t.Margin = Th 0 12 0 0; $t.TextAlignment = 'Center'; $t.TextWrapping = 'Wrap'
    [void]$wrap.Children.Add($t)
    $d = New-Text $text 13.5 '#A1A1AA' -Wrap
    $d.HorizontalAlignment = 'Center'; $d.TextAlignment = 'Center'; $d.Margin = Th 0 10 0 18
    [void]$wrap.Children.Add($d)
    # Teaser: the names of what this page holds (names only - the tweaks themselves come from the server).
    $keys = @($Page.Id); if ($Page.Id -eq 'GPU') { $keys = @('NVIDIA', 'AMD') }
    $names = @(foreach ($k in $keys) { if ($PremiumTeaser.ContainsKey($k)) { $PremiumTeaser[$k] } })
    if ($names.Count -and -not $waiting) {
        $box = New-Card; $box.Padding = Th 18 14 18 14; $box.Margin = Th 0 0 0 18
        $sp = New-Object Windows.Controls.StackPanel
        [void]$sp.Children.Add((New-Text "$($names.Count) Premium tweaks on this page" 13 '#F4F4F5' -Bold))
        foreach ($n in @($names | Select-Object -First 8)) {
            $row = New-Object Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = Th 0 6 0 0
            [void]$row.Children.Add((New-Glyph 0xE72E 11 '#FBBF24'))
            $nt = New-Text $n 12.5 '#B9B9C2'; $nt.Margin = Th 8 0 0 0
            [void]$row.Children.Add($nt)
            [void]$sp.Children.Add($row)
        }
        if ($names.Count -gt 8) { $more = New-Text "and $($names.Count - 8) more" 12 '#77777F'; $more.Margin = Th 19 6 0 0; [void]$sp.Children.Add($more) }
        $box.Child = $sp
        [void]$wrap.Children.Add($box)
    }
    $btn = New-Object Windows.Controls.Button
    $btn.Style = $window.FindResource('AccentBtn'); $btn.Height = 44; $btn.MinWidth = 210; $btn.HorizontalAlignment = 'Center'
    if ($waiting) {
        $btn.Content = 'Try again'
        $btn.IsEnabled = -not ($script:PackState -eq 'loading' -or $script:PremCheck)
        $btn.Add_Click({ $script:PackState = 'loading'; Start-PremiumCheck; if ($script:Page) { Show-Page $script:Page } })
    } else {
        $btn.Content = 'Get Premium'
        $btn.Add_Click({ Show-Unlock })
    }
    [void]$wrap.Children.Add($btn)
    if (-not $waiting -and $names.Count -and (Test-PremiumChangesOnPc)) {   # 4.2.2: only when Premium changed this PC
        $u = New-Object Windows.Controls.Button
        $u.Style = $window.FindResource('Btn'); $u.Content = 'Undo Premium changes on this PC'; $u.Height = 34; $u.Margin = Th 0 10 0 0; $u.HorizontalAlignment = 'Center'; $u.Padding = Th 16 0 16 0
        $u.ToolTip = 'Had Premium before? Turn its tweaks off again - no Premium needed.'
        $u.Add_Click({ Start-PremiumUndo })
        [void]$wrap.Children.Add($u)
    }
    $wrap
}

# Refreshes the PRO badges in the sidebar, the plan badge in the title bar and the plan card in the
# sidebar (Premium with the time left, or Get Premium). Also runs once a minute so the time stays current.
function Update-PremiumUi {
    foreach ($p in $Pages) {
        $n = $script:Nav[$p.Id]
        if ($n -and $n.Pro) { $n.Pro.Visibility = $(if ($p.Premium -and -not $script:IsPremium) { 'Visible' } else { 'Collapsed' }) }
    }
    if ($script:Nav -and $script:Nav.Count -and $script:Nav['GPU']) { try { Update-Counts } catch { } }   # PRO badge or a real counter, never both
    $st = Get-PremiumStatus
    $soon = ($st.Kind -ne 'free') -and ($st.Fraction -ge 0) -and ($st.Fraction -lt (1 / 31))   # under a day left
    $tip = $(if ($st.Until) { "Premium until $($st.Until)" } elseif ($st.Lifetime) { 'Lifetime license' } else { '' })
    if ($TierBadge) {
        if ($st.Kind -ne 'free') {
            $TierBadge.Background = Brush '#2A0F14'; $TierBadge.BorderBrush = Brush '#5C1B24'
            $TierDot.Fill = Brush '#FF5F6D'
            $TierText.Text = 'PREMIUM'; $TierText.Foreground = Brush '#FFD5D8'
            $TierSub.Text = $st.Left; $TierSub.Foreground = Brush $(if ($soon) { '#FBBF24' } else { '#E8A1A8' })
            $TierSub.Visibility = $(if ($st.Left) { 'Visible' } else { 'Collapsed' })
            $TierBadge.ToolTip = $(if ($tip) { $tip } else { 'Premium is active' })
        } else {
            $TierBadge.Background = Brush '#17171B'; $TierBadge.BorderBrush = Brush '#2A2A31'
            $TierDot.Fill = Brush '#64646D'
            $TierText.Text = 'FREE'; $TierText.Foreground = Brush '#A1A1AA'
            $TierSub.Text = 'Get Premium'; $TierSub.Foreground = Brush '#FF5F6D'; $TierSub.Visibility = 'Visible'
            $TierBadge.ToolTip = 'Unlock every page with Premium'
        }
    }
    if ($PlanCard) {
        if ($st.Kind -ne 'free') {
            $PlanIcon.Text = [string][char]0xE735
            $PlanTitle.Text = 'Premium'
            $PlanSub.Text = $(if ($st.Kind -eq 'key' -and $st.Lifetime) { 'Lifetime license' } elseif ($st.Kind -eq 'key') { "License - $($st.Left)" } else { $st.Left })
            $PlanSub.Foreground = Brush $(if ($soon) { '#FBBF24' } else { '#E8A1A8' })
            $PlanCard.ToolTip = $(if ($tip) { $tip } else { 'Premium is active' })
            if ($st.Fraction -ge 0) {
                $PlanMeter.Visibility = 'Visible'
                $PlanMeter.ColumnDefinitions[0].Width = [Windows.GridLength]::new([Math]::Max(0.001, $st.Fraction), 'Star')
                $PlanMeter.ColumnDefinitions[1].Width = [Windows.GridLength]::new([Math]::Max(0.001, 1 - $st.Fraction), 'Star')
            } else { $PlanMeter.Visibility = 'Collapsed' }
        } else {
            $PlanIcon.Text = [string][char]0xE734
            $PlanTitle.Text = 'Get Premium'
            $PlanSub.Text = "$PremiumPriceText - unlock every page"
            $PlanSub.Foreground = Brush '#B9A3A6'
            $PlanCard.ToolTip = 'Open Premium'
            $PlanMeter.Visibility = 'Collapsed'
        }
    }
    # Paid time just ran out while the app is open: ask the bot right away instead of waiting hours.
    if ($st.Kind -eq 'discord' -and $st.Fraction -eq 0 -and -not $script:PremCheck -and
        (-not $script:EndCheckAt -or ((Get-Date) - $script:EndCheckAt).TotalMinutes -ge 10)) {
        $script:EndCheckAt = Get-Date
        Start-PremiumCheck
    }
    # Premium pack: drop it when its time is up; retry loading it every 5 minutes while it's missing.
    if ($script:Pack -and $script:Pack.Exp -le [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()) {
        Remove-PremiumPack 'its time ran out'
        Start-PremiumCheck
    } elseif ($script:DiscordPremium -and -not $script:PackLoaded -and -not $script:PackFetch -and -not $script:PremCheck -and $script:CardsReady -and
        (-not $script:PackTriedAt -or ((Get-Date) - $script:PackTriedAt).TotalMinutes -ge 5)) {
        $script:PackTriedAt = Get-Date
        Start-PremiumCheck
    }
}

$DialogOk.Add_Click({
    $action = $script:DialogAction
    Hide-Dialog
    if ($action) { & $action }
})
$DialogCancel.Add_Click({ Hide-Dialog })

# --- Background jobs ------------------------------------------------------------------------------------
# --- Sheets: the review screen before applying and the results screen after ---------------------
function Show-Sheet {
    Set-Translated $SheetBody
    $SheetLayer.Visibility = 'Visible'
    $SheetLayer.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim 0 1 180))
    $st = New-Object Windows.Media.ScaleTransform 0.95, 0.95
    $SheetCard.RenderTransformOrigin = [Windows.Point]::new(0.5, 0.5)
    $SheetCard.RenderTransform = $st
    $ease = New-Object Windows.Media.Animation.BackEase
    $ease.Amplitude = 0.35; $ease.EasingMode = 'EaseOut'
    $grow = New-Object Windows.Media.Animation.DoubleAnimation 0.95, 1, (New-Duration 320)
    $grow.EasingFunction = $ease
    $st.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, $grow)
    $st.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, $grow)
    $SheetScroll.ScrollToTop()
}

function Hide-Sheet {
    $SheetLayer.Visibility = 'Collapsed'
    $SheetBody.Children.Clear()
}

function Get-TunedPercent {
    $list = @($Tweaks | Where-Object { $_.Kind -ne 'startup' -and $null -ne $script:State[$_.Id] })
    if (-not $list) { return 0 }
    [math]::Round(100 * @($list | Where-Object { $script:State[$_.Id] }).Count / $list.Count)
}

function New-Chip([string]$Text, [string]$Fg, [string]$Bg, [int]$Glyph = 0) {
    $b = New-Object Windows.Controls.Border
    $b.CornerRadius = [Windows.CornerRadius]::new(10); $b.Padding = Th 10 4 11 5; $b.Margin = Th 0 0 8 8
    $b.Background = Brush $Bg
    $sp = New-Object Windows.Controls.StackPanel
    $sp.Orientation = 'Horizontal'
    if ($Glyph) { $g = New-Glyph $Glyph 11 $Fg; $g.Margin = Th 0 1 6 0; [void]$sp.Children.Add($g) }
    [void]$sp.Children.Add((New-Text $Text 12 $Fg -Bold))
    $b.Child = $sp
    $b
}

# Fades and slides a row in, a little after the one before it.
function Add-Entrance($El, [int]$Delay) {
    $El.Opacity = 0
    $tt = New-Object Windows.Media.TranslateTransform 0, 8
    $El.RenderTransform = $tt
    $fade = New-Anim 0 1 260; $fade.BeginTime = [TimeSpan]::FromMilliseconds($Delay)
    $slide = New-Anim 8 0 300; $slide.BeginTime = [TimeSpan]::FromMilliseconds($Delay)
    $El.BeginAnimation([Windows.UIElement]::OpacityProperty, $fade)
    $tt.BeginAnimation([Windows.Media.TranslateTransform]::YProperty, $slide)
}

function New-SheetHeader([int]$Glyph, [string]$Title, [string]$Sub, [string]$From = '#F23A4C', [string]$To = '#960D19') {
    $g = New-Columns 'Auto', 'Star'
    $g.Margin = Th 0 0 0 18
    $badge = New-Object Windows.Controls.Border
    $badge.Width = 54; $badge.Height = 54; $badge.CornerRadius = [Windows.CornerRadius]::new(16)
    $badge.Background = New-GradientBrush $From $To
    $badge.Margin = Th 0 0 16 0; $badge.VerticalAlignment = 'Top'
    $glow = New-Object Windows.Media.Effects.DropShadowEffect
    $glow.Color = [Windows.Media.ColorConverter]::ConvertFromString($From); $glow.BlurRadius = 26; $glow.ShadowDepth = 0; $glow.Opacity = 0.6
    $badge.Effect = $glow
    if ($Glyph -eq 0) {   # 0 = the RGF21 logo itself (no red bolt badge)
        $badge.Background = $null; $badge.Effect = $null
        $li = New-Object Windows.Controls.Image; $li.Width = 54; $li.Height = 54
        [Windows.Media.RenderOptions]::SetBitmapScalingMode($li, 'HighQuality')
        try { $li.Source = New-LogoImage 54 } catch { }
        $badge.Child = $li
    } else { $badge.Child = New-Glyph $Glyph 24 '#FFFFFF' }
    [void]$g.Children.Add($badge)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    [void]$sp.Children.Add((New-Text $Title 21 '#FFFFFF' -Bold))
    $s = New-Text $Sub 13 '#A1A1AA' -Wrap
    $s.Margin = Th 0 4 0 0
    [void]$sp.Children.Add($s)
    [void]$g.Children.Add($sp)
    $g
}

function New-SheetPanel {
    $b = New-Object Windows.Controls.Border
    $b.Background = Brush '#0F0F12'; $b.BorderBrush = Brush '#24242A'; $b.BorderThickness = Th 1 1 1 1
    $b.CornerRadius = [Windows.CornerRadius]::new(12); $b.Padding = Th 6 6 6 6; $b.Margin = Th 0 0 0 12
    $b
}

function New-SheetButtons($Buttons) {
    $bar = New-Object Windows.Controls.StackPanel
    $bar.Orientation = 'Horizontal'; $bar.HorizontalAlignment = 'Right'; $bar.Margin = Th 0 8 0 0
    foreach ($b in $Buttons) {
        $btn = New-Object Windows.Controls.Button
        $btn.Style = $window.FindResource($b.Style); $btn.Content = $b.Text; $btn.Height = 40; $btn.MinWidth = 110
        $btn.Padding = Th 18 0 18 0; $btn.Margin = Th 8 0 0 0
        $btn.Add_Click($b.Click)
        [void]$bar.Children.Add($btn)
    }
    $bar
}

# One line in a change list: page icon, name, then chips on the right.
function New-ChangeRow([int]$Glyph, [string]$Name, $Chips, [string]$Note = '', [string]$IconColor = '#FF8D96', [string]$IconBg = '#2A1115') {
    $row = New-Columns 'Auto', 'Star', 'Auto'
    $row.Margin = Th 10 8 10 8
    $ic = New-IconBadge $Glyph $IconColor $IconBg 28
    $ic.VerticalAlignment = 'Center'; $ic.Margin = Th 0 0 12 0
    [void]$row.Children.Add($ic)
    $sp = New-Object Windows.Controls.StackPanel
    $sp.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($sp, 1)
    $n = New-Text $Name 13.5 '#ECECEF' -Bold
    $n.TextTrimming = 'CharacterEllipsis'
    [void]$sp.Children.Add($n)
    if ($Note) { $nt = New-Text $Note 11.5 '#F87171' -Wrap; $nt.Margin = Th 0 2 0 0; [void]$sp.Children.Add($nt) }
    [void]$row.Children.Add($sp)
    $cp = New-Object Windows.Controls.StackPanel
    $cp.Orientation = 'Horizontal'; $cp.VerticalAlignment = 'Center'; $cp.Margin = Th 10 0 0 0
    [Windows.Controls.Grid]::SetColumn($cp, 2)
    foreach ($c in $Chips) { $c.Margin = Th 6 0 0 0; [void]$cp.Children.Add($c) }
    [void]$row.Children.Add($cp)
    $row
}

function Add-Separator($Panel) {
    $sep = New-Object Windows.Controls.Border
    $sep.Height = 1; $sep.Background = Brush '#1B1B1F'; $sep.Margin = Th 10 0 10 0
    [void]$Panel.Children.Add($sep)
}

function Get-PageOf($Tweak) { $Pages | Where-Object { $_.Id -eq $Tweak.Cat } | Select-Object -First 1 }

# Before applying: everything that will change, grouped by page.
function Show-ApplySheet($Changes, $Values) {
    $SheetBody.Children.Clear()
    $items = @($Tweaks | Where-Object { $Changes.ContainsKey($_.Id) })
    $onCount = @($items | Where-Object { $Changes[$_.Id] }).Count
    $offCount = $items.Count - $onCount
    $total = $Changes.Count + $Values.Count
    $needRestart = @($items | Where-Object { $_.After -eq 'restart' }).Count -gt 0
    $needSignout = @($items | Where-Object { $_.After -eq 'signout' }).Count -gt 0
    $advanced = @($items | Where-Object { $Changes[$_.Id] -and $_.Level -eq 'Advanced' })
    $risky = @(Get-RiskyChanges $Changes)
    $script:PendingRestorePoint = [bool]$RestoreCheck.IsChecked -and $risky.Count -gt 0
    $script:PendingAdvancedCount = $advanced.Count

    $title = "Ready to apply $total changes"
    if ($total -eq 1) { $title = 'Ready to apply 1 change' }
    [void]$SheetBody.Children.Add((New-SheetHeader 0 $title 'Review what will change on this PC. Nothing is touched until you press Apply.'))

    $chips = New-Object Windows.Controls.WrapPanel
    $chips.Margin = Th 0 0 0 10
    if ($onCount) { [void]$chips.Children.Add((New-Chip "$onCount to apply" '#4ADE80' '#12291C' 0xE73E)) }
    if ($offCount) { [void]$chips.Children.Add((New-Chip "$offCount to undo" '#CDCDD3' '#1F1F25' 0xE711)) }
    if ($Values.Count) { [void]$chips.Children.Add((New-Chip "$($Values.Count) Fortnite values" '#FFA1A8' '#2A1115' 0xE7FC)) }
    if ($needRestart) { [void]$chips.Children.Add((New-Chip 'Restart needed' '#FBBF24' '#2E240F' 0xE777)) }
    elseif ($needSignout) { [void]$chips.Children.Add((New-Chip 'Sign-out needed' '#FBBF24' '#2E240F' 0xE777)) }
    [void]$SheetBody.Children.Add($chips)

    # the changes, page by page
    $list = New-SheetPanel
    $ls = New-Object Windows.Controls.StackPanel
    $first = $true
    foreach ($p in $Pages) {
        $mine = @($items | Where-Object { $_.Cat -eq $p.Id })
        if (-not $mine) { continue }
        $hdr = New-Text $p.Title.ToUpper() 10.5 '#77777F' -Bold
        $hdr.Margin = Th 12 $(if ($first) { 8 } else { 14 }) 0 2
        [void]$ls.Children.Add($hdr)
        $first = $false
        foreach ($t in $mine) {
            $c = @()
            if ($Changes[$t.Id]) { $c += New-Chip 'Apply' '#4ADE80' '#12291C' } else { $c += New-Chip 'Undo' '#CDCDD3' '#1F1F25' }
            $lc = $levelColors[$t.Level]
            if ($lc -and $t.Level -ne 'Safe') { $c += New-Chip $t.Level $lc[1] $lc[0] }
            if ($t.After -eq 'restart') { $c += New-Chip 'Restart' '#A1A1AA' '#1F1F25' 0xE777 }
            [void]$ls.Children.Add((New-ChangeRow $p.Glyph $t.Name $c))
        }
    }
    if ($Values.Count) {
        $hdr = New-Text 'FORTNITE SETTINGS' 10.5 '#77777F' -Bold
        $hdr.Margin = Th 12 14 0 2
        [void]$ls.Children.Add($hdr)
        foreach ($d in $FnValueDefs) {
            if (-not $Values.ContainsKey($d.Id)) { continue }
            $from = Get-ValueText $d.Id $script:FnValues[$d.Id].Value
            $to = Get-ValueText $d.Id $Values[$d.Id]
            [void]$ls.Children.Add((New-ChangeRow 0xE7FC $d.Name @((New-Chip "$from  >  $to" '#FFA1A8' '#2A1115'))))
        }
    }
    $scroll = New-Object Windows.Controls.ScrollViewer
    $scroll.MaxHeight = 300; $scroll.VerticalScrollBarVisibility = 'Auto'
    $scroll.Content = $ls
    $list.Child = $scroll
    [void]$SheetBody.Children.Add($list)

    # restore point
    $rp = New-Object Windows.Controls.Border
    $rp.CornerRadius = [Windows.CornerRadius]::new(12); $rp.Padding = Th 14 12 14 12; $rp.Margin = Th 0 0 0 12
    $rg = New-Columns 'Auto', 'Star'
    if (-not $RestoreCheck.IsChecked) {
        $rp.Background = Brush '#16161A'; $rIcon = New-IconBadge 0xEA18 '#A1A1AA' '#1F1F25' 32
        $rText = 'No restore point will be made (you switched that off).'
    } elseif ($risky) {
        $rp.Background = New-GradientBrush '#12291C' '#0F0F12' 1 0; $rIcon = New-IconBadge 0xEA18 '#4ADE80' '#0D3320' 32
        $rText = (T 'A restore point is made first, because of:') + ' ' + (($risky | Select-Object -First 3 | ForEach-Object { T $_.Name }) -join ', ')
        if ($risky.Count -gt 3) { $rText += ' ' + (T "and $($risky.Count - 3) more") }
        $rText += '. ' + (T 'It is skipped if Windows already has one from the last 24 hours.')
    } else {
        $rp.Background = Brush '#16161A'; $rIcon = New-IconBadge 0xEA18 '#A1A1AA' '#1F1F25' 32
        $rText = 'No restore point needed: these are simple switches you can turn back here any time.'
    }
    $rIcon.Margin = Th 0 0 12 0; $rIcon.VerticalAlignment = 'Center'
    [void]$rg.Children.Add($rIcon)
    $rs = New-Object Windows.Controls.StackPanel
    $rs.VerticalAlignment = 'Center'
    [Windows.Controls.Grid]::SetColumn($rs, 1)
    [void]$rs.Children.Add((New-Text 'Restore point' 13 '#ECECEF' -Bold))
    $rt = New-Text $rText 12 '#A1A1AA' -Wrap
    $rt.Margin = Th 0 2 0 0
    [void]$rs.Children.Add($rt)
    [void]$rg.Children.Add($rs)
    $rp.Child = $rg
    [void]$SheetBody.Children.Add($rp)

    if ($advanced) {
        $w = New-CheckCard 'warn' 'Advanced tweaks in this list' ((($advanced | ForEach-Object { T $_.Name }) -join ', ') + '. ' + (T 'Read their descriptions first; they turn off things some people need.'))
        $w.Margin = Th 0 0 0 12
        [void]$SheetBody.Children.Add($w)
    }

    $applyText = "Apply $total changes"
    if ($total -eq 1) { $applyText = 'Apply 1 change' }
    [void]$SheetBody.Children.Add((New-SheetButtons @(
        @{ Style = 'GhostBtn'; Text = 'Cancel'; Click = { Hide-Sheet } }
        @{ Style = 'AccentBtn'; Text = $applyText; Click = {
            $script:ApplyBefore = Get-TunedPercent
            $script:ApplyStarted = Get-Date
            $script:ApplyLogStart = $LogBox.Text.Length
            $cnt = $script:PendingApply.Count + $script:PendingValues.Count
            Write-UiLog ('Applying {0} change(s)...' -f $cnt)
            Start-Work 'apply' $script:PendingApply $script:PendingRestorePoint '' $script:PendingValues
            Show-ApplyLoading ($cnt + [int]$script:PendingRestorePoint) ([bool]$script:PendingAdvancedCount)
        } }
    )))
    Show-Sheet
}

# A loading screen shown while the apply runs: a spinning ring, a live progress bar and the
# tweak being worked on. When advanced tweaks are in the batch it says so, since they touch
# protected Windows settings; the app runs with the rights for them, so they usually apply.
function Show-ApplyLoading([int]$Total, [bool]$HasAdvanced) {
    $script:ApplyLoadingActive = $true
    $SheetBody.Children.Clear()

    $spin = New-Object Windows.Controls.Grid
    $spin.Width = 92; $spin.Height = 92; $spin.HorizontalAlignment = 'Center'; $spin.Margin = Th 0 10 0 20
    $ringBg = New-Object Windows.Shapes.Ellipse
    $ringBg.Margin = Th 6 6 6 6; $ringBg.Stroke = Brush '#26262C'; $ringBg.StrokeThickness = 6
    [void]$spin.Children.Add($ringBg)
    $arc = New-Object Windows.Shapes.Ellipse
    $arc.Margin = Th 6 6 6 6; $arc.Stroke = Brush '#F23A4C'; $arc.StrokeThickness = 6
    $arc.StrokeStartLineCap = 'Round'; $arc.StrokeEndLineCap = 'Round'
    $u = [math]::PI * 80 / 6   # the ring's length measured in stroke widths
    $dash = $u * 0.28
    $arc.StrokeDashArray = New-Object Windows.Media.DoubleCollection (, [double[]]@($dash, $u))
    $arc.RenderTransformOrigin = [Windows.Point]::new(0.5, 0.5)
    $rot = New-Object Windows.Media.RotateTransform 0
    $arc.RenderTransform = $rot
    $ag = New-Object Windows.Media.Effects.DropShadowEffect
    $ag.Color = [Windows.Media.ColorConverter]::ConvertFromString('#E0192B'); $ag.BlurRadius = 22; $ag.ShadowDepth = 0; $ag.Opacity = 0.6
    $arc.Effect = $ag
    [void]$spin.Children.Add($arc)
    # The RGF21 logo in the middle of the ring (the same logo as the window and taskbar icon).
    $cg = New-Object Windows.Controls.Image
    $cg.Width = 52; $cg.Height = 52; $cg.HorizontalAlignment = 'Center'; $cg.VerticalAlignment = 'Center'
    [Windows.Media.RenderOptions]::SetBitmapScalingMode($cg, 'HighQuality')
    try { $cg.Source = New-LogoImage 52 } catch { }
    [void]$spin.Children.Add($cg)
    [void]$SheetBody.Children.Add($spin)
    $rot.BeginAnimation([Windows.Media.RotateTransform]::AngleProperty, (New-Anim 0 360 1000 -Forever))

    $script:LoadTitle = New-Text 'Applying your tweaks' 23 '#FFFFFF' -Bold
    $script:LoadTitle.HorizontalAlignment = 'Center'; $script:LoadTitle.TextAlignment = 'Center'
    [void]$SheetBody.Children.Add($script:LoadTitle)
    $script:LoadSub = New-Text 'Please wait while the changes are made to your PC.' 13 '#A1A1AA' -Wrap
    $script:LoadSub.HorizontalAlignment = 'Center'; $script:LoadSub.TextAlignment = 'Center'; $script:LoadSub.Margin = Th 0 6 0 22
    [void]$SheetBody.Children.Add($script:LoadSub)

    $track = New-Object Windows.Controls.Border
    $track.Height = 10; $track.Width = 520; $track.HorizontalAlignment = 'Center'; $track.CornerRadius = [Windows.CornerRadius]::new(5); $track.Background = Brush '#232328'
    $script:LoadFill = New-Object Windows.Controls.Border
    $script:LoadFill.Width = 0; $script:LoadFill.HorizontalAlignment = 'Left'; $script:LoadFill.CornerRadius = [Windows.CornerRadius]::new(5)
    $script:LoadFill.Background = New-GradientBrush '#F23A4C' '#960D19' 1 0
    $ff = New-Object Windows.Media.Effects.DropShadowEffect
    $ff.Color = [Windows.Media.ColorConverter]::ConvertFromString('#E0192B'); $ff.BlurRadius = 14; $ff.ShadowDepth = 0; $ff.Opacity = 0.7
    $script:LoadFill.Effect = $ff
    $track.Child = $script:LoadFill
    [void]$SheetBody.Children.Add($track)

    $script:LoadStatus = New-Text ('0 / {0}' -f ([math]::Max(1, $Total))) 12.5 '#84848D'
    $script:LoadStatus.HorizontalAlignment = 'Center'; $script:LoadStatus.TextAlignment = 'Center'; $script:LoadStatus.Margin = Th 0 12 0 6
    [void]$SheetBody.Children.Add($script:LoadStatus)

    if ($HasAdvanced) {
        $w = New-CheckCard 'warn' 'Some tweaks need advanced permission' 'The app is running with the rights to apply them, so this usually goes through fine. The odd one may be blocked by Windows and show as failed.'
        $w.Margin = Th 0 16 0 0
        [void]$SheetBody.Children.Add($w)
    }

    Show-Sheet
}

# Called from the work timer while the loading screen is up: moves the bar and the caption.
function Update-ApplyLoading {
    if (-not $script:ApplyLoadingActive) { return }
    $tot = [int]$sync.Total; $cur = [math]::Min([int]$sync.Current, $tot)
    if ($sync.Phase -eq 'Checking') {
        $script:LoadTitle.Text = T 'Finishing up'
        $script:LoadSub.Text = T 'Checking your PC and saving the results.'
        $script:LoadFill.Width = 520
        $script:LoadStatus.Text = T 'Re-checking your PC'
    } else {
        if ($tot -gt 0) { $script:LoadFill.Width = [math]::Max(0.0, [double](520 * $cur / $tot)) }
        $name = [string]$sync.CurrentName
        if ($name) { $script:LoadStatus.Text = (T $name) + '   -   ' + ('{0} / {1}' -f $cur, $tot) }
        else { $script:LoadStatus.Text = '{0} / {1}' -f $cur, $tot }
    }
}

# The big round icon on the results screen: the ring draws itself, then the check mark.
function New-ResultIcon([bool]$Ok) {
    $color = '#4ADE80'; $deep = '#16A34A'
    if (-not $Ok) { $color = '#FBBF24'; $deep = '#B45309' }
    $g = New-Object Windows.Controls.Grid
    $g.Width = 104; $g.Height = 104; $g.HorizontalAlignment = 'Center'; $g.Margin = Th 0 4 0 14
    $halo = New-Object Windows.Shapes.Ellipse
    $halo.Fill = New-GradientBrush ($color -replace '#', '#33') ($deep -replace '#', '#11')
    $glow = New-Object Windows.Media.Effects.DropShadowEffect
    $glow.Color = [Windows.Media.ColorConverter]::ConvertFromString($color); $glow.BlurRadius = 40; $glow.ShadowDepth = 0; $glow.Opacity = 0.55
    $halo.Effect = $glow
    [void]$g.Children.Add($halo)
    $ring = New-Object Windows.Shapes.Ellipse
    $ring.Margin = Th 6 6 6 6; $ring.Stroke = Brush $color; $ring.StrokeThickness = 4
    $circ = [math]::PI * 92 / 4   # circumference in stroke widths
    $ring.StrokeDashArray = New-Object Windows.Media.DoubleCollection (, [double[]]@($circ, $circ))
    $ring.RenderTransformOrigin = [Windows.Point]::new(0.5, 0.5)
    $ring.RenderTransform = New-Object Windows.Media.RotateTransform -90
    [void]$g.Children.Add($ring)
    $mark = New-Object Windows.Shapes.Path
    if ($Ok) { $mark.Data = [Windows.Media.Geometry]::Parse('M32,53 L46,67 L73,39'); $len = 59 / 7 }
    else { $mark.Data = [Windows.Media.Geometry]::Parse('M52,30 L52,58 M52,70 L52,72'); $len = 44 / 7 }
    $mark.Stroke = Brush '#FFFFFF'; $mark.StrokeThickness = 7
    $mark.StrokeStartLineCap = 'Round'; $mark.StrokeEndLineCap = 'Round'; $mark.StrokeLineJoin = 'Round'
    $mark.StrokeDashArray = New-Object Windows.Media.DoubleCollection (, [double[]]@($len, $len))
    $mark.StrokeDashOffset = $len
    [void]$g.Children.Add($mark)
    $a1 = New-Object Windows.Media.Animation.DoubleAnimation $circ, 0, (New-Duration 650)
    $e1 = New-Object Windows.Media.Animation.CubicEase; $e1.EasingMode = 'EaseOut'; $a1.EasingFunction = $e1
    $ring.BeginAnimation([Windows.Shapes.Shape]::StrokeDashOffsetProperty, $a1)
    $a2 = New-Object Windows.Media.Animation.DoubleAnimation $len, 0, (New-Duration 380)
    $a2.BeginTime = [TimeSpan]::FromMilliseconds(520); $a2.EasingFunction = $e1
    $mark.BeginAnimation([Windows.Shapes.Shape]::StrokeDashOffsetProperty, $a2)
    $pop = New-Object Windows.Media.ScaleTransform 0.6, 0.6
    $g.RenderTransformOrigin = [Windows.Point]::new(0.5, 0.5); $g.RenderTransform = $pop
    $be = New-Object Windows.Media.Animation.BackEase; $be.Amplitude = 0.5; $be.EasingMode = 'EaseOut'
    $a3 = New-Object Windows.Media.Animation.DoubleAnimation 0.6, 1, (New-Duration 520); $a3.EasingFunction = $be
    $pop.BeginAnimation([Windows.Media.ScaleTransform]::ScaleXProperty, $a3)
    $pop.BeginAnimation([Windows.Media.ScaleTransform]::ScaleYProperty, $a3)
    $g
}

function New-ResultTile([string]$Value, [string]$Label, [string]$Color) {
    $b = New-Object Windows.Controls.Border
    $b.Background = Brush '#0F0F12'; $b.BorderBrush = Brush '#24242A'; $b.BorderThickness = Th 1 1 1 1
    $b.CornerRadius = [Windows.CornerRadius]::new(12); $b.Padding = Th 14 12 14 12; $b.Margin = Th 0 0 10 0
    $sp = New-Object Windows.Controls.StackPanel
    $v = New-Text $Value 24 $Color -Bold
    $v.HorizontalAlignment = 'Center'
    $l = New-Text $Label 11.5 '#84848D'
    $l.HorizontalAlignment = 'Center'; $l.TextAlignment = 'Center'; $l.TextWrapping = 'Wrap'
    [void]$sp.Children.Add($v); [void]$sp.Children.Add($l)
    $b.Child = $sp
    $b
}

# After applying: what happened, with a before/after of how tuned the PC is.
function Show-ResultSheet($Changes, $Values, $Failed, [bool]$Restart, [bool]$Signout) {
    $script:ApplyLoadingActive = $false
    $SheetBody.Children.Clear()
    $failedNames = @{}
    foreach ($f in $Failed) { $i = $f.IndexOf(': '); if ($i -gt 0) { $failedNames[$f.Substring(0, $i)] = $f.Substring($i + 2) } }
    $ok = $Failed.Count -eq 0
    $secs = 0
    if ($script:ApplyStarted) { $secs = [math]::Round(((Get-Date) - $script:ApplyStarted).TotalSeconds, 1) }
    $applied = $Changes.Count + $Values.Count - $Failed.Count

    [void]$SheetBody.Children.Add((New-ResultIcon $ok))
    $title = New-Text $(if ($ok) { 'All done' } else { 'Done, with some problems' }) 26 '#FFFFFF' -Bold
    $title.HorizontalAlignment = 'Center'
    [void]$SheetBody.Children.Add($title)
    $sub = New-Text ("{0} change(s) applied in {1} s" -f $applied, $secs) 13 '#A1A1AA'
    $sub.HorizontalAlignment = 'Center'; $sub.Margin = Th 0 4 0 18
    [void]$SheetBody.Children.Add($sub)

    # before / after
    $before = [int]$script:ApplyBefore; $after = [int](Get-TunedPercent)
    $meter = New-SheetPanel
    $meter.Padding = Th 18 14 18 16
    $ms = New-Object Windows.Controls.StackPanel
    $line = New-Object Windows.Controls.TextBlock
    $line.FontSize = 15; $line.Foreground = Brush '#ECECEF'
    $r1 = New-Object Windows.Documents.Run 'Your PC is now'
    $r2 = New-Object Windows.Documents.Run " $before%"; $r2.Foreground = Brush '#F23A4C'; $r2.FontWeight = 'Bold'; $r2.FontSize = 20
    $r3 = New-Object Windows.Documents.Run ' tuned'
    $line.Inlines.Add($r1); $line.Inlines.Add($r2); $line.Inlines.Add($r3)
    [void]$ms.Children.Add($line)
    $track = New-Object Windows.Controls.Border
    $track.Height = 10; $track.Width = 540; $track.HorizontalAlignment = 'Left'; $track.CornerRadius = [Windows.CornerRadius]::new(5); $track.Background = Brush '#232328'; $track.Margin = Th 0 10 0 6
    $fill = New-Object Windows.Controls.Border
    $fill.HorizontalAlignment = 'Left'; $fill.CornerRadius = [Windows.CornerRadius]::new(5)
    $fill.Background = New-GradientBrush '#F23A4C' '#960D19' 1 0
    $fg = New-Object Windows.Media.Effects.DropShadowEffect
    $fg.Color = [Windows.Media.ColorConverter]::ConvertFromString('#E0192B'); $fg.BlurRadius = 14; $fg.ShadowDepth = 0; $fg.Opacity = 0.7
    $fill.Effect = $fg
    $track.Child = $fill
    [void]$ms.Children.Add($track)
    $was = New-Text ("was {0}%" -f $before) 11.5 '#77777F'
    [void]$ms.Children.Add($was)
    $meter.Child = $ms
    [void]$SheetBody.Children.Add($meter)
    $W = 540
    $fill.Width = [math]::Max(0.0, [double]($W * $before / 100))
    $grow = New-Object Windows.Media.Animation.DoubleAnimation ([math]::Max(0.0, [double]($W * $before / 100))), ([math]::Max(0.0, [double]($W * $after / 100))), (New-Duration 1100)
    $grow.BeginTime = [TimeSpan]::FromMilliseconds(500)
    $ce = New-Object Windows.Media.Animation.CubicEase; $ce.EasingMode = 'EaseOut'; $grow.EasingFunction = $ce
    $fill.BeginAnimation([Windows.FrameworkElement]::WidthProperty, $grow)
    # count the number up alongside the bar
    $script:CountRun = $r2; $script:CountFrom = $before; $script:CountTo = $after; $script:CountStart = (Get-Date).AddMilliseconds(500)
    $ct = New-Object Windows.Threading.DispatcherTimer
    $ct.Interval = [TimeSpan]::FromMilliseconds(30)
    $ct.Add_Tick({
        param($s)
        $p = ((Get-Date) - $script:CountStart).TotalMilliseconds / 1100
        if ($p -lt 0) { return }
        if ($p -ge 1) { $p = 1; $s.Stop() }
        $eased = 1 - [math]::Pow(1 - $p, 3)
        $script:CountRun.Text = ' {0}%' -f [math]::Round($script:CountFrom + ($script:CountTo - $script:CountFrom) * $eased)
    })
    $ct.Start()

    # tiles
    $tiles = New-Object Windows.Controls.Primitives.UniformGrid
    $n = 2; if (-not $ok) { $n = 3 }
    $tiles.Columns = $n; $tiles.Margin = Th 0 0 -10 12
    [void]$tiles.Children.Add((New-ResultTile "$applied" 'Applied' '#4ADE80'))
    if (-not $ok) { [void]$tiles.Children.Add((New-ResultTile "$($Failed.Count)" 'Failed' '#F87171')) }
    if ($Restart) { [void]$tiles.Children.Add((New-ResultTile ([string][char]0x21BB) 'Restart needed' '#FBBF24')) }
    elseif ($Signout) { [void]$tiles.Children.Add((New-ResultTile ([string][char]0x21BB) 'Sign-out needed' '#FBBF24')) }
    else { [void]$tiles.Children.Add((New-ResultTile ([string][char]0x2713) 'Active now' '#4ADE80')) }
    [void]$SheetBody.Children.Add($tiles)

    # restore point outcome, read from this run's log
    $log = ''
    if ($null -ne $script:ApplyLogStart -and $LogBox.Text.Length -ge $script:ApplyLogStart) { $log = $LogBox.Text.Substring($script:ApplyLogStart) }
    $rpText = $null
    if ($log -match 'Restore point created') { $rpText = 'Restore point made before the changes.' }
    elseif ($log -match 'Restore point skipped') { $rpText = 'Restore point skipped: Windows already had one from today.' }
    elseif ($log -match 'Could not create a restore point') { $rpText = "Couldn't make a restore point; every switch can still be turned back." }
    if ($rpText) {
        $rp = New-Text $rpText 12 '#84848D' -Wrap
        $rp.Margin = Th 4 0 0 12
        [void]$SheetBody.Children.Add($rp)
    }

    # the checklist of what changed
    $hdr = New-Text 'WHAT CHANGED' 10.5 '#77777F' -Bold
    $hdr.Margin = Th 4 0 0 6
    [void]$SheetBody.Children.Add($hdr)
    $list = New-SheetPanel
    $ls = New-Object Windows.Controls.StackPanel
    $i = 0
    foreach ($t in @($Tweaks | Where-Object { $Changes.ContainsKey($_.Id) })) {
        $err = $failedNames[$t.Name]
        $p = Get-PageOf $t
        if ($err) { $chip = New-Chip 'Failed' '#F87171' '#341416' 0xE711; $row = New-ChangeRow 0xE711 $t.Name @($chip) $err '#F87171' '#341416' }
        elseif ($Changes[$t.Id]) { $row = New-ChangeRow 0xE73E $t.Name @((New-Chip 'Applied' '#4ADE80' '#12291C')) '' '#4ADE80' '#12291C' }
        else { $row = New-ChangeRow 0xE73E $t.Name @((New-Chip 'Undone' '#CDCDD3' '#1F1F25')) '' '#A1A1AA' '#1F1F25' }
        if ($i) { Add-Separator $ls }
        [void]$ls.Children.Add($row)
        if ($i -lt 14) { Add-Entrance $row (700 + 45 * $i) }
        $i++
    }
    if ($Values.Count) {
        foreach ($d in $FnValueDefs) {
            if (-not $Values.ContainsKey($d.Id)) { continue }
            if ($i) { Add-Separator $ls }
            $row = New-ChangeRow 0xE73E $d.Name @((New-Chip (Get-ValueText $d.Id $Values[$d.Id]) '#FFA1A8' '#2A1115')) '' '#4ADE80' '#12291C'
            [void]$ls.Children.Add($row)
            if ($i -lt 14) { Add-Entrance $row (700 + 45 * $i) }
            $i++
        }
    }
    $scroll = New-Object Windows.Controls.ScrollViewer
    $scroll.MaxHeight = 220; $scroll.VerticalScrollBarVisibility = 'Auto'
    $scroll.Content = $ls
    $list.Child = $scroll
    [void]$SheetBody.Children.Add($list)

    if ($Restart) {
        [void]$SheetBody.Children.Add((New-SheetButtons @(
            @{ Style = 'GhostBtn'; Text = 'Later'; Click = { Hide-Sheet } }
            @{ Style = 'AccentBtn'; Text = 'Restart now'; Click = { Restart-Computer -Force } }
        )))
    } elseif ($Signout) {
        [void]$SheetBody.Children.Add((New-SheetButtons @(
            @{ Style = 'GhostBtn'; Text = 'Later'; Click = { Hide-Sheet } }
            @{ Style = 'AccentBtn'; Text = 'Sign out now'; Click = { shutdown.exe /l } }
        )))
    } else {
        [void]$SheetBody.Children.Add((New-SheetButtons @(@{ Style = 'AccentBtn'; Text = 'Done'; Click = { Hide-Sheet } })))
    }
    Show-Sheet
}

function Set-Busy([bool]$Value) {
    $script:Busy = $Value
    foreach ($b in $HeaderActions.Children) { $b.IsEnabled = -not $Value }
    $ContentPanel.IsHitTestVisible = -not $Value
    $RestoreCheck.IsEnabled = -not $Value
    if ($Value) { $Progress.Visibility = 'Visible'; $Progress.Value = 0 } else { $Progress.Visibility = 'Collapsed' }
    Update-Pending
}

function Start-Work([string]$Mode, [hashtable]$Changes = @{}, [bool]$RestorePoint = $false, [string]$ActionId = '', [hashtable]$Values = @{}, [switch]$Confirmed) {
    # Premium (4.1): turning a Premium switch on or running a Premium action first re-confirms with
    # the bot when the last yes is older than $PremiumReconfirmMinutes minutes.
    if (-not $Confirmed -and $script:PackLoaded -and $PremiumApiUrl -and $script:DiscordToken -and -not (Test-PremiumFresh) -and (Test-NeedsPremiumConfirm $Mode $Changes $ActionId $Values)) {
        $script:DeferredWork = @{ Mode = $Mode; Changes = $Changes; RestorePoint = $RestorePoint; ActionId = $ActionId; Values = $Values }
        Write-UiLog 'Confirming Premium with the server...'
        Set-Busy $true
        Start-PremiumCheck { Resume-DeferredWork }
        return
    }
    # Premium gate for the engine (not only the page locks): without Premium, switches on Premium
    # pages can't be turned ON (turning them off = back to the Windows default stays allowed) and
    # Premium-only actions don't run. Changes are removed in place so the result sheet matches.
    $locked = @(Get-LockedCats)
    if ($Mode -eq 'apply' -and $Changes -and $locked.Count) {
        # Premium-pack switches on free pages (e.g. Sound) are gated by id, not by page.
        $skip = @($Tweaks | Where-Object { $Changes.ContainsKey($_.Id) -and $Changes[$_.Id] -and (($locked -contains $_.Cat) -or (@($script:PremiumIds) -contains $_.Id)) })
        foreach ($t in $skip) { $Changes.Remove($t.Id) }
        $fnLocked = @($Pages | Where-Object { $_.Type -eq 'fortnite' -and ($locked -contains $_.Id) }).Count -gt 0
        if ($fnLocked -and $Values -and $Values.Count) { $skip += @($Values.Keys); $Values.Clear() }
        if ($skip.Count) {
            Write-UiLog "Skipped $($skip.Count) Premium change(s): Premium isn't active."
            Show-Toast "$($skip.Count) Premium change(s) skipped - Premium isn't active." 'warn'
            if ($Changes.Count -eq 0 -and (-not $Values -or $Values.Count -eq 0)) { $RestorePoint = $false }   # nothing left: no restore point
        }
    }
    if ($Mode -eq 'action' -and (Test-PremiumAction $ActionId)) {
        Write-UiLog "Blocked a Premium action ($ActionId): Premium isn't active."
        Show-Toast 'That is a Premium feature. Open the Premium page to unlock it.' 'warn'
        $ActionId = 'premium-locked'   # still runs the job (a no-op) so callers waiting on Complete-Work move on
    }
    if ($Mode -eq 'apply' -and $script:IsPremium -and (Test-NeedsPremiumConfirm $Mode $Changes $ActionId $Values)) { Set-PremiumChangesMark 'applied' }
    $sync.Log     = New-Object 'System.Collections.Concurrent.ConcurrentQueue[string]'
    $sync.State   = [hashtable]::Synchronized(@{})
    $sync.Rec     = [hashtable]::Synchronized(@{})
    $sync.Details = [hashtable]::Synchronized(@{})
    $sync.Install = [hashtable]::Synchronized(@{})
    $sync.NetTest = $null
    $sync.PackData = [hashtable]::Synchronized(@{})
    $sync.Nvidia  = $null
    $sync.Amd     = $null
    $sync.Fortnite = $null
    $sync.FnValues = $null
    $sync.Apps    = $null
    $sync.GpuClean = $null; $sync.GcResult = $null   # Clean driver install page (4.4.2)
    $sync.After   = [hashtable]::Synchronized(@{})
    $sync.Failed  = [System.Collections.ArrayList]::Synchronized((New-Object System.Collections.ArrayList))
    $sync.Report  = $null
    $sync.Ok = 0; $sync.Total = 0; $sync.Current = 0; $sync.Phase = ''; $sync.CurrentName = ''
    $sync.Halted = $false; $sync.RestoreStatus = ''
    $sync.GameGpuReady = $false
    $sync.Done    = $false
    $script:LastJobMessage = ''
    # 4.4.3: a runspace opened ahead of time on a background thread (opening one takes a moment).
    $rs = Use-SpareRunspace $script:SpareJobRs
    $script:SpareJobRs = $null
    if (-not $rs) {
        $rs = [runspacefactory]::CreateRunspace()
        $rs.ApartmentState = 'STA'
        $rs.Open()
    }
    $rs.SessionStateProxy.SetVariable('sync', $sync)
    $script:SpareJobRs = New-SpareRunspace -Sta   # ready for the next job
    $ps = [powershell]::Create()
    $ps.Runspace = $rs
    # The Premium pack goes to the job in memory only (as text), never through a file.
    $packCode = ''; $packTweaks = ''; $undoJson = ''
    if ($script:IsPremium -and $script:Pack) { $packCode = $script:Pack.Engine; $packTweaks = $script:Pack.TweaksJson }
    if ($ActionId -eq 'premium-undo') { $undoJson = [string]$script:PendingUndoJson; $script:PendingUndoJson = $null }
    [void]$ps.AddScript($JobScript.ToString()).AddArgument($script:EngineText).AddArgument($Mode).AddArgument($Changes).AddArgument($RestorePoint).AddArgument($ActionId).AddArgument($Values).AddArgument([string[]]$locked).AddArgument($packCode).AddArgument($packTweaks).AddArgument($undoJson)
    $script:Job = @{ PS = $ps; RS = $rs; Handle = $ps.BeginInvoke(); Mode = $Mode; ActionId = $ActionId }
    Set-Busy $true
}

function Complete-Work {
    try { [void]$script:Job.PS.EndInvoke($script:Job.Handle) } catch { Write-UiLog "Error: $($_.Exception.Message)"; Send-BugReport 'Job' ([string]$script:Job.Mode) $_.Exception.Message $_.ScriptStackTrace }
    $script:Job.PS.Dispose(); $script:Job.RS.Dispose()
    $mode = $script:Job.Mode
    $jobAction = [string]$script:Job.ActionId
    $script:Job = $null
    $script:PremChangesCache = $null   # re-check "Premium changes on this PC" after any job

    if ($mode -ne 'action') {
        foreach ($t in $Tweaks) {
            $s = $null
            if ($sync.State.ContainsKey($t.Id)) { $s = $sync.State[$t.Id] }
            $script:State[$t.Id] = $s
            $script:Rec[$t.Id] = [bool]$sync.Rec[$t.Id]
            $script:Details[$t.Id] = $sync.Details[$t.Id]
            $u = $script:Ui[$t.Id]
            $u.Check.IsChecked = [bool]$s
            $u.Check.IsEnabled = $null -ne $s
            if ($null -eq $s) {
                $u.Note.Text = 'Not available on this PC.'
                if ($t.Missing) { $u.Note.Text = $t.Missing }
                $u.Note.Visibility = 'Visible'
            }
            elseif ($t.Section -eq 'Retired') { $u.Note.Text = "Retired: $($t.Missing) Click Undo, then apply, to remove it."; $u.Note.Visibility = 'Visible' }
            else { $u.Note.Visibility = 'Collapsed' }
            if ($u.DetBorder.Visibility -eq 'Visible') { $u.DetBox.Text = $script:Details[$t.Id] }
            Update-Card $t.Id
        }
        if ($sync.Report) { $script:Report = $sync.Report }
        foreach ($it in $InstallItems) { if ($sync.Install.ContainsKey($it.Id)) { $script:Install[$it.Id] = [bool]$sync.Install[$it.Id] } }
        Update-Counts
        if ($script:UndoCacheDirty) { Save-UndoCache }   # 4.4.3: the offline undo list, written in the background
    }
    if ($sync.NetTest) { $script:NetTest = $sync.NetTest }
    if ($sync.PackData) { foreach ($k in @($sync.PackData.Keys)) { $script:PackData[$k] = $sync.PackData[$k] } }
    if ($sync.Apps) { $script:Apps = $sync.Apps }
    if ($sync.GpuClean) { $script:GpuClean = $sync.GpuClean }
    elseif ($jobAction -match '^gpuclean-(install|full|remove)') { $script:GpuClean = $null }   # read the card again after a change
    elseif ($jobAction -eq 'gpuclean-scan') { $script:GpuClean = @{ Error = [string]$script:LastJobMessage; Gpus = @(); Time = (Get-Date).ToString('HH:mm') } }   # a failed check: no endless re-check
    if ($sync.GameGpuReady) { $script:GameGpu = @($sync.GameGpu); $script:Hybrid = [bool]$sync.Hybrid }
    if ($sync.Nvidia) { $script:Nvidia = $sync.Nvidia }
    if ($sync.Amd) { $script:Amd = $sync.Amd }
    if ($sync.Fortnite) { $script:Fortnite = $sync.Fortnite }
    if ($sync.FnValues) {
        $script:FnValues = $sync.FnValues
        # Picks the file now holds are done; ones that failed (Fortnite was open) stay picked.
        foreach ($id in @($script:FnChosen.Keys)) {
            $st = $script:FnValues[$id]
            if (-not $st -or (Test-IniValue $st.Value $script:FnChosen[$id])) { $script:FnChosen.Remove($id) }
        }
    }
    Set-Busy $false
    $StatusText.Text = ''   # idle: the footer shows just the app name and version

    # Setup-guide hooks: remember the first PC check is done, and drive the wizard's steps.
    if ($mode -eq 'detect') { $script:DetectDone = $true }
    if ($script:WizWaiting -and $mode -eq 'detect') { Wizard-Do; return }
    if ($script:WizBusy -and $mode -ne 'detect') { Wizard-AfterAction; return }

    $list = @($Tweaks | Where-Object { $_.Kind -ne 'startup' -and $null -ne $script:State[$_.Id] })
    $on = @($list | Where-Object { $script:State[$_.Id] }).Count
    if ($mode -eq 'detect') {
        $warn = 0
        if ($script:Report) { $warn = @($script:Report.Checks | Where-Object { $_.Status -eq 'warn' }).Count }
        Write-UiLog "Ready. $on of $($list.Count) tweaks are on; $warn health check(s) need attention."
    }
    if ($mode -eq 'action') {
        $kind = 'ok'
        if ($script:LastJobMessage -match 'FAILED|Error|Could not|couldn') { $kind = 'warn' }
        if ($kind -eq 'warn' -and $script:LastJobMessage -match 'FAILED|Error') { Send-BugReport 'Action' $jobAction $script:LastJobMessage }
        if ($jobAction -ne 'gpuclean-scan') { Show-Toast $script:LastJobMessage $kind }
        if ($jobAction -like 'gpuclean-*') {
            if ($sync.Halted) {
                Show-Dialog 'Couldn''t make a restore point' 'Windows could not create a restore point, so nothing was changed. You can go on without one, but then System Restore can''t take you back if something goes wrong.' 'Go on without one' 'Cancel' {
                    Start-Work 'action' @{} $false ($script:GcLastId -replace 'rp=1', 'rp=0')
                }
            } elseif ($sync.GcResult) {
                Show-Dialog ([string]$sync.GcResult.Title) ([string]$sync.GcResult.Text)
            }
            if ($sync.After['restart']) { $RestartText.Text = 'Restart your PC to finish installing the graphics driver.'; $RestartBanner.Visibility = 'Visible' }
        }
        if ($jobAction -eq 'premium-undo' -and $kind -eq 'ok') {
            Set-PremiumChangesMark 'undone'
            if ($script:Page -and -not $script:SearchActive -and -not $script:IsPremium) { Show-Page $script:Page }   # hides the Undo button
        }
    }
    if ($mode -eq 'apply' -and $sync.Halted) {
        # A restore point was needed for these changes but Windows couldn't make one: nothing was applied.
        Show-Dialog 'Couldn''t make a restore point' 'Windows could not create a restore point, so nothing was changed. You can apply without one, but you would not be able to roll these changes back with System Restore if something went wrong.' 'Apply without a restore point' 'Cancel' {
            if ($script:PendingApply -and $script:PendingApply.Count) { Start-Work 'apply' $script:PendingApply $false }
        }
        return
    }
    if ($mode -eq 'apply') {
        $failed = @($sync.Failed)
        $restart = [bool]$sync.After['restart']
        $signout = [bool]$sync.After['signout']
        $msg = T ('{0} change(s) applied.' -f $sync.Ok)
        if ($failed) { $msg += "`n`n{0} failed:`n- {1}" -f $failed.Count, ($failed -join "`n- ") }
        if ($restart) { $msg += "`n`n" + (T 'Restart your PC to finish applying everything.') }
        elseif ($signout) { $msg += "`n`n" + (T 'Sign out and back in to finish applying everything.') }
        Write-UiLog ('Done: {0} applied, {1} failed.' -f $sync.Ok, $failed.Count)
        if ($failed) { Send-FailedReports 'Apply' $failed }
        if ($restart -or $signout) {
            if ($restart) { $RestartText.Text = 'Restart your PC to finish applying your changes.' }
            else { $RestartText.Text = 'Sign out or restart to finish applying your changes.' }
            $RestartBanner.Visibility = 'Visible'
        }
        Show-ResultSheet $script:PendingApply $script:PendingValues $failed $restart $signout
    }
    if ($mode -eq 'install') {
        $failed = @($sync.Failed)
        $msg = T ('{0} item(s) installed.' -f $sync.Ok)
        if ($failed) { $msg += "`n`n{0} had a problem:`n- {1}" -f $failed.Count, ($failed -join "`n- ") }
        Write-UiLog ('Install finished: {0} done, {1} failed.' -f $sync.Ok, $failed.Count)
        if ($failed) { Send-FailedReports 'Install' $failed }   # includes ExitLag download / signature failures
        $t = 'Installed'
        if ($failed) { $t = 'Done, with some problems' }
        Show-Dialog $t $msg
    }
    if ($script:SearchActive) { Show-Search $SearchBox.Text.Trim() } else { Show-Page $script:Page }
    # Some actions change switches (restoring the NVIDIA backup): read the PC again.
    if ($mode -eq 'action' -and $sync.After['recheck']) { Write-UiLog 'Checking your PC...'; Start-Work 'detect' }
}

# --- Setup guide (the beginner wizard) -------------------------------------------------------
# A full-screen, step-by-step flow for people who don't know (or care) what a registry is. Each
# step is one plain question with a big "Do it" or "Skip"; the real work reuses the normal engine
# (Start-Work), and the step advances by itself when that finishes. "Advanced" is the whole tabbed
# app underneath, untouched.
$WizardSteps = @(
    @{ Kind = 'intro'; Glyph = 0xE7FC; Title = "Let's set up your PC for gaming"; Primary = 'Start'
       Blurb = "I'll take you through a few quick steps to make your PC faster and cleaner for games. You can skip any step, and everything can be undone later. I'll make a safety restore point before changing anything." }
    @{ Kind = 'apply'; Glyph = 0xE7FC; Title = 'Speed up games'; Primary = 'Do it'
       Blurb = 'Turn on the settings that make games run smoother and feel more responsive: less delay, and the game you''re playing gets first call on your PC. These are the safe, recommended ones - all reversible, and I make a restore point first.'
       Cats = @('Gaming', 'Audio', 'NVIDIA', 'AMD', 'Power', 'Network', 'Interrupts', 'Input', 'Responsiveness') }
    @{ Kind = 'apply'; Glyph = 0xE74D; Title = 'Clean up Windows'; Primary = 'Do it'
       Blurb = 'Remove ads, pop-ups, tracking and background clutter that slow Windows down and get in your way.'
       Cats = @('Privacy', 'Ads', 'System', 'Services', 'Startup') }
    @{ Kind = 'debloat'; Glyph = 0xE74C; Title = 'Remove apps you never use'; Primary = 'Remove them'
       Blurb = 'Windows comes with apps most people never open. I''ll clear out the usual ones. You can always reinstall any of them from the Microsoft Store later.' }
    @{ Kind = 'install'; Glyph = 0xE896; Title = 'Install what games need'; Primary = 'Install'
       Blurb = 'Install the behind-the-scenes bits games rely on, like Visual C++, DirectX and .NET. Nothing else, and nothing you have to set up.' }
    @{ Kind = 'finish'; Glyph = 0xE73E; Title = "You're all set!"; Primary = 'Finish'
       Blurb = 'Your PC is set up for gaming. If a step said a restart was needed, do that when it suits you. You can run this guide again any time, or open Advanced for full control.' }
)
$script:WizStep = 0
$script:WizBusy = $false          # a step's work is running
$script:WizWaiting = $false       # a step was started before the first PC check finished
$script:WizNeedsRestart = $false
$script:DetectDone = $false
$script:WizExitLag = $false       # 4.4.0: opt-in ExitLag on the install step (unticked by default)

# The ExitLag item from the free pack, or $null when the pack has none or it is already installed.
function Get-WizExitLagItem {
    $it = @($InstallItems | Where-Object { $_.Id -eq 'exitlag' }) | Select-Object -First 1
    if (-not $it -or $script:Install['exitlag']) { return $null }
    $it
}

# Opt-in card on the install step: the app's switch, OFF unless the user turns it on.
function New-WizExitLagOption {
    $card = New-Card
    $card.Margin = Th 0 26 0 0; $card.Cursor = [Windows.Input.Cursors]::Hand
    $grid = New-Columns 'Auto', 'Star'
    $cb = New-Object Windows.Controls.CheckBox
    $cb.Style = $window.FindResource('Toggle')
    $cb.VerticalAlignment = 'Top'; $cb.Margin = Th 0 1 16 0
    $cb.IsChecked = [bool]$script:WizExitLag
    $cb.Add_Click({ param($s, $e) $script:WizExitLag = [bool]$s.IsChecked; Write-UiLog ('ExitLag opt-in: ' + $(if ($script:WizExitLag) { 'on' } else { 'off' })) })
    [void]$grid.Children.Add($cb)
    $text = New-Object Windows.Controls.StackPanel
    [Windows.Controls.Grid]::SetColumn($text, 1)
    [void]$text.Children.Add((New-Text 'Install ExitLag (optional)' 14.5 '#F4F4F5' -Bold))
    $d = New-Text 'Ping optimizer. A paid service with a free trial, and it needs an ExitLag account. Downloaded from exitlag.com and only run if it is signed by ExitLag; its installer opens for you to finish.' 12.5 '#93939C' -Wrap
    $d.Margin = Th 0 4 0 0
    [void]$text.Children.Add($d)
    [void]$grid.Children.Add($text)
    $card.Child = $grid
    # Clicking anywhere on the card flips the switch too (same as the tweak cards; the switch itself handles its own click).
    $script:WizExitLagCheck = $cb
    $card.Add_MouseLeftButtonUp({
        param($s, $e)
        $c = $script:WizExitLagCheck
        $c.IsChecked = -not [bool]$c.IsChecked; $script:WizExitLag = [bool]$c.IsChecked
        Write-UiLog ('ExitLag opt-in: ' + $(if ($script:WizExitLag) { 'on' } else { 'off' }))
    })
    $card.Add_MouseEnter({ param($s, $e) $s.Background = Brush '#1A1A1F' })
    $card.Add_MouseLeave({ param($s, $e) $s.Background = Brush '#141418' })
    $card
}

# One big friendly button.
function New-WizButton([string]$Text, [string]$Style, [scriptblock]$OnClick) {
    $b = New-Object Windows.Controls.Button
    $b.Style = $window.FindResource($Style)
    $b.Content = $Text; $b.Height = 48; $b.MinWidth = 150; $b.Padding = Th 26 0 26 0; $b.FontSize = 15; $b.Margin = Th 7 0 7 0
    $b.Add_Click($OnClick)
    $b
}

function Render-WizardStep {
    $step = $WizardSteps[$script:WizStep]
    $isWork = $step.Kind -in 'apply', 'debloat', 'install'
    $stack = New-Object Windows.Controls.StackPanel
    $stack.Width = 580; $stack.HorizontalAlignment = 'Center'

    # Progress dots for the doing-steps (steps 1..N-2; intro and finish don't count).
    $workTotal = @($WizardSteps | Where-Object { $_.Kind -in 'apply', 'debloat', 'install' }).Count
    if ($isWork) {
        $num = $script:WizStep   # welcome is 0, so step index == step number
        $p = New-Text ("STEP $num OF $workTotal") 12 '#FF8D96' -Bold
        $p.HorizontalAlignment = 'Center'; $p.Margin = Th 0 0 0 18
        [void]$stack.Children.Add($p)
    }
    $badge = New-IconBadge $step.Glyph '#FF8D96' '#2A1115' 66
    $badge.HorizontalAlignment = 'Center'; $badge.Margin = Th 0 0 0 20
    [void]$stack.Children.Add($badge)
    $title = New-Text $step.Title 27 '#FFFFFF' -Bold -Wrap
    $title.HorizontalAlignment = 'Center'; $title.TextAlignment = 'Center'
    [void]$stack.Children.Add($title)
    $blurb = New-Text $step.Blurb 15 '#C9C9CF' -Wrap
    $blurb.HorizontalAlignment = 'Center'; $blurb.TextAlignment = 'Center'; $blurb.Margin = Th 0 14 0 0; $blurb.MaxWidth = 520; $blurb.LineHeight = 22
    [void]$stack.Children.Add($blurb)

    if ($script:WizBusy) {
        # Working: a calm spinner and a reassuring line, no buttons to press.
        $bar = New-Object Windows.Controls.ProgressBar
        $bar.IsIndeterminate = $true; $bar.Width = 240; $bar.Height = 5; $bar.Margin = Th 0 32 0 0
        $bar.Foreground = Brush '#F23A4C'; $bar.Background = Brush '#1E1E23'; $bar.BorderThickness = [Windows.Thickness]::new(0)
        [void]$stack.Children.Add($bar)
        $wt = New-Text $(if ($script:WizWaiting) { 'Checking your PC first...' } else { 'Working on it - this only takes a moment.' }) 13 '#A1A1AA'
        $wt.HorizontalAlignment = 'Center'; $wt.Margin = Th 0 14 0 0
        [void]$stack.Children.Add($wt)
    } else {
        if ($step.Kind -eq 'install' -and (Get-WizExitLagItem)) { [void]$stack.Children.Add((New-WizExitLagOption)) }
        $row = New-Object Windows.Controls.StackPanel
        $row.Orientation = 'Horizontal'; $row.HorizontalAlignment = 'Center'; $row.Margin = Th 0 34 0 0
        if ($isWork) { [void]$row.Children.Add((New-WizButton 'Skip' 'GhostBtn' { Wizard-Next })) }
        [void]$row.Children.Add((New-WizButton ($step.Primary + $(if ($isWork) { '  ->' } else { '' })) 'AccentBtn' { Wizard-Do }))
        [void]$stack.Children.Add($row)
        # An always-there way out of the guide.
        if ($step.Kind -ne 'finish') {
            $exit = New-Object Windows.Controls.Button
            $exit.Style = $window.FindResource('LinkBtn')
            $exit.Content = $(if ($step.Kind -eq 'intro') { 'Skip the guide, open the app' } else { 'Skip the rest and open the app' })
            $exit.HorizontalAlignment = 'Center'; $exit.Margin = Th 0 22 0 0; $exit.FontSize = 12.5
            $exit.Add_Click({ Hide-Wizard })
            [void]$stack.Children.Add($exit)
        }
    }
    $WizardHost.Content = $stack
}

function Show-Wizard {
    $script:WizStep = 0; $script:WizBusy = $false; $script:WizWaiting = $false; $script:WizNeedsRestart = $false; $script:WizExitLag = $false
    Render-WizardStep
    $WizardLayer.Visibility = 'Visible'
    $WizardLayer.BeginAnimation([Windows.UIElement]::OpacityProperty, (New-Anim 0 1 300))
}

function Hide-Wizard {
    try { Set-Content -LiteralPath $wizardFlag -Value 'done' -ErrorAction SilentlyContinue } catch { }
    $fade = New-Anim 1 0 260
    $fade.Add_Completed({ $WizardLayer.Visibility = 'Collapsed' })
    $WizardLayer.BeginAnimation([Windows.UIElement]::OpacityProperty, $fade)
    if ($script:WizNeedsRestart) { $RestartText.Text = 'Restart your PC to finish applying your changes.'; $RestartBanner.Visibility = 'Visible' }
}

function Wizard-Next {
    $script:WizStep++
    if ($script:WizStep -ge $WizardSteps.Count) { Hide-Wizard; return }
    Render-WizardStep
}

# Runs after a step's engine job finishes (called from Complete-Work).
function Wizard-AfterAction {
    $script:WizBusy = $false
    if ($sync.After -and $sync.After['restart']) { $script:WizNeedsRestart = $true }
    Wizard-Next
}

function Wizard-Do {
    if ($script:WizBusy -and -not $script:WizWaiting) { return }
    $step = $WizardSteps[$script:WizStep]
    if ($step.Kind -eq 'intro') { Wizard-Next; return }
    if ($step.Kind -eq 'finish') { Hide-Wizard; return }
    # The doing-steps need the first PC check done; if not yet, show "checking..." and resume later.
    if (-not $script:DetectDone) { $script:WizWaiting = $true; $script:WizBusy = $true; Render-WizardStep; return }
    $script:WizWaiting = $false
    if ($step.Kind -eq 'apply') {
        $changes = @{}
        foreach ($t in $Tweaks) {
            if (($step.Cats -contains $t.Cat) -and $script:Rec[$t.Id] -and $null -ne $script:State[$t.Id] -and -not $script:State[$t.Id]) { $changes[$t.Id] = $true }
        }
        if ($changes.Count -eq 0) { Wizard-Next; return }
        $script:WizBusy = $true; Render-WizardStep
        Start-Work 'apply' $changes $true
    } elseif ($step.Kind -eq 'install') {
        $changes = @{}
        foreach ($it in Get-InstallItems) { if ($it.Rec -and -not $script:Install[$it.Id]) { $changes[$it.Id] = $true } }
        if ($script:WizExitLag -and (Get-WizExitLagItem)) { $changes['exitlag'] = $true; Write-UiLog 'ExitLag: opted in, it will be downloaded from exitlag.com and checked before it runs.' }
        if ($changes.Count -eq 0) { Wizard-Next; return }
        $script:WizBusy = $true; Render-WizardStep
        Start-Work 'install' $changes $false
    } elseif ($step.Kind -eq 'debloat') {
        $apps = @(); if ($script:IsPremium) { $apps = @($script:Apps | Where-Object { $_.Rec }) }   # app removal is Premium
        if (-not $apps) { Wizard-Next; return }
        $payload = ($apps | ForEach-Object {
                $tb = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($_.Target)"))
                $nb = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes("$($_.Name)"))
                "$($_.Kind) $tb $nb" }) -join "`n"
        $b64 = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($payload))
        $script:WizBusy = $true; Render-WizardStep
        Start-Work 'action' @{} $false ("uninstall-multi|$b64")
    }
}

$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(120)
$timer.Add_Tick({
    if ($sync.Log) {
        $msg = $null
        while ($sync.Log.TryDequeue([ref]$msg)) { Write-UiLog $msg; $script:LastJobMessage = $msg.Trim() }
    }
    if ($script:Job) {
        if ($sync.Total -gt 0) { $Progress.Value = [math]::Min(1.0, [double]($sync.Current / $sync.Total)) }
        $what = $sync.Phase
        if ($sync.Phase -eq 'Checking') { $what = 'Checking your PC' }
        if ($sync.Total -gt 0 -and $sync.Phase -ne 'Working') {
            $StatusText.Text = '{0}  {1} / {2}' -f $what, [math]::Min($sync.Current, $sync.Total), $sync.Total
            if (('Applying', 'Installing', 'Removing', 'Testing connection') -contains $sync.Phase -and $sync.CurrentName) { $StatusText.Text += "  -  $($sync.CurrentName)" }
        }
        else { $StatusText.Text = "$what..." }
        if ($script:ApplyLoadingActive) { Update-ApplyLoading }
        if ($sync.Done) { Complete-CardBuild; Complete-Work; if ($script:DetectAfterJob -and -not $script:Job) { $script:DetectAfterJob = $false; Start-Work 'detect' } }
    }
})

# --- Actions ---------------------------------------------------------------------------------------------
# Selects tweaks that match $Want; only on page $Cat when given, otherwise everywhere.
function Set-Preset([scriptblock]$Want, [string]$Cat = '') {
    Complete-CardBuild
    $count = 0
    foreach ($t in $Tweaks) {
        if ($t.Kind -eq 'startup' -or $null -eq $script:State[$t.Id]) { continue }
        if ($Cat -and $t.Cat -ne $Cat) { continue }
        if ((& $Want $t) -and -not [bool]$script:Ui[$t.Id].Check.IsChecked) { $script:Ui[$t.Id].Check.IsChecked = $true; $count++ }
        Update-Card $t.Id
    }
    Update-Pending
    if ($count) { Show-Toast "Selected $count tweak(s). Review the highlighted cards, then apply." 'info' }
    else { Show-Toast 'Nothing new to select here.' 'info' }
}

function Select-Recommended {
    Set-Preset { param($t) $script:Rec[$t.Id] }
    Write-UiLog 'Selected the recommended tweaks. Pages with changes have a red dot in the sidebar.'
}

function Reset-Section {
    Complete-CardBuild
    $count = 0
    foreach ($t in @($Tweaks | Where-Object { $_.Cat -eq $script:Page -and $null -ne $script:State[$_.Id] })) {
        if ([bool]$script:Ui[$t.Id].Check.IsChecked) { $script:Ui[$t.Id].Check.IsChecked = $false; $count++ }
        Update-Card $t.Id
    }
    Update-Pending
    $what = 'Windows'
    if ($script:Page -eq 'NVIDIA') { $what = 'driver' }
    if ($script:Page -eq 'Fortnite') { $what = 'Fortnite' }
    if ($count) { Show-Toast "$count switch(es) set back to the $what default. Apply to make it happen." 'info' }
}

function Invoke-Tool($Tool) {
    if ($script:Busy) { return }
    if ($Tool.Action) {
        $script:PendingTool = $Tool
        if ($Tool.Confirm) {
            Show-Dialog $Tool.Title $Tool.Confirm $Tool.Button 'Cancel' { Write-UiLog "$($script:PendingTool.Title)..."; Start-Work 'action' @{} $false $script:PendingTool.Action }
        } else {
            Write-UiLog "$($Tool.Title)..."
            Start-Work 'action' @{} $false $Tool.Action
        }
        return
    }
    switch ($Tool.Ui) {
        'goto-restore'    { $NavList.SelectedItem = $script:Nav['Restore'].Item }
        'goto-connection' { $NavList.SelectedItem = $script:Nav['Connection'].Item }
        'export'          { Export-Profile }
        'import'          { Import-Profile }
        'recheck'         { Write-UiLog 'Checking your PC...'; Start-Work 'detect' }
        'open-log'        { if (Test-Path $logFile) { Start-Process notepad.exe $logFile } else { Show-Dialog 'No log yet' 'Nothing has been logged yet.' } }
        'discord-signout' {
            Show-Dialog 'Disconnect Discord?' "You're connected as $DiscordName. RGF21 will close, and you'll need to connect Discord again to open it." 'Disconnect' 'Cancel' {
                Remove-Item -LiteralPath $discordSessionFile -Force -ErrorAction SilentlyContinue
                Write-UiLog 'Disconnected Discord'
                $window.Close()
            }
        }
    }
}

function Export-Profile {
    Complete-CardBuild
    $dlg = New-Object Microsoft.Win32.SaveFileDialog
    $dlg.Filter = 'RGF21 profile (*.json)|*.json'
    $dlg.FileName = 'rgf21-profile.json'
    $dlg.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
    if (-not $dlg.ShowDialog($window)) { return }
    $switches = [ordered]@{}
    foreach ($t in $Tweaks) { if ($null -ne $script:State[$t.Id]) { $switches[$t.Id] = [bool]$script:Ui[$t.Id].Check.IsChecked } }
    [ordered]@{ app = 'RGF21'; version = $AppVersion; created = (Get-Date).ToString('s'); switches = $switches } |
        ConvertTo-Json -Depth 4 | Out-File -FilePath $dlg.FileName -Encoding utf8
    Write-UiLog "Exported $($switches.Count) switches to $($dlg.FileName)"
    Show-Toast "Profile saved: $($switches.Count) switches."
}

function Import-Profile {
    Complete-CardBuild
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Filter = 'RGF21 profile (*.json)|*.json'
    $dlg.InitialDirectory = [Environment]::GetFolderPath('MyDocuments')
    if (-not $dlg.ShowDialog($window)) { return }
    try { $data = Get-Content -LiteralPath $dlg.FileName -Raw | ConvertFrom-Json } catch { Show-Dialog 'Couldn''t read that file' $_.Exception.Message; return }
    if (-not $data.switches) { Show-Dialog 'Not a profile' 'That file isn''t an RGF21 profile.'; return }
    $set = 0; $skipped = 0
    foreach ($p in $data.switches.PSObject.Properties) {
        if ($script:Ui.ContainsKey($p.Name) -and $null -ne $script:State[$p.Name]) {
            $script:Ui[$p.Name].Check.IsChecked = [bool]$p.Value
            Update-Card $p.Name
            $set++
        } else { $skipped++ }
    }
    Update-Pending
    $n = (Get-PendingChanges).Count
    Write-UiLog "Imported profile $($dlg.FileName): $set switches set, $n change(s) to apply."
    $msg = "$set switches loaded. $n of them differ from this PC right now; they're highlighted. Review them, then apply."
    if ($skipped) { $msg += "`n`n$skipped switch(es) in the file don't exist on this PC and were skipped." }
    Show-Dialog 'Profile loaded' $msg
}

function Invoke-Apply {
    Complete-CardBuild
    $changes = Get-PendingChanges
    $values = Get-PendingValues
    $total = $changes.Count + $values.Count
    if ($total -eq 0 -or $script:Busy) { return }
    $script:PendingApply = $changes
    $script:PendingValues = $values
    Show-ApplySheet $changes $values
}

# Changes worth a restore point. Turning a switch off puts the Windows default back, startup apps
# flip straight back, and Fortnite values have their own backup, so only switches being turned on
# that are beyond Safe, or touch services, drivers or the power plan, or need a restart, count.
function Get-RiskyChanges($Changes) {
    @($Tweaks | Where-Object {
        $Changes.ContainsKey($_.Id) -and $Changes[$_.Id] -and $_.Kind -ne 'startup' -and
        ($_.Level -ne 'Safe' -or $_.Svc -or ($_.Cat -in 'NVIDIA', 'AMD', 'CPU', 'Services', 'Power') -or $_.After -eq 'restart')
    })
}

$DiscardBtn.Add_Click({
    Complete-CardBuild
    foreach ($t in $Tweaks) { $script:Ui[$t.Id].Check.IsChecked = [bool]$script:State[$t.Id]; Update-Card $t.Id }
    $script:FnChosen = @{}
    if ($script:Page -eq 'Fortnite' -and -not $script:SearchActive) { Show-Page 'Fortnite' }
    Update-Pending
})
$ApplyBtn.Add_Click({ Invoke-Apply })
$RestartBtn.Add_Click({
    Show-Dialog 'Restart now?' 'Save anything you have open first.' 'Restart' 'Cancel' { Restart-Computer -Force }
})
$MinBtn.Add_Click({ $window.WindowState = 'Minimized' })
$MaxBtn.Add_Click({ if ($window.WindowState -eq 'Maximized') { $window.WindowState = 'Normal' } else { $window.WindowState = 'Maximized' } })
$CloseBtn.Add_Click({ $window.Close() })

$SearchBox.Add_TextChanged({
    $q = $SearchBox.Text.Trim()
    if ($q) { $SearchHint.Visibility = 'Collapsed' } else { $SearchHint.Visibility = 'Visible' }
    $script:SearchActive = [bool]$q
    if ($q) { Show-Search $q } else { Show-Page $script:Page }
})

# --- Sidebar ----------------------------------------------------------------------------------------------
# Every section is listed straight in the sidebar, grouped under its area - one click to any of
# them, nothing hidden behind a sub-menu. Hidden pages (NVIDIA/AMD) still get a detached entry so
# the counting code has somewhere to write.
foreach ($p in @($Pages | Where-Object { $_.Hidden })) {
    $script:Nav[$p.Id] = @{ Item = $null; Count = (New-Text '' 12 '#64646D'); Dot = (New-Object Windows.Shapes.Ellipse); Icon = (New-Glyph $p.Glyph 14 '#96969F'); Pro = (New-Object Windows.Controls.Border) }
}
foreach ($tab in $Tabs) {
    $grpPages = @(Get-TabPages $tab.Id)   # NOTE: not $pages - that name collides with $Pages (case-insensitive)
    if ($grpPages.Count -eq 0) { continue }
    if ($grpPages.Count -gt 1) {   # a light header groups the area; a one-page area (Overview) gets none
        $h = New-Object Windows.Controls.ListBoxItem
        $h.Style = $window.FindResource('NavHeader'); $h.IsEnabled = $false
        $h.Content = New-Text $tab.Title.ToUpper() 10.5 '#5A5A63' -Bold
        [void]$NavList.Items.Add($h)
    }
    foreach ($p in $grpPages) {
        $item = New-Object Windows.Controls.ListBoxItem
        $item.Style = $window.FindResource('NavItem'); $item.Tag = $p.Id
        $g = New-Columns 'Auto', 'Star', 'Auto', 'Auto', 'Auto'
        $icon = New-Glyph $p.Glyph 15 '#96969F'; $icon.Width = 20; $icon.Margin = Th 0 0 12 0
        [void]$g.Children.Add($icon)
        $name = New-Object Windows.Controls.TextBlock
        $name.Text = $p.Title; $name.FontSize = 13.5; $name.TextTrimming = 'CharacterEllipsis'
        [Windows.Controls.Grid]::SetColumn($name, 1); [void]$g.Children.Add($name)
        $pro = New-Object Windows.Controls.Border
        $pro.CornerRadius = [Windows.CornerRadius]::new(5); $pro.Padding = Th 5 0 5 1; $pro.Margin = Th 6 0 0 0
        $pro.Background = Brush '#2A1F05'; $pro.VerticalAlignment = 'Center'; $pro.Visibility = 'Collapsed'
        $pro.Child = New-Text 'PRO' 9 '#FBBF24' -Bold
        [Windows.Controls.Grid]::SetColumn($pro, 2); [void]$g.Children.Add($pro)
        $dot = New-Object Windows.Shapes.Ellipse
        $dot.Width = 7; $dot.Height = 7; $dot.Fill = Brush '#F23A4C'; $dot.Margin = Th 6 0 6 0; $dot.Visibility = 'Collapsed'; $dot.VerticalAlignment = 'Center'
        $dot.ToolTip = 'Changes waiting to be applied'
        [Windows.Controls.Grid]::SetColumn($dot, 3); [void]$g.Children.Add($dot)
        $count = New-Text '' 12 '#64646D'; $count.VerticalAlignment = 'Center'
        [Windows.Controls.Grid]::SetColumn($count, 4); [void]$g.Children.Add($count)
        $item.Content = $g; [void]$NavList.Items.Add($item)
        $script:Nav[$p.Id] = @{ Item = $item; Count = $count; Dot = $dot; Icon = $icon; Pro = $pro }
    }
}
Update-PremiumUi
# The plan badge (title bar) and plan card (sidebar) open the Premium page.
$TierBadge.Add_MouseLeftButtonUp({ Show-Unlock })
$PlanCard.Add_MouseLeftButtonUp({ Show-Unlock })
$PlanCard.Add_MouseEnter({ $PlanCard.BorderBrush = Brush '#6A222D' })
$PlanCard.Add_MouseLeave({ $PlanCard.BorderBrush = Brush '#3A161C' })
$NavList.Add_SelectionChanged({
    if ($script:NavSyncing) { return }
    $sel = $NavList.SelectedItem
    if (-not $sel -or -not $sel.Tag) { return }
    if ($SearchBox.Text) { $SearchBox.Text = '' }
    Show-Page $sel.Tag
})

# The tweak cards are not built here: that held the window back by over a second. They are
# built right after it appears, in small slices while the intro plays (Start-CardBuild).

Set-Translated $window

# --- Window events -----------------------------------------------------------------------------------------
$window.Add_SourceInitialized({
    try {
        $h = (New-Object Windows.Interop.WindowInteropHelper $window).Handle
        $on = 1
        [void][Cali.Dwm]::DwmSetWindowAttribute($h, 20, [ref]$on, 4)      # dark title bar / frame
        $round = 2
        [void][Cali.Dwm]::DwmSetWindowAttribute($h, 33, [ref]$round, 4)   # rounded corners on Windows 11
    } catch { }
    try {
        $src = [Windows.PresentationSource]::FromVisual($window)
        if ($src -and $src.CompositionTarget) { $script:LogoScale = [Math]::Max(1.0, $src.CompositionTarget.TransformToDevice.M11); Set-LogoImages }
    } catch { }
})
# A maximized window hangs slightly off-screen; pad it back in.
$window.Add_StateChanged({
    if ($window.WindowState -eq 'Maximized') {
        $Frame.Margin = Th 7 7 7 7
        $MaxBtn.Content = [string][char]0xE923; $MaxBtn.ToolTip = T 'Restore'
    } else {
        $Frame.Margin = Th 0 0 0 0
        $MaxBtn.Content = [string][char]0xE922; $MaxBtn.ToolTip = T 'Maximize'
    }
})
# Builds every tweak card in slices of about 30 ms at background priority, so the window paints
# and the intro animates while it runs, then calls $Then. Nothing may use the cards before
# $script:CardsReady is set: the intro stays up until then and the PC check starts after it.
function Start-CardBuild([scriptblock]$Then) {
    $script:CardQueue = New-Object System.Collections.Queue
    foreach ($t in $Tweaks) { $script:CardQueue.Enqueue($t) }
    $script:CardThen = $Then
    $ct = New-Object Windows.Threading.DispatcherTimer ([Windows.Threading.DispatcherPriority]::Background)
    $ct.Interval = [TimeSpan]::FromMilliseconds(1)
    $script:CardTimer = $ct
    $ct.Add_Tick({
        param($s)
        $sw = [Diagnostics.Stopwatch]::StartNew()
        while ($script:CardQueue.Count -and $sw.ElapsedMilliseconds -lt 30) { New-TweakCard ($script:CardQueue.Dequeue()) }
        if (-not $script:CardQueue.Count) { Complete-CardBuild }
    })
    $ct.Start()
}
# 4.4.3: builds the cards still waiting, right now. Everything that shows or reads the cards calls it
# first (a switch page, search, presets, apply, the end of the PC check), so the window can open
# before they are all built.
function Complete-CardBuild {
    if ($script:CardsReady -or -not $script:CardQueue) { return }
    while ($script:CardQueue.Count) { New-TweakCard ($script:CardQueue.Dequeue()) }
    if ($script:CardTimer) { $script:CardTimer.Stop() }
    $script:CardsReady = $true
    if ($script:CardThen) { $then = $script:CardThen; $script:CardThen = $null; & $then }
}
# 4.4.3: the first PC check starts when the window opens (it used to wait for every card). Premium
# users wait for the Premium pack (at most 4 s) so one check reads all their switches.
$script:InitialDetectPending = $true
$script:InitialDetectTimer = $null
function Start-InitialDetect {
    if (-not $script:InitialDetectPending) { return }
    $script:InitialDetectPending = $false
    if ($script:InitialDetectTimer) { $script:InitialDetectTimer.Stop() }
    Write-UiLog 'Checking your PC...'
    if ($script:Job) { $script:DetectAfterJob = $true } else { Start-Work 'detect' }
}
$window.Add_Loaded({
    $NavList.SelectedItem = $script:Nav['Overview'].Item
    $timer.Start()
    # Auto gaming-session watcher: pause/resume chosen apps when a known game starts/stops.
    $script:SessionTimer = New-Object Windows.Threading.DispatcherTimer
    $script:SessionTimer.Interval = [TimeSpan]::FromSeconds(4)
    $script:SessionTimer.Add_Tick({
        if (-not $script:SessionAuto) { return }
        if (-not $script:IsPremium -and -not $script:SessionActive) { return }   # auto session is Premium
        $running = Test-GameRunning
        if ($running -and -not $script:SessionActive -and (Get-Command Start-GameSession -ErrorAction SilentlyContinue)) {
            Start-GameSession; $script:SessionByWatcher = $true
            if ($script:Page -eq 'GameSession') { Show-Page 'GameSession' }
        } elseif (-not $running -and $script:SessionActive -and $script:SessionByWatcher) {
            Stop-GameSession
            if ($script:Page -eq 'GameSession') { Show-Page 'GameSession' }
        }
    })
    $script:SessionTimer.Start()
    # Premium role: check now and every $PremiumRecheckHours hours. The timer only STARTS the
    # background check (Start-PremiumCheck); no network call runs on the UI thread.
    Start-PremiumCheck
    $script:PremTimer = New-Object Windows.Threading.DispatcherTimer
    $script:PremTimer.Interval = [TimeSpan]::FromHours($PremiumRecheckHours)
    $script:PremTimer.Add_Tick({ Start-PremiumCheck })
    $script:PremTimer.Start()
    # Keeps the "12 days left" text in the title bar and sidebar current.
    $script:PlanTimer = New-Object Windows.Threading.DispatcherTimer
    $script:PlanTimer.Interval = [TimeSpan]::FromMinutes(1)
    $script:PlanTimer.Add_Tick({ Update-PremiumUi })
    $script:PlanTimer.Start()
    Start-Intro
    Write-UiLog "Connected to Discord as $DiscordName"
    Start-CardBuild $null
    if ($script:DiscordPremium -and -not $script:PackLoaded -and $script:InitialDetectPending) {
        $script:InitialDetectTimer = New-Object Windows.Threading.DispatcherTimer
        $script:InitialDetectTimer.Interval = [TimeSpan]::FromSeconds(4)
        $script:InitialDetectTimer.Add_Tick({ param($s) $s.Stop(); Start-InitialDetect })
        $script:InitialDetectTimer.Start()
    } else { Start-InitialDetect }
})
$window.Add_PreviewKeyDown({
    param($s, $e)
    if (-not $script:CardsReady) { if ($script:CardQueue) { Complete-CardBuild } else { return } }   # still starting up
    $ctrl = ([Windows.Input.Keyboard]::Modifiers -band [Windows.Input.ModifierKeys]::Control) -ne 0
    if ($SheetLayer.Visibility -eq 'Visible' -and $DialogLayer.Visibility -ne 'Visible') {
        if ($e.Key -eq 'Escape') { Hide-Sheet; $e.Handled = $true }
        return
    }
    if ($DialogLayer.Visibility -eq 'Visible') {
        if ($e.Key -eq 'Escape') { Hide-Dialog; $e.Handled = $true }
        elseif ($e.Key -eq 'Return') { $DialogOk.RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Button]::ClickEvent))); $e.Handled = $true }
        return
    }
    if ($ctrl -and $e.Key -eq 'S') { Invoke-Apply; $e.Handled = $true }
    elseif ($ctrl -and $e.Key -eq 'L') { Show-Unlock; $e.Handled = $true }
    elseif ($e.Key -eq 'Escape' -and $SearchBox.Text) { $SearchBox.Text = ''; $e.Handled = $true }
})
$window.Dispatcher.Add_UnhandledException({
    param($s, $e)
    Write-UiLog "Error: $($e.Exception.Message)"
    $ex = $e.Exception; $st = [string]$ex.StackTrace
    try { if ($ex.ErrorRecord -and $ex.ErrorRecord.ScriptStackTrace) { $st = [string]$ex.ErrorRecord.ScriptStackTrace + "`n" + $st } } catch { }
    Send-BugReport 'App' 'unhandled error' ('{0}: {1}' -f $ex.GetType().Name, $ex.Message) $st
    $e.Handled = $true
})
$window.Add_Closing({
    param($s, $e)
    if ($script:Busy -and -not $script:ForceClose) {
        $e.Cancel = $true
        $what = 'the current step'
        if ($sync.CurrentName) { $what = "`"$($sync.CurrentName)`"" }
        Show-Dialog 'Still working' "RGF21 is busy with $what. Closing now stops it partway; you can open the app again and re-apply." 'Close anyway' 'Keep waiting' {
            $script:ForceClose = $true
            $window.Close()
        }
    }
    if (-not $e.Cancel) {
        Set-MonitorWant 'stop'                       # really closing: the sensor process exits
        if ($script:SessionActive) { Stop-GameSession }  # never leave paused apps frozen
        if ($script:FpsCapturing) { Stop-FpsCapture }    # never leave the FPS capture tool running
    }
})

[void]$window.ShowDialog()
$timer.Stop()
