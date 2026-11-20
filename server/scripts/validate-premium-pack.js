// Checks the server-side Premium pack before you restart the bot:
//   node scripts/validate-premium-pack.js            (uses PREMIUM_PACK_DIR or ./premium)
//   node scripts/validate-premium-pack.js ./premium
// Exit code 0 = OK (the bot will serve it), 1 = errors (the bot would answer 503 pack_unavailable).
import 'dotenv/config';
import fs from 'node:fs';
import path from 'node:path';
import { validatePack } from '../src/pack.js';

const dir = process.argv[2] || process.env.PREMIUM_PACK_DIR || './premium';
const read = (f) => fs.readFileSync(path.join(dir, f), 'utf8').replace(/\r\n/g, '\n');
let tweaks;
try { tweaks = JSON.parse(read('tweaks.json')); } catch (e) { console.error(`tweaks.json: ${e.message}`); process.exit(1); }
let engine = ''; let ui = '';
try { engine = read('engine.ps1'); } catch { console.error('engine.ps1 is missing'); process.exit(1); }
try { ui = read('ui.ps1'); } catch { console.error('ui.ps1 is missing'); process.exit(1); }
const r = validatePack({ tweaks, engine, ui });
for (const w of r.warnings) console.log(`warning: ${w}`);
for (const e of r.errors) console.log(`ERROR: ${e}`);
if (r.errors.length) { console.log(`\n${r.errors.length} error(s) - fix them, then run this again.`); process.exit(1); }
const byCat = {};
for (const t of tweaks) byCat[t.Cat] = (byCat[t.Cat] || 0) + 1;
console.log(`OK: ${r.count} Premium tweaks (${Object.entries(byCat).map(([k, v]) => `${k} ${v}`).join(', ')}), ${r.engineFunctions} engine + ${r.uiFunctions} UI functions.`);
console.log('The bot picks up changes on the next pack request - no restart and no new app release needed.');
