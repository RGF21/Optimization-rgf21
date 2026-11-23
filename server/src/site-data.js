// Real data for the website: current version, release history and tweak counts per category.
// Everything here is read from files the server already has (no invented numbers), cached by file mtime.
import fs from 'node:fs';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const ROOT = path.join(path.dirname(fileURLToPath(import.meta.url)), '..');
const cache = new Map();
/** Reads + parses a file once per mtime. Returns `fallback` when the file is missing or broken. */
function cached(file, parse, fallback) {
  try {
    const st = fs.statSync(file);
    const c = cache.get(file);
    if (c && c.mtime === st.mtimeMs && c.size === st.size) return c.value;
    const value = parse(fs.readFileSync(file, 'utf8'));
    cache.set(file, { mtime: st.mtimeMs, size: st.size, value });
    return value;
  } catch { return fallback; }
}

/** downloads/version.json (what the launcher installs). */
export function currentRelease(downloadsDir) {
  return cached(path.join(downloadsDir, 'version.json'), (t) => {
    const j = JSON.parse(t);
    return { version: String(j.version || ''), published: j.published ? Date.parse(j.published) || 0 : 0, notes: String(j.notes || ''),
      launcherVersion: String(j.launcherVersion || ''), size: Number(j.size) || 0, sha256: /^[a-f0-9]{64}$/.test(j.sha256 || '') ? j.sha256 : '' };
  }, null);
}

// Category names in the app -> names on the website. Premium details stay vague: category + count only.
const FREE_LABEL = { Gaming: 'Game essentials', Audio: 'Sound', Privacy: 'Privacy', Ads: 'Ads and Start' };
const PREMIUM_LABEL = { Audio: 'Sound', NVIDIA: 'NVIDIA GPU', AMD: 'AMD GPU', Fortnite: 'Game Profiles', Responsiveness: 'Responsiveness', System: 'System',
  Power: 'Power', Network: 'Network', Input: 'Mouse and keyboard', Discord: 'Discord', Services: 'Services' };

/**
 * Counts tweaks per category: free ones from the server-side free pack (4.3.9+, free/engine.ps1) or,
 * before that, from the app script; Premium ones from the server-side Premium pack.
 */
export function tweakCatalog({ downloadsDir, premiumPackDir, freePackDir = null }) {
  const parseFree = (t) => {
    const tweaks = {}, installs = {};
    for (const m of t.matchAll(/@\{ Id = '[^']+'; Cat = '([^']+)'([^\n]*)/g)) {
      if (/Section = 'Retired'/.test(m[2])) continue;   // retired: kept only so people can undo it
      const bucket = /Level = '/.test(m[2]) ? tweaks : installs;
      bucket[m[1]] = (bucket[m[1]] || 0) + 1;
    }
    return { tweaks, installs };
  };
  const has = (f) => f && Object.keys(f.tweaks || {}).length > 0;
  const packFree = freePackDir ? cached(path.join(freePackDir, 'engine.ps1'), parseFree, null) : null;
  const appFile = ['rgf21.cmd', 'cali-tweaks.cmd'].map((f) => path.join(downloadsDir, f)).find((f) => fs.existsSync(f));
  const free = has(packFree) ? packFree : (appFile ? cached(appFile, parseFree, null) : null);
  const premium = cached(path.join(premiumPackDir, 'tweaks.json'), (t) => {
    const j = JSON.parse(t);
    const list = Array.isArray(j) ? j : (j.tweaks || []);
    const c = {};
    for (const x of list) { if (x?.Section === 'Retired') continue; const k = String(x?.Cat || 'Other'); c[k] = (c[k] || 0) + 1; }
    return c;
  }, null);
  const rows = (obj, labels) => Object.entries(obj || {}).map(([k, n]) => ({ key: k, name: labels[k] || k, n })).sort((a, b) => b.n - a.n);
  const sum = (o) => Object.values(o || {}).reduce((a, b) => a + b, 0);
  const freeRows = rows(free?.tweaks, FREE_LABEL);
  const premiumRows = rows(premium, PREMIUM_LABEL);
  return {
    ok: !!(free && premium),
    free: freeRows, premium: premiumRows,
    freeCount: sum(free?.tweaks), premiumCount: sum(premium), installCount: sum(free?.installs),
    total: sum(free?.tweaks) + sum(premium),
  };
}

const cmpVer = (a, b) => {
  const pa = String(a).split('.').map(Number), pb = String(b).split('.').map(Number);
  for (let i = 0; i < Math.max(pa.length, pb.length); i++) { const d = (pa[i] || 0) - (pb[i] || 0); if (d) return d; }
  return 0;
};
/** Splits release notes into short bullet points (one per sentence). */
export function noteLines(notes) {
  return String(notes || '').split(/(?<=\.)\s+(?=[A-Z])/).map((s) => s.trim()).filter(Boolean);
}

/** Release history, newest first: seed file (older releases) + DB update queue + current version.json. */
export function changelog({ db, downloadsDir, seedFile = path.join(ROOT, 'site', 'changelog.json') }) {
  const byVer = new Map();
  const put = (version, date, notes) => {
    if (!version || !/^\d+(\.\d+){0,3}$/.test(version)) return;
    const prev = byVer.get(version);
    byVer.set(version, { version, date: date || prev?.date || 0, notes: notes || prev?.notes || '', premium: prev?.premium || [] });
  };
  for (const r of cached(seedFile, (t) => JSON.parse(t).releases || [], [])) put(String(r.version), Date.parse(r.date) || 0, r.notes);
  let rows = [];
  try { rows = db?.allUpdates ? db.allUpdates() : []; } catch { rows = []; }
  for (const r of [...rows].reverse()) if (r.kind === 'release') put(String(r.version || ''), r.created_at, r.notes);
  const cur = currentRelease(downloadsDir);
  if (cur) put(cur.version, cur.published, cur.notes);
  const list = [...byVer.values()].sort((a, b) => cmpVer(b.version, a.version));
  // Premium pack changes (already vague, category-only lines) go with the release they shipped next to.
  for (const r of rows) {
    if (r.kind !== 'pack' || !r.lines?.length) continue;
    const target = list.filter((x) => x.date && x.date <= r.created_at + 10 * 60 * 1000).sort((a, b) => b.date - a.date)[0] || list[0];
    if (target) for (const l of r.lines) if (!target.premium.includes(l)) target.premium.push(String(l));
  }
  return list.map((x) => ({ ...x, lines: noteLines(x.notes) }));
}
