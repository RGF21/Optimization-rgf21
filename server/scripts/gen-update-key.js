// Creates the UPDATE signing key (once) and prints the PUBLIC key that is built into RGF21.exe.
// This key is separate from the HWID key. An existing key is kept, never overwritten.
// Back it up: if it is lost, already-installed launchers can no longer accept updates.
import 'dotenv/config';
import fs from 'node:fs';
import { loadUpdateKey, publicKeyXml } from '../src/release.js';

const file = (process.env.UPDATE_SIGNING_KEY_FILE || './data/update-signing-key.pem').trim();
const existed = fs.existsSync(file);
const key = loadUpdateKey(file, { create: true });
console.log(existed ? `Using the existing update key at ${file}` : `Created a new update signing key at ${file} (back it up!)`);
console.log('Public key for the launcher (Keys.cs):');
console.log(publicKeyXml(key));
