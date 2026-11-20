import test from 'node:test';
import assert from 'node:assert/strict';
import { openDb } from '../src/db.js';
import {
  categorySnapshot, diffPackCategories, packUpdateLines, freeCategoryLines,
  appReleaseEmbed, releaseTitle, findUpdatesChannel, announceAppRelease,
  createPackWatcher, KV_PACK_SNAPSHOT, KV_LAST_APP_VERSION, PACK_DEBOUNCE_MS,
  enqueueRelease, enqueuePackDiff, digestEmbed, createDigestScheduler, localClock, KV_DIGEST_DAY,
} from '../src/updates.js';

const nvidiaA = { Id: 'nv-low-lat', Cat: 'NVIDIA', Name: 'Secret Low Latency', Nv: { K: 'on' } };
const nvidiaB = { Id: 'nv-low-lat', Cat: 'NVIDIA', Name: 'Secret Low Latency', Nv: { K: 'off' } };
const fortnite = { Id: 'fn-pack', Cat: 'Fortnite', Name: 'Fortnite FPS Pack', Desc: 'hidden' };
const network = { Id: 'net-1', Cat: 'Network', Name: 'Nagle off', Desc: 'hidden' };

test('category snapshot is stable and independent of tweak order', () => {
  const a = categorySnapshot([nvidiaA, fortnite]);
  const b = categorySnapshot([fortnite, nvidiaA]);
  assert.equal(a.hash, b.hash);
  assert.ok(a.categories.NVIDIA && a.categories.Fortnite);
  assert.notEqual(categorySnapshot([nvidiaA]).hash, categorySnapshot([nvidiaB]).hash);
});

test('pack diff lines are vague: no tweak names, values, or counts', () => {
  const prev = categorySnapshot([nvidiaA, network]);
  const next = categorySnapshot([nvidiaB, fortnite]);
  const diff = diffPackCategories(prev, next);
  assert.deepEqual(diff.added, ['Fortnite']);
  assert.deepEqual(diff.updated, ['NVIDIA']);
  assert.deepEqual(diff.removed, ['Network']);
  const text = packUpdateLines(diff).join('\n');
  assert.equal(text, 'Fortnite tweaks added to Premium\nNVIDIA tweaks updated\nNetwork tweaks removed from Premium');
  for (const banned of ['Secret Low Latency', 'Fortnite FPS Pack', 'Nagle', 'hidden', 'nv-low-lat', 'fn-pack']) {
    assert.ok(!text.includes(banned), `must not include ${banned}`);
  }
  assert.ok(!/\b\d+\b/.test(text), 'must not include counts');
});

test('no pack post when the snapshot hash is unchanged', () => {
  const a = categorySnapshot([nvidiaA, fortnite]);
  const b = categorySnapshot([fortnite, nvidiaA]);
  assert.equal(diffPackCategories(a, b).changed, false);
  assert.deepEqual(packUpdateLines(diffPackCategories(a, b)), []);
});

test('app release embed uses the 4.2.2 UI-fixes title and can summarize free categories vaguely', () => {
  assert.equal(releaseTitle('4.2.2', 'UI fixes: cleaner locked tabs, restore point moved'), 'RGF21 4.2.2 – UI fixes');
  assert.equal(releaseTitle('4.2.3', 'More tweaks'), 'RGF21 4.2.3');
  const emb = appReleaseEmbed({ version: '4.2.2', notes: 'UI fixes: cleaner locked tabs, restore point moved', freeCategories: ['NVIDIA', 'Fortnite'] });
  assert.equal(emb.title, 'RGF21 4.2.2 – UI fixes');
  assert.match(emb.description, /UI fixes: cleaner locked tabs/);
  assert.match(emb.description, /NVIDIA tweaks updated/);
  assert.match(emb.description, /Fortnite tweaks updated/);
  assert.ok(!emb.description.includes('Secret'));
  assert.equal(emb.footer.text, 'RGF21 • release-4.2.2');
  assert.deepEqual(freeCategoryLines(['NVIDIA', 'NVIDIA', 'Fortnite']), ['NVIDIA tweaks updated', 'Fortnite tweaks updated']);
  assert.equal(findUpdatesChannel([{ type: 0, name: 'changelog', id: '1' }, { type: 0, name: 'updates', id: '2' }]).id, '2');
});

