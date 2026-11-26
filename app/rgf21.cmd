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
$AppVersion = '4.4.3'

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
    'NVIDIA' = @('Low latency mode: On', 'Power management: prefer maximum performance', 'Preferred refresh rate: highest available', 'Vertical sync: force off', 'Maximum performance everywhere', 'Texture filtering: high performance', 'DLSS: newest model in every game', 'Shader cache: unlimited', 'OpenGL games: 1 frame queued', 'Threaded optimization: On', 'Vulkan and OpenGL present through DirectX', 'NVIDIA telemetry off', 'Ansel off', 'NVIDIA telemetry and update tasks off', 'NVIDIA Control Panel off the desktop menu', 'NVIDIA HD Audio off', 'NVIDIA Display Container off', 'NVIDIA App off (stays installed)', 'NVIDIA network service off', 'NVIDIA GameStream service off', 'NVIDIA tray icon off')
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

# The app logo (crimson C with a white bolt, transparent background), embedded so only the .cmd is needed:
#   $LogoB64    - 256 px PNG, decoded at the exact pixel size each Image shows it (New-LogoImage)
#   $LogoIcoB64 - multi-size .ico (16-256 px, each frame Lanczos-downscaled) for the window and taskbar icon
# The Windows background ($BgB64) is embedded the same way.
$LogoB64 = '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'
$LogoIcoB64 = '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'
$BgB64 = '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'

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
# Window and taskbar icon: a frame of the multi-size .ico, so Windows picks the 16/20/24/32/48/256 px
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
        $bgImg = New-ImageFromB64 $BgB64
        if ($bgImg) { $sr = $signIn.FindName('SignInRoot'); if ($sr) { $sb = New-Object Windows.Media.ImageBrush $bgImg; $sb.Stretch = 'UniformToFill'; $sb.AlignmentX = 'Right'; $sr.Background = $sb } }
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
    @{ Id = 'NVIDIA';         Type = 'nvidia';      Glyph = 0xE7F4; Title = 'Graphics card';             Tab = 'Performance';  Pill = 'GPU';             Premium = $true; Hidden = $true; Desc = 'A low-latency driver profile and a stripped-down driver: less input delay, no telemetry, nothing running that games don''t need.' }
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
try { $wbg = New-ImageFromB64 $BgB64; if ($wbg) { $wbr = New-Object Windows.Media.ImageBrush $wbg; $wbr.Stretch = 'UniformToFill'; $window.Background = $wbr } } catch { }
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
        $what = 'Low-latency driver profile, DLSS, shader cache and an NVIDIA debloat.'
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
