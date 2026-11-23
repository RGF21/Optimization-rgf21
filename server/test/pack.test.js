import { test } from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { openDb } from '../src/db.js';
import { createApp } from '../src/server.js';
import { createVerifyHandler, signToken } from '../src/hwid.js';
import { createPackStore, createPackHandlers, validatePack, openSealed, sealForClient, clientPublicKey, undoItem } from '../src/pack.js';
import { DAY_MS } from '../src/premium.js';

const NOW = Date.UTC(2026, 10, 17, 12, 0, 0);
const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const HW_A = 'a'.repeat(64);
const HW_B = 'b'.repeat(64);

// The real pack shipped in ./premium (so the tests also prove it validates).
import { PREMIUM_DIR as PACK_DIR, PRIVATE_PACKS, PRIVATE_ONLY } from './pack-dirs.js';

async function fakeFetch(_url, opts) {
  const tok = opts.headers.Authorization.replace('Bearer ', '');
  if (tok.startsWith('bad')) return new Response('{"message":"401: Unauthorized"}', { status: 401 });
  return Response.json({ id: tok.split('_')[1], username: 'u' + tok, global_name: null, avatar: null });
}

// The app's side: a fresh in-memory RSA key per request.
function clientKey() {
  const kp = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
  const jwk = kp.publicKey.export({ format: 'jwk' });
  const b64 = (s) => Buffer.from(s, 'base64url').toString('base64');
  return { priv: kp.privateKey, pub: { n: b64(jwk.n), e: b64(jwk.e) } };
}

async function withServer(opts, fn) {
  const db = openDb(':memory:');
  const clock = { t: NOW };
  const config = { hwidTokenTtlHours: 168, packTokenMaxAgeHours: 24, packRatePerIp: opts.ipRate ?? 100, packRatePerUser: opts.userRate ?? 100, verifyRatePerIp: 100, verifyRatePerUser: 100 };
  const store = createPackStore(opts.dir || PACK_DIR);
  const verify = createVerifyHandler({ db, config, privateKey, fetchImpl: fakeFetch, now: () => clock.t });
  const pack = createPackHandlers({ db, config, privateKey, store, fetchImpl: fakeFetch, now: () => clock.t });
  const app = createApp({ stripe: {}, webhookSecret: 'x', handleEvent: async () => ({}), verify, pack });
  const srv = app.listen(0, '127.0.0.1');
  await new Promise((r) => srv.once('listening', r));
  const base = `http://127.0.0.1:${srv.address().port}`;
  const call = async (route, body, auth) => {
    const headers = { 'content-type': 'application/json' };
    if (auth) headers.authorization = auth;
    const r = await fetch(`${base}${route}`, { method: 'POST', headers, body: JSON.stringify(body) });
    return { status: r.status, body: await r.json() };
  };
  try { await fn({ db, clock, call }); } finally { srv.close(); }
}
const premiumUser = (db, id, days = 20) => { db.ensureUser(id, NOW); db.setExpiry(id, NOW + days * DAY_MS, NOW); };
async function tokenFor(call, id, hwid = HW_A) {
  const r = await call('/api/premium/verify', { accessToken: `tok_${id}_abcdefgh`, hwid });
  assert.equal(r.status, 200); assert.equal(r.body.premium, true);
  return r.body.token;
}

test('pack: the shipped premium pack validates', { skip: PRIVATE_ONLY }, () => {
  const tweaks = JSON.parse(fs.readFileSync(path.join(PACK_DIR, 'tweaks.json'), 'utf8'));
  const r = validatePack({ tweaks, engine: fs.readFileSync(path.join(PACK_DIR, 'engine.ps1'), 'utf8'), ui: fs.readFileSync(path.join(PACK_DIR, 'ui.ps1'), 'utf8') });
  assert.deepEqual(r.errors, []);
  assert.ok(r.count >= 100);
});

test('pack: validator catches the usual mistakes', () => {
  const ok = { Id: 'x-1', Cat: 'Input', Name: 'X', Level: 'Safe', Rec: false, Desc: 'd', Reg: [{ P: 'HKCU:\\A', N: 'B', On: 1, Off: 0 }] };
  assert.deepEqual(validatePack({ tweaks: [ok] }).errors, []);
  const errs = validatePack({ tweaks: [
    ok, ok,                                                        // duplicate id
    { ...ok, Id: 'Bad Id' },
    { ...ok, Id: 'free-page', Cat: 'Gaming' },                     // not a Premium page
    { ...ok, Id: 'lvl', Level: 'Extreme' },
    { ...ok, Id: 'two', Svc: [{ N: 'x', D: 'auto' }] },            // two mechanisms
    { ...ok, Id: 'code', Reg: undefined, Detect: { $ps: '1' }, Apply: { $ps: '1' } },   // no Revert
    { ...ok, Id: 'svc', Reg: undefined, Svc: [{ N: 'x', D: 'sometimes' }] },
    { ...ok, Id: 'tag', Rec: { $eval: 'x' } },
    { ...ok, Id: 'uni', Name: 'Caf\u00e9' },
    { ...ok, Id: 'typo', Desk: 'x' },
  ] }).errors.join('\n');
  assert.match(validatePack({ tweaks: [ok], engine: "$s = @'\n$x = 1\n'@\n" }).errors.join(), /here-string/);
  for (const s of ['duplicate Id', 'Id must be', 'Cat must be', 'Level must', 'exactly one', 'Detect, Apply and Revert', 'default start', 'Rec must', 'ASCII', 'unknown field "Desk"']) assert.match(errs, new RegExp(s.replace(/[()]/g, '\\$&')));
});

