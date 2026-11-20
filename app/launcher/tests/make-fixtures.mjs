// Creates test fixtures signed by the SERVER code (server/src/release.js) so the C# side is tested against it.
import crypto from 'node:crypto';
import fs from 'node:fs';
import { signRelease, sha256Hex, publicKeyXml } from '../../../server/src/release.js';
const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 3072 });
const { privateKey: other } = crypto.generateKeyPairSync('rsa', { modulusLength: 3072 });
const data = Buffer.from('<# : cali tweaks test\r\n$AppVersion = \'9.9\'\r\n');
const sha = sha256Hex(data);
fs.writeFileSync('fixture.cmd', data);
fs.writeFileSync('fixtures.json', JSON.stringify({
  pub: publicKeyXml(privateKey), version: '9.9', sha256: sha,
  signature: signRelease(privateKey, 'app', '9.9', sha),
  otherKeySignature: signRelease(other, 'app', '9.9', sha),
  launcherKindSignature: signRelease(privateKey, 'launcher', '9.9', sha),
}));
console.log('fixtures written');
