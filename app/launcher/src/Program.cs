// RGF21 launcher (RGF21.exe, formerly CaliTweaks.exe): checks https://rgf21.com/api/version, installs or
// updates the app in %LOCALAPPDATA%\CaliTweaks\app after verifying its SHA-256 and RSA signature, updates itself
// the same way, then starts the app exactly like its .cmd does. Offline or a failed check = start the copy already
// installed. The splash shows an "Updating RGF21" screen (version X to Y, real download progress, stages, retry)
// while a download is applied. A failed update never replaces the installed copy.
using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Globalization;
using System.IO;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("RGF21")]
[assembly: AssemblyDescription("RGF21 launcher and updater")]
[assembly: AssemblyCompany("RGF21")]
[assembly: AssemblyProduct("RGF21")]
[assembly: AssemblyCopyright("Copyright (c) 2026 RGF21")]
[assembly: AssemblyVersion(CaliTweaks.Launcher.Program.LauncherVersion + ".0")]
[assembly: AssemblyFileVersion(CaliTweaks.Launcher.Program.LauncherVersion + ".0")]
[assembly: AssemblyInformationalVersion(CaliTweaks.Launcher.Program.LauncherVersion)]
[assembly: ComVisible(false)]

namespace CaliTweaks.Launcher
{
    public static class Program
    {
#if TESTV2
        public const string LauncherVersion = "1.1.1";   // test build only
#else
        public const string LauncherVersion = "1.2.2";
#endif
#if TESTURL
        static readonly string VersionUrl = Environment.GetEnvironmentVariable("CALI_TEST_VERSION_URL");   // test build only
#else
        const string VersionUrl = "https://rgf21.com/api/version";
#endif
        const string SiteUrl = "https://rgf21.com";
        const int CheckTimeoutMs = 6000;
        const int CheckTimeoutWithLocalMs = 4000;   // 1.2.2: an installed copy can start anyway, so don't wait as long
        const int CheckCacheMinutes = 10;           // 1.2.2: a start within 10 minutes of a check that found nothing new skips it
        const int WaitForWindowMs = 25000;          // 1.2.2: the splash stays up until RGF21's own window shows (at most this long)
        const string IconsVersion = "1.2.1";        // the launcher version whose icons RefreshIcons installs (re-run only when they change)
        const int DownloadTimeoutMs = 60000;
        const long MaxDownload = 64L * 1024 * 1024;

