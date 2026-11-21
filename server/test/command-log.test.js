import { test } from 'node:test';
import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import { commandLogOverwrites, redactSecrets, logValue, describeInteraction, interactionLine, packLines, createCommandLog, auditLine, antinukeLine } from '../src/command-log.js';

const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
const Events = { InteractionCreate: 'interactionCreate', GuildAuditLogEntryCreate: 'guildAuditLogEntryCreate' };

function fakeInteraction(over = {}) {
  const i = {
    type: 2, createdTimestamp: 1795000000000, user: { id: '111111111111111111' }, channelId: '222222222222222222',
    isAutocomplete: () => false, isChatInputCommand: () => false, isContextMenuCommand: () => false, isButton: () => false,
    isAnySelectMenu: () => false, isModalSubmit: () => false, replied: false, deferred: false,
    async reply() { this.replied = true; }, async deferReply() { this.deferred = true; },
    ...over,
  };
  return i;
}

test('command-log: secrets are redacted, ids and normal text stay', () => {
  const s = redactSecrets('token=abc.def mail me@x.com sk_live_ABCDEFGH123 key ABCDE-FGHIJ-KLMNO-PQRST CALIP1.eyJhIjoxfQ.c2ln user 1277359242138882191 MTIzNDU2Nzg5MDEyMzQ1Njc4OQ.GhIjKl.abcdefghijklmnopqrstuvwxyz12345 RGF21-AAAAbbbbCCCCdddd1234');
  for (const bad of ['abc.def', 'me@x.com', 'sk_live_ABC', 'ABCDE-FGHIJ', 'eyJhIjox', 'GhIjKl', 'AAAAbbbb']) assert.ok(!s.includes(bad), `${bad} leaked: ${s}`);
  assert.ok(s.includes('1277359242138882191'));
  assert.equal(logValue('a`b\nc'), "a'b c");
  assert.equal(logValue('ab '.repeat(100)).length, 100);
});

test('command-log: interactions are described (slash with subcommands and mentions, button, select, modal); autocomplete skipped', () => {
  const slash = fakeInteraction({
    isChatInputCommand: () => true, commandName: 'premiumadmin', command: { defaultMemberPermissions: { bitfield: 8n } },
    options: { data: [{ name: 'add', type: 1, options: [{ name: 'user', type: 6, value: '333333333333333333' }, { name: 'days', type: 4, value: 30 }, { name: 'note', type: 3, value: 'paid by me@x.com' }] }] },
  });
  const d = describeInteraction(slash);
  assert.equal(d.kind, 'staff slash');
  assert.equal(d.what, '/premiumadmin add user:<@333333333333333333> days:`30` note:`paid by <email>`');
  assert.equal(describeInteraction(fakeInteraction({ isButton: () => true, customId: 'ticket:open' })).what, '`ticket:open`');
  assert.match(describeInteraction(fakeInteraction({ isAnySelectMenu: () => true, customId: 'pick', values: ['a', 'b'] })).what, /`pick` = `a`, `b`/);
  const modal = describeInteraction(fakeInteraction({ isModalSubmit: () => true, customId: 'ticket:modal', fields: { fields: new Map([['issue', { value: 'my key is ABCDE-FGHIJ-KLMNO-PQRST' }]]) } }));
  assert.equal(modal.what, '`ticket:modal` issue:`my key is <key>`');
  assert.equal(describeInteraction(fakeInteraction({ isAutocomplete: () => true })), null);
  const line = interactionLine({ at: 1795000000000, userId: '1', kind: 'slash', what: '/status', channelId: '2', result: 'ok' });
  assert.equal(line, '✅ <t:1795000000:T> <@1> (`1`) slash /status · <#2> · **ok**');
});

test('command-log: lines are packed under 2000 chars', () => {
  const msgs = packLines(Array.from({ length: 100 }, (_, i) => `line ${i} ${'x'.repeat(80)}`));
  assert.ok(msgs.length > 1 && msgs.every((m) => m.length <= 1900));
  assert.equal(msgs.join('\n').split('\n').length, 100);
  assert.equal(packLines(['y'.repeat(5000)])[0].length, 1900);
});

