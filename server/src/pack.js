// Premium pack: the Premium tweaks, actions and pages of RGF21 live HERE (PREMIUM_PACK_DIR,
// default ./premium), not in the app. The app only gets them from:
//
// POST /api/premium/pack   Authorization: Bearer <CALIP1 token from /api/premium/verify>
//                          { hwid, pub: { n, e } }   (pub = a fresh RSA public key the app made in memory)
//   Every call: the token must be signed by us, not expired, issued in the last PACK_TOKEN_MAX_AGE_HOURS,
//   for this hwid; the database must still say Premium is active and locked to this same PC. Rate limited.
//   The answer is sealed for this one request (sealForClient) and watermarked with the buyer's Discord id;
//   every fetch is written to the pack_fetches table.
//
// POST /api/premium/undo   { accessToken, hwid, pub }   (no Premium needed)
//   For people who HAD Premium: the revert-only data (no "on" values, no apply code) so the app can turn
//   Premium tweaks off after Premium ends.
//
// Files in the pack dir (reloaded when they change):
//   tweaks.json  - array of tweak objects (see premium/edit-premium-pack.md); validated by validatePack()
//   engine.ps1   - PowerShell helpers/actions the tweaks use (runs in the app's engine and its jobs)
//   ui.ps1       - Premium page code (WPF), runs on the app's UI thread
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import zlib from 'node:zlib';
import { isActive } from './premium.js';
import { HWID_RE, verifyToken, createRateLimiter, discordUser } from './hwid.js';

export const PACK_FORMAT = 1;
export const PREMIUM_CATS = ['Presets', 'Benchmark', 'NVIDIA', 'AMD', 'Fortnite', 'GameGpu', 'GameSession', 'Profiles',
  'LaptopPower', 'Audio', 'Input', 'Responsiveness', 'Power', 'System', 'Services', 'Network', 'Debloat', 'Startup', 'Discord', 'Restore', 'Tools'];
// Pages added in a later app: a tweak names one in Page and keeps an older Cat for older apps (4.4.2: Interrupts).
export const NEWER_PAGES = ['Interrupts'];
const LEVELS = ['Safe', 'Moderate', 'Advanced'];
const REG_TYPES = ['DWord', 'QWord', 'String', 'ExpandString', 'Binary', 'MultiString'];
const SVC_START = ['auto', 'demand', 'delayed-auto', 'disabled'];
const KNOWN_KEYS = new Set(['Id', 'Cat', 'Name', 'Level', 'Rec', 'After', 'Section', 'Desc', 'Info', 'Missing', 'Available', 'Cpu',
  'Reg', 'Svc', 'Tasks', 'Power', 'Nv', 'Ini', 'Detect', 'Apply', 'Revert', 'Live', 'Page']);
const MECHANISMS = ['Reg', 'Svc', 'Tasks', 'Power', 'Nv', 'Ini', 'Apply'];
const TAGS = ['$ps', '$long', '$double', '$bytes'];
const TOKEN_RE = /^[A-Za-z0-9._~+/=-]{10,200}$/;

// ---------------------------------------------------------------------------------------------------
// Validation
const isTag = (v) => v && typeof v === 'object' && !Array.isArray(v) && Object.keys(v).length === 1 && Object.keys(v)[0].startsWith('$');
const isCode = (v) => isTag(v) && typeof v.$ps === 'string';
const isNum = (v) => Number.isInteger(v) || (isTag(v) && (typeof v.$long === 'string' || typeof v.$double === 'string'));
const asList = (v) => (Array.isArray(v) ? v : (v == null ? [] : [v]));

function checkTags(v, where, errors) {
  if (Array.isArray(v)) return v.forEach((x, i) => checkTags(x, `${where}[${i}]`, errors));
  if (v && typeof v === 'object') {
    const keys = Object.keys(v);
    if (keys.some((k) => k.startsWith('$'))) {
      if (keys.length !== 1 || !TAGS.includes(keys[0]) || typeof v[keys[0]] !== 'string') errors.push(`${where}: unknown typed value ${JSON.stringify(v).slice(0, 60)}`);
      else if (keys[0] === '$long' && !/^-?\d+$/.test(v.$long)) errors.push(`${where}: $long must be digits`);
      else if (keys[0] === '$ps' && !v.$ps.trim()) errors.push(`${where}: empty code`);
      return;
    }
    for (const k of keys) checkTags(v[k], `${where}.${k}`, errors);
  }
}

