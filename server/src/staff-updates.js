// Staff-only #staff-updates (STAFF category): EVERY change posts there right away, in full.
//  - App releases (scripts/publish-release.js): version, time, full notes, hashes, launcher version.
//  - Premium pack changes (premium/tweaks.json, engine.ps1, ui.ps1): exact tweaks added / removed /
//    changed (name, id, category) and the PowerShell functions added / removed / changed.
//  - Server deploys: on bot start, the server files that changed since the last start.
// The public #updates channel keeps its vague once-a-day digest (src/updates.js); nothing here is public.
// Restart-safe: every snapshot lives in the kv table, so a restart with no change posts nothing.
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { defaultApi } from './updates.js';
import { isNamed } from './channel-names.js';

export const STAFF_UPDATES_CHANNEL = 'staff-updates';
export const KV_STAFF_CHANNEL = 'staff_updates_channel_id';
export const KV_STAFF_PACK = 'staff_pack_snapshot';
export const KV_STAFF_FREE_PACK = 'staff_free_pack_snapshot';
export const KV_STAFF_DEPLOY = 'staff_deploy_snapshot';
export const KV_STAFF_RELEASES = 'staff_posted_releases';
export const STAFF_TZ = 'Europe/Luxembourg';
const CRIMSON = 0xE0192B;
const LOGO = 'https://bot.rgf21.com/rgf21-icon.png?v=2';
const sha = (s) => crypto.createHash('sha256').update(String(s)).digest('hex');

export function luxTime(ms) {
  const d = new Date(ms);
  return new Intl.DateTimeFormat('en-GB', { timeZone: STAFF_TZ, year: 'numeric', month: 'short', day: '2-digit', hour: '2-digit', minute: '2-digit', hour12: false, timeZoneName: 'short' }).format(d);
}
const when = (ms) => `${luxTime(ms)} (<t:${Math.floor(ms / 1000)}:R>)`;

// Split long text into embed-safe chunks (field values max 1024).
export function chunk(text, max = 1024) {
  const out = []; let cur = '';
  for (const line of String(text || '').split('\n')) {
    let l = line;
    while (l.length > max) { if (cur) { out.push(cur); cur = ''; } out.push(l.slice(0, max)); l = l.slice(max); }
    if ((cur ? cur.length + 1 : 0) + l.length > max) { out.push(cur); cur = l; } else cur = cur ? `${cur}\n${l}` : l;
  }
  if (cur) out.push(cur);
  return out;
}
function listFields(name, lines, limit = 6) {
  if (!lines.length) return [];
  const parts = chunk(lines.join('\n'));
  const shown = parts.slice(0, limit).map((v, i) => ({ name: i ? `${name} (cont.)` : `${name} (${lines.length})`, value: v }));
  if (parts.length > limit) shown.push({ name: `${name} (more)`, value: `${parts.length - limit} more block(s) not shown.` });
  return shown;
}

// ---- Releases ---------------------------------------------------------------------------------
export function staffReleaseEmbed({ version, notes = '', sha256 = '', size, launcherVersion, launcherSha256, published, publicDigest = 'queued' } = {}) {
  const ms = published ? Date.parse(published) : Date.now();
  const fields = [
    { name: 'Version', value: `**${version}**`, inline: true },
    { name: 'Launcher', value: launcherVersion ? `RGF21.exe ${launcherVersion}` : 'unchanged', inline: true },
    { name: 'Published', value: when(ms), inline: true },
    { name: 'App sha256', value: sha256 ? `\`${sha256.slice(0, 16)}\`` : 'n/a', inline: true },
  ];
  if (launcherSha256) fields.push({ name: 'Launcher sha256', value: `\`${launcherSha256.slice(0, 16)}\``, inline: true });
  if (size) fields.push({ name: 'Size', value: `${Math.round(size / 1024)} KB`, inline: true });
  fields.push({ name: 'Public #updates', value: publicDigest === 'now' ? 'Posted now (--post-now)' : 'Queued for the 20:00 Europe/Luxembourg digest', inline: false });
  const parts = chunk(String(notes || '').trim() || '(no notes)', 4000);
  return {
    color: CRIMSON, thumbnail: { url: LOGO },
    title: `App release ${version}`,
    description: `**Release notes**\n${parts[0]}`,
    fields, footer: { text: `RGF21 staff • release-${version}`, icon_url: LOGO },
    timestamp: new Date(ms).toISOString(),
  };
}