test('pack: 401 without a token, with a forged/garbled token, or an expired/old one', async () => {
  await withServer({}, async ({ db, clock, call }) => {
    const { pub } = clientKey();
    premiumUser(db, '111');
    assert.equal((await call('/api/premium/pack', { hwid: HW_A, pub })).body.error, 'no_token');
    assert.equal((await call('/api/premium/pack', { hwid: HW_A, pub }, 'Bearer CALIP1.abc.def')).status, 401);
    const { privateKey: other } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
    const forged = signToken(other, { d: '111', h: HW_A, iat: NOW / 1000, exp: NOW / 1000 + 3600, pe: 0 });
    assert.equal((await call('/api/premium/pack', { hwid: HW_A, pub }, `Bearer ${forged}`)).body.error, 'invalid_token');
    const tok = await tokenFor(call, '111');
    clock.t = NOW + 25 * 3600 * 1000;             // token still valid (168 h) but older than the 24 h pack limit
    let r = await call('/api/premium/pack', { hwid: HW_A, pub }, `Bearer ${tok}`);
    assert.equal(r.status, 401); assert.equal(r.body.error, 'token_expired');
    const expired = signToken(privateKey, { d: '111', h: HW_A, iat: clock.t / 1000 - 60, exp: clock.t / 1000 - 1, pe: 0 });
    r = await call('/api/premium/pack', { hwid: HW_A, pub }, `Bearer ${expired}`);
    assert.equal(r.body.error, 'token_expired');
  });
});

test('pack: 400 on a bad hwid or key; 403 when the hwid does not match the token or the database', async () => {
  await withServer({}, async ({ db, call }) => {
    const { pub } = clientKey();
    premiumUser(db, '222');
    const tok = await tokenFor(call, '222');
    assert.equal((await call('/api/premium/pack', { hwid: 'zz', pub }, `Bearer ${tok}`)).status, 400);
    assert.equal((await call('/api/premium/pack', { hwid: HW_A, pub: { n: 'AQAB', e: 'AQAB' } }, `Bearer ${tok}`)).body.error, 'bad_key');
    let r = await call('/api/premium/pack', { hwid: HW_B, pub }, `Bearer ${tok}`);
    assert.equal(r.status, 403); assert.equal(r.body.error, 'hwid_mismatch');
    // /resetpc then another PC bound: the old token (right hwid in it) is refused by the database check.
    db.clearHwid('222', NOW, NOW); assert.ok(db.bindHwid('222', HW_B, NOW + 1000));
    r = await call('/api/premium/pack', { hwid: HW_A, pub }, `Bearer ${tok}`);
    assert.equal(r.status, 403); assert.equal(r.body.error, 'hwid_mismatch');
    assert.ok(db.raw.prepare("SELECT COUNT(*) n FROM pack_fetches WHERE discord_id = '222' AND result = 'hwid_mismatch'").get().n >= 2);
  });
});

test('pack: 403 not_premium once Premium has ended (or was refunded) even with a valid token', async () => {
  await withServer({}, async ({ db, call }) => {
    const { pub } = clientKey();
    premiumUser(db, '333');
    const tok = await tokenFor(call, '333');
    db.setExpiry('333', NOW - 1, NOW);
    const r = await call('/api/premium/pack', { hwid: HW_A, pub }, `Bearer ${tok}`);
    assert.equal(r.status, 403); assert.equal(r.body.error, 'not_premium');
  });
});

test('pack: rate limited per user (429 with Retry-After)', async () => {
  await withServer({ userRate: 2 }, async ({ db, call }) => {
    const { pub } = clientKey();
    premiumUser(db, '444');
    const tok = await tokenFor(call, '444');
    assert.equal((await call('/api/premium/pack', { hwid: HW_A, pub }, `Bearer ${tok}`)).status, 200);
    assert.equal((await call('/api/premium/pack', { hwid: HW_A, pub }, `Bearer ${tok}`)).status, 200);
    const r = await call('/api/premium/pack', { hwid: HW_A, pub }, `Bearer ${tok}`);
    assert.equal(r.status, 429); assert.equal(r.body.error, 'rate_limited');
  });
  await withServer({ ipRate: 1 }, async ({ call }) => {
    const { pub } = clientKey();
    await call('/api/premium/pack', { hwid: HW_A, pub });
    assert.equal((await call('/api/premium/pack', { hwid: HW_A, pub })).status, 429);
  });
});

