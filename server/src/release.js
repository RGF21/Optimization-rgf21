// Signed app releases for the RGF21.exe launcher/updater (formerly CaliTweaks.exe; old copies still update from here).
// The launcher accepts a file only if its SHA-256 matches version.json AND the RSA-SHA256 (PKCS#1 v1.5)
// signature over "cali-tweaks-update|v1|<kind>|<version>|<sha256 hex>" verifies with the public key
// built into the exe. The private key (UPDATE_SIGNING_KEY_FILE) never leaves the server and is
// separate from the HWID token key.
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';

export const SIGN_PREFIX = 'cali-tweaks-update|v1|';
export const signedMessage = (kind, version, sha256) => Buffer.from(`${SIGN_PREFIX}${kind}|${version}|${sha256.toLowerCase()}`, 'utf8');
export const sha256Hex = (buf) => crypto.createHash('sha256').update(buf).digest('hex');

export function signRelease(privateKey, kind, version, sha256) {
  return crypto.sign('sha256', signedMessage(kind, version, sha256), { key: privateKey, padding: crypto.constants.RSA_PKCS1_PADDING }).toString('base64');
}
export function verifyRelease(publicKey, kind, version, sha256, signatureB64) {
  try {
    return crypto.verify('sha256', signedMessage(kind, version, sha256), { key: publicKey, padding: crypto.constants.RSA_PKCS1_PADDING }, Buffer.from(signatureB64 || '', 'base64'));
  } catch { return false; }
}

/** "4.0" / "4.0.1" / "v4.1" -> [4,0,1,0]; invalid -> null. Same rules as the launcher. */
export function parseVersion(s) {
  const m = /^v?(\d{1,6}(?:\.\d{1,6}){0,3})$/.exec(String(s ?? '').trim());
  if (!m) return null;
  const p = m[1].split('.').map(Number);
  while (p.length < 4) p.push(0);
  return p;
}
export function compareVersions(a, b) {
  const x = parseVersion(a), y = parseVersion(b);
  if (!x || !y) throw new Error(`bad version: ${!x ? a : b}`);
  for (let i = 0; i < 4; i++) if (x[i] !== y[i]) return x[i] < y[i] ? -1 : 1;
  return 0;
}

/** $AppVersion = '4.0' from the .cmd. */
export function appVersionOf(cmdText) {
  const m = /^\$AppVersion\s*=\s*['"]([^'"]+)['"]/m.exec(cmdText);
  return m ? m[1].trim() : null;
}

/** FileVersion from a PE's VS_VERSION_INFO (UTF-16LE "FileVersion\0" + value). */
export function exeVersionOf(buf) {
  const key = Buffer.from('FileVersion\0', 'utf16le');
  let i = buf.indexOf(key);
  if (i < 0) return null;
  i += key.length;
  while (i < buf.length - 1 && buf.readUInt16LE(i) === 0) i += 2;   // padding to 32-bit
  let s = '';
  while (i < buf.length - 1) { const c = buf.readUInt16LE(i); if (!c) break; s += String.fromCharCode(c); i += 2; }
  const v = parseVersion(s.trim());
  return v ? v.slice(0, 3).join('.') : null;
}

export function isPE(buf) {
  if (buf.length < 0x40 || buf.toString('latin1', 0, 2) !== 'MZ') return false;
  const off = buf.readUInt32LE(0x3c);
  return off + 4 <= buf.length && buf.toString('latin1', off, off + 4) === 'PE\0\0';
}

export function loadUpdateKey(file, { create = false } = {}) {
  if (!fs.existsSync(file)) {
    if (!create) throw new Error(`Update signing key not found at ${file}. Create it with: npm run gen-update-key`);
    const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 3072, publicExponent: 0x10001 });
    fs.mkdirSync(path.dirname(path.resolve(file)), { recursive: true });
    fs.writeFileSync(file, privateKey.export({ type: 'pkcs8', format: 'pem' }), { mode: 0o600, flag: 'wx' });
  }
  return crypto.createPrivateKey(fs.readFileSync(file));
}

