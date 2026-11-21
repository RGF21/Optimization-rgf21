// Auto-posts to the read-only #updates channel (aliases: changelog, releases).
// Public posts are short and plain for gamers: a title like "RGF21 4.4.1 is out",
// at most 5 short bullets (no jargon, hashes, or internal detail), then
// "Update: open RGF21, it updates itself."
//  - App releases (scripts/publish-release.js): version + short notes; optional free-tweak
//    categories, summarized vaguely ("NVIDIA tweaks updated"), never individual names.
//  - Premium pack (premium/tweaks.json): category-only diff against a snapshot stored in
//    the DB. Several saves within PACK_DEBOUNCE_MS become one post. On first run or a
//    restart with no change, nothing is posted.
//  - Since 4.3.3 nothing posts right away: releases and pack changes are queued in the DB
//    (update_queue) and ONE combined digest is posted per day at DIGEST_HOUR Europe/Luxembourg,
//    only if something is queued. Idempotent per day (kv updates_digest_day) and restart-safe.
// Staff-only #staff-updates (src/staff-updates.js) always gets the full notes and hashes.
import crypto from 'node:crypto';
import fs from 'node:fs';
import { isNamed } from './channel-names.js';

export const UPDATES_CHANNEL_NAMES = ['updates', 'changelog', 'change-log', 'releases'];
export const PACK_DEBOUNCE_MS = 120_000;
export const KV_PACK_SNAPSHOT = 'pack_snapshot';
export const KV_LAST_APP_VERSION = 'updates_last_app_version';
export const KV_DIGEST_DAY = 'updates_digest_day';
export const DIGEST_TZ = 'Europe/Luxembourg';
export const DIGEST_HOUR = 20;
export const UPDATE_INSTRUCTION = 'Update: open RGF21, it updates itself.';
export const MAX_PUBLIC_BULLETS = 5;
export const MAX_BULLET_LEN = 100;
export const MAX_BULLETS_PER_RELEASE = 3;
const CRIMSON = 0xE0192B;
const LOGO = 'https://bot.rgf21.com/rgf21-icon.png?v=2';   // RGF21 logo on a dark round-safe tile (256 px PNG)
const MARK = LOGO;   // footer/author icons use the same RGF21 logo

const stableCats = (categories) => {
  const keys = Object.keys(categories || {}).sort();
  const out = {};
  for (const k of keys) out[k] = categories[k];
  return out;
};

/** Per-category content hashes (internal). Never include tweak names in what we post. */
export function categorySnapshot(tweaks = []) {
  const groups = {};
  for (const t of tweaks) {
    const cat = String(t?.Cat || 'Other');
    (groups[cat] ||= []).push(JSON.stringify(t));
  }
  const categories = {};
  for (const [cat, rows] of Object.entries(groups)) {
    rows.sort();
    categories[cat] = crypto.createHash('sha256').update(rows.join('\n')).digest('hex');
  }
  const hash = crypto.createHash('sha256').update(JSON.stringify(stableCats(categories))).digest('hex');
  return { hash, categories };
}

export function diffPackCategories(prev, next) {
  const prevC = prev?.categories || {};
  const nextC = next?.categories || {};
  const added = [], updated = [], removed = [];
  for (const cat of Object.keys(nextC)) {
    if (!(cat in prevC)) added.push(cat);
    else if (prevC[cat] !== nextC[cat]) updated.push(cat);
  }
  for (const cat of Object.keys(prevC)) {
    if (!(cat in nextC)) removed.push(cat);
  }
  added.sort(); updated.sort(); removed.sort();
  return { added, updated, removed, changed: added.length + updated.length + removed.length > 0 };
}

/** Vague, category-only lines. No tweak names, values, or per-tweak counts. */
export function packUpdateLines(diff) {
  return [
    ...(diff.added || []).map((c) => `${c} tweaks added to Premium`),
    ...(diff.updated || []).map((c) => `${c} tweaks updated`),
    ...(diff.removed || []).map((c) => `${c} tweaks removed from Premium`),
  ];
}

