import { test } from 'node:test';
import assert from 'node:assert/strict';
import { openDb } from '../src/db.js';
import { createApp } from '../src/server.js';
import { purgeOldBugs, BUG_RETENTION_MS, redact, validateReport, fingerprint, topFrame, recordReport, markFixed, reopen, listBugs, bugEmbed, createBugPoster,
  createBugReportHandler, KV_BUGS_CHANNEL, REPEAT_AFTER_MS, syncBugChecks, planBugChecks, backfillBugMessages, addMessageIds } from '../src/bugs.js';

const NOW = Date.UTC(2026, 10, 21, 16, 0, 0);
const base = (o = {}) => ({ appVersion: '4.4.0', windowsBuild: '10.0.22631', component: 'Install', action: 'Install: ExitLag',
  errorMessage: 'skipped: the download failed (no internet? curl code 6).', stack: 'at Install-ExitLag, <ScriptBlock>: line 40\nat <ScriptBlock>, : line 1', logTail: 'Install: ExitLag\n     FAILED: x', ...o });

test('bugs: redacts user folders, emails, IPs, tokens, keys, ids and names', () => {
  const s = redact([
    'C:\\Users\\Rafael Fernandes\\AppData\\Local\\cali tweaks\\activity.log',
    'C:/Users/rafa/Desktop/x.txt and C:\\\\Users\\\\rafa\\\\x (json)',
    'mail rafael@example.lu from 192.168.1.20 and 2a01:4f8:c0c:1234::1 and fe80:0:0:0:200:f8ff:fe21:67cf',
    'Bot MTU3MjIxMDg3NDE2MzEzNDUxNQ.GaBcDe.abcdefghijklmnopqrstuvwxyz0123456789 and Bearer abcDEF1234567890xyz',
    'mfa.abcdefghijklmnopqrstuvwxyz0123',
    'NjU0MzIxMDk4NzY1NDMyMTA5.XyZaBc.abcdefghijklmnopqrstuvwxyz12345',
    'access_token=abc123secret password: hunter2 sk_live_ABCDEFGHIJKL CALIP1.eyJhIjoxfQ.c2ln',
    'key ABCDE-FGHIJ-KLMNO-PQRST-UVWXY hwid ' + 'a'.repeat(64) + ' user 1565275272763277323',
    "You're connected as RafaelGF. RGF21 will close", '[16:43:12] Install: ExitLag (time must survive)', 'USERNAME=rafa COMPUTERNAME=DESKTOP-RAFA',
    'S-1-5-21-1004336348-1177238915-682003330-1001 mac 00:1A:2B:3C:4D:5E guid 123e4567-e89b-12d3-a456-426614174000',
  ].join('\n'));
  for (const bad of ['Rafael Fernandes', 'rafa\\', 'rafa/', 'rafael@example.lu', '192.168.1.20', '2a01:4f8', 'fe80:0', 'MTU3MjIx', 'abcDEF1234567890xyz', 'mfa.abc',
    'NjU0MzIx', 'abc123secret', 'hunter2', 'sk_live_', 'eyJhIjox', 'ABCDE-FGHIJ', 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa', '1565275272763277323', 'RafaelGF', 'DESKTOP-RAFA',
    '1004336348', '00:1A:2B', '123e4567']) {
    assert.ok(!s.includes(bad), `still contains ${bad}:\n${s}`);
  }
  assert.match(s, /C:\\Users\\%USERNAME%\\AppData\\Local\\cali tweaks\\activity\.log/);
  assert.match(s, /C:\/Users\/%USERNAME%\/Desktop/);
  assert.match(s, /<email>/); assert.match(s, /<ip>/); assert.match(s, /\[16:43:12\] Install/);
  assert.match(redact('[IO.File]::ReadAllText failed'), /\[IO\.File\]::ReadAllText/);
  // idempotent
  assert.equal(redact(s), s);
});

