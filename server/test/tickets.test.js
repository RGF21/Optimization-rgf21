import { test } from 'node:test';
import assert from 'node:assert/strict';
import { PermissionFlagsBits as PF, ChannelType } from 'discord.js';
import { openDb } from '../src/db.js';
import {
  ticketChannelName, ticketOverwrites, isStaff, canClose, formatTranscript, createSupportHandlers, IDS, CATEGORIES,
  openTicketComponents, ticketCommandDefinition, ticketModal, parseTicketFields,
} from '../src/tickets.js';
import { commandDefinitions } from '../src/commands.js';

const NOW = Date.UTC(2026, 10, 17, 15, 0, 0);
const perms = (...flags) => ({ has: (f) => flags.includes(f) });

test('ticket channel names are Discord-safe and numbered', () => {
  assert.equal(ticketChannelName('cxli__21', 1), 'ticket-cxli__21-1');
  assert.equal(ticketChannelName('Some.User Name!!', 3), 'ticket-some-user-name-3');
  assert.equal(ticketChannelName('', 2), 'ticket-user-2');
  assert.equal(ticketChannelName('ÉLODIE', 1), 'ticket-elodie-1');
  assert.ok(ticketChannelName('x'.repeat(300), 12).length <= 100);
  assert.equal(ticketChannelName('cxli__21', 1, 'bug'), 'bug-cxli__21');
  assert.equal(ticketChannelName('Some.User Name!!', 2, 'bug'), 'bug-some-user-name-2');
  assert.equal(ticketChannelName('ÉLODIE', 1, 'bug'), 'bug-elodie');
});

test('ticket overwrites: hidden from everyone, visible to user, staff and bot', () => {
  const ow = ticketOverwrites({ everyoneId: 'g', userId: 'u', botId: 'b', modRoleId: 'm', adminRoleId: 'a' });
  const by = Object.fromEntries(ow.map((o) => [o.id, o]));
  assert.deepEqual(by.g.deny, [PF.ViewChannel]);
  assert.ok(by.u.allow.includes(PF.ViewChannel) && by.u.allow.includes(PF.SendMessages) && !by.u.allow.includes(PF.ManageMessages));
  assert.ok(by.m.allow.includes(PF.ManageMessages) && by.a.allow.includes(PF.ViewChannel));
  assert.ok(by.b.allow.includes(PF.ManageChannels));
  assert.equal(ticketOverwrites({ everyoneId: 'g', userId: 'u', botId: 'b' }).length, 3);
});

test('staff check and who may close', () => {
  const roles = { modRoleId: 'm', adminRoleId: 'a' };
  assert.equal(isStaff({ roleIds: ['m'] }, roles), true);
  assert.equal(isStaff({ roleIds: ['a'] }, roles), true);
  assert.equal(isStaff({ roleIds: ['x'], permissions: perms() }, roles), false);
  assert.equal(isStaff({ roleIds: [], permissions: perms(PF.Administrator) }, roles), true);
  const t = { user_id: 'u1' };
  assert.equal(canClose(t, { id: 'u1', roleIds: [] }, roles), true);
  assert.equal(canClose(t, { id: 'u2', roleIds: [] }, roles), false);
  assert.equal(canClose(t, { id: 'u2', roleIds: ['m'] }, roles), true);
});

test('db: one open ticket per user, close only once, claim', () => {
  const db = openDb(':memory:');
  const t = db.createTicket({ user_id: 'u1', username: 'one', category: 'support', subject: 's', description: 'd' }, NOW);
  assert.equal(t.status, 'open');
  assert.equal(db.createTicket({ user_id: 'u1', category: 'bug' }, NOW), null, 'second open ticket refused');
  assert.ok(db.createTicket({ user_id: 'u2', category: 'bug' }, NOW), 'other users unaffected');
  db.setTicketChannel(t.id, 'c1');
  assert.equal(db.ticketByChannel('c1').id, t.id);
  assert.equal(db.claimTicket(t.id, 'mod'), true);
  assert.equal(db.closeTicket(t.id, { by: 'mod', now: NOW + 1 }), true);
  assert.equal(db.closeTicket(t.id, { by: 'mod' }), false, 'double close is a no-op');
  assert.equal(db.openTicketFor('u1'), undefined);
  const t2 = db.createTicket({ user_id: 'u1', category: 'other' }, NOW + 2);
  assert.ok(t2, 'can open a new one after closing');
  assert.equal(db.ticketCountFor('u1'), 2);
});