export function freeCategoryLines(cats = []) {
  return [...new Set(cats.filter(Boolean).map((c) => String(c).trim()).filter(Boolean))]
    .map((c) => `${c} tweaks updated`);
}

function footer(key) {
  return { text: `RGF21 • ${key}`, icon_url: MARK };
}

// ---- Short public wording (no jargon, hashes, or internal detail) ----------------

const TECH_LINE = /\b(MMCSS|NVAPI|sha-?256|SHA256|PKCS#?\s*v?1(?:\.5)?|Authenticode|hex digest|private key|public key|RSA-SHA256)\b/i;
const HASH_ONLY = /^[`*_\s]*[a-f0-9]{16,}[`*_\s]*$/i;
const SIGNATURE_LINE = /\bsignature\s*[:=]/i;
const JARGON_PARENS = /\s*\((?:MMCSS|NVAPI|sha-?256|SHA256|[^)]*\bkHz\b[^)]*)\)/gi;

/** Split notes into sentences / bullet lines. */
export function sentences(txt) {
  return String(txt || '').split(/(?<=[.!?])\s+|\n+/).map((x) => x.trim().replace(/^[-*•]\s*/, '')).filter(Boolean);
}

function bulletKey(s) {
  return String(s || '').toLowerCase().replace(/[\s.!?…]+$/, '');
}

export function isTechnicalLine(s) {
  const t = String(s || '').trim();
  if (!t) return true;
  if (HASH_ONLY.test(t) || SIGNATURE_LINE.test(t)) return true;
  if (TECH_LINE.test(t)) return true;
  return false;
}

/** Strip parenthetical jargon and known technical tokens, then take a short first clause. */
export function shortenBullet(line, max = MAX_BULLET_LEN) {
  let s = String(line || '').replace(/^[-*•]\s*/, '').trim();
  s = s.replace(JARGON_PARENS, '').replace(/\s{2,}/g, ' ').trim();
  s = s.replace(/\b(MMCSS|NVAPI|sha-?256|SHA256)\b/gi, '').replace(/\s{2,}/g, ' ').trim();
  const head = s.split(/\s+[-–—]\s+/)[0].trim();
  if (head.length >= 20 && head.length <= max) s = head;
  else if (s.length > max) {
    const semi = s.split(/\s*;\s*/)[0].trim();
    if (semi.length >= 20 && semi.length <= max) s = semi;
  }
  s = s.replace(/[\s.]+$/, '');
  if (s.length > max) s = `${s.slice(0, max - 1).replace(/\s+\S*$/, '')}…`;
  return s;
}

function addBullet(out, line, cap = MAX_PUBLIC_BULLETS) {
  const s = shortenBullet(line);
  if (!s || isTechnicalLine(s)) return out;
  if (out.some((n) => bulletKey(n) === bulletKey(s))) return out;
  if (out.length >= cap) return out;
  out.push(s);
  return out;
}

/** Short, deduped bullets for a public #updates post (capped). */
export function publicBullets({ notes = [], extraLines = [], cap = MAX_PUBLIC_BULLETS } = {}) {
  const out = [];
  for (const n of notes) addBullet(out, n, cap);
  for (const n of extraLines) addBullet(out, n, cap);
  return out;
}

/** Join vague category lines into one short line, e.g. "Premium: Audio tweaks added, NVIDIA and Input tweaks updated". */
export function mergeCategoryLines(lines = [], { premium = false } = {}) {
  const added = [], updated = [], removed = [], other = [];
  for (const raw of lines) {
    const l = String(raw || '').trim();
    if (!l) continue;
    const mAdd = /^(.*) tweaks added(?: to Premium)?$/i.exec(l);
    const mUpd = /^(.*) tweaks updated$/i.exec(l);
    const mRem = /^(.*) tweaks removed(?: from Premium)?$/i.exec(l);
    if (mAdd) added.push(mAdd[1].trim());
    else if (mUpd) updated.push(mUpd[1].trim());
    else if (mRem) removed.push(mRem[1].trim());
    else other.push(l);
  }
  const join = (arr) => (arr.length <= 2 ? arr.join(' and ') : `${arr.slice(0, -1).join(', ')} and ${arr.at(-1)}`);
  const parts = [];
  if (added.length) parts.push(`${join(added)} tweaks added`);
  if (updated.length) parts.push(`${join(updated)} tweaks updated`);
  if (removed.length) parts.push(`${join(removed)} tweaks removed`);
  parts.push(...other);
  if (!parts.length) return '';
  const text = parts.join(', ');
  return premium ? (text.toLowerCase().startsWith('premium') ? text : `Premium: ${text}`) : text;
}

