# RGF21 free pack: engine (served after Discord sign-in, memory only on the PC).
# --- Timer resolution service (source + install) ---
$timerCode = @'
using System;
using System.Runtime.InteropServices;
using System.ServiceProcess;

// Asks Windows for its finest timer step and holds it until the service stops.
public class CaliTimerResolution : ServiceBase {
    [DllImport("ntdll.dll")] static extern int NtSetTimerResolution(uint desired, bool set, out uint current);
    [DllImport("ntdll.dll")] static extern int NtQueryTimerResolution(out uint coarsest, out uint finest, out uint current);
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] static extern bool SetProcessInformation(IntPtr process, int infoClass, ref Throttling info, int size);
    [StructLayout(LayoutKind.Sequential)] struct Throttling { public uint Version, ControlMask, StateMask; }

    public CaliTimerResolution() { ServiceName = "CaliTimerResolution"; CanStop = true; CanShutdown = true; }

    // Returns the timer step it got, in 100 ns units.
    static uint Hold() {
        // Windows 11 may ignore timer requests from background processes: opt out of that
        // (ProcessPowerThrottling = 4, PROCESS_POWER_THROTTLING_IGNORE_TIMER_RESOLUTION = 4, state off).
        Throttling t = new Throttling();
        t.Version = 1; t.ControlMask = 4; t.StateMask = 0;
        SetProcessInformation(GetCurrentProcess(), 4, ref t, Marshal.SizeOf(typeof(Throttling)));
        uint coarsest, finest, current;
        NtQueryTimerResolution(out coarsest, out finest, out current);
        NtSetTimerResolution(finest, true, out current);
        return current;
    }

    protected override void OnStart(string[] args) { Hold(); }
    protected override void OnStop() { uint current; NtSetTimerResolution(0, false, out current); }
    protected override void OnShutdown() { OnStop(); }

    public static void Main() {
        if (Environment.UserInteractive) {   // started by hand: show what it does, then quit
            Console.WriteLine("Timer resolution while held: {0:0.000} ms", Hold() / 10000.0);
            return;
        }
        ServiceBase.Run(new CaliTimerResolution());
    }
}
'@

function Get-TimerLine {
    $r = Get-TimerNow
    if ($r[2]) { 'Windows timer right now: {0:0.000} ms   (finest this PC allows: {1:0.000} ms; Windows default: {2:0.000} ms)' -f $r[2], $r[1], $r[0] }
}

function Install-TimerService {
    Stop-TimerService
    $dir = Split-Path $timerExe
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
    # Built with the C# compiler that comes with Windows, into Program Files, which only admins can change.
    Add-Type -TypeDefinition $timerCode -OutputAssembly $timerExe -OutputType ConsoleApplication -ReferencedAssemblies 'System.ServiceProcess'
    if (-not (Test-Path -LiteralPath $timerExe)) { throw 'Windows couldn''t build the timer service.' }
    if (-not (Get-Service -Name $timerSvc -ErrorAction SilentlyContinue)) {
        New-Service -Name $timerSvc -BinaryPathName "`"$timerExe`"" -DisplayName 'RGF21 Timer Resolution' -StartupType Automatic `
            -Description 'Holds the Windows timer at its finest step (0.5 ms on most PCs) for steadier frame pacing in games. Installed by RGF21.' | Out-Null
    } else {
        Set-ServiceStart $timerSvc 'auto'
    }
    $ErrorActionPreference = 'Continue'
    sc.exe failure $timerSvc reset= 86400 actions= restart/5000/restart/5000/restart/5000 | Out-Null   # starts again if it ever stops
    $ErrorActionPreference = 'Stop'
    Set-RegValue $timerKey 'GlobalTimerResolutionRequests' 1 'DWord'
    Start-Service -Name $timerSvc
    if ((Get-Service -Name $timerSvc).Status -ne 'Running') { throw 'The timer service was installed but didn''t start.' }
    Write-Log ('     Timer service running. {0}' -f (Get-TimerLine))
}

# --- The free tweaks (44): part of the bundled packs (5.0.0, no server) ---
# --- Sticky / Filter / Toggle Keys shortcuts (free, 4.4.0) ----------------------------------
# Pressing Shift 5 times, holding right Shift for 8 seconds or holding Num Lock for 5 seconds
# turns on Sticky Keys / Filter Keys / Toggle Keys. Filter Keys makes Windows ignore short or
# repeated key presses, which feels exactly like "my keyboard stops after some keys" mid-game.
# This only clears the SHORTCUT bit (Flags 0x4, HOTKEYACTIVE) and only when that feature is
# NOT on (Flags 0x1): someone who uses a feature keeps it, untouched. On a default PC the values
# become StickyKeys 506, Keyboard Response 122, ToggleKeys 58; customised values only lose 0x4.
# Applied live (SystemParametersInfo) and in HKCU, so no sign-out is needed. Off restores the
# saved original (or sets the shortcut bit back), never turning a feature itself on or off.
$accShortcutKeys = @(
    @{ N = 'StickyKeys';        Label = 'Sticky Keys';  Spi = 0; Default = 510; Target = 506 },
    @{ N = 'Keyboard Response'; Label = 'Filter Keys';  Spi = 1; Default = 126; Target = 122 },
    @{ N = 'ToggleKeys';        Label = 'Toggle Keys';  Spi = 2; Default = 62;  Target = 58 }
)
$accKeysCs = 'using System; using System.Runtime.InteropServices;
public static class RgfAccKeys {
    [StructLayout(LayoutKind.Sequential)] public struct SK { public uint cb; public uint flags; }
    [StructLayout(LayoutKind.Sequential)] public struct FK { public uint cb; public uint flags; public uint wait; public uint delay; public uint repeat; public uint bounce; }
    [DllImport("user32.dll", SetLastError = true)] static extern bool SystemParametersInfo(uint a, uint b, ref SK p, uint w);
    [DllImport("user32.dll", SetLastError = true)] static extern bool SystemParametersInfo(uint a, uint b, ref FK p, uint w);
    static uint GetCode(int which) { return which == 0 ? 0x3Au : (which == 1 ? 0x32u : 0x34u); }
    public static long Get(int which) {
        if (which == 1) { FK f = new FK(); f.cb = (uint)Marshal.SizeOf(typeof(FK)); if (!SystemParametersInfo(0x32u, f.cb, ref f, 0)) return -1; return f.flags; }
        SK s = new SK(); s.cb = (uint)Marshal.SizeOf(typeof(SK)); if (!SystemParametersInfo(GetCode(which), s.cb, ref s, 0)) return -1; return s.flags;
    }
    public static bool Set(int which, uint flags) {
        if (which == 1) { FK f = new FK(); f.cb = (uint)Marshal.SizeOf(typeof(FK)); if (!SystemParametersInfo(0x32u, f.cb, ref f, 0)) return false; f.flags = flags; return SystemParametersInfo(0x33u, f.cb, ref f, 2); }
        SK s = new SK(); s.cb = (uint)Marshal.SizeOf(typeof(SK)); if (!SystemParametersInfo(GetCode(which), s.cb, ref s, 0)) return false; s.flags = flags; return SystemParametersInfo(GetCode(which) + 1u, s.cb, ref s, 2);
    }
}'
function Initialize-AccKeysNative { if (-not ('RgfAccKeys' -as [type])) { if (Get-Command Add-RgfType -ErrorAction SilentlyContinue) { Add-RgfType $accKeysCs 'RgfAccKeys' } else { Add-Type -TypeDefinition $accKeysCs } } }
function Get-AccKeyFlags($Key) {
    $v = Get-RegValue "HKCU:\Control Panel\Accessibility\$($Key.N)" 'Flags'
    if ($null -eq $v -or "$v" -notmatch '^\d+$') { return [int]$Key.Default }
    [int]"$v"
}
# On = every shortcut whose feature is not in use is off.
function Test-AccShortcutsOff {
    foreach ($k in $accShortcutKeys) { $f = Get-AccKeyFlags $k; if ((($f -band 1) -eq 0) -and ($f -band 4)) { return $false } }
    $true
}
# The live session copy: only the shortcut bit changes, never the feature's own on/off bit.
function Set-AccKeyLive($Key, [bool]$Shortcut) {
    try {
        Initialize-AccKeysNative
        $live = [RgfAccKeys]::Get([int]$Key.Spi)
        if ($live -lt 0) { return }
        $new = $(if ($Shortcut) { $live -bor 4 } else { $live -band (-bnot 4) })
        if ($new -ne $live -and -not [RgfAccKeys]::Set([int]$Key.Spi, [uint32]$new)) { Write-Log "     $($Key.Label): live update failed; it applies after you sign out." }
    } catch { Write-Log "     $($Key.Label): live update skipped ($($_.Exception.Message)); it applies after you sign out." }
}
function Disable-AccShortcuts {
    foreach ($k in $accShortcutKeys) {
        $p = "HKCU:\Control Panel\Accessibility\$($k.N)"
        $f = Get-AccKeyFlags $k
        if ($f -band 1) { Write-Log "     $($k.Label) is turned on, so it was left exactly as it is."; continue }
        if (-not ($f -band 4)) { continue }
        $new = $(if ($f -eq [int]$k.Default) { [int]$k.Target } else { $f -band (-bnot 4) })
        Backup-RegOriginal $p 'Flags'
        Set-RegValue $p 'Flags' ([string]$new) 'String'
        Write-Log "     $($k.Label) shortcut off (Flags $f -> $new)"
        Set-AccKeyLive $k $false
    }
}
function Enable-AccShortcuts {
    foreach ($k in $accShortcutKeys) {
        $p = "HKCU:\Control Panel\Accessibility\$($k.N)"
        $f = Get-AccKeyFlags $k
        if ($f -band 4) { continue }
        # A feature that is on now keeps its on bit: only the shortcut bit goes back.
        if (($f -band 1) -or -not (Restore-RegOriginal $p 'Flags' 'String')) { Set-RegValue $p 'Flags' ([string]($f -bor 4)) 'String' }
        Write-Log "     $($k.Label) shortcut back on"
        Set-AccKeyLive $k $true
    }
}

# --- Audio (4.4.1) -----------------------------------------------------------------------------
# Per-device sound settings go through the same Windows audio APIs the Sound control panel uses
# (MMDevice API to find the default devices, the audio policy interface to read and write their
# properties), never raw writes to the protected MMDevices registry keys. Every change remembers the
# previous value in %LOCALAPPDATA%\cali tweaks\audio-previous.json so Off puts exactly that back.
$audioCs = @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

public static class RgfAudio {
    [StructLayout(LayoutKind.Sequential)] public struct PropertyKey { public Guid fmtid; public int pid; public PropertyKey(Guid g, int p) { fmtid = g; pid = p; } }
    [StructLayout(LayoutKind.Explicit, Size = 24)] public struct PropVariant {
        [FieldOffset(0)] public ushort vt;
        [FieldOffset(8)] public uint uintVal;
        [FieldOffset(8)] public IntPtr ptr;
    }
    [DllImport("ole32.dll")] static extern int PropVariantClear(ref PropVariant pv);

