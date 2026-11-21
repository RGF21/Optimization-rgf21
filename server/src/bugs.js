// Automatic bug reports from the app -> staff-only #bugs (STAFF category).
//
// POST /api/bug-report  { appVersion, windowsBuild, component, action, errorMessage, stack, logTail, discordId? }
//   No sign-in needed (a crash can happen before sign-in). Validated and size-capped, personal data
//   redacted (Windows user folder -> %USERNAME%, emails, IPs, Discord ids/tokens, keys, long hashes)
//   BEFORE anything is stored. Deduplicated by fingerprint = sha256(version | normalised error | top
//   stack frame): one row per bug with count / first seen / last seen. The IP is only used in memory
//   for rate limiting and is never stored.
// Posting (async, never inside the HTTP request): a NEW fingerprint posts a full embed; a repeat posts a
// short count update on every 10th report or when the last post is more than a day old; a bug marked
// fixed that comes back on the fixed version or newer is reopened and posted as a regression. Reports
// from versions older than the fix only count. Discord posts are capped per hour.
import crypto from 'node:crypto';
import { defaultApi } from './updates.js';
import { isNamed } from './channel-names.js';
import { createRateLimiter } from './hwid.js';

export const BUGS_CHANNEL = 'bugs';
export const KV_BUGS_CHANNEL = 'bugs_channel_id';
export const BUGS_TOPIC = 'Automatic bug reports from the RGF21 app: new errors, regressions and repeat counts (no personal data). Read-only; posted by the bot.';
const LOGO = 'https://bot.rgf21.com/rgf21-icon.png?v=2';
export const LIMITS = { appVersion: 20, windowsBuild: 60, component: 60, action: 160, errorMessage: 1000, stack: 4000, logTail: 6000, logLines: 40, logLine: 300 };
export const REPEAT_EVERY = 10;
export const REPEAT_AFTER_MS = 24 * 3600 * 1000;