test('bugs: validation caps sizes, keeps the last 40 log lines, rejects junk', () => {
  assert.equal(validateReport(null).ok, false);
  assert.equal(validateReport([]).ok, false);
  assert.equal(validateReport(base({ appVersion: 'abc' })).error, 'bad_appVersion');
  assert.equal(validateReport(base({ errorMessage: '' })).error, 'bad_errorMessage');
  assert.equal(validateReport(base({ stack: { a: 1 } })).error, 'bad_stack');
  const log = Array.from({ length: 100 }, (_, i) => `line ${i} ${'x'.repeat(500)}`).join('\r\n');
  const v = validateReport(base({ errorMessage: 'x'.repeat(5000), stack: 's'.repeat(10000), logTail: log, discordId: '1565275272763277323', component: 'Ins<tall>' }));
  assert.ok(v.ok);
  assert.equal(v.report.errorMessage.length, 1000);
  assert.equal(v.report.stack.length, 4000);
  const lines = v.report.logTail.split('\n');
  assert.ok(lines.length <= 40 && v.report.logTail.length <= 6000); assert.match(lines.at(-1), /^line 99 /); assert.match(lines[0], /^line \d+ x/);
  assert.ok(lines.every((l) => l.length <= 300));
  const short = validateReport(base({ logTail: Array.from({ length: 100 }, (_, i) => `l${i}`).join('\n') })).report.logTail.split('\n');
  assert.equal(short.length, 40); assert.equal(short[0], 'l60');
  assert.equal(v.report.discordId, '1565275272763277323');
  assert.equal(v.report.component, 'Install');
  assert.equal(validateReport(base({ discordId: 'nope' })).report.discordId, null);
});

test('bugs: fingerprint ignores numbers/paths noise but separates versions, errors and frames', () => {
  const a = validateReport(base()).report;
  const b = validateReport(base({ errorMessage: 'skipped: the download failed (no internet? curl code 7).', logTail: 'other' })).report;
  assert.equal(fingerprint(a), fingerprint(b));
  assert.notEqual(fingerprint(a), fingerprint({ ...a, appVersion: '4.4.1' }));
  assert.notEqual(fingerprint(a), fingerprint({ ...a, errorMessage: 'signature invalid' }));
  assert.notEqual(fingerprint(a), fingerprint({ ...a, stack: 'at Get-ExitLagUrl, <ScriptBlock>: line 3' }));
  assert.equal(topFrame('Exception\n  at Foo.Bar()\n  at Baz()'), 'at Foo.Bar()');
  assert.match(fingerprint(a), /^[0-9a-f]{16}$/);
});

