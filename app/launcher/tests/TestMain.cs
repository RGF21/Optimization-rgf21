// Tests for the launcher's install core (UpdateCore). Run: cd app/launcher/tests && dotnet run
using System;
using System.IO;
using System.Text;
using CaliTweaks.Launcher;

static class TestMain
{
    static int fails, passes;
    static void Check(bool ok, string name) { if (ok) passes++; else fails++; Console.WriteLine((ok ? "PASS " : "FAIL ") + name); }

    static int Main(string[] args)
    {
        // Versions
        Check(UpdateCore.IsNewer("4.1", "4.0"), "4.1 > 4.0");
        Check(UpdateCore.IsNewer("4.0.1", "4.0"), "4.0.1 > 4.0");
        Check(!UpdateCore.IsNewer("4.0", "4.0.0"), "4.0 == 4.0.0");
        Check(!UpdateCore.IsNewer("3.9", "4.0"), "3.9 not newer");
        Check(UpdateCore.IsNewer("4.0", null), "anything > nothing installed");
        Check(!UpdateCore.IsNewer("garbage", null), "invalid version never installs");
        Check(UpdateCore.IsNewer("10.0", "9.9"), "numeric not lexical");
        Check(UpdateCore.IsNewer("5.0.0", "4.5.1"), "5.0.0 replaces the last server-era app 4.5.1");

        // Hashes
        Check(UpdateCore.Sha256Hex(Encoding.ASCII.GetBytes("abc")) == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad", "sha256 of 'abc'");

        // Install / local state
        var data = Encoding.ASCII.GetBytes("$AppVersion = '9.9'\r\n");
        var dir = Path.Combine(Path.GetTempPath(), "rgf21-test-" + Guid.NewGuid().ToString("N"));
        Check(UpdateCore.EffectiveLocalVersion(dir) == null, "nothing installed");
        UpdateCore.InstallApp(dir, data, "9.9");
        Check(UpdateCore.EffectiveLocalVersion(dir) == "9.9", "installed 9.9");
        UpdateCore.InstallApp(dir, Encoding.ASCII.GetBytes("v2"), "10.0");
        Check(UpdateCore.EffectiveLocalVersion(dir) == "10.0" && File.ReadAllText(Path.Combine(dir, "cali-tweaks.cmd")) == "v2", "replaced with 10.0");
        Check(!File.Exists(Path.Combine(dir, "cali-tweaks.cmd.new")) && !File.Exists(Path.Combine(dir, "cali-tweaks.cmd.bak")), "no temp files left");
        File.AppendAllText(Path.Combine(dir, "cali-tweaks.cmd"), "x");
        Check(UpdateCore.EffectiveLocalVersion(dir) == null, "locally modified copy is re-installed");
        Directory.Delete(dir, true);

        Check(UpdateCore.PowerShellArgs(@"C:\Users\O'Neil\AppData\Local\CaliTweaks\app\cali-tweaks.cmd") ==
            "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command \"& ([scriptblock]::Create([IO.File]::ReadAllText('C:\\Users\\O''Neil\\AppData\\Local\\CaliTweaks\\app\\cali-tweaks.cmd'))) 'C:\\Users\\O''Neil\\AppData\\Local\\CaliTweaks\\app\\cali-tweaks.cmd'\"",
            "PowerShell args match the .cmd launcher (quote escaping)");

        // The release app the launcher embeds (when it has been built)
        var rel = Path.Combine("..", "..", "..", "release", "rgf21.cmd");
        if (File.Exists(rel))
        {
            var text = File.ReadAllText(rel);
            Check(System.Text.RegularExpressions.Regex.IsMatch(text, @"(?m)^\$AppVersion = '[0-9.]+'"), "release app has a version");
            Check(text.Contains("$script:LocalPackData = @{"), "release app has the packs embedded");
            Check(!text.Contains("rgf21.com"), "release app never calls rgf21.com");
        }
        Console.WriteLine(passes + " passed, " + fails + " failed");
        return fails == 0 ? 0 : 1;
    }
}