test('announceAppRelease posts once per version (idempotent)', async () => {
  const db = openDb(':memory:');
  const posts = [];
  const api = async (method, path, { body } = {}) => {
    if (method === 'GET' && path.includes('/channels') && !path.includes('/messages')) {
      return [{ id: 'up1', name: 'updates', type: 0 }];
    }
    if (method === 'POST' && path.endsWith('/messages')) { posts.push(body); return { id: 'm1' }; }
    throw new Error(`unexpected ${method} ${path}`);
  };
  const r1 = await announceAppRelease({ token: 't', guildId: 'g', db, version: '4.2.2', notes: 'UI fixes: sidebar', api });
  assert.equal(r1.skipped, false);
  assert.equal(posts.length, 1);
  assert.equal(posts[0].allowed_mentions.parse.length, 0);
  assert.equal(posts[0].embeds[0].title, 'RGF21 4.2.2 – UI fixes');
  assert.equal(db.getKv(KV_LAST_APP_VERSION), '4.2.2');
  const r2 = await announceAppRelease({ token: 't', guildId: 'g', db, version: '4.2.2', notes: 'UI fixes: sidebar', api });
  assert.equal(r2.skipped, true);
  assert.equal(posts.length, 1);
});

test('pack watcher seeds silently, debounces, posts once, and does not repost on restart', async () => {
  const db = openDb(':memory:');
  let tweaks = [nvidiaA];
  const posts = [];
  let now = 1;
  const timers = [];
  const setTimer = (fn, ms) => { const id = { fn, ms, id: timers.length }; timers.push(id); return id; };
  const clearTimer = (id) => { const i = timers.indexOf(id); if (i >= 0) timers.splice(i, 1); };
  const w = createPackWatcher({
    getTweaks: () => tweaks, db, post: async (diff) => { posts.push(diff); },
    now: () => now, debounceMs: PACK_DEBOUNCE_MS, setTimer, clearTimer, log: { log() {}, warn() {}, error() {} },
  });
  assert.equal(w.seedIfNeeded(), 'seeded');
  assert.ok(db.getKv(KV_PACK_SNAPSHOT));
  w.onPossibleChange(); // same hash: do not arm
  assert.equal(timers.length, 0);

  tweaks = [nvidiaB, fortnite];
  w.onPossibleChange();
  w.onPossibleChange(); // debounce: one timer
  assert.equal(timers.length, 1);
  assert.equal(timers[0].ms, 120_000);
  assert.equal(posts.length, 0);
  await timers[0].fn();
  assert.equal(posts.length, 1);
  assert.deepEqual(posts[0].added, ['Fortnite']);
  assert.deepEqual(posts[0].updated, ['NVIDIA']);
  const text = packUpdateLines(posts[0]).join('\n');
  assert.ok(!text.includes('Secret Low Latency'));

  // Restart: same stored hash, no post
  const timers2 = [];
  const w2 = createPackWatcher({
    getTweaks: () => tweaks, db, post: async (diff) => { posts.push(diff); },
    now: () => now, debounceMs: PACK_DEBOUNCE_MS,
    setTimer: (fn, ms) => { const id = { fn, ms }; timers2.push(id); return id; },
    clearTimer: (id) => { const i = timers2.indexOf(id); if (i >= 0) timers2.splice(i, 1); },
    log: { log() {}, warn() {}, error() {} },
  });
  w2.start();
  assert.equal(timers2.length, 0);
  assert.equal(posts.length, 1);
});


test('localClock uses Europe/Luxembourg (CET/CEST)', () => {
  assert.deepEqual(localClock(Date.UTC(2026, 10, 18, 19, 0)), { day: '2026-11-18', hour: 20, minute: 0 });   // winter UTC+1
  assert.deepEqual(localClock(Date.UTC(2026, 6, 1, 18, 30)), { day: '2026-07-01', hour: 20, minute: 30 });   // summer UTC+2
  assert.equal(localClock(Date.UTC(2026, 10, 18, 23, 30)).day, '2026-11-19');
});