test('bugs: dedup counts; repeat posts every 10th or after a day; fixed -> regression only on fixed version or newer', () => {
  const db = openDb(':memory:'); const raw = db.raw;
  const r = validateReport(base()).report;
  const first = recordReport(raw, r, NOW);
  assert.deepEqual([first.isNew, first.count, first.pending], [true, 1, 'new']);
  raw.prepare('UPDATE bug_reports SET pending_post = NULL, posted_count = count, last_posted_at = ?').run(NOW);   // as if posted
  for (let i = 2; i <= 9; i++) assert.equal(recordReport(raw, r, NOW + i).pending, null);
  assert.equal(recordReport(raw, r, NOW + 10).pending, 'repeat');                        // 10th
  raw.prepare('UPDATE bug_reports SET pending_post = NULL, posted_count = count, last_posted_at = ?').run(NOW + 10);
  assert.equal(recordReport(raw, r, NOW + 20).pending, null);                            // 11th, same day
  assert.equal(recordReport(raw, r, NOW + 10 + REPEAT_AFTER_MS).pending, 'repeat');      // a day later
  const fp = first.fingerprint;
  assert.equal(markFixed(raw, fp.slice(0, 8), '4.4.1', 'fixed curl retry', NOW), fp);
  assert.equal(listBugs(raw).length, 0);
  assert.equal(listBugs(raw, { status: 'fixed' })[0].fixed_in, '4.4.1');
  // more 4.4.0 reports (older than the fix): only counted, no post, still fixed
  assert.equal(recordReport(raw, r, NOW + 1e9).pending, null);
  assert.equal(listBugs(raw, { status: 'fixed' }).length, 1);
  // the same bug from 4.4.1 (the fixed version) -> new row, posted as a regression of the fixed one
  const reg = recordReport(raw, { ...r, appVersion: '4.4.1' }, NOW + 1e9 + 1);
  assert.deepEqual([reg.isNew, reg.pending, reg.regressionOf], [true, 'regression', fp]);
  const regRow = raw.prepare('SELECT * FROM bug_reports WHERE fingerprint = ?').get(reg.fingerprint);
  assert.equal(regRow.was_fixed_in, '4.4.1');
  assert.match(JSON.stringify(bugEmbed(regRow, 'regression')), /Was fixed in.*4\.4\.1/);
  // a different bug in 4.4.1 is just new
  assert.equal(recordReport(raw, { ...r, appVersion: '4.4.1', errorMessage: 'something else' }, NOW + 1e9 + 2).pending, 'new');
  raw.prepare('DELETE FROM bug_reports WHERE fingerprint != ?').run(fp);
  // pretend it was fixed in 4.4.0 itself -> a new 4.4.0 report is a regression
  raw.prepare("UPDATE bug_reports SET fixed_in = '4.4.0', pending_post = NULL").run();
  assert.equal(recordReport(raw, r, NOW + 2e9).pending, 'regression');
  assert.equal(listBugs(raw)[0].status, 'open');
  assert.throws(() => markFixed(raw, 'zz', '4.4.1'), /hex/);
  assert.throws(() => markFixed(raw, fp, 'v4'), /version/);
  assert.equal(reopen(raw, fp), 1);
});

test('bugs: embeds stay within Discord limits and never mention anyone', () => {
  const db = openDb(':memory:');
  recordReport(db.raw, validateReport(base({ errorMessage: 'x'.repeat(1000), stack: 'at A\n'.repeat(900), logTail: 'l'.repeat(250) + '\n```\n' + 'm'.repeat(5000), discordId: '1565275272763277323' })).report, NOW);
  const row = db.raw.prepare('SELECT * FROM bug_reports').get();
  for (const kind of ['new', 'repeat', 'regression']) {
    const e = bugEmbed(row, kind);
    const total = (e.title || '').length + (e.description || '').length + (e.fields || []).reduce((n, f) => n + f.name.length + f.value.length, 0) + e.footer.text.length;
    assert.ok(total < 6000, `${kind} embed too big: ${total}`);
    assert.ok((e.description || '').length <= 4096);
    for (const f of e.fields || []) assert.ok(f.value.length <= 1024, `${f.name} ${f.value.length}`);
    assert.ok(!JSON.stringify(e).includes('```\n```\n'), 'nested code fence');
  }
});

test('bugs: poster posts pending bugs once, stores the channel id, respects the hourly cap, retries failures', async () => {
  const db = openDb(':memory:');
  const posts = [];
  let fail = false;
  const api = async (method, path, opts) => {
    if (method === 'GET') return [{ id: 'C1', type: 0, name: '🛠️・staff-updates' }, { id: 'B1', type: 0, name: '🐞・bugs' }];
    if (fail) throw new Error('POST -> 500');
    posts.push({ path, body: opts.body }); return { id: `M${posts.length}` };
  };
  const poster = createBugPoster({ raw: db.raw, db, token: 't', guildId: 'g', api, log: { error() {}, warn() {} }, maxPerHour: 2, now: () => NOW });
  for (const m of ['a one', 'b two', 'c three']) recordReport(db.raw, validateReport(base({ errorMessage: m })).report, NOW);
  assert.deepEqual(await poster.flush(), { posted: 2 });                 // cap 2/hour
  assert.equal(db.getKv(KV_BUGS_CHANNEL), 'B1');
  assert.ok(posts.every((p) => p.path === '/channels/B1/messages' && p.body.allowed_mentions.parse.length === 0));
  assert.deepEqual(await poster.flush(), { posted: 0 });
  const p2 = createBugPoster({ raw: db.raw, db, token: 't', guildId: 'g', api, log: { error() {}, warn() {} }, now: () => NOW + 7200e3 });
  fail = true;
  assert.deepEqual(await p2.flush(), { posted: 0 });
  assert.equal(db.raw.prepare('SELECT post_attempts FROM bug_reports WHERE pending_post IS NOT NULL').get().post_attempts, 1);
  fail = false;
  assert.deepEqual(await p2.flush(), { posted: 1 });
  assert.equal(db.raw.prepare('SELECT COUNT(*) n FROM bug_reports WHERE pending_post IS NOT NULL').get().n, 0);
});