        static string BaseDir { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CaliTweaks"); } }
        static string AppDir { get { return Path.Combine(BaseDir, "app"); } }
        static string AppCmd { get { return Path.Combine(AppDir, "cali-tweaks.cmd"); } }
        static string InstalledExe { get { return Path.Combine(BaseDir, "RGF21.exe"); } }   // was CaliTweaks.exe before the rename; that old copy keeps working and self-updating

        static Splash splash;

        [STAThread]
        static int Main(string[] args)
        {
            bool offline = Array.IndexOf(args, "--offline") >= 0;
            bool justUpdated = Array.IndexOf(args, "--updated") >= 0;
            bool created;
            using (var mutex = new Mutex(true, "Local\\CaliTweaksLauncher", out created))
            {
                if (!created)
                {
                    // Just swapped in by a self-update: the old launcher is still closing, so wait for it.
                    // Otherwise another launcher is already busy (double-click) and starts the app itself.
                    bool got = false;
                    if (justUpdated) { try { got = mutex.WaitOne(TimeSpan.FromSeconds(20)); } catch (AbandonedMutexException) { got = true; } }
                    if (!got) return 0;
                }
                try { if ((int)ServicePointManager.SecurityProtocol != 0) ServicePointManager.SecurityProtocol |= SecurityProtocolType.Tls12; } catch { }
                UpdateCore.UserAgent = "RGF21Launcher/" + LauncherVersion;
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                splash = new Splash();
                int exit = 0;
                splash.Shown += delegate
                {
                    var t = new Thread(() =>
                    {
                        try
                        {
                            while (true)
                            {
                                try { exit = Run(offline, justUpdated); break; }
                                catch (Exception ex)
                                {
                                    Log("fatal: " + ex);
                                    bool has = File.Exists(AppCmd);
                                    var choice = PromptFail("RGF21 couldn't start", ex.Message, has ? UpdateCore.EffectiveLocalVersion(AppDir) : null);
                                    if (choice == PromptResult.Retry) continue;
                                    exit = has ? LaunchApp() : 1;
                                    break;
                                }
                            }
                        }
                        finally { try { splash.BeginInvoke((Action)splash.ForceClose); } catch { } }
                    });
                    t.IsBackground = true;
                    t.Start();
                };
                Application.Run(splash);
                return exit;
            }
        }

        static int Run(bool offline, bool justUpdated)
        {
            Log("launcher " + LauncherVersion + " start, exe=" + Application.ExecutablePath);
            CleanupOldExe();
            try { EnsureInstalledLauncher(); } catch (Exception ex) { Log("install launcher copy: " + ex.Message); }

            string local = UpdateCore.EffectiveLocalVersion(AppDir);
            ReleaseInfo rel = null;
            // 1.2.2: a check a few minutes ago found nothing new for this exact install - start right away.
            bool skipCheck = !offline && !justUpdated && RecentCheckSaysUpToDate(local);
            if (skipCheck) Log("version check skipped (checked in the last " + CheckCacheMinutes + " minutes)");

            while (true)
            {
                if (!offline && !skipCheck && rel == null)
                {
                    Status("Checking for updates...", -1);
                    try { rel = UpdateCore.ParseRelease(UpdateCore.HttpGetString(VersionUrl, local != null ? CheckTimeoutWithLocalMs : CheckTimeoutMs)); Log("server version " + rel.Version + " launcher " + rel.LauncherVersion); }
                    catch (Exception ex) { Log("version check failed: " + ex.Message); }
                }

                // 1) Launcher self-update (only from a verified file, never twice in a row).
                if (rel != null && !justUpdated && UpdateCore.IsNewer(rel.LauncherVersion, LauncherVersion) && UpdateCore.IsAllowedUrl(rel.LauncherUrl))
                {
                    try { if (SelfUpdate(rel)) return 0; }
                    catch (Exception ex) { Log("self-update failed: " + ex.Message); }
                }

                // 2) App install / update.
                string problem = null;
                if (rel != null && UpdateCore.IsNewer(rel.Version, local))
                {
                    if (!UpdateCore.IsAllowedUrl(rel.Url)) problem = "the update address is not secure";
                    else
                    {
                        try
                        {
                            SetUpdate(local, rel.Version, "app");
                            Status("Downloading", 0, 0, -1);
                            var data = UpdateCore.HttpGetBytes(rel.Url, DownloadTimeoutMs, MaxDownload, (got, total) => Status(null, total > 0 ? (int)(got * 100 / total) : -1, got, total));
                            Status("Verifying", -1);
                            problem = UpdateCore.Verify(data, Keys.UpdatePublicKey, "app", rel.Version, rel.Sha256, rel.Signature);
                            if (problem == null)
                            {
                                Status("Installing", 100);
                                UpdateCore.InstallApp(AppDir, data, rel.Version);
                                Log("installed app " + rel.Version);
                                local = rel.Version;
                            }
                            else Log("REJECTED app download: " + problem);
                        }
                        catch (Exception ex) { problem = ex.Message; Log("app download failed: " + ex.Message); }
                    }
                }

                if (problem != null)
                {
                    bool has = File.Exists(AppCmd);
                    var choice = PromptFail(has ? "Update couldn't finish" : "RGF21 could not be installed", FriendlyProblem(problem, has), has ? local : null);
                    if (choice == PromptResult.Retry) { rel = null; skipCheck = false; ResetUi(); continue; }
                    if (!has) return 1;
                }
                else if (!File.Exists(AppCmd))
                {
                    string title = rel == null ? "Can't download RGF21" : "RGF21 could not be installed";
                    string detail = rel == null
                        ? "RGF21 needs an internet connection the first time it starts. Could not get the app from " + SiteUrl + ". Check your internet connection and try again."
                        : "The download did not complete. Check your internet connection and try again.";
                    var choice = PromptFail(title, detail, null);
                    if (choice == PromptResult.Retry) { rel = null; skipCheck = false; ResetUi(); continue; }
                    return 1;
                }

                if (problem == null && rel != null) RememberCheck(rel, local);
                break;
            }

            // 1.2.2: start the app first; the one-time shortcut/icon work runs while PowerShell loads it,
            // and the splash stays up until the app's own window is on screen (no blank gap).
            SetIdle("Starting RGF21...");
            Status("Starting RGF21...", 100);
            Process app;
            int code = LaunchApp(out app);
            ShortcutOnFirstRun();
            try { RefreshIcons(); } catch (Exception ex) { Log("icons: " + ex.Message); }
            WaitForAppWindow(app);
            return code;
        }

        // ---------------- Version check cache (1.2.2) ----------------
        // last-check.txt: UTC ticks | server app version | server launcher version | installed app version
        static string CheckCacheFile { get { return Path.Combine(BaseDir, "last-check.txt"); } }

        static bool RecentCheckSaysUpToDate(string local)
        {
            try
            {
                if (local == null || !File.Exists(CheckCacheFile)) return false;
                var p = File.ReadAllText(CheckCacheFile).Trim().Split('|');
                if (p.Length != 4) return false;
                long ticks;
                if (!long.TryParse(p[0], NumberStyles.None, CultureInfo.InvariantCulture, out ticks)) return false;
                var age = DateTime.UtcNow - new DateTime(ticks, DateTimeKind.Utc);
                if (age < TimeSpan.Zero || age > TimeSpan.FromMinutes(CheckCacheMinutes)) return false;
                if (p[3] != local) return false;                                   // the install changed since
                if (UpdateCore.IsNewer(p[1], local)) return false;                 // an app update was waiting
                if (UpdateCore.IsNewer(p[2], LauncherVersion)) return false;       // a launcher update was waiting
                return true;
            }
            catch { return false; }
        }

        static void RememberCheck(ReleaseInfo rel, string local)
        {
            try
            {
                if (local == null || UpdateCore.IsNewer(rel.Version, local) || UpdateCore.IsNewer(rel.LauncherVersion, LauncherVersion)) { File.Delete(CheckCacheFile); return; }
                File.WriteAllText(CheckCacheFile, DateTime.UtcNow.Ticks.ToString(CultureInfo.InvariantCulture) + "|" + rel.Version + "|" + (rel.LauncherVersion ?? "") + "|" + local);
            }
            catch { }
        }

        static void WaitForAppWindow(Process app)
        {
            if (app == null) return;
            try
            {
                var sw = Stopwatch.StartNew();
                while (sw.ElapsedMilliseconds < WaitForWindowMs)
                {
                    app.Refresh();
                    if (app.HasExited || app.MainWindowHandle != IntPtr.Zero) break;
                    if (splash == null || splash.IsDisposed) break;
                    Thread.Sleep(50);
                }
                Log("app window after " + sw.ElapsedMilliseconds + " ms");
            }
            catch { }
            finally { try { app.Dispose(); } catch { } }
        }

        static string FriendlyProblem(string problem, bool hasCurrent)
        {
            string msg;
            if (problem == "hash mismatch" || problem == "bad signature")
                msg = "The download did not pass the security check (" + problem + ").";
            else if (problem == "the update address is not secure")
                msg = "The update address is not secure, so nothing was downloaded.";
            else if (string.IsNullOrEmpty(problem) || problem == "empty download")
                msg = "The download did not complete. Check your internet connection and try again.";
            else
                msg = problem + " Check your internet connection and try again.";
            if (hasCurrent) msg += " Your current version is still installed and will work as before.";
            else msg += " Nothing was installed.";
            msg += " If this keeps happening, download RGF21 again from " + SiteUrl + " or ask in our Discord.";
            return msg;
        }

        static int LaunchApp()
        {
            Process p;
            int code = LaunchApp(out p);
            if (p != null) try { p.Dispose(); } catch { }
            return code;
        }

        static int LaunchApp(out Process started)
        {
            var ps = Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe");
            if (!File.Exists(ps)) ps = "powershell.exe";
            var psi = new ProcessStartInfo(ps, UpdateCore.PowerShellArgs(AppCmd))
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                WorkingDirectory = AppDir,
            };
            psi.EnvironmentVariables["CALI_TWEAKS_LAUNCHER"] = InstalledExe;
            started = Process.Start(psi);
            Log("launched app");
            return 0;
        }