export function publicUpdateBody(bullets = []) {
  const lines = (bullets || []).map((b) => `• ${String(b).replace(/[\s.]+$/, '')}`);
  return [...lines, ...(lines.length ? [''] : []), UPDATE_INSTRUCTION].join('\n');
}

export function packUpdateEmbed(diff) {
  const line = mergeCategoryLines(packUpdateLines(diff), { premium: true });
  const bullets = line ? [line] : [];
  return {
    color: CRIMSON, thumbnail: { url: LOGO }, footer: footer('pack-update'),
    title: 'RGF21 Premium update',
    description: publicUpdateBody(bullets),
    timestamp: new Date().toISOString(),
  };
}

export function releaseTitle(version, _notes = '') {
  return version ? `RGF21 ${version} is out` : 'RGF21 Premium update';
}

export function appReleaseEmbed({ version, notes = '', freeCategories = [] }) {
  const free = mergeCategoryLines(freeCategoryLines(freeCategories));
  const bullets = publicBullets({ notes: sentences(notes), extraLines: free ? [free] : [] });
  return {
    color: CRIMSON, thumbnail: { url: LOGO }, footer: footer(`release-${version}`),
    title: releaseTitle(version, notes),
    description: publicUpdateBody(bullets),
    timestamp: new Date().toISOString(),
  };
}

/** @deprecated use appReleaseEmbed */
export function releaseEmbed(opts) { return appReleaseEmbed(opts); }

export function findUpdatesChannel(channels, names = UPDATES_CHANNEL_NAMES) {
  const list = Array.isArray(channels) ? channels : [...(channels || [])];
  const usable = (c) => (c.type === 0 || c.type === 5 || c.isTextBased?.());
  for (const name of names) {
    const found = list.find((c) => usable(c) && isNamed(c, name));
    if (found) return found;
  }
  return undefined;
}

/**
 * Post an embed to #updates via the Discord REST API (no @everyone).
 * Used by publish-release.js and by the running bot. Idempotent callers decide whether to post.
 */
export async function postUpdatesEmbed({ token, guildId, embed, api = defaultApi, channelNames = UPDATES_CHANNEL_NAMES }) {
  if (!token || !guildId) throw new Error('Discord token and guild id are required to post to #updates');
  const channels = await api('GET', `/guilds/${guildId}/channels`, { token });
  const ch = findUpdatesChannel(Array.isArray(channels) ? channels : [], channelNames);
  if (!ch) throw new Error('#updates channel not found');
  const msg = await api('POST', `/channels/${ch.id}/messages`, {
    token,
    body: { embeds: [embed], allowed_mentions: { parse: [] } },
  });
  return { channelId: ch.id, messageId: msg.id, message: msg };
}

export async function defaultApi(method, path, { token, body } = {}) {
  const r = await fetch(`https://discord.com/api/v10${path}`, {
    method,
    headers: { Authorization: `Bot ${token}`, 'Content-Type': 'application/json' },
    body: body === undefined ? undefined : JSON.stringify(body),
  });
  if (r.status === 204) return {};
  const j = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(`${method} ${path} -> ${r.status} ${JSON.stringify(j)}`);
  return j;
}

export async function announceAppRelease({ token, guildId, db, version, notes, freeCategories, api, force = false }) {
  if (!version) throw new Error('version is required');
  const last = db?.getKv?.(KV_LAST_APP_VERSION);
  if (!force && last === String(version)) return { skipped: true, reason: 'already-posted' };
  const embed = appReleaseEmbed({ version, notes, freeCategories });
  const posted = await postUpdatesEmbed({ token, guildId, embed, api });
  db?.setKv?.(KV_LAST_APP_VERSION, String(version));
  return { skipped: false, ...posted, embed };
}