test('transcript is plain text with header, messages, embeds and files', () => {
  const ticket = { id: 7, user_id: 'u1', username: 'one', category: 'billing', subject: 'Refund', claimed_by: 'mod', created_at: NOW, closed_at: NOW + 60000, close_reason: 'solved' };
  const txt = formatTranscript(ticket, [
    { createdTimestamp: NOW, author: { username: 'Cali Premium', bot: true }, content: '<@u1>', embeds: [{ title: 'Ticket', fields: [{ name: 'Subject', value: 'Refund' }] }], attachments: [] },
    { createdTimestamp: NOW + 1000, author: { username: 'one' }, content: 'hello', embeds: [], attachments: [{ name: 'shot.png', url: 'https://cdn/x.png' }] },
  ], { closedBy: 'mod' });
  assert.match(txt, /ticket #7 \(Premium \/ Billing\)/);
  assert.match(txt, /Closed by: mod at 2026-11-17 15:01 UTC - reason: solved/);
  assert.match(txt, /\[2026-11-17 15:00 UTC\] Cali Premium \[bot\]: <@u1>\n {4}\[embed\] Ticket \| Subject: Refund/);
  assert.match(txt, /one: hello\n {4}\[file\] shot\.png https:\/\/cdn\/x\.png/);
});

test('components use fixed custom_ids (survive restarts) and /ticket is registered', () => {
  const ids = openTicketComponents()[0].toJSON().components.map((c) => c.custom_id);
  assert.deepEqual(ids, Object.keys(CATEGORIES).map((k) => IDS.openPrefix + k));
  const def = ticketCommandDefinition().toJSON();
  assert.deepEqual(def.options.map((o) => o.name), ['close', 'add']);
  assert.ok(commandDefinitions({ paymentMode: 'subscription', enablePortal: true }).some((c) => c.name === 'ticket'));
});

// ---- handler tests with a fake Discord ----
function fakeGuild({ channels = [] } = {}) {
  const coll = (arr) => ({ get: (id) => arr.find((x) => x.id === id), find: (fn) => arr.find(fn) });
  const roles = [{ id: 'mem', name: 'Member' }, { id: 'mod', name: 'Moderator' }, { id: 'adm', name: 'Admin' }];
  const chans = [{ id: 'cat', name: 'TICKETS', type: ChannelType.GuildCategory }, ...channels];
  const created = [];
  const member = { roles: { cache: new Map(), add: async (id) => member.roles.cache.set(id, true) } };
  return {
    id: 'g', name: 'RGF21', member, created,
    roles: { cache: coll(roles) },
    channels: {
      cache: coll(chans),
      fetch: async (id) => chans.find((c) => c.id === id) || null,
      create: async (o) => { const ch = { id: `ch${created.length + 1}`, ...o, sent: [], send: async (m) => ch.sent.push(m) }; created.push(ch); chans.push(ch); return ch; },
    },
    members: { fetch: async () => member },
  };
}
function fakeInteraction(guild, extra) {
  const i = {
    guild, guildId: 'g', user: { id: 'u1', username: 'one' }, client: { user: { id: 'bot' } }, member: { roles: { cache: new Map() } },
    inGuild: () => true, isButton: () => false, isModalSubmit: () => false, isChatInputCommand: () => false,
    replies: [], reply: async (m) => i.replies.push(m), deferReply: async () => { i.deferred = true; }, editReply: async (m) => i.replies.push(m),
    showModal: async (m) => { i.modal = m; }, ...extra,
  };
  return i;
}

test('Accept rules gives the Member role with an ephemeral welcome', async () => {
  const db = openDb(':memory:');
  const h = createSupportHandlers({ db, config: { guildId: 'g' } });
  const guild = fakeGuild();
  const i = fakeInteraction(guild, { isButton: () => true, customId: IDS.accept });
  await h.onInteraction(i);
  assert.ok(guild.member.roles.cache.has('mem'));
  assert.equal(i.replies.at(-1).content, 'Welcome! You now have access.');
});

test('modal submit creates a private ticket channel, pings user + Moderator, limit 1 open', async () => {
  const db = openDb(':memory:');
  const h = createSupportHandlers({ db, config: { guildId: 'g' }, now: () => NOW });
  const guild = fakeGuild();
  const fields = { getTextInputValue: (k) => (k === 'subject' ? 'Cannot apply' : 'It fails when I click apply') };
  const i = fakeInteraction(guild, { isModalSubmit: () => true, customId: IDS.modalPrefix + 'support', fields });
  await h.onInteraction(i);
  assert.equal(guild.created.length, 1);
  const ch = guild.created[0];
  assert.equal(ch.name, 'ticket-one-1');
  assert.equal(ch.parent, 'cat');
  assert.ok(ch.permissionOverwrites.some((o) => o.id === 'g' && o.deny.includes(PF.ViewChannel)));
  assert.deepEqual(ch.sent[0].allowedMentions, { users: ['u1'], roles: ['mod'] });
  assert.equal(ch.sent[0].content, '<@u1> <@&mod>');
  assert.deepEqual(ch.sent[0].components[0].toJSON().components.map((c) => c.custom_id), [IDS.claim, IDS.close]);
  assert.equal(db.openTicketFor('u1').channel_id, 'ch1');
  // Second attempt: the button refuses before showing the modal
  const again = fakeInteraction(guild, { isButton: () => true, customId: IDS.openPrefix + 'bug' });
  await h.onInteraction(again);
  assert.equal(again.modal, undefined);
  assert.match(again.replies.at(-1).content, /already have an open ticket: <#ch1>/);
  // Channel deleted by hand -> user can open again
  h.onChannelDelete({ id: 'ch1' });
  const third = fakeInteraction(guild, { isButton: () => true, customId: IDS.openPrefix + 'bug' });
  await h.onInteraction(third);
  assert.ok(third.modal, 'modal shown after the old ticket was closed');
});

test('non-staff cannot claim; owner can ask to close', async () => {
  const db = openDb(':memory:');
  const t = db.createTicket({ user_id: 'u1', username: 'one', category: 'other' }, NOW);
  db.setTicketChannel(t.id, 'c9');
  const h = createSupportHandlers({ db, config: { guildId: 'g' } });
  const guild = fakeGuild();
  const claim = fakeInteraction(guild, { isButton: () => true, customId: IDS.claim, channelId: 'c9', user: { id: 'u2', username: 'two' } });
  await h.onInteraction(claim);
  assert.match(claim.replies.at(-1).content, /Only staff/);
  const close = fakeInteraction(guild, { isButton: () => true, customId: IDS.close, channelId: 'c9' });
  await h.onInteraction(close);
  assert.deepEqual(close.replies.at(-1).components[0].toJSON().components.map((c) => c.custom_id), [IDS.closeYes, IDS.closeNo]);
});

test('Report a bug button shows the bug-specific modal with no REST call first', async () => {
  const db = openDb(':memory:');
  const h = createSupportHandlers({ db, config: { guildId: 'g' } });
  const guild = fakeGuild();
  guild.channels.fetch = async () => { throw new Error('REST call before modal'); };
  const i = fakeInteraction(guild, { isButton: () => true, customId: IDS.openPrefix + 'bug' });
  await h.onInteraction(i);
  assert.ok(i.modal);
  assert.equal(i.modal.data.custom_id, IDS.modalPrefix + 'bug');
  assert.equal(i.modal.data.title, 'Report a bug');
  const ids = i.modal.components.map((r) => r.components[0].data.custom_id);
  assert.deepEqual(ids, ['what', 'steps', 'app', 'windows']);
});

test('bug modal submit creates a private bug-username ticket with structured fields', async () => {
  const db = openDb(':memory:');
  const h = createSupportHandlers({ db, config: { guildId: 'g' }, now: () => NOW });
  const guild = fakeGuild();
  const values = { what: 'The Apply button did nothing after I toggled a tweak.', steps: '1. Open NVIDIA\n2. Toggle', app: '4.2.2', windows: 'Windows 11 24H2' };
  const fields = { getTextInputValue: (k) => values[k] };
  const i = fakeInteraction(guild, { isModalSubmit: () => true, customId: IDS.modalPrefix + 'bug', fields });
  await h.onInteraction(i);
  assert.equal(guild.created.length, 1);
  assert.equal(guild.created[0].name, 'bug-one');
  assert.equal(guild.created[0].parent, 'cat');
  const emb = guild.created[0].sent[0].embeds[0];
  assert.equal(emb.fields.find((f) => f.name === 'What happened').value, values.what);
  assert.equal(emb.fields.find((f) => f.name === 'App version').value, '4.2.2');
  assert.equal(emb.fields.find((f) => f.name === 'Windows').value, 'Windows 11 24H2');
  assert.equal(db.openTicketFor('u1').category, 'bug');
  const parsed = parseTicketFields({ fields }, 'bug');
  assert.match(parsed.description, /App version:\*\* 4\.2\.2/);
  assert.match(parsed.description, /Windows:\*\* Windows 11 24H2/);
  assert.ok(!parsed.description.includes('Secret Low Latency'));
  assert.equal(ticketModal('support').data.title, 'Support ticket');
  assert.equal(openTicketComponents()[0].components.find((b) => b.data.custom_id === IDS.openPrefix + 'bug').data.label, 'Report a bug');
});

// ---------- close DM to the ticket opener ----------
import { ticketClosedDm, luxTime } from '../src/tickets.js';

function closeSetup({ dmError = null, category = 'support' } = {}) {
  const db = openDb(':memory:');
  const t = db.createTicket({ user_id: 'u1', username: 'one', category, subject: 'Cannot apply' }, NOW);
  db.setTicketChannel(t.id, 'c9');
  const logs = { id: 'logs', name: 'ticket-logs', type: ChannelType.GuildText, sent: [], send: async (m) => { logs.sent.push(m); return {}; } };
  const open = { id: 'oat', name: 'open-a-ticket', type: ChannelType.GuildText };
  const msgs = new Map([['m1', { createdTimestamp: NOW, author: { username: 'one' }, content: 'help pls', embeds: [], attachments: new Map() }]]);
  const tch = { id: 'c9', name: category === 'bug' ? 'bug-one' : 'ticket-one-1', type: ChannelType.GuildText, sent: [], send: async (m) => tch.sent.push(m),
    messages: { fetch: async () => Object.assign(msgs, { last: () => msgs.get('m1') }) }, permissionOverwrites: { edit: async () => {} }, delete: async () => { tch.deleted = true; } };
  const guild = fakeGuild({ channels: [logs, open, tch] });
  const dms = [];
  guild.client = { users: { fetch: async (id) => ({ id, bot: false, send: async (m) => { if (dmError) throw dmError; dms.push(m); } }) } };
  const h = createSupportHandlers({ db, config: { guildId: 'g' }, now: () => NOW, deleteDelayMs: 0, log: { error() {}, warn() {}, log() {} } });
  return { db, t, logs, tch, guild, dms, h };
}
const staffI = (guild, extra) => fakeInteraction(guild, { channelId: 'c9', channel: guild.channels.cache.get('c9'), user: { id: 's1', username: 'modguy' },
  memberPermissions: perms(PF.ManageChannels), update: async () => {}, ...extra });

test('close DM: Close button -> one RGF21 DM with type, closer, Luxembourg time, transcript and #open-a-ticket link', async () => {
  const { db, t, tch, guild, dms, h, logs } = closeSetup();
  await h.onInteraction(staffI(guild, { isButton: () => true, customId: IDS.closeYes }));
  assert.equal(dms.length, 1);
  const e = dms[0].embeds[0];
  const txt = JSON.stringify(e);
  assert.match(e.title, /Your ticket #1 was closed/);
  for (const x of ['ticket-one-1', 'Support - Support', 'modguy', '17 Nov 2026', 'Luxembourg time', 'Need more help? Open a new ticket in [#open-a-ticket](https://discord.com/channels/g/oat)', 'Attached']) assert.ok(txt.includes(x), x);
  assert.equal(e.fields.find((f) => f.name === 'Closed at').value, '17 Nov 2026, 16:00 (Luxembourg time)');   // 15:00 UTC = 16:00 CET
  assert.equal(dms[0].files.length, 1);
  assert.match(dms[0].files[0].attachment.toString(), /help pls/);
  assert.equal(logs.sent.length, 1);                                               // only the transcript log, no DM-failure note
  // a second click / the channel-delete event / a retry never DMs again
  await h.onInteraction(staffI(guild, { isButton: () => true, customId: IDS.closeYes }));
  h.onChannelDelete({ ...tch, guild });
  assert.equal(await h.dmCloser(guild, db.ticketById(t.id), { channelName: 'x' }), false);
  assert.equal(dms.length, 1);
  assert.ok(db.ticketById(t.id).closed_dm_at);
});

test('close DM: /ticket close keeps the reason; the opener closing their own bug ticket sees "You"', async () => {
  const a = closeSetup();
  await a.h.onInteraction(staffI(a.guild, { isChatInputCommand: () => true, commandName: 'ticket', options: { getSubcommand: () => 'close', getString: () => 'Fixed in 4.4.0' } }));
  const e = a.dms[0].embeds[0];
  assert.equal(e.fields.find((f) => f.name === 'Reason').value, 'Fixed in 4.4.0');
  const b = closeSetup({ category: 'bug' });
  await b.h.onInteraction(fakeInteraction(b.guild, { channelId: 'c9', channel: b.guild.channels.cache.get('c9'), isButton: () => true, customId: IDS.closeYes, update: async () => {} }));
  const eb = b.dms[0].embeds[0];
  assert.equal(eb.fields.find((f) => f.name === 'Closed by').value, 'You');
  assert.equal(eb.fields.find((f) => f.name === 'Type').value, 'Bug report');
  assert.ok(!eb.fields.some((f) => f.name === 'Reason'));
});

test('close DM: DMs closed -> noted in #ticket-logs, nothing thrown; channel deleted by hand -> DM without transcript', async () => {
  const err = Object.assign(new Error('Cannot send messages to this user'), { code: 50007 });
  const a = closeSetup({ dmError: err });
  await a.h.onInteraction(staffI(a.guild, { isButton: () => true, customId: IDS.closeYes }));
  assert.equal(a.dms.length, 0);
  assert.match(a.logs.sent.at(-1).content, /Couldn't DM <@u1> \(one\) that ticket #1 was closed: their DMs are closed/);
  assert.deepEqual(a.logs.sent.at(-1).allowedMentions, { parse: [] });
  const b = closeSetup();
  await b.h.onChannelDelete({ ...b.tch, guild: b.guild });
  assert.equal(b.db.ticketById(b.t.id).status, 'closed');
  assert.equal(b.dms.length, 1);
  assert.equal(b.dms[0].files.length, 0);
  assert.equal(b.dms[0].embeds[0].fields.find((f) => f.name === 'Closed by').value, 'Staff (channel deleted)');
});

test('close DM embed without an #open-a-ticket channel still has the help line', () => {
  const e = ticketClosedDm({ ticket: { id: 3, user_id: 'u', category: 'billing' }, channelName: 'ticket-x-1', closedBy: 'mod', at: NOW, hasTranscript: false });
  assert.match(JSON.stringify(e), /Need more help\? Open a new ticket in #open-a-ticket\./);
  assert.match(luxTime(Date.UTC(2026, 6, 1, 10, 0)), /12:00 \(Luxembourg time\)/);           // summer time
});