        // ---------------- Self-update ----------------
        static bool SelfUpdate(ReleaseInfo rel)
        {
            var exe = Application.ExecutablePath;
            SetUpdate(LauncherVersion, rel.LauncherVersion, "launcher");
            Status("Downloading", 0, 0, -1);
            var data = UpdateCore.HttpGetBytes(rel.LauncherUrl, DownloadTimeoutMs, MaxDownload, (got, total) => Status(null, total > 0 ? (int)(got * 100 / total) : -1, got, total));
            Status("Verifying", -1);
            var problem = UpdateCore.Verify(data, Keys.UpdatePublicKey, "launcher", rel.LauncherVersion, rel.LauncherSha256, rel.LauncherSignature);
            if (problem != null) { Log("REJECTED launcher download: " + problem); return false; }
            Status("Installing", 100);
            var fresh = exe + ".new";
            var old = exe + ".old";
            File.WriteAllBytes(fresh, data);
            try { if (File.Exists(old)) File.Delete(old); } catch { old = exe + "." + DateTime.UtcNow.Ticks + ".old"; }
            File.Move(exe, old);   // a running exe can be renamed, just not overwritten
            try { File.Move(fresh, exe); }
            catch { File.Move(old, exe); throw; }
            Log("launcher updated to " + rel.LauncherVersion);
            Status("Restarting", 100);
            Process.Start(new ProcessStartInfo(exe, "--updated") { UseShellExecute = false, WorkingDirectory = Path.GetDirectoryName(exe) });
            return true;
        }

        static void CleanupOldExe()
        {
            try
            {
                var dir = Path.GetDirectoryName(Application.ExecutablePath);
                var name = Path.GetFileName(Application.ExecutablePath);
                foreach (var f in Directory.GetFiles(dir, name + "*.old")) { try { File.Delete(f); } catch { } }
                var nw = Application.ExecutablePath + ".new";
                if (File.Exists(nw)) try { File.Delete(nw); } catch { }
            }
            catch { }
        }

        /// <summary>Keeps a copy of the launcher in %LOCALAPPDATA%\CaliTweaks so the Start Menu shortcut never points at Downloads.</summary>
        static void EnsureInstalledLauncher()
        {
            var exe = Application.ExecutablePath;
            if (string.Equals(Path.GetFullPath(exe), Path.GetFullPath(InstalledExe), StringComparison.OrdinalIgnoreCase)) return;
            Directory.CreateDirectory(BaseDir);
            if (File.Exists(InstalledExe))
            {
                var have = UpdateCore.ParseVersion(FileVersionInfo.GetVersionInfo(InstalledExe).FileVersion);
                if (have != null && have >= UpdateCore.ParseVersion(LauncherVersion)) return;
            }
            UpdateCore.ReplaceAtomically(InstalledExe, File.ReadAllBytes(exe));
            Log("copied launcher to " + InstalledExe);
        }