test('command-log: results ok / error / no response, batched posts, retry, no channel = keep queuing', async () => {
  const client = new EventEmitter();
  const sent = [];
  let channel = null;
  let failNext = false;
  const log = createCommandLog({ getChannelId: () => channel, send: async (id, content) => { if (failNext) { failNext = false; throw new Error('503'); } sent.push({ id, content }); }, flushMs: 20, settleMs: 30, log: { warn() {}, error() {} } });
  const origError = console.error; const origWarn = console.warn;
  const quiet = []; console.error = (...a) => quiet.push(a);   // keep the test output clean; attach() wraps this one
  const detach = log.attach(client, Events);
  try {
    client.on(Events.InteractionCreate, async (i) => {
      if (i.customId === 'ok') return i.reply({ content: 'hi' });
      if (i.customId === 'boom') { await sleep(1); console.error('[command] failed:', new Error('x')); return i.reply({ content: 'Something went wrong' }); }
      // 'silent': never answers
    });
    for (const id of ['ok', 'boom', 'silent']) client.emit(Events.InteractionCreate, fakeInteraction({ isButton: () => true, customId: id }));
    client.emit(Events.InteractionCreate, fakeInteraction({ isAutocomplete: () => true }));
    await sleep(80);
    assert.equal(sent.length, 0, 'no channel yet: nothing sent');
    assert.equal(log.pending, 3);
    channel = 'C1'; failNext = true;
    await log.flush();                              // fails -> requeued
    assert.equal(log.pending, 3);
    await log.flush();
    assert.equal(sent.length, 1);
    const body = sent[0].content;
    assert.match(body, /✅ .*`ok`.*\*\*ok\*\*/);
    assert.match(body, /❌ .*`boom`.*\*\*error\*\*/);
    assert.match(body, /⚠️ .*`silent`.*\*\*no response\*\*/);
    log.event('bot started');
    log.antinuke({ executor: '9', label: 'bans', count: 4, max: 4, windowSec: 60, first: true, undone: ['unbanned <@1>'] });
    client.emit(Events.GuildAuditLogEntryCreate, { action: 22, executorId: '5', targetId: '6', changes: [], reason: 'spam token=abc' });
    await sleep(60);
    const last = sent.at(-1).content;
    assert.match(last, /🤖 .*bot started/);
    assert.match(last, /🛡️ .*anti-nuke: <@9>.*bans.*punished.*unbanned/);
    assert.match(last, /📋 .*audit: <@5> member banned <@6> · reason: `spam token=<redacted>`/);
    assert.equal(sent.every((s) => s.id === 'C1'), true);
  } finally { console.error = origError; console.warn = origWarn; detach(); log.stop(); }
});

test('command-log: audit lines for roles/channels; unknown actions ignored', () => {
  assert.match(auditLine({ action: 25, executorId: '1', targetId: '2', changes: [{ key: '$add', new: [{ id: '3' }] }] }, 0), /member roles changed <@2> \(\+<@&3>\)/);
  assert.match(auditLine({ action: 31, executorId: '1', targetId: '4', changes: [{ key: 'permissions', old: '0', new: '8' }] }, 0), /role changed <@&4> \(permissions `0`→`8`\)/);
  assert.match(auditLine({ action: 12, executorId: '1', targetId: '5' }, 0), /channel deleted <#5>/);
  assert.equal(auditLine({ action: 9999, executorId: '1' }), null);
  assert.match(antinukeLine({ executor: 'w1', isWebhook: true, label: 'x', count: 1, max: 1, windowSec: 60, undone: [] }, 0), /webhook `w1`/);
});

test('command-log channel: everyone and every role denied, only owner + bot allowed', () => {
  const o = commandLogOverwrites({ guildId: 'G', ownerId: 'O', botId: 'B', roleIds: ['G', 'R1', 'R2'] });
  const View = String(1n << 10n);
  assert.deepEqual(o.filter((x) => x.type === 0).map((x) => [x.id, x.deny, x.allow]), [['G', View, '0'], ['R1', View, '0'], ['R2', View, '0']]);
  const members = o.filter((x) => x.type === 1);
  assert.deepEqual(members.map((x) => x.id), ['O', 'B']);
  assert.ok(members.every((x) => (BigInt(x.allow) & (1n << 10n)) !== 0n && x.deny === '0'));
  assert.equal(BigInt(members[0].allow) & (1n << 11n), 0n, 'owner overwrite does not need Send');
  assert.notEqual(BigInt(members[1].allow) & (1n << 11n), 0n, 'bot can send');
});