test('bugs: POST /api/bug-report validates, dedups, rate limits per IP and globally, never stores the IP', async () => {
  const db = openDb(':memory:');
  const clock = { t: NOW };
  let recorded = 0;
  const bugReport = createBugReportHandler({ raw: db.raw, config: { bugRatePerIp: 3, bugRateGlobal: 4 }, now: () => clock.t, onRecorded: () => { recorded++; } });
  const app = createApp({ stripe: {}, webhookSecret: 'x', handleEvent: async () => ({}), bugReport });
  const srv = app.listen(0, '127.0.0.1');
  await new Promise((r) => srv.once('listening', r));
  const url = `http://127.0.0.1:${srv.address().port}/api/bug-report`;
  const call = async (body, ip = '203.0.113.7', raw = false) => {
    const r = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json', 'x-forwarded-for': ip }, body: raw ? body : JSON.stringify(body) });
    return { status: r.status, body: await r.json() };
  };
  try {
    const a = await call(base({ logTail: 'from 198.51.100.4 C:\\Users\\bob\\x' }));
    assert.equal(a.status, 202); assert.match(a.body.id, /^[0-9a-f]{16}$/);
    assert.equal((await call(base())).body.id, a.body.id);                      // same bug
    assert.equal((await call({ appVersion: '4.4.0' })).status, 400);
    assert.equal((await call(base())).status, 429);                             // 4th from this IP in 10 min
    assert.equal((await call('{bad json', '203.0.113.8', true)).status, 400);
    assert.equal((await call(base({ errorMessage: 'other' }), '203.0.113.9')).status, 202);
    assert.equal((await call(base(), '203.0.113.10')).status, 429);             // global 4/hour (the 429 and the bad JSON did not count)
    clock.t += 3600e3;
    assert.equal((await call(base({ errorMessage: 'third' }), '203.0.113.11')).status, 202);
    const rows = db.raw.prepare('SELECT * FROM bug_reports').all();
    assert.equal(rows.length, 3);
    assert.equal(rows.find((r) => r.fingerprint === a.body.id).count, 2);
    const dump = JSON.stringify(rows);
    for (const ip of ['203.0.113', '198.51.100.4', 'bob']) assert.ok(!dump.includes(ip), `stored ${ip}`);
    assert.equal(recorded, 4);                                                   // every report that leaves a post pending (2nd 'a' while 'new' is still queued)
  } finally { srv.close(); }
});

test('bugs: reports are deleted 12 months after the error was last seen', () => {
  const db = openDb(':memory:').raw;
  const r = validateReport({ appVersion: '4.4.0', errorMessage: 'old' }).report;
  recordReport(db, r, 1000);
  recordReport(db, { ...r, errorMessage: 'recent' }, 1000 + BUG_RETENTION_MS);
  assert.equal(purgeOldBugs(db, 1001 + BUG_RETENTION_MS), 1);
  assert.deepEqual(listBugs(db, { status: 'all' }).map((b) => b.error), ['recent']);
});