        static void ShortcutOnFirstRun()
        {
            try
            {
                var marker = Path.Combine(BaseDir, "shortcuts-rgf21.done");
                if (File.Exists(marker) || !File.Exists(InstalledExe)) return;
                var programs = Environment.GetFolderPath(Environment.SpecialFolder.Programs);
                var desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
                bool firstEver = !File.Exists(Path.Combine(BaseDir, "shortcuts.done"));
                foreach (var dir in new[] { programs, desktop })
                {
                    // Rename: swap the old "cali tweaks" shortcut for an "RGF21" one (only where the user still has it).
                    var oldLnk = Path.Combine(dir, "cali" + " tweaks.lnk");
                    bool hadOld = File.Exists(oldLnk);
                    if (firstEver || hadOld) MakeShortcut(Path.Combine(dir, "RGF21.lnk"));
                    if (hadOld && File.Exists(Path.Combine(dir, "RGF21.lnk"))) try { File.Delete(oldLnk); } catch { }
                }
                File.WriteAllText(marker, DateTime.UtcNow.ToString("o"));
            }
            catch (Exception ex) { Log("shortcut: " + ex.Message); }
        }

        [DllImport("shell32.dll")] static extern void SHChangeNotify(int eventId, uint flags, IntPtr item1, IntPtr item2);
        [DllImport("shell32.dll", CharSet = CharSet.Unicode)] static extern void SHChangeNotify(int eventId, uint flags, string item1, IntPtr item2);
        const int SHCNE_UPDATEITEM = 0x00002000, SHCNE_ASSOCCHANGED = 0x08000000;
        const uint SHCNF_IDLIST = 0x0000, SHCNF_PATHW = 0x0005, SHCNF_FLUSHNOWAIT = 0x3000;   // never block on Explorer

        /// <summary>Once per launcher version: makes Windows show the current RGF21 logo everywhere it shows the launcher.
        /// Old installs keep stale icons (the old "cali tweaks" C, the 1.1.1 tile) in Explorer's icon cache and in
        /// shortcuts that still point at CaliTweaks.exe. This swaps leftover "cali tweaks" shortcuts, points every
        /// RGF21 / cali tweaks shortcut (Start Menu, Desktop, pinned taskbar/Start) at RGF21.exe with its icon, refreshes
        /// the legacy CaliTweaks.exe copy, and tells Explorer to reload the icons.</summary>
        static void RefreshIcons()
        {
            var marker = Path.Combine(BaseDir, "icons-" + IconsVersion + ".done");   // 1.2.2: same icons as 1.2.1, don't redo it
            if (File.Exists(marker) || !File.Exists(InstalledExe)) return;
            var legacy = Path.Combine(BaseDir, "CaliTweaks.exe");
            if (File.Exists(legacy) && !string.Equals(Path.GetFullPath(Application.ExecutablePath), Path.GetFullPath(legacy), StringComparison.OrdinalIgnoreCase))
            {
                try
                {
                    var have = UpdateCore.ParseVersion(FileVersionInfo.GetVersionInfo(legacy).FileVersion);
                    if (have == null || have < UpdateCore.ParseVersion(LauncherVersion)) { UpdateCore.ReplaceAtomically(legacy, File.ReadAllBytes(InstalledExe)); Log("refreshed " + legacy); }
                }
                catch (Exception ex) { Log("legacy exe: " + ex.Message); }
            }
            var programs = Environment.GetFolderPath(Environment.SpecialFolder.Programs);
            var desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
            var ql = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "Microsoft", "Internet Explorer", "Quick Launch");
            foreach (var dir in new[] { programs, desktop })
            {
                try
                {
                    var oldLnk = Path.Combine(dir, "cali" + " tweaks.lnk");
                    if (!File.Exists(oldLnk)) continue;
                    MakeShortcut(Path.Combine(dir, "RGF21.lnk"));
                    if (File.Exists(Path.Combine(dir, "RGF21.lnk"))) try { File.Delete(oldLnk); } catch { }
                }
                catch (Exception ex) { Log("shortcut swap: " + ex.Message); }
            }
            int fixedCount = 0;
            foreach (var dir in new[] { programs, desktop, ql, Path.Combine(ql, "User Pinned", "TaskBar"), Path.Combine(ql, "User Pinned", "StartMenu") })
            {
                if (!Directory.Exists(dir)) continue;
                string[] links;
                try { links = Directory.GetFiles(dir, "*.lnk"); } catch { continue; }
                foreach (var lnk in links) { try { if (RetargetShortcut(lnk)) fixedCount++; } catch (Exception ex) { Log("shortcut " + Path.GetFileName(lnk) + ": " + ex.Message); } }
            }
            foreach (var f in new[] { InstalledExe, legacy })
                if (File.Exists(f)) SHChangeNotify(SHCNE_UPDATEITEM, SHCNF_PATHW | SHCNF_FLUSHNOWAIT, f, IntPtr.Zero);
            SHChangeNotify(SHCNE_ASSOCCHANGED, SHCNF_IDLIST | SHCNF_FLUSHNOWAIT, IntPtr.Zero, IntPtr.Zero);
            File.WriteAllText(marker, DateTime.UtcNow.ToString("o"));
            Log("icons refreshed, shortcuts updated: " + fixedCount);
        }