// ---- Premium pack -----------------------------------------------------------------------------
export function functionHashes(code = '') {
  const out = {};
  const text = String(code).replace(/\r\n/g, '\n');
  const re = /^function\s+([A-Za-z0-9_:-]+)/gm;
  const starts = [];
  let m;
  while ((m = re.exec(text))) starts.push({ name: m[1].replace(/^script:/i, ''), at: m.index });
  starts.forEach((s, i) => { out[s.name] = sha(text.slice(s.at, i + 1 < starts.length ? starts[i + 1].at : text.length)).slice(0, 16); });
  // code outside functions (top-level statements)
  const outside = starts.length ? text.slice(0, starts[0].at) : text;
  out['(top level)'] = sha(outside).slice(0, 16);
  return out;
}

export function packSnapshot({ tweaks = [], engine = '', ui = '', version = '' } = {}) {
  const t = {};
  for (const x of tweaks) {
    const id = String(x?.Id ?? x?.Name ?? '');
    if (!id) continue;
    t[id] = { name: String(x?.Name || id), cat: String(x?.Cat || 'Other'), h: sha(JSON.stringify(x)).slice(0, 16) };
  }
  return { version, tweaks: t, engine: functionHashes(engine), ui: functionHashes(ui) };
}

function diffMap(prev = {}, next = {}) {
  const added = [], removed = [], changed = [];
  for (const k of Object.keys(next)) { if (!(k in prev)) added.push(k); else if (JSON.stringify(prev[k]) !== JSON.stringify(next[k])) changed.push(k); }
  for (const k of Object.keys(prev)) if (!(k in next)) removed.push(k);
  return { added: added.sort(), removed: removed.sort(), changed: changed.sort() };
}

export function diffPackSnapshots(prev, next) {
  const t = diffMap(prev?.tweaks, next?.tweaks);
  const e = diffMap(prev?.engine, next?.engine);
  const u = diffMap(prev?.ui, next?.ui);
  const n = (d) => d.added.length + d.removed.length + d.changed.length;
  return { tweaks: t, engine: e, ui: u, changed: n(t) + n(e) + n(u) > 0 };
}

// The free pack (since 4.3.9): same snapshot shape; its two UI files count as one "ui".
export function freePackSnapshot({ tweaks = [], engine = '', uiBench = '', uiNet = '', version = '' } = {}) {
  return packSnapshot({ tweaks, engine, ui: `${uiBench}\n${uiNet}`, version });
}
export const FREE_PACK_LABELS = {
  title: 'Free pack changed', who: 'every signed-in user on their next app start', tweaks: 'free tweaks', ui: 'ui-*.ps1', footer: 'free pack',
};

