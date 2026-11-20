// cali tweaks launcher - update logic (no UI). Shared by the Windows launcher and the Linux unit tests.
// Every downloaded file must match BOTH the SHA-256 in /api/version AND an RSA (PKCS#1 v1.5, SHA-256)
// signature made with the update-signing key that only lives on the server. The signed message is
//   "cali-tweaks-update|v1|<kind>|<version>|<sha256 hex>"   (kind = "app" or "launcher")
// so a signed file can't be swapped for another kind or replayed under a different version number.
using System;
using System.Globalization;
using System.IO;
using System.Net;
using System.Runtime.Serialization;
using System.Runtime.Serialization.Json;
using System.Security.Cryptography;
using System.Text;
using System.Text.RegularExpressions;

namespace CaliTweaks.Launcher
{
    [DataContract]
    public sealed class ReleaseInfo
    {
        [DataMember(Name = "version")] public string Version;
        [DataMember(Name = "url")] public string Url;
        [DataMember(Name = "sha256")] public string Sha256;
        [DataMember(Name = "signature")] public string Signature;
        [DataMember(Name = "notes")] public string Notes;
        [DataMember(Name = "launcherVersion")] public string LauncherVersion;
        [DataMember(Name = "launcherUrl")] public string LauncherUrl;
        [DataMember(Name = "launcherSha256")] public string LauncherSha256;
        [DataMember(Name = "launcherSignature")] public string LauncherSignature;
    }

    public sealed class LocalInstall
    {
        public string Version;   // null = nothing installed
        public string Sha256;    // hash written at install time
        public bool Exists;      // the .cmd is there
    }

    public static class UpdateCore
    {
        public const string SignPrefix = "cali-tweaks-update|v1|";

        public static ReleaseInfo ParseRelease(string json)
        {
            if (string.IsNullOrWhiteSpace(json)) throw new InvalidDataException("empty version info");
            var ser = new DataContractJsonSerializer(typeof(ReleaseInfo));
            using (var ms = new MemoryStream(Encoding.UTF8.GetBytes(json)))
            {
                var r = (ReleaseInfo)ser.ReadObject(ms);
                if (r == null || ParseVersion(r.Version) == null) throw new InvalidDataException("bad version info");
                return r;
            }
        }

        /// <summary>"4.0", "4.0.1", "v4.1" -> System.Version; anything else -> null.</summary>
        public static Version ParseVersion(string s)
        {
            if (string.IsNullOrWhiteSpace(s)) return null;
            var m = Regex.Match(s.Trim(), @"^v?(\d{1,6})(\.\d{1,6}){0,3}$");
            if (!m.Success) return null;
            var t = s.Trim().TrimStart('v');
            if (t.IndexOf('.') < 0) t += ".0";
            Version v;
            return Version.TryParse(t, out v) ? Normalize(v) : null;
        }

        static Version Normalize(Version v)
        {
            return new Version(v.Major, v.Minor, Math.Max(v.Build, 0), Math.Max(v.Revision, 0));
        }

        /// <summary>True when remote is a valid version strictly newer than local (missing local = always newer).</summary>
        public static bool IsNewer(string remote, string local)
        {
            var r = ParseVersion(remote);
            if (r == null) return false;
            var l = ParseVersion(local);
            return l == null || r > l;
        }

        public static string Sha256Hex(byte[] data)
        {
            using (var sha = SHA256.Create()) return ToHex(sha.ComputeHash(data));
        }

        public static string Sha256HexFile(string path)
        {
            using (var sha = SHA256.Create())
            using (var fs = File.OpenRead(path)) return ToHex(sha.ComputeHash(fs));
        }

        static string ToHex(byte[] b)
        {
            var sb = new StringBuilder(b.Length * 2);
            foreach (var x in b) sb.Append(x.ToString("x2", CultureInfo.InvariantCulture));
            return sb.ToString();
        }

        public static byte[] SignedMessage(string kind, string version, string sha256Hex)
        {
            return Encoding.UTF8.GetBytes(SignPrefix + kind + "|" + version + "|" + sha256Hex.ToLowerInvariant());
        }

        /// <summary>Public key as "&lt;RSAKeyValue&gt;&lt;Modulus&gt;..&lt;/Modulus&gt;&lt;Exponent&gt;..&lt;/Exponent&gt;&lt;/RSAKeyValue&gt;".</summary>
        public static RSAParameters ParsePublicKey(string xml)
        {
            var mod = Regex.Match(xml ?? "", "<Modulus>([^<]+)</Modulus>");
            var exp = Regex.Match(xml ?? "", "<Exponent>([^<]+)</Exponent>");
            if (!mod.Success || !exp.Success) throw new ArgumentException("bad public key");
            return new RSAParameters { Modulus = Convert.FromBase64String(mod.Groups[1].Value.Trim()), Exponent = Convert.FromBase64String(exp.Groups[1].Value.Trim()) };
        }

        public static bool VerifySignature(string publicKeyXml, string kind, string version, string sha256Hex, string signatureB64)
        {
            try
            {
                if (string.IsNullOrEmpty(signatureB64) || !IsHex64(sha256Hex)) return false;
                var sig = Convert.FromBase64String(signatureB64);
                using (var rsa = RSA.Create())
                {
                    rsa.ImportParameters(ParsePublicKey(publicKeyXml));
                    if (rsa.KeySize < 2048) return false;
                    return rsa.VerifyData(SignedMessage(kind, version, sha256Hex), sig, HashAlgorithmName.SHA256, RSASignaturePadding.Pkcs1);
                }
            }
            catch { return false; }
        }

        public static bool IsHex64(string s)
        {
            return s != null && Regex.IsMatch(s, "^[0-9a-fA-F]{64}$");
        }

