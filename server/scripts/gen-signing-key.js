// Creates the HWID token signing key (once) and prints the PUBLIC key for the app's $PremiumTokenPublicKey.
// Safe to run again: an existing key is kept, never overwritten.
import 'dotenv/config';
import fs from 'node:fs';
import path from 'node:path';
import { loadSigningKey, publicKeyXml } from '../src/hwid.js';

const file = (process.env.HWID_SIGNING_KEY_FILE || './data/hwid-signing-key.pem').trim();
fs.mkdirSync(path.dirname(path.resolve(file)), { recursive: true });
const existed = fs.existsSync(file);
const key = loadSigningKey(file, { create: true });
console.log(existed ? `Using the existing key at ${file}` : `Created a new signing key at ${file} (back it up!)`);
console.log('Paste this into the app as $PremiumTokenPublicKey:');
console.log(publicKeyXml(key));
