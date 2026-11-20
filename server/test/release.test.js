import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import crypto from 'node:crypto';
import { publish, verifyRelease, sha256Hex, compareVersions, appVersionOf, exeVersionOf, isPE, readVersionJson, publicKeyXml } from '../src/release.js';

const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const pub = crypto.createPublicKey(privateKey);
const cmd = (v) => Buffer.from(`<# : cali tweaks\r\n@echo off\r\n#>\r\nparam([string]$SelfPath)\r\n$AppVersion = '${v}'\r\n`);
// Tiny fake PE with a VS_VERSION_INFO-like FileVersion string.
function fakeExe(v) {
  const b = Buffer.alloc(0x200); b.write('MZ', 0, 'latin1'); b.writeUInt32LE(0x80, 0x3c); b.write('PE\0\0', 0x80, 'latin1');
  return Buffer.concat([b, Buffer.from('FileVersion\0', 'utf16le'), Buffer.alloc(2), Buffer.from(`${v}.0\0`, 'utf16le')]);
}

test('versions and parsing', () => {
  assert.equal(compareVersions('4.1', '4.0'), 1);
  assert.equal(compareVersions('4.0', '4.0.0'), 0);
  assert.equal(compareVersions('10.0', '9.9'), 1);
  assert.equal(appVersionOf(cmd('4.0').toString()), '4.0');
  assert.equal(exeVersionOf(fakeExe('1.2.3')), '1.2.3');
  assert.ok(isPE(fakeExe('1.0.0'))); assert.ok(!isPE(Buffer.from('hello world, not an exe at all......................................')));
  assert.match(publicKeyXml(privateKey), /^<RSAKeyValue><Modulus>[A-Za-z0-9+/=]+<\/Modulus><Exponent>AQAB<\/Exponent><\/RSAKeyValue>$/);
});

test('publish signs the app and launcher, refuses downgrades, and signatures reject tampering', () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'rel-'));
  const out = publish({ downloadsDir: dir, siteUrl: 'https://rgf21.com', privateKey, cmdBuf: cmd('4.0'), exeBuf: fakeExe('1.0.0'), notes: 'first' });
  assert.equal(out.version, '4.0'); assert.equal(out.url, 'https://rgf21.com/releases/rgf21-4.0.cmd');
  assert.equal(out.launcherVersion, '1.0.0'); assert.equal(out.launcherUrl, 'https://rgf21.com/releases/RGF21-1.0.0.exe');
  assert.deepEqual(readVersionJson(dir).sha256, sha256Hex(cmd('4.0')));
  assert.ok(fs.existsSync(path.join(dir, 'releases', 'rgf21-4.0.cmd')) && fs.existsSync(path.join(dir, 'RGF21.exe')) && fs.existsSync(path.join(dir, 'CaliTweaks.exe')) && fs.existsSync(path.join(dir, 'rgf21.cmd')) && fs.existsSync(path.join(dir, 'cali-tweaks.cmd')));
  assert.ok(verifyRelease(pub, 'app', '4.0', out.sha256, out.signature));
  assert.ok(verifyRelease(pub, 'launcher', '1.0.0', out.launcherSha256, out.launcherSignature));
  const bad = cmd('4.0'); bad[5] ^= 1;
  assert.ok(!verifyRelease(pub, 'app', '4.0', sha256Hex(bad), out.signature), 'tampered file');
  assert.ok(!verifyRelease(pub, 'launcher', '4.0', out.sha256, out.signature), 'wrong kind');
  assert.ok(!verifyRelease(pub, 'app', '4.1', out.sha256, out.signature), 'wrong version');
  assert.throws(() => publish({ downloadsDir: dir, siteUrl: 'https://rgf21.com', privateKey, cmdBuf: cmd('4.0') }), /not newer/);
  assert.throws(() => publish({ downloadsDir: dir, siteUrl: 'https://rgf21.com', privateKey, cmdBuf: Buffer.from('echo hi') }), /launcher header/);
  const o2 = publish({ downloadsDir: dir, siteUrl: 'https://rgf21.com', privateKey, cmdBuf: cmd('4.1') });
  assert.equal(o2.version, '4.1'); assert.equal(o2.launcherVersion, '1.0.0', 'launcher entry kept');
});