        /// <summary>Full check of downloaded bytes against the release entry. Returns null when OK, else the reason.</summary>
        public static string Verify(byte[] data, string publicKeyXml, string kind, string version, string expectedSha, string signature)
        {
            if (data == null || data.Length == 0) return "empty download";
            if (!IsHex64(expectedSha)) return "missing hash";
            var actual = Sha256Hex(data);
            if (!string.Equals(actual, expectedSha, StringComparison.OrdinalIgnoreCase)) return "hash mismatch";
            if (!VerifySignature(publicKeyXml, kind, version, actual, signature)) return "bad signature";
            return null;
        }

        public static bool IsAllowedUrl(string url)
        {
            Uri u;
#if TESTURL
            if (Uri.TryCreate(url, UriKind.Absolute, out u) && u.Scheme == Uri.UriSchemeHttp && u.Host == "127.0.0.1") return true;   // test build only
#endif
            return Uri.TryCreate(url, UriKind.Absolute, out u) && u.Scheme == Uri.UriSchemeHttps;
        }

        // ---------------- Local install ----------------
        public static LocalInstall ReadLocal(string appDir)
        {
            var li = new LocalInstall();
            li.Exists = File.Exists(Path.Combine(appDir, "cali-tweaks.cmd"));
            try
            {
                var vf = Path.Combine(appDir, "version.txt");
                if (File.Exists(vf))
                {
                    var lines = File.ReadAllLines(vf);
                    if (lines.Length > 0 && ParseVersion(lines[0]) != null) li.Version = lines[0].Trim();
                    if (lines.Length > 1 && IsHex64(lines[1].Trim())) li.Sha256 = lines[1].Trim().ToLowerInvariant();
                }
            }
            catch { }
            if (!li.Exists) li.Version = null;
            return li;
        }

        /// <summary>The installed version, or null if the .cmd is missing or no longer matches the hash it was installed with.</summary>
        public static string EffectiveLocalVersion(string appDir)
        {
            var li = ReadLocal(appDir);
            if (!li.Exists || li.Version == null) return null;
            if (li.Sha256 != null)
            {
                try { if (Sha256HexFile(Path.Combine(appDir, "cali-tweaks.cmd")) != li.Sha256) return null; } catch { return null; }
            }
            return li.Version;
        }

        /// <summary>Writes the verified file next to the target, then swaps it in with a rename (never a half-written app).</summary>
        public static void InstallApp(string appDir, byte[] verifiedData, string version)
        {
            Directory.CreateDirectory(appDir);
            var target = Path.Combine(appDir, "cali-tweaks.cmd");
            ReplaceAtomically(target, verifiedData);
            ReplaceAtomically(Path.Combine(appDir, "version.txt"), Encoding.ASCII.GetBytes(version + "\r\n" + Sha256Hex(verifiedData) + "\r\n"));
        }

        public static void ReplaceAtomically(string target, byte[] data)
        {
            var tmp = target + ".new";
            using (var fs = new FileStream(tmp, FileMode.Create, FileAccess.Write, FileShare.None))
            {
                fs.Write(data, 0, data.Length);
                fs.Flush(true);
            }
            if (File.Exists(target))
            {
                var bak = target + ".bak";
                try { File.Replace(tmp, target, bak, true); }
                catch (PlatformNotSupportedException) { File.Copy(tmp, target, true); File.Delete(tmp); }
                try { File.Delete(bak); } catch { }
            }
            else File.Move(tmp, target);
        }

        // ---------------- HTTP ----------------
        public static string UserAgent = "CaliTweaksLauncher";

        public static string HttpGetString(string url, int timeoutMs)
        {
            return Encoding.UTF8.GetString(HttpGetBytes(url, timeoutMs, 1024 * 1024, null));
        }

        /// <summary>GET with a timeout and a size cap. progress(received, total or -1).</summary>
        public static byte[] HttpGetBytes(string url, int timeoutMs, long maxBytes, Action<long, long> progress)
        {
            if (!IsAllowedUrl(url)) throw new InvalidDataException("only https downloads are allowed");
#pragma warning disable SYSLIB0014
            var req = (HttpWebRequest)WebRequest.Create(url);
#pragma warning restore SYSLIB0014
            req.Timeout = timeoutMs;
            req.ReadWriteTimeout = timeoutMs;
            req.UserAgent = UserAgent;
            req.AllowAutoRedirect = true;
            req.MaximumAutomaticRedirections = 3;
            req.AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate;
            req.Headers["Cache-Control"] = "no-cache";
            using (var resp = (HttpWebResponse)req.GetResponse())
            {
                if (resp.ResponseUri != null && !IsAllowedUrl(resp.ResponseUri.AbsoluteUri)) throw new InvalidDataException("redirected away from https");
                long total = resp.ContentLength;
                if (total > maxBytes) throw new InvalidDataException("download too large");
                using (var s = resp.GetResponseStream())
                using (var ms = new MemoryStream())
                {
                    var buf = new byte[65536];
                    int n; long got = 0;
                    while ((n = s.Read(buf, 0, buf.Length)) > 0)
                    {
                        ms.Write(buf, 0, n); got += n;
                        if (got > maxBytes) throw new InvalidDataException("download too large");
                        if (progress != null) progress(got, total);
                    }
                    return ms.ToArray();
                }
            }
        }

        /// <summary>PowerShell arguments that start the app exactly like its .cmd launcher does.</summary>
        public static string PowerShellArgs(string cmdPath)
        {
            var p = cmdPath.Replace("'", "''");
            return "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -Command \"& ([scriptblock]::Create([IO.File]::ReadAllText('" + p + "'))) '" + p + "'\"";
        }
    }
}
