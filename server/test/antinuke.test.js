import { test } from 'node:test';
import assert from 'node:assert/strict';
import { openDb } from '../src/db.js';
import { createAntiNuke, classify, AUDIT, ANTINUKE_DEFAULTS, makeSnapshot, alertEmbed, DANGEROUS_PERMS } from '../src/antinuke.js';
import { baseName, isNamed } from '../src/channel-names.js';

const OWNER = '1', BOT = '2', EVIL = '666', MOD = '7';
function setup({ snapshot } = {}) {
  let t = 1_000_000;
  const calls = [];
  const rec = (name, ret = true) => async (...a) => { calls.push([name, ...a]); return typeof ret === 'function' ? ret(...a) : ret; };
  const actions = {
    roleBits: (id) => (id === 'adminRole' ? DANGEROUS_PERMS.Administrator : 0n),
    punish: rec('punish', (id) => ({ stripped: ['r1', 'r2'], left: [] })),
    kick: rec('kick'), deleteWebhook: rec('deleteWebhook'), deleteChannel: rec('deleteChannel'), deleteRole: rec('deleteRole'),
    restoreChannel: rec('restoreChannel', (s) => `new-${s.id}`), restoreRole: rec('restoreRole', (s) => `new-${s.id}`),
    setRolePermissions: rec('setRolePermissions'), removeMemberRoles: rec('removeMemberRoles'), unban: rec('unban'), untimeout: rec('untimeout'),
    revertGuild: rec('revertGuild'), deleteMessages: rec('deleteMessages'), alert: rec('alert'),
  };
  const db = openDb(':memory:');
  const eng = createAntiNuke({ db, actions, ownerId: () => OWNER, botId: () => BOT, now: () => t, log: { error() {}, warn() {}, log() {} } });
  if (snapshot) eng.saveSnapshot(snapshot, { force: true });
  return { eng, calls, db, tick: (ms) => { t += ms; }, names: () => calls.map((c) => c[0]) };
}
const entry = (action, executorId, targetId, changes = [], extra = null) => ({ action, executorId, targetId, changes, extra });
const SNAP = makeSnapshot({
  channels: [{ id: 'cat1', name: 'INFO', type: 4, parent_id: null, position: 0, permission_overwrites: [] },
    { id: 'c1', name: '📜・rules', type: 0, parent_id: 'cat1', position: 1, topic: 'Rules', permission_overwrites: [] },
    { id: 'c2', name: '💬・general', type: 0, parent_id: null, position: 2, topic: 'Chat', permission_overwrites: [] },
    { id: 'c3', name: '❓・faq', type: 0, parent_id: null, position: 3, topic: 'FAQ', permission_overwrites: [] }],
  roles: [{ id: 'rmod', name: 'Moderator', permissions: '1099511627776', position: 3, color: 1, hoist: true, mentionable: true }],
});

test('3 channel deletes in 60s: executor stripped, channels restored from the snapshot (category first), alert + owner DM once', async () => {
  const { eng, calls, names, tick } = setup({ snapshot: SNAP });
  assert.equal(await eng.handleAuditEntry(entry(AUDIT.CHANNEL_DELETE, EVIL, 'c2')), null);
  tick(10_000);
  assert.equal(await eng.handleAuditEntry(entry(AUDIT.CHANNEL_DELETE, EVIL, 'c1')), null);
  tick(10_000);
  const r = await eng.handleAuditEntry(entry(AUDIT.CHANNEL_DELETE, EVIL, 'cat1'));
  assert.ok(r && r.first);
  assert.equal(r.count, 3);
  assert.deepEqual(calls.filter((c) => c[0] === 'punish').map((c) => c[1]), [EVIL]);
  assert.deepEqual(calls.filter((c) => c[0] === 'restoreChannel').map((c) => c[1].id), ['cat1', 'c2', 'c1']);   // category first
  assert.equal(names().filter((n) => n === 'alert').length, 1);
  assert.match(JSON.stringify(alertEmbed(r)), /hit the limit: \*\*3\*\* channel deletes \(limit 3 in 60s\)/);
  // Quarantine: one more delete is undone at once, no second punish
  tick(5_000);
  const r2 = await eng.handleAuditEntry(entry(AUDIT.CHANNEL_DELETE, EVIL, 'c3'));
  assert.equal(r2.first, false);
  assert.equal(names().filter((n) => n === 'punish').length, 1);
  assert.equal(calls.filter((c) => c[0] === 'restoreChannel').length, 4);
});

