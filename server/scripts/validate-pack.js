// Checks BOTH server-side packs before you restart the bot (npm run validate-pack):
//   Premium pack: PREMIUM_PACK_DIR or ./premium   (tweaks.json, engine.ps1, ui.ps1)
//   Free pack:    FREE_PACK_DIR or ./free         (engine.ps1, ui-bench.ps1, ui-net.ps1)
// Exit code 0 = both OK, 1 = errors (the bot would answer 503 pack_unavailable for that pack).
import 'dotenv/config';
import fs from 'node:fs';
import path from 'node:path';
import { validatePack } from '../src/pack.js';
import { validateFreePack, readFreePack } from '../src/free-pack.js';

const premiumDir = process.env.PREMIUM_PACK_DIR || './premium';
const freeDir = process.env.FREE_PACK_DIR || './free';
let failed = false;
const read = (dir, f) => fs.readFileSync(path.join(dir, f), 'utf8').replace(/\r\n/g, '\n');

let prem = null;
try {
  prem = { tweaks: JSON.parse(read(premiumDir, 'tweaks.json')), engine: read(premiumDir, 'engine.ps1'), ui: read(premiumDir, 'ui.ps1') };
} catch (e) { console.log(`ERROR (Premium): ${e.message}`); failed = true; }
if (prem) {
  const r = validatePack(prem);
  for (const w of r.warnings) console.log(`warning (Premium): ${w}`);
  for (const e of r.errors) console.log(`ERROR (Premium): ${e}`);
  if (r.errors.length) failed = true;
  else console.log(`Premium pack OK: ${r.count} tweaks, ${r.engineFunctions} engine + ${r.uiFunctions} UI functions.`);
}

let free = null;
try { free = readFreePack(freeDir); } catch (e) { console.log(`ERROR (free): ${e.message}`); failed = true; }
if (free) {
  const r = validateFreePack(free, prem ? { premiumEngine: prem.engine, premiumUi: prem.ui, premiumTweaks: prem.tweaks } : {});
  for (const w of r.warnings) console.log(`warning (free): ${w}`);
  for (const e of r.errors) console.log(`ERROR (free): ${e}`);
  if (r.errors.length) failed = true;
  else console.log(`Free pack OK: ${r.count} tweaks, ${r.functions} functions.`);
}
if (failed) { console.log('\nFix the errors above, then run this again.'); process.exit(1); }
console.log('The bot picks up pack changes on the next request - no restart and no new app release needed.');
