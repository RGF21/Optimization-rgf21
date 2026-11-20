import { test } from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { openDb } from '../src/db.js';
import { createApp } from '../src/server.js';
import { createVerifyHandler, verifyToken, publicKeyXml, loadSigningKey, resetPc, createRateLimiter, signToken } from '../src/hwid.js';
import { commandDefinitions } from '../src/commands.js';
import { DAY_MS } from '../src/premium.js';

const NOW = Date.UTC(2026, 10, 17, 12, 0, 0);
const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const publicKey = crypto.createPublicKey(privateKey);
const HW_A = 'a'.repeat(64);
const HW_B = 'b'.repeat(64);

// Fake Discord: token "tok_<id>" belongs to user <id>; "bad_token_xx" is revoked; "down_token_x" = Discord is down.
async function fakeFetch(_url, opts) {
  const tok = opts.headers.Authorization.replace('Bearer ', '');
  if (tok.startsWith('bad')) return new Response('{"message":"401: Unauthorized"}', { status: 401 });
  if (tok.startsWith('down')) throw new Error('ECONNRESET');
  return Response.json({ id: tok.split('_')[1], username: 'u' + tok, global_name: null, avatar: null });
}

async function withServer(opts, fn) {
  const db = opts.db || openDb(':memory:');
  const clock = { t: NOW };
  const verify = createVerifyHandler({ db, config: { hwidTokenTtlHours: 168, verifyRatePerIp: opts.rate ?? 100, verifyRatePerUser: 100 }, privateKey, fetchImpl: fakeFetch, now: () => clock.t });
  const app = createApp({ stripe: {}, webhookSecret: 'x', handleEvent: async () => ({}), verify });
  const srv = app.listen(0, '127.0.0.1');
  await new Promise((r) => srv.once('listening', r));
  const base = `http://127.0.0.1:${srv.address().port}`;
  const post = async (body, raw) => {
    const r = await fetch(`${base}/api/premium/verify`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: raw ?? JSON.stringify(body) });
    return { status: r.status, body: await r.json() };
  };
  try { await fn({ db, clock, post }); } finally { srv.close(); }
}

const premiumUser = (db, id, days = 20) => { db.ensureUser(id, NOW); db.setExpiry(id, NOW + days * DAY_MS, NOW); };

test('verify: 400 on a bad body, 401 on a bad Discord token, 502 when Discord is down', async () => {
  await withServer({}, async ({ post }) => {
    assert.equal((await post({})).status, 400);
    assert.equal((await post({ accessToken: 'tok_111_abcdefgh', hwid: 'nothex' })).status, 400);
    assert.equal((await post({ accessToken: 'a', hwid: HW_A })).status, 400);
    assert.equal((await post(null, '{not json')).status, 400);
    const r = await post({ accessToken: 'bad_token_xx', hwid: HW_A });
    assert.equal(r.status, 401); assert.equal(r.body.error, 'invalid_token');
    assert.equal((await post({ accessToken: 'down_token_x', hwid: HW_A })).status, 502);
  });
});

test('verify: no Premium -> premium:false and nothing gets bound', async () => {
  await withServer({}, async ({ db, post }) => {
    const r = await post({ accessToken: 'tok_222_abcdefgh', hwid: HW_A });
    assert.equal(r.status, 200); assert.equal(r.body.premium, false); assert.equal(r.body.token, undefined);
    db.ensureUser('333', NOW); db.setExpiry('333', NOW - 1000, NOW);        // expired
    assert.equal((await post({ accessToken: 'tok_333_abcdefgh', hwid: HW_A })).body.premium, false);
    assert.equal(db.getUser('333').hwid, null);
  });
});

test('verify: first PC binds, same PC passes, other PC gets 403 hwid_mismatch', async () => {
  await withServer({}, async ({ db, post }) => {
    premiumUser(db, '111');
    const r1 = await post({ accessToken: 'tok_111_abcdefgh', hwid: HW_A.toUpperCase() });
    assert.equal(r1.status, 200); assert.equal(r1.body.premium, true);
    assert.equal(db.getUser('111').hwid, HW_A);
    const claims = verifyToken(publicKey, r1.body.token);
    assert.equal(claims.d, '111'); assert.equal(claims.h, HW_A);
    assert.equal(claims.exp, Math.floor((NOW + 7 * DAY_MS) / 1000));      // 7-day token
    assert.equal(claims.pe, Math.floor((NOW + 20 * DAY_MS) / 1000));
    assert.equal((await post({ accessToken: 'tok_111_abcdefgh', hwid: HW_A })).status, 200);
    const r3 = await post({ accessToken: 'tok_111_abcdefgh', hwid: HW_B });
    assert.equal(r3.status, 403); assert.equal(r3.body.error, 'hwid_mismatch'); assert.equal(r3.body.token, undefined);
    assert.equal(db.getUser('111').hwid, HW_A);
  });
});

