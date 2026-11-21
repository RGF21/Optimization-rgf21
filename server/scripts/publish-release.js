// Ship an update:  node scripts/publish-release.js path/to/rgf21.cmd [--exe path/to/RGF21.exe]
//                  [--version 4.1] [--launcher-version 1.0.1] [--notes "What changed"] [--force] [--post-now]
// --notes: 3-5 short, plain lines for gamers (what #updates will show). No jargon, hashes,
// or internal detail. The digest shortens long notes automatically, but short notes read better.
// The #updates announcement is QUEUED for the daily digest (20:00 Europe/Luxembourg, one post per day).
// --post-now posts this release immediately instead (urgent fixes only).
// Staff-only #staff-updates always gets the full details right away (one post per version).
// Signs the file(s) with the update key, copies them into downloads/ and writes downloads/version.json.
// Every RGF21.exe picks the new version up the next time it starts. No restart of the bot needed.
import 'dotenv/config';
import fs from 'node:fs';
import path from 'node:path';
import { loadUpdateKey, publish } from '../src/release.js';
import { announceAppRelease, enqueueRelease, freeCategoryLines } from '../src/updates.js';
import { openDb } from '../src/db.js';
import { postStaffRelease, postStaffEmbed } from '../src/staff-updates.js';

const args = process.argv.slice(2);
const flag = (n) => { const i = args.indexOf(n); if (i < 0) return undefined; const v = args[i + 1]; args.splice(i, 2); return v; };
const bool = (n) => { const i = args.indexOf(n); if (i < 0) return false; args.splice(i, 1); return true; };
const exe = flag('--exe');
const version = flag('--version');
const launcherVersion = flag('--launcher-version');
const notes = flag('--notes') || '';
const freeCategoriesRaw = flag('--free-categories') || '';
const force = bool('--force');
const postNow = bool('--post-now');
const cmd = args[0];
if (!cmd && !exe) {
  console.error('Usage: node scripts/publish-release.js <rgf21.cmd> [--exe RGF21.exe] [--version X] [--launcher-version X] [--notes "3-5 short plain lines"] [--free-categories NVIDIA,Fortnite] [--force] [--post-now]');
  process.exit(2);
}
try {
  const downloadsDir = path.resolve((process.env.DOWNLOADS_DIR || './downloads').trim());
  const siteUrl = (process.env.SITE_URL || 'https://rgf21.com').trim().replace(/\/+$/, '');
  const privateKey = loadUpdateKey((process.env.UPDATE_SIGNING_KEY_FILE || './data/update-signing-key.pem').trim());
  const out = publish({
    downloadsDir, siteUrl, privateKey, force, notes, version, launcherVersion,
    cmdBuf: cmd ? fs.readFileSync(cmd) : null,
    exeBuf: exe ? fs.readFileSync(exe) : null,
  });
  console.log(`Published app ${out.version} (sha256 ${out.sha256.slice(0, 16)}...)` + (out.launcherVersion ? `, launcher ${out.launcherVersion}` : ''));
  console.log(`Live at ${siteUrl}/api/version`);
  const freeCategories = freeCategoriesRaw.split(',').map((s) => s.trim()).filter(Boolean);
  const db = openDb((process.env.DATABASE_PATH || './data/premium.db').trim());
  try {
    if (postNow) {
      const token = (process.env.DISCORD_TOKEN || '').trim();
      const guildId = (process.env.DISCORD_GUILD_ID || '').trim();
      if (!token || !guildId) throw new Error('DISCORD_TOKEN or DISCORD_GUILD_ID is missing');
      const posted = await announceAppRelease({ token, guildId, db, version: out.version, notes, freeCategories, force: true });
      console.log(`Updates channel: posted ${out.version} now (--post-now)`);
      void posted;
    } else {
      enqueueRelease(db, { version: out.version, notes, freeCategories });
      console.log(`Updates channel: queued ${out.version} for today's digest (one post at ${(process.env.UPDATES_DIGEST_HOUR || '20').trim()}:00 Europe/Luxembourg)`
        + (freeCategoryLines(freeCategories).length ? ` (free: ${freeCategoryLines(freeCategories).join(', ')})` : ''));
    }
  } catch (e) {
    console.warn('Published, but could not queue/post the #updates announcement:', e.message);
  }
  try {
    const token = (process.env.DISCORD_TOKEN || '').trim();
    const guildId = (process.env.DISCORD_GUILD_ID || '').trim();
    const channelId = (process.env.STAFF_UPDATES_CHANNEL || '').trim();
    const r = await postStaffRelease({
      db,
      release: { ...out, notes, publicDigest: postNow ? 'now' : 'queued' },
      post: (embed) => postStaffEmbed({ token, guildId, channelId, db, embed }),
    });
    console.log(r.skipped ? `#staff-updates: ${out.version} was already posted` : `#staff-updates: posted ${out.version} with full details`);
  } catch (e) {
    console.warn('Published, but could not post to #staff-updates:', e.message);
  } finally { db.close(); }
} catch (e) {
  console.error('Publish failed:', e.message);
  process.exit(1);
}
