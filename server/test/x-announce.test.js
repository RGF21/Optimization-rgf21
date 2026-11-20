import { test } from 'node:test';
import assert from 'node:assert/strict';
import { openDb } from '../src/db.js';
import { createXWatcher, fetchFx, fetchXApi, announceMessage, postUrl, KV_X_SEEDED } from '../src/x-announce.js';

const NOW = Date.UTC(2026, 10, 18, 11, 0, 0);
const quiet = { log() {}, warn() {}, error() {} };
const P = (id, agoMin = 5) => ({ id, createdAt: NOW - agoMin * 60_000 });

test('first run only records existing posts; later new posts are announced once, oldest first', async () => {
  const db = openDb(':memory:');
  let feed = [{ id: '2123005649055355355', createdAt: Date.UTC(2026, 10, 18, 10, 49) }, { id: '2122000000000000000', createdAt: Date.UTC(2026, 10, 17, 9, 0) }];
  const sent = [];
  const w = createXWatcher({ db, source: async () => feed, post: async (url) => { sent.push(url); return 'm' + sent.length; }, now: () => NOW, log: quiet });
  assert.deepEqual(await w.poll(), { seeded: 2, queued: 0, posted: 0 });
  assert.ok(db.getKv(KV_X_SEEDED));
  assert.equal(sent.length, 0);
  feed = [P('2123005649055355355', 60), P('2123100000000000002', 1), P('2123100000000000001', 2)];
  assert.deepEqual(await w.poll(), { seeded: 0, queued: 2, posted: 2 });
  assert.deepEqual(sent, ['https://x.com/rgf2104/status/2123100000000000001', 'https://x.com/rgf2104/status/2123100000000000002']);
  assert.deepEqual(await w.poll(), { seeded: 0, queued: 0, posted: 0 });   // same feed again: nothing
  assert.equal(sent.length, 2);
  assert.equal(db.getXPost('2123100000000000001').message_id, 'm1');
});

test('posts older than 48 h are never announced; a failed Discord post is retried next poll', async () => {
  const db = openDb(':memory:');
  db.setKv(KV_X_SEEDED, '1');
  let fail = true;
  const sent = [];
  const w = createXWatcher({ db, source: async () => [P('900', 49 * 60), P('901', 1)], post: async (url) => { if (fail) { fail = false; throw new Error('Missing Access'); } sent.push(url); return 'x'; }, now: () => NOW, log: quiet });
  assert.deepEqual(await w.poll(), { seeded: 0, queued: 1, posted: 0 });
  assert.deepEqual(await w.poll(), { seeded: 0, queued: 0, posted: 1 });
  assert.deepEqual(sent, [postUrl('rgf2104', '901')]);
  assert.equal(db.getXPost('900').status, 'seen');
});

test('a failing source never seeds and never posts', async () => {
  const db = openDb(':memory:');
  const w = createXWatcher({ db, source: async () => { throw new Error('fxtwitter 404'); }, post: async () => assert.fail('no post'), now: () => NOW, log: quiet });
  await assert.rejects(w.poll(), /404/);
  assert.ok(!db.getKv(KV_X_SEEDED));
});

test('message pings @everyone and only @everyone', () => {
  assert.deepEqual(announceMessage('https://x.com/rgf2104/status/1'), { content: '@everyone https://x.com/rgf2104/status/1', allowedMentions: { parse: ['everyone'] } });
});

test('FxTwitter source: skips replies, reposts and other authors; errors on 404 / bad body', async () => {
  const body = { code: 200, results: [
    { type: 'status', id: '10', author: { screen_name: 'rgf2104' }, replying_to: null, reposted_by: null, created_timestamp: 1794998964 },
    { type: 'status', id: '11', author: { screen_name: 'rgf2104' }, replying_to: 'someone' },
    { type: 'status', id: '12', author: { screen_name: 'rgf2104' }, reposted_by: { screen_name: 'rgf2104' } },
    { type: 'status', id: '13', author: { screen_name: 'other' } },
  ] };
  const ok = async () => ({ ok: true, status: 200, json: async () => body });
  assert.deepEqual(await fetchFx('rgf2104', { fetchImpl: ok }), [{ id: '10', createdAt: 1794998964000 }]);
  await assert.rejects(fetchFx('rgf2104', { fetchImpl: async () => ({ ok: false, status: 404 }) }), /404/);
  await assert.rejects(fetchFx('rgf2104', { fetchImpl: async () => ({ ok: true, json: async () => ({ code: 404, results: [] }) }) }), /bad response/);
});

