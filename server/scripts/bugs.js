// Bug triage for the automatic app bug reports (src/bugs.js, table bug_reports).
//   node scripts/bugs.js [--open | --fixed | --ignored | --all] [--json] [--limit N]   read-only list (default: open)
//   node scripts/bugs.js --show <fingerprint>  [--json]                               one bug in full (read-only)
//   node scripts/bugs.js --mark-fixed <fingerprint> --in <version> [--note "..."]     mark fixed in that app version
//   node scripts/bugs.js --reopen <fingerprint>                                       back to open
//   node scripts/bugs.js --ignore <fingerprint> [--note "..."]                        not a bug / won't fix
//   node scripts/bugs.js --sync-checks [--backfill-messages]                          ✅ on fixed reports only (and link old #bugs posts)
// After --mark-fixed / --reopen / --ignore the bot's ✅ on the bug's #bugs messages is updated right away
// (✅ only while fixed); if Discord can't be reached the bot does it on its next 5-minute flush.
// Listing opens the database READ-ONLY. A bug marked fixed that is reported again from that version or
// newer is reopened automatically and posted to #bugs as a regression.
import 'dotenv/config';
import Database from 'better-sqlite3';
import fs from 'node:fs';
import { ensureBugTables, listBugs, markFixed, reopen, syncBugChecks, backfillBugMessages, KV_BUGS_CHANNEL } from '../src/bugs.js';

const args = process.argv.slice(2);
const flag = (n) => { const i = args.indexOf(n); return i < 0 ? undefined : (args[i + 1] ?? ''); };
const has = (n) => args.includes(n);
const file = (process.env.DATABASE_PATH || './data/premium.db').trim();
if (!fs.existsSync(file)) { console.error(`database not found: ${file}`); process.exit(2); }
const iso = (ms) => (ms ? new Date(ms).toISOString() : null);
const tableExists = (db) => !!db.prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'bug_reports'").get();

async function syncChecks(db, { backfill = false } = {}) {
  const token = (process.env.DISCORD_TOKEN || '').trim();
  const kv = db.prepare("SELECT value FROM kv WHERE key = ?").get(KV_BUGS_CHANNEL)?.value;
  const channelId = (process.env.BUGS_CHANNEL || '').trim() || kv || '';
  if (!token || !channelId) { console.log('✅ sync skipped (no bot token or #bugs channel id); the bot does it on its next flush'); return; }
  try {
    if (backfill) { const b = await backfillBugMessages({ raw: db, token, channelId }); console.log(`#bugs history: ${b.scanned} message(s) scanned, ${b.linked} linked to bugs, ${b.checked} already had the bot's ✅`); }
    const r = await syncBugChecks({ raw: db, token, channelId, log: { log() {} } });
    console.log(`✅ added on ${r.added}, removed from ${r.removed} #bugs message(s)`);
  } catch (e) { console.error(`✅ sync failed (the bot retries on its next flush): ${String(e.message || e).slice(0, 200)}`); }
}

const write = ['--mark-fixed', '--reopen', '--ignore', '--sync-checks'].find(has);
if (write === '--sync-checks') {
  const db = new Database(file, { fileMustExist: true });
  db.pragma('busy_timeout = 5000');
  try { ensureBugTables(db); await syncChecks(db, { backfill: has('--backfill-messages') }); } finally { db.close(); }
} else if (write) {
  const db = new Database(file, { fileMustExist: true });
  db.pragma('busy_timeout = 5000');
  try {
    ensureBugTables(db);
    const fp = String(flag(write) || '').toLowerCase();
    if (write === '--mark-fixed') {
      const v = flag('--in');
      const full = markFixed(db, fp, v, flag('--note') || '');
      console.log(`marked ${full} fixed in ${v}`);
    } else if (write === '--reopen') {
      console.log(`reopened ${reopen(db, fp)} bug(s)`);
    } else {
      if (!/^[0-9a-f]{6,16}$/.test(fp)) throw new Error('fingerprint must be 6-16 hex characters');
      const r = db.prepare("UPDATE bug_reports SET status = 'ignored', note = ?, pending_post = NULL WHERE fingerprint LIKE ?").run(String(flag('--note') || '').slice(0, 500), `${fp}%`);
      console.log(`ignored ${r.changes} bug(s)`);
    }
    if (!process.exitCode) await syncChecks(db);
  } catch (e) { console.error(e.message); process.exitCode = 1; } finally { db.close(); }
} else {
  const db = new Database(file, { readonly: true, fileMustExist: true });
  try {
    const status = has('--all') ? 'all' : has('--fixed') ? 'fixed' : has('--ignored') ? 'ignored' : 'open';
    const limit = Math.min(1000, Math.max(1, parseInt(flag('--limit') || '100', 10) || 100));
    let rows = tableExists(db) ? listBugs(db, { status, limit }) : [];
    const show = flag('--show');
    if (show !== undefined) rows = tableExists(db) ? db.prepare('SELECT * FROM bug_reports WHERE fingerprint LIKE ?').all(`${String(show).toLowerCase()}%`) : [];
    const out = rows.map((r) => ({ fingerprint: r.fingerprint, status: r.status, appVersion: r.app_version, component: r.component, action: r.action,
      error: r.error, count: r.count, firstSeen: iso(r.first_seen), lastSeen: iso(r.last_seen), windowsBuild: r.windows_build,
      fixedIn: r.fixed_in, note: r.note, stack: r.stack, logTail: r.log_tail }));
    if (has('--json')) console.log(JSON.stringify(out, null, 2));
    else if (!out.length) console.log(`no ${status === 'all' ? '' : `${status} `}bugs`);
    else for (const b of out) {
      console.log(`${b.fingerprint}  ${b.status.padEnd(7)} v${b.appVersion}  x${b.count}  last ${b.lastSeen}  [${b.component}] ${String(b.error).split('\n')[0].slice(0, 120)}`);
      if (show !== undefined) console.log(`  action: ${b.action}\n  windows: ${b.windowsBuild}\n  stack:\n${b.stack}\n  log:\n${b.logTail}\n`);
    }
  } finally { db.close(); }
}