test('below the threshold or outside the window: nothing happens', async () => {
  const { eng, names, tick } = setup({ snapshot: SNAP });
  await eng.handleAuditEntry(entry(AUDIT.CHANNEL_DELETE, MOD, 'c1'));
  tick(61_000);
  await eng.handleAuditEntry(entry(AUDIT.CHANNEL_DELETE, MOD, 'c2'));
  tick(61_000);
  await eng.handleAuditEntry(entry(AUDIT.CHANNEL_DELETE, MOD, 'c3'));
  assert.deepEqual(names(), []);
});

test('owner and the bot are always exempt and never acted on', async () => {
  const { eng, names } = setup({ snapshot: SNAP });
  for (let i = 0; i < 10; i++) {
    await eng.handleAuditEntry(entry(AUDIT.CHANNEL_DELETE, OWNER, 'c1'));
    await eng.handleAuditEntry(entry(AUDIT.ROLE_DELETE, BOT, 'rmod'));
    await eng.handleAuditEntry(entry(AUDIT.BOT_ADD, OWNER, '999'));
  }
  await eng.handleMessage({ authorId: OWNER, channelId: 'c2', id: 'm', everyone: true });
  await eng.handleMessage({ authorId: OWNER, channelId: 'c2', id: 'm2', everyone: true });
  assert.deepEqual(names(), []);
});

test('bot added by a non-owner: bot kicked, adder stripped (immediate)', async () => {
  const { eng, calls } = setup();
  const r = await eng.handleAuditEntry(entry(AUDIT.BOT_ADD, MOD, '4242'));
  assert.ok(r);
  assert.deepEqual(calls.find((c) => c[0] === 'kick').slice(0, 2), ['kick', '4242']);
  assert.ok(calls.some((c) => c[0] === 'punish' && c[1] === MOD));
});

test('permission escalation: Administrator added to a role is reverted at once; harmless edits ignored', async () => {
  const { eng, calls } = setup();
  assert.equal(await eng.handleAuditEntry(entry(AUDIT.ROLE_UPDATE, MOD, 'rx', [{ key: 'color', old: 1, new: 2 }])), null);
  assert.equal(await eng.handleAuditEntry(entry(AUDIT.ROLE_UPDATE, MOD, 'rx', [{ key: 'permissions', old: '0', new: String(1n << 10n) }])), null);
  const r = await eng.handleAuditEntry(entry(AUDIT.ROLE_UPDATE, MOD, 'rx', [{ key: 'permissions', old: '1024', new: String(1024n | 8n) }]));
  assert.ok(r);
  assert.deepEqual(calls.find((c) => c[0] === 'setRolePermissions').slice(1), ['rx', '1024']);
  assert.match(r.undone.join(' '), /removed Administrator/);
});

test('webhooks: 2 creates -> both deleted; earlier other actions of the executor are undone too', async () => {
  const { eng, calls } = setup();
  await eng.handleAuditEntry(entry(AUDIT.ROLE_CREATE, EVIL, 'newrole', [{ key: 'name', new: 'x' }, { key: 'permissions', new: '0' }]));
  await eng.handleAuditEntry(entry(AUDIT.WEBHOOK_CREATE, EVIL, 'wh1'));
  const r = await eng.handleAuditEntry(entry(AUDIT.WEBHOOK_CREATE, EVIL, 'wh2'));
  assert.ok(r);
  assert.deepEqual(calls.filter((c) => c[0] === 'deleteWebhook').map((c) => c[1]).sort(), ['wh1', 'wh2']);
  assert.deepEqual(calls.filter((c) => c[0] === 'deleteRole').map((c) => c[1]), ['newrole']);
});

test('mass bans are undone, mass message deletes counted by message count, dangerous role grants removed', async () => {
  const a = setup();
  for (const id of ['u1', 'u2', 'u3']) assert.equal(await a.eng.handleAuditEntry(entry(AUDIT.MEMBER_BAN_ADD, EVIL, id)), null);
  assert.ok(await a.eng.handleAuditEntry(entry(AUDIT.MEMBER_BAN_ADD, EVIL, 'u4')));
  assert.deepEqual(a.calls.filter((c) => c[0] === 'unban').map((c) => c[1]), ['u1', 'u2', 'u3', 'u4']);
  const b = setup();
  assert.equal(await b.eng.handleAuditEntry(entry(AUDIT.MESSAGE_BULK_DELETE, EVIL, 'c2', [], { count: 30 })), null);
  assert.ok(await b.eng.handleAuditEntry(entry(AUDIT.MESSAGE_DELETE, EVIL, 'u9', [], { count: 10 })));
  const c = setup();
  assert.equal(await c.eng.handleAuditEntry(entry(AUDIT.MEMBER_ROLE_UPDATE, EVIL, 'u1', [{ key: '$add', new: [{ id: 'plainRole' }] }])), null);
  assert.equal(await c.eng.handleAuditEntry(entry(AUDIT.MEMBER_ROLE_UPDATE, EVIL, 'u1', [{ key: '$add', new: [{ id: 'adminRole' }] }])), null);
  assert.ok(await c.eng.handleAuditEntry(entry(AUDIT.MEMBER_ROLE_UPDATE, EVIL, 'u2', [{ key: '$add', new: [{ id: 'adminRole' }] }])));
  assert.deepEqual(c.calls.filter((x) => x[0] === 'removeMemberRoles').map((x) => [x[1], x[2]]), [['u1', ['adminRole']], ['u2', ['adminRole']]]);
});