test('pack: success -> sealed for the request key, decrypts to the watermarked pack; logged', async () => {
  await withServer({}, async ({ db, call }) => {
    const { priv, pub } = clientKey();
    premiumUser(db, '555');
    const tok = await tokenFor(call, '555');
    const r = await call('/api/premium/pack', { hwid: HW_A, pub, app: '4.1' }, `Bearer ${tok}`);
    assert.equal(r.status, 200);
    assert.ok(r.body.ek && r.body.ct && r.body.mac && r.body.iv && r.body.nonce);
    assert.ok(!JSON.stringify(r.body).includes('Get-NvTasks'));                 // nothing readable on the wire
    const plain = JSON.parse(openSealed(priv, HW_A, r.body));
    assert.equal(plain.v, 1); assert.equal(plain.d, '555'); assert.equal(plain.h, HW_A);
    assert.ok(plain.exp * 1000 <= NOW + 48 * 3600 * 1000 && plain.exp * 1000 > NOW);
    assert.match(plain.engine, /^# RGF21 Premium pack \w+ - licensed to Discord 555 - fetch [0-9a-f]{16}/);
    assert.match(plain.ui, /licensed to Discord 555/);
    assert.match(plain.engine, /function Invoke-PremiumAction/);
    const tweaks = JSON.parse(plain.tweaks).tweaks;
    if (PRIVATE_PACKS) assert.ok(tweaks.length >= 100 && tweaks.some((t) => t.Id === 'mouse-accel'));
    else assert.ok(tweaks.length >= 1);
    // wrong hwid in the MAC or a tampered byte -> refused
    assert.throws(() => openSealed(priv, HW_B, r.body), /bad mac/);
    const bad = { ...r.body, ct: Buffer.from(Buffer.from(r.body.ct, 'base64').map((b, i) => (i === 5 ? b ^ 1 : b))).toString('base64') };
    assert.throws(() => openSealed(priv, HW_A, bad), /bad mac/);
    // another key can't open it
    assert.throws(() => openSealed(clientKey().priv, HW_A, r.body));
    const row = db.findPackFetch(plain.fetchId);
    assert.equal(row.discord_id, '555'); assert.equal(row.result, 'ok'); assert.equal(row.app_version, '4.1');
  });
});

test('undo: needs a real Discord sign-in and past Premium; returns revert-only data', async () => {
  await withServer({}, async ({ db, call }) => {
    const { priv, pub } = clientKey();
    assert.equal((await call('/api/premium/undo', { accessToken: 'bad_token_xx', hwid: HW_A, pub })).status, 401);
    assert.equal((await call('/api/premium/undo', { accessToken: 'tok_666_abcdefgh', hwid: HW_A, pub })).body.error, 'never_premium');
    db.ensureUser('666', NOW); db.setExpiry('666', NOW - DAY_MS, NOW);    // had Premium, ended yesterday
    const r = await call('/api/premium/undo', { accessToken: 'tok_666_abcdefgh', hwid: HW_A, pub });
    assert.equal(r.status, 200);
    const u = JSON.parse(openSealed(priv, HW_A, r.body));
    assert.ok(u.items.length >= (PRIVATE_PACKS ? 100 : 1));
    for (const it of u.items) {
      assert.equal(it.Apply, undefined); assert.equal(it.Rec, undefined);
      if (Array.isArray(it.Reg)) for (const e of it.Reg) assert.equal(e.On, undefined);
      if (it.Power) assert.equal(it.Power.On, undefined);
    }
    if (PRIVATE_PACKS) assert.match(u.helpers, /function Get-NvTasks/);
    else assert.match(u.helpers, /function (Test|Set)-ExampleState/);
    assert.doesNotMatch(u.helpers, /function Invoke-PremiumAction/);
  });
});

test('pack: crypto works with a 4096-bit app key and rejects small ones', () => {
  const kp = crypto.generateKeyPairSync('rsa', { modulusLength: 4096 });
  const jwk = kp.publicKey.export({ format: 'jwk' });
  const pub = { n: Buffer.from(jwk.n, 'base64url').toString('base64'), e: Buffer.from(jwk.e, 'base64url').toString('base64') };
  const key = clientPublicKey(pub);
  assert.equal(openSealed(kp.privateKey, HW_A, sealForClient(key, HW_A, 'hello')), 'hello');
  const small = crypto.generateKeyPairSync('rsa', { modulusLength: 1024 }).publicKey.export({ format: 'jwk' });
  assert.equal(clientPublicKey({ n: Buffer.from(small.n, 'base64url').toString('base64'), e: 'AQAB' }), null);
});

test('pack: a broken pack is never served (503), and edits are picked up without a restart', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pack-'));
  const t1 = [{ Id: 'one', Cat: 'Input', Name: 'One', Level: 'Safe', Rec: false, Desc: 'd', Reg: [{ P: 'HKCU:\\A', N: 'B', On: 1, Off: 0 }] }];
  fs.writeFileSync(path.join(dir, 'tweaks.json'), JSON.stringify(t1));
  fs.writeFileSync(path.join(dir, 'engine.ps1'), 'function Invoke-PremiumAction([string]$Id) { $false }\n');
  fs.writeFileSync(path.join(dir, 'ui.ps1'), '');
  await withServer({ dir }, async ({ db, call }) => {
    premiumUser(db, '777');
    const tok = await tokenFor(call, '777');
    const k = clientKey();
    let r = await call('/api/premium/pack', { hwid: HW_A, pub: k.pub }, `Bearer ${tok}`);
    assert.deepEqual(JSON.parse(JSON.parse(openSealed(k.priv, HW_A, r.body)).tweaks).tweaks.map((t) => t.Id), ['one']);
    fs.writeFileSync(path.join(dir, 'tweaks.json'), JSON.stringify([...t1, { ...t1[0], Id: 'two' }]));
    const later = new Date(Date.now() + 5000); fs.utimesSync(path.join(dir, 'tweaks.json'), later, later);
    r = await call('/api/premium/pack', { hwid: HW_A, pub: k.pub }, `Bearer ${tok}`);
    assert.deepEqual(JSON.parse(JSON.parse(openSealed(k.priv, HW_A, r.body)).tweaks).tweaks.map((t) => t.Id), ['one', 'two']);
    fs.writeFileSync(path.join(dir, 'tweaks.json'), JSON.stringify([...t1, t1[0]]));           // duplicate id
    const later2 = new Date(Date.now() + 10000); fs.utimesSync(path.join(dir, 'tweaks.json'), later2, later2);
    r = await call('/api/premium/pack', { hwid: HW_A, pub: k.pub }, `Bearer ${tok}`);
    assert.equal(r.status, 503); assert.equal(r.body.error, 'pack_unavailable');
  });
});