/**
 * Watch tweaks.json (and poll store.load) for category-level changes.
 * First snapshot is stored silently. Restarts with the same hash post nothing.
 */
export function createPackWatcher({
  getTweaks, db, post, now = Date.now, debounceMs = PACK_DEBOUNCE_MS,
  setTimer = setTimeout, clearTimer = clearTimeout, log = console, watchPath = null,
} = {}) {
  let timer = null;
  let watching = null;

  const readSnap = () => {
    try { return JSON.parse(db.getKv(KV_PACK_SNAPSHOT) || 'null'); } catch { return null; }
  };
  const writeSnap = (s) => db.setKv(KV_PACK_SNAPSHOT, JSON.stringify({ hash: s.hash, categories: s.categories }));
  const current = () => categorySnapshot(getTweaks() || []);

  function seedIfNeeded() {
    if (!readSnap()) {
      writeSnap(current());
      log.log?.('[updates] pack snapshot stored (no post on first run)');
      return 'seeded';
    }
    return 'exists';
  }

  function arm() {
    if (timer) clearTimer(timer);
    timer = setTimer(async () => {
      timer = null;
      let next;
      try { next = current(); } catch (e) { log.warn?.('[updates] pack not ready:', e.message); return; }
      const prev = readSnap() || { hash: '', categories: {} };
      if (next.hash === prev.hash) return;
      const diff = diffPackCategories(prev, next);
      if (!diff.changed) { writeSnap(next); return; }
      try {
        await post(diff);
        writeSnap(next);
        log.log?.('[updates] posted pack category update');
      } catch (e) {
        log.error?.('[updates] pack post failed:', e?.message || e);
      }
    }, debounceMs);
    if (timer && typeof timer === 'object' && 'unref' in timer) try { timer.unref(); } catch { /* not a Node timer */ }
  }

  function onPossibleChange() {
    let next;
    try { next = current(); } catch { return; }
    const prev = readSnap();
    if (prev && next.hash === prev.hash) return;
    arm();
  }

  function start() {
    seedIfNeeded();
    const prev = readSnap();
    try {
      const next = current();
      if (prev && next.hash !== prev.hash) arm();
    } catch { /* pack invalid right now */ }
    if (watchPath) {
      try {
        watching = fs.watch(watchPath, () => onPossibleChange());
        watching.unref?.();
      } catch (e) { log.warn?.('[updates] fs.watch failed:', e.message); }
    }
    return { seed: prev ? 'exists' : 'seeded' };
  }

  function stop() {
    if (timer) clearTimer(timer);
    timer = null;
    try { watching?.close?.(); } catch { /* */ }
  }

  return { seedIfNeeded, onPossibleChange, arm, start, stop, current, readSnap };
}


// ---------------------------------------------------------------------------------------------------
// Daily digest

/** Local date (YYYY-MM-DD) and hour in `tz` for a timestamp. */
export function localClock(ms, tz = DIGEST_TZ) {
  const p = Object.fromEntries(new Intl.DateTimeFormat('en-CA', {
    timeZone: tz, year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
  }).formatToParts(new Date(ms)).map((x) => [x.type, x.value]));
  return { day: `${p.year}-${p.month}-${p.day}`, hour: Number(p.hour), minute: Number(p.minute) };
}

/** Queue an app release for the next digest (publish-release.js). */
export function enqueueRelease(db, { version, notes = '', freeCategories = [] }, now = Date.now()) {
  if (!version) throw new Error('version is required');
  return db.enqueueUpdate({ kind: 'release', version: String(version), notes: String(notes || ''), lines: freeCategoryLines(freeCategories) }, now);
}

