// Free pack: the free tweaks, one-click installs, NVIDIA driver installer, connection test, health
// checks and benchmark of RGF21 live HERE (FREE_PACK_DIR, default ./free), not in the app (since 4.3.9).
//
// POST /api/free/pack   { accessToken, hwid, pub: { n, e }, app }
//   Any signed-in Discord user (no Premium needed). The Discord token is checked with Discord (cached
//   for a few minutes by its hash), rate limited per IP and per user. The answer is signed with the
//   same key as the Premium tokens (the app checks it with the public key it ships), watermarked with
//   the user's Discord id, bound to this PC's hashed id and sealed for this one request (sealForClient).
//   Every fetch is written to pack_fetches (result 'free_ok').
//
// Files in the pack dir (reloaded when they change):
//   engine.ps1    - runs in the app's engine (and its background jobs) after the app's own core
//   ui-bench.ps1  - Benchmark / FPS capture page code (WPF, UI thread)
//   ui-net.ps1    - connection test page code (WPF, UI thread)
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { HWID_RE, createRateLimiter, discordUser } from './hwid.js';
import { clientPublicKey, sealForClient } from './pack.js';

export const FREE_PACK_FORMAT = 1;
export const FREE_FILES = ['engine.ps1', 'ui-bench.ps1', 'ui-net.ps1'];
const TOKEN_RE = /^[A-Za-z0-9._~+/=-]{10,200}$/;

// What the app calls from the pack; a pack without them would break the app.
export const FREE_REQUIRED = {
  'engine.ps1': ['Get-FreeTweaks', 'Get-InstallItems', 'Install-TimerService', 'Get-TimerLine', 'Get-SystemReport'],
  'ui-bench.ps1': ['New-BenchmarkContent', 'Start-Benchmark', 'Add-FpsSection'],
  'ui-net.ps1': ['New-NetTestContent'],
};
// The app's own core (undo, restore points, pack loading): the pack may never replace these.
export const CLIENT_CORE = ['Get-Tweaks', 'Invoke-Tweak', 'Test-Tweak', 'Get-RegEntries', 'Read-Originals', 'Write-Originals',
  'Backup-RegOriginal', 'Restore-RegOriginal', 'Invoke-PremiumUndo', 'Invoke-OfflineUndo', 'Invoke-Action', 'New-SafeRestorePoint',
  'Import-PackCode', 'Remove-PackCode', 'ConvertFrom-PackValue', 'Get-PremiumTweaks', 'Test-TimerService', 'Stop-TimerService',
  'Uninstall-TimerService', 'Get-TimerNow', 'Write-Log', 'Set-RegValue', 'Get-RegValue', 'Save-UndoCache', 'Open-FreePack',
  'Show-FreePackLoader', 'Start-SecureFetch', 'Get-Hwid', 'Read-DiscordSession', 'Save-DiscordSession', 'Test-PremiumToken'];

const fnNames = (code) => [...code.matchAll(/^function\s+(?:script:|global:)?([A-Za-z][\w-]*)/gm)].map((m) => m[1]);

