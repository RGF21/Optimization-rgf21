// Hardware lock (HWID binding): one Premium account works on ONE PC at a time.
//
// POST /api/premium/verify  { accessToken, hwid }
//   accessToken = the user's own Discord OAuth token (scope identify). We ask Discord who it belongs to,
//                 so nobody can claim another person's Discord id.
//   hwid        = 64 hex chars: SHA-256 of the PC's MachineGuid + motherboard serial + system-drive serial
//                 (computed and salted by the app; we never see the raw values).
// Premium comes from OUR database (expires_at), never from the client. The first verify with active
// Premium binds the hwid; a different hwid afterwards gets 403 hwid_mismatch until a staff-approved /resetpc.
// On success we return a short-lived RSA-SHA256 signed token the app caches for offline grace. The app
// embeds only the PUBLIC key, so it can check the token but can't make one.
import crypto from 'node:crypto';
import fs from 'node:fs';
import { isActive } from './premium.js';

export const HWID_RE = /^[a-f0-9]{64}$/;
const TOKEN_RE = /^[A-Za-z0-9._~+/=-]{10,200}$/;
export const TOKEN_PREFIX = 'CALIP1';

/** Loads (or, with create=true, makes) the RSA-2048 signing key. */
export function loadSigningKey(file, { create = false } = {}) {
  if (!fs.existsSync(file)) {
    if (!create) throw new Error(`HWID signing key not found at ${file} - run: npm run gen-signing-key`);
    const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
    fs.writeFileSync(file, privateKey.export({ type: 'pkcs8', format: 'pem' }), { mode: 0o600 });
  }
  return crypto.createPrivateKey(fs.readFileSync(file));
}

/** The public key as .NET <RSAKeyValue> XML, for $PremiumTokenPublicKey in the app. */
export function publicKeyXml(privateKey) {
  const jwk = crypto.createPublicKey(privateKey).export({ format: 'jwk' });
  const b64 = (s) => Buffer.from(s, 'base64url').toString('base64');
  return `<RSAKeyValue><Modulus>${b64(jwk.n)}</Modulus><Exponent>${b64(jwk.e)}</Exponent></RSAKeyValue>`;
}

/** Token = CALIP1.<base64 JSON>.<base64 RSA-SHA256 signature of the JSON bytes>. Times are Unix seconds. */
export function signToken(privateKey, claims) {
  const body = Buffer.from(JSON.stringify(claims), 'utf8');
  const sig = crypto.sign('sha256', body, privateKey);
  return `${TOKEN_PREFIX}.${body.toString('base64')}.${sig.toString('base64')}`;
}

export function verifyToken(publicKey, token) {
  const [p, body, sig] = String(token).split('.');
  if (p !== TOKEN_PREFIX || !body || !sig) return null;
  const buf = Buffer.from(body, 'base64');
  if (!crypto.verify('sha256', buf, publicKey, Buffer.from(sig, 'base64'))) return null;
  return JSON.parse(buf.toString('utf8'));
}

/** Fixed-window in-memory limiter: max `limit` hits per key per `windowMs`. */
export function createRateLimiter({ limit, windowMs, now = () => Date.now() }) {
  const hits = new Map();
  return {
    hit(key) {
      const t = now();
      let e = hits.get(key);
      if (!e || t >= e.reset) { e = { n: 0, reset: t + windowMs }; hits.set(key, e); }
      e.n += 1;
      if (hits.size > 10000) for (const [k, v] of hits) if (t >= v.reset) hits.delete(k);
      return e.n <= limit ? 0 : Math.ceil((e.reset - t) / 1000);   // 0 = allowed, else seconds to wait
    },
  };
}

export async function discordUser(fetchImpl, accessToken) {
  let res;
  try {
    res = await fetchImpl('https://discord.com/api/v10/users/@me', {
      headers: { Authorization: `Bearer ${accessToken}` },
      signal: AbortSignal.timeout(8000),
    });
  } catch { return { status: 'down' }; }
  if (res.status === 401 || res.status === 403) return { status: 'invalid' };
  if (!res.ok) return { status: 'down' };
  const u = await res.json().catch(() => null);
  if (!u?.id) return { status: 'down' };
  return { status: 'ok', user: u };
}

/**
 * @returns an async (req, res) Express handler.
 */
export function createVerifyHandler({ db, config, privateKey, fetchImpl = globalThis.fetch, now = () => Date.now() }) {
  const ttlMs = (config.hwidTokenTtlHours ?? 168) * 3600 * 1000;
  const ipLimiter = createRateLimiter({ limit: config.verifyRatePerIp ?? 20, windowMs: 10 * 60 * 1000, now });
  const userLimiter = createRateLimiter({ limit: config.verifyRatePerUser ?? 30, windowMs: 60 * 60 * 1000, now });

  return async function verify(req, res) {
    const wait = ipLimiter.hit(req.ip || 'unknown');
    if (wait) return res.set('Retry-After', String(wait)).status(429).json({ error: 'rate_limited' });

    const { accessToken, hwid } = (req.body && typeof req.body === 'object') ? req.body : {};
    if (typeof accessToken !== 'string' || !TOKEN_RE.test(accessToken) || typeof hwid !== 'string' || !HWID_RE.test(hwid.toLowerCase())) {
      return res.status(400).json({ error: 'bad_request' });
    }
    const h = hwid.toLowerCase();

    const who = await discordUser(fetchImpl, accessToken);
    if (who.status === 'invalid') return res.status(401).json({ error: 'invalid_token' });
    if (who.status !== 'ok') return res.status(502).json({ error: 'discord_unavailable' });
    const id = String(who.user.id);
    const userInfo = { id, username: who.user.username, global_name: who.user.global_name ?? null, avatar: who.user.avatar ?? null };

    const wait2 = userLimiter.hit(id);
    if (wait2) return res.set('Retry-After', String(wait2)).status(429).json({ error: 'rate_limited' });

    const t = now();
    const user = db.getUser(id);
    if (!isActive(user, t)) return res.json({ premium: false, expiresAt: user?.expires_at || 0, user: userInfo });

    if (!user.hwid) {
      if (!db.bindHwid(id, h, t)) {                       // lost a race with another PC binding first
        if (db.getUser(id)?.hwid !== h) return res.status(403).json({ error: 'hwid_mismatch', user: userInfo });
      } else {
        console.log(`[hwid] bound ${id} to a PC`);
      }
    } else if (user.hwid !== h) {
      return res.status(403).json({ error: 'hwid_mismatch', user: userInfo });
    }
    db.touchHwid(id, t);

    const exp = Math.min(t + ttlMs, user.expires_at);
    const token = signToken(privateKey, {
      d: id, h, iat: Math.floor(t / 1000), exp: Math.floor(exp / 1000), pe: Math.floor(user.expires_at / 1000),
    });
    return res.json({ premium: true, expiresAt: user.expires_at, token, tokenExpiresAt: exp, user: userInfo });
  };
}

/**
 * Unlinks the PC. No cooldown any more: a member's /resetpc goes through staff approval
 * (src/reset-requests.js), so there is no monthly limit. record=true stores hwid_reset_at
 * (shown as "Last PC reset" on the account page); an admin's direct /premiumadmin resetpc doesn't.
 * Returns { ok, reason }.
 */
export function resetPc(db, discordId, { now = Date.now(), record = false } = {}) {
  const u = db.getUser(discordId);
  if (!u || !u.hwid) return { ok: false, reason: 'none' };
  db.clearHwid(discordId, record ? now : null, now);
  return { ok: true };
}