/** Queue a Premium pack category diff (vague lines only) for the next digest (pack watcher). */
export function enqueuePackDiff(db, diff, now = Date.now()) {
  const lines = packUpdateLines(diff);
  if (!lines.length) return null;
  return db.enqueueUpdate({ kind: 'pack', lines }, now);
}

const cmpVer = (a, b) => {
  const pa = String(a).split('.').map(Number), pb = String(b).split('.').map(Number);
  for (let i = 0; i < Math.max(pa.length, pb.length); i++) { const d = (pa[i] || 0) - (pb[i] || 0); if (d) return d; }
  return 0;
};

/** One combined embed for everything queued. Short, plain bullets; duplicate sentences dropped. */
export function digestEmbed(items, day) {
  const releases = items.filter((i) => i.kind === 'release');
  const latest = releases.map((r) => r.version).filter(Boolean).sort(cmpVer).pop() || null;
  const freeLines = [...new Set(releases.flatMap((r) => r.lines || []))];
  const premium = [...new Set(items.filter((i) => i.kind === 'pack').flatMap((i) => i.lines || []))];
  const extras = [];
  const prem = mergeCategoryLines(premium, { premium: true });
  const free = mergeCategoryLines(freeLines, { premium: false });
  if (free) extras.push(free);
  if (prem) extras.push(prem);
  const noteCap = Math.max(0, MAX_PUBLIC_BULLETS - extras.length);
  const notes = [];
  for (const r of [...releases].sort((a, b) => cmpVer(b.version, a.version))) {
    let fromThis = 0;
    for (const line of sentences(r.notes)) {
      if (fromThis >= MAX_BULLETS_PER_RELEASE || notes.length >= noteCap) break;
      const before = notes.length;
      addBullet(notes, line, noteCap);
      if (notes.length > before) fromThis += 1;
    }
    if (notes.length >= noteCap) break;
  }
  const bullets = publicBullets({ notes, extraLines: extras });
  return {
    color: CRIMSON, thumbnail: { url: LOGO }, footer: footer(`digest-${day}`),
    title: latest ? releaseTitle(latest) : 'RGF21 Premium update',
    description: publicUpdateBody(bullets),
    timestamp: new Date().toISOString(),
  };
}

/**
 * Posts the daily digest at `hour` (local to `tz`) if anything is queued.
 * One post per local day (kv KV_DIGEST_DAY); queued rows are marked with the day, so a restart never reposts.
 * If the bot was down at `hour`, it posts when it comes back that day; older items roll into the next digest.
 */
export function createDigestScheduler({
  db, post, now = Date.now, hour = DIGEST_HOUR, tz = DIGEST_TZ, intervalMs = 60_000,
  setInterval: si = setInterval, clearInterval: ci = clearInterval, log = console,
} = {}) {
  let iv = null, busy = false;
  async function tick() {
    if (busy) return { skipped: 'busy' };
    const { day, hour: h } = localClock(now(), tz);
    if (h < hour) return { skipped: 'too-early' };
    if (db.getKv(KV_DIGEST_DAY) === day) return { skipped: 'already-posted' };
    const items = db.pendingUpdates();
    if (!items.length) return { skipped: 'empty' };
    busy = true;
    try {
      const embed = digestEmbed(items, day);
      const res = await post(embed);
      db.transaction(() => {
        db.markUpdatesPosted(items.map((i) => i.id), day);
        db.setKv(KV_DIGEST_DAY, day);
        const latest = items.filter((i) => i.kind === 'release').map((i) => i.version).sort(cmpVer).pop();
        if (latest) db.setKv(KV_LAST_APP_VERSION, latest);
      })();
      log.log?.(`[updates] daily digest posted for ${day} (${items.length} queued item(s))`);
      return { posted: true, day, embed, res };
    } catch (e) {
      log.error?.('[updates] digest post failed (will retry):', e?.message || e);
      return { error: e };
    } finally { busy = false; }
  }
  function start() {
    tick().catch(() => {});
    iv = si(() => { tick().catch(() => {}); }, intervalMs);
    iv?.unref?.();
  }
  function stop() { if (iv) ci(iv); iv = null; }
  return { tick, start, stop };
}