test('role deletes restore roles; vanity change alerts; guild settings reverted', async () => {
  const a = setup({ snapshot: SNAP });
  await a.eng.handleAuditEntry(entry(AUDIT.ROLE_DELETE, EVIL, 'rmod', [{ key: 'name', old: 'Moderator' }]));
  const r = await a.eng.handleAuditEntry(entry(AUDIT.ROLE_DELETE, EVIL, 'gone', [{ key: 'name', old: 'Ghost' }]));
  assert.deepEqual(a.calls.filter((c) => c[0] === 'restoreRole').map((c) => c[1].name), ['Moderator']);
  assert.match(r.undone.join('\n'), /Ghost deleted - not in the snapshot/);
  const b = setup();
  const v = await b.eng.handleAuditEntry(entry(AUDIT.GUILD_UPDATE, EVIL, 'g', [{ key: 'vanity_url_code', old: 'rgf21', new: 'scam' }, { key: 'name', old: 'RGF21', new: 'hacked' }]));
  assert.ok(v);
  assert.deepEqual(b.calls.find((c) => c[0] === 'revertGuild')[1], { name: 'RGF21' });
  assert.match(v.undone.join(' '), /vanity URL changed rgf21 -> scam/);
});

test('@everyone spam: user punished + messages deleted; webhook spam deletes the webhook', async () => {
  const a = setup();
  assert.equal(await a.eng.handleMessage({ authorId: EVIL, channelId: 'c2', id: 'm1', everyone: true }), null);
  assert.equal(await a.eng.handleMessage({ authorId: EVIL, channelId: 'c2', id: 'mx', everyone: false }), null);
  assert.ok(await a.eng.handleMessage({ authorId: EVIL, channelId: 'c2', id: 'm2', everyone: true }));
  assert.deepEqual(a.calls.filter((c) => c[0] === 'deleteMessages').map((c) => c[2][0]).sort(), ['m1', 'm2']);
  assert.ok(a.calls.some((c) => c[0] === 'punish'));
  const b = setup();
  await b.eng.handleMessage({ authorId: 'whuser', webhookId: 'wh9', channelId: 'c2', id: 'm1', everyone: true });
  const r = await b.eng.handleMessage({ authorId: 'whuser', webhookId: 'wh9', channelId: 'c2', id: 'm2', everyone: true });
  assert.ok(r.isWebhook);
  assert.ok(b.calls.some((c) => c[0] === 'deleteWebhook' && c[1] === 'wh9'));
  assert.ok(!b.calls.some((c) => c[0] === 'punish'));
});

test('snapshot persists in the DB and is not overwritten right after deletes', async () => {
  const { eng, db, tick } = setup({ snapshot: SNAP });
  assert.ok(JSON.parse(db.getKv('antinuke_snapshot')).channels.c1);
  await eng.handleAuditEntry(entry(AUDIT.CHANNEL_DELETE, MOD, 'c1'));
  assert.equal(eng.saveSnapshot(makeSnapshot({ channels: [], roles: [] })), false);
  assert.ok(eng.snapshot.channels.c1);
  tick(11 * 60_000);
  assert.equal(eng.saveSnapshot(makeSnapshot({ channels: [], roles: [] })), true);
});

test('classify ignores harmless entries; thresholds are fixed; channel names with emoji still match', () => {
  assert.equal(classify(entry(AUDIT.MEMBER_UPDATE, EVIL, 'u', [{ key: 'nick', old: 'a', new: 'b' }])), null);
  assert.equal(classify(entry(AUDIT.MEMBER_UPDATE, EVIL, 'u', [{ key: 'communication_disabled_until', old: null, new: '2030' }])).rule, 'timeout');
  assert.equal(ANTINUKE_DEFAULTS.rules.channelDelete.max, 3);
  assert.equal(ANTINUKE_DEFAULTS.rules.channelDelete.windowSec, 60);
  assert.ok(Object.isFrozen(ANTINUKE_DEFAULTS.rules));
  assert.equal(baseName('🧾・ticket-logs'), 'ticket-logs');
  assert.equal(baseName('🛡️・security-logs'), 'security-logs');
  assert.ok(isNamed({ name: '⭐・vouches' }, 'vouches'));
  assert.ok(!isNamed({ name: 'vouches-old' }, 'vouches'));
});