/** Public key in the .NET XML form the launcher embeds. */
export function publicKeyXml(key) {
  const jwk = crypto.createPublicKey(key).export({ format: 'jwk' });
  const b64 = (u) => Buffer.from(u, 'base64url').toString('base64');
  return `<RSAKeyValue><Modulus>${b64(jwk.n)}</Modulus><Exponent>${b64(jwk.e)}</Exponent></RSAKeyValue>`;
}

export function readVersionJson(dir) {
  try { return JSON.parse(fs.readFileSync(path.join(dir, 'version.json'), 'utf8')); } catch { return null; }
}

/** Write a file via a temp file + rename, so readers never see half a file. */
export function writeAtomic(file, data, mode = 0o644) {
  const tmp = `${file}.tmp-${process.pid}`;
  fs.writeFileSync(tmp, data, { mode });
  fs.renameSync(tmp, file);
}

/**
 * Publishes a release into `downloadsDir`:
 *   releases/rgf21-<v>.cmd (immutable), rgf21.cmd + cali-tweaks.cmd (latest, for /download/cmd),
 *   optionally releases/RGF21-<v>.exe + RGF21.exe (+ CaliTweaks.exe, the pre-rename name), and version.json (written last).
 */
export function publish({ downloadsDir, siteUrl, privateKey, cmdBuf, exeBuf, version, launcherVersion, notes = '', force = false }) {
  const rel = path.join(downloadsDir, 'releases');
  fs.mkdirSync(rel, { recursive: true });
  const prev = readVersionJson(downloadsDir) || {};
  const out = { ...prev };
  const cmdText = cmdBuf ? cmdBuf.toString('latin1') : null;

  if (cmdBuf) {
    if (!cmdText.startsWith('<# :')) throw new Error('That does not look like the RGF21 .cmd (missing launcher header).');
    version = version || appVersionOf(cmdText);
    if (!parseVersion(version)) throw new Error('No valid version: pass --version or set $AppVersion in the .cmd.');
    if (prev.version && !force && compareVersions(version, prev.version) <= 0) {
      throw new Error(`Version ${version} is not newer than the published ${prev.version}. Bump $AppVersion in the .cmd (or use --force to re-publish).`);
    }
    const sha = sha256Hex(cmdBuf);
    const name = `rgf21-${version}.cmd`;
    writeAtomic(path.join(rel, name), cmdBuf);
    writeAtomic(path.join(downloadsDir, 'rgf21.cmd'), cmdBuf);
    writeAtomic(path.join(downloadsDir, 'cali-tweaks.cmd'), cmdBuf);   // legacy name (SITE_DOWNLOAD_FILE default)
    Object.assign(out, { version, url: `${siteUrl}/releases/${name}`, sha256: sha, signature: signRelease(privateKey, 'app', version, sha), notes: notes || '', size: cmdBuf.length });
  }
  if (exeBuf) {
    if (!isPE(exeBuf)) throw new Error('The launcher file is not a Windows .exe.');
    launcherVersion = launcherVersion || exeVersionOf(exeBuf);
    if (!parseVersion(launcherVersion)) throw new Error('Could not read the launcher version - pass --launcher-version.');
    if (prev.launcherVersion && !force && compareVersions(launcherVersion, prev.launcherVersion) < 0) {
      throw new Error(`Launcher ${launcherVersion} is older than the published ${prev.launcherVersion}.`);
    }
    const sha = sha256Hex(exeBuf);
    const name = `RGF21-${launcherVersion}.exe`;
    writeAtomic(path.join(rel, name), exeBuf);
    writeAtomic(path.join(downloadsDir, 'RGF21.exe'), exeBuf);
    writeAtomic(path.join(downloadsDir, 'CaliTweaks.exe'), exeBuf);   // legacy name, kept for old links
    Object.assign(out, { launcherVersion, launcherUrl: `${siteUrl}/releases/${name}`, launcherSha256: sha, launcherSignature: signRelease(privateKey, 'launcher', launcherVersion, sha) });
  }
  if (!out.version) throw new Error('Publish the app .cmd at least once before publishing only a launcher.');
  out.published = new Date().toISOString();
  writeAtomic(path.join(downloadsDir, 'version.json'), JSON.stringify(out, null, 2) + '\n');
  return out;
}
