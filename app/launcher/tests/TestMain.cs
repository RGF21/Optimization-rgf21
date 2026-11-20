using System;
using System.IO;
using System.Text;
using System.Text.RegularExpressions;
using CaliTweaks.Launcher;

static class TestMain
{
    static int fails, passes;
    static void Check(bool ok, string name) { if (ok) passes++; else fails++; Console.WriteLine((ok ? "PASS " : "FAIL ") + name); }
    static string J(string json, string key) { return Regex.Match(json, "\"" + key + "\":\"([^\"]*)\"").Groups[1].Value; }

    static int Main(string[] args)
    {
        // Versions
        Check(UpdateCore.IsNewer("4.1", "4.0"), "4.1 > 4.0");
        Check(UpdateCore.IsNewer("4.0.1", "4.0"), "4.0.1 > 4.0");
        Check(!UpdateCore.IsNewer("4.0", "4.0.0"), "4.0 == 4.0.0");
        Check(!UpdateCore.IsNewer("3.9", "4.0"), "3.9 not newer");
        Check(UpdateCore.IsNewer("4.0", null), "anything > nothing installed");
        Check(!UpdateCore.IsNewer("garbage", null), "invalid remote never installs");
        Check(UpdateCore.IsNewer("10.0", "9.9"), "numeric not lexical");

        // Signatures made by the server code (node src/release.js)
        var fx = File.ReadAllText("fixtures.json");
        var data = File.ReadAllBytes("fixture.cmd");
        string pub = J(fx, "pub").Replace("\\u003c", "<").Replace("\\u003e", ">"), ver = J(fx, "version"), sha = J(fx, "sha256"), sig = J(fx, "signature");
        Check(UpdateCore.Verify(data, pub, "app", ver, sha, sig) == null, "genuine signed file accepted");
        var tampered = (byte[])data.Clone(); tampered[tampered.Length - 3] ^= 1;
        Check(UpdateCore.Verify(tampered, pub, "app", ver, sha, sig) == "hash mismatch", "tampered file rejected (hash)");
        var tsha = UpdateCore.Sha256Hex(tampered);
        Check(UpdateCore.Verify(tampered, pub, "app", ver, tsha, sig) == "bad signature", "tampered file + matching hash rejected (signature)");
        Check(UpdateCore.Verify(data, pub, "app", ver, sha, J(fx, "otherKeySignature")) == "bad signature", "signature from another key rejected");
        Check(UpdateCore.Verify(data, pub, "app", ver, sha, J(fx, "launcherKindSignature")) == "bad signature", "launcher signature can't be used for app");
        Check(UpdateCore.Verify(data, pub, "app", "10.0", sha, sig) == "bad signature", "signature can't be replayed under another version");
        Check(UpdateCore.Verify(data, pub, "app", ver, sha, "") == "bad signature", "missing signature rejected");
        Check(UpdateCore.Verify(data, Keys.UpdatePublicKey, "app", ver, sha, sig) == "bad signature", "test signature rejected by the real embedded key");
        Check(!UpdateCore.IsAllowedUrl("http://rgf21.com/x"), "http url refused");
        Check(UpdateCore.IsAllowedUrl("https://rgf21.com/releases/x.cmd"), "https url allowed");

        // Install / local state
        var dir = Path.Combine(Path.GetTempPath(), "cali-test-" + Guid.NewGuid().ToString("N"));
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

        // Live: the real endpoint + real embedded key
        if (args.Length > 0 && args[0] == "--live")
        {
            var rel = UpdateCore.ParseRelease(UpdateCore.HttpGetString("https://rgf21.com/api/version", 6000));
            Console.WriteLine("live version " + rel.Version + ", launcher " + rel.LauncherVersion);
            var file = UpdateCore.HttpGetBytes(rel.Url, 60000, 64L << 20, null);
            Check(UpdateCore.Verify(file, Keys.UpdatePublicKey, "app", rel.Version, rel.Sha256, rel.Signature) == null, "LIVE app release verifies with the embedded key");
            var bad = (byte[])file.Clone(); bad[bad.Length / 2] ^= 0x20;
            Check(UpdateCore.Verify(bad, Keys.UpdatePublicKey, "app", rel.Version, rel.Sha256, rel.Signature) != null, "LIVE tampered app rejected");
            Check(UpdateCore.Verify(bad, Keys.UpdatePublicKey, "app", rel.Version, UpdateCore.Sha256Hex(bad), rel.Signature) == "bad signature", "LIVE tampered app + forged hash rejected");
            if (rel.LauncherUrl != null)
            {
                var exe = UpdateCore.HttpGetBytes(rel.LauncherUrl, 60000, 64L << 20, null);
                Check(UpdateCore.Verify(exe, Keys.UpdatePublicKey, "launcher", rel.LauncherVersion, rel.LauncherSha256, rel.LauncherSignature) == null, "LIVE launcher release verifies");
            }
            var d2 = Path.Combine(Path.GetTempPath(), "cali-live-" + Guid.NewGuid().ToString("N"));
            UpdateCore.InstallApp(d2, file, rel.Version);
            Check(UpdateCore.EffectiveLocalVersion(d2) == rel.Version && !UpdateCore.IsNewer(rel.Version, UpdateCore.EffectiveLocalVersion(d2)), "LIVE install, then no update needed");
            Directory.Delete(d2, true);
        }
        Console.WriteLine(passes + " passed, " + fails + " failed");
        return fails == 0 ? 0 : 1;
    }
}
