import test from 'node:test';
import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import { openDb } from '../src/db.js';
import { ensureVouchTable, judgeVouch, recordVouch, fmtLeft, noticeText, registerVouches, VOUCH_WINDOW_MS } from '../src/vouches.js';

const H = 60 * 60 * 1000;

test('vouches: one per 24 h, staff and bots exempt, links and mentions removed', () => {
  const db = openDb(':memory:'); ensureVouchTable(db.raw); ensureVouchTable(db.raw);   // idempotent
  const t0 = 1_800_000_000_000;
  assert.deepEqual(judgeVouch(db.raw, { authorId: 'u1', content: 'Great app, +40 fps' }, t0), { action: 'accept' });
  recordVouch(db.raw, 'u1', 'm1', t0);
  const second = judgeVouch(db.raw, { authorId: 'u1', content: 'again' }, t0 + 5 * H);
  assert.equal(second.action, 'delete'); assert.equal(second.reason, 'cooldown'); assert.equal(second.left, 19 * H);
  assert.match(noticeText(second), /one vouch per day.*19 h/);
  assert.equal(judgeVouch(db.raw, { authorId: 'u1', content: 'next day' }, t0 + VOUCH_WINDOW_MS).action, 'accept');
  assert.equal(judgeVouch(db.raw, { authorId: 'u1', isStaff: true, content: 'staff' }, t0 + H).action, 'ignore');
  assert.equal(judgeVouch(db.raw, { authorId: 'b', isBot: true }, t0).action, 'ignore');
  assert.equal(judgeVouch(db.raw, { authorId: 'u2', content: 'get it at https://evil.example' }, t0).reason, 'link');
  assert.equal(judgeVouch(db.raw, { authorId: 'u2', content: 'join discord.gg/abc' }, t0).reason, 'link');
  assert.equal(judgeVouch(db.raw, { authorId: 'u2', content: 'thanks', mentions: 1 }, t0).reason, 'mention');
  recordVouch(db.raw, 'u1', 'm2', t0 + VOUCH_WINDOW_MS);
  assert.equal(db.raw.prepare('SELECT count FROM vouches WHERE user_id = ?').get('u1').count, 2);
  assert.equal(fmtLeft(90 * 60 * 1000), '1 h 30 min'); assert.equal(fmtLeft(30 * 1000), '1 min');
});

test('vouches: messageCreate deletes the second vouch and DMs the time left', async () => {
  const db = openDb(':memory:');
  const client = new EventEmitter();
  registerVouches({ client, db, config: { guildId: 'g1' }, Events: { MessageCreate: 'messageCreate' } });
  const sent = []; let deleted = 0;
  const mk = (id, content) => ({
    id, content, guild: { id: 'g1' }, channel: { name: 'vouches', send: async () => null },
    author: { id: 'u9', bot: false, send: async (t) => { sent.push(t); } },
    member: { permissions: { has: () => false }, roles: { cache: { some: () => false } } },
    mentions: { users: { filter: () => ({ size: 0 }) }, roles: { size: 0 }, everyone: false },
    delete: async () => { deleted++; },
  });
  client.emit('messageCreate', mk('a', 'Love it')); await new Promise((r) => setTimeout(r, 10));
  assert.equal(deleted, 0);
  client.emit('messageCreate', mk('b', 'Love it again')); await new Promise((r) => setTimeout(r, 10));
  assert.equal(deleted, 1); assert.match(sent[0], /one vouch per day/);
  const other = mk('c', 'hi'); other.channel = { name: 'general' };
  client.emit('messageCreate', other); await new Promise((r) => setTimeout(r, 10));
  assert.equal(deleted, 1);
});