    [ComImport, Guid("A95664D2-9614-4F35-A746-DE8DB63617E6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDeviceEnumerator {
        [PreserveSig] int EnumAudioEndpoints(int dataFlow, int stateMask, out IMMDeviceCollection devices);
        [PreserveSig] int GetDefaultAudioEndpoint(int dataFlow, int role, out IMMDevice endpoint);
        [PreserveSig] int GetDevice([MarshalAs(UnmanagedType.LPWStr)] string id, out IMMDevice device);
    }
    [ComImport, Guid("0BD7A1BE-7A1A-44DB-8397-CC5392387B5E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDeviceCollection {
        [PreserveSig] int GetCount(out int count);
        [PreserveSig] int Item(int index, out IMMDevice device);
    }
    [ComImport, Guid("D666063F-1587-4E43-81F1-B948E807363F"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IMMDevice {
        [PreserveSig] int Activate(ref Guid iid, int clsCtx, IntPtr activationParams, [MarshalAs(UnmanagedType.IUnknown)] out object iface);
        [PreserveSig] int OpenPropertyStore(int stgmAccess, out IPropertyStore props);
        [PreserveSig] int GetId([MarshalAs(UnmanagedType.LPWStr)] out string id);
        [PreserveSig] int GetState(out int state);
    }
    [ComImport, Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IPropertyStore {
        [PreserveSig] int GetCount(out int count);
        [PreserveSig] int GetAt(int index, out PropertyKey key);
        [PreserveSig] int GetValue(ref PropertyKey key, out PropVariant value);
    }
    // The Sound control panel's own policy interface (Windows 7 and later).
    [ComImport, Guid("f8679f50-850a-41cf-9c72-430f290290c8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    interface IPolicyConfig {
        [PreserveSig] int GetMixFormat([MarshalAs(UnmanagedType.LPWStr)] string id, out IntPtr format);
        [PreserveSig] int GetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string id, int useDefault, out IntPtr format);
        [PreserveSig] int ResetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string id);
        [PreserveSig] int SetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string id, IntPtr endpointFormat, IntPtr mixFormat);
        [PreserveSig] int GetProcessingPeriod([MarshalAs(UnmanagedType.LPWStr)] string id, int useDefault, out long defaultPeriod, out long minPeriod);
        [PreserveSig] int SetProcessingPeriod([MarshalAs(UnmanagedType.LPWStr)] string id, ref long period);
        [PreserveSig] int GetShareMode([MarshalAs(UnmanagedType.LPWStr)] string id, IntPtr mode);
        [PreserveSig] int SetShareMode([MarshalAs(UnmanagedType.LPWStr)] string id, IntPtr mode);
        [PreserveSig] int GetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string id, int fxStore, ref PropertyKey key, out PropVariant value);
        [PreserveSig] int SetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string id, int fxStore, ref PropertyKey key, ref PropVariant value);
        [PreserveSig] int SetDefaultEndpoint([MarshalAs(UnmanagedType.LPWStr)] string id, int role);
        [PreserveSig] int SetEndpointVisibility([MarshalAs(UnmanagedType.LPWStr)] string id, int visible);
    }
    [ComImport, Guid("BCDE0395-E52F-467C-8E3D-C4579291692E")] class MMDeviceEnumeratorCom { }
    [ComImport, Guid("870af99c-171d-4f9e-af0d-e63df40c2bc9")] class PolicyConfigCom { }

    static readonly PropertyKey SysFxKey = new PropertyKey(new Guid("1da5d803-d492-4edd-8c23-e0c0ffee7f0e"), 5);   // PKEY_AudioEndpoint_Disable_SysFx
    static readonly PropertyKey SpatialKey = new PropertyKey(new Guid("f8d2c69d-0989-4cc6-b197-a9e152f3b5d3"), 3);  // spatial sound format (GUID string)
    static readonly PropertyKey NameKey = new PropertyKey(new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"), 14);    // PKEY_Device_FriendlyName

    static IMMDeviceEnumerator Enumerator() { return (IMMDeviceEnumerator)new MMDeviceEnumeratorCom(); }
    static IPolicyConfig Policy() { return (IPolicyConfig)new PolicyConfigCom(); }
    static void Check(int hr, string what) { if (hr < 0) throw new InvalidOperationException(what + " failed (0x" + hr.ToString("X8") + ")"); }

    /// flow 0 = playback, 1 = recording; role 0 = console, 1 = multimedia, 2 = communications. Null when there is none.
    public static string DefaultId(int flow, int role) {
        IMMDevice d;
        if (Enumerator().GetDefaultAudioEndpoint(flow, role, out d) < 0 || d == null) return null;
        string id; return d.GetId(out id) < 0 ? null : id;
    }
    /// The default playback devices (normal + communications), without duplicates.
    public static string[] DefaultRenderIds() {
        var list = new List<string>();
        foreach (int role in new[] { 0, 2 }) { string id = DefaultId(0, role); if (id != null && !list.Contains(id)) list.Add(id); }
        return list.ToArray();
    }
    /// Active endpoints: flow 0 = playback, 1 = recording.
    public static string[] ActiveIds(int flow) {
        var list = new List<string>();
        IMMDeviceCollection c;
        Check(Enumerator().EnumAudioEndpoints(flow, 1, out c), "EnumAudioEndpoints");
        int n; c.GetCount(out n);
        for (int i = 0; i < n; i++) { IMMDevice d; if (c.Item(i, out d) >= 0 && d != null) { string id; if (d.GetId(out id) >= 0) list.Add(id); } }
        return list.ToArray();
    }
    public static string FriendlyName(string id) {
        IMMDevice d; if (Enumerator().GetDevice(id, out d) < 0 || d == null) return null;
        IPropertyStore ps; if (d.OpenPropertyStore(0, out ps) < 0 || ps == null) return null;
        PropertyKey k = NameKey; PropVariant v;
        if (ps.GetValue(ref k, out v) < 0) return null;
        try { return v.vt == 31 ? Marshal.PtrToStringUni(v.ptr) : null; } finally { PropVariantClear(ref v); }
    }
    /// Current shared-mode format: { sample rate, bits, channels } or null. Read only.
    public static int[] Format(string id) {
        IntPtr p;
        if (Policy().GetDeviceFormat(id, 0, out p) < 0 || p == IntPtr.Zero) return null;
        try { return new[] { Marshal.ReadInt32(p, 4), (int)(ushort)Marshal.ReadInt16(p, 14), (int)(ushort)Marshal.ReadInt16(p, 2) }; }
        finally { Marshal.FreeCoTaskMem(p); }
    }
    /// -1 = not set, else the value of "Disable all enhancements" (1 = enhancements off).
    public static long GetFxDisabled(string id) {
        PropertyKey k = SysFxKey; PropVariant v;
        if (Policy().GetPropertyValue(id, 1, ref k, out v) < 0) return -1;
        try { return v.vt == 19 || v.vt == 3 ? (long)v.uintVal : -1; } finally { PropVariantClear(ref v); }
    }
    public static void SetFxDisabled(string id, uint value) {
        PropertyKey k = SysFxKey; PropVariant v = new PropVariant(); v.vt = 19; v.uintVal = value;
        Check(Policy().SetPropertyValue(id, 1, ref k, ref v), "Setting audio enhancements");
    }
    /// The spatial sound format GUID, or "" when spatial sound is off / not set.
    public static string GetSpatial(string id) {
        PropertyKey k = SpatialKey; PropVariant v;
        if (Policy().GetPropertyValue(id, 0, ref k, out v) < 0) return "";
        try { return v.vt == 31 ? (Marshal.PtrToStringUni(v.ptr) ?? "") : ""; } finally { PropVariantClear(ref v); }
    }
    public static void SetSpatial(string id, string format) {
        PropertyKey k = SpatialKey; PropVariant v = new PropVariant(); v.vt = 31; v.ptr = Marshal.StringToCoTaskMemUni(format ?? "");
        try { Check(Policy().SetPropertyValue(id, 0, ref k, ref v), "Setting spatial sound"); }
        finally { Marshal.FreeCoTaskMem(v.ptr); }
    }
    /// Enable / disable an endpoint exactly like Disable / Enable in the Sound control panel.
    public static void SetVisible(string id, bool visible) { Check(Policy().SetEndpointVisibility(id, visible ? 1 : 0), visible ? "Enabling the device" : "Disabling the device"); }
}
'@
function Initialize-AudioNative { if (-not ('RgfAudio' -as [type])) { if (Get-Command Add-RgfType -ErrorAction SilentlyContinue) { Add-RgfType $audioCs 'RgfAudio' } else { Add-Type -TypeDefinition $audioCs } } }

# Read-only firmware and display checks for the WPBT and Auto HDR switches (no admin needed, nothing is changed).
$rgfFirmwareCs = @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class RgfFirmware {
    [DllImport("kernel32.dll")] static extern uint EnumSystemFirmwareTables(uint provider, byte[] buffer, uint size);
    [DllImport("user32.dll")] static extern int GetDisplayConfigBufferSizes(uint flags, out uint paths, out uint modes);
    [DllImport("user32.dll")] static extern int QueryDisplayConfig(uint flags, ref uint paths, byte[] pathArray, ref uint modes, byte[] modeArray, IntPtr topology);
    [DllImport("user32.dll")] static extern int DisplayConfigGetDeviceInfo(byte[] packet);

    // True when the firmware has an ACPI table with this 4-letter signature (e.g. "WPBT").
    public static bool HasAcpiTable(string sig) {
        const uint acpi = 0x41435049;   // 'ACPI'
        uint need = EnumSystemFirmwareTables(acpi, null, 0);
        if (need == 0 || need > 65536) return false;
        byte[] buf = new byte[need];
        uint got = EnumSystemFirmwareTables(acpi, buf, need);
        if (got == 0 || got > need) return false;
        for (int i = 0; i + 4 <= got; i += 4) { if (Encoding.ASCII.GetString(buf, i, 4) == sig) return true; }
        return false;
    }

    // 1 = an active display can show HDR, 2 = HDR is on for one of them. SDR screens with only
    // automatic color management (wide color enforced) don't count.
    public static int HdrState() {
        const uint activeOnly = 2;   // QDC_ONLY_ACTIVE_PATHS
        uint np, nm;
        if (GetDisplayConfigBufferSizes(activeOnly, out np, out nm) != 0 || np == 0 || np > 64 || nm > 128) return 0;
        byte[] paths = new byte[np * 72];   // DISPLAYCONFIG_PATH_INFO
        byte[] modes = new byte[nm * 64];   // DISPLAYCONFIG_MODE_INFO
        if (QueryDisplayConfig(activeOnly, ref np, paths, ref nm, modes, IntPtr.Zero) != 0) return 0;
        int r = 0;
        for (int i = 0; i < np; i++) {
            byte[] p = new byte[32];   // DISPLAYCONFIG_GET_ADVANCED_COLOR_INFO
            BitConverter.GetBytes((uint)9).CopyTo(p, 0);    // DISPLAYCONFIG_DEVICE_INFO_GET_ADVANCED_COLOR_INFO
            BitConverter.GetBytes((uint)32).CopyTo(p, 4);
            Array.Copy(paths, i * 72 + 20, p, 8, 12);       // targetInfo.adapterId + targetInfo.id
            if (DisplayConfigGetDeviceInfo(p) != 0) continue;
            uint v = BitConverter.ToUInt32(p, 20);
            if ((v & 4) != 0) continue;                    // wideColorEnforced (SDR + color management)
            if ((v & 1) != 0) r |= 1;                      // advancedColorSupported
            if ((v & 2) != 0) r |= 2;                      // advancedColorEnabled
        }
        return r;
    }
}
'@
function Initialize-FirmwareNative { if (-not ('RgfFirmware' -as [type])) { if (Get-Command Add-RgfType -ErrorAction SilentlyContinue) { Add-RgfType $rgfFirmwareCs 'RgfFirmware' } else { Add-Type -TypeDefinition $rgfFirmwareCs } } }
# WPBT: the firmware table PC makers use to run their installer at every boot.
function Test-FirmwareWpbt { try { Initialize-FirmwareNative; [RgfFirmware]::HasAcpiTable('WPBT') } catch { $false } }
function Get-HdrDisplayState { try { Initialize-FirmwareNative; [int][RgfFirmware]::HdrState() } catch { 0 } }
function Test-HdrDisplay { ((Get-HdrDisplayState) -band 1) -ne 0 }
function Test-HdrOn { ((Get-HdrDisplayState) -band 2) -ne 0 }
# Dual-chiplet Ryzen X3D (more than 8 cores, only one chiplet has the V-Cache): AMD's V-Cache driver uses Game Bar
# to spot games and park the other chiplet, so background-recording policy tweaks are not recommended there.
function Test-FreeDualCcdX3D {
    if ($null -eq $script:freeDualCcdX3D) {
        $cpu = @(Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue) | Select-Object -First 1
        $script:freeDualCcdX3D = [bool]($cpu -and [string]$cpu.Name -match 'X3D' -and [int]$cpu.NumberOfCores -gt 8)
    }
    $script:freeDualCcdX3D
}
$audioPrevFile = Join-Path $env:LOCALAPPDATA 'cali tweaks\audio-previous.json'
function Read-AudioPrevious {
    $h = @{}
    try { $j = Get-Content -LiteralPath $audioPrevFile -Raw -ErrorAction Stop | ConvertFrom-Json; foreach ($p in $j.PSObject.Properties) { $m = @{}; foreach ($q in $p.Value.PSObject.Properties) { $m[$q.Name] = $q.Value }; $h[$p.Name] = $m } } catch { }
    $h
}
function Save-AudioPrevious($Data) {
    $dir = Split-Path $audioPrevFile -Parent
    if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    [IO.File]::WriteAllText($audioPrevFile, ($Data | ConvertTo-Json -Depth 5 -Compress), [Text.Encoding]::ASCII)
}
function Get-AudioDefaultRender { try { Initialize-AudioNative; @([RgfAudio]::DefaultRenderIds()) } catch { @() } }
function Test-AudioAvailable { @(Get-AudioDefaultRender).Count -gt 0 }
# Enhancements: on = "Disable all enhancements" set on every default playback device.
function Test-AudioFxOff { $ids = @(Get-AudioDefaultRender); if (-not $ids) { return $false }; foreach ($id in $ids) { if ([RgfAudio]::GetFxDisabled($id) -ne 1) { return $false } }; $true }
function Disable-AudioFx {
    Initialize-AudioNative
    $prev = Read-AudioPrevious; if (-not $prev.fx) { $prev.fx = @{} }
    foreach ($id in @([RgfAudio]::DefaultRenderIds())) {
        $now = [RgfAudio]::GetFxDisabled($id)
        if ($now -eq 1) { continue }
        if (-not $prev.fx.ContainsKey($id)) { $prev.fx[$id] = $now }
        Save-AudioPrevious $prev
        [RgfAudio]::SetFxDisabled($id, 1)
        if ([RgfAudio]::GetFxDisabled($id) -ne 1) { throw "Windows did not turn audio enhancements off for $([RgfAudio]::FriendlyName($id))" }
        Write-Log "     Audio enhancements off: $([RgfAudio]::FriendlyName($id))"
    }
}
function Enable-AudioFx {
    Initialize-AudioNative
    $prev = Read-AudioPrevious
    $ids = @(@($prev.fx.Keys) + @([RgfAudio]::DefaultRenderIds()) | Select-Object -Unique)
    foreach ($id in $ids) {
        $was = if ($prev.fx -and $prev.fx.ContainsKey($id)) { [long]$prev.fx[$id] } else { 0 }
        try { [RgfAudio]::SetFxDisabled($id, $(if ($was -eq 1) { 1 } else { 0 })) } catch { Write-Log "     Audio enhancements: $($_.Exception.Message)" }
    }
    if ($prev.fx) { $prev.Remove('fx'); Save-AudioPrevious $prev }
}
# Spatial sound: on = no spatial format on the default playback devices.
function Test-AudioSpatialOff { $ids = @(Get-AudioDefaultRender); if (-not $ids) { return $false }; foreach ($id in $ids) { if ([RgfAudio]::GetSpatial($id) -match '[1-9a-fA-F]') { return $false } }; $true }
function Disable-AudioSpatial {
    Initialize-AudioNative
    $prev = Read-AudioPrevious; if (-not $prev.spatial) { $prev.spatial = @{} }
    foreach ($id in @([RgfAudio]::DefaultRenderIds())) {
        $now = [RgfAudio]::GetSpatial($id)
        if ($now -notmatch '[1-9a-fA-F]') { continue }
        if (-not $prev.spatial.ContainsKey($id)) { $prev.spatial[$id] = $now }
        Save-AudioPrevious $prev
        [RgfAudio]::SetSpatial($id, '')
        if ([RgfAudio]::GetSpatial($id) -match '[1-9a-fA-F]') { throw "Windows did not turn spatial sound off for $([RgfAudio]::FriendlyName($id))" }
        Write-Log "     Spatial sound off: $([RgfAudio]::FriendlyName($id))"
    }
}
function Enable-AudioSpatial {
    Initialize-AudioNative
    $prev = Read-AudioPrevious
    if ($prev.spatial) {
        foreach ($id in @($prev.spatial.Keys)) { try { [RgfAudio]::SetSpatial($id, [string]$prev.spatial[$id]) } catch { Write-Log "     Spatial sound: $($_.Exception.Message)" } }
        $prev.Remove('spatial'); Save-AudioPrevious $prev
    }
}
# USB headsets / DACs: same "Allow the computer to turn off this device" switch as the keyboard and mouse.
function Get-UsbAudioPowerKeys {
    $ids = @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.Class -eq 'MEDIA' -and $_.InstanceId -like 'USB\*' } |
        ForEach-Object { [regex]::Match($_.InstanceId, 'VID_[0-9A-F]{4}&PID_[0-9A-F]{4}').Value } | Where-Object { $_ } | Sort-Object -Unique)
    foreach ($id in $ids) {
        foreach ($d in @(Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue | Where-Object { $_.InstanceId -like "USB\$id*" })) {
            $params = "HKLM:\SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters"
            if ((Test-Path $params) -and ((Get-Item $params).GetValueNames() -contains 'EnhancedPowerManagementEnabled')) { $params }
        }
    }
}
# For the Audio page (UI thread): the default output, its format and whether it is Bluetooth. Read only.
function Get-AudioOutputInfo {
    try {
        Initialize-AudioNative
        $id = [RgfAudio]::DefaultId(0, 0)
        if (-not $id) { return $null }
        $name = [string][RgfAudio]::FriendlyName($id)
        $fmt = $null; try { $fmt = [RgfAudio]::Format($id) } catch { }
        $bt = $name -match 'Bluetooth|Hands-?Free|Headset \(|AirPods|Buds'
        $guid = ($id -split '\.')[-1]
        $props = "HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\MMDevices\Audio\Render\$guid\Properties"
        try { $k = Get-Item -LiteralPath $props -ErrorAction Stop; foreach ($n in $k.GetValueNames()) { $v = $k.GetValue($n); if ($v -is [string] -and $v -match 'BTHENUM|BTHHFENUM|BTHLEDEVICE') { $bt = $true; break } } } catch { }
        @{ Id = $id; Name = $name; Bluetooth = [bool]$bt; HandsFree = ($name -match 'Hands-?Free'); Rate = $(if ($fmt) { $fmt[0] } else { 0 }); Bits = $(if ($fmt) { $fmt[1] } else { 0 }) }
    } catch { $null }
}

