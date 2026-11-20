// cali tweaks launcher (CaliTweaks.exe): checks https://rgf21.com/api/version, installs or updates the app in
// %LOCALAPPDATA%\CaliTweaks\app after verifying its SHA-256 and RSA signature, updates itself the same way,
// then starts the app exactly like its .cmd does. Offline or a failed check = start the copy already installed.
using System;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.IO;
using System.Net;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Forms;

[assembly: AssemblyTitle("cali tweaks")]
[assembly: AssemblyDescription("cali tweaks launcher and updater")]
[assembly: AssemblyCompany("cali tweaks")]
[assembly: AssemblyProduct("cali tweaks")]
[assembly: AssemblyCopyright("Copyright (c) 2026 cali tweaks")]
[assembly: AssemblyVersion(CaliTweaks.Launcher.Program.LauncherVersion + ".0")]
[assembly: AssemblyFileVersion(CaliTweaks.Launcher.Program.LauncherVersion + ".0")]
[assembly: AssemblyInformationalVersion(CaliTweaks.Launcher.Program.LauncherVersion)]
[assembly: ComVisible(false)]

namespace CaliTweaks.Launcher
{
    public static class Program
    {
#if TESTV2
        public const string LauncherVersion = "1.0.1";   // test build only
#else
        public const string LauncherVersion = "1.0.0";
#endif
#if TESTURL
        static readonly string VersionUrl = Environment.GetEnvironmentVariable("CALI_TEST_VERSION_URL");   // test build only
#else
        const string VersionUrl = "https://rgf21.com/api/version";
#endif
        const string SiteUrl = "https://rgf21.com";
        const int CheckTimeoutMs = 6000;
        const int DownloadTimeoutMs = 60000;
        const long MaxDownload = 64L * 1024 * 1024;

        static string BaseDir { get { return Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "CaliTweaks"); } }
        static string AppDir { get { return Path.Combine(BaseDir, "app"); } }
        static string AppCmd { get { return Path.Combine(AppDir, "cali-tweaks.cmd"); } }
        static string InstalledExe { get { return Path.Combine(BaseDir, "CaliTweaks.exe"); } }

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
                UpdateCore.UserAgent = "CaliTweaksLauncher/" + LauncherVersion;
                Application.EnableVisualStyles();
                Application.SetCompatibleTextRenderingDefault(false);
                splash = new Splash();
                int exit = 0;
                splash.Shown += delegate
                {
                    var t = new Thread(() =>
                    {
                        try { exit = Run(offline, justUpdated); }
                        catch (Exception ex) { Log("fatal: " + ex); exit = Fail("Something went wrong while starting cali tweaks.", ex.Message); }
                        finally { try { splash.BeginInvoke((Action)splash.Close); } catch { } }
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
            if (!offline)
            {
                Status("Checking for updates...", -1);
                try { rel = UpdateCore.ParseRelease(UpdateCore.HttpGetString(VersionUrl, CheckTimeoutMs)); Log("server version " + rel.Version + " launcher " + rel.LauncherVersion); }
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
                        Status(local == null ? "Downloading cali tweaks " + rel.Version + "..." : "Updating to " + rel.Version + "...", 0);
                        var data = UpdateCore.HttpGetBytes(rel.Url, DownloadTimeoutMs, MaxDownload, (got, total) => Status(null, total > 0 ? (int)(got * 100 / total) : -1));
                        Status("Verifying...", -1);
                        problem = UpdateCore.Verify(data, Keys.UpdatePublicKey, "app", rel.Version, rel.Sha256, rel.Signature);
                        if (problem == null)
                        {
                            UpdateCore.InstallApp(AppDir, data, rel.Version);
                            Log("installed app " + rel.Version);
                            local = rel.Version;
                        }
                        else Log("REJECTED app download: " + problem);
                    }
                    catch (Exception ex) { problem = ex.Message; Log("app download failed: " + ex.Message); }
                }
            }

            if (!File.Exists(AppCmd))
            {
                if (rel == null) return Fail("cali tweaks needs an internet connection the first time it starts, to download the app.", "Could not get the app from " + SiteUrl + ". Check your internet connection and try again.");
                return Fail("cali tweaks could not be installed.", problem == null ? "The download did not complete." : (problem == "hash mismatch" || problem == "bad signature" ? "The download did not pass the security check (" + problem + "). Nothing was installed." : problem));
            }

            ShortcutOnFirstRun();
            Status("Starting cali tweaks...", 100);
            return LaunchApp();
        }