export function staffPackEmbed(diff, prev, next, at = Date.now(), labels = {}) {
  const L = { title: 'Premium pack changed', who: 'every Premium user on their next pack fetch', tweaks: 'Premium tweaks', ui: 'ui.ps1', footer: 'pack', ...labels };
  const tw = (id, snap) => { const x = snap?.tweaks?.[id] || {}; return `• [${x.cat || '?'}] ${x.name || id} (\`${id}\`)`; };
  const renamed = (id) => {
    const a = prev?.tweaks?.[id], b = next?.tweaks?.[id];
    const bits = [];
    if (a && b && a.name !== b.name) bits.push(`renamed from "${a.name}"`);
    if (a && b && a.cat !== b.cat) bits.push(`moved from ${a.cat}`);
    return bits.length ? ` — ${bits.join(', ')}` : '';
  };
  const fn = (list, file) => list.map((f) => `• \`${f}\` (${file})`);
  const fields = [
    ...listFields('Tweaks added', diff.tweaks.added.map((id) => tw(id, next))),
    ...listFields('Tweaks removed', diff.tweaks.removed.map((id) => tw(id, prev))),
    ...listFields('Tweaks changed', diff.tweaks.changed.map((id) => tw(id, next) + renamed(id))),
    ...listFields('Code added', [...fn(diff.engine.added, 'engine.ps1'), ...fn(diff.ui.added, L.ui)]),
    ...listFields('Code removed', [...fn(diff.engine.removed, 'engine.ps1'), ...fn(diff.ui.removed, L.ui)]),
    ...listFields('Code changed', [...fn(diff.engine.changed, 'engine.ps1'), ...fn(diff.ui.changed, L.ui)]),
  ].slice(0, 24);
  const total = Object.keys(next?.tweaks || {}).length;
  return {
    color: CRIMSON, thumbnail: { url: LOGO },
    title: L.title,
    description: `Live now for ${L.who} (no app release needed).\n`
      + `Pack version \`${prev?.version || '?'}\` → \`${next?.version || '?'}\` · ${total} ${L.tweaks} · ${when(at)}`,
    fields, footer: { text: `RGF21 staff • ${L.footer}`, icon_url: LOGO }, timestamp: new Date(at).toISOString(),
  };
}

// ---- Server deploys ---------------------------------------------------------------------------
export function deploySnapshot(root, dirs = ['src', 'scripts', 'site'], extra = ['package.json', 'package-lock.json']) {
  const files = {};
  const walk = (d) => {
    let list = [];
    try { list = fs.readdirSync(path.join(root, d), { withFileTypes: true }); } catch { return; }
    for (const e of list) {
      const rel = path.posix.join(d, e.name);
      if (e.isDirectory()) { if (e.name !== 'node_modules') walk(rel); }
      else if (e.isFile()) { try { files[rel] = sha(fs.readFileSync(path.join(root, rel))).slice(0, 16); } catch { /* unreadable */ } }
    }
  };
  dirs.forEach(walk);
  for (const f of extra) { try { files[f] = sha(fs.readFileSync(path.join(root, f))).slice(0, 16); } catch { /* missing */ } }
  return files;
}

export function staffDeployEmbed(diff, at = Date.now()) {
  const fields = [
    ...listFields('Files added', diff.added.map((f) => `• \`${f}\``)),
    ...listFields('Files removed', diff.removed.map((f) => `• \`${f}\``)),
    ...listFields('Files changed', diff.changed.map((f) => `• \`${f}\``)),
  ].slice(0, 24);
  return {
    color: 0x6E6E78, thumbnail: { url: LOGO },
    title: 'Server deploy',
    description: `The bot / website (rgf21.com) restarted with changed server files · ${when(at)}`,
    fields, footer: { text: 'RGF21 staff • deploy', icon_url: LOGO }, timestamp: new Date(at).toISOString(),
  };
}

// ---- Posting ----------------------------------------------------------------------------------
export function findStaffChannel(channels = [], name = STAFF_UPDATES_CHANNEL) {
  return (Array.isArray(channels) ? channels : []).find((c) => c.type === 0 && isNamed(c, name));
}

/** Channel id: STAFF_UPDATES_CHANNEL config, else the id setup-discord.js stored, else by name. */
export async function resolveStaffChannel({ token, guildId, channelId, db, api = defaultApi }) {
  if (channelId) return channelId;
  const stored = db?.getKv?.(KV_STAFF_CHANNEL);
  if (stored) return stored;
  const ch = findStaffChannel(await api('GET', `/guilds/${guildId}/channels`, { token }));
  if (!ch) throw new Error(`#${STAFF_UPDATES_CHANNEL} not found (run scripts/setup-discord.js)`);
  db?.setKv?.(KV_STAFF_CHANNEL, ch.id);
  return ch.id;
}