function Get-FreeTweaks {
@(
# Privacy
@{ Id = 'telemetry'; Cat = 'Privacy'; Name = 'Telemetry to minimum'; Level = 'Safe'; Rec = $true
   Desc = 'Diagnostic data down to the minimum Windows allows. No feedback prompts, no Customer Experience Improvement Program, no app inventory.'
   Reg = @((RegEntry "$pol\DataCollection" 'AllowTelemetry' 0 $null), (RegEntry "$pol\DataCollection" 'DoNotShowFeedbackNotifications' 1 $null),
           (RegEntry "$pol\AppCompat" 'AITEnable' 0 $null), (RegEntry "$pol\AppCompat" 'DisableInventory' 1 $null),
           (RegEntry 'HKLM:\SOFTWARE\Policies\Microsoft\SQMClient\Windows' 'CEIPEnable' 0 $null),
           (RegEntry 'HKCU:\Software\Microsoft\Siuf\Rules' 'NumberOfSIUFInPeriod' 0 $null)) }
@{ Id = 'telemetry-svc'; Cat = 'Privacy'; Name = 'Telemetry services off'; Level = 'Safe'; Rec = $true
   Desc = 'Connected User Experiences and Telemetry, and the WAP push service that feeds it.'
   Svc = @((SvcEntry 'DiagTrack' 'auto'), (SvcEntry 'dmwappushservice' 'demand')) }
@{ Id = 'telemetry-tasks'; Cat = 'Privacy'; Name = 'Data collection tasks off'; Level = 'Safe'; Rec = $true
   Desc = 'Background tasks that collect compatibility, disk and device data, send error reports and update offline maps.'
   Tasks = @(@('\Microsoft\Windows\Application Experience\', 'Microsoft Compatibility Appraiser'),
             @('\Microsoft\Windows\Application Experience\', 'ProgramDataUpdater'),
             @('\Microsoft\Windows\Application Experience\', 'MareBackup'),
             @('\Microsoft\Windows\Application Experience\', 'StartupAppTask'),
             @('\Microsoft\Windows\Customer Experience Improvement Program\', 'Consolidator'),
             @('\Microsoft\Windows\Customer Experience Improvement Program\', 'UsbCeip'),
             @('\Microsoft\Windows\Autochk\', 'Proxy'),
             @('\Microsoft\Windows\DiskDiagnostic\', 'Microsoft-Windows-DiskDiagnosticDataCollector'),
             @('\Microsoft\Windows\Device Information\', 'Device'),
             @('\Microsoft\Windows\Device Information\', 'Device User'),
             @('\Microsoft\Windows\Windows Error Reporting\', 'QueueReporting'),
             @('\Microsoft\Windows\Feedback\Siuf\', 'DmClient'),
             @('\Microsoft\Windows\Feedback\Siuf\', 'DmClientOnScenarioDownload'),
             @('\Microsoft\Windows\Maps\', 'MapsUpdateTask'),
             @('\Microsoft\Windows\Maps\', 'MapsToastTask')) }
@{ Id = 'ad-id'; Cat = 'Privacy'; Name = 'Advertising ID off'; Level = 'Safe'; Rec = $true
   Desc = 'Apps can no longer use an ID to show you personalised ads.'
   Reg = @((RegEntry "$pol\AdvertisingInfo" 'DisabledByGroupPolicy' 1 $null),
           (RegEntry 'HKCU:\Software\Microsoft\Windows\CurrentVersion\AdvertisingInfo' 'Enabled' 0 1)) }
@{ Id = 'activity'; Cat = 'Privacy'; Name = 'Activity history off'; Level = 'Safe'; Rec = $true
   Desc = 'Windows stops recording which apps and files you use.'
   Reg = @((RegEntry "$pol\System" 'PublishUserActivities' 0 $null), (RegEntry "$pol\System" 'UploadUserActivities' 0 $null)) }
@{ Id = 'tailored'; Cat = 'Privacy'; Name = 'Tailored experiences off'; Level = 'Safe'; Rec = $true
   Desc = 'Microsoft stops using your diagnostic data for tips and offers.'
   Reg = @((RegEntry 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Privacy' 'TailoredExperiencesWithDiagnosticDataEnabled' 0 1),
           (RegEntry "$upol\CloudContent" 'DisableTailoredExperiencesWithDiagnosticData' 1 $null)) }
@{ Id = 'typing'; Cat = 'Privacy'; Name = 'Typing data off'; Level = 'Safe'; Rec = $true
   Desc = 'Windows stops sending typing and inking samples to Microsoft.'
   Reg = @((RegEntry 'HKCU:\Software\Microsoft\Input\TIPC' 'Enabled' 0 1)) }
@{ Id = 'online-speech'; Cat = 'Privacy'; Name = 'Online speech recognition off'; Level = 'Safe'; Rec = $true
   Desc = 'Voice typing and dictation stop sending your voice to Microsoft''s cloud.'
   Reg = @((RegEntry 'HKCU:\Software\Microsoft\Speech_OneCore\Settings\OnlineSpeechPrivacy' 'HasAccepted' 0 $null)) }
@{ Id = 'clipboard-cloud'; Cat = 'Privacy'; Name = 'Clipboard sync off'; Level = 'Safe'; Rec = $true
   Desc = 'What you copy stays on this PC instead of syncing to your other devices. Clipboard history (Win+V) still works.'
   Reg = @((RegEntry "$pol\System" 'AllowCrossDeviceClipboard' 0 $null)) }
@{ Id = 'remote-assistance'; Cat = 'Privacy'; Name = 'Remote Assistance off'; Level = 'Safe'; Rec = $true
   Desc = 'Nobody can be invited to see or control this PC through Windows Remote Assistance. A favourite of tech-support scammers.'
   Reg = @((RegEntry 'HKLM:\SYSTEM\CurrentControlSet\Control\Remote Assistance' 'fAllowToGetHelp' 0 1)) }
@{ Id = 'location-off'; Cat = 'Privacy'; Name = 'Location access off'; Level = 'Safe'; Rec = $false
   Desc = 'No app on this PC can use your location. Turn off if you want automatic time zone, weather or Find my device to know where you are.'
   Reg = @((RegEntry 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\CapabilityAccessManager\ConsentStore\location' 'Value' 'Deny' 'Allow' 'String')) }
@{ Id = 'app-launch-tracking'; Cat = 'Privacy'; Name = 'App launch tracking off'; Level = 'Safe'; Rec = $true
   Desc = 'Windows stops recording which apps you open to build its "most used" list in Start and search.'
   Reg = @((RegEntry $adv 'Start_TrackProgs' 0 1)) }
@{ Id = 'recent-items'; Cat = 'Privacy'; Name = 'Recent files not tracked'; Level = 'Safe'; Rec = $false
   Desc = 'Files you open no longer show up in Start, jump lists or File Explorer. Turn off if you use those lists to reopen files.'
   Reg = @((RegEntry $adv 'Start_TrackDocs' 0 1)) }
@{ Id = 'inking-typing'; Cat = 'Privacy'; Name = 'Personal typing and handwriting dictionary off'; Level = 'Safe'; Rec = $true
   Desc = 'Windows stops building a personal dictionary from what you type and write and from your contacts.'
   Reg = @((RegEntry 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitInkCollection' 1 0),
           (RegEntry 'HKCU:\Software\Microsoft\InputPersonalization' 'RestrictImplicitTextCollection' 1 0),
           (RegEntry 'HKCU:\Software\Microsoft\InputPersonalization\TrainedDataStore' 'HarvestContacts' 0 1),
           (RegEntry 'HKCU:\Software\Microsoft\Personalization\Settings' 'AcceptedPrivacyPolicy' 0 1)) }
@{ Id = 'language-list'; Cat = 'Privacy'; Name = 'Websites can''t read your language list'; Level = 'Safe'; Rec = $true
   Desc = 'Websites no longer get the list of languages installed on this PC, which is often used for tracking.'
   Reg = @((RegEntry 'HKCU:\Control Panel\International\User Profile' 'HttpAcceptLanguageOptOut' 1 $null)) }
@{ Id = 'clipboard-actions'; Cat = 'Privacy'; Name = 'Suggested actions on copy off'; Level = 'Safe'; Rec = $true
   Desc = 'No pop-up offering to call or add to calendar when you copy a phone number or date. Windows 11.'
   Reg = @((RegEntry 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SmartActionPlatform\SmartClipboard' 'Disabled' 1 $null)) }

# Ads & Start menu
@{ Id = 'start-ads'; Cat = 'Ads'; Name = 'Start and Settings suggestions off'; Level = 'Safe'; Rec = $true; After = 'explorer'
   Desc = 'No promoted apps in Start, no "suggested content" in Settings, no tips and tricks pop-ups.'
   Reg = @((RegEntry $cdm 'SystemPaneSuggestionsEnabled' 0 1), (RegEntry $cdm 'SoftLandingEnabled' 0 1),
           (RegEntry $cdm 'SubscribedContent-338388Enabled' 0 1), (RegEntry $cdm 'SubscribedContent-338389Enabled' 0 1),
           (RegEntry $cdm 'SubscribedContent-338393Enabled' 0 1), (RegEntry $cdm 'SubscribedContent-353694Enabled' 0 1),
           (RegEntry $cdm 'SubscribedContent-353696Enabled' 0 1), (RegEntry $adv 'Start_IrisRecommendations' 0 1),
           (RegEntry $adv 'Start_AccountNotifications' 0 1)) }
@{ Id = 'silent-installs'; Cat = 'Ads'; Name = 'No sponsored app installs'; Level = 'Safe'; Rec = $true
   Desc = 'Stops Windows from quietly installing promoted apps and games.'
   Reg = @((RegEntry $cdm 'SilentInstalledAppsEnabled' 0 1), (RegEntry $cdm 'PreInstalledAppsEnabled' 0 1),
           (RegEntry $cdm 'PreInstalledAppsEverEnabled' 0 1), (RegEntry $cdm 'OemPreInstalledAppsEnabled' 0 1),
           (RegEntry "$pol\CloudContent" 'DisableWindowsConsumerFeatures' 1 $null)) }
@{ Id = 'wpbt'; Cat = 'Ads'; Name = 'PC maker apps don''t reinstall themselves'; Level = 'Safe'; Rec = $true; After = 'restart'
   Desc = 'Your PC''s firmware carries an installer (WPBT) that Windows runs at every start, so PC maker apps like Armoury Crate come back after you remove them. This stops that. Apps you install yourself keep working.'
   Info = @('HKLM\SYSTEM\CurrentControlSet\Control\Session Manager: DisableWpbtExecution = 1   (revert deletes it)',
            'Only shown when the firmware really has a WPBT table. If its app already ran, this only stops it from coming back.')
   Missing = 'Your PC''s firmware has no WPBT installer, so there is nothing to block.'
   Available = { Test-FirmwareWpbt }
   Reg = @((RegEntry 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' 'DisableWpbtExecution' 1 $null)) }
@{ Id = 'lockscreen-ads'; Cat = 'Ads'; Name = 'Lock screen tips off'; Level = 'Safe'; Rec = $true
   Desc = 'No "fun facts" and ads on the lock screen.'
   Reg = @((RegEntry $cdm 'RotatingLockScreenOverlayEnabled' 0 1), (RegEntry $cdm 'SubscribedContent-338387Enabled' 0 1)) }
@{ Id = 'nags'; Cat = 'Ads'; Name = 'Setup nags off'; Level = 'Safe'; Rec = $true
   Desc = 'No "Let''s finish setting up your device" or welcome screens after updates.'
   Reg = @((RegEntry $cdm 'SubscribedContent-310093Enabled' 0 1),
           (RegEntry 'HKCU:\Software\Microsoft\Windows\CurrentVersion\UserProfileEngagement' 'ScoobeSystemSettingEnabled' 0 $null),
           (RegEntry "$pol\CloudContent" 'DisableSoftLanding' 1 $null)) }
@{ Id = 'explorer-ads'; Cat = 'Ads'; Name = 'File Explorer ads off'; Level = 'Safe'; Rec = $true; After = 'explorer'
   Desc = 'No OneDrive and Microsoft 365 promotions inside File Explorer.'
   Reg = @((RegEntry $adv 'ShowSyncProviderNotifications' 0 1)) }
@{ Id = 'bing'; Cat = 'Ads'; Name = 'Bing out of Start search'; Level = 'Safe'; Rec = $true; After = 'explorer'
   Desc = 'Start menu search only looks at your PC. Faster, and nothing you type goes to Bing.'
   Reg = @((RegEntry "$upol\Explorer" 'DisableSearchBoxSuggestions' 1 $null),
           (RegEntry 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'BingSearchEnabled' 0 $null),
           (RegEntry 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Search' 'CortanaConsent' 0 $null),
           (RegEntry "$pol\Windows Search" 'DisableWebSearch' 1 $null), (RegEntry "$pol\Windows Search" 'ConnectedSearchUseWeb' 0 $null),
           (RegEntry "$pol\Windows Search" 'AllowCloudSearch' 0 $null)) }
@{ Id = 'search-highlights'; Cat = 'Ads'; Name = 'Search highlights off'; Level = 'Safe'; Rec = $true; After = 'explorer'
   Desc = 'Removes the daily pictures and trending searches from the search box.'
   Reg = @((RegEntry 'HKCU:\Software\Microsoft\Windows\CurrentVersion\SearchSettings' 'IsDynamicSearchBoxEnabled' 0 1),
           (RegEntry "$pol\Windows Search" 'EnableDynamicContentInWWSearch' 0 $null)) }
@{ Id = 'widgets'; Cat = 'Ads'; Name = 'Widgets off'; Level = 'Safe'; Rec = $true; After = 'explorer'
   Desc = 'The news and weather board stays off, even if a Windows update brings it back.'
   Reg = @((RegEntry 'HKLM:\SOFTWARE\Policies\Microsoft\Dsh' 'AllowNewsAndInterests' 0 $null)) }
@{ Id = 'copilot'; Cat = 'Ads'; Name = 'Copilot off'; Level = 'Safe'; Rec = $true; After = 'explorer'
   Desc = 'Turns off Windows Copilot, hides its taskbar button and the Copilot sidebar in Edge.'
   Reg = @((RegEntry "$upol\WindowsCopilot" 'TurnOffWindowsCopilot' 1 $null), (RegEntry "$pol\WindowsCopilot" 'TurnOffWindowsCopilot' 1 $null),
           (RegEntry $adv 'ShowCopilotButton' 0 $null), (RegEntry 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'HubsSidebarEnabled' 0 $null)) }
@{ Id = 'recall'; Cat = 'Ads'; Name = 'Recall off'; Level = 'Safe'; Rec = $true; After = 'restart'
   Desc = 'Windows never takes snapshots of your screen.'
   Reg = @((RegEntry "$pol\WindowsAI" 'DisableAIDataAnalysis' 1 $null), (RegEntry "$pol\WindowsAI" 'AllowRecallEnablement' 0 $null)) }
@{ Id = 'onedrive'; Cat = 'Ads'; Name = 'Block OneDrive'; Level = 'Moderate'; Rec = $true
   Desc = 'Stops OneDrive from reinstalling or syncing. Turn off if you want to use OneDrive again.'
   Reg = @((RegEntry "$pol\OneDrive" 'DisableFileSyncNGSC' 1 $null)) }
@{ Id = 'suggested-toasts'; Cat = 'Ads'; Name = 'Suggestion notifications off'; Level = 'Safe'; Rec = $true
   Desc = 'No "Suggested" notifications from Windows that push apps, settings or Microsoft services.'
   Reg = @((RegEntry 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Notifications\Settings\Windows.SystemToast.Suggested' 'Enabled' 0 $null)) }
@{ Id = 'edge-promos'; Cat = 'Ads'; Name = 'Edge shopping and promotions off'; Level = 'Safe'; Rec = $true
   Desc = 'Edge stops showing shopping coupons, Rewards and promotional pop-ups. Edge will say it is managed by your organization; that is normal.'
   Reg = @((RegEntry 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'EdgeShoppingAssistantEnabled' 0 $null),
           (RegEntry 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'ShowRecommendationsEnabled' 0 $null),
           (RegEntry 'HKLM:\SOFTWARE\Policies\Microsoft\Edge' 'ShowMicrosoftRewards' 0 $null)) }
@{ Id = 'news-interests'; Cat = 'Ads'; Name = 'News and interests off'; Level = 'Safe'; Rec = $true; After = 'explorer'
   Desc = 'Removes the weather and news button from the Windows 10 taskbar for good.'
   Available = { [Environment]::OSVersion.Version.Build -lt 22000 }
   Reg = @((RegEntry "$pol\Windows Feeds" 'EnableFeeds' 0 $null)) }
@{ Id = 'teams-chat'; Cat = 'Ads'; Name = 'Teams Chat button off'; Level = 'Safe'; Rec = $true; After = 'explorer'
   Desc = 'Hides the Microsoft Teams Chat button on the Windows 11 taskbar.'
   Available = { [Environment]::OSVersion.Version.Build -ge 22000 }
   Reg = @((RegEntry "$pol\Windows Chat" 'ChatIcon' 3 $null)) }

# Gaming & GPU
@{ Id = 'hags'; Cat = 'Gaming'; Name = 'Hardware-accelerated GPU scheduling'; Level = 'Safe'; Rec = $true; After = 'restart'
   Desc = 'The GPU manages its own memory scheduling. Lower latency, and needed for DLSS Frame Generation.'
   Reg = @((RegEntry 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode' 2 $null)) }
@{ Id = 'game-mode'; Cat = 'Gaming'; Name = 'Game Mode'; Level = 'Safe'; Rec = $true
   Desc = 'Windows gives the game priority and holds back Windows Update restarts while you play.'
   Reg = @((RegEntry 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled' 1 0), (RegEntry 'HKCU:\Software\Microsoft\GameBar' 'AllowAutoGameMode' 1 0)) }
@{ Id = 'game-dvr'; Cat = 'Gaming'; Name = 'Background recording off'; Level = 'Safe'; Rec = { -not (Test-FreeDualCcdX3D) }
   Desc = 'Game DVR stops recording your gameplay in the background, which costs FPS. Not recommended on dual-chiplet Ryzen X3D (7900X3D, 7950X3D, 9900X3D, 9950X3D): AMD''s V-Cache driver relies on Game Bar to spot games.'
   Reg = @((RegEntry 'HKCU:\System\GameConfigStore' 'GameDVR_Enabled' 0 1),
           (RegEntry 'HKCU:\Software\Microsoft\Windows\CurrentVersion\GameDVR' 'AppCaptureEnabled' 0 $null),
           (RegEntry "$pol\GameDVR" 'AllowGameDVR' 0 $null)) }
@{ Id = 'windowed-opt'; Cat = 'Gaming'; Name = 'Optimizations for windowed games'; Level = 'Safe'; Rec = $true
   Desc = 'Borderless and windowed games get the same low latency as fullscreen.'
   Info = 'HKCU\Software\Microsoft\DirectX\UserGpuPreferences\DirectXUserGlobalSettings: adds SwapEffectUpgradeEnable=1;'
   Detect = { Test-DxToken 'SwapEffectUpgradeEnable' }
   Apply  = { Set-DxToken 'SwapEffectUpgradeEnable' $true }
   Revert = { Set-DxToken 'SwapEffectUpgradeEnable' $false } }
@{ Id = 'vrr-opt'; Cat = 'Gaming'; Name = 'Variable refresh rate for older games'; Level = 'Safe'; Rec = $false
   Desc = 'Lets G-SYNC / FreeSync work in DirectX 10 and 11 games that don''t support it themselves. Only matters with a VRR monitor.'
   Info = 'HKCU\Software\Microsoft\DirectX\UserGpuPreferences\DirectXUserGlobalSettings: adds VRROptimizeEnable=1;'
   Detect = { Test-DxToken 'VRROptimizeEnable' }
   Apply  = { Set-DxToken 'VRROptimizeEnable' $true }
   Revert = { Set-DxToken 'VRROptimizeEnable' $false } }
@{ Id = 'auto-hdr'; Cat = 'Gaming'; Name = 'Auto HDR'; Level = 'Safe'; Rec = { Test-HdrOn }
   Desc = 'Windows 11 turns older DirectX 11 and 12 games into HDR on your HDR monitor. Works only while Windows HDR is on; costs a little GPU time. Recommended when HDR is already on.'
   Info = @('HKCU\Software\Microsoft\DirectX\UserGpuPreferences\DirectXUserGlobalSettings: adds AutoHDREnable=1;',
            'Same switch as Settings > System > Display > HDR > Auto HDR. Only shown with an HDR-capable display.')
   Missing = 'No HDR-capable display found. Auto HDR needs an HDR monitor.'
   Available = { Test-HdrDisplay }
   Detect = { Test-DxToken 'AutoHDREnable' }
   Apply  = { Set-DxToken 'AutoHDREnable' $true }
   Revert = { Set-DxToken 'AutoHDREnable' $false } }
@{ Id = 'mmcss'; Cat = 'Gaming'; Name = 'Game priority (MMCSS)'; Level = 'Safe'; Rec = $true; After = 'restart'
   Desc = 'Games get a higher CPU priority within their own scheduling band, without competing with the sound engine. 4.4.1: no longer uses the High band (meant for pro audio), which could make sound lag or crackle - if you applied it before, apply it again.'
   Info = 'Multimedia\SystemProfile: SystemResponsiveness = 20 (Windows default). Tasks\Games: Scheduling Category = Medium, Priority = 6 (default 2). Also writes SFIO Priority = High and GPU Priority = 8, which Microsoft documents as unused (kept only so off restores them).'
   Reg = @((RegEntry $sysProf 'SystemResponsiveness' 20 20), (RegEntry $gamesKey 'GPU Priority' 8 8), (RegEntry $gamesKey 'Priority' 6 2),
           (RegEntry $gamesKey 'Scheduling Category' 'Medium' 'Medium' 'String'), (RegEntry $gamesKey 'SFIO Priority' 'High' 'Normal' 'String')) }
@{ Id = 'fg-boost'; Cat = 'Gaming'; Name = 'Longer CPU turns for the game in front'; Level = 'Moderate'; Rec = $false; After = 'restart'
   Desc = 'Windows gives the app in the foreground - your game - longer, steadier slices of CPU time before it switches to background work. Smoother frame pacing on busy systems, but sound and voice chat get less CPU and can lag or pop - turn it off if audio feels late. Switches back to the balanced default when off.'
   Info = 'HKLM\SYSTEM\CurrentControlSet\Control\PriorityControl\Win32PrioritySeparation = 38 (0x26: long, fixed quanta, strong foreground boost)   (default: 2)'
   Reg = @((RegEntry 'HKLM:\SYSTEM\CurrentControlSet\Control\PriorityControl' 'Win32PrioritySeparation' 38 2)) }
@{ Id = 'timer-resolution'; Cat = 'Gaming'; Name = 'Timer resolution service (0.5 ms)'; Level = 'Moderate'; Rec = $false; After = 'restart'
   Desc = 'Installs a tiny Windows service that holds the Windows timer at its finest step, 0.5 ms instead of 15.6 ms, from startup on. FPS limiters like Fortnite''s cap and everything else that waits on the timer keep more precise time, for steadier frame pacing. Uses a little more power. Works for every app after a restart.'
   Info = @('Builds Program Files\cali tweaks\CaliTimerResolution.exe on this PC (nothing is downloaded) and installs it as the automatic service',
            '"RGF21 Timer Resolution", restarted if it ever stops. Sets HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel\',
            'GlobalTimerResolutionRequests = 1 so the timer counts for the whole PC. Off stops and removes the service, the file and the value.')
   Live = { Get-TimerLine }
   Detect = { Test-TimerService }
   Apply  = { Install-TimerService }
   Revert = { Uninstall-TimerService } }
@{ Id = 'game-priority'; Cat = 'Gaming'; Name = 'Games start at High CPU priority'; Level = 'Moderate'; Rec = $false
   Desc = 'Your installed games always launch at High priority, so background apps can''t take CPU time from them. A small gain on CPUs with 8 or more cores; if a game starts to stutter, turn this off.'
   Reg = { foreach ($exe in Get-GameMainExes) { RegEntry "$ifeo\$exe\PerfOptions" 'CpuPriorityClass' 3 $null } } }
@{ Id = 'shader-cache'; Cat = 'Gaming'; Name = 'Keep the shader cache'; Level = 'Safe'; Rec = $true
   Desc = 'Stops Windows cleanup from deleting the DirectX shader cache, so games don''t stutter while shaders rebuild.'
   Reg = { $k = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\D3D Shader Cache'
           if (Test-Path $k) { RegEntry $k 'Autorun' 0 1 } } }
@{ Id = 'defender-game-exclusions'; Cat = 'Gaming'; Name = 'Defender: skip scanning game folders'; Level = 'Moderate'; Rec = $false
   Desc = 'Real-time Defender no longer scans your game-library folders, so there are no scan hitches mid-match. The rest of your PC stays protected. This is the safe alternative to turning Defender off.'
   Info = 'Add-MpPreference -ExclusionPath <game folders>   (off runs Remove-MpPreference). Only the folders where games are installed.'
   Available = { try { ((Get-MpComputerStatus).AMRunningMode -eq 'Normal') -and @(Get-GameFolders).Count -gt 0 } catch { $false } }
   Detect = { $ex = @((Get-MpPreference).ExclusionPath); foreach ($f in Get-GameFolders) { if ($ex -notcontains $f) { return $false } }; $true }
   Apply  = { foreach ($f in Get-GameFolders) { Add-MpPreference -ExclusionPath $f -ErrorAction Stop } }
   Revert = { $keep = @(Get-GameFolders); foreach ($f in $keep) { Remove-MpPreference -ExclusionPath $f -ErrorAction SilentlyContinue } } }
@{ Id = 'gamebar-tips'; Cat = 'Gaming'; Name = 'Game Bar start-up tips off'; Level = 'Safe'; Rec = $true
   Desc = 'No "Press Win+G" tip popping up over your game when it starts.'
   Reg = @((RegEntry 'HKCU:\Software\Microsoft\GameBar' 'ShowStartupPanel' 0 $null)) }
@{ Id = 'gamebar-xbox-button'; Cat = 'Gaming'; Name = 'Controller Xbox button doesn''t open Game Bar'; Level = 'Safe'; Rec = $false
   Desc = 'Pressing the Xbox button on your controller no longer opens Game Bar over your game. Win+G still works.'
   Reg = @((RegEntry 'HKCU:\Software\Microsoft\GameBar' 'UseNexusForGameBarEnabled' 0 $null)) }
@{ Id = 'acc-shortcuts'; Cat = 'Gaming'; Name = 'Sticky, Filter and Toggle Keys shortcuts off'; Level = 'Safe'; Rec = $true
   Desc = 'Holding Shift or pressing it 5 times mid-game no longer turns on Sticky Keys or Filter Keys - the usual reason keys suddenly stop responding or lag while you play - and no pop-up tabs you out. If you use one of these features, it stays on.'
   Info = 'HKCU\Control Panel\Accessibility\{StickyKeys, Keyboard Response, ToggleKeys}\Flags: clears the shortcut bit (4) only when that feature is off (default PC: 506 / 122 / 58). Applied live with SystemParametersInfo.'
   Detect = { Test-AccShortcutsOff }
   Apply  = { Disable-AccShortcuts }
   Revert = { Enable-AccShortcuts } }
@{ Id = 'audio-enhancements'; Cat = 'Audio'; Name = 'Audio enhancements off'; Level = 'Safe'; Rec = $true
   Desc = 'Turns off the extra sound processing (loudness, virtual surround, vendor effects) on the device you listen on. It adds delay and can crackle. Apps pick it up the next time they start playing sound.'
   Info = 'Your default playback devices: "Disable all enhancements" (PKEY_AudioEndpoint_Disable_SysFx = 1) through the same Windows audio API as the Sound control panel. Off puts the previous value back.'
   Available = { Test-AudioAvailable }
   Missing = 'No playback device found.'
   Detect = { Test-AudioFxOff }
   Apply  = { Disable-AudioFx }
   Revert = { Enable-AudioFx } }
@{ Id = 'audio-spatial'; Cat = 'Audio'; Name = 'Spatial sound off'; Level = 'Safe'; Rec = $true
   Desc = 'Windows Sonic / Dolby Atmos / DTS add a second 3D pass on top of the game''s own audio. Off for the device you listen on; use the game''s headphone mode instead. Leave this off if you chose Atmos on purpose.'
   Info = 'Your default playback devices: spatial sound format = Off, through the Windows audio API. Off puts the previous format back.'
   Available = { Test-AudioAvailable }
   Missing = 'No playback device found.'
   Detect = { Test-AudioSpatialOff }
   Apply  = { Disable-AudioSpatial }
   Revert = { Enable-AudioSpatial } }
@{ Id = 'audio-ducking'; Cat = 'Audio'; Name = 'Game volume stays up during calls'; Level = 'Safe'; Rec = $true
   Desc = 'Windows no longer lowers your game sound when Discord or a call uses the microphone (Sound > Communications: Do nothing).'
   Reg = @((RegEntry 'HKCU:\Software\Microsoft\Multimedia\Audio' 'UserDuckingPreference' 3 $null)) }
@{ Id = 'audio-usb-power'; Cat = 'Audio'; Name = 'USB headset never sleeps'; Level = 'Safe'; Rec = $false; After = 'restart'
   Desc = 'Unticks "Allow the computer to turn off this device" for your USB headset or sound card, so it never drops out or wakes up late.'
   Missing = 'No USB sound device found.'
   Available = { @(Get-UsbAudioPowerKeys).Count -gt 0 }
   Reg = { Get-UsbAudioPowerKeys | ForEach-Object { RegEntry $_ 'EnhancedPowerManagementEnabled' 0 1 } } }

)
}

# --- Install (winget) -----------------------------------------------------------------------
function Get-WingetPath {
    if ($null -ne $script:wingetPath) { return $script:wingetPath }
    $cmd = Get-Command winget -ErrorAction SilentlyContinue
    if ($cmd) { $script:wingetPath = $cmd.Source; return $script:wingetPath }
    # Running elevated, winget is sometimes off PATH; look in WindowsApps.
    $hit = Get-ChildItem "$env:ProgramFiles\WindowsApps\Microsoft.DesktopAppInstaller_*\winget.exe" -ErrorAction SilentlyContinue |
        Sort-Object FullName -Descending | Select-Object -First 1
    $script:wingetPath = if ($hit) { $hit.FullName } else { '' }
    $script:wingetPath
}

function Get-UninstallNames {
    if ($null -eq $script:uninstallNames) {
        $script:uninstallNames = @(Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
            'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*' -ErrorAction SilentlyContinue |
            Where-Object DisplayName | Select-Object -ExpandProperty DisplayName)
    }
    $script:uninstallNames
}
function Test-Installed([string]$Pattern) { [bool](@(Get-UninstallNames | Where-Object { $_ -match $Pattern }).Count) }

# What games/launchers need to run: VC++, DirectX, .NET; then the launchers and a few tools.
function Get-InstallItems {
@(
    @{ Id = 'vcredist'; Cat = 'Runtimes'; Name = 'Visual C++ Redistributables (all)'; Rec = $true; Glyph = 0xE943
       Desc = 'Every Visual C++ runtime from 2005 to 2022, x64 and x86. Games fail to start with a missing-DLL error when one of these is absent.'
       Wg = @('Microsoft.VCRedist.2015+.x64', 'Microsoft.VCRedist.2015+.x86', 'Microsoft.VCRedist.2013.x64', 'Microsoft.VCRedist.2013.x86',
              'Microsoft.VCRedist.2012.x64', 'Microsoft.VCRedist.2012.x86', 'Microsoft.VCRedist.2010.x64', 'Microsoft.VCRedist.2010.x86',
              'Microsoft.VCRedist.2008.x64', 'Microsoft.VCRedist.2008.x86', 'Microsoft.VCRedist.2005.x64', 'Microsoft.VCRedist.2005.x86')
       Detect = { foreach ($y in '2005', '2008', '2010', '2012', '2013', '2015') { if (-not (Test-Installed "Visual C\+\+ $y")) { return $false } }; $true } }
    @{ Id = 'directx'; Cat = 'Runtimes'; Name = 'DirectX End-User Runtime'; Rec = $true; Glyph = 0xE7FC
       Desc = 'The older DirectX 9 pieces (d3dx9, XInput, XACT) that many games still load, on top of the DirectX 12 that is already built into Windows.'
       Wg = @('Microsoft.DirectX')
       Detect = { Test-Path "$env:SystemRoot\System32\d3dx9_43.dll" } }
    @{ Id = 'dotnet8'; Cat = 'Runtimes'; Name = '.NET Desktop Runtime 8'; Rec = $true; Glyph = 0xE943
       Desc = 'Runs apps and some games and mod tools built on .NET 8.'
       Wg = @('Microsoft.DotNet.DesktopRuntime.8')
       Detect = { Test-Path "$env:ProgramFiles\dotnet\shared\Microsoft.WindowsDesktop.App\8.*" } }
    @{ Id = 'dotnet6'; Cat = 'Runtimes'; Name = '.NET Desktop Runtime 6'; Rec = $true; Glyph = 0xE943
       Desc = 'Runs apps and tools built on the older .NET 6.'
       Wg = @('Microsoft.DotNet.DesktopRuntime.6')
       Detect = { Test-Path "$env:ProgramFiles\dotnet\shared\Microsoft.WindowsDesktop.App\6.*" } }

    @{ Id = 'steam'; Cat = 'Launchers'; Name = 'Steam'; Rec = $false; Glyph = 0xE7FC
       Desc = 'Valve''s game store and launcher.'
       Wg = @('Valve.Steam'); Detect = { Test-Path "${env:ProgramFiles(x86)}\Steam\steam.exe" } }
    @{ Id = 'epic'; Cat = 'Launchers'; Name = 'Epic Games Launcher'; Rec = $false; Glyph = 0xE7FC
       Desc = 'Epic''s store and launcher (Fortnite, free weekly games).'
       Wg = @('EpicGames.EpicGamesLauncher'); Detect = { Test-Installed 'Epic Games Launcher' } }
    @{ Id = 'ea'; Cat = 'Launchers'; Name = 'EA app'; Rec = $false; Glyph = 0xE7FC
       Desc = 'Electronic Arts'' launcher (Battlefield, Apex, EA Sports).'
       Wg = @('ElectronicArts.EADesktop'); Detect = { Test-Installed 'EA app|EA Desktop' } }
    @{ Id = 'ubisoft'; Cat = 'Launchers'; Name = 'Ubisoft Connect'; Rec = $false; Glyph = 0xE7FC
       Desc = 'Ubisoft''s launcher (Rainbow Six, Assassin''s Creed).'
       Wg = @('Ubisoft.Connect'); Detect = { Test-Installed 'Ubisoft Connect' } }
    @{ Id = 'battlenet'; Cat = 'Launchers'; Name = 'Battle.net'; Rec = $false; Glyph = 0xE7FC
       Desc = 'Blizzard''s launcher (Overwatch, Diablo, Call of Duty).'
       Wg = @('Blizzard.BattleNet'); Detect = { Test-Installed 'Battle.net' } }
    @{ Id = 'gog'; Cat = 'Launchers'; Name = 'GOG Galaxy'; Rec = $false; Glyph = 0xE7FC
       Desc = 'GOG''s DRM-free store and launcher.'
       Wg = @('GOG.Galaxy'); Detect = { Test-Installed 'GOG Galaxy' } }

    @{ Id = 'discord'; Cat = 'Apps and tools'; Name = 'Discord'; Rec = $false; Glyph = 0xE968
       Desc = 'Voice and text chat.'
       Wg = @('Discord.Discord'); Detect = { Test-Installed 'Discord' } }
    @{ Id = '7zip'; Cat = 'Apps and tools'; Name = '7-Zip'; Rec = $true; Glyph = 0xE7B8
       Desc = 'Opens and makes .zip, .7z and .rar archives. A gaming-PC staple for mods.'
       Wg = @('7zip.7zip'); Detect = { Test-Path "$env:ProgramFiles\7-Zip\7z.exe" } }
    @{ Id = 'afterburner'; Cat = 'Apps and tools'; Name = 'MSI Afterburner'; Rec = $false; Glyph = 0xE9D9
       Desc = 'GPU monitoring and an on-screen FPS / temperature overlay (RivaTuner).'
       Wg = @('Guru3D.Afterburner'); Detect = { Test-Installed 'MSI Afterburner' } }
    @{ Id = 'obs'; Cat = 'Apps and tools'; Name = 'OBS Studio'; Rec = $false; Glyph = 0xE714
       Desc = 'Recording and streaming.'
       Wg = @('OBSProject.OBSStudio'); Detect = { Test-Installed 'OBS Studio' } }
    @{ Id = 'vlc'; Cat = 'Apps and tools'; Name = 'VLC media player'; Rec = $false; Glyph = 0xE714
       Desc = 'Plays practically any video or audio file.'
       Wg = @('VideoLAN.VLC'); Detect = { Test-Installed 'VLC media player' } }
    # Opt-in only (never Rec): a paid third-party service. See Install-ExitLag below.
    @{ Id = 'exitlag'; Cat = 'Apps and tools'; Name = 'ExitLag'; Rec = $false; Glyph = 0xE968; Paid = $true
       Desc = 'Ping optimizer that routes your game traffic over faster paths. A paid service with a free trial; it needs an ExitLag account. Downloads the official installer from exitlag.com, checks it is signed by ExitLag, then opens it for you to finish.'
       Install = { Install-ExitLag }
       Detect = { (Test-Installed '^ExitLag') -or (Test-Path "${env:ProgramFiles}\ExitLag\ExitLag.exe") -or (Test-Path "${env:ProgramFiles(x86)}\ExitLag\ExitLag.exe") } }

    @{ Id = 'nvidia-driver'; Cat = 'Drivers'; Name = 'NVIDIA driver + App (newest, debloated)'; Rec = $false; Glyph = 0xE7F4; Needs = 'NVIDIA'
       Desc = 'Does everything for you: finds the newest Game Ready driver for your card, downloads it (a large file), installs just the display driver - no GeForce Experience, no telemetry - then installs the NVIDIA App and turns its telemetry, update tasks and Ansel off. Reinstalls the driver clean, so restart when it finishes. If the automatic download ever fails it installs the NVIDIA App instead, so you can update from there in one click.'
       Install = { Install-NvidiaAll }
       Detect = { $false } }
    @{ Id = 'nvapp'; Cat = 'Drivers'; Name = 'NVIDIA App only'; Rec = $false; Glyph = 0xE7F4; Needs = 'NVIDIA'
       Desc = 'Just NVIDIA''s app for driver updates, its in-game overlay and per-game settings - without the automatic driver install above. The NVIDIA page here sets the low-latency driver settings without it, and it adds background services of its own.'
       Wg = @('Nvidia.App'); Detect = { (Test-Installed 'NVIDIA App') -or (Test-Path "$env:ProgramFiles\NVIDIA Corporation\NVIDIA App") } }
    @{ Id = 'intel-chipset'; Cat = 'Drivers'; Name = 'Intel chipset drivers'; Rec = $false; Glyph = 0xE950; Cpu = 'Intel'
       Desc = 'Installs Intel Driver & Support Assistant, Intel''s own tool that finds the right chipset, management engine, Wi-Fi and Bluetooth drivers for your board. When it opens in your browser, click Download all, then restart.'
       Wg = @('Intel.IntelDriverAndSupportAssistant'); Detect = { Test-Installed 'Intel.{0,3} Driver (&|and) Support Assistant' } }
    @{ Id = 'amd-chipset'; Cat = 'Drivers'; Name = 'AMD chipset drivers'; Rec = $false; Glyph = 0xE950; Cpu = 'AMD'
       Url = (Get-AmdChipsetUrl)
       Desc = 'The Ryzen power plan, the scheduler driver that keeps games on the fast cores of X3D and dual-CCD Ryzen chips, and the USB, PCIe and SATA drivers for your board. AMD only offers it on its website, so this button opens the download page for your exact board chipset - run the download there and restart.'
       Detect = { Test-Installed 'AMD Chipset Software' } }
)
}

function Test-InstallItem($Item) { try { [bool](& $Item.Detect) } catch { $false } }

# Codes winget returns that are not real failures: already installed / no upgrade / reboot required.
$script:wingetOkCodes = 0, -1978335189, -1978335153, -1978335135, 1641, 3010

function Install-InstallItem($Item) {
    if ($Item.Install) { & $Item.Install; return }
    $wg = Get-WingetPath
    if (-not $wg) { throw 'winget (App Installer) was not found. Install "App Installer" from the Microsoft Store, then try again.' }
    $done = 0; $errors = @()
    foreach ($id in $Item.Wg) {
        Write-Log "     winget install $id"
        $out = & $wg install --id $id --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1 | Out-String
        if ($script:wingetOkCodes -contains $LASTEXITCODE) { $done++ }
        else { $errors += "$id (code $LASTEXITCODE)"; Write-Log "       failed: $id (code $LASTEXITCODE)" }
    }
    if ($done -eq 0 -and $errors) { throw ("winget could not install: " + ($errors -join ', ')) }
    if ($errors) { Write-Log ('     Some parts could not install: ' + ($errors -join ', ')) }
}

# --- ExitLag (4.4.0): opt-in, official signed installer only --------------------------------
# ExitLag is a paid ping optimizer (free trial, needs an ExitLag account). RGF21 never ships it.
# Only when the user ticks it: take the Windows download link from ExitLag's own page (falling back
# to the last known official link), download it over HTTPS from ExitLag's CDN, and run it ONLY if
# its Authenticode signature is Valid and the signer is ExitLag's publisher (Skowsand Tecnologia
# Ltda, the company behind ExitLag). ExitLag documents no silent install, so the normal installer
# opens and the user finishes it. Any failure throws: the engine logs it, lists it as failed and
# carries on with the other installs. Nothing is ever run from an unverified file.
$script:ExitLagPage   = 'https://www.exitlag.com/download'
$script:ExitLagPinned = 'https://cdn.exitlag.com/SetupExitLag-5.24.0-x64.exe'   # official link on 2026-11-21
$script:ExitLagUrlRe  = 'https://cdn\.exitlag\.com/SetupExitLag-[0-9]{1,3}(?:\.[0-9]{1,4}){1,3}-x64\.exe'
$script:ExitLagSigner = 'Skowsand Tecnologia Ltda'
$script:ExitLagWaitMinutes = 20
# Browser-like request headers: exitlag.com answers 403 to bare script requests (checked 2026-11-21).
$script:ExitLagHeaders = @{ 'Accept' = 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'; 'Accept-Language' = 'en-US,en;q=0.9'
    'Sec-Fetch-Mode' = 'navigate'; 'Sec-Fetch-Dest' = 'document'; 'Sec-Fetch-Site' = 'none'; 'Upgrade-Insecure-Requests' = '1' }

# The current Windows installer link from exitlag.com/download (its "Download for Windows" button).
function Get-ExitLagUrl {
    $pp = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $r = Invoke-WebRequest -Uri $script:ExitLagPage -UseBasicParsing -TimeoutSec 20 -Headers $script:ExitLagHeaders `
            -UserAgent 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36'
        $html = [string]$r.Content
        $m = [regex]::Match($html, "href=`"(?<u>$($script:ExitLagUrlRe))`"[^>]*btn-download-windows")
        if (-not $m.Success) { $m = [regex]::Match($html, "(?<u>$($script:ExitLagUrlRe))") }
        if ($m.Success) { return $m.Groups['u'].Value }
        Write-Log '     No installer link found on exitlag.com/download; using the known official link.'
    } catch { Write-Log "     exitlag.com/download not reachable ($($_.Exception.Message)); using the known official link." }
    finally { $ProgressPreference = $pp }
    $script:ExitLagPinned
}

# $null when the file is validly signed by ExitLag's publisher, otherwise the reason it is not.
function Get-ExitLagSignatureProblem([string]$Path) {
    try { $sig = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop } catch { return "the signature could not be read ($($_.Exception.Message))" }
    if ($sig.Status -ne 'Valid') { return "the signature is $($sig.Status), not Valid" }
    $cert = $sig.SignerCertificate
    if (-not $cert) { return 'there is no signer certificate' }
    $cn = $cert.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false)
    $org = ''; if ([string]$cert.Subject -match '(?:^|,\s*)O="?([^",]+)') { $org = $Matches[1].Trim() }
    if ($cn -ne $script:ExitLagSigner -or $org -ne $script:ExitLagSigner) { return "it is signed by '$($cert.Subject)', not by ExitLag's publisher ($($script:ExitLagSigner))" }
    $null
}

function Install-ExitLag {
    $url = Get-ExitLagUrl
    if ($url -notmatch "^$($script:ExitLagUrlRe)$") { throw "skipped: unexpected download link '$url' (only https://cdn.exitlag.com is allowed)." }
    $dir = Join-Path $env:TEMP ('rgf21-exitlag-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $exe = Join-Path $dir ($url -replace '^.*/', '')
    Write-Log "     Downloading the official ExitLag installer: $url"
    $pp = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    try {
        if (Test-Path $curl) {
            # HTTPS only, also for any redirect; fail on HTTP errors; give up after 15 minutes.
            & $curl -L -s -f --proto '=https' --proto-redir '=https' --max-time 900 -o $exe $url
            if ($LASTEXITCODE -ne 0) { throw "skipped: the download failed (no internet? curl code $LASTEXITCODE)." }
        } else { Invoke-WebRequest -Uri $url -OutFile $exe -UseBasicParsing -TimeoutSec 900 }
    } catch {
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
        if ("$($_.Exception.Message)" -like 'skipped:*') { throw }
        throw "skipped: the download failed (no internet? $($_.Exception.Message))."
    } finally { $ProgressPreference = $pp }
    if (-not (Test-Path -LiteralPath $exe) -or (Get-Item -LiteralPath $exe).Length -lt 1MB) {
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
        throw 'skipped: the download was incomplete.'
    }
    $problem = Get-ExitLagSignatureProblem $exe
    if ($problem) {
        Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
        throw "skipped: the installer was NOT run because $problem."
    }
    $thumb = (Get-AuthenticodeSignature -LiteralPath $exe).SignerCertificate.Thumbprint
    Write-Log "     Signature OK: Valid, signed by $($script:ExitLagSigner) (certificate $thumb)."
    Write-Log '     Opening the ExitLag installer. Finish it there, then sign in with your ExitLag account (the free trial starts in ExitLag).'
    $p = Start-Process -FilePath $exe -WorkingDirectory $dir -PassThru
    if (-not $p.WaitForExit($script:ExitLagWaitMinutes * 60000)) {
        Write-Log "     The ExitLag installer is still open after $($script:ExitLagWaitMinutes) minutes; RGF21 carries on. Finish it whenever you like."
        return
    }
    $code = $p.ExitCode
    Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue
    if ($code -ne 0) { throw "the ExitLag installer closed with code $code (cancelled?)." }
    Write-Log '     ExitLag installed. Open it and sign in with your ExitLag account.'
}

# --- NVIDIA: newest driver, debloated, with nothing for the user to do ----------------------
# Finds the latest Game Ready driver for the card (NVIDIA's own lookup API + a GPU->ID table),
# downloads it, unpacks only the display driver (dropping GeForce Experience, telemetry and the
# rest), installs it silently, then installs the NVIDIA App and turns its telemetry/bloat off.
function Get-NvGpuName {
    $gpu = @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'NVIDIA' }) | Select-Object -First 1
    if (-not $gpu) { return $null }
    $n = $gpu.Name
    if ($n -match '(?<=NVIDIA )(.*(?= \([A-Z]+\))|.*(?= [0-9]+GB)|.*(?= with Max-Q Design)|.*)') { $n = $Matches[0] }
    ($n -replace 'Super', 'SUPER').Trim()
}
function Get-NvLatestDriver {
    $name = Get-NvGpuName
    if (-not $name) { throw 'No NVIDIA GPU found.' }
    $notebook = @(8, 9, 10, 11, 12, 14, 18, 21, 31, 32)
    $isNb = [bool](@((Get-CimInstance Win32_SystemEnclosure -ErrorAction SilentlyContinue).ChassisTypes) | Where-Object { $notebook -contains $_ })
    $type = if ($isNb) { 'notebook' } else { 'desktop' }
    $data = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/ZenitH-AT/nvidia-data/main/gpu-data.json' -TimeoutSec 25 -UseBasicParsing
    $pfid = $data.$type.$name
    if (-not $pfid) { throw "No driver list for '$name'." }
    # Modern Game Ready drivers are DCH-only (dch=1); dch=0 returns nothing. Try DCH first, then
    # the old style for very old systems. osID 57 covers Windows 10 and 11 64-bit.
    $base = "https://gfwsl.geforce.com/services_toolkit/services/com/nvidia/services/AjaxDriverService.php?func=DriverManualLookup&osID=57&pfid=$pfid"
    foreach ($dch in 1, 0) {
        try {
            $r = Invoke-RestMethod -Uri "$base&dch=$dch" -TimeoutSec 30 -UseBasicParsing
            if ("$($r.Success)" -eq '1' -and $r.IDS -and $r.IDS[0].downloadInfo.DownloadURL) {
                return @{ Version = "$($r.IDS[0].downloadInfo.Version)"; Url = "$($r.IDS[0].downloadInfo.DownloadURL)" }
            }
        } catch { }
    }
    throw "NVIDIA has no downloadable Game Ready driver for '$name' (common on laptop GPUs)."
}
function Get-SevenZip {
    $reg = Get-RegValue 'HKLM:\SOFTWARE\7-Zip' 'Path'
    foreach ($p in @("$reg\7z.exe", "$env:ProgramFiles\7-Zip\7z.exe", "${env:ProgramFiles(x86)}\7-Zip\7z.exe")) { if ($p -and (Test-Path $p)) { return $p } }
    $wg = Get-WingetPath
    if ($wg) { Write-Log '     Installing 7-Zip (needed to unpack the driver)...'; & $wg install --id 7zip.7zip --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1 | Out-Null }
    foreach ($p in @("$env:ProgramFiles\7-Zip\7z.exe", "${env:ProgramFiles(x86)}\7-Zip\7z.exe")) { if (Test-Path $p) { return $p } }
    throw '7-Zip is needed to unpack the driver and could not be installed.'
}
function Install-NvidiaDriver {
    $sevenZip = Get-SevenZip
    $dl = Get-NvLatestDriver
    $dir = Join-Path $env:TEMP 'cali-nvidia'
    $exe = Join-Path $dir 'driver.exe'; $extract = Join-Path $dir 'driver'
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    if (Test-Path $extract) { Remove-Item $extract -Recurse -Force -ErrorAction SilentlyContinue }
    Write-Log "     Downloading NVIDIA driver $($dl.Version) (large file, please wait)..."
    $pp = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    # curl.exe (shipped with Windows 10 and 11) streams the ~600 MB driver straight to disk, which
    # is steadier for a file this size than buffering through the .NET web client.
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    try {
        if (Test-Path $curl) {
            & $curl -L -s -f -o $exe $dl.Url
            if ($LASTEXITCODE -ne 0) { throw "the download failed (curl code $LASTEXITCODE)." }
        } else { Invoke-WebRequest -Uri $dl.Url -OutFile $exe -UseBasicParsing }
    } finally { $ProgressPreference = $pp }
    Write-Log '     Unpacking just the display driver (no GeForce Experience, no telemetry)...'
    $keep = 'Display.Driver NVI2 PhysX EULA.txt ListDevices.txt setup.cfg setup.exe'
    Start-Process -FilePath $sevenZip -ArgumentList "x `"$exe`" -o`"$extract`" $keep -y" -NoNewWindow -Wait | Out-Null
    if (-not (Test-Path (Join-Path $extract 'setup.exe'))) { throw 'Could not unpack the driver package.' }
    $cfg = Join-Path $extract 'setup.cfg'
    if (Test-Path $cfg) { (Get-Content $cfg) | Where-Object { $_ -notmatch 'name="\$\{\{(EulaHtmlFile|FunctionalConsentFile|PrivacyPolicyFile)\}\}' } | Set-Content $cfg }
    Write-Log '     Installing the driver silently (the screen may flicker)...'
    $i = Start-Process -FilePath (Join-Path $extract 'setup.exe') -ArgumentList '-passive -noreboot -noeula -nofinish -s -clean' -Wait -PassThru
    if ($i.ExitCode -notin 0, 1) { throw "driver setup returned code $($i.ExitCode)." }
    Write-Log "     NVIDIA driver $($dl.Version) installed."
    Remove-Item $exe -Force -ErrorAction SilentlyContinue
    $sync.After['restart'] = $true
}
function Install-NvidiaApp {
    $wg = Get-WingetPath
    if (-not $wg) { return }
    Write-Log '     Installing the NVIDIA App...'
    & $wg install --id Nvidia.App --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1 | Out-Null
}
function Invoke-NvidiaDebloat {
    Write-Log '     Turning off NVIDIA telemetry, update tasks and Ansel...'
    foreach ($t in @(Get-Tweaks | Where-Object { @('nv-telemetry', 'nv-tasks', 'nv-ansel') -contains $_.Id })) {
        try { if ($t.Available -and -not (& $t.Available)) { continue }; Invoke-Tweak $t $true } catch { Write-Log "       skipped $($t.Id): $($_.Exception.Message)" }
    }
}
function Install-NvidiaAll {
    try { Install-NvidiaDriver }
    catch { Write-Log "     Auto driver install didn't work ($($_.Exception.Message)). Installing the NVIDIA App so you can get the driver from there in one click." }
    try { Install-NvidiaApp } catch { Write-Log "     NVIDIA App install skipped: $($_.Exception.Message)" }
    try { Invoke-NvidiaDebloat } catch { }
}

# --- Connection test ---------------------------------------------------------------------------
# Amazon Web Services regions: Fortnite and many other online games run their servers there.
$netRegions = @(
    @{ Area = 'Europe';        Name = 'Paris';     Host = 'dynamodb.eu-west-3.amazonaws.com' }
    @{ Area = 'Europe';        Name = 'Frankfurt'; Host = 'dynamodb.eu-central-1.amazonaws.com' }
    @{ Area = 'Europe';        Name = 'London';    Host = 'dynamodb.eu-west-2.amazonaws.com' }
    @{ Area = 'Europe';        Name = 'Ireland';   Host = 'dynamodb.eu-west-1.amazonaws.com' }
    @{ Area = 'Europe';        Name = 'Stockholm'; Host = 'dynamodb.eu-north-1.amazonaws.com' }
    @{ Area = 'North America'; Name = 'Virginia';  Host = 'dynamodb.us-east-1.amazonaws.com' }
    @{ Area = 'North America'; Name = 'Ohio';      Host = 'dynamodb.us-east-2.amazonaws.com' }
    @{ Area = 'North America'; Name = 'Oregon';    Host = 'dynamodb.us-west-2.amazonaws.com' }
    @{ Area = 'Brazil';        Name = 'Sao Paulo'; Host = 'dynamodb.sa-east-1.amazonaws.com' }
    @{ Area = 'Asia';          Name = 'Tokyo';     Host = 'dynamodb.ap-northeast-1.amazonaws.com' }
    @{ Area = 'Oceania';       Name = 'Sydney';    Host = 'dynamodb.ap-southeast-2.amazonaws.com' }
)

# Average, min, max, jitter (average change between replies) and loss.
function Get-LatencyStats([double[]]$Times, [int]$Sent) {
    if (-not $Times -or $Times.Count -eq 0) { return @{ Avg = $null; Min = $null; Max = $null; Jitter = $null; Loss = 100.0 } }
    $jit = 0.0
    for ($i = 1; $i -lt $Times.Count; $i++) { $jit += [math]::Abs($Times[$i] - $Times[$i - 1]) }
    if ($Times.Count -gt 1) { $jit = $jit / ($Times.Count - 1) }
    $m = $Times | Measure-Object -Average -Minimum -Maximum
    @{ Avg = $m.Average; Min = $m.Minimum; Max = $m.Maximum; Jitter = $jit; Loss = 100.0 * ($Sent - $Times.Count) / [math]::Max(1, $Sent) }
}

function Measure-Ping([string]$Target, [int]$Count) {
    $ping = New-Object System.Net.NetworkInformation.Ping
    $times = New-Object System.Collections.Generic.List[double]
    for ($i = 0; $i -lt $Count; $i++) {
        try { $r = $ping.Send($Target, 1000); if ($r.Status -eq 'Success') { $times.Add($r.RoundtripTime) } } catch { }
        Start-Sleep -Milliseconds 100
    }
    $ping.Dispose()
    Get-LatencyStats $times.ToArray() $Count
}

# Time to open a connection = one round trip, so it works as a ping to servers that don't answer pings.
function Measure-TcpLatency([string]$HostName, [int]$Count) {
    $ip = $null
    try { $ip = [Net.Dns]::GetHostAddresses($HostName) | Where-Object AddressFamily -eq 'InterNetwork' | Select-Object -First 1 } catch { }
    if (-not $ip) { return Get-LatencyStats @() $Count }
    $times = New-Object System.Collections.Generic.List[double]
    for ($i = 0; $i -lt $Count; $i++) {
        $c = New-Object Net.Sockets.TcpClient
        try {
            $sw = [Diagnostics.Stopwatch]::StartNew()
            $ar = $c.BeginConnect($ip, 443, $null, $null)
            if ($ar.AsyncWaitHandle.WaitOne(1500)) { $c.EndConnect($ar); $times.Add($sw.Elapsed.TotalMilliseconds) }
        } catch { } finally { $c.Close() }
        Start-Sleep -Milliseconds 50
    }
    Get-LatencyStats $times.ToArray() $Count
}

# Pings while 4 downloads fill the line, to catch bufferbloat: lag spikes when the
# connection is busy. Stops after 8 seconds or 250 MB, whichever comes first.
function Measure-UnderLoad {
    $download = {
        param($Seconds, $MaxBytes)
        [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
        $bytes = 0; $sw = [Diagnostics.Stopwatch]::StartNew(); $buf = New-Object byte[] 65536
        while ($sw.Elapsed.TotalSeconds -lt $Seconds -and $bytes -lt $MaxBytes) {
            try {
                $req = [Net.HttpWebRequest]::Create('https://speed.cloudflare.com/__down?bytes=25000000')
                $req.Timeout = 5000; $req.ReadWriteTimeout = 5000
                $resp = $req.GetResponse(); $s = $resp.GetResponseStream()
                while ($sw.Elapsed.TotalSeconds -lt $Seconds -and $bytes -lt $MaxBytes -and ($n = $s.Read($buf, 0, $buf.Length)) -gt 0) { $bytes += $n }
                $s.Close(); $resp.Close()
            } catch { break }
        }
        @{ Bytes = $bytes; Seconds = $sw.Elapsed.TotalSeconds }
    }
    $jobs = foreach ($i in 1..4) {
        $ps = [powershell]::Create()
        [void]$ps.AddScript($download.ToString()).AddArgument(8).AddArgument(62MB)
        @{ PS = $ps; Handle = $ps.BeginInvoke() }
    }
    Start-Sleep -Milliseconds 800   # let the downloads get going
    $ping = New-Object System.Net.NetworkInformation.Ping
    $times = New-Object System.Collections.Generic.List[double]
    $sent = 0
    while (@($jobs | Where-Object { -not $_.Handle.IsCompleted }).Count -gt 0) {
        $sent++
        try { $r = $ping.Send('1.1.1.1', 1000); if ($r.Status -eq 'Success') { $times.Add($r.RoundtripTime) } } catch { }
        Start-Sleep -Milliseconds 100
    }
    $ping.Dispose()
    $bytes = 0; $secs = 0.0
    foreach ($j in $jobs) {
        $res = $j.PS.EndInvoke($j.Handle) | Select-Object -First 1
        if ($res) { $bytes += $res.Bytes; $secs = [math]::Max($secs, $res.Seconds) }
        $j.PS.Dispose()
    }
    if ($bytes -lt 1MB) { return $null }
    $stats = Get-LatencyStats $times.ToArray() $sent
    $stats.Mbps = [math]::Round($bytes * 8 / 1e6 / [math]::Max(0.1, $secs - 0.0))
    $stats.MB = [math]::Round($bytes / 1MB)
    $stats
}

function Test-GameConnection {
    $sync.Phase = 'Testing connection'
    $sync.Total = $netRegions.Count + 3
    $sync.Current = 0
    $gw = (Get-NetRoute -DestinationPrefix 0.0.0.0/0 -ErrorAction SilentlyContinue | Sort-Object RouteMetric | Select-Object -First 1).NextHop
    $sync.CurrentName = 'your router'
    $router = $null
    if ($gw) { $router = Measure-Ping $gw 20 }
    $sync.Current++
    $sync.CurrentName = 'the internet'
    $internet = Measure-Ping '1.1.1.1' 40
    $sync.Current++
    $regions = foreach ($r in $netRegions) {
        $sync.CurrentName = $r.Name
        $s = Measure-TcpLatency $r.Host 8
        $s.Name = $r.Name; $s.Area = $r.Area
        $sync.Current++
        $s
    }
    $sync.CurrentName = 'ping under load'
    Write-Log '     Testing ping while the line is busy (about 8 seconds)...'
    $load = $null
    try { $load = Measure-UnderLoad } catch { }
    $sync.Current++
    @{ Time = Get-Date; Router = $router; Internet = $internet; Regions = @($regions); Load = $load
       ExitLag = [bool](Get-Process -Name '*ExitLag*' -ErrorAction SilentlyContinue) }
}

# Waveform-style grade for how much ping rises when the line is busy.
function Get-BloatGrade($Increase) {
    if ($null -eq $Increase) { return '?' }
    if ($Increase -lt 5) { return 'A+' }
    if ($Increase -lt 30) { return 'A' }
    if ($Increase -lt 60) { return 'B' }
    if ($Increase -lt 200) { return 'C' }
    if ($Increase -lt 400) { return 'D' }
    'F'
}

# --- Health checks and system info ----------------------------------------------------------
function Get-SystemReport {
    $ErrorActionPreference = 'Continue'
    $info = New-Object System.Collections.ArrayList
    $checks = New-Object System.Collections.ArrayList
    $addInfo  = { param($Label, $Value) [void]$info.Add(@{ Label = $Label; Value = $Value }) }
    $addCheck = { param($Title, $Status, $Detail) [void]$checks.Add(@{ Title = $Title; Status = $Status; Detail = $Detail }) }

    $os = Get-CimInstance Win32_OperatingSystem
    $cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    & $addInfo 'Windows' ('{0} {1}, build {2}.{3}' -f ($os.Caption -replace '^Microsoft ', ''), $cv.DisplayVersion, $cv.CurrentBuild, $cv.UBR)

    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    & $addInfo 'Processor' ('{0} ({1} cores, {2} threads)' -f $cpu.Name.Trim(), $cpu.NumberOfCores, $cpu.NumberOfLogicalProcessors)

    # Memory and EXPO / XMP
    $mem = @(Get-CimInstance Win32_PhysicalMemory)
    if ($mem) {
        $total = [math]::Round(($mem | Measure-Object Capacity -Sum).Sum / 1GB)
        $speed = ($mem | Measure-Object ConfiguredClockSpeed -Minimum).Minimum
        $type = switch ($mem[0].SMBIOSMemoryType) { 34 { 'DDR5' } 26 { 'DDR4' } default { '' } }
        & $addInfo 'Memory' ('{0} GB {1} at {2} MT/s ({3} sticks)' -f $total, $type, $speed, $mem.Count)
        $jedec = 0
        if ($type -eq 'DDR5') { $jedec = 4800 } elseif ($type -eq 'DDR4') { $jedec = 2666 }
        if ($jedec -and $speed -le $jedec) {
            & $addCheck 'Memory speed' 'warn' "Running at the slow default of $speed MT/s. Turn on EXPO or XMP in your BIOS; it's often the biggest free FPS gain there is."
        } elseif ($jedec) {
            & $addCheck 'Memory speed' 'ok' "Running at $speed MT/s, so EXPO / XMP is on."
        }
    }

    # Graphics
    foreach ($g in @(Get-CimInstance Win32_VideoController | Where-Object { $_.PNPDeviceID -like 'PCI\*' })) {
        $ver = $g.DriverVersion
        if ($g.Name -match 'NVIDIA') { $ver = Format-NvDriverVersion $ver }
        & $addInfo 'Graphics' ('{0} (driver {1})' -f $g.Name, $ver)
        if ($g.Name -match 'Intel\(R\) Arc|Intel Arc') {
            & $addCheck 'Intel Arc graphics' 'info' 'This PC has an Intel Arc GPU. Arc depends heavily on up-to-date drivers for game performance - keep it current with the Intel Arc Control app or from intel.com. RGF21''s driver tweaks are for NVIDIA and AMD, so it leaves Arc''s own settings alone.'
        }
        if ($g.DriverDate) {
            $age = ((Get-Date) - $g.DriverDate).Days
            if ($age -gt 180) { & $addCheck 'Graphics driver' 'warn' ('Your driver is {0} months old. Update it in the NVIDIA App or from your GPU maker''s site.' -f [int]($age / 30)) }
            else { & $addCheck 'Graphics driver' 'ok' ('Recent driver, released {0}.' -f $g.DriverDate.ToString('d MMM yyyy')) }
        }
    }
    $smi = "$env:SystemRoot\System32\nvidia-smi.exe"
    if (Test-Path $smi) {
        $m = [regex]::Match(((& $smi -q -d MEMORY 2>$null) -join "`n"), 'BAR1 Memory Usage\s+Total\s+:\s+(\d+)\s+MiB')
        if ($m.Success) {
            if ([int]$m.Groups[1].Value -gt 256) { & $addCheck 'Resizable BAR' 'ok' 'On. The CPU can reach all of the graphics memory at once.' }
            else { & $addCheck 'Resizable BAR' 'warn' 'Off. Turn on "Above 4G Decoding" and "Re-Size BAR" in your BIOS for a few % more FPS in many games.' }
        }
    }

    # Display
    try {
        Initialize-Native
        $d = [CaliNative]::Display()
        if ($d[0]) {
            & $addInfo 'Display' ('{0} x {1} at {2} Hz' -f $d[0], $d[1], $d[2])
            if ($d[3] -gt $d[2]) { & $addCheck 'Refresh rate' 'warn' ('Your monitor can do {0} Hz but is set to {1} Hz. Change it in Settings > System > Display > Advanced display.' -f $d[3], $d[2]) }
            else { & $addCheck 'Refresh rate' 'ok' ('Running at its maximum of {0} Hz.' -f $d[2]) }
        }
    } catch { }

    # Storage
    $sys = Get-PSDrive -Name $env:SystemDrive.TrimEnd(':')
    $size = ($sys.Used + $sys.Free) / 1GB
    $free = $sys.Free / 1GB
    & $addInfo 'Storage' ('{0} {1:N0} GB free of {2:N0} GB' -f $env:SystemDrive, $free, $size)
    if ($size -gt 0 -and $free / $size -lt 0.15) { & $addCheck 'Disk space' 'warn' ('Only {0:N0} GB free on {1}. Windows and games slow down when the system drive is nearly full.' -f $free, $env:SystemDrive) }
    else { & $addCheck 'Disk space' 'ok' ('{0:N0} GB free on {1}.' -f $free, $env:SystemDrive) }

    # Network
    $nic = Get-PrimaryNic
    if ($nic) {
        $mtu = (Get-NetIPInterface -InterfaceAlias $nic.Name -AddressFamily IPv4 -ErrorAction SilentlyContinue).NlMtu
        & $addInfo 'Network' ('{0}, {1}, MTU {2}' -f $nic.InterfaceDescription, $nic.LinkSpeed, $mtu)
        $ndate = $null
        try { $ndate = [datetime]$nic.DriverDate } catch { }
        if ($nic.DriverProvider -eq 'Microsoft' -or ($ndate -and ((Get-Date) - $ndate).TotalDays -gt 1095)) {
            $year = ''
            if ($ndate) { $year = " from $($ndate.Year)" }
            & $addCheck 'Network driver' 'warn' ("You're on Windows' generic network driver$year. Install the official driver from your motherboard's support page for lower latency and more power-saving options under Network.")
        } else {
            & $addCheck 'Network driver' 'ok' ('Official {0} driver.' -f $nic.DriverProvider)
        }
    }

    # Power plan
    $plan = [regex]::Match((powercfg /getactivescheme), '\((.+)\)').Groups[1].Value
    & $addInfo 'Power plan' $plan
    $cpu0 = @(Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue)[0]
    $dualX3d = [bool]($cpu0 -and [string]$cpu0.Name -match 'X3D' -and [int]$cpu0.NumberOfCores -gt 8)
    if ($dualX3d) {
        # Dual-chiplet Ryzen X3D: AMD's V-Cache driver parks the second chiplet in games, which needs Balanced.
        if ($plan -match 'rgf21|cali|High performance|Ultimate') { & $addCheck 'Power plan' 'warn' "Using $plan. On your dual-chiplet Ryzen X3D, AMD recommends Balanced so games stay on the V-Cache cores (this plan stops that). Turn the RGF21 plan off under Power, or pick Balanced in Windows." }
        else { & $addCheck 'Power plan' 'ok' "Using $plan - right for your Ryzen X3D, AMD's V-Cache driver needs Balanced." }
    }
    elseif ($plan -match 'rgf21|cali|High performance|Ultimate') { & $addCheck 'Power plan' 'ok' "Using $plan." }
    else { & $addCheck 'Power plan' 'warn' "Using $plan. Switch on the RGF21 Ultimate Performance plan under Power for full CPU performance." }

    # Gaming settings
    if ((Get-RegValue 'HKCU:\Software\Microsoft\GameBar' 'AutoGameModeEnabled') -eq 0) { & $addCheck 'Game Mode' 'warn' 'Off. Turn it on under Gaming and GPU.' }
    else { & $addCheck 'Game Mode' 'ok' 'On.' }
    if ((Get-RegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' 'HwSchMode') -eq 1) { & $addCheck 'GPU scheduling' 'warn' 'Hardware-accelerated GPU scheduling is off. Turn it on under Gaming and GPU.' }
    else { & $addCheck 'GPU scheduling' 'ok' 'Hardware-accelerated GPU scheduling is on.' }
    try {
        $dg = Get-CimInstance -Namespace root\Microsoft\Windows\DeviceGuard -ClassName Win32_DeviceGuard -ErrorAction Stop
        if ($dg.VirtualizationBasedSecurityStatus -eq 2) { & $addCheck 'Memory integrity' 'info' 'On. It blocks some kinds of attacks but can cost a few % FPS. It''s your call: Windows Security > Device security > Core isolation.' }
        else { & $addCheck 'Memory integrity' 'ok' 'Off, so it costs no performance.' }
    } catch { }
    if (Test-Path $fortniteIni) {
        $line = Select-String -Path $fortniteIni -Pattern '^LatencyTweak2=(\d)' | Select-Object -First 1
        if ($line) {
            $v = [int]$line.Matches[0].Groups[1].Value
            if ($v -ge 2) { & $addCheck 'Fortnite: NVIDIA Reflex' 'ok' 'On + Boost.' }
            elseif ($v -eq 1) { & $addCheck 'Fortnite: NVIDIA Reflex' 'ok' 'On. On + Boost can shave a little more latency when your GPU is maxed.' }
            else { & $addCheck 'Fortnite: NVIDIA Reflex' 'warn' 'Off. Turn it on in Fortnite: Settings > Video > NVIDIA Reflex Low Latency > On + Boost.' }
        }
    }

    # Timer resolution (only once the service is installed)
    if (Get-Service -Name $timerSvc -ErrorAction SilentlyContinue) {
        $r = Get-TimerNow
        if ($r[2] -and $r[2] -le $r[1] + 0.05) { & $addCheck 'Timer resolution' 'ok' ('{0:0.000} ms, held by the RGF21 Timer Resolution service.' -f $r[2]) }
        else { & $addCheck 'Timer resolution' 'warn' 'The Timer Resolution service is installed but the timer isn''t at its finest step yet. Restart your PC.' }
    }

    # Restart pending
    $pending =(Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') -or
               (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired')
    if ($pending) { & $addCheck 'Windows Update' 'warn' 'Updates are waiting for a restart to finish installing.' }
    else { & $addCheck 'Windows Update' 'ok' 'No restart pending.' }

    @{ Info = @($info); Checks = @($checks); Time = Get-Date }
}

# --- RAM and DNS (23 Nov 2026) --------------------------------------------------------------------
# RAM cleaner: the same Windows call ISLC and Mem Reduct use. NtSetSystemInformation with
# SystemMemoryListInformation (80) and a command: 2 = empty every working set, 3 = write out the
# modified page list, 4 = purge the standby list. Needs SeProfileSingleProcessPrivilege (admins
# have it, disabled until we enable it). The standby list is Windows' cache of files read earlier:
# purging it gives that memory back as free memory, which only matters when free memory runs out.
# Free memory below = Free + Zero page lists (what ISLC calls "free"), not "Available".
$rgfMemCs = @'
using System;
using System.Runtime.InteropServices;
public static class RgfMem {
    [StructLayout(LayoutKind.Sequential)] struct LUID { public uint Low; public int High; }
    [StructLayout(LayoutKind.Sequential)] struct TP { public uint Count; public LUID Luid; public uint Attr; }
    [StructLayout(LayoutKind.Sequential)] struct MSX { public uint Length; public uint Load; public ulong TotalPhys; public ulong AvailPhys; public ulong TotalPage; public ulong AvailPage; public ulong TotalVirt; public ulong AvailVirt; public ulong AvailExt; }
    [DllImport("advapi32.dll", SetLastError = true)] static extern bool OpenProcessToken(IntPtr process, uint access, out IntPtr token);
    [DllImport("advapi32.dll", SetLastError = true, CharSet = CharSet.Unicode)] static extern bool LookupPrivilegeValue(string system, string name, out LUID luid);
    [DllImport("advapi32.dll", SetLastError = true)] static extern bool AdjustTokenPrivileges(IntPtr token, bool disableAll, ref TP state, uint len, IntPtr prev, IntPtr retLen);
    [DllImport("kernel32.dll")] static extern IntPtr GetCurrentProcess();
    [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", SetLastError = true)] static extern bool GlobalMemoryStatusEx(ref MSX m);
    [DllImport("ntdll.dll")] static extern int NtQuerySystemInformation(int cls, IntPtr buf, int len, out int retLen);
    [DllImport("ntdll.dll")] static extern int NtSetSystemInformation(int cls, ref int cmd, int len);

    public static bool EnablePrivilege(string name) {
        IntPtr token;
        if (!OpenProcessToken(GetCurrentProcess(), 0x28, out token)) return false;
        try {
            TP tp = new TP(); tp.Count = 1; tp.Attr = 2;
            if (!LookupPrivilegeValue(null, name, out tp.Luid)) return false;
            if (!AdjustTokenPrivileges(token, false, ref tp, 0, IntPtr.Zero, IntPtr.Zero)) return false;
            return Marshal.GetLastWin32Error() == 0;
        } finally { CloseHandle(token); }
    }

    // Bytes: total, available, free (free + zero lists), standby, modified, load %. -1 = unknown.
    public static long[] Read() {
        long[] r = new long[] { -1, -1, -1, -1, -1, -1 };
        MSX m = new MSX(); m.Length = (uint)Marshal.SizeOf(typeof(MSX));
        if (GlobalMemoryStatusEx(ref m)) { r[0] = (long)m.TotalPhys; r[1] = (long)m.AvailPhys; r[5] = m.Load; }
        int n = IntPtr.Size, size = 22 * n, got;
        IntPtr buf = Marshal.AllocHGlobal(size);
        try {
            if (NtQuerySystemInformation(80, buf, size, out got) == 0) {
                long page = Environment.SystemPageSize;
                long zero = Marshal.ReadIntPtr(buf, 0).ToInt64(), free = Marshal.ReadIntPtr(buf, n).ToInt64();
                long modified = Marshal.ReadIntPtr(buf, 2 * n).ToInt64();
                long standby = 0;
                for (int i = 0; i < 8; i++) standby += Marshal.ReadIntPtr(buf, (5 + i) * n).ToInt64();
                r[2] = (zero + free) * page; r[3] = standby * page; r[4] = modified * page;
            }
        } finally { Marshal.FreeHGlobal(buf); }
        return r;
    }

    // 2 = empty working sets, 3 = flush the modified list, 4 = purge the standby list. Returns NTSTATUS.
    public static int Command(int cmd) { int c = cmd; return NtSetSystemInformation(80, ref c, 4); }
}
'@
function Initialize-RgfMemNative { if (-not ('RgfMem' -as [type])) { if (Get-Command Add-RgfType -ErrorAction SilentlyContinue) { Add-RgfType $rgfMemCs 'RgfMem' } else { Add-Type -TypeDefinition $rgfMemCs } } }

# RAM numbers in MB. Lists = $false when Windows didn't give the free/standby split (no privilege).
function Get-RgfMemInfo {
    Initialize-RgfMemNative
    [void][RgfMem]::EnablePrivilege('SeProfileSingleProcessPrivilege')
    $v = [RgfMem]::Read()
    $mb = { param($b) if ($b -lt 0) { -1 } else { [long][math]::Round($b / 1MB) } }
    $i = @{ TotalMB = (& $mb $v[0]); AvailMB = (& $mb $v[1]); FreeMB = (& $mb $v[2]); StandbyMB = (& $mb $v[3]); ModifiedMB = (& $mb $v[4]); Load = [int]$v[5]; Lists = ($v[3] -ge 0) }
    $i.InUseMB = [math]::Max(0, $i.TotalMB - $i.AvailMB)
    if (-not $i.Lists) { $i.FreeMB = $i.AvailMB }
    $i
}

# One clean. Standby list always; the modified list and working sets only when asked (advanced).
function Invoke-RgfMemClean([bool]$Modified = $false, [bool]$WorkingSets = $false) {
    Initialize-RgfMemNative
    if (-not [RgfMem]::EnablePrivilege('SeProfileSingleProcessPrivilege')) { throw 'Windows didn''t give RGF21 the right to clean memory (run it as administrator).' }
    [void][RgfMem]::EnablePrivilege('SeIncreaseQuotaPrivilege')
    $before = Get-RgfMemInfo
    $steps = @()
    if ($WorkingSets) { $steps += , @(2, 'working sets') }
    if ($Modified) { $steps += , @(3, 'modified list') }
    $steps += , @(4, 'standby list')
    foreach ($s in $steps) {
        $st = [RgfMem]::Command([int]$s[0])
        if ($st -ne 0) { throw ('Windows refused to clean the {0} (status 0x{1:X8}).' -f $s[1], $st) }
    }
    Start-Sleep -Milliseconds 300
    $after = Get-RgfMemInfo
    @{ Before = $before; After = $after; FreedMB = [math]::Max(0, $after.FreeMB - $before.FreeMB); Modified = $Modified; WorkingSets = $WorkingSets; Time = Get-Date }
}

# Automatic cleaning (Premium installs it, see the Premium pack): a tiny Windows service. Turning
# it off and reading its state are free, so it can always be removed, Premium or not.
$rgfMemSvc = 'RGF21MemoryCleaner'
$rgfMemExe = Join-Path $env:ProgramFiles 'cali tweaks\RGF21MemoryCleaner.exe'
$rgfMemKey = 'HKLM:\SOFTWARE\RGF21\MemoryCleaner'
function Get-RgfMemAutoState {
    $svc = Get-Service -Name $rgfMemSvc -ErrorAction SilentlyContinue
    $s = @{ Installed = [bool]$svc; Running = ($svc -and $svc.Status -eq 'Running'); FreeBelowMB = 1024; StandbyAboveMB = 1024; IntervalSec = 5; CooldownSec = 30; Cleans = 0; LastClean = ''; LastFreedMB = 0 }
    if (Test-Path -LiteralPath $rgfMemKey) {
        $p = Get-ItemProperty -LiteralPath $rgfMemKey -ErrorAction SilentlyContinue
        foreach ($n in 'FreeBelowMB', 'StandbyAboveMB', 'IntervalSec', 'CooldownSec', 'Cleans', 'LastFreedMB') { if ($null -ne $p.$n) { $s[$n] = [int]$p.$n } }
        if ($p.LastClean) { $s.LastClean = [string]$p.LastClean }
    }
    $s
}
function Uninstall-RgfMemAuto {
    $svc = Get-Service -Name $rgfMemSvc -ErrorAction SilentlyContinue
    if ($svc) {
        Stop-Service -Name $rgfMemSvc -Force -NoWait -ErrorAction SilentlyContinue
        for ($i = 0; $i -lt 20 -and (Get-Service -Name $rgfMemSvc -ErrorAction SilentlyContinue).Status -ne 'Stopped'; $i++) { Start-Sleep -Milliseconds 250 }
        $procId = (Get-CimInstance Win32_Service -Filter "Name='$rgfMemSvc'" -ErrorAction SilentlyContinue).ProcessId
        if ($procId) { Stop-Process -Id $procId -Force -ErrorAction SilentlyContinue }
        $ErrorActionPreference = 'Continue'
        sc.exe delete $rgfMemSvc | Out-Null
        $ErrorActionPreference = 'Stop'
    }
    for ($i = 0; $i -lt 10 -and (Test-Path -LiteralPath $rgfMemExe); $i++) {
        Remove-Item -LiteralPath $rgfMemExe -Force -ErrorAction SilentlyContinue
        if (Test-Path -LiteralPath $rgfMemExe) { Start-Sleep -Milliseconds 300 }
    }
    if (Test-Path -LiteralPath $rgfMemKey) { Remove-Item -LiteralPath $rgfMemKey -Recurse -Force -ErrorAction SilentlyContinue }
    $dir = Split-Path $rgfMemExe
    if ((Test-Path -LiteralPath $dir) -and -not @(Get-ChildItem -LiteralPath $dir -Force -ErrorAction SilentlyContinue).Count) { Remove-Item -LiteralPath $dir -Force -ErrorAction SilentlyContinue }
    if (Get-Service -Name $rgfMemSvc -ErrorAction SilentlyContinue) { throw 'The memory cleaner service is still there (Windows removes it after a restart).' }
}

# DNS picker. V4/V6 = resolver addresses; Doh = its DNS-over-HTTPS template (Windows 11).
$rgfDnsList = @(
    @{ Id = 'auto';         Name = 'Automatic';                   V4 = @();                                  V6 = @();                                                    Doh = '';                                              Note = 'The Windows default: the DNS your router or provider hands out.' }
    @{ Id = 'cloudflare';   Name = 'Cloudflare';                  V4 = @('1.1.1.1', '1.0.0.1');               V6 = @('2606:4700:4700::1111', '2606:4700:4700::1001');      Doh = 'https://cloudflare-dns.com/dns-query';          Note = 'Usually the fastest. Doesn''t sell or keep your lookups.' }
    @{ Id = 'cloudflare-mw'; Name = 'Cloudflare (blocks malware)'; V4 = @('1.1.1.2', '1.0.0.2');              V6 = @('2606:4700:4700::1112', '2606:4700:4700::1002');      Doh = 'https://security.cloudflare-dns.com/dns-query'; Note = 'Cloudflare, plus known malware and phishing sites don''t load.' }
    @{ Id = 'google';       Name = 'Google';                      V4 = @('8.8.8.8', '8.8.4.4');               V6 = @('2001:4860:4860::8888', '2001:4860:4860::8844');      Doh = 'https://dns.google/dns-query';                  Note = 'Fast and reliable everywhere.' }
    @{ Id = 'quad9';        Name = 'Quad9';                       V4 = @('9.9.9.9', '149.112.112.112');       V6 = @('2620:fe::fe', '2620:fe::9');                         Doh = 'https://dns.quad9.net/dns-query';               Note = 'Swiss non-profit. Blocks known malware sites.' }
    @{ Id = 'adguard';      Name = 'AdGuard';                     V4 = @('94.140.14.14', '94.140.15.15');     V6 = @('2a10:50c0::ad1:ff', '2a10:50c0::ad2:ff');            Doh = 'https://dns.adguard-dns.com/dns-query';         Note = 'Blocks ads and trackers on every app and site.' }
    @{ Id = 'opendns';      Name = 'OpenDNS';                     V4 = @('208.67.222.222', '208.67.220.220'); V6 = @('2620:119:35::35', '2620:119:53::53');                Doh = 'https://doh.opendns.com/dns-query';             Note = 'Cisco. Blocks phishing sites.' }
)
$rgfDnsKey = 'HKLM:\SOFTWARE\RGF21\Dns'
$rgfDnsVpn = 'ExitLag|WireGuard|Wintun|TAP-|OpenVPN|VPN|Tailscale|ZeroTier|Radmin|Hamachi|NordLynx|Mullvad|Proton|Hyper-V|vEthernet|VirtualBox|VMware|Npcap|Loopback|Bluetooth|Teredo|Kernel Debug'
function Get-RgfDnsProvider([string]$Id) { $rgfDnsList | Where-Object { $_.Id -eq $Id } | Select-Object -First 1 }
function Test-RgfDohSupported { ([Environment]::OSVersion.Version.Build -ge 22000) -and [bool](Get-Command Add-DnsClientDohServerAddress -ErrorAction SilentlyContinue) }

# Static resolvers typed on an adapter (empty = automatic / from the router).
function Get-RgfDnsStatic([string]$Guid, [int]$Family) {
    $k = $(if ($Family -eq 6) { 'Tcpip6' } else { 'Tcpip' })
    $v = Get-RegValue "HKLM:\SYSTEM\CurrentControlSet\Services\$k\Parameters\Interfaces\$Guid" 'NameServer'
    @(([string]$v) -split '[,\s]+' | Where-Object { $_ })
}

# Connected adapters. Default = picked unless it looks like a VPN or virtual adapter (ExitLag, WireGuard...).
function Get-RgfDnsAdapters {
    @(Get-NetAdapter -ErrorAction SilentlyContinue | Where-Object { $_.Status -eq 'Up' } | Sort-Object ifIndex | ForEach-Object {
        $a = $_
        $guid = [string]$a.InterfaceGuid
        $now4 = @((Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue).ServerAddresses)
        $now6 = @((Get-DnsClientServerAddress -InterfaceIndex $a.ifIndex -AddressFamily IPv6 -ErrorAction SilentlyContinue).ServerAddresses | Where-Object { $_ -notlike 'fec0:*' })
        $virtual = (-not $a.HardwareInterface) -or ("$($a.Name) $($a.InterfaceDescription)" -match $rgfDnsVpn)
        @{ Guid = $guid; Index = [int]$a.ifIndex; Name = [string]$a.Name; Desc = [string]$a.InterfaceDescription; Virtual = [bool]$virtual
           Default = -not $virtual; Now4 = $now4; Now6 = $now6; Static4 = @(Get-RgfDnsStatic $guid 4); Static6 = @(Get-RgfDnsStatic $guid 6) }
    })
}

# Which provider an adapter uses now: provider Id, 'auto' or 'custom'.
function Get-RgfDnsCurrent($Adapter) {
    if (-not @($Adapter.Static4).Count -and -not @($Adapter.Static6).Count) { return 'auto' }
    foreach ($p in $rgfDnsList) { if ($p.V4.Count -and @($Adapter.Static4).Count -and $p.V4 -contains @($Adapter.Static4)[0]) { return $p.Id } }
    'custom'
}

function Read-RgfDnsBackup {
    $j = Get-RegValue $rgfDnsKey 'Before'
    if (-not $j) { return @{ Adapters = @{}; DohServers = @{} } }
    $o = ([string]$j) | ConvertFrom-Json
    $b = @{ Adapters = @{}; DohServers = @{} }
    foreach ($p in @($o.Adapters.PSObject.Properties)) {
        $b.Adapters[$p.Name] = @{ Name = [string]$p.Value.Name; Static4 = @($p.Value.Static4 | Where-Object { $_ }); Static6 = @($p.Value.Static6 | Where-Object { $_ }); Doh = @{} }
        foreach ($d in @($p.Value.Doh.PSObject.Properties)) { $b.Adapters[$p.Name].Doh[$d.Name] = $d.Value }
    }
    foreach ($p in @($o.DohServers.PSObject.Properties)) { $b.DohServers[$p.Name] = $p.Value }
    $b
}
function Save-RgfDnsBackup($Backup) {
    if (-not $Backup.Adapters.Count -and -not $Backup.DohServers.Count) {
        if (Test-Path -LiteralPath $rgfDnsKey) { Remove-Item -LiteralPath $rgfDnsKey -Recurse -Force -ErrorAction SilentlyContinue }
        return
    }
    Set-RegValue $rgfDnsKey 'Before' ($Backup | ConvertTo-Json -Depth 6 -Compress) 'String'
}
function Test-RgfDnsBackup { [bool](Get-RegValue $rgfDnsKey 'Before') }

function Get-RgfDohRoot([string]$Guid) { "HKLM:\SYSTEM\CurrentControlSet\Services\Dnscache\InterfaceSpecificParameters\$Guid\DohInterfaceSettings" }
# Every known provider address RGF21 could have marked on this adapter.
function Get-RgfDohKnownIps { @($rgfDnsList | ForEach-Object { @($_.V4) + @($_.V6) } | Where-Object { $_ }) }

# Changes DNS on the given adapters. The first change saves exactly what each adapter had.
function Set-RgfDns([string]$ProviderId, [string[]]$Guids, [bool]$Doh) {
    $p = Get-RgfDnsProvider $ProviderId
    if (-not $p) { throw "Unknown DNS choice: $ProviderId" }
    $all = @(Get-RgfDnsAdapters)
    $list = @($all | Where-Object { @($Guids) -contains $_.Guid })
    if (-not $list) { throw 'No connected network adapter was picked.' }
    $useDoh = $Doh -and $p.Doh -and (Test-RgfDohSupported)
    $b = Read-RgfDnsBackup
    $known = Get-RgfDohKnownIps
    foreach ($a in $list) {
        if (-not $b.Adapters.ContainsKey($a.Guid)) {
            $saved = @{ Name = $a.Name; Static4 = @($a.Static4); Static6 = @($a.Static6); Doh = @{} }
            foreach ($fam in 'Doh', 'Doh6') {
                foreach ($ip in $known) {
                    $k = "$(Get-RgfDohRoot $a.Guid)\$fam\$ip"
                    if (Test-Path -LiteralPath $k) { $saved.Doh["$fam\$ip"] = [string](Get-RegValue $k 'DohFlags') }
                }
            }
            $b.Adapters[$a.Guid] = $saved
        }
    }
    if ($useDoh) {
        foreach ($ip in @($p.V4) + @($p.V6)) {
            if (-not (Get-DnsClientDohServerAddress -ServerAddress $ip -ErrorAction SilentlyContinue)) {
                Add-DnsClientDohServerAddress -ServerAddress $ip -DohTemplate $p.Doh -AllowFallbackToUdp $true -AutoUpgrade $false -ErrorAction Stop | Out-Null
                $b.DohServers[$ip] = 'added'
            }
        }
    }
    Save-RgfDnsBackup $b
    foreach ($a in $list) {
        Write-Log ("     {0}: {1}" -f $a.Name, $p.Name)
        foreach ($fam in 'Doh', 'Doh6') {
            foreach ($ip in $known) {
                $k = "$(Get-RgfDohRoot $a.Guid)\$fam\$ip"
                if (Test-Path -LiteralPath $k) { Remove-Item -LiteralPath $k -Recurse -Force -ErrorAction SilentlyContinue }
            }
        }
        if ($p.Id -eq 'auto') {
            Set-DnsClientServerAddress -InterfaceIndex $a.Index -ResetServerAddresses -ErrorAction Stop
            continue
        }
        $v6On = $false
        try { $v6On = [bool](Get-NetAdapterBinding -Name $a.Name -ComponentID ms_tcpip6 -ErrorAction Stop).Enabled } catch { }
        $servers = @($p.V4)
        if ($v6On) { $servers += @($p.V6) }
        Set-DnsClientServerAddress -InterfaceIndex $a.Index -ServerAddresses $servers -ErrorAction Stop
        if ($useDoh) {
            # DohFlags 5 = template from the Windows list (1) + fall back to normal DNS if it fails (4).
            foreach ($ip in $p.V4) { $k = "$(Get-RgfDohRoot $a.Guid)\Doh\$ip"; Set-RegValue $k 'DohFlags' 5 'QWord' }
            if ($v6On) { foreach ($ip in $p.V6) { $k = "$(Get-RgfDohRoot $a.Guid)\Doh6\$ip"; Set-RegValue $k 'DohFlags' 5 'QWord' } }
            Set-DnsClientServerAddress -InterfaceIndex $a.Index -ServerAddresses $servers -ErrorAction Stop   # makes Windows read the switch again
        }
    }
    if ($p.Id -eq 'auto') {
        # Back on automatic: adapters that were automatic before need no backup any more.
        foreach ($a in $list) {
            $s = $b.Adapters[$a.Guid]
            if ($s -and -not @($s.Static4).Count -and -not @($s.Static6).Count -and -not $s.Doh.Count) { $b.Adapters.Remove($a.Guid) }
        }
        if (-not $b.Adapters.Count) {
            foreach ($ip in @($b.DohServers.Keys)) { if ($b.DohServers[$ip] -eq 'added') { Remove-DnsClientDohServerAddress -ServerAddress $ip -ErrorAction SilentlyContinue } }
            $b.DohServers = @{}
        }
        Save-RgfDnsBackup $b
    }
    Clear-DnsClientCache -ErrorAction SilentlyContinue
}

# Puts every adapter RGF21 changed back to exactly what it had, and removes what RGF21 added.
function Restore-RgfDns {
    $b = Read-RgfDnsBackup
    if (-not $b.Adapters.Count -and -not $b.DohServers.Count) { Write-Log 'Nothing to put back: RGF21 hasn''t changed your DNS.'; return 0 }
    $byGuid = @{}
    foreach ($a in @(Get-NetAdapter -IncludeHidden -ErrorAction SilentlyContinue)) { $byGuid[[string]$a.InterfaceGuid] = $a }
    $known = Get-RgfDohKnownIps
    $done = 0; $left = @{}
    foreach ($guid in @($b.Adapters.Keys)) {
        $s = $b.Adapters[$guid]
        $a = $byGuid[$guid]
        if (-not $a) { Write-Log ("     {0}: not on this PC any more, skipped." -f $s.Name); continue }
        try {
            foreach ($fam in 'Doh', 'Doh6') {
                foreach ($ip in $known) {
                    $k = "$(Get-RgfDohRoot $guid)\$fam\$ip"
                    if ($s.Doh.ContainsKey("$fam\$ip")) { if ("$($s.Doh["$fam\$ip"])" -match '^\d+$') { Set-RegValue $k 'DohFlags' ([long]$s.Doh["$fam\$ip"]) 'QWord' } }
                    elseif (Test-Path -LiteralPath $k) { Remove-Item -LiteralPath $k -Recurse -Force -ErrorAction SilentlyContinue }
                }
            }
            Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ResetServerAddresses -ErrorAction Stop
            $servers = @($s.Static4) + @($s.Static6)
            if ($servers.Count) { Set-DnsClientServerAddress -InterfaceIndex $a.ifIndex -ServerAddresses $servers -ErrorAction Stop }
            $txt = $(if ($servers.Count) { $servers -join ', ' } else { 'automatic' })
            Write-Log ("     {0}: back to {1}" -f $s.Name, $txt)
            $done++
        } catch {
            Write-Log ("     FAILED {0}: {1}" -f $s.Name, $_.Exception.Message)
            $left[$guid] = $s
        }
    }
    foreach ($ip in @($b.DohServers.Keys)) {
        if ($b.DohServers[$ip] -eq 'added') { Remove-DnsClientDohServerAddress -ServerAddress $ip -ErrorAction SilentlyContinue }
    }
    Save-RgfDnsBackup @{ Adapters = $left; DohServers = @{} }
    Clear-DnsClientCache -ErrorAction SilentlyContinue
    if ($left.Count) { Write-Log ('FAILED to put back {0} adapter(s). Restart the PC and try again.' -f $left.Count) }
    elseif ($done) { Write-Log ('Done. {0} adapter(s) back to their old DNS.' -f $done) }
    $done
}

# One DNS question over UDP; returns milliseconds or $null (no answer in 1.5 s).
function Measure-RgfDnsQuery([Net.Sockets.UdpClient]$Udp, [Net.IPEndPoint]$Ep, [string]$Name) {
    $id = Get-Random -Minimum 1 -Maximum 65535
    $q = New-Object System.Collections.Generic.List[byte]
    $q.AddRange([byte[]]@([byte]($id -shr 8), [byte]($id -band 255), 1, 0, 0, 1, 0, 0, 0, 0, 0, 0))
    foreach ($label in $Name.Split('.')) { $q.Add([byte]$label.Length); $q.AddRange([Text.Encoding]::ASCII.GetBytes($label)) }
    $q.AddRange([byte[]]@(0, 0, 1, 0, 1))
    $bytes = $q.ToArray()
    $sw = [Diagnostics.Stopwatch]::StartNew()
    [void]$Udp.Send($bytes, $bytes.Length, $Ep)
    $from = New-Object Net.IPEndPoint ([Net.IPAddress]::Any, 0)
    while ($sw.ElapsedMilliseconds -lt 1500) {
        try { $r = $Udp.Receive([ref]$from) } catch { return $null }
        if ($r.Length -ge 2 -and $r[0] -eq [byte]($id -shr 8) -and $r[1] -eq [byte]($id -band 255)) { return [math]::Round($sw.Elapsed.TotalMilliseconds, 1) }
    }
    $null
}
function Measure-RgfDnsServer([string]$Ip) {
    $names = 'www.google.com', 'discord.com', 'www.youtube.com', 'www.epicgames.com', 'steamcommunity.com'
    $times = New-Object System.Collections.Generic.List[double]
    $sent = 0
    $udp = New-Object Net.Sockets.UdpClient ([Net.Sockets.AddressFamily]::InterNetwork)
    try {
        $udp.Client.ReceiveTimeout = 1500
        $ep = New-Object Net.IPEndPoint ([Net.IPAddress]::Parse($Ip), 53)
        foreach ($round in 1..3) {
            foreach ($n in $names) {
                $sent++
                $ms = Measure-RgfDnsQuery $udp $ep $n
                if ($null -ne $ms) { $times.Add($ms) }
                if ($sent -ge 3 -and $times.Count -eq 0) { break }   # no answer at all: blocked or offline
            }
            if ($sent -ge 3 -and $times.Count -eq 0) { break }
        }
    } finally { $udp.Close() }
    $med = $null
    if ($times.Count) { $s = @($times | Sort-Object); $med = [math]::Round($s[[int][math]::Floor(($s.Count - 1) / 2)], 1) }
    @{ Ip = $Ip; Median = $med; Answered = $times.Count; Sent = $sent }
}

# Speed test: every provider's first address plus what the PC uses now.
function Test-RgfDnsSpeed {
    $rows = @()
    $cur = @(Get-RgfDnsAdapters | Where-Object { $_.Default } | ForEach-Object { @($_.Now4) } | Where-Object { $_ -match '^\d+\.\d+\.\d+\.\d+$' } | Select-Object -Unique -First 2)
    foreach ($ip in $cur) {
        $m = Measure-RgfDnsServer $ip
        $isProv = @($rgfDnsList | Where-Object { $_.V4 -contains $ip }).Count -gt 0
        if (-not $isProv) { $rows += @{ Id = 'current'; Name = "Your current DNS ($ip)"; Ip = $ip; Median = $m.Median; Answered = $m.Answered; Sent = $m.Sent } }
    }
    foreach ($p in $rgfDnsList) {
        if (-not $p.V4.Count) { continue }
        $m = Measure-RgfDnsServer $p.V4[0]
        $rows += @{ Id = $p.Id; Name = $p.Name; Ip = $p.V4[0]; Median = $m.Median; Answered = $m.Answered; Sent = $m.Sent }
    }
    $best = @($rows | Where-Object { $_.Id -ne 'current' -and $null -ne $_.Median } | Sort-Object { $_.Median }) | Select-Object -First 1
    @{ Rows = $rows; Best = $(if ($best) { $best.Id } else { '' }); Time = Get-Date }
}

# Free actions (the app calls this from its background job; $true = handled).
function Invoke-FreeAction([string]$Id) {
    if ($Id -like 'mem-clean*') {
        $parts = $Id.Split('|')
        $mod = ($parts.Count -gt 1 -and $parts[1] -eq '1'); $ws = ($parts.Count -gt 2 -and $parts[2] -eq '1')
        Write-Log 'Cleaning RAM...'
        $r = Invoke-RgfMemClean $mod $ws
        $sync.PackData['MemClean'] = $r
        $sync.PackData['MemInfo'] = $r.After
        Write-Log ('Done. Freed {0:N0} MB. Free memory now {1:N0} MB of {2:N0} MB.' -f $r.FreedMB, $r.After.FreeMB, $r.After.TotalMB)
        return $true
    }
    if ($Id -like 'mem-auto-on|*') {
        if (-not (Get-Command Install-RgfMemCleaner -ErrorAction SilentlyContinue)) { Write-Log 'Skipped: automatic RAM cleaning is a Premium feature and Premium isn''t loaded.'; return $true }
        $parts = $Id.Split('|')
        Install-RgfMemCleaner ([int]$parts[1]) ([int]$parts[2])
        $sync.PackData['MemAuto'] = Get-RgfMemAutoState
        return $true
    }
    if ($Id -eq 'mem-auto-off') {
        Write-Log 'Turning automatic RAM cleaning off...'
        Uninstall-RgfMemAuto
        $sync.PackData['MemAuto'] = Get-RgfMemAutoState
        Write-Log 'Automatic RAM cleaning is off and removed.'
        return $true
    }
    if ($Id -like 'dns-set|*') {
        $parts = $Id.Split('|')
        $p = Get-RgfDnsProvider $parts[1]
        Write-Log "Changing DNS to $($p.Name)..."
        Set-RgfDns $parts[1] @($parts[3].Split(',') | Where-Object { $_ }) ($parts[2] -eq '1')
        $sync.PackData['DnsAdapters'] = @(Get-RgfDnsAdapters)
        $enc = ''
        if ($parts[2] -eq '1' -and $p.Doh -and (Test-RgfDohSupported)) { $enc = ', encrypted when possible' }
        Write-Log ("Done. DNS is now {0}{1}. DNS cache cleared." -f $p.Name, $enc)
        return $true
    }
    if ($Id -eq 'dns-restore') {
        Write-Log 'Putting your old DNS back...'
        $null = Restore-RgfDns
        $sync.PackData['DnsAdapters'] = @(Get-RgfDnsAdapters)
        return $true
    }
    if ($Id -eq 'dns-test') {
        Write-Log 'Testing DNS speed...'
        $r = Test-RgfDnsSpeed
        $sync.PackData['DnsTest'] = $r
        $b = Get-RgfDnsProvider $r.Best
        $row = $r.Rows | Where-Object { $_.Id -eq $r.Best } | Select-Object -First 1
        if ($b -and $row) { Write-Log ('Done. Fastest: {0} at {1:N0} ms.' -f $b.Name, $row.Median) } else { Write-Log 'Done, but no DNS server answered. Check your connection.' }
        return $true
    }
    $false
}
# END rgf21-ram-dns

# >>> gpuclean free (app 4.4.2, 23 Nov 2026)
# --- Clean GPU driver install (app 4.4.2 page "Clean driver install") -------------------------
# Free part: what the page shows (each graphics card, its driver, the newest NVIDIA driver), the
# NVIDIA clean install (newest Game Ready driver, display driver only, NVIDIA's own -clean), the
# official DDU and NVCleanstall downloads for doing it by hand, and turning Windows' driver
# updates back on. The automatic remove-then-reinstall (DDU silent + install) is Premium and lives
# in the Premium pack; it calls the helpers below. Nothing is bundled: DDU (Wagnardsoft, MIT) and
# the drivers come from their makers' own servers and only run when Windows says the file is
# validly signed by that maker. Nothing on the PC changes before every download has passed.
$gcWork      = Join-Path $env:TEMP 'rgf21-gpuclean'
$gcStateDir  = Join-Path $env:ProgramData 'RGF21'
$gcWuState   = Join-Path $gcStateDir 'gpu-wu-block.json'   # the values RGF21 changed, to put back
$gcLastGpu   = Join-Path $gcStateDir 'gpu-last.json'       # the card's name before its driver was removed
$gcDduPinned = '18.1.6.3'
$gcNvcsKey   = '{B422A5B9-1671-4E8B-BD8B-1E76A2ABFF57}}_is1'   # NVCleanstall's uninstall key (winget manifest)
# While drivers are swapped Windows Update must not slip its own driver in: the "no drivers with
# quality updates" policy plus Device installation settings = never get drivers from Windows Update.
$gcWuValues  = @(
    @{ P = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'; N = 'ExcludeWUDriversInQualityUpdate'; V = 1 }
    @{ P = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching'; N = 'SearchOrderConfig'; V = 0 }
)

# An expected stop (no internet, card not supported...): shown to the person, not sent as a bug.
function Stop-Gc([string]$Why) { throw "gc: $Why" }

# $null when the file is validly signed by that company, otherwise why not.
function Get-GcSignerProblem([string]$Path, [string]$Org) {
    try { $sig = Get-AuthenticodeSignature -LiteralPath $Path -ErrorAction Stop } catch { return "its signature could not be read ($($_.Exception.Message))" }
    if ($sig.Status -ne 'Valid') { return "its signature is $($sig.Status), not Valid" }
    $subj = [string]$sig.SignerCertificate.Subject
    if ($subj -notmatch ('(^|,\s*)O="?' + [regex]::Escape($Org))) { return "it is signed by '$subj', not by $Org" }
    $null
}

# HTTPS only (also for redirects), only from the expected host.
function Save-GcDownload([string]$Url, [string]$File, [string]$HostRe) {
    $u = [uri]$Url
    if ($u.Scheme -ne 'https' -or $u.Host -notmatch $HostRe) { Stop-Gc "unexpected download link '$Url'. Nothing was changed." }
    New-Item -ItemType Directory -Force -Path (Split-Path $File) | Out-Null
    Remove-Item -LiteralPath $File -Force -ErrorAction SilentlyContinue
    $pp = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
    [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    try {
        if (Test-Path $curl) {
            & $curl -L -s -f --proto '=https' --proto-redir '=https' --max-time 1800 -o $File $Url
            if ($LASTEXITCODE -ne 0) { Stop-Gc "the download failed (no internet? curl code $LASTEXITCODE). Nothing was changed." }
        } else { Invoke-WebRequest -Uri $Url -OutFile $File -UseBasicParsing -TimeoutSec 1800 }
    } catch {
        if ("$($_.Exception.Message)" -like 'gc:*') { throw }
        Stop-Gc "the download failed ($($_.Exception.Message)). Nothing was changed."
    } finally { $ProgressPreference = $pp }
    if (-not (Test-Path -LiteralPath $File) -or (Get-Item -LiteralPath $File).Length -lt 100KB) { Stop-Gc 'the download was incomplete. Nothing was changed.' }
}

# Every real graphics card (PCI). Vendor comes from the PCI vendor id, so a card that is on
# "Microsoft Basic Display Adapter" (driver removed) is still recognised.
function Get-GcGpus {
    @(Get-CimInstance Win32_VideoController -ErrorAction SilentlyContinue | Where-Object { "$($_.PNPDeviceID)" -like 'PCI\*' } | ForEach-Object {
        $pnp = [string]$_.PNPDeviceID
        $ven = ''; if ($pnp -match 'VEN_([0-9A-Fa-f]{4})') { $ven = $Matches[1].ToUpper() }
        $dev = ''; if ($pnp -match 'DEV_([0-9A-Fa-f]{4})') { $dev = $Matches[1].ToUpper() }
        $vendor = switch ($ven) { '10DE' { 'NVIDIA' } '1002' { 'AMD' } '8086' { 'Intel' } default { '' } }
        $name = [string]$_.Name
        $basic = $name -match 'Basic Display|Basic Render'
        $ver = [string]$_.DriverVersion
        if ($vendor -eq 'NVIDIA' -and -not $basic) { $ver = Format-NvDriverVersion $ver }
        $date = $null; try { if ($_.DriverDate) { $date = ([datetime]$_.DriverDate).ToString('d MMM yyyy') } } catch { }
        # Intel discrete cards (Arc A/B desktop cards); the Arc in Core Ultra laptops is built into the CPU.
        $discrete = switch ($vendor) { 'NVIDIA' { $true } 'AMD' { $name -match '(?i)\bRX\b|Radeon Pro|Radeon VII|FirePro' } 'Intel' { $name -match '(?i)Arc.*\b[AB]\d{3}' } default { $false } }
        @{ Vendor = $vendor; Name = $name; Dev = $dev; Pnp = $pnp; Basic = [bool]$basic; Version = $ver; Date = $date; Discrete = [bool]$discrete }
    })
}

function Test-GcVirtual {
    $cs = Get-CimInstance Win32_ComputerSystem -ErrorAction SilentlyContinue
    "$($cs.Manufacturer) $($cs.Model)" -match '(?i)virtual|vmware|qemu|kvm|innotek|xen|parallels|hyper-v'
}

# Laptop = the case says so (a desktop on a UPS also has a "battery").
function Test-GcLaptop {
    $nb = @(8, 9, 10, 11, 12, 14, 18, 21, 30, 31, 32)
    [bool](@((Get-CimInstance Win32_SystemEnclosure -ErrorAction SilentlyContinue).ChassisTypes) | Where-Object { $nb -contains [int]$_ })
}

function Save-GcLastGpu($Gpu) {
    if (-not $Gpu -or $Gpu.Basic) { return }
    try {
        New-Item -ItemType Directory -Force -Path $gcStateDir | Out-Null
        $all = @{}; if (Test-Path -LiteralPath $gcLastGpu) { $o = Get-Content -LiteralPath $gcLastGpu -Raw | ConvertFrom-Json; foreach ($p in $o.PSObject.Properties) { $all[$p.Name] = [string]$p.Value } }
        $all[$Gpu.Dev] = $Gpu.Name
        $all | ConvertTo-Json | Set-Content -LiteralPath $gcLastGpu -Encoding ASCII
    } catch { }
}

# The card's real name: from Windows, or (driver removed) from what RGF21 saved before removing it.
function Get-GcGpuName($Gpu) {
    if (-not $Gpu.Basic) { return $Gpu.Name }
    try { $o = Get-Content -LiteralPath $gcLastGpu -Raw -ErrorAction Stop | ConvertFrom-Json; return [string]$o.($Gpu.Dev) } catch { return '' }
}

# Newest Game Ready driver for a card name (NVIDIA's own lookup API, as on the Install page).
function Get-GcNvLatest([string]$Name) {
    if ($Name -match '(?<=NVIDIA )(.*(?= \([A-Z]+\))|.*(?= [0-9]+GB)|.*(?= with Max-Q Design)|.*)') { $Name = $Matches[0] }
    $Name = ($Name -replace 'Super', 'SUPER').Trim()
    if (-not $Name) { Stop-Gc 'RGF21 does not know which NVIDIA card this is (its driver is already removed). Install the driver from nvidia.com once.' }
    $type = $(if (Test-GcLaptop) { 'notebook' } else { 'desktop' })
    try { $data = Invoke-RestMethod -Uri 'https://raw.githubusercontent.com/ZenitH-AT/nvidia-data/main/gpu-data.json' -TimeoutSec 25 -UseBasicParsing }
    catch { Stop-Gc "NVIDIA's driver list could not be reached (no internet?)." }
    $pfid = $data.$type.$Name
    if (-not $pfid) { Stop-Gc "NVIDIA has no Game Ready driver listed for '$Name'. Laptops from some makers need the maker's own driver." }
    $base = "https://gfwsl.geforce.com/services_toolkit/services/com/nvidia/services/AjaxDriverService.php?func=DriverManualLookup&osID=57&pfid=$pfid"
    foreach ($dch in 1, 0) {
        try {
            $r = Invoke-RestMethod -Uri "$base&dch=$dch" -TimeoutSec 30 -UseBasicParsing
            if ("$($r.Success)" -eq '1' -and $r.IDS -and $r.IDS[0].downloadInfo.DownloadURL) {
                return @{ Version = "$($r.IDS[0].downloadInfo.Version)"; Url = "$($r.IDS[0].downloadInfo.DownloadURL)"; Name = $Name }
            }
        } catch { }
    }
    Stop-Gc "NVIDIA has no downloadable Game Ready driver for '$Name' right now."
}

# What the page shows. Runs in the background (it asks NVIDIA for the newest driver).
function Get-GpuCleanInfo {
    $gpus = @(Get-GcGpus)
    $laptop = Test-GcLaptop
    $bat = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
    $info = @{ Gpus = $gpus; Laptop = $laptop; OnBattery = ($laptop -and [bool]@($bat | Where-Object { $_.BatteryStatus -eq 1 }).Count)
               Hybrid = ($laptop -and $gpus.Count -gt 1); Vm = [bool](Test-GcVirtual); WuBlocked = $false; WuSince = ''
               NvLatest = ''; NvError = ''; Time = (Get-Date).ToString('HH:mm') }
    if (Test-Path -LiteralPath $gcWuState) {
        $info.WuBlocked = $true
        try { $info.WuSince = ([datetime](Get-Content -LiteralPath $gcWuState -Raw | ConvertFrom-Json).When).ToString('d MMM HH:mm') } catch { }
    }
    $nv = @($gpus | Where-Object Vendor -eq 'NVIDIA') | Select-Object -First 1
    if ($nv) {
        try { $info.NvLatest = (Get-GcNvLatest (Get-GcGpuName $nv)).Version }
        catch { $info.NvError = "$($_.Exception.Message)" -replace '^gc: ', '' }
    }
    $info
}

function Set-GcWuBlock {
    if (-not (Test-Path -LiteralPath $gcWuState)) {   # keep the very first originals if it is already on
        $orig = @($gcWuValues | ForEach-Object { @{ P = $_.P; N = $_.N; V = (Get-RegValue $_.P $_.N) } })
        New-Item -ItemType Directory -Force -Path $gcStateDir | Out-Null
        @{ When = (Get-Date).ToString('o'); Values = $orig } | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $gcWuState -Encoding ASCII
    }
    foreach ($v in $gcWuValues) { Set-RegValue $v.P $v.N $v.V 'DWord' }
    Write-Log '     Windows Update is paused from installing graphics drivers while the driver is swapped.'
}

# Puts back exactly what was there before (value or absent). $false when RGF21 had not paused it.
function Restore-GcWuBlock {
    if (-not (Test-Path -LiteralPath $gcWuState)) { return $false }
    $s = Get-Content -LiteralPath $gcWuState -Raw | ConvertFrom-Json
    foreach ($v in @($s.Values)) {
        $val = $null; if ($null -ne $v.V) { $val = [int]$v.V }
        Set-RegValue ([string]$v.P) ([string]$v.N) $val 'DWord'
    }
    Remove-Item -LiteralPath $gcWuState -Force -ErrorAction SilentlyContinue
    Write-Log '     Windows Update may install drivers again (your earlier setting is back).'
    $true
}

# Downloads the newest driver for this NVIDIA card, checks NVIDIA's signature, unpacks only the
# display driver (+ PhysX / HD Audio if wanted) and checks the package lists this exact card.
function Save-GcNvPackage([bool]$PhysX, [bool]$HdAudio) {
    $gpu = @(Get-GcGpus | Where-Object Vendor -eq 'NVIDIA') | Select-Object -First 1
    if (-not $gpu) { Stop-Gc 'no NVIDIA graphics card found.' }
    $sevenZip = Get-SevenZip
    $dl = Get-GcNvLatest (Get-GcGpuName $gpu)
    $dir = Join-Path $gcWork 'nvidia'
    $exe = Join-Path $dir "driver-$($dl.Version).exe"; $extract = Join-Path $dir 'driver'
    if (Test-Path -LiteralPath $exe) { if (Get-GcSignerProblem $exe 'NVIDIA Corporation') { Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue } }
    if (-not (Test-Path -LiteralPath $exe)) {
        Write-Log "     Downloading NVIDIA driver $($dl.Version) for $($dl.Name) (about 700 MB, please wait)..."
        Save-GcDownload $dl.Url $exe '(^|\.)nvidia\.com$'
    }
    $p = Get-GcSignerProblem $exe 'NVIDIA Corporation'
    if ($p) { Remove-Item -LiteralPath $exe -Force -ErrorAction SilentlyContinue; Stop-Gc "the driver was NOT used because $p. Nothing was changed." }
    Write-Log '     Signature OK (NVIDIA Corporation). Unpacking only the display driver: no GeForce Experience, NVIDIA App, telemetry or USB-C/3D extras.'
    if (Test-Path -LiteralPath $extract) { Remove-Item -LiteralPath $extract -Recurse -Force -ErrorAction SilentlyContinue }
    $keep = 'Display.Driver NVI2 EULA.txt ListDevices.txt setup.cfg setup.exe'
    if ($PhysX) { $keep += ' PhysX' }
    if ($HdAudio) { $keep += ' HDAudio' }
    Start-Process -FilePath $sevenZip -ArgumentList "x `"$exe`" -o`"$extract`" $keep -y" -NoNewWindow -Wait | Out-Null
    if (-not (Test-Path -LiteralPath (Join-Path $extract 'setup.exe'))) { Stop-Gc 'the driver package could not be unpacked. Nothing was changed.' }
    $cfg = Join-Path $extract 'setup.cfg'
    if (Test-Path -LiteralPath $cfg) {   # setup.cfg is UTF-8 without BOM: keep it so (Get/Set-Content would turn it into ANSI)
        $enc = New-Object Text.UTF8Encoding($false)
        $lines = @([IO.File]::ReadAllLines($cfg, $enc) | Where-Object { $_ -notmatch 'name="\$\{\{(EulaHtmlFile|FunctionalConsentFile|PrivacyPolicyFile)\}\}' })
        [IO.File]::WriteAllLines($cfg, [string[]]$lines, $enc)
    }
    if ($gpu.Dev) {
        $hit = $false
        foreach ($f in @(Get-ChildItem -LiteralPath (Join-Path $extract 'Display.Driver') -Filter '*.inf' -ErrorAction SilentlyContinue)) {
            if (Select-String -LiteralPath $f.FullName -Pattern ('VEN_10DE&DEV_' + $gpu.Dev) -SimpleMatch -Quiet) { $hit = $true; break }
        }
        if (-not $hit) { Stop-Gc "NVIDIA's package does not list this card (device $($gpu.Dev)). Some laptops need the maker's own driver. Nothing was changed." }
    }
    Save-GcLastGpu $gpu
    @{ Dir = $extract; Exe = $exe; Version = $dl.Version; Gpu = $gpu }
}

function Install-GcNvPackage($Pkg) {
    Write-Log "     Installing NVIDIA driver $($Pkg.Version) (clean install). The screen can go black or flicker for up to a minute - that is normal, don't turn the PC off."
    $i = Start-Process -FilePath (Join-Path $Pkg.Dir 'setup.exe') -ArgumentList '-passive -noreboot -noeula -nofinish -s -clean' -Wait -PassThru
    if ($i.ExitCode -notin 0, 1) { throw "the NVIDIA installer returned code $($i.ExitCode)" }
    Write-Log "     NVIDIA driver $($Pkg.Version) installed."
    try { Clear-NvLeftovers } catch { }   # the unpacked copy NVIDIA leaves in C:\NVIDIA
    Remove-Item -LiteralPath (Split-Path $Pkg.Dir) -Recurse -Force -ErrorAction SilentlyContinue
}

# The newest DDU from Wagnardsoft (latest GitHub release tag, file from download.wagnardsoft.com),
# unpacked with 7-Zip and signature-checked. Kept in %TEMP% for the next time.
function Get-GcDdu {
    $vers = @()
    try {
        $tag = [string](Invoke-RestMethod -Uri 'https://api.github.com/repos/Wagnard/display-drivers-uninstaller/releases/latest' -Headers @{ 'User-Agent' = 'RGF21' } -TimeoutSec 20 -UseBasicParsing).tag_name
        if ($tag -match '^v?(\d+(\.\d+){2,3})$') { $vers += $Matches[1] }
    } catch { }
    $vers = @($vers + $gcDduPinned | Select-Object -Unique)
    $last = ''
    foreach ($ver in $vers) {
        $dir = Join-Path $gcWork "ddu-$ver"
        $found = @(Get-ChildItem -LiteralPath $dir -Recurse -Filter 'Display Driver Uninstaller.exe' -ErrorAction SilentlyContinue) | Select-Object -First 1
        if ($found -and -not (Get-GcSignerProblem $found.FullName 'Wagnardsoft')) { return $found.FullName }
        $sfx = Join-Path $gcWork "DDU-v$ver.exe"
        try {
            Write-Log "     Downloading Display Driver Uninstaller $ver from wagnardsoft.com..."
            Save-GcDownload "https://download.wagnardsoft.com/DDU/DDU%20v$ver.exe" $sfx '^download\.wagnardsoft\.com$'
        } catch { $last = "$($_.Exception.Message)" -replace '^gc: ', ''; continue }
        $p = Get-GcSignerProblem $sfx 'Wagnardsoft'
        if ($p) { Remove-Item -LiteralPath $sfx -Force -ErrorAction SilentlyContinue; Stop-Gc "DDU was NOT used because $p. Nothing was changed." }
        if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force -ErrorAction SilentlyContinue }
        Start-Process -FilePath (Get-SevenZip) -ArgumentList "x `"$sfx`" -o`"$dir`" -y" -NoNewWindow -Wait | Out-Null
        Remove-Item -LiteralPath $sfx -Force -ErrorAction SilentlyContinue
        $found = @(Get-ChildItem -LiteralPath $dir -Recurse -Filter 'Display Driver Uninstaller.exe' -ErrorAction SilentlyContinue) | Select-Object -First 1
        if (-not $found) { Stop-Gc 'DDU could not be unpacked. Nothing was changed.' }
        $p = Get-GcSignerProblem $found.FullName 'Wagnardsoft'
        if ($p) { Stop-Gc "DDU was NOT used because $p. Nothing was changed." }
        Write-Log "     DDU $ver ready (signed by Wagnardsoft)."
        return $found.FullName
    }
    Stop-Gc "DDU could not be downloaded ($last)."
}

function Find-GcNvCleanstall {
    foreach ($root in 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall') {
        $loc = Get-RegValue "$root\$gcNvcsKey" 'InstallLocation'
        if ($loc) { $exe = Join-Path $loc 'NVCleanstall.exe'; if (Test-Path -LiteralPath $exe) { return $exe } }
    }
    foreach ($d in "${env:ProgramFiles(x86)}\NVCleanstall", "$env:ProgramFiles\NVCleanstall") { $exe = Join-Path $d 'NVCleanstall.exe'; if (Test-Path -LiteralPath $exe) { return $exe } }
    $null
}

# Parses 'gpuclean-<kind>|<vendor>|k=v,k=v|<base64 path>'.
function ConvertFrom-GcActionId([string]$Id) {
    $f = $Id -split '\|'
    $a = @{ Kind = $f[0]; Vendor = ''; Opt = @{}; Path = '' }
    if ($f.Count -gt 1) { $a.Vendor = $f[1] }
    if ($f.Count -gt 2) { foreach ($kv in ($f[2] -split ',')) { if ($kv -match '^(\w+)=(\w*)$') { $a.Opt[$Matches[1]] = $Matches[2] } } }
    if ($f.Count -gt 3 -and $f[3]) { try { $a.Path = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($f[3])) } catch { } }
    $a
}

# Checks before anything changes. $false = stop (already logged).
function Test-GcCanStart([string]$Vendor) {
    if (Test-GcVirtual) { Stop-Gc 'this looks like a virtual machine; graphics drivers there come from the VM software.' }
    if ((Test-GcLaptop) -and @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue | Where-Object { $_.BatteryStatus -eq 1 }).Count) { Stop-Gc 'plug in the charger first: a laptop must not run out of battery while its graphics driver is swapped.' }
    if ($Vendor -and -not @(Get-GcGpus | Where-Object Vendor -eq $Vendor).Count) { Stop-Gc "no $Vendor graphics card found." }
}

# A restore point first. 'failed' stops the job and the app asks whether to go on without one.
function Invoke-GcRestorePoint($A) {
    if ($A.Opt['rp'] -eq '0') { Write-Log '     Going on without a restore point (you chose that).'; return $true }
    if ((New-SafeRestorePoint -Force) -eq 'failed') { $sync.Halted = $true; Write-Log "Couldn't make a restore point, so nothing was changed."; return $false }
    $true
}

# Free: newest NVIDIA driver, debloated, installed over the old one with NVIDIA's clean install.
function Invoke-GcNvInstall($A) {
    $sync.Phase = 'Clean driver install'; $sync.Total = 3; $sync.Current = 0
    Test-GcCanStart 'NVIDIA'
    $sync.CurrentName = 'Downloading the driver'
    $pkg = Save-GcNvPackage ($A.Opt['physx'] -ne '0') ($A.Opt['hda'] -eq '1')
    $sync.Current++
    $sync.CurrentName = 'Restore point'
    if (-not (Invoke-GcRestorePoint $A)) { return }
    $sync.Current++
    $sync.CurrentName = 'Installing the driver'
    Install-GcNvPackage $pkg
    $null = Restore-GcWuBlock
    $sync.Current++
    $sync.After['restart'] = $true; $sync.After['recheck'] = $true
    $sync.GcResult = @{ Title = 'Clean driver installed'; Text = "NVIDIA driver $($pkg.Version) is installed without GeForce Experience, the NVIDIA App or telemetry. Restart your PC to finish." }
    Write-Log "Done: NVIDIA driver $($pkg.Version) installed clean. Restart your PC to finish."
}

# Free dispatcher (the app's Invoke-Action calls it). The Premium pack handles gpuclean-full and
# gpuclean-remove before this; without Premium they are skipped by the app.
function Invoke-GpuCleanAction([string]$Id) {
    if ($Id -notlike 'gpuclean-*') { return $false }
    $a = ConvertFrom-GcActionId $Id
    if (@('gpuclean-scan', 'gpuclean-install', 'gpuclean-ddu', 'gpuclean-nvcs', 'gpuclean-wu') -notcontains $a.Kind) { return $false }
    try {
        switch ($a.Kind) {
            'gpuclean-scan' {
                $sync.Phase = 'Checking your graphics card'
                $sync.GpuClean = Get-GpuCleanInfo
                $g = @($sync.GpuClean.Gpus | Where-Object { $_.Discrete }) + @($sync.GpuClean.Gpus) | Select-Object -First 1
                if ($g) { Write-Log ("Graphics card: {0}, driver {1}." -f $g.Name, $g.Version) } else { Write-Log 'No graphics card found.' }
            }
            'gpuclean-install' { Invoke-GcNvInstall $a }
            'gpuclean-ddu' {
                Test-GcCanStart ''
                $exe = Get-GcDdu
                Write-Log '     Opening DDU. Pick "GPU" and your brand on the right, then "Clean and restart". If DDU offers Safe Mode, only say yes if you know your Windows password (a PIN may not work in Safe Mode).'
                Start-Process -FilePath $exe -WorkingDirectory (Split-Path $exe)
                Write-Log 'DDU is open. After its restart, install your new driver.'
            }
            'gpuclean-nvcs' {
                $exe = Find-GcNvCleanstall
                if (-not $exe) {
                    $wg = Get-WingetPath
                    if ($wg) { Write-Log '     Installing NVCleanstall (TechPowerUp) with winget...'; & $wg install --id TechPowerUp.NVCleanstall --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity 2>&1 | Out-Null }
                    $exe = Find-GcNvCleanstall
                }
                if (-not $exe) { Stop-Gc 'NVCleanstall could not be installed here. Get it from techpowerup.com/nvcleanstall.' }
                Start-Process -FilePath $exe
                Write-Log 'NVCleanstall is open. Pick your components there and tick "Clean install".'
            }
            'gpuclean-wu' {
                if (Restore-GcWuBlock) { Write-Log 'Done: Windows Update may install drivers again.' } else { Write-Log 'Windows Update was not paused by RGF21; nothing to change.' }
                $sync.GpuClean = Get-GpuCleanInfo
            }
        }
    } catch {
        $m = "$($_.Exception.Message)"
        if ($m -like 'gc:*') { Write-Log ("Couldn't finish: " + $m.Substring(3).Trim()) }
        else { Write-Log "FAILED: $m" }
        if ($null -eq $sync.GcResult -and $a.Kind -eq 'gpuclean-install') { $sync.GcResult = @{ Title = 'Driver not installed'; Text = $m -replace '^gc: ', '' } }
    }
    $true
}
# <<< gpuclean free