test('bugs: ✅ only on fixed reports; reopen, regressions and deleted messages remove or forget it', async () => {
  const db = openDb(':memory:'); const raw = db.raw;
  const calls = []; let gone = new Set();
  const api = async (method, path) => {
    const m = /messages\/(\d+)\/reactions/.exec(path)?.[1];
    if (gone.has(m)) throw new Error(`${method} ${path} -> 404 {"message":"Unknown Message","code":10008}`);
    calls.push(`${method} ${m}`); return {};
  };
  const sync = () => syncBugChecks({ raw, token: 't', channelId: 'B1', api, log: {}, sleep: async () => {} });
  const a = recordReport(raw, validateReport(base({ errorMessage: 'bug a' })).report, NOW).fingerprint;
  const b = recordReport(raw, validateReport(base({ errorMessage: 'bug b' })).report, NOW).fingerprint;
  raw.prepare("UPDATE bug_reports SET pending_post = NULL, message_id = ? WHERE fingerprint = ?").run('100000000000000001', a);
  addMessageIds(raw, a, ['100000000000000002']);
  addMessageIds(raw, b, ['100000000000000003']);
  assert.deepEqual(await sync(), { added: 0, removed: 0 });             // nothing fixed -> no ✅ anywhere
  assert.deepEqual(calls, []);
  markFixed(raw, a, '4.4.0');
  assert.deepEqual(await sync(), { added: 2, removed: 0 });
  assert.deepEqual(calls.sort(), ['PUT 100000000000000001', 'PUT 100000000000000002']);
  assert.deepEqual(planBugChecks(raw), []);                              // idempotent
  calls.length = 0;
  reopen(raw, a);
  assert.deepEqual(await sync(), { added: 0, removed: 2 });
  assert.ok(calls.every((c) => c.startsWith('DELETE')));
  // fixed again, then a newer version brings it back -> the old report loses its ✅ until the regression is fixed
  markFixed(raw, a, '4.4.0'); await sync();
  const r = recordReport(raw, validateReport(base({ errorMessage: 'bug a', appVersion: '4.4.1' })).report, NOW + 1000);
  assert.equal(r.pending, 'regression');
  calls.length = 0;
  assert.deepEqual(await sync(), { added: 0, removed: 2 });
  markFixed(raw, r.fingerprint, '4.4.2');
  assert.deepEqual((await sync()).added, 2);
  // open bug b never gets one; a deleted message is forgotten instead of failing
  gone = new Set(['100000000000000003']);
  markFixed(raw, b, '4.4.0');
  assert.deepEqual(await sync(), { added: 0, removed: 0 });
  assert.equal(raw.prepare('SELECT message_ids FROM bug_reports WHERE fingerprint = ?').get(b).message_ids, '[]');
});

test('bugs: backfill links the bot\'s own #bugs posts by footer fingerprint and reads its existing ✅', async () => {
  const db = openDb(':memory:'); const raw = db.raw;
  const fp = recordReport(raw, validateReport(base({ errorMessage: 'bug c' })).report, NOW).fingerprint;
  const msgs = [
    { id: '200000000000000003', author: { id: 'BOT' }, embeds: [{ footer: { text: `RGF21 staff • bugs • ${fp}` } }], reactions: [{ emoji: { name: '✅' }, me: true, count: 2 }] },
    { id: '200000000000000002', author: { id: 'USER' }, embeds: [{ footer: { text: `RGF21 staff • bugs • ${fp}` } }] },
    { id: '200000000000000001', author: { id: 'BOT' }, embeds: [{ footer: { text: 'RGF21 staff • bugs • ffffffffffffffff' } }] },
  ];
  const api = async (method, path) => (path === '/users/@me' ? { id: 'BOT' } : msgs);
  assert.deepEqual(await backfillBugMessages({ raw, token: 't', channelId: 'B1', api }), { scanned: 3, linked: 1, checked: 1 });
  // the bug is open, so the bot's ✅ found there is planned for removal
  assert.deepEqual(planBugChecks(raw), [{ fingerprint: fp, add: [], remove: ['200000000000000003'] }]);
});
