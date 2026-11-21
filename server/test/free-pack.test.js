import { test } from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { openDb } from '../src/db.js';
import { createApp } from '../src/server.js';
import { createPackStore, openSealed } from '../src/pack.js';
import { createFreePackStore, createFreePackHandler, validateFreePack, readFreePack, freeTweakRows } from '../src/free-pack.js';
import { createStaffPackWatcher, freePackSnapshot, FREE_PACK_LABELS, KV_STAFF_FREE_PACK, KV_STAFF_PACK } from '../src/staff-updates.js';

const NOW = Date.UTC(2026, 10, 18, 12, 0, 0);
const { privateKey } = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
const publicKey = crypto.createPublicKey(privateKey);
const HW_A = 'a'.repeat(64);
import { FREE_DIR, PREMIUM_DIR, PRIVATE_PACKS, PRIVATE_ONLY } from './pack-dirs.js';

let discordCalls = 0;
async function fakeFetch(_url, opts) {
  discordCalls++;
  const tok = opts.headers.Authorization.replace('Bearer ', '');
  if (tok.startsWith('bad')) return new Response('{"message":"401: Unauthorized"}', { status: 401 });
  if (tok.startsWith('down')) return new Response('oops', { status: 500 });
  return Response.json({ id: tok.split('_')[1], username: 'u', global_name: null, avatar: null });
}
function clientKey() {
  const kp = crypto.generateKeyPairSync('rsa', { modulusLength: 2048 });
  const jwk = kp.publicKey.export({ format: 'jwk' });
  const b64 = (s) => Buffer.from(s, 'base64url').toString('base64');
  return { priv: kp.privateKey, pub: { n: b64(jwk.n), e: b64(jwk.e) } };
}
async function withServer(opts, fn) {
  const db = openDb(':memory:');
  const clock = { t: NOW };
  const config = { freePackRatePerIp: opts.ipRate ?? 100, freePackRatePerUser: opts.userRate ?? 100 };
  const store = createFreePackStore(opts.dir || FREE_DIR, { premiumStore: createPackStore(PREMIUM_DIR) });
  const freePack = createFreePackHandler({ db, config, privateKey, store, fetchImpl: fakeFetch, now: () => clock.t });
  const app = createApp({ stripe: {}, webhookSecret: 'x', handleEvent: async () => ({}), freePack });
  const srv = app.listen(0, '127.0.0.1');
  await new Promise((r) => srv.once('listening', r));
  const base = `http://127.0.0.1:${srv.address().port}`;
  const call = async (body) => {
    const r = await fetch(`${base}/api/free/pack`, { method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });
    return { status: r.status, body: await r.json(), headers: r.headers };
  };
  try { await fn({ db, clock, call }); } finally { srv.close(); }
}

test('free pack: the shipped free pack validates (44+ tweaks) and does not clash with the Premium pack', { skip: PRIVATE_ONLY }, () => {
  const prem = createPackStore(PREMIUM_DIR).load();
  const r = validateFreePack(readFreePack(FREE_DIR), { premiumEngine: prem.engine, premiumUi: prem.ui, premiumTweaks: prem.tweaks });
  assert.deepEqual(r.errors, []);
  assert.ok(r.count >= 44, `free pack has ${r.count} tweaks`);   // 44 when it was split out of the app; grows with new free tweaks
  assert.ok(r.warnings.every((w) => /also in the Premium pack|when it was split out of the app/.test(w)));
});