test('undoItem keeps Off data only', () => {
  const u = undoItem({ Id: 'p', Cat: 'Power', Name: 'P', Level: 'Safe', Rec: true, Desc: 'secret desc', Info: 'x', Power: { Sub: 's', Set: 't', On: 0, Off: 1, Label: 'l' } });
  assert.deepEqual(u, { Id: 'p', Cat: 'Power', Name: 'P', Power: { Sub: 's', Set: 't', Off: 1 } });
});

test('validatePack: Page names a newer app page (4.4.2 Interrupts) while Cat stays for older apps', () => {
  const base = { Id: 'x-irq', Cat: 'Network', Name: 'X', Level: 'Moderate', Rec: false, Desc: 'd', Reg: [{ P: 'HKLM:\\SOFTWARE\\X', N: 'v', On: 1, Off: null }] };
  assert.deepEqual(validatePack({ tweaks: [{ ...base, Page: 'Interrupts' }], engine: 'function Invoke-PremiumAction {}' }).errors, []);
  assert.match(validatePack({ tweaks: [{ ...base, Page: 'Nope' }], engine: 'function Invoke-PremiumAction {}' }).errors.join(';'), /Page must be one of Interrupts/);
  assert.ok(!('Page' in undoItem({ ...base, Page: 'Interrupts' })));
});

test('pack: a retired tweak must be hidden from older apps, never recommended, and say why', () => {
  const ok = { Id: 'old-1', Cat: 'Network', Name: 'Old (retired)', Level: 'Safe', Rec: false, Desc: 'd', Section: 'Retired', Cpu: 'Retired', Missing: 'why', Reg: [{ P: 'HKLM:\\A', N: 'B', On: 1, Off: null }] };
  assert.deepEqual(validatePack({ tweaks: [ok] }).errors, []);
  for (const bad of [{ ...ok, Rec: true }, { ...ok, Cpu: undefined }, { ...ok, Missing: undefined }]) {
    assert.match(validatePack({ tweaks: [bad] }).errors.join(), /retired tweak needs/);
  }
  const u = undoItem(ok);   // still in the undo list, so "Undo Premium changes" turns it off
  assert.deepEqual(u.Reg, [{ P: 'HKLM:\\A', N: 'B', T: 'DWord', Off: null }]);
});