export async function postStaffEmbed({ token, guildId, channelId, db, embed, api = defaultApi }) {
  if (!token || !guildId) throw new Error('Discord token and guild id are required');
  const id = await resolveStaffChannel({ token, guildId, channelId, db, api });
  const msg = await api('POST', `/channels/${id}/messages`, { token, body: { embeds: [embed], allowed_mentions: { parse: [] } } });
  return { channelId: id, messageId: msg.id };
}

/** One staff post per release version (kv list), so a re-run of publish never double-posts. */
export async function postStaffRelease({ db, release, post }) {
  const done = new Set(JSON.parse(db.getKv(KV_STAFF_RELEASES) || '[]'));
  const key = `${release.version}|${release.sha256 || ''}`;
  if (done.has(key)) return { skipped: 'already-posted' };
  const embed = staffReleaseEmbed(release);
  const res = await post(embed);
  done.add(key);
  db.setKv(KV_STAFF_RELEASES, JSON.stringify([...done].slice(-200)));
  return { posted: true, embed, res };
}

/**
 * Polls the pack (default every 30 s). A change is posted once it has been stable for one poll
 * (so a multi-file deploy becomes one post). First run stores the snapshot silently.
 */
export function createStaffPackWatcher({ load, db, post, intervalMs = 30_000, now = Date.now, log = console,
  setInterval: si = setInterval, clearInterval: ci = clearInterval,
  kvKey = KV_STAFF_PACK, snapshot = packSnapshot, labels = {}, name = 'pack' } = {}) {
  let iv = null, pendingKey = null, busy = false;
  const read = () => { try { return JSON.parse(db.getKv(kvKey) || 'null'); } catch { return null; } };
  async function tick() {
    if (busy) return { skipped: 'busy' };
    let cur;
    try { cur = snapshot(load()); } catch (e) { return { skipped: 'pack-error', error: e }; }
    const prev = read();
    if (!prev) { db.setKv(kvKey, JSON.stringify(cur)); return { seeded: true }; }
    const diff = diffPackSnapshots(prev, cur);
    if (!diff.changed) { pendingKey = null; return { skipped: 'unchanged' }; }
    const key = sha(JSON.stringify(cur));
    if (pendingKey !== key) { pendingKey = key; return { skipped: 'settling' }; }
    busy = true;
    try {
      const embed = staffPackEmbed(diff, prev, cur, now(), labels);
      await post(embed);
      db.setKv(kvKey, JSON.stringify(cur));
      pendingKey = null;
      log.log?.(`[staff-updates] ${name} change posted`);
      return { posted: true, embed, diff };
    } catch (e) {
      log.error?.(`[staff-updates] ${name} post failed (will retry):`, e?.message || e);
      return { error: e };
    } finally { busy = false; }
  }
  return {
    tick,
    start() { tick().catch(() => {}); iv = si(() => { tick().catch(() => {}); }, intervalMs); iv?.unref?.(); },
    stop() { if (iv) ci(iv); iv = null; },
  };
}

/** On start: compare server files with the last start; post the changed list once. */
export async function announceDeploy({ db, root, post, now = Date.now, snapshot = deploySnapshot }) {
  const cur = snapshot(root);
  let prev = null;
  try { prev = JSON.parse(db.getKv(KV_STAFF_DEPLOY) || 'null'); } catch { prev = null; }
  if (!prev) { db.setKv(KV_STAFF_DEPLOY, JSON.stringify(cur)); return { seeded: true }; }
  const diff = diffMap(prev, cur);
  if (!diff.added.length && !diff.removed.length && !diff.changed.length) return { skipped: 'unchanged' };
  const embed = staffDeployEmbed(diff, now());
  await post(embed);
  db.setKv(KV_STAFF_DEPLOY, JSON.stringify(cur));
  return { posted: true, embed, diff };
}