test('free pack: validator blocks missing functions, core overrides, non-ASCII, clashes', () => {
  const src = readFreePack(FREE_DIR);
  const e1 = validateFreePack({ ...src, engine: src.engine.replace(/^function Get-InstallItems/m, 'function Get-InstallItemz') }).errors;
  assert.ok(e1.some((e) => /Get-InstallItems is missing/.test(e)));
  const e2 = validateFreePack({ ...src, uiNet: `${src.uiNet}\nfunction Invoke-PremiumUndo { }\n` }).errors;
  assert.ok(e2.some((e) => /must not define Invoke-PremiumUndo/.test(e)));
  const e3 = validateFreePack({ ...src, uiBench: `${src.uiBench}\n# caf\u00e9\n` }).errors;
  assert.ok(e3.some((e) => /non-ASCII/.test(e)));
  const v4 = validateFreePack(src, { premiumEngine: 'function New-NetTestContent { }\n' });
  assert.deepEqual(v4.errors, []);
  assert.ok(v4.warnings.some((e) => /New-NetTestContent is also in the Premium pack/.test(e)));
  const id = freeTweakRows(src.engine)[0].Id;
  const e5 = validateFreePack(src, { premiumTweaks: [{ Id: id }] }).errors;
  assert.ok(e5.some((e) => /in both the free and the Premium pack/.test(e)));
  const e6 = validateFreePack({ ...src, engine: `<# : RGF21\n${src.engine}` }).errors;
  assert.ok(e6.some((e) => /launcher/.test(e)));
});

test('free pack: 401 without/with a bad Discord token, 400 bad hwid/key, 502 when Discord is down', async () => {
  await withServer({}, async ({ call }) => {
    const { pub } = clientKey();
    assert.equal((await call({ hwid: HW_A, pub })).status, 401);
    const bad = await call({ accessToken: 'bad_1_abcdefgh', hwid: HW_A, pub });
    assert.equal(bad.status, 401); assert.equal(bad.body.error, 'invalid_token');
    assert.equal((await call({ accessToken: 'tok_1_abcdefgh', hwid: 'zz', pub })).status, 400);
    assert.equal((await call({ accessToken: 'tok_1_abcdefgh', hwid: HW_A, pub: { n: 'AQAB', e: 'AQAB' } })).body.error, 'bad_key');
    assert.equal((await call({ accessToken: 'down_1_abcdefgh', hwid: HW_A, pub })).status, 502);
  });
});