/** The free tweak table rows (Id, Cat, Name) as written in Get-FreeTweaks. */
export function freeTweakRows(engine) {
  const text = String(engine).replace(/\r\n/g, '\n');
  const start = text.search(/^function Get-FreeTweaks\s*\{/m);
  if (start < 0) return [];
  const end = text.indexOf('\n}\n', start);
  const body = text.slice(start, end < 0 ? undefined : end);
  return [...body.matchAll(/@\{\s*Id\s*=\s*'([^']+)'\s*;\s*Cat\s*=\s*'([^']+)'\s*;\s*Name\s*=\s*'((?:[^']|'')*)'/g)]
    .map((m) => ({ Id: m[1], Cat: m[2], Name: m[3].replace(/''/g, "'") }));
}

/** Checks the free pack sources. { errors, warnings, ... } - errors block serving. */
export function validateFreePack({ engine = '', uiBench = '', uiNet = '' }, { premiumEngine = '', premiumUi = '', premiumTweaks = [] } = {}) {
  const errors = []; const warnings = [];
  const files = { 'engine.ps1': engine, 'ui-bench.ps1': uiBench, 'ui-net.ps1': uiNet };
  const defined = {};
  for (const [name, code] of Object.entries(files)) {
    if (!code.trim()) { errors.push(`${name} is empty`); continue; }
    const bad = [...code].findIndex((c) => c.charCodeAt(0) > 126 || (c.charCodeAt(0) < 32 && !'\t\n\r'.includes(c)));
    if (bad >= 0) errors.push(`${name}: non-ASCII character at offset ${bad} (the app is ASCII-only)`);
    if (/^\s*<#\s*:/m.test(code) || /^@echo off/mi.test(code)) errors.push(`${name}: looks like the app launcher, not pack code`);
    defined[name] = fnNames(code);
    for (const f of FREE_REQUIRED[name]) if (!defined[name].includes(f)) errors.push(`${name}: function ${f} is missing (the app calls it)`);
    for (const f of defined[name]) if (CLIENT_CORE.includes(f)) errors.push(`${name}: must not define ${f} (it is part of the app's undo/loader core)`);
    // Here-strings: the pack is dot-sourced as is, but keep the same rule as the Premium pack for safety.
    let inHere = false;
    code.split(/\r?\n/).forEach((line, i) => {
      if (inHere) { if (/^['"]@/.test(line)) inHere = false; }
      else if (/@['"]\s*$/.test(line)) inHere = true;
    });
    if (inHere) errors.push(`${name}: a here-string is not closed`);
  }
  const seen = new Map();
  for (const [name, list] of Object.entries(defined)) for (const f of list) {
    if (seen.has(f) && seen.get(f) !== name) errors.push(`function ${f} is defined in both ${seen.get(f)} and ${name}`);
    seen.set(f, name);
  }
  const premiumFns = new Set([...fnNames(premiumEngine), ...fnNames(premiumUi)]);
  // Allowed (the Premium pack ships richer versions of some free pages, e.g. FPS capture), but reported.
  for (const f of seen.keys()) if (premiumFns.has(f)) warnings.push(`function ${f} is also in the Premium pack (Premium's version is used while it is loaded)`);
  const rows = freeTweakRows(engine);
  const ids = new Set();
  for (const r of rows) {
    if (!/^[a-z0-9][a-z0-9-]*$/.test(r.Id)) errors.push(`free tweak ${r.Id}: Id must be lowercase letters, digits and dashes`);
    if (ids.has(r.Id)) errors.push(`free tweak ${r.Id}: duplicate Id`);
    ids.add(r.Id);
  }
  for (const t of premiumTweaks || []) if (t && ids.has(t.Id)) errors.push(`tweak Id ${t.Id} is in both the free and the Premium pack`);
  if (!rows.length) errors.push('engine.ps1: Get-FreeTweaks has no tweaks');
  if (rows.length && rows.length !== 44) warnings.push(`free pack has ${rows.length} tweaks (44 when it was split out of the app)`);
  return { errors, warnings, count: rows.length, functions: seen.size };
}

export function readFreePack(dir) {
  const read = (f) => fs.readFileSync(path.join(dir, f), 'utf8').replace(/\r\n/g, '\n');
  return { engine: read('engine.ps1'), uiBench: read('ui-bench.ps1'), uiNet: read('ui-net.ps1') };
}

export function createFreePackStore(dir, { premiumStore = null } = {}) {
  let cache = null;
  return {
    dir,
    load() {
      const stamp = FREE_FILES.map((f) => { try { return fs.statSync(path.join(dir, f)).mtimeMs; } catch { return 0; } }).join('|');
      if (cache && cache.stamp === stamp) return cache;
      const src = readFreePack(dir);
      let prem = {};
      try { const p = premiumStore?.load(); if (p) prem = { premiumEngine: p.engine, premiumUi: p.ui, premiumTweaks: p.tweaks }; } catch { prem = {}; }
      const v = validateFreePack(src, prem);
      if (v.errors.length) throw new Error(`free pack is invalid: ${v.errors.slice(0, 5).join('; ')}`);
      const version = crypto.createHash('sha256').update(src.engine).update('\0').update(src.uiBench).update('\0').update(src.uiNet).digest('hex').slice(0, 12);
      cache = { stamp, ...src, version, tweaks: freeTweakRows(src.engine), count: v.count };
      console.log(`[free-pack] loaded ${v.count} free tweaks (version ${version})`);
      return cache;
    },
  };
}

/**
 * POST /api/free/pack handler. Discord token check is cached by the token's hash (never the token).
 */
export function createFreePackHandler({ db, config = {}, privateKey, store, fetchImpl = globalThis.fetch, now = () => Date.now() }) {
  const ipLimiter = createRateLimiter({ limit: config.freePackRatePerIp ?? 30, windowMs: 10 * 60 * 1000, now });
  const userLimiter = createRateLimiter({ limit: config.freePackRatePerUser ?? 20, windowMs: 60 * 60 * 1000, now });
  // 6 h (was 10 min): RGF21 checks this at every start, so this saves a Discord round trip on most starts.
  // The pack is free, watermarked for the account and PC, and runs out after 48 h anyway.
  const cacheMs = 6 * 60 * 60 * 1000;
  const who = new Map();   // sha256(token) -> { id, until }
  const limited = (res, wait) => res.set('Retry-After', String(wait)).status(429).json({ error: 'rate_limited' });
  const log = (row) => { try { db.logPackFetch({ created_at: now(), ...row }); } catch (e) { console.error('[free-pack] log failed:', e.message); } };

  async function userFor(token) {
    const k = crypto.createHash('sha256').update(token).digest('hex');
    const t = now(); const hit = who.get(k);
    if (hit && hit.until > t) return { status: 'ok', id: hit.id };
    const r = await discordUser(fetchImpl, token);
    if (r.status !== 'ok') return r;
    const id = String(r.user.id);
    who.set(k, { id, until: t + cacheMs });
    if (who.size > 5000) for (const [kk, v] of who) if (v.until <= t) who.delete(kk);
    return { status: 'ok', id };
  }

  return async function freePack(req, res) {
    const ip = req.ip || 'unknown';
    const wait = ipLimiter.hit(ip);
    if (wait) return limited(res, wait);
    const body = (req.body && typeof req.body === 'object') ? req.body : {};
    const hwid = typeof body.hwid === 'string' ? body.hwid.toLowerCase() : '';
    if (typeof body.accessToken !== 'string' || !body.accessToken) return res.status(401).json({ error: 'no_token' });
    if (!TOKEN_RE.test(body.accessToken) || !HWID_RE.test(hwid)) return res.status(400).json({ error: 'bad_request' });
    const key = clientPublicKey(body.pub);
    if (!key) return res.status(400).json({ error: 'bad_key' });
    const u = await userFor(body.accessToken);
    if (u.status === 'invalid') { log({ ip, result: 'free_invalid_token' }); return res.status(401).json({ error: 'invalid_token' }); }
    if (u.status !== 'ok') return res.status(502).json({ error: 'discord_unavailable' });
    const wait2 = userLimiter.hit(u.id);
    if (wait2) { log({ discord_id: u.id, ip, result: 'free_rate_limited' }); return limited(res, wait2); }
    let p;
    try { p = store.load(); } catch (e) { console.error('[free-pack]', e.message); return res.status(503).json({ error: 'pack_unavailable' }); }
    const t = now();
    const fetchId = crypto.randomBytes(8).toString('hex');
    const mark = `# RGF21 free pack ${p.version} - for Discord ${u.id} - fetch ${fetchId} - not for redistribution\n`;
    const inner = JSON.stringify({
      v: FREE_PACK_FORMAT, kind: 'free', packVersion: p.version, d: u.id, h: hwid,
      iat: Math.floor(t / 1000), exp: Math.floor(t / 1000) + 48 * 3600, fetchId,
      engine: mark + p.engine, uiBench: mark + p.uiBench, uiNet: mark + p.uiNet,
    });
    const s = crypto.sign('sha256', Buffer.from(inner, 'utf8'), privateKey).toString('base64');
    log({ discord_id: u.id, ip, result: 'free_ok', fetch_id: fetchId, pack_version: p.version, app_version: String(body.app || '').slice(0, 16) });
    return res.set('Cache-Control', 'no-store').json(sealForClient(key, hwid, JSON.stringify({ p: inner, s })));
  };
}