/** Checks the pack sources. Returns { errors: [...], warnings: [...] } - errors block serving. */
export function validatePack({ tweaks, engine = '', ui = '' }) {
  const errors = []; const warnings = [];
  const ascii = (s, where) => { if (/[^\x09\x0a\x0d\x20-\x7e]/.test(s)) errors.push(`${where}: only plain ASCII is allowed (the app is ASCII)`); };
  ascii(engine, 'engine.ps1'); ascii(ui, 'ui.ps1');
  if (!Array.isArray(tweaks)) return { errors: ['tweaks.json must be a JSON array'], warnings };
  ascii(JSON.stringify(tweaks), 'tweaks.json');
  const engineFns = new Set([...engine.matchAll(/^function\s+([A-Za-z][\w-]*)/gm)].map((m) => m[1]));
  const uiFns = new Set([...ui.matchAll(/^function\s+([A-Za-z][\w-]*)/gm)].map((m) => m[1]));
  // The app makes top-level "function X" / "$x =" lines script-wide; inside a here-string that would change the text.
  for (const [name, code] of [['engine.ps1', engine], ['ui.ps1', ui]]) {
    let inHere = false;
    code.split(/\r?\n/).forEach((line, i) => {
      if (inHere) {
        if (/^['"]@/.test(line)) inHere = false;
        else if (/^(\$[A-Za-z_]\w*\s*=|function\s)/.test(line)) errors.push(`${name} line ${i + 1}: indent this line - a here-string line may not start with "$x =" or "function"`);
      } else if (/@['"]\s*$/.test(line)) inHere = true;
    });
  }
  for (const f of engineFns) if (uiFns.has(f)) errors.push(`function ${f} is defined in both engine.ps1 and ui.ps1`);
  if (!engineFns.has('Invoke-PremiumAction')) warnings.push('engine.ps1 has no Invoke-PremiumAction (Premium actions will be skipped)');
  const ids = new Set();
  tweaks.forEach((t, i) => {
    const w = `tweak #${i + 1}${t?.Id ? ` (${t.Id})` : ''}`;
    if (!t || typeof t !== 'object' || Array.isArray(t)) return errors.push(`${w}: must be an object`);
    for (const k of Object.keys(t)) if (!KNOWN_KEYS.has(k)) errors.push(`${w}: unknown field "${k}"`);
    if (typeof t.Id !== 'string' || !/^[a-z0-9][a-z0-9-]*$/.test(t.Id)) errors.push(`${w}: Id must be lowercase letters, digits and dashes`);
    else if (ids.has(t.Id)) errors.push(`${w}: duplicate Id`);
    else ids.add(t.Id);
    if (!PREMIUM_CATS.includes(t.Cat)) errors.push(`${w}: Cat must be one of the Premium pages: ${PREMIUM_CATS.join(', ')}`);
    if ('Page' in t && !NEWER_PAGES.includes(t.Page)) errors.push(`${w}: Page must be one of ${NEWER_PAGES.join(', ')} (Cat stays the page older apps use)`);
    if (typeof t.Name !== 'string' || !t.Name.trim()) errors.push(`${w}: Name is required`);
    if (typeof t.Desc !== 'string') errors.push(`${w}: Desc is required`);
    if (!LEVELS.includes(t.Level)) errors.push(`${w}: Level must be Safe, Moderate or Advanced`);
    if (!(typeof t.Rec === 'boolean' || isCode(t.Rec))) errors.push(`${w}: Rec must be true/false or {"$ps": code}`);
    for (const k of ['Section', 'Missing', 'After']) if (k in t && typeof t[k] !== 'string') errors.push(`${w}: ${k} must be text`);
    if ('Info' in t && !(typeof t.Info === 'string' || (Array.isArray(t.Info) && t.Info.every((x) => typeof x === 'string')))) errors.push(`${w}: Info must be text or a list of lines`);
    // 4.4.2: a retired tweak stays only so people who applied it can undo it. Older apps hide it through Cpu,
    // 4.4.2+ shows it only while it is still on (Missing = why it was retired).
    if (t.Section === 'Retired' && (t.Rec !== false || t.Cpu !== 'Retired' || typeof t.Missing !== 'string')) errors.push(`${w}: a retired tweak needs Rec false, Cpu "Retired" and Missing (the reason)`);
    if ('Available' in t && !isCode(t.Available)) errors.push(`${w}: Available must be {"$ps": code}`);
    const mech = MECHANISMS.filter((k) => k in t);
    if (mech.length !== 1) errors.push(`${w}: needs exactly one of Reg, Svc, Tasks, Power, Nv, Ini or Detect/Apply/Revert (has ${mech.join(', ') || 'none'})`);
    if ('Reg' in t) {
      if (isCode(t.Reg)) { if (!engineRefs(t.Reg.$ps, engineFns).length && !/RegEntry/.test(t.Reg.$ps)) warnings.push(`${w}: Reg code calls no engine helper`); }
      else for (const [j, e] of asList(t.Reg).entries()) {
        if (typeof e?.P !== 'string' || !/^(HKLM|HKCU|HKCR|HKU|HKCC):\\/.test(e.P)) errors.push(`${w}: Reg[${j}].P must be a registry path like HKLM:\\...`);
        if (typeof e?.N !== 'string') errors.push(`${w}: Reg[${j}].N (value name) is required`);
        if (!REG_TYPES.includes(e?.T ?? 'DWord')) errors.push(`${w}: Reg[${j}].T must be one of ${REG_TYPES.join(', ')}`);
        if (!('On' in (e || {}))) errors.push(`${w}: Reg[${j}].On is required`);
        if (!('Off' in (e || {}))) errors.push(`${w}: Reg[${j}].Off is required (null = delete the value)`);
      }
    }
    if ('Svc' in t) for (const [j, s] of asList(t.Svc).entries()) {
      if (typeof s?.N !== 'string' || !/^[\w .$()-]+$/.test(s.N)) errors.push(`${w}: Svc[${j}].N must be a service name`);
      if (!SVC_START.includes(s?.D)) errors.push(`${w}: Svc[${j}].D (default start) must be ${SVC_START.join(', ')}`);
    }
    if ('Tasks' in t) for (const [j, x] of asList(t.Tasks).entries()) if (!Array.isArray(x) || x.length !== 2 || x.some((s) => typeof s !== 'string')) errors.push(`${w}: Tasks[${j}] must be ["\\\\Task\\\\Path\\\\", "TaskName"]`);
    if ('Power' in t) { const p = t.Power || {}; if (typeof p.Sub !== 'string' || typeof p.Set !== 'string' || !isNum(p.On) || !isNum(p.Off)) errors.push(`${w}: Power needs Sub, Set, On, Off`); }
    if ('Nv' in t) for (const [j, n] of asList(t.Nv).entries()) if (!isNum(n?.Id) || !isNum(n?.On)) errors.push(`${w}: Nv[${j}] needs Id and On`);
    if ('Ini' in t) for (const [j, n] of asList(t.Ini).entries()) if (typeof n?.S !== 'string' || typeof n?.K !== 'string') errors.push(`${w}: Ini[${j}] needs S (section) and K (key)`);
    if ('Apply' in t || 'Detect' in t || 'Revert' in t) {
      for (const k of ['Detect', 'Apply', 'Revert']) if (!isCode(t[k])) errors.push(`${w}: code tweaks need Detect, Apply and Revert as {"$ps": code}`);
    }
    checkTags(t, w, errors);
  });
  return { errors, warnings, count: tweaks.length, engineFunctions: engineFns.size, uiFunctions: uiFns.size };
}

function engineRefs(code, fns) {
  return [...new Set([...String(code).matchAll(/[A-Za-z]+-[A-Za-z][\w]*/g)].map((m) => m[0]))].filter((n) => fns.has(n));
}

// ---------------------------------------------------------------------------------------------------
// Loading (cached; reloaded when a file changes)

/** Splits engine.ps1 into top-level chunks: functions and $variables (with their continuation lines). */
export function splitChunks(code) {
  const lines = code.replace(/\r\n/g, '\n').split('\n');
  const chunks = []; let cur = null;
  for (const line of lines) {
    const f = /^function\s+(?:script:)?([A-Za-z][\w-]*)/.exec(line);
    const v = /^\$([A-Za-z_]\w*)\s*=/.exec(line);
    if (f || v) { cur = { kind: f ? 'fn' : 'var', name: f ? f[1] : v[1], lines: [line] }; chunks.push(cur); continue; }
    if (cur) cur.lines.push(line);
  }
  return chunks.map((c) => ({ ...c, text: c.lines.join('\n').replace(/\n+$/, '') }));
}

/** Revert-only helpers: the engine.ps1 functions/variables the undo items need (transitively). */
export function undoHelpers(engine, items) {
  const chunks = splitChunks(engine);
  const byName = new Map(chunks.map((c) => [c.kind === 'fn' ? c.name : `$${c.name}`, c]));
  const want = new Set(); const queue = [JSON.stringify(items)];
  while (queue.length) {
    const text = queue.pop();
    for (const m of text.matchAll(/[A-Za-z]+-[A-Za-z]\w*|\$(?:script:)?([A-Za-z_]\w*)/g)) {
      const key = m[1] ? `$${m[1]}` : m[0];
      const c = byName.get(key);
      if (c && !want.has(c)) { want.add(c); queue.push(c.text); }
    }
  }
  return chunks.filter((c) => want.has(c)).map((c) => c.text).join('\n\n');
}

export function createPackStore(dir) {
  let cache = null;
  const files = ['tweaks.json', 'engine.ps1', 'ui.ps1'];
  return {
    dir,
    load() {
      const stamp = files.map((f) => { try { return fs.statSync(path.join(dir, f)).mtimeMs; } catch { return 0; } }).join('|');
      if (cache && cache.stamp === stamp) return cache;
      const read = (f) => fs.readFileSync(path.join(dir, f), 'utf8').replace(/\r\n/g, '\n');
      const tweaks = JSON.parse(read('tweaks.json'));
      const engine = read('engine.ps1'); const ui = read('ui.ps1');
      const v = validatePack({ tweaks, engine, ui });
      if (v.errors.length) throw new Error(`premium pack is invalid: ${v.errors.slice(0, 5).join('; ')}`);
      const version = crypto.createHash('sha256').update(JSON.stringify(tweaks)).update(engine).update(ui).digest('hex').slice(0, 12);
      const undoItems = tweaks.map(undoItem);
      cache = {
        stamp, tweaks, engine, ui, version,
        tweaksText: JSON.stringify({ tweaks }),
        undoText: JSON.stringify({ v: PACK_FORMAT, packVersion: version, items: undoItems, helpers: undoHelpers(engine, undoItems) }),
      };
      console.log(`[pack] loaded ${tweaks.length} Premium tweaks (version ${version})`);
      return cache;
    },
  };
}

/** What the undo list keeps of a tweak: how to detect and turn it OFF - never its "on" values or apply code. */
export function undoItem(t) {
  const o = { Id: t.Id, Cat: t.Cat, Name: t.Name };
  if (t.After) o.After = t.After;
  if (t.Available) o.Available = t.Available;
  if (t.Reg) o.Reg = isCode(t.Reg) ? t.Reg : asList(t.Reg).map((e) => ({ P: e.P, N: e.N, T: e.T ?? 'DWord', Off: e.Off ?? null }));
  else if (t.Svc) o.Svc = t.Svc;
  else if (t.Tasks) o.Tasks = t.Tasks;
  else if (t.Power) o.Power = { Sub: t.Power.Sub, Set: t.Power.Set, Off: t.Power.Off };
  else if (t.Nv) o.Nv = true;
  else if (t.Ini) o.Ini = true;
  else if (t.Detect && t.Revert) { o.Detect = t.Detect; o.Revert = t.Revert; }
  return o;
}

// ---------------------------------------------------------------------------------------------------
// Per-request encryption (works with .NET Framework / Windows PowerShell 5.1: no AES-GCM there)
//   ek  = RSA-OAEP(SHA-1) of 64 random bytes: 32 = AES-256 key, 32 = HMAC-SHA256 key
//   ct  = AES-256-CBC/PKCS7 of gzip(plaintext), iv = 16 random bytes
//   mac = HMAC-SHA256(macKey, "CALIPACK1|" + nonce + "|" + hwid  ||  iv  ||  ct)

/** Turns the app's { n, e } (base64 big-endian) into a public key; only RSA 2048-4096 accepted. */
export function clientPublicKey(pub) {
  if (!pub || typeof pub.n !== 'string' || typeof pub.e !== 'string' || pub.n.length > 1100 || pub.e.length > 12) return null;
  const n = Buffer.from(pub.n, 'base64'); const e = Buffer.from(pub.e, 'base64');
  const strip = (b) => { let i = 0; while (i < b.length - 1 && b[i] === 0) i++; return b.subarray(i); };
  const nn = strip(n); const bits = nn.length * 8;
  if (bits < 2048 || bits > 4096 || !(nn[0] & 0x80) || e.length === 0) return null;
  try {
    return crypto.createPublicKey({ key: { kty: 'RSA', n: nn.toString('base64url'), e: strip(e).toString('base64url') }, format: 'jwk' });
  } catch { return null; }
}

export function sealForClient(publicKey, hwid, plaintext) {
  const keys = crypto.randomBytes(64);
  const iv = crypto.randomBytes(16);
  const nonce = crypto.randomBytes(16).toString('hex');
  const cipher = crypto.createCipheriv('aes-256-cbc', keys.subarray(0, 32), iv);
  const ct = Buffer.concat([cipher.update(zlib.gzipSync(Buffer.from(plaintext, 'utf8'))), cipher.final()]);
  const mac = crypto.createHmac('sha256', keys.subarray(32)).update(`CALIPACK1|${nonce}|${hwid}`).update(iv).update(ct).digest();
  const ek = crypto.publicEncrypt({ key: publicKey, padding: crypto.constants.RSA_PKCS1_OAEP_PADDING, oaepHash: 'sha1' }, keys);
  keys.fill(0);
  return { v: 1, alg: 'RSA-OAEP/AES-256-CBC/HMAC-SHA256', ek: ek.toString('base64'), iv: iv.toString('base64'), nonce, ct: ct.toString('base64'), mac: mac.toString('base64') };
}

/** Test helper: the app's side of sealForClient. */
export function openSealed(privateKey, hwid, sealed) {
  const keys = crypto.privateDecrypt({ key: privateKey, padding: crypto.constants.RSA_PKCS1_OAEP_PADDING, oaepHash: 'sha1' }, Buffer.from(sealed.ek, 'base64'));
  const iv = Buffer.from(sealed.iv, 'base64'); const ct = Buffer.from(sealed.ct, 'base64');
  const mac = crypto.createHmac('sha256', keys.subarray(32)).update(`CALIPACK1|${sealed.nonce}|${hwid}`).update(iv).update(ct).digest();
  if (!crypto.timingSafeEqual(mac, Buffer.from(sealed.mac, 'base64'))) throw new Error('bad mac');
  const d = crypto.createDecipheriv('aes-256-cbc', keys.subarray(0, 32), iv);
  return zlib.gunzipSync(Buffer.concat([d.update(ct), d.final()])).toString('utf8');
}

// ---------------------------------------------------------------------------------------------------
// Handlers

export function createPackHandlers({ db, config, privateKey, store, fetchImpl = globalThis.fetch, now = () => Date.now() }) {
  const publicKey = crypto.createPublicKey(privateKey);
  const maxAgeMs = (config.packTokenMaxAgeHours ?? 24) * 3600 * 1000;
  const ipLimiter = createRateLimiter({ limit: config.packRatePerIp ?? 30, windowMs: 10 * 60 * 1000, now });
  const userLimiter = createRateLimiter({ limit: config.packRatePerUser ?? 20, windowMs: 60 * 60 * 1000, now });
  const undoIpLimiter = createRateLimiter({ limit: config.packRatePerIp ?? 30, windowMs: 10 * 60 * 1000, now });
  const undoUserLimiter = createRateLimiter({ limit: 10, windowMs: 60 * 60 * 1000, now });
  const limited = (res, wait) => res.set('Retry-After', String(wait)).status(429).json({ error: 'rate_limited' });
  const log = (row) => { try { db.logPackFetch({ created_at: now(), ...row }); } catch (e) { console.error('[pack] log failed:', e.message); } };

  async function pack(req, res) {
    const ip = req.ip || 'unknown';
    const wait = ipLimiter.hit(ip);
    if (wait) return limited(res, wait);
    const m = /^Bearer\s+(\S+)$/.exec(req.get('authorization') || '');
    if (!m) return res.status(401).json({ error: 'no_token' });
    let claims = null;
    try { claims = verifyToken(publicKey, m[1]); } catch { claims = null; }
    if (!claims || typeof claims.d !== 'string' || typeof claims.h !== 'string') return res.status(401).json({ error: 'invalid_token' });
    const t = now();
    if (!(claims.exp * 1000 > t) || !(claims.iat * 1000 > t - maxAgeMs) || claims.iat * 1000 > t + 300000) return res.status(401).json({ error: 'token_expired' });

    const body = (req.body && typeof req.body === 'object') ? req.body : {};
    const hwid = typeof body.hwid === 'string' ? body.hwid.toLowerCase() : '';
    if (!HWID_RE.test(hwid)) return res.status(400).json({ error: 'bad_request' });
    const key = clientPublicKey(body.pub);
    if (!key) return res.status(400).json({ error: 'bad_key' });
    if (claims.h !== hwid) { log({ discord_id: claims.d, ip, result: 'hwid_mismatch' }); return res.status(403).json({ error: 'hwid_mismatch' }); }

    const wait2 = userLimiter.hit(claims.d);
    if (wait2) { log({ discord_id: claims.d, ip, result: 'rate_limited' }); return limited(res, wait2); }

    const user = db.getUser(claims.d);
    if (!isActive(user, t)) { log({ discord_id: claims.d, ip, result: 'not_premium' }); return res.status(403).json({ error: 'not_premium' }); }
    if (user.hwid !== hwid) { log({ discord_id: claims.d, ip, result: 'hwid_mismatch' }); return res.status(403).json({ error: 'hwid_mismatch' }); }
    if (user.hwid_bound_at && claims.iat * 1000 < user.hwid_bound_at - 1000) { log({ discord_id: claims.d, ip, result: 'token_revoked' }); return res.status(401).json({ error: 'token_revoked' }); }

    let p;
    try { p = store.load(); } catch (e) { console.error('[pack]', e.message); return res.status(503).json({ error: 'pack_unavailable' }); }
    const fetchId = crypto.randomBytes(8).toString('hex');
    const exp = Math.floor(Math.min(user.expires_at, t + 48 * 3600 * 1000) / 1000);
    const mark = `# RGF21 Premium pack ${p.version} - licensed to Discord ${claims.d} - fetch ${fetchId} - do not share\n`;
    const plain = JSON.stringify({
      v: PACK_FORMAT, packVersion: p.version, d: claims.d, h: hwid, iat: Math.floor(t / 1000), exp, fetchId,
      engine: mark + p.engine, ui: mark + p.ui, tweaks: p.tweaksText,
    });
    db.touchHwid(claims.d, t);
    log({ discord_id: claims.d, ip, result: 'ok', fetch_id: fetchId, pack_version: p.version, app_version: String(body.app || '').slice(0, 16) });
    return res.set('Cache-Control', 'no-store').json(sealForClient(key, hwid, plain));
  }

  async function undo(req, res) {
    const ip = req.ip || 'unknown';
    const wait = undoIpLimiter.hit(ip);
    if (wait) return limited(res, wait);
    const body = (req.body && typeof req.body === 'object') ? req.body : {};
    const hwid = typeof body.hwid === 'string' ? body.hwid.toLowerCase() : '';
    if (typeof body.accessToken !== 'string' || !TOKEN_RE.test(body.accessToken) || !HWID_RE.test(hwid)) return res.status(400).json({ error: 'bad_request' });
    const key = clientPublicKey(body.pub);
    if (!key) return res.status(400).json({ error: 'bad_key' });
    const who = await discordUser(fetchImpl, body.accessToken);
    if (who.status === 'invalid') return res.status(401).json({ error: 'invalid_token' });
    if (who.status !== 'ok') return res.status(502).json({ error: 'discord_unavailable' });
    const id = String(who.user.id);
    const wait2 = undoUserLimiter.hit(id);
    if (wait2) return limited(res, wait2);
    const user = db.getUser(id);
    if (!user || !(user.expires_at > 0)) { log({ discord_id: id, ip, result: 'undo_never_premium' }); return res.status(403).json({ error: 'never_premium' }); }
    let p;
    try { p = store.load(); } catch (e) { console.error('[pack]', e.message); return res.status(503).json({ error: 'pack_unavailable' }); }
    log({ discord_id: id, ip, result: 'undo', pack_version: p.version, app_version: String(body.app || '').slice(0, 16) });
    return res.set('Cache-Control', 'no-store').json(sealForClient(key, hwid, p.undoText));
  }
  return { pack, undo };
}