test('free pack: success -> sealed for this request, signed, watermarked, bound to user+PC; logged; no Premium needed', async () => {
  await withServer({}, async ({ call, db }) => {
    const { priv, pub } = clientKey();
    const r = await call({ accessToken: 'tok_777_abcdefgh', hwid: HW_A.toUpperCase(), pub, app: '4.3.9' });
    assert.equal(r.status, 200);
    assert.equal(r.headers.get('cache-control'), 'no-store');
    assert.ok(!JSON.stringify(r.body).includes('Get-FreeTweaks'));       // encrypted on the wire
    const outer = JSON.parse(openSealed(priv, HW_A, r.body));
    assert.ok(crypto.verify('sha256', Buffer.from(outer.p, 'utf8'), publicKey, Buffer.from(outer.s, 'base64')));
    const tampered = outer.p.replace('Get-FreeTweaks', 'Get-FreeTweakz');
    assert.ok(!crypto.verify('sha256', Buffer.from(tampered, 'utf8'), publicKey, Buffer.from(outer.s, 'base64')));
    const m = JSON.parse(outer.p);
    assert.equal(m.v, 1); assert.equal(m.kind, 'free'); assert.equal(m.d, '777'); assert.equal(m.h, HW_A);
    assert.match(m.engine, /^# RGF21 free pack \w+ - for Discord 777 - fetch [0-9a-f]{16}/);
    assert.match(m.engine, /function Get-FreeTweaks/);
    assert.match(m.uiBench, /function New-BenchmarkContent/);
    assert.match(m.uiNet, /function New-NetTestContent/);
    const row = db.findPackFetch(m.fetchId);
    assert.equal(row.result, 'free_ok'); assert.equal(row.discord_id, '777'); assert.equal(row.app_version, '4.3.9');
    // the wrong PC can't open it
    assert.throws(() => openSealed(priv, 'b'.repeat(64), r.body));
  });
});

test('free pack: Discord check cached by token hash; rate limited per user and per IP', async () => {
  await withServer({ userRate: 2 }, async ({ call }) => {
    const { pub } = clientKey();
    discordCalls = 0;
    assert.equal((await call({ accessToken: 'tok_5_abcdefgh', hwid: HW_A, pub })).status, 200);
    assert.equal((await call({ accessToken: 'tok_5_abcdefgh', hwid: HW_A, pub })).status, 200);
    assert.equal(discordCalls, 1);
    const r = await call({ accessToken: 'tok_5_abcdefgh', hwid: HW_A, pub });
    assert.equal(r.status, 429); assert.ok(Number(r.headers.get('retry-after')) > 0);
  });
  await withServer({ ipRate: 1 }, async ({ call }) => {
    const { pub } = clientKey();
    assert.equal((await call({ accessToken: 'tok_6_abcdefgh', hwid: HW_A, pub })).status, 200);
    assert.equal((await call({ accessToken: 'tok_7_abcdefgh', hwid: HW_A, pub })).status, 429);
  });
});

test('free pack: a broken pack is never served (503) and fixes are picked up without a restart', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'freepack-'));
  for (const f of ['engine.ps1', 'ui-bench.ps1', 'ui-net.ps1']) fs.copyFileSync(path.join(FREE_DIR, f), path.join(dir, f));
  const good = fs.readFileSync(path.join(dir, 'ui-net.ps1'), 'utf8');
  await withServer({ dir }, async ({ call }) => {
    const { pub } = clientKey();
    assert.equal((await call({ accessToken: 'tok_8_abcdefgh', hwid: HW_A, pub })).status, 200);
    fs.writeFileSync(path.join(dir, 'ui-net.ps1'), '# nothing here\n');
    const t = new Date(Date.now() + 5000); fs.utimesSync(path.join(dir, 'ui-net.ps1'), t, t);
    assert.equal((await call({ accessToken: 'tok_8_abcdefgh', hwid: HW_A, pub })).status, 503);
    fs.writeFileSync(path.join(dir, 'ui-net.ps1'), good);
    const t2 = new Date(Date.now() + 10000); fs.utimesSync(path.join(dir, 'ui-net.ps1'), t2, t2);
    assert.equal((await call({ accessToken: 'tok_8_abcdefgh', hwid: HW_A, pub })).status, 200);
  });
  fs.rmSync(dir, { recursive: true, force: true });
});

test('staff-updates: free pack watcher uses its own snapshot key and title', async () => {
  const db = openDb(':memory:');
  const src = readFreePack(FREE_DIR);
  let cur = { ...src, tweaks: freeTweakRows(src.engine), version: 'v1' };
  const posts = [];
  const w = createStaffPackWatcher({ load: () => cur, db, post: async (e) => { posts.push(e); },
    kvKey: KV_STAFF_FREE_PACK, snapshot: freePackSnapshot, labels: FREE_PACK_LABELS, name: 'free pack', log: {} });
  assert.deepEqual(await w.tick(), { seeded: true });
  assert.ok(db.getKv(KV_STAFF_FREE_PACK)); assert.equal(db.getKv(KV_STAFF_PACK), null);
  cur = { ...cur, tweaks: cur.tweaks.map((t, i) => (i === 0 ? { ...t, Name: 'Renamed' } : t)), uiNet: `${cur.uiNet}\nfunction New-NetExtra { }\n`, version: 'v2' };
  assert.equal((await w.tick()).skipped, 'settling');
  const r = await w.tick();
  assert.ok(r.posted);
  assert.equal(posts[0].title, 'Free pack changed');
  const text = JSON.stringify(posts[0]);
  assert.match(text, /Renamed/); assert.match(text, /New-NetExtra/); assert.match(text, /ui-\*\.ps1/); if (PRIVATE_PACKS) assert.match(text, new RegExp(`${cur.tweaks.length} free tweaks`));
});
