import { test } from 'node:test';
import assert from 'node:assert/strict';
import { PermissionsBitField, PermissionFlagsBits as PF } from 'discord.js';
import { openDb } from '../src/db.js';
import { createResetRequests, parseResetId, canDecide, requestMessage, DEFAULT_OWNER_ID } from '../src/reset-requests.js';
import { commandDefinitions } from '../src/commands.js';

const NOW = Date.UTC(2026, 10, 21, 18, 0, 0);
const HW = 'c'.repeat(64);
const STAFF_CH = '900';
const GUILD = '1';

function setup() {
  const db = openDb(':memory:');
  const posts = [];
  const api = async (method, path, { body } = {}) => { posts.push({ method, path, body }); return { id: `m${posts.length}` }; };
  const dms = [];
  const notify = async (id, text) => { dms.push({ id, text }); return true; };
  const clock = { t: NOW };
  const rr = createResetRequests({ db, config: { discordToken: 't', guildId: GUILD, resetRequestsChannel: STAFF_CH }, notify, api, now: () => clock.t, log: { log() {}, error() {}, warn() {} } });
  const linked = (id) => { db.ensureUser(id, NOW); db.setExpiry(id, NOW + 30 * 86400000, NOW); db.bindHwid(id, HW, NOW); };
  return { db, rr, posts, dms, clock, linked };
}

function click(customId, { userId = '42', perms = [], roles = [] } = {}) {
  const calls = [];
  return {
    calls, customId, guildId: GUILD, user: { id: userId }, guild: { roles: { cache: new Map() } },
    member: { roles: roles },
    memberPermissions: new PermissionsBitField(perms),
    isButton: () => true, inGuild: () => true, deferred: false, replied: false,
    async reply(m) { this.replied = true; calls.push(['reply', m]); },
    async update(m) { this.replied = true; calls.push(['update', m]); },
    async followUp(m) { calls.push(['followUp', m]); },
  };
}

test('custom ids parse; anything else is ignored', () => {
  assert.deepEqual(parseResetId('resetpc:approve:12'), { action: 'approve', id: 12 });
  assert.deepEqual(parseResetId('resetpc:deny:3'), { action: 'deny', id: 3 });
  assert.equal(parseResetId('resetpc:approve:x'), null);
  assert.equal(parseResetId('ticket:close'), null);
});

test('who can decide: owner, Administrator, Manage Server, Manage Channels, Mod/Admin role; not a plain member', () => {
  const none = new PermissionsBitField([]);
  assert.equal(canDecide({ userId: DEFAULT_OWNER_ID, permissions: none }), true);
  assert.equal(canDecide({ userId: '5', permissions: new PermissionsBitField([PF.Administrator]) }), true);
  assert.equal(canDecide({ userId: '5', permissions: new PermissionsBitField([PF.ManageGuild]) }), true);
  assert.equal(canDecide({ userId: '5', permissions: new PermissionsBitField([PF.ManageChannels]) }), true);
  assert.equal(canDecide({ userId: '5', roleIds: ['mod'], permissions: none }, { modRoleId: 'mod' }), true);
  assert.equal(canDecide({ userId: '5', roleIds: ['x'], permissions: none }, { modRoleId: 'mod' }), false);
});

test('/resetpc queues a request (PC stays linked), posts to staff with buttons; one pending at a time', async () => {
  const { db, rr, posts, linked } = setup();
  linked('7');
  const msg = await rr.request({ userId: '7', username: 'bob', reason: 'new PC' });
  assert.match(msg, /Request sent/);
  assert.equal(db.getUser('7').hwid, HW);                                      // NOT applied yet
  assert.equal(posts.length, 1); assert.equal(posts[0].path, `/channels/${STAFF_CH}/messages`);
  const ids = posts[0].body.components[0].components.map((c) => c.custom_id);
  const req = rr.store.pendingFor('7');
  assert.deepEqual(ids, [`resetpc:approve:${req.id}`, `resetpc:deny:${req.id}`]);
  assert.equal(req.message_id, 'm1'); assert.equal(req.reason, 'new PC');
  const second = await rr.request({ userId: '7', username: 'bob' });
  assert.match(second, /already have a PC reset request/);
  assert.equal(posts.length, 1);
  assert.throws(() => db.raw.prepare("INSERT INTO reset_requests (user_id, created_at) VALUES ('7', 1)").run(), /UNIQUE/);
});