test('X API source: looks up the user id once, sends the bearer token, excludes replies and reposts', async () => {
  const db = openDb(':memory:');
  const calls = [];
  const f = async (url, o) => {
    calls.push([url, o.headers.Authorization]);
    if (url.includes('/users/by/username/')) return { ok: true, json: async () => ({ data: { id: '777' } }) };
    return { ok: true, json: async () => ({ data: [{ id: '55', created_at: '2026-11-18T10:00:00.000Z' }] }) };
  };
  assert.deepEqual(await fetchXApi('rgf2104', { bearer: 'tok', db, fetchImpl: f }), [{ id: '55', createdAt: Date.parse('2026-11-18T10:00:00.000Z') }]);
  await fetchXApi('rgf2104', { bearer: 'tok', db, fetchImpl: f });
  assert.equal(calls.filter(([u]) => u.includes('/users/by/')).length, 1);
  assert.ok(calls[1][0].includes('exclude=replies,retweets'));
  assert.equal(calls[1][1], 'Bearer tok');
});

test('backoff: failures double the delay up to 30 min, success resets it', async () => {
  const db = openDb(':memory:');
  let ok = false;
  const w = createXWatcher({ db, source: async () => { if (!ok) throw new Error('down'); return []; }, post: async () => 'x', log: quiet, intervalMs: 180_000 });
  // drive tick through start/stop with fake timers
  const { mock } = await import('node:test');
  mock.timers.enable({ apis: ['setTimeout'] });
  try {
    w.start(0);
    for (let i = 0; i < 7; i++) { mock.timers.tick(w.delay + 1); await new Promise((r) => setImmediate(r)); }
    assert.equal(w.delay, 30 * 60_000);
    ok = true;
    mock.timers.tick(w.delay + 1); await new Promise((r) => setImmediate(r));
    assert.equal(w.delay, 180_000);
  } finally { w.stop(); mock.timers.reset(); }
});

test('first run still announces original posts made after 18 Nov 11:50 Luxembourg time, never the old launch post', async () => {
  const db = openDb(':memory:');
  const sent = [];
  const feed = [{ id: '2123005649055355355', createdAt: Date.UTC(2026, 10, 18, 10, 49) }, { id: '2123010000000000000', createdAt: Date.UTC(2026, 10, 18, 10, 55) }, { id: '2122000000000000000', createdAt: Date.UTC(2026, 10, 17, 9, 0) }];
  const w = createXWatcher({ db, source: async () => feed, post: async (url) => { sent.push(url); return 'm'; }, now: () => NOW, log: quiet });
  assert.deepEqual(await w.poll(), { seeded: 3, queued: 1, posted: 1 });
  assert.deepEqual(sent, ['https://x.com/rgf2104/status/2123010000000000000']);
  // even if the old post shows up as "new" later, it is never announced
  const db2 = openDb(':memory:'); db2.setKv(KV_X_SEEDED, '1');
  const w2 = createXWatcher({ db: db2, source: async () => [{ id: '2123005649055355355', createdAt: NOW - 60_000 }], post: async () => assert.fail('never'), now: () => NOW, log: quiet });
  assert.deepEqual(await w2.poll(), { seeded: 0, queued: 0, posted: 0 });
});

test('withRetry: retries a flaky source, then gives up', async () => {
  const { withRetry } = await import('../src/x-announce.js');
  let n = 0;
  assert.equal(await withRetry(async () => { if (++n < 3) throw new Error('404'); return 'ok'; }, { waitMs: 1 }), 'ok');
  await assert.rejects(withRetry(async () => { throw new Error('down'); }, { tries: 2, waitMs: 1 }), /down/);
});