test('daily digest: queued releases + pack changes become ONE post per day, merged and vague', async () => {
  const db = openDb(':memory:');
  const t0 = Date.UTC(2026, 10, 18, 9, 0);   // 10:00 Luxembourg
  enqueueRelease(db, { version: '4.3.1', notes: 'Cali Tweaks is now RGF21. New app icon.' }, t0);
  enqueueRelease(db, { version: '4.3.3', notes: 'Cali Tweaks is now RGF21. The Benchmark is now free.', freeCategories: ['Privacy'] }, t0 + 1);
  enqueueRelease(db, { version: '4.3.2', notes: 'Cali Tweaks is now RGF21\nCleaner sidebar' }, t0 + 2);
  enqueuePackDiff(db, { changed: true, added: ['Fortnite'], updated: ['NVIDIA'], removed: [] }, t0 + 3);
  enqueuePackDiff(db, { changed: true, added: [], updated: ['NVIDIA'], removed: [] }, t0 + 4);
  assert.equal(enqueuePackDiff(db, { changed: false, added: [], updated: [], removed: [] }), null);

  let now = t0;
  const posts = [];
  const quiet = { log() {}, error() {} };
  const mk = () => createDigestScheduler({ db, now: () => now, post: async (e) => { posts.push(e); return { messageId: 'm' + posts.length }; }, log: quiet,
    setInterval: () => null, clearInterval: () => {} });
  const s = mk();
  assert.equal((await s.tick()).skipped, 'too-early');
  now = Date.UTC(2026, 10, 18, 19, 1);   // 20:01 Luxembourg
  const r = await s.tick();
  assert.equal(r.posted, true);
  assert.equal(posts.length, 1);
  const e = posts[0];
  assert.equal(e.title, 'RGF21 4.3.3');
  assert.match(e.description, /4\.3\.1, 4\.3\.2, 4\.3\.3/);
  const news = e.fields.find((f) => f.name === "What's new").value;
  assert.equal(news.match(/Cali Tweaks is now RGF21/g).length, 1, 'duplicate sentences merged');
  assert.match(news, /Benchmark is now free/);
  assert.match(news, /• Cleaner sidebar\.$/m);
  assert.match(news, /Privacy tweaks updated/);
  const prem = e.fields.find((f) => f.name === 'Premium').value;
  assert.equal(prem, '• Fortnite tweaks added to Premium\n• NVIDIA tweaks updated');
  assert.equal(e.footer.text, 'RGF21 • digest-2026-11-18');
  assert.equal(db.getKv(KV_DIGEST_DAY), '2026-11-18');
  assert.equal(db.getKv(KV_LAST_APP_VERSION), '4.3.3');

  // same day: nothing more, even after a restart and even with new items (they wait for tomorrow)
  assert.equal((await s.tick()).skipped, 'already-posted');
  enqueueRelease(db, { version: '4.3.4', notes: 'Fix.' }, now);
  const s2 = mk();
  assert.equal((await s2.tick()).skipped, 'already-posted');
  assert.equal(posts.length, 1);

  // next day 20:00: only the new item; then an empty day posts nothing
  now = Date.UTC(2026, 10, 19, 19, 0);
  await s2.tick();
  assert.equal(posts.length, 2);
  assert.equal(posts[1].title, 'RGF21 4.3.4');
  assert.ok(!posts[1].fields.some((f) => f.name === 'Premium'));
  now = Date.UTC(2026, 10, 20, 19, 0);
  assert.equal((await s2.tick()).skipped, 'empty');
  assert.equal(posts.length, 2);
});

test('daily digest: a failed post is retried and nothing is marked posted', async () => {
  const db = openDb(':memory:');
  enqueuePackDiff(db, { changed: true, added: [], updated: ['AMD'], removed: [] });
  let fail = true; const posts = [];
  const s = createDigestScheduler({ db, now: () => Date.UTC(2026, 10, 18, 20, 0), log: { log() {}, error() {} },
    post: async (e) => { if (fail) throw new Error('discord down'); posts.push(e); }, setInterval: () => null, clearInterval: () => {} });
  assert.ok((await s.tick()).error);
  assert.equal(db.pendingUpdates().length, 1);
  assert.equal(db.getKv(KV_DIGEST_DAY), null);
  fail = false;
  assert.equal((await s.tick()).posted, true);
  assert.equal(posts[0].title, 'RGF21 Premium update');
  assert.equal(db.pendingUpdates().length, 0);
});

test('pack watcher feeds the digest queue instead of posting', async () => {
  const db = openDb(':memory:');
  let tweaks = [nvidiaA];
  const timers = [];
  const w = createPackWatcher({
    getTweaks: () => tweaks, db, post: async (diff) => { enqueuePackDiff(db, diff); },
    setTimer: (fn, ms) => { const id = { fn, ms }; timers.push(id); return id; }, clearTimer: () => {}, log: { log() {}, warn() {}, error() {} },
  });
  w.seedIfNeeded();
  tweaks = [nvidiaB, network];
  w.onPossibleChange();
  await timers[0].fn();
  const q = db.pendingUpdates();
  assert.equal(q.length, 1);
  assert.equal(q[0].kind, 'pack');
  assert.ok(!JSON.stringify(q).includes('Secret Low Latency') && !JSON.stringify(q).includes('Nagle'));
});