test('verify: token never outlives Premium; a tampered token fails', async () => {
  await withServer({}, async ({ db, post }) => {
    premiumUser(db, '111', 2);
    const r = await post({ accessToken: 'tok_111_abcdefgh', hwid: HW_A });
    const claims = verifyToken(publicKey, r.body.token);
    assert.equal(claims.exp, Math.floor((NOW + 2 * DAY_MS) / 1000));
    const [p, b, s] = r.body.token.split('.');
    const forged = Buffer.from(JSON.stringify({ ...claims, h: HW_B }), 'utf8').toString('base64');
    assert.equal(verifyToken(publicKey, `${p}.${forged}.${s}`), null);
    assert.ok(b);
  });
});

test('/resetpc: unbinds, then a new PC can bind; 30-day cooldown; admin reset ignores cooldown', async () => {
  await withServer({}, async ({ db, clock, post }) => {
    premiumUser(db, '111', 60);
    await post({ accessToken: 'tok_111_abcdefgh', hwid: HW_A });
    assert.deepEqual(resetPc(db, '111', { now: NOW }), { ok: true });
    assert.equal(db.getUser('111').hwid, null);
    assert.equal((await post({ accessToken: 'tok_111_abcdefgh', hwid: HW_B })).status, 200);
    assert.equal(db.getUser('111').hwid, HW_B);
    const again = resetPc(db, '111', { now: NOW + 3 * DAY_MS });
    assert.equal(again.ok, false); assert.equal(again.reason, 'cooldown'); assert.equal(again.nextAt, NOW + 30 * DAY_MS);
    assert.equal(resetPc(db, '111', { now: NOW + 7 * DAY_MS }).reason, 'cooldown');   // old 7-day limit no longer enough
    assert.equal(resetPc(db, '111', { now: NOW + 3 * DAY_MS, admin: true }).ok, true);
    assert.equal(db.getUser('111').hwid_reset_at, NOW);                     // admin reset doesn't count
    await post({ accessToken: 'tok_111_abcdefgh', hwid: HW_A });
    clock.t = NOW + 30 * DAY_MS;
    assert.equal(resetPc(db, '111', { now: NOW + 30 * DAY_MS }).ok, true);
    assert.equal(resetPc(db, '999', { now: NOW }).reason, 'none');
  });
});

test('verify: rate limited per IP (429)', async () => {
  await withServer({ rate: 3 }, async ({ post }) => {
    for (let k = 0; k < 3; k++) assert.equal((await post({})).status, 400);
    const r = await post({});
    assert.equal(r.status, 429); assert.equal(r.body.error, 'rate_limited');
  });
});

test('rate limiter window resets', () => {
  const c = { t: 0 };
  const l = createRateLimiter({ limit: 2, windowMs: 1000, now: () => c.t });
  assert.equal(l.hit('x'), 0); assert.equal(l.hit('x'), 0); assert.ok(l.hit('x') > 0);
  c.t = 1000; assert.equal(l.hit('x'), 0);
});

test('db migration adds hwid columns to an existing database', () => {
  const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'cali-')), 'old.db');
  const old = openDb(file); old.raw.exec('CREATE TABLE IF NOT EXISTS t(x)'); old.ensureUser('1', NOW); old.close();
  const db = openDb(file);                                                 // re-open runs the migration again: no error
  assert.ok(['hwid', 'hwid_bound_at', 'hwid_reset_at', 'hwid_seen_at'].every((c) => c in db.getUser('1')));
  assert.equal(db.bindHwid('1', HW_A, NOW), true);
  assert.equal(db.bindHwid('1', HW_B, NOW), false);                        // never overwrites a bound PC
  db.close();
});

test('signing key file + public key XML for the app', () => {
  const file = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'cali-')), 'k.pem');
  assert.throws(() => loadSigningKey(file));
  const k = loadSigningKey(file, { create: true });
  assert.equal(fs.statSync(file).mode & 0o777, 0o600);
  const xml = publicKeyXml(k);
  assert.match(xml, /^<RSAKeyValue><Modulus>[A-Za-z0-9+/=]{340,}<\/Modulus><Exponent>AQAB<\/Exponent><\/RSAKeyValue>$/);
  const tok = signToken(k, { d: '1' });
  assert.deepEqual(verifyToken(crypto.createPublicKey(k), tok), { d: '1' });
});

test('slash commands include /resetpc and /premiumadmin resetpc', () => {
  const defs = commandDefinitions({ paymentMode: 'subscription', enablePortal: true });
  assert.ok(defs.find((d) => d.name === 'resetpc'));
  const admin = defs.find((d) => d.name === 'premiumadmin');
  assert.ok(admin.options.find((o) => o.name === 'resetpc'));
});
