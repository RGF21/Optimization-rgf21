import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { openDb } from '../src/db.js';
import {
  staffReleaseEmbed, postStaffRelease, packSnapshot, diffPackSnapshots, staffPackEmbed, createStaffPackWatcher,
  functionHashes, announceDeploy, deploySnapshot, resolveStaffChannel, postStaffEmbed, chunk,
  KV_STAFF_PACK, KV_STAFF_CHANNEL, STAFF_UPDATES_CHANNEL,
} from '../src/staff-updates.js';

const mem = () => openDb(':memory:');
const nv = { Id: 'nv-lat', Cat: 'NVIDIA', Name: 'Low latency', Nv: { K: 1 } };
const fn = { Id: 'fn-vsync', Cat: 'Fortnite', Name: 'V-Sync off', Ini: { K: 'bUseVSync' } };
const engineA = 'function Get-A {\n 1\n}\nfunction Set-B {\n 2\n}\n';
const engineB = 'function Get-A {\n 1\n}\nfunction Set-B {\n 3\n}\nfunction New-C {\n}\n';

test('staff release embed carries full notes, version, hashes, launcher and time', () => {
  const e = staffReleaseEmbed({ version: '4.3.8', notes: 'Line one\nLine two with every detail', sha256: '84107a18865cba30abcdef', launcherVersion: '1.1.2', launcherSha256: 'dd87314ac54c885b99', published: '2026-11-18T08:34:15.688Z', size: 782184 });
  assert.equal(e.title, 'App release 4.3.8');
  assert.match(e.description, /Line one\nLine two with every detail/);
  const f = Object.fromEntries(e.fields.map((x) => [x.name, x.value]));
  assert.match(f['App sha256'], /84107a18865cba30/);
  assert.match(f.Launcher, /1\.1\.2/);
  assert.match(f['Launcher sha256'], /dd87314ac54c885b/);
  assert.match(f.Published, /18 Nov 2026, 09:34/);   // Europe/Luxembourg (UTC+1)
  assert.match(f['Public #updates'], /Queued for the 20:00/);
});

test('one staff post per release version, even if publish runs twice', async () => {
  const db = mem(); const posts = [];
  const rel = { version: '4.3.8', sha256: 'aa', notes: 'x' };
  const a = await postStaffRelease({ db, release: rel, post: async (e) => { posts.push(e); return { ok: 1 }; } });
  const b = await postStaffRelease({ db, release: rel, post: async (e) => { posts.push(e); } });
  assert.equal(a.posted, true); assert.equal(b.skipped, 'already-posted'); assert.equal(posts.length, 1);
});

test('pack diff names the exact tweaks and functions that changed', () => {
  const prev = packSnapshot({ tweaks: [nv, fn], engine: engineA, ui: '', version: 'v1' });
  const next = packSnapshot({ tweaks: [{ ...nv, Nv: { K: 2 } }, { Id: 'gp-x', Cat: 'Fortnite', Name: 'New one' }], engine: engineB, ui: '', version: 'v2' });
  const d = diffPackSnapshots(prev, next);
  assert.deepEqual(d.tweaks, { added: ['gp-x'], removed: ['fn-vsync'], changed: ['nv-lat'] });
  assert.deepEqual(d.engine.added, ['New-C']); assert.deepEqual(d.engine.changed, ['Set-B']);
  const e = staffPackEmbed(d, prev, next, Date.UTC(2026, 10, 18, 9));
  const text = JSON.stringify(e);
  for (const s of ['New one', 'gp-x', 'V-Sync off', 'fn-vsync', 'Low latency', 'New-C', 'Set-B', 'v1', 'v2']) assert.ok(text.includes(s), s);
  assert.ok(e.fields.every((f) => f.value.length <= 1024));
});

test('function hashes ignore CRLF and script: prefixes', () => {
  assert.deepEqual(functionHashes(engineA.replace(/\n/g, '\r\n')), functionHashes(engineA));
  assert.ok('Get-A' in functionHashes('function script:Get-A { }'));
});

test('staff pack watcher: seeds silently, waits one poll to settle, posts once, survives restart', async () => {
  const db = mem(); const posts = [];
  let pack = { tweaks: [nv], engine: engineA, ui: '', version: 'v1' };
  const mk = () => createStaffPackWatcher({ load: () => pack, db, post: async (e) => { posts.push(e); }, log: {} });
  let w = mk();
  assert.equal((await w.tick()).seeded, true);
  assert.equal((await w.tick()).skipped, 'unchanged');
  pack = { tweaks: [nv, fn], engine: engineB, ui: '', version: 'v2' };
  assert.equal((await w.tick()).skipped, 'settling');
  assert.equal((await w.tick()).posted, true);
  assert.equal((await w.tick()).skipped, 'unchanged');
  w = mk();   // restart
  assert.equal((await w.tick()).skipped, 'unchanged');
  assert.equal(posts.length, 1);
  assert.equal(JSON.parse(db.getKv(KV_STAFF_PACK)).version, 'v2');
});

test('deploy announcement lists changed server files once', async () => {
  const root = fs.mkdtempSync(path.join(os.tmpdir(), 'staffdep-'));
  fs.mkdirSync(path.join(root, 'src')); fs.writeFileSync(path.join(root, 'src/a.js'), '1');
  const db = mem(); const posts = [];
  const post = async (e) => { posts.push(e); };
  assert.equal((await announceDeploy({ db, root, post })).seeded, true);
  assert.equal((await announceDeploy({ db, root, post })).skipped, 'unchanged');
  fs.writeFileSync(path.join(root, 'src/a.js'), '2'); fs.writeFileSync(path.join(root, 'src/b.js'), 'x');
  const r = await announceDeploy({ db, root, post });
  assert.deepEqual(r.diff, { added: ['src/b.js'], removed: [], changed: ['src/a.js'] });
  assert.equal((await announceDeploy({ db, root, post })).skipped, 'unchanged');
  assert.equal(posts.length, 1);
  assert.ok('src/a.js' in deploySnapshot(root));
});

test('channel: config id wins, then stored id, then lookup by name (stored for next time)', async () => {
  const db = mem(); let gets = 0; const sent = [];
  const api = async (method, p, { body } = {}) => {
    if (method === 'GET') { gets++; return [{ id: '1', type: 0, name: 'updates' }, { id: '99', type: 0, name: STAFF_UPDATES_CHANNEL }]; }
    sent.push({ p, body }); return { id: 'm1' };
  };
  assert.equal(await resolveStaffChannel({ token: 't', guildId: 'g', channelId: '42', db, api }), '42');
  assert.equal(await resolveStaffChannel({ token: 't', guildId: 'g', db, api }), '99');
  assert.equal(db.getKv(KV_STAFF_CHANNEL), '99');
  await postStaffEmbed({ token: 't', guildId: 'g', db, embed: { title: 'x' }, api });
  assert.equal(gets, 1);
  assert.equal(sent[0].p, '/channels/99/messages');
  assert.deepEqual(sent[0].body.allowed_mentions, { parse: [] });
});

test('chunk keeps every piece within the limit', () => {
  const parts = chunk(Array.from({ length: 80 }, (_, i) => `line ${i} ${'x'.repeat(30)}`).join('\n'), 200);
  assert.ok(parts.length > 5 && parts.every((p) => p.length <= 200));
});
