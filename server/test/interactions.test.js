import test from 'node:test';
import assert from 'node:assert/strict';
import { instrumentInteraction, isGoneInteraction, logHandlerError } from '../src/interactions.js';
import { createSupportHandlers, IDS } from '../src/tickets.js';
import { openDb } from '../src/db.js';

const fakeLog = () => { const l = { lines: [], log: (m) => l.lines.push(['log', m]), warn: (m) => l.lines.push(['warn', m]), error: (m) => l.lines.push(['error', m]) }; return l; };

test('first ack is timed once; later calls pass through', async () => {
  const log = fakeLog();
  let t = 1000;
  const i = { createdTimestamp: 400, customId: 'x', calls: 0, deferReply: async () => { t += 50; i.calls++; }, editReply: async () => {}, followUp: async () => {} };
  instrumentInteraction(i, { log, now: () => t });
  await i.deferReply();
  await i.deferReply();
  assert.equal(i.calls, 2);
  assert.equal(log.lines.length, 1);
  assert.match(log.lines[0][1], /\[ack\] x deferReply total=650ms \(gateway=600ms handler=0ms request=50ms\)/);
  assert.equal(log.lines[0][0], 'log');
});

test('slow or failed acks are warnings', async () => {
  const log = fakeLog();
  const i = { createdTimestamp: 0, customId: 'y', reply: async () => { throw Object.assign(new Error('Unknown interaction'), { code: 10062 }); } };
  instrumentInteraction(i, { log, now: () => 5000 });
  await assert.rejects(i.reply({}));
  assert.equal(log.lines[0][0], 'warn');
  assert.match(log.lines[0][1], /FAILED after 5000ms: 10062/);
});

test('10062 / 40060 are logged as one line, not a stack', () => {
  assert.ok(isGoneInteraction({ code: 10062 }));
  assert.ok(isGoneInteraction({ code: 40060 }));
  assert.ok(!isGoneInteraction({ code: 50013 }));
  const log = fakeLog();
  logHandlerError(log, '[x] failed', { code: 10062 });
  assert.equal(log.lines[0][0], 'warn');
});

test('open-ticket button shows the modal with no REST call before it', async () => {
  const db = openDb(':memory:');
  const h = createSupportHandlers({ db, config: { guildId: 'g' } });
  const t = db.createTicket({ user_id: 'u1', username: 'one', category: 'other' }, Date.now());
  db.setTicketChannel(t.id, 'gone');                     // channel no longer exists (not in cache)
  const guild = { id: 'g', roles: { cache: { get: () => null, find: () => null } },
    channels: { cache: { get: () => undefined, find: () => undefined }, fetch: async () => { throw new Error('REST call before modal'); } } };
  const i = { guild, guildId: 'g', user: { id: 'u1', username: 'one' }, customId: IDS.openPrefix + 'support',
    inGuild: () => true, isButton: () => true, isModalSubmit: () => false, isChatInputCommand: () => false,
    reply: async () => { throw new Error('should show modal'); }, showModal: async (m) => { i.modal = m; } };
  await h.onInteraction(i);
  assert.ok(i.modal);
  assert.ok(!db.openTicketFor('u1'), 'stale ticket closed');
});