test('/resetpc without a linked PC does not create a request', async () => {
  const { rr, posts } = setup();
  assert.match(await rr.request({ userId: '8' }), /isn't linked to any PC/);
  assert.equal(posts.length, 0); assert.equal(rr.store.pendingFor('8'), null);
});

test('staff post failure drops the request so the member can retry', async () => {
  const db = openDb(':memory:');
  db.ensureUser('9', NOW); db.bindHwid('9', HW, NOW);
  const rr = createResetRequests({ db, config: { discordToken: 't', guildId: GUILD, resetRequestsChannel: STAFF_CH }, api: async () => { throw new Error('500'); }, log: { log() {}, error() {} } });
  assert.match(await rr.request({ userId: '9' }), /Couldn't send/);
  assert.equal(rr.store.pendingFor('9'), null);
});

test('non-staff click is refused and changes nothing', async () => {
  const { db, rr, linked } = setup();
  linked('7'); await rr.request({ userId: '7' });
  const id = rr.store.pendingFor('7').id;
  const i = click(`resetpc:approve:${id}`, { userId: '7' });
  await rr.onInteraction(i);
  assert.equal(i.calls[0][0], 'reply'); assert.match(i.calls[0][1].content, /Only staff/);
  assert.equal(db.getUser('7').hwid, HW); assert.equal(rr.store.get(id).status, 'pending');
});

test('approve: unlinks the PC, edits the message, DMs the member; double click is a no-op; can request again right away', async () => {
  const { db, rr, dms, clock, linked } = setup();
  linked('7'); await rr.request({ userId: '7' });
  const id = rr.store.pendingFor('7').id;
  const i = click(`resetpc:approve:${id}`, { userId: DEFAULT_OWNER_ID });
  await rr.onInteraction(i);
  assert.equal(db.getUser('7').hwid, null);
  assert.equal(db.getUser('7').hwid_reset_at, NOW);
  const r = rr.store.get(id);
  assert.equal(r.status, 'approved'); assert.equal(r.decided_by, DEFAULT_OWNER_ID);
  assert.equal(i.calls[0][0], 'update'); assert.deepEqual(i.calls[0][1].components, []);
  assert.match(JSON.stringify(i.calls[0][1].embeds), /Approved/);
  assert.equal(dms.length, 1); assert.match(dms[0].text, /approved/);
  // second click (race / stale message): nothing changes, clicker told who decided
  const j = click(`resetpc:deny:${id}`, { perms: [PF.Administrator] });
  await rr.onInteraction(j);
  assert.equal(rr.store.get(id).status, 'approved');
  assert.match(j.calls.find((c) => c[0] === 'followUp')[1].content, /already approved/);
  assert.equal(dms.length, 1);
  // no monthly cap: link a new PC and ask again the same day
  db.bindHwid('7', HW, NOW); clock.t = NOW + 3600_000;
  assert.match(await rr.request({ userId: '7' }), /Request sent/);
});

test('deny: keeps the PC, marks denied, DMs the member; member can ask again', async () => {
  const { db, rr, dms, linked } = setup();
  linked('7'); await rr.request({ userId: '7' });
  const id = rr.store.pendingFor('7').id;
  const i = click(`resetpc:deny:${id}`, { perms: [PF.ManageGuild] });
  await rr.onInteraction(i);
  assert.equal(db.getUser('7').hwid, HW);
  assert.equal(rr.store.get(id).status, 'denied');
  assert.match(dms[0].text, /denied/);
  assert.match(await rr.request({ userId: '7' }), /Request sent/);
});

test('DM failure is reported to the staff member, decision still stands', async () => {
  const db = openDb(':memory:');
  db.ensureUser('7', NOW); db.bindHwid('7', HW, NOW);
  const rr = createResetRequests({ db, config: { discordToken: 't', guildId: GUILD, resetRequestsChannel: STAFF_CH }, api: async () => ({ id: 'm' }), notify: async () => false, log: { log() {}, error() {} } });
  await rr.request({ userId: '7' });
  const id = rr.store.pendingFor('7').id;
  const i = click(`resetpc:approve:${id}`, { perms: [PF.Administrator] });
  await rr.onInteraction(i);
  assert.equal(rr.store.get(id).status, 'approved');
  assert.match(i.calls.find((c) => c[0] === 'followUp')[1].content, /couldn't DM/);
});

test('message view: pending has buttons, decided has none', () => {
  const base = { id: 1, user_id: '7', created_at: NOW, status: 'pending' };
  assert.equal(requestMessage(base).components[0].components.length, 2);
  assert.deepEqual(requestMessage({ ...base, status: 'denied', decided_by: '1', decided_at: NOW }).components, []);
});

test('/resetpc slash command has an optional reason and no 30-day text', () => {
  const d = commandDefinitions({ paymentMode: 'subscription', enablePortal: true }).find((x) => x.name === 'resetpc');
  assert.equal(d.options[0].name, 'reason'); assert.equal(d.options[0].required, false);
  assert.doesNotMatch(d.description, /30/);
});

test('channel: never #staff-updates; falls back to stored id, then #reset-requests by name; exactly Approve + Deny', async () => {
  const db = openDb(':memory:');
  db.ensureUser('7', NOW); db.bindHwid('7', HW, NOW);
  const posts = [];
  const api = async (method, path, { body } = {}) => {
    if (method === 'GET') return [{ id: '111', type: 0, name: '🛠️・staff-updates' }, { id: '222', type: 0, name: '🔄・reset-requests' }];
    posts.push({ path, body }); return { id: 'm' };
  };
  const rr = createResetRequests({ db, config: { discordToken: 't', guildId: GUILD, staffUpdatesChannel: '111' }, api, log: { log() {}, error() {} } });
  await rr.request({ userId: '7' });
  assert.equal(posts[0].path, '/channels/222/messages');
  assert.equal(db.getKv('reset_requests_channel_id'), '222');
  const btns = posts[0].body.components.flatMap((row) => row.components);
  assert.deepEqual(btns.map((b) => b.label), ['Approve', 'Deny']);
});

test('channel missing: request is dropped, member told to retry (nothing goes to #staff-updates)', async () => {
  const db = openDb(':memory:');
  db.ensureUser('7', NOW); db.bindHwid('7', HW, NOW);
  const posts = [];
  const api = async (method, path) => { if (method === 'GET') return [{ id: '111', type: 0, name: 'staff-updates' }]; posts.push(path); return { id: 'm' }; };
  const rr = createResetRequests({ db, config: { discordToken: 't', guildId: GUILD, staffUpdatesChannel: '111' }, api, log: { log() {}, error() {} } });
  assert.match(await rr.request({ userId: '7' }), /Couldn't send/);
  assert.equal(posts.length, 0); assert.equal(rr.store.pendingFor('7'), null);
});