        static int LaunchApp()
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
            Process.Start(psi);
            Log("launched app");
            return 0;
        }

        // ---------------- Self-update ----------------
        static bool SelfUpdate(ReleaseInfo rel)
        {
            var exe = Application.ExecutablePath;
            Status("Updating the launcher...", 0);
            var data = UpdateCore.HttpGetBytes(rel.LauncherUrl, DownloadTimeoutMs, MaxDownload, (got, total) => Status(null, total > 0 ? (int)(got * 100 / total) : -1));
            var problem = UpdateCore.Verify(data, Keys.UpdatePublicKey, "launcher", rel.LauncherVersion, rel.LauncherSha256, rel.LauncherSignature);
            if (problem != null) { Log("REJECTED launcher download: " + problem); return false; }
            var fresh = exe + ".new";
            var old = exe + ".old";
            File.WriteAllBytes(fresh, data);
            try { if (File.Exists(old)) File.Delete(old); } catch { old = exe + "." + DateTime.UtcNow.Ticks + ".old"; }
            File.Move(exe, old);   // a running exe can be renamed, just not overwritten
            try { File.Move(fresh, exe); }
            catch { File.Move(old, exe); throw; }
            Log("launcher updated to " + rel.LauncherVersion);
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
                var marker = Path.Combine(BaseDir, "shortcuts.done");
                if (File.Exists(marker) || !File.Exists(InstalledExe)) return;
                var programs = Environment.GetFolderPath(Environment.SpecialFolder.Programs);
                var desktop = Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory);
                MakeShortcut(Path.Combine(programs, "cali tweaks.lnk"));
                MakeShortcut(Path.Combine(desktop, "cali tweaks.lnk"));
                File.WriteAllText(marker, DateTime.UtcNow.ToString("o"));
            }
            catch (Exception ex) { Log("shortcut: " + ex.Message); }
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
                lt.InvokeMember("Description", BindingFlags.SetProperty, null, lnk, new object[] { "cali tweaks - Windows tuned for games" });
                lt.InvokeMember("Save", BindingFlags.InvokeMethod, null, lnk, null);
                Marshal.FinalReleaseComObject(lnk);
            }
            finally { Marshal.FinalReleaseComObject(sh); }
        }

        // ---------------- UI helpers ----------------
        static void Status(string text, int percent)
        {
            var s = splash;
            if (s == null || s.IsDisposed) return;
            try { s.BeginInvoke((Action)(() => s.SetStatus(text, percent))); } catch { }
        }

        static int Fail(string title, string detail)
        {
            Log("FAIL: " + title + " | " + detail);
            var s = splash;
            Action show = () => MessageBox.Show(s, title + "\n\n" + detail + "\n\nIf this keeps happening, download cali tweaks again from " + SiteUrl + " or ask in our Discord.",
                "cali tweaks", MessageBoxButtons.OK, MessageBoxIcon.Error);
            try { if (s != null && !s.IsDisposed) s.Invoke(show); else show(); } catch { }
            return 1;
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

    /// <summary>Small branded splash: logo, name, status line and a thin red progress bar.</summary>
    sealed class Splash : Form
    {
        static readonly Color Bg = Color.FromArgb(12, 12, 15);
        static readonly Color Border = Color.FromArgb(40, 40, 48);
        static readonly Color Red = Color.FromArgb(224, 25, 43);
        readonly Label status;
        readonly System.Windows.Forms.Timer anim;
        int percent = -1;
        float phase;
        readonly float k = 1f;   // DPI scale (Control.DeviceDpi needs .NET 4.7, so measure it ourselves)
        Image logo;

        public Splash()
        {
            Text = "cali tweaks";
            FormBorderStyle = FormBorderStyle.None;
            StartPosition = FormStartPosition.CenterScreen;
            AutoScaleMode = AutoScaleMode.Dpi;
            AutoScaleDimensions = new SizeF(96F, 96F);
            ClientSize = new Size(420, 230);
            BackColor = Bg;
            ShowInTaskbar = true;
            DoubleBuffered = true;
            try { using (var g = CreateGraphics()) k = g.DpiX / 96f; } catch { }
            try { Icon = Icon.ExtractAssociatedIcon(Application.ExecutablePath); } catch { }
            try
            {
                using (var s = Assembly.GetExecutingAssembly().GetManifestResourceStream("CaliTweaks.logo.png"))
                    if (s != null) logo = Image.FromStream(new MemoryStream(ReadAll(s)));
            }
            catch { }

            var title = new Label
            {
                Text = "cali tweaks",
                ForeColor = Color.White,
                Font = new Font("Segoe UI Semibold", 15F, FontStyle.Bold),
                AutoSize = false,
                TextAlign = ContentAlignment.MiddleCenter,
                Bounds = new Rectangle(0, 112, 420, 34),
                BackColor = Color.Transparent,
            };
            status = new Label
            {
                Text = "Starting...",
                ForeColor = Color.FromArgb(160, 160, 172),
                Font = new Font("Segoe UI", 9.5F),
                AutoSize = false,
                TextAlign = ContentAlignment.MiddleCenter,
                Bounds = new Rectangle(0, 150, 420, 22),
                BackColor = Color.Transparent,
            };
            var ver = new Label
            {
                Text = "v" + Program.LauncherVersion,
                ForeColor = Color.FromArgb(90, 90, 100),
                Font = new Font("Segoe UI", 8F),
                AutoSize = true,
                Location = new Point(12, 206),
                BackColor = Color.Transparent,
            };
            Controls.Add(title); Controls.Add(status); Controls.Add(ver);
            anim = new System.Windows.Forms.Timer { Interval = 16 };
            anim.Tick += delegate { phase += 0.012f; if (phase > 1.4f) phase = -0.4f; Invalidate(BarRect()); };
            anim.Start();
            MouseDown += DragMove;
        }

        static byte[] ReadAll(Stream s) { using (var ms = new MemoryStream()) { s.CopyTo(ms); return ms.ToArray(); } }

        public void SetStatus(string text, int pct)
        {
            if (text != null) status.Text = text;
            percent = pct;
            Invalidate(BarRect());
        }

        Rectangle BarRect()
        {
            return new Rectangle((int)(60 * k), (int)(186 * k), (int)(300 * k), Math.Max(3, (int)(4 * k)));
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
                var gr = new RectangleF(210 * k - 90 * k, 58 * k - 70 * k, 180 * k, 140 * k);
                path.AddEllipse(gr);
                using (var pgb = new PathGradientBrush(path) { CenterColor = Color.FromArgb(70, Red), SurroundColors = new[] { Color.FromArgb(0, Red) } })
                    g.FillPath(pgb, path);
            }
            if (logo != null) g.DrawImage(logo, new RectangleF(210 * k - 38 * k, 24 * k, 76 * k, 76 * k));
            using (var pen = new Pen(Border)) g.DrawRectangle(pen, 0, 0, ClientSize.Width - 1, ClientSize.Height - 1);
            var bar = BarRect();
            using (var track = new SolidBrush(Color.FromArgb(34, 34, 40))) g.FillRectangle(track, bar);
            using (var fill = new SolidBrush(Red))
            {
                if (percent >= 0)
                    g.FillRectangle(fill, bar.X, bar.Y, bar.Width * Math.Min(100, percent) / 100, bar.Height);
                else
                {
                    float w = bar.Width * 0.3f, x = bar.X + phase * bar.Width;
                    float x0 = Math.Max(bar.X, x), x1 = Math.Min(bar.Right, x + w);
                    if (x1 > x0) g.FillRectangle(fill, x0, bar.Y, x1 - x0, bar.Height);
                }
            }
        }

        [DllImport("user32.dll")] static extern bool ReleaseCapture();
        [DllImport("user32.dll")] static extern IntPtr SendMessage(IntPtr h, int msg, IntPtr w, IntPtr l);
        void DragMove(object sender, MouseEventArgs e)
        {
            if (e.Button != MouseButtons.Left) return;
            ReleaseCapture(); SendMessage(Handle, 0xA1, (IntPtr)2, IntPtr.Zero);
        }

        protected override void Dispose(bool disposing)
        {
            if (disposing) { anim.Dispose(); if (logo != null) logo.Dispose(); }
            base.Dispose(disposing);
        }
    }
}