// ---- Redaction -------------------------------------------------------------------------------------
const RULES = [
  // Windows user folder in any path form: C:\Users\Name\, C:/Users/Name/, C:\\Users\\Name\\ (JSON-escaped)
  [/([A-Za-z]:(?:\\\\|\\|\/)(?:Users|Documents and Settings)(?:\\\\|\\|\/))(?!%USERNAME%)[^\\/:*?"<>|\r\n]+/gi, '$1%USERNAME%'],
  [/(\/(?:home|Users)\/)(?!%USERNAME%)[^/\s]+/g, '$1%USERNAME%'],
  [/\b(USERNAME|USERPROFILE|COMPUTERNAME|USERDOMAIN)\s*[=:]\s*\S+/gi, '$1=<redacted>'],
  // Discord bot / user tokens (three dot-separated base64 parts), mfa tokens, bearer / OAuth tokens
  [/\b(?:mfa\.[\w-]{20,}|[\w-]{23,28}\.[\w-]{6,7}\.[\w-]{27,})\b/g, '<token>'],
  [/\b(Bearer|Bot)\s+[A-Za-z0-9._~+/=-]{10,}/gi, '$1 <token>'],
  [/\b(access_?token|refresh_?token|token|secret|password|pwd|api_?key|authorization)(["'\s]*[:=]\s*["']?)[^\s"',;&]+/gi, '$1$2<redacted>'],
  [/\b(sk|rk|pk|whsec)_(?:live|test)_[A-Za-z0-9]{8,}/g, '<stripe-key>'],
  [/\bCALIP1\.[A-Za-z0-9+/=._-]+/g, '<premium-token>'],
  // e-mail, IPv4, IPv6, MAC, Windows SID
  [/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, '<email>'],
  [/\b(?:(?:25[0-5]|2[0-4]\d|1?\d?\d)\.){3}(?:25[0-5]|2[0-4]\d|1?\d?\d)\b/g, '<ip>'],
  // IPv6 (full or with ::); log timestamps like 16:43:12 have only two colons and are left alone
  [/(?<![\w:])(?:(?:[0-9A-Fa-f]{1,4}:){1,7}:(?:[0-9A-Fa-f]{1,4}(?::[0-9A-Fa-f]{1,4}){0,6})?|(?:[0-9A-Fa-f]{1,4}:){4,7}[0-9A-Fa-f]{1,4})(?![\w:])/g, '<ip6>'],
  [/\b(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}\b/g, '<mac>'],
  [/\bS-1-5-21(?:-\d+){1,5}\b/g, '<sid>'],
  // license / product keys (XXXXX-XXXXX-... groups), GUIDs, long hex (hwid / hashes), Discord ids
  [/\b[A-Z0-9]{4,6}(?:-[A-Z0-9]{4,6}){3,5}\b/g, '<key>'],
  [/\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\b/g, '<guid>'],
  [/\b[0-9a-fA-F]{32,}\b/g, '<hex>'],
  [/\b\d{17,20}\b/g, '<id>'],
  // the app's own sign-in lines can carry a Discord name
  [/\b(connected as|signed in as|logged in as|welcome,?)\s+[^\r\n.,]{1,64}/gi, '$1 <name>'],
];
export function redact(text) {
  let s = String(text ?? '');
  for (const [re, to] of RULES) s = s.replace(re, to);
  return s;
}

// ---- Validation ------------------------------------------------------------------------------------
const clean = (v, max) => String(v ?? '').replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F\u007F]/g, '').replace(/\r\n?/g, '\n').trim().slice(0, max);

/** -> { ok: true, report } | { ok: false, error } */
export function validateReport(body) {
  if (!body || typeof body !== 'object' || Array.isArray(body)) return { ok: false, error: 'bad_request' };
  for (const k of ['appVersion', 'windowsBuild', 'component', 'action', 'errorMessage', 'stack', 'logTail', 'discordId']) {
    if (body[k] != null && typeof body[k] !== 'string') return { ok: false, error: `bad_${k}` };
  }
  const appVersion = clean(body.appVersion, LIMITS.appVersion);
  if (!/^\d{1,3}(\.\d{1,4}){0,3}$/.test(appVersion)) return { ok: false, error: 'bad_appVersion' };
  const errorMessage = redact(clean(body.errorMessage, LIMITS.errorMessage));
  if (!errorMessage) return { ok: false, error: 'bad_errorMessage' };
  const windowsBuild = clean(body.windowsBuild, LIMITS.windowsBuild).replace(/[^\w .()+-]/g, '');
  const component = clean(body.component, LIMITS.component).replace(/[^\w .:/()+-]/g, '') || 'app';
  const action = redact(clean(body.action, LIMITS.action));
  const stack = redact(clean(body.stack, LIMITS.stack));
  const lines = clean(String(body.logTail ?? '').slice(-40000), 40000).split('\n').filter((l) => l.trim()).slice(-LIMITS.logLines)
    .map((l) => l.slice(0, LIMITS.logLine));
  const red = lines.map(redact);
  while (red.length > 1 && red.join('\n').length > LIMITS.logTail) red.shift();   // drop whole lines from the top
  const logTail = red.join('\n').slice(-LIMITS.logTail);
  const discordId = /^\d{17,20}$/.test(String(body.discordId || '')) ? String(body.discordId) : null;
  return { ok: true, report: { appVersion, windowsBuild, component, action, errorMessage, stack, logTail, discordId } };
}

// ---- Fingerprint -----------------------------------------------------------------------------------
/** The first stack line that names a place in code (PowerShell "at X, <file>: line N" or .NET "at A.B()"). */
export function topFrame(stack) {
  const lines = String(stack || '').split('\n').map((l) => l.trim()).filter(Boolean);
  return lines.find((l) => /^at\s/i.test(l)) || lines[0] || '';
}
const normalise = (s) => String(s || '').toLowerCase()
  .replace(/<[a-z0-9-]+>/g, '<x>').replace(/'[^']*'|"[^"]*"/g, "'…'").replace(/0x[0-9a-f]+/g, '#').replace(/\d+/g, '#')
  .replace(/\s+/g, ' ').trim();
const frameOf = (stack) => normalise(topFrame(stack));
/** One row per bug per app version: sha256(version | component | normalised error | top frame). */
export function fingerprint({ appVersion, errorMessage, stack, component }) {
  return crypto.createHash('sha256').update([appVersion, component || '', normalise(errorMessage), frameOf(stack)].join('|')).digest('hex').slice(0, 16);
}
/** The same without the version: links one bug across versions (a fixed bug coming back = regression). */
export function signature({ errorMessage, stack, component }) {
  return crypto.createHash('sha256').update(['any', component || '', normalise(errorMessage), frameOf(stack)].join('|')).digest('hex').slice(0, 16);
}

export function compareVersions(a, b) {
  const pa = String(a).split('.').map(Number), pb = String(b).split('.').map(Number);
  for (let i = 0; i < Math.max(pa.length, pb.length); i++) { const d = (pa[i] || 0) - (pb[i] || 0); if (d) return Math.sign(d); }
  return 0;
}

// ---- Storage (SQLite) -------------------------------------------------------------------------------
export function ensureBugTables(raw) {
  raw.exec(`
    CREATE TABLE IF NOT EXISTS bug_reports (
      fingerprint    TEXT PRIMARY KEY,
      app_version    TEXT NOT NULL,
      component      TEXT,
      action         TEXT,
      error          TEXT NOT NULL,
      stack          TEXT,
      log_tail       TEXT,
      windows_build  TEXT,
      reporter_id    TEXT,
      count          INTEGER NOT NULL DEFAULT 1,
      first_seen     INTEGER NOT NULL,
      last_seen      INTEGER NOT NULL,
      status         TEXT NOT NULL DEFAULT 'open',     -- open | fixed | ignored
      fixed_in       TEXT,
      fixed_at       INTEGER,
      note           TEXT,
      pending_post   TEXT,                             -- new | repeat | regression (NULL = nothing to post)
      posted_count   INTEGER NOT NULL DEFAULT 0,       -- count at the last post
      last_posted_at INTEGER,
      message_id     TEXT,
      post_attempts  INTEGER NOT NULL DEFAULT 0,
      last_error     TEXT,
      sig            TEXT,                             -- version-less signature (see signature())
      regression_of  TEXT,                             -- fingerprint of the fixed bug this one brings back
      was_fixed_in   TEXT,
      message_ids    TEXT,                             -- JSON array: every #bugs message posted for this bug
      check_ids      TEXT                              -- JSON array: messages that carry the bot's ✅ (fixed)
    );
    CREATE INDEX IF NOT EXISTS bug_reports_status ON bug_reports(status, last_seen);
    CREATE INDEX IF NOT EXISTS bug_reports_pending ON bug_reports(pending_post);
  `);
  const cols = new Set(raw.prepare('PRAGMA table_info(bug_reports)').all().map((c) => c.name));
  for (const c of ['sig', 'regression_of', 'was_fixed_in', 'message_ids', 'check_ids']) if (!cols.has(c)) raw.exec(`ALTER TABLE bug_reports ADD COLUMN ${c} TEXT`);
  raw.exec('CREATE INDEX IF NOT EXISTS bug_reports_sig ON bug_reports(sig)');
}

/** Records one report. Returns { fingerprint, isNew, count, pending }. */
export function recordReport(raw, report, now = Date.now()) {
  ensureBugTables(raw);
  const fp = fingerprint(report);
  const sig = signature(report);
  return raw.transaction(() => {
    const row = raw.prepare('SELECT * FROM bug_reports WHERE fingerprint = ?').get(fp);
    if (!row) {
      // Same bug, older version, marked fixed in this version or earlier -> it is back.
      const fixed = raw.prepare("SELECT fingerprint, fixed_in FROM bug_reports WHERE sig = ? AND status = 'fixed' AND fixed_in IS NOT NULL").all(sig)
        .filter((r) => compareVersions(report.appVersion, r.fixed_in) >= 0).sort((a, b) => compareVersions(b.fixed_in, a.fixed_in))[0];
      const pending = fixed ? 'regression' : 'new';
      raw.prepare(`INSERT INTO bug_reports (fingerprint, app_version, component, action, error, stack, log_tail, windows_build, reporter_id,
        count, first_seen, last_seen, pending_post, sig, regression_of, was_fixed_in) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?, ?, ?)`)
        .run(fp, report.appVersion, report.component, report.action, report.errorMessage, report.stack, report.logTail, report.windowsBuild, report.discordId,
          now, now, pending, sig, fixed?.fingerprint || null, fixed?.fixed_in || null);
      return { fingerprint: fp, isNew: true, count: 1, pending, regressionOf: fixed?.fingerprint || null };
    }
    const count = row.count + 1;
    let pending = row.pending_post;
    let status = row.status;
    if (row.status === 'fixed' && row.fixed_in && compareVersions(report.appVersion, row.fixed_in) >= 0) {
      status = 'open'; pending = 'regression';
      raw.prepare('UPDATE bug_reports SET was_fixed_in = fixed_in WHERE fingerprint = ?').run(fp);
    }
    else if (row.status === 'open' && !pending) {
      const since = count - (row.posted_count || 0);
      if (count % REPEAT_EVERY === 0 || (since > 0 && (!row.last_posted_at || now - row.last_posted_at >= REPEAT_AFTER_MS))) pending = 'repeat';
    }
    raw.prepare(`UPDATE bug_reports SET count = ?, last_seen = ?, status = ?, pending_post = ?, reporter_id = COALESCE(?, reporter_id),
      log_tail = CASE WHEN ? != '' THEN ? ELSE log_tail END, windows_build = COALESCE(NULLIF(?, ''), windows_build) WHERE fingerprint = ?`)
      .run(count, now, status, pending, report.discordId, report.logTail || '', report.logTail || '', report.windowsBuild || '', fp);
    return { fingerprint: fp, isNew: false, count, pending };
  })();
}

export function listBugs(raw, { status = 'open', limit = 100 } = {}) {
  ensureBugTables(raw);
  const where = status === 'all' ? '' : 'WHERE status = ?';
  const args = status === 'all' ? [limit] : [status, limit];
  return raw.prepare(`SELECT fingerprint, app_version, component, action, error, stack, log_tail, windows_build, count, first_seen, last_seen,
    status, fixed_in, fixed_at, note, message_id, regression_of, was_fixed_in FROM bug_reports ${where} ORDER BY last_seen DESC LIMIT ?`).all(...args);
}

/** Marks a fingerprint (or unique prefix, min 6 chars) fixed in `version`. */
export function markFixed(raw, fp, version, note = '', now = Date.now()) {
  ensureBugTables(raw);
  if (!/^[0-9a-f]{6,16}$/.test(String(fp))) throw new Error('fingerprint must be 6-16 hex characters');
  if (!/^\d{1,3}(\.\d{1,4}){0,3}$/.test(String(version))) throw new Error('version must look like 4.4.1');
  const rows = raw.prepare('SELECT fingerprint FROM bug_reports WHERE fingerprint LIKE ?').all(`${fp}%`);
  if (rows.length !== 1) throw new Error(rows.length ? `fingerprint prefix ${fp} matches ${rows.length} bugs` : `no bug ${fp}`);
  raw.prepare("UPDATE bug_reports SET status = 'fixed', fixed_in = ?, fixed_at = ?, note = ?, pending_post = NULL WHERE fingerprint = ?")
    .run(String(version), now, String(note || '').slice(0, 500), rows[0].fingerprint);
  return rows[0].fingerprint;
}
/** Retention: bug reports are deleted 12 months after the error was last reported (privacy policy). */
export const BUG_RETENTION_MS = 365 * 24 * 3600 * 1000;
export function purgeOldBugs(raw, now = Date.now()) {
  ensureBugTables(raw);
  return raw.prepare('DELETE FROM bug_reports WHERE last_seen < ?').run(now - BUG_RETENTION_MS).changes;
}
export function reopen(raw, fp) {
  ensureBugTables(raw);
  const r = raw.prepare("UPDATE bug_reports SET status = 'open', fixed_in = NULL, fixed_at = NULL WHERE fingerprint LIKE ?").run(`${fp}%`);
  return r.changes;
}

// ---- Embeds ----------------------------------------------------------------------------------------
const ts = (ms) => `<t:${Math.floor(ms / 1000)}:f> (<t:${Math.floor(ms / 1000)}:R>)`;
const block = (s, max) => {
  const t = String(s || '').replace(/```/g, "'''");
  const cut = t.length > max ? `…${t.slice(-(max - 1))}` : t;
  return `\`\`\`\n${cut || '-'}\n\`\`\``;
};
export function bugEmbed(row, kind = 'new') {
  const head = { new: { title: '🐞 New bug', color: 0xe0192b }, regression: { title: '♻️ Bug is back (regression)', color: 0xffb020 },
    repeat: { title: '🔁 Bug seen again', color: 0x6b6b78 } }[kind] || { title: '🐞 Bug', color: 0xe0192b };
  const title = `${head.title} · ${row.component || 'app'}`.slice(0, 250);
  const footer = { text: `RGF21 staff • bugs • ${row.fingerprint}`, icon_url: LOGO };
  if (kind === 'repeat') {
    return { title, color: head.color, footer, timestamp: new Date(row.last_seen).toISOString(),
      description: `${block(String(row.error).split('\n')[0], 300)}\nSeen **${row.count}×** (was ${row.posted_count || 1}× at the last post) · last ${ts(row.last_seen)}` };
  }
  const fields = [
    { name: 'Version', value: `\`${row.app_version}\``, inline: true },
    { name: 'Windows', value: row.windows_build ? `\`${row.windows_build}\`` : '-', inline: true },
    { name: 'Count', value: `${row.count}×`, inline: true },
    { name: 'Action', value: (row.action || '-').slice(0, 300), inline: false },
  ];
  if (kind === 'regression' && (row.was_fixed_in || row.fixed_in)) fields.push({ name: 'Was fixed in', value: `\`${row.was_fixed_in || row.fixed_in}\`${row.regression_of ? ` (bug \`${row.regression_of}\`)` : ''}`, inline: true });
  fields.push({ name: 'First seen', value: ts(row.first_seen), inline: true }, { name: 'Last seen', value: ts(row.last_seen), inline: true });
  if (row.reporter_id) fields.push({ name: 'Reporter (from the app, unverified)', value: `<@${row.reporter_id}> \`${row.reporter_id}\``, inline: false });
  if (row.stack) fields.push({ name: 'Stack', value: block(row.stack, 900), inline: false });
  if (row.log_tail) fields.push({ name: 'Log (last lines)', value: block(row.log_tail, 1000), inline: false });
  return { title, color: head.color, description: block(row.error, 1200), fields, footer, timestamp: new Date(row.last_seen).toISOString() };
}

// ---- ✅ on fixed reports ----------------------------------------------------------------------------
// Every #bugs message of a bug gets the bot's ✅ reaction only while the bug is marked fixed (and no
// open regression points back at it). --reopen, an automatic regression or a new open report of the
// same bug remove the bot's own ✅ again. Other people's reactions are never touched.
export const CHECK_EMOJI = '✅';
const defaultSleep = (ms) => new Promise((r) => setTimeout(r, ms));
const ids = (json) => { try { const a = JSON.parse(json || '[]'); return Array.isArray(a) ? a.filter((x) => /^\d{17,20}$/.test(String(x))).map(String) : []; } catch { return []; } };
/** Adds Discord message ids to a bug's message list (deduplicated). */
export function addMessageIds(raw, fp, list) {
  const row = raw.prepare('SELECT message_ids FROM bug_reports WHERE fingerprint = ?').get(fp);
  if (!row) return 0;
  const have = ids(row.message_ids); const next = [...new Set([...have, ...list.map(String)])];
  if (next.length !== have.length) raw.prepare('UPDATE bug_reports SET message_ids = ? WHERE fingerprint = ?').run(JSON.stringify(next), fp);
  return next.length - have.length;
}
/** All #bugs messages of a row (the first post + every later post). */
export function bugMessageIds(row) {
  const out = ids(row.message_ids);
  if (row.message_id && /^\d{17,20}$/.test(String(row.message_id)) && !out.includes(String(row.message_id))) out.unshift(String(row.message_id));
  return out;
}
/** Should this bug's messages carry ✅? Only when fixed and not brought back by an open regression. */
export function checkWanted(raw, row) {
  if (row.status !== 'fixed') return false;
  return !raw.prepare("SELECT 1 FROM bug_reports WHERE regression_of = ? AND status = 'open' LIMIT 1").get(row.fingerprint);
}
/** What has to change: [{ fingerprint, add: [ids], remove: [ids] }]. */
export function planBugChecks(raw) {
  ensureBugTables(raw);
  const rows = raw.prepare("SELECT fingerprint, status, message_id, message_ids, check_ids FROM bug_reports WHERE status = 'fixed' OR (check_ids IS NOT NULL AND check_ids != '[]')").all();
  const plan = [];
  for (const r of rows) {
    const all = bugMessageIds(r); const on = ids(r.check_ids);
    const want = checkWanted(raw, r);
    const add = want ? all.filter((m) => !on.includes(m)) : [];
    const remove = want ? on.filter((m) => !all.includes(m)) : on;
    if (add.length || remove.length) plan.push({ fingerprint: r.fingerprint, add, remove });
  }
  return plan;
}
const checkNeeded = (raw) => planBugChecks(raw).length > 0;
function setChecked(raw, fp, m, on) {
  const row = raw.prepare('SELECT check_ids FROM bug_reports WHERE fingerprint = ?').get(fp);
  const cur = ids(row?.check_ids).filter((x) => x !== m);
  if (on) cur.push(m);
  raw.prepare('UPDATE bug_reports SET check_ids = ? WHERE fingerprint = ?').run(JSON.stringify(cur), fp);
}
function forgetMessage(raw, fp, m) {
  const row = raw.prepare('SELECT message_id, message_ids, check_ids FROM bug_reports WHERE fingerprint = ?').get(fp);
  raw.prepare('UPDATE bug_reports SET message_ids = ?, check_ids = ?, message_id = CASE WHEN message_id = ? THEN NULL ELSE message_id END WHERE fingerprint = ?')
    .run(JSON.stringify(ids(row?.message_ids).filter((x) => x !== m)), JSON.stringify(ids(row?.check_ids).filter((x) => x !== m)), m, fp);
}
/** Puts / removes the bot's ✅ so it matches the bug status. Returns { added, removed }. Stops at the first unexpected error. */
export async function syncBugChecks({ raw, token, channelId, api = defaultApi, log = console, sleep = defaultSleep, gapMs = 350 }) {
  let added = 0, removed = 0;
  const path = (m) => `/channels/${channelId}/messages/${m}/reactions/${encodeURIComponent(CHECK_EMOJI)}/@me`;
  for (const p of planBugChecks(raw)) {
    for (const [m, on] of [...p.remove.map((m) => [m, false]), ...p.add.map((m) => [m, true])]) {
      try {
        await api(on ? 'PUT' : 'DELETE', path(m), { token });
        setChecked(raw, p.fingerprint, m, on);
        if (on) added++; else removed++;
      } catch (e) {
        const msg = String(e?.message || e);
        if (/-> 404/.test(msg) && /10008|Unknown Message/i.test(msg)) { forgetMessage(raw, p.fingerprint, m); continue; }   // message deleted
        if (!on && /-> 404/.test(msg)) { setChecked(raw, p.fingerprint, m, false); removed++; continue; }                   // ✅ already gone
        throw e;
      }
      await sleep(gapMs);   // reactions are rate limited per channel
    }
  }
  if (added || removed) log.log?.(`[bugs] ✅ added on ${added}, removed from ${removed} message(s)`);
  return { added, removed };
}
/**
 * Fills message_ids / check_ids from the #bugs history: the bot's own embeds carry the fingerprint in
 * the footer ("… bugs • <fp>"), and a ✅ with `me: true` means the bot already reacted. Returns counts.
 */
export async function backfillBugMessages({ raw, token, channelId, api = defaultApi, maxPages = 20 }) {
  ensureBugTables(raw);
  const me = await api('GET', '/users/@me', { token });
  let before = ''; let scanned = 0, linked = 0, checked = 0;
  for (let page = 0; page < maxPages; page++) {
    const batch = await api('GET', `/channels/${channelId}/messages?limit=100${before ? `&before=${before}` : ''}`, { token });
    if (!Array.isArray(batch) || !batch.length) break;
    for (const msg of batch) {
      scanned++;
      if (msg.author?.id !== me.id) continue;
      const fp = (msg.embeds || []).map((e) => /bugs\s*•\s*([0-9a-f]{16})\b/.exec(e?.footer?.text || '')?.[1]).find(Boolean);
      if (!fp || !raw.prepare('SELECT 1 FROM bug_reports WHERE fingerprint = ?').get(fp)) continue;
      linked += addMessageIds(raw, fp, [msg.id]);
      const mine = (msg.reactions || []).some((r) => r.me && r.emoji?.name === CHECK_EMOJI);
      const row = raw.prepare('SELECT check_ids FROM bug_reports WHERE fingerprint = ?').get(fp);
      if (mine !== ids(row.check_ids).includes(msg.id)) { setChecked(raw, fp, msg.id, mine); if (mine) checked++; }
    }
    before = batch[batch.length - 1].id;
    if (batch.length < 100) break;
  }
  return { scanned, linked, checked };
}

// ---- Poster ----------------------------------------------------------------------------------------
export function findBugsChannel(channels = []) {
  return (Array.isArray(channels) ? channels : []).find((c) => c.type === 0 && isNamed(c, BUGS_CHANNEL));
}

/** Posts pending bug embeds (oldest first). One flush at a time; failed posts retry; at most `maxPerHour` posts. */
export function createBugPoster({ raw, db, token, guildId, channelId = '', api = defaultApi, log = console, maxPerHour = 30, now = () => Date.now(), sleep = defaultSleep }) {
  ensureBugTables(raw);
  let running = null;
  const sent = [];
  async function channel() {
    if (channelId) return channelId;
    const stored = db.getKv(KV_BUGS_CHANNEL);
    if (stored) return stored;
    const ch = findBugsChannel(await api('GET', `/guilds/${guildId}/channels`, { token }));
    if (!ch) throw new Error(`#${BUGS_CHANNEL} not found (run scripts/create-bugs-channel.js)`);
    db.setKv(KV_BUGS_CHANNEL, ch.id);
    return ch.id;
  }
  async function run() {
    const rows = raw.prepare('SELECT * FROM bug_reports WHERE pending_post IS NOT NULL AND post_attempts < 20 ORDER BY last_seen LIMIT 20').all();
    if (!rows.length) { await checks(); return { posted: 0 }; }
    const id = await channel();
    let posted = 0;
    for (const r of rows) {
      const t = now();
      while (sent.length && t - sent[0] > 3600 * 1000) sent.shift();
      if (sent.length >= maxPerHour) { log.warn?.('[bugs] hourly post cap reached; the rest waits'); break; }
      try {
        const msg = await api('POST', `/channels/${id}/messages`, { token, body: { embeds: [bugEmbed(r, r.pending_post)], allowed_mentions: { parse: [] } } });
        sent.push(t);
        raw.prepare('UPDATE bug_reports SET pending_post = NULL, posted_count = count, last_posted_at = ?, message_id = COALESCE(message_id, ?), post_attempts = 0, last_error = NULL WHERE fingerprint = ? AND pending_post = ?')
          .run(t, msg?.id || null, r.fingerprint, r.pending_post);
        if (msg?.id) addMessageIds(raw, r.fingerprint, [msg.id]);
        posted++;
      } catch (e) {
        raw.prepare('UPDATE bug_reports SET post_attempts = post_attempts + 1, last_error = ? WHERE fingerprint = ?').run(String(e?.message || e).slice(0, 300), r.fingerprint);
        log.error?.('[bugs] post failed (will retry):', e?.message || e);
        if (/-> 404/.test(String(e?.message))) db.setKv(KV_BUGS_CHANNEL, '');
        break;
      }
    }
    await checks();
    return { posted };
  }
  // ✅ on fixed bugs only (never fails the flush; retried on the next one).
  async function checks() {
    if (!checkNeeded(raw)) return;
    try { await syncBugChecks({ raw, token, channelId: await channel(), api, log, sleep }); }
    catch (e) { log.error?.('[bugs] ✅ sync failed (will retry):', e?.message || e); }
  }
  return {
    flush() {
      if (!token || !guildId) return Promise.resolve({ posted: 0 });
      if (!running) running = run().catch((e) => { log.error?.('[bugs] flush failed:', e?.message || e); return { posted: 0 }; }).finally(() => { running = null; });
      return running;
    },
  };
}

// ---- HTTP handler ----------------------------------------------------------------------------------
/** async (req, res) for POST /api/bug-report. `onRecorded` is called after a report needs posting. */
export function createBugReportHandler({ raw, config = {}, now = () => Date.now(), onRecorded = () => {} }) {
  ensureBugTables(raw);
  const ipLimiter = createRateLimiter({ limit: config.bugRatePerIp ?? 10, windowMs: 10 * 60 * 1000, now });
  const globalLimiter = createRateLimiter({ limit: config.bugRateGlobal ?? 300, windowMs: 60 * 60 * 1000, now });
  return async function bugReport(req, res) {
    const wait = ipLimiter.hit(req.ip || 'unknown') || globalLimiter.hit('all');
    if (wait) return res.set('Retry-After', String(wait)).status(429).json({ error: 'rate_limited' });
    const v = validateReport(req.body);
    if (!v.ok) return res.status(400).json({ error: v.error });
    const r = recordReport(raw, v.report, now());
    if (r.pending) { try { onRecorded(r); } catch { /* posting is best effort */ } }
    return res.status(202).json({ ok: true, id: r.fingerprint });
  };
}