        /// <summary>If the shortcut opens this launcher (RGF21.exe or the old CaliTweaks.exe in our folder), point it at
        /// RGF21.exe with its icon and re-save it so Explorer redraws it. Other shortcuts are left alone.</summary>
        static bool RetargetShortcut(string lnkPath)
        {
            var t = Type.GetTypeFromProgID("WScript.Shell");
            if (t == null) return false;
            object sh = Activator.CreateInstance(t);
            try
            {
                object lnk = t.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, sh, new object[] { lnkPath });
                try
                {
                    var lt = lnk.GetType();
                    var target = lt.InvokeMember("TargetPath", BindingFlags.GetProperty, null, lnk, null) as string;
                    if (string.IsNullOrEmpty(target)) return false;
                    string full;
                    try { full = Path.GetFullPath(target); } catch { return false; }
                    if (!string.Equals(Path.GetDirectoryName(full), Path.GetFullPath(BaseDir), StringComparison.OrdinalIgnoreCase)) return false;
                    var name = Path.GetFileName(full);
                    if (!name.Equals("RGF21.exe", StringComparison.OrdinalIgnoreCase) && !name.Equals("CaliTweaks.exe", StringComparison.OrdinalIgnoreCase)) return false;
                    lt.InvokeMember("TargetPath", BindingFlags.SetProperty, null, lnk, new object[] { InstalledExe });
                    lt.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, lnk, new object[] { BaseDir });
                    lt.InvokeMember("IconLocation", BindingFlags.SetProperty, null, lnk, new object[] { InstalledExe + ",0" });
                    lt.InvokeMember("Save", BindingFlags.InvokeMethod, null, lnk, null);
                }
                finally { Marshal.FinalReleaseComObject(lnk); }
            }
            finally { Marshal.FinalReleaseComObject(sh); }
            SHChangeNotify(SHCNE_UPDATEITEM, SHCNF_PATHW | SHCNF_FLUSHNOWAIT, lnkPath, IntPtr.Zero);
            return true;
        }

        static void MakeShortcut(string lnkPath)
        {
            if (File.Exists(lnkPath)) return;
            var t = Type.GetTypeFromProgID("WScript.Shell");
            if (t == null) return;
            object sh = Activator.CreateInstance(t);
            try
            {
                object lnk = t.InvokeMember("CreateShortcut", BindingFlags.InvokeMethod, null, sh, new object[] { lnkPath });
                var lt = lnk.GetType();
                lt.InvokeMember("TargetPath", BindingFlags.SetProperty, null, lnk, new object[] { InstalledExe });
                lt.InvokeMember("WorkingDirectory", BindingFlags.SetProperty, null, lnk, new object[] { BaseDir });
                lt.InvokeMember("IconLocation", BindingFlags.SetProperty, null, lnk, new object[] { InstalledExe + ",0" });
                lt.InvokeMember("Description", BindingFlags.SetProperty, null, lnk, new object[] { "RGF21 - Windows, tuned for games" });
                lt.InvokeMember("Save", BindingFlags.InvokeMethod, null, lnk, null);
                Marshal.FinalReleaseComObject(lnk);
            }
            finally { Marshal.FinalReleaseComObject(sh); }
        }

        // ---------------- UI helpers ----------------
        static void Status(string text, int percent)
        {
            Status(text, percent, -1, -1);
        }

        static void Status(string text, int percent, long got, long total)
        {
            var s = splash;
            if (s == null || s.IsDisposed) return;
            try { s.BeginInvoke((Action)(() => s.SetStatus(text, percent, got, total))); } catch { }
        }

        static void SetUpdate(string fromVersion, string toVersion, string kind)
        {
            var s = splash;
            if (s == null || s.IsDisposed) return;
            try { s.BeginInvoke((Action)(() => s.SetUpdate(fromVersion, toVersion, kind))); } catch { }
        }

        static void SetIdle(string text)
        {
            var s = splash;
            if (s == null || s.IsDisposed) return;
            try { s.BeginInvoke((Action)(() => s.SetIdle(text))); } catch { }
        }

        static void ResetUi()
        {
            var s = splash;
            if (s == null || s.IsDisposed) return;
            try { s.Invoke((Action)s.ClearError); } catch { }
        }

        enum PromptResult { Close, Retry }

        static PromptResult PromptFail(string title, string detail, string currentVersion)
        {
            Log("FAIL: " + title + " | " + detail);
            var s = splash;
            if (s == null || s.IsDisposed) return PromptResult.Close;
            var ev = new ManualResetEvent(false);
            var result = PromptResult.Close;
            try
            {
                s.Invoke((Action)(() =>
                {
                    s.ShowError(title, detail, currentVersion,
                        delegate { result = PromptResult.Retry; ev.Set(); },
                        delegate { result = PromptResult.Close; ev.Set(); });
                }));
                ev.WaitOne();
            }
            catch { try { ev.Set(); } catch { } }
            return result;
        }

        static readonly object logLock = new object();
        internal static void Log(string line)
        {
            try
            {
                lock (logLock)
                {
                    Directory.CreateDirectory(BaseDir);
                    var f = Path.Combine(BaseDir, "launcher.log");
                    if (File.Exists(f) && new FileInfo(f).Length > 256 * 1024) File.Delete(f);
                    File.AppendAllText(f, DateTime.Now.ToString("yyyy-MM-dd HH:mm:ss") + "  " + line + "\r\n");
                }
            }
            catch { }
        }
    }

    /// <summary>
    /// Branded splash: logo, status, and a thin red bar on a normal start; an "Updating RGF21" screen
    /// (from -&gt; to, stage, real download progress) while an update runs; an in-window Retry / Close
    /// error state that never replaces a working install.
    /// </summary>
    sealed class Splash : Form
    {
        static readonly Color Bg = Color.FromArgb(9, 9, 11);
        static readonly Color Border = Color.FromArgb(42, 42, 49);
        static readonly Color Red = Color.FromArgb(224, 25, 43);
        static readonly Color Muted = Color.FromArgb(139, 139, 148);
        static readonly Color Dim = Color.FromArgb(94, 94, 104);
        static readonly Color Track = Color.FromArgb(26, 26, 31);

        readonly Label title;
        readonly Label version;
        readonly Label stage;
        readonly Label progress;
        readonly Label hint;
        readonly Label errorDetail;
        readonly Label footer;
        readonly Button retryBtn;
        readonly Button closeBtn;
        readonly System.Windows.Forms.Timer anim;
        int percent = -1;
        float phase;
        bool showBar = true;
        readonly float k = 1f;   // DPI scale (Control.DeviceDpi needs .NET 4.7, so measure it ourselves)
        Image logo;
        Action onRetry, onClose;

        public Splash()
        {
            Text = "RGF21";
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.CenterScreen;
            AutoScaleMode = AutoScaleMode.None;
            BackColor = Bg;
            ShowInTaskbar = true;
            DoubleBuffered = true;
            try { using (var g = CreateGraphics()) k = g.DpiX / 96f; } catch { }
            if (k < 0.5f || k > 8f) k = 1f;
            ClientSize = new Size(S(500), S(340));
            // Window/taskbar icon from the .ico built into this exe (not Explorer's cached icon for the path, which can be an old logo).
            try
            {
                using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("CaliTweaks.app.ico"))
                    if (s != null) Icon = new Icon(new MemoryStream(ReadAll(s)));
            }
            catch { }
            if (Icon == null) try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
            try
            {
                using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("CaliTweaks.logo.png"))
                    if (s != null) logo = Image.FromStream(new MemoryStream(ReadAll(s)));
            }
            catch { }

            title = Lab("RGF21", Color.White, "Segoe UI Semibold", 16F, FontStyle.Bold, ContentAlignment.MiddleCenter, 24, 108, 452, 32);
            version = Lab("", Muted, "Segoe UI", 11F, FontStyle.Regular, ContentAlignment.MiddleCenter, 24, 144, 452, 22);
            version.Visible = false;
            stage = Lab("Starting...", Muted, "Segoe UI", 10F, FontStyle.Regular, ContentAlignment.MiddleCenter, 40, 182, 420, 20);
            progress = Lab("", Dim, "Segoe UI", 9F, FontStyle.Regular, ContentAlignment.MiddleCenter, 40, 222, 420, 20);
            hint = Lab("", Dim, "Segoe UI", 8.5F, FontStyle.Regular, ContentAlignment.MiddleCenter, 48, 252, 404, 36);
            hint.Visible = false;
            errorDetail = Lab("", Muted, "Segoe UI", 9.5F, FontStyle.Regular, ContentAlignment.TopCenter, 40, 154, 420, 96);
            errorDetail.Visible = false;
            footer = Lab("v" + Program.LauncherVersion, Dim, "Segoe UI", 8F, FontStyle.Regular, ContentAlignment.MiddleLeft, 14, 314, 200, 18);

            retryBtn = MakeBtn("Retry", true);
            closeBtn = MakeBtn("Close", false);
            retryBtn.Visible = false;
            closeBtn.Visible = false;
            retryBtn.Click += delegate { var a = onRetry; if (a != null) a(); };
            closeBtn.Click += delegate { var a = onClose; if (a != null) a(); };
            PlaceButtons();

            Controls.Add(title);
            Controls.Add(version);
            Controls.Add(stage);
            Controls.Add(progress);
            Controls.Add(hint);
            Controls.Add(errorDetail);
            Controls.Add(footer);
            Controls.Add(retryBtn);
            Controls.Add(closeBtn);

            anim = new System.Windows.Forms.Timer { Interval = 16 };
            anim.Tick += delegate { phase += 0.012f; if (phase > 1.4f) phase = -0.4f; if (showBar && percent < 0) Invalidate(BarRect()); };
            anim.Start();
            MouseDown += DragMove;
            title.MouseDown += DragMove;
            version.MouseDown += DragMove;
            stage.MouseDown += DragMove;
            hint.MouseDown += DragMove;
            footer.MouseDown += DragMove;
            ApplyRoundedRegion();
        }

        Label Lab(string text, Color fg, string family, float size, FontStyle style, ContentAlignment align, int x, int y, int w, int h)
        {
            return new Label
            {
                Text = text,
                ForeColor = fg,
                Font = new Font(family, size, style),
                AutoSize = false,
                TextAlign = align,
                Bounds = new Rectangle(S(x), S(y), S(w), S(h)),
                BackColor = Color.Transparent,
            };
        }

        Button MakeBtn(string text, bool primary)
        {
            var b = new Button
            {
                Text = text,
                FlatStyle = FlatStyle.Flat,
                ForeColor = Color.White,
                Font = new Font("Segoe UI Semibold", 9.5F, FontStyle.Bold),
                Size = new Size(S(150), S(36)),
                Cursor = Cursors.Hand,
                TabStop = true,
                UseVisualStyleBackColor = false,
            };
            b.FlatAppearance.BorderSize = 1;
            if (primary)
            {
                b.BackColor = Red;
                b.FlatAppearance.BorderColor = Color.FromArgb(255, 95, 109);
                b.FlatAppearance.MouseOverBackColor = Color.FromArgb(240, 50, 68);
                b.FlatAppearance.MouseDownBackColor = Color.FromArgb(196, 20, 38);
            }
            else
            {
                b.BackColor = Color.FromArgb(26, 26, 31);
                b.FlatAppearance.BorderColor = Color.FromArgb(46, 46, 53);
                b.FlatAppearance.MouseOverBackColor = Color.FromArgb(38, 38, 44);
                b.FlatAppearance.MouseDownBackColor = Color.FromArgb(18, 18, 22);
            }
            return b;
        }

        void PlaceButtons()
        {
            int gap = S(16), w = retryBtn.Width, y = S(292);
            int x0 = (ClientSize.Width - (w * 2 + gap)) / 2;
            retryBtn.Location = new Point(x0, y);
            closeBtn.Location = new Point(x0 + w + gap, y);
        }

        int S(int px) { return (int)Math.Round(px * (double)k); }

        static byte[] ReadAll(Stream s) { using (var ms = new MemoryStream()) { s.CopyTo(ms); return ms.ToArray(); } }

        public void SetStatus(string text, int pct, long got, long total)
        {
            if (text != null) stage.Text = text;
            percent = pct;
            if (got >= 0 || total >= 0) progress.Text = FormatProgress(got, total, pct);
            else if (text != null) progress.Text = (pct >= 0 && pct < 100) ? (pct.ToString(CultureInfo.InvariantCulture) + "%") : "";
            if (showBar) Invalidate(BarRect());
        }

        public void SetUpdate(string fromVersion, string toVersion, string kind)
        {
            ClearErrorVisuals(false);
            if (kind == "launcher") title.Text = "Updating the launcher";
            else if (string.IsNullOrEmpty(fromVersion)) title.Text = "Installing RGF21";
            else title.Text = "Updating RGF21";
            if (string.IsNullOrEmpty(fromVersion)) version.Text = "Version " + toVersion;
            else version.Text = fromVersion + "  ->  " + toVersion;
            version.Visible = true;
            stage.Visible = true;
            progress.Visible = true;
            progress.Text = "";
            hint.Text = string.IsNullOrEmpty(fromVersion)
                ? "RGF21 will start once the download is verified."
                : "Your current version stays until the update is verified.";
            hint.Visible = true;
            footer.Visible = false;
            showBar = true;
            percent = 0;
            if (!anim.Enabled) anim.Start();
            Invalidate();
        }

        public void SetIdle(string text)
        {
            ClearErrorVisuals(false);
            title.Text = "RGF21";
            version.Visible = false;
            stage.Visible = true;
            stage.Text = text ?? "Starting RGF21...";
            progress.Visible = true;
            progress.Text = "";
            hint.Visible = false;
            footer.Visible = true;
            showBar = true;
            if (!anim.Enabled) anim.Start();
            Invalidate();
        }

        public void ShowError(string titleText, string detail, string currentVersion, Action retry, Action close)
        {
            onRetry = retry;
            onClose = close;
            title.Text = titleText;
            version.Visible = false;
            stage.Visible = false;
            progress.Visible = false;
            hint.Visible = false;
            footer.Visible = false;
            errorDetail.Text = detail ?? "";
            errorDetail.Visible = true;
            retryBtn.Visible = true;
            closeBtn.Visible = true;
            closeBtn.Text = string.IsNullOrEmpty(currentVersion) ? "Close" : ("Start " + currentVersion);
            showBar = false;
            anim.Stop();
            Invalidate();
        }

        public void ClearError()
        {
            ClearErrorVisuals(true);
        }

        void ClearErrorVisuals(bool resetIdle)
        {
            onRetry = null;
            onClose = null;
            errorDetail.Visible = false;
            errorDetail.Text = "";
            retryBtn.Visible = false;
            closeBtn.Visible = false;
            closeBtn.Text = "Close";
            if (resetIdle) SetIdle("Checking for updates...");
        }

        internal static string FormatProgress(long got, long total, int percent)
        {
            if (got < 0 && total <= 0) return percent >= 0 ? (percent.ToString(CultureInfo.InvariantCulture) + "%") : "";
            string a = FormatSize(got < 0 ? 0 : got);
            if (total > 0)
            {
                string s = a + " of " + FormatSize(total);
                if (percent >= 0) s += " (" + percent.ToString(CultureInfo.InvariantCulture) + "%)";
                return s;
            }
            return a;
        }

        internal static string FormatSize(long n)
        {
            if (n < 0) n = 0;
            double mb = n / (1024.0 * 1024.0);
            if (mb < 0.1) return (n / 1024.0).ToString("0.0", CultureInfo.InvariantCulture) + " KB";
            return mb.ToString("0.0", CultureInfo.InvariantCulture) + " MB";
        }

        Rectangle BarRect()
        {
            return new Rectangle(S(48), S(208), S(404), Math.Max(6, S(8)));
        }

        protected override void OnPaint(PaintEventArgs e)
        {
            base.OnPaint(e);
            var g = e.Graphics;
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.InterpolationMode = InterpolationMode.HighQualityBicubic;
            // soft red glow behind the logo
            using (var path = new GraphicsPath())
            {
                var gr = new RectangleF(S(250) - S(90), S(56) - S(70), S(180), S(140));
                path.AddEllipse(gr);
                using (var pgb = new PathGradientBrush(path) { CenterColor = Color.FromArgb(80, Red), SurroundColors = new[] { Color.FromArgb(0, Red) } })
                    g.FillPath(pgb, path);
            }
            if (logo != null) g.DrawImage(logo, new RectangleF(S(250) - S(36), S(22), S(72), S(72)));
            using (var pen = new Pen(Border, Math.Max(1f, k)))
            using (var outline = RoundPath(new RectangleF(0.5f, 0.5f, ClientSize.Width - 1f, ClientSize.Height - 1f), S(16)))
                g.DrawPath(pen, outline);
            if (!showBar) return;
            var bar = BarRect();
            var barF = new RectangleF(bar.X, bar.Y, bar.Width, bar.Height);
            float rad = bar.Height / 2f;
            using (var track = new SolidBrush(Track))
            using (var trackPath = RoundPath(barF, rad))
                g.FillPath(track, trackPath);
            using (var fill = new SolidBrush(Red))
            {
                if (percent >= 0)
                {
                    float w = bar.Width * Math.Min(100, percent) / 100f;
                    if (w >= 1f)
                    {
                        var fillR = new RectangleF(bar.X, bar.Y, Math.Max(w, rad * 2f), bar.Height);
                        if (fillR.Right > bar.Right) fillR.Width = bar.Width;
                        using (var fp = RoundPath(fillR, rad)) g.FillPath(fill, fp);
                    }
                }
                else
                {
                    float w = bar.Width * 0.3f, x = bar.X + phase * bar.Width;
                    float x0 = Math.Max(bar.X, x), x1 = Math.Min(bar.Right, x + w);
                    if (x1 - x0 >= 1f)
                    {
                        var fillR = new RectangleF(x0, bar.Y, Math.Max(x1 - x0, rad * 2f), bar.Height);
                        if (fillR.Right > bar.Right) fillR.X = bar.Right - fillR.Width;
                        if (fillR.X < bar.X) fillR.X = bar.X;
                        using (var fp = RoundPath(fillR, rad)) g.FillPath(fill, fp);
                    }
                }
            }
        }

        static GraphicsPath RoundPath(RectangleF r, float radius)
        {
            var p = new GraphicsPath();
            float d = radius * 2f;
            if (d < 0.1f) d = 0.1f;
            if (d > r.Height) d = r.Height;
            if (d > r.Width) d = Math.Max(0.1f, r.Width);
            p.AddArc(r.X, r.Y, d, d, 180, 90);
            p.AddArc(r.Right - d, r.Y, d, d, 270, 90);
            p.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
            p.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
            p.CloseFigure();
            return p;
        }

        void ApplyRoundedRegion()
        {
            try
            {
                using (var path = RoundPath(new RectangleF(0, 0, ClientSize.Width, ClientSize.Height), S(16)))
                {
                    var rgn = new Region(path);
                    var old = Region;
                    Region = rgn;
                    if (old != null) old.Dispose();
                }
            }
            catch { }
        }

        protected override CreateParams CreateParams
        {
            get
            {
                var cp = base.CreateParams;
                cp.ClassStyle |= 0x00020000;   // CS_DROPSHADOW
                return cp;
            }
        }

        [DllImport("user32.dll")] static extern bool ReleaseCapture();
        [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
        void DragMove(object sender, MouseEventArgs e)
        {
            if (e.Button != MouseButtons.Left) return;
            ReleaseCapture(); SendMessage(Handle, 0xA1, (IntPtr)2, IntPtr.Zero);
        }

        bool forceClose;

        public void ForceClose()
        {
            forceClose = true;
            Close();
        }

        protected override void OnFormClosing(FormClosingEventArgs e)
        {
            // Closing the window from the taskbar / Alt+F4 while the error buttons are up
            // is the same as Close (or Start the current version). Cancel so Run() can
            // finish and ForceClose the form itself; otherwise the process can exit
            // before the current app is started.
            if (!forceClose && retryBtn.Visible && onClose != null)
            {
                e.Cancel = true;
                var a = onClose;
                onClose = null;
                onRetry = null;
                a();
                return;
            }
            base.OnFormClosing(e);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) { anim.Dispose(); if (logo != null) logo.Dispose(); }
            base.Dispose(disposing);
        }
    }
}
