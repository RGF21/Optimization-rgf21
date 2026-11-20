// Rules gate ("Accept rules" button) + support tickets (#open-a-ticket buttons -> modal -> private channel).
// All custom_ids are fixed strings, so the buttons keep working after a restart: state lives in SQLite.
import {
  ActionRowBuilder, ButtonBuilder, ButtonStyle, ModalBuilder, TextInputBuilder, TextInputStyle,
  MessageFlags, PermissionFlagsBits as PF, ChannelType, AttachmentBuilder, SlashCommandBuilder,
} from 'discord.js';
import { logHandlerError, isGoneInteraction } from './interactions.js';
import { baseName, isNamed } from './channel-names.js';

export const IDS = {
  accept: 'rules:accept',
  openPrefix: 'ticket:open:',
  modalPrefix: 'ticket:modal:',
  claim: 'ticket:claim',
  close: 'ticket:close',
  closeYes: 'ticket:close:yes',
  closeNo: 'ticket:close:no',
};

export const CATEGORIES = {
  support: { label: 'Support', emoji: '🛠️', style: ButtonStyle.Primary, hint: 'Help with installing or using RGF21' },
  billing: { label: 'Premium / Billing', emoji: '💳', style: ButtonStyle.Success, hint: 'Payments, subscription, PC lock, refunds' },
  bug: { label: 'Report a bug', emoji: '🐞', style: ButtonStyle.Danger, hint: 'Something is broken in the app' },
  other: { label: 'Other', emoji: '💬', style: ButtonStyle.Secondary, hint: 'Anything else' },
};

export const TICKET_CATEGORY_NAME = 'TICKETS';
export const TICKET_LOG_CHANNEL = 'ticket-logs';
export const OPEN_TICKET_CHANNEL = 'open-a-ticket';
const CRIMSON = 0xE0192B;

// ---------- pure helpers (tested) ----------

/** ticket-<username>-<n>, lowercase, only characters Discord keeps in channel names. */
export function ticketChannelName(username, n, category = '') {
  const u = String(username || 'user').normalize('NFKD').replace(/[\u0300-\u036f]/g, '').toLowerCase().replace(/[^a-z0-9_-]+/g, '-')
    .replace(/-{2,}/g, '-').replace(/^[-_]+|[-_]+$/g, '').slice(0, 80) || 'user';
  const prefix = category === 'bug' ? 'bug' : 'ticket';
  const name = category === 'bug' && Number(n) <= 1 ? `${prefix}-${u}` : `${prefix}-${u}-${n}`;
  return name.slice(0, 100);
}

/** Permission overwrites for a new ticket channel: only the user, Moderator, Admin and the bot can see it. */
export function ticketOverwrites({ everyoneId, userId, botId, modRoleId, adminRoleId }) {
  const user = [PF.ViewChannel, PF.SendMessages, PF.ReadMessageHistory, PF.AttachFiles, PF.EmbedLinks];
  const staff = [...user, PF.ManageMessages];
  const out = [
    { id: everyoneId, deny: [PF.ViewChannel] },
    { id: userId, type: 1, allow: user },
    { id: botId, type: 1, allow: [...staff, PF.ManageChannels] },
  ];
  if (modRoleId) out.push({ id: modRoleId, type: 0, allow: staff });
  if (adminRoleId) out.push({ id: adminRoleId, type: 0, allow: staff });
  return out;
}

/** Staff = Administrator / Manage Channels, or the Moderator or Admin role. */
export function isStaff({ roleIds = [], permissions }, { modRoleId, adminRoleId } = {}) {
  if (permissions?.has?.(PF.Administrator) || permissions?.has?.(PF.ManageChannels)) return true;
  const set = new Set(roleIds);
  return (!!modRoleId && set.has(modRoleId)) || (!!adminRoleId && set.has(adminRoleId));
}

export const canClose = (ticket, member, roles) => !!ticket && (ticket.user_id === member.id || isStaff(member, roles));

const iso = (ms) => new Date(ms).toISOString().replace('T', ' ').slice(0, 16) + ' UTC';

/** Plain-text transcript. `messages` must be oldest first. */
export function formatTranscript(ticket, messages, { guildName = 'RGF21', closedBy = '', now = Date.now() } = {}) {
  const cat = CATEGORIES[ticket.category]?.label || ticket.category;
  const head = [
    `${guildName} - ticket #${ticket.id} (${cat})`,
    `Opened by: ${ticket.username || '?'} (${ticket.user_id}) at ${iso(ticket.created_at)}`,
    `Subject: ${ticket.subject || '-'}`,
    `Claimed by: ${ticket.claimed_by || '-'}`,
    `Closed by: ${closedBy || ticket.closed_by || '-'} at ${iso(ticket.closed_at || now)}${ticket.close_reason ? ` - reason: ${ticket.close_reason}` : ''}`,
    `Messages: ${messages.length}`,
    '-'.repeat(60),
  ];
  const lines = messages.map((m) => {
    const who = `${m.author?.username || 'unknown'}${m.author?.bot ? ' [bot]' : ''}`;
    const parts = [];
    if (m.content) parts.push(m.content);
    for (const e of m.embeds || []) {
      const t = [e.title, e.description, ...(e.fields || []).map((f) => `${f.name}: ${f.value}`)].filter(Boolean).join(' | ');
      if (t) parts.push(`[embed] ${t}`);
    }
    for (const a of m.attachments || []) parts.push(`[file] ${a.name} ${a.url}`);
    return `[${iso(m.createdTimestamp)}] ${who}: ${parts.join('\n    ') || '(no text)'}`;
  });
  return [...head, ...lines, ''].join('\n');
}

/** Close time in the server's time zone, e.g. "18 Nov 2026, 11:45 (Luxembourg time)". */
export function luxTime(ms) {
  const s = new Intl.DateTimeFormat('en-GB', { timeZone: 'Europe/Luxembourg', day: 'numeric', month: 'short', year: 'numeric', hour: '2-digit', minute: '2-digit', hour12: false }).format(new Date(ms));
  return `${s} (Luxembourg time)`;
}

/** The DM embed sent to the ticket opener when the ticket is closed. */
export function ticketClosedDm({ ticket, channelName, closedBy, closedById, reason, at, hasTranscript, openTicketUrl }) {
  const c = CATEGORIES[ticket.category];
  const type = ticket.category === 'bug' ? 'Bug report' : `Support - ${c?.label || ticket.category}`;
  const by = closedById && closedById === ticket.user_id ? 'You' : (closedBy || 'Staff');
  const help = `Need more help? Open a new ticket in ${openTicketUrl ? `[#${OPEN_TICKET_CHANNEL}](${openTicketUrl})` : `#${OPEN_TICKET_CHANNEL}`}.`;
  return {
    color: CRIMSON,
    author: { name: 'RGF21 Support' },
    title: `🔒 Your ticket #${ticket.id} was closed`,
    description: `Your ${ticket.category === 'bug' ? 'bug report' : 'support ticket'} **${channelName || `#${ticket.id}`}** in the RGF21 server is closed.`,
    fields: [
      { name: 'Ticket', value: `${channelName || '-'} (#${ticket.id})`, inline: true },
      { name: 'Type', value: type, inline: true },
      { name: 'Closed by', value: by, inline: true },
      { name: 'Closed at', value: luxTime(at) },
      ...(ticket.subject ? [{ name: 'Subject', value: String(ticket.subject).slice(0, 1024) }] : []),
      ...(reason ? [{ name: 'Reason', value: String(reason).slice(0, 1024) }] : []),
      { name: 'Transcript', value: hasTranscript ? 'Attached to this message (text file).' : 'No transcript was saved for this ticket.' },
      { name: '\u200b', value: help },
    ],
    footer: { text: 'RGF21 • support' },
    timestamp: new Date(at).toISOString(),
  };
}

// ---------- message builders (also used by scripts/setup-discord.js through the same custom_ids) ----------

export function openTicketComponents() {
  return [new ActionRowBuilder().addComponents(...Object.entries(CATEGORIES).map(([key, c]) =>
    new ButtonBuilder().setCustomId(IDS.openPrefix + key).setLabel(c.label).setEmoji(c.emoji).setStyle(c.style)))];
}
export const ticketControls = (claimedByName) => [new ActionRowBuilder().addComponents(
  new ButtonBuilder().setCustomId(IDS.claim).setStyle(ButtonStyle.Secondary).setEmoji('🙋')
    .setLabel(claimedByName ? `Claimed by ${claimedByName}`.slice(0, 80) : 'Claim').setDisabled(!!claimedByName),
  new ButtonBuilder().setCustomId(IDS.close).setStyle(ButtonStyle.Danger).setEmoji('🔒').setLabel('Close'),
)];

export function ticketCommandDefinition() {
  return new SlashCommandBuilder().setName('ticket').setDescription('Support ticket tools (staff)')
    .setDefaultMemberPermissions(PF.ManageMessages)
    .addSubcommand((s) => s.setName('close').setDescription('Close this ticket and save the transcript')
      .addStringOption((o) => o.setName('reason').setDescription('Why it is closed (saved in the log)').setMaxLength(300)))
    .addSubcommand((s) => s.setName('add').setDescription('Add a member to this ticket')
      .addUserOption((o) => o.setName('user').setDescription('Member to add').setRequired(true)));
}

// ---------- Discord handlers ----------

/** Modal shown by a category button. Bug reports get a dedicated form (what / steps / app / Windows). */
export function ticketModal(key) {
  if (!CATEGORIES[key]) return null;
  if (key === 'bug') {
    return new ModalBuilder().setCustomId(IDS.modalPrefix + key).setTitle('Report a bug').addComponents(
      new ActionRowBuilder().addComponents(new TextInputBuilder().setCustomId('what').setLabel('What happened?')
        .setStyle(TextInputStyle.Paragraph).setRequired(true).setMinLength(10).setMaxLength(1000)
        .setPlaceholder('What you did, and what went wrong')),
      new ActionRowBuilder().addComponents(new TextInputBuilder().setCustomId('steps').setLabel('Steps to reproduce (optional)')
        .setStyle(TextInputStyle.Paragraph).setRequired(false).setMaxLength(1000)
        .setPlaceholder('1. Open the app  2. …')),
      new ActionRowBuilder().addComponents(new TextInputBuilder().setCustomId('app').setLabel('App version')
        .setStyle(TextInputStyle.Short).setRequired(true).setMinLength(1).setMaxLength(80)
        .setPlaceholder('e.g. 4.2.2 (Help → About)')),
      new ActionRowBuilder().addComponents(new TextInputBuilder().setCustomId('windows').setLabel('Windows version')
        .setStyle(TextInputStyle.Short).setRequired(true).setMinLength(2).setMaxLength(80)
        .setPlaceholder('e.g. Windows 11 24H2')),
    );
  }
  return new ModalBuilder().setCustomId(IDS.modalPrefix + key).setTitle(`${CATEGORIES[key].label} ticket`.slice(0, 45)).addComponents(
    new ActionRowBuilder().addComponents(new TextInputBuilder().setCustomId('subject').setLabel('Subject').setStyle(TextInputStyle.Short)
      .setRequired(true).setMinLength(3).setMaxLength(100).setPlaceholder('Short summary')),
    new ActionRowBuilder().addComponents(new TextInputBuilder().setCustomId('description').setLabel('Description').setStyle(TextInputStyle.Paragraph)
      .setRequired(true).setMinLength(10).setMaxLength(1500)
      .setPlaceholder('Tell us what you need help with')),
  );
}

const field = (i, id) => { try { return (i.fields.getTextInputValue(id) || '').trim(); } catch { return ''; } };

/** Normalises a modal submit into { subject, description, extras } for the ticket row and embed. */
export function parseTicketFields(i, key) {
  if (key === 'bug') {
    const what = field(i, 'what') || field(i, 'description');
    const steps = field(i, 'steps');
    const app = field(i, 'app');
    const windows = field(i, 'windows');
    const subject = (field(i, 'subject') || what || 'Bug report').slice(0, 100);
    const parts = [what || field(i, 'description')];
    if (steps) parts.push(`**Steps**
${steps}`);
    if (app) parts.push(`**App version:** ${app}`);
    if (windows) parts.push(`**Windows:** ${windows}`);
    return { subject, description: parts.filter(Boolean).join('\n\n'), what, steps, app, windows };
  }
  return { subject: field(i, 'subject'), description: field(i, 'description') };
}

export function createSupportHandlers({ db, config, now = () => Date.now(), deleteDelayMs = 5000, log = console }) {
  const lower = (s) => String(s || '').toLowerCase();
  function resolve(guild) {
    const roleBy = (id, name) => (id && guild.roles.cache.get(id)) || guild.roles.cache.find((r) => !r.managed && lower(r.name) === lower(name));
    return {
      memberRole: roleBy(config.memberRoleId, 'Member'),
      modRole: roleBy(config.modRoleId, 'Moderator'),
      adminRole: roleBy(config.adminRoleId, 'Admin'),
      category: guild.channels.cache.find((c) => c.type === ChannelType.GuildCategory && baseName(c.name) === lower(TICKET_CATEGORY_NAME)),
      logs: guild.channels.cache.find((c) => c.type === ChannelType.GuildText && isNamed(c, TICKET_LOG_CHANNEL)),
    };
  }
  const staffOf = (i, r) => isStaff({ roleIds: [...(i.member?.roles?.cache?.keys?.() || i.member?.roles || [])], permissions: i.memberPermissions },
    { modRoleId: r.modRole?.id, adminRoleId: r.adminRole?.id });
  const eph = (content) => ({ content, flags: MessageFlags.Ephemeral, allowedMentions: { parse: [] } });

  /** The user's open ticket, or null. A ticket whose channel was deleted by hand is closed here. */
  async function liveOpenTicket(guild, userId) {
    const t = db.openTicketFor(userId);
    if (!t) return null;
    if (!t.channel_id) {
      if (now() - t.created_at > 60_000) { db.closeTicket(t.id, { by: 'system', reason: 'channel never created', now: now() }); return null; }
      return t; // being created right now
    }
    const ch = await guild.channels.fetch(t.channel_id).catch(() => null);
    if (!ch) { db.closeTicket(t.id, { by: 'system', reason: 'channel deleted', now: now() }); return null; }
    return t;
  }

  /** Same as liveOpenTicket but cache-only (no REST call), for the button that must show a modal right away.
   *  With the Guilds intent the channel cache is complete and kept current by gateway events. */
  function cachedOpenTicket(guild, userId) {
    const t = db.openTicketFor(userId);
    if (!t) return null;
    if (!t.channel_id) {
      if (now() - t.created_at > 60_000) { db.closeTicket(t.id, { by: 'system', reason: 'channel never created', now: now() }); return null; }
      return t;
    }
    if (!guild.channels.cache.get(t.channel_id)) { db.closeTicket(t.id, { by: 'system', reason: 'channel deleted', now: now() }); return null; }
    return t;
  }

  async function acceptRules(i) {
    const { memberRole } = resolve(i.guild);
    if (!memberRole) return i.reply(eph('The Member role is missing. Please tell a moderator.'));
    await i.deferReply({ flags: MessageFlags.Ephemeral });
    const m = await i.guild.members.fetch(i.user.id);
    if (m.roles.cache.has(memberRole.id)) return i.editReply({ content: 'You already have access. Have fun!' });
    await m.roles.add(memberRole.id, 'Accepted the server rules');
    return i.editReply({ content: 'Welcome! You now have access.' });
  }

  async function openButton(i, key) {
    if (!CATEGORIES[key]) return i.reply(eph('Unknown ticket type.'));
    const existing = cachedOpenTicket(i.guild, i.user.id);
    if (existing) return i.reply(eph(existing.channel_id ? `You already have an open ticket: <#${existing.channel_id}>. Please use that one, or close it first.` : 'Your ticket is being created, one moment.'));
    return i.showModal(ticketModal(key));
  }

  async function submitModal(i, key) {
    if (!CATEGORIES[key]) return i.reply(eph('Unknown ticket type.'));
    await i.deferReply({ flags: MessageFlags.Ephemeral });
    const r = resolve(i.guild);
    if (!r.category) return i.editReply({ content: "Tickets aren't set up yet. Please open a ticket again in a minute, or try #open-a-ticket." });
    const existing = await liveOpenTicket(i.guild, i.user.id);
    if (existing) return i.editReply({ content: `You already have an open ticket: <#${existing.channel_id}>.` });
    const parsed = parseTicketFields(i, key);
    const { subject, description } = parsed;
    const t = db.createTicket({ user_id: i.user.id, username: i.user.username, category: key, subject, description }, now());
    if (!t) return i.editReply({ content: 'You already have an open ticket.' });
    let ch;
    try {
      ch = await i.guild.channels.create({
        name: ticketChannelName(i.user.username, db.ticketCountFor(i.user.id), key),
        type: ChannelType.GuildText, parent: r.category.id,
        topic: `Ticket #${t.id} - ${CATEGORIES[key].label} - opened by ${i.user.username} (${i.user.id})`,
        permissionOverwrites: ticketOverwrites({ everyoneId: i.guild.id, userId: i.user.id, botId: i.client.user.id, modRoleId: r.modRole?.id, adminRoleId: r.adminRole?.id }),
        reason: `Ticket #${t.id} opened by ${i.user.username}`,
      });
    } catch (e) {
      db.deleteTicket(t.id);
      log.error('[tickets] channel create failed:', e?.message || e);
      return i.editReply({ content: "Couldn't create your ticket channel. Please try again in a minute, or open a ticket from #open-a-ticket." });
    }
    db.setTicketChannel(t.id, ch.id);
    const c = CATEGORIES[key];
    await ch.send({
      content: `<@${i.user.id}>${r.modRole ? ` <@&${r.modRole.id}>` : ''}`,
      allowedMentions: { users: [i.user.id], roles: r.modRole ? [r.modRole.id] : [] },
      embeds: [{
        color: CRIMSON, title: `${c.emoji} ${c.label} - ticket #${t.id}`,
        description: `Thanks for opening a ticket, <@${i.user.id}>. A moderator will answer here soon.\nAdd screenshots or extra details below while you wait.`,
        fields: key === 'bug' ? [
          { name: 'What happened', value: (parsed.what || subject).slice(0, 1024) },
          ...(parsed.steps ? [{ name: 'Steps to reproduce', value: parsed.steps.slice(0, 1024) }] : []),
          { name: 'App version', value: (parsed.app || '-').slice(0, 1024), inline: true },
          { name: 'Windows', value: (parsed.windows || '-').slice(0, 1024), inline: true },
          { name: 'Opened by', value: `<@${i.user.id}> (${i.user.username})`, inline: true },
        ] : [
          { name: 'Subject', value: subject.slice(0, 1024) },
          { name: 'Description', value: description.slice(0, 1024) },
          { name: 'Opened by', value: `<@${i.user.id}> (${i.user.username})`, inline: true },
          { name: 'Category', value: c.label, inline: true },
        ],
        footer: { text: 'RGF21 • ticket' }, timestamp: new Date(now()).toISOString(),
      }],
      components: ticketControls(null),
    });
    return i.editReply({ content: `Your ticket is open: <#${ch.id}>` });
  }

  async function claim(i) {
    const r = resolve(i.guild);
    const t = db.ticketByChannel(i.channelId);
    if (!t || t.status !== 'open') return i.reply(eph('This ticket is already closed.'));
    if (!staffOf(i, r)) return i.reply(eph('Only staff can claim tickets.'));
    if (t.claimed_by) return i.reply(eph(`Already claimed by ${t.claimed_by}.`));
    db.claimTicket(t.id, i.user.username);
    await i.update({ components: ticketControls(i.user.username) });
    return i.followUp({ content: `🙋 **${i.user.username}** claimed this ticket and will help you.`, allowedMentions: { parse: [] } });
  }

  async function askClose(i) {
    const r = resolve(i.guild);
    const t = db.ticketByChannel(i.channelId);
    if (!t || t.status !== 'open') return i.reply(eph('This ticket is already closed.'));
    if (!canClose(t, { id: i.user.id, roleIds: [...(i.member?.roles?.cache?.keys?.() || [])], permissions: i.memberPermissions }, { modRoleId: r.modRole?.id, adminRoleId: r.adminRole?.id })) {
      return i.reply(eph('Only the ticket owner or staff can close this ticket.'));
    }
    return i.reply({
      flags: MessageFlags.Ephemeral,
      content: 'Close this ticket? A transcript is saved for staff and the channel is deleted.',
      components: [new ActionRowBuilder().addComponents(
        new ButtonBuilder().setCustomId(IDS.closeYes).setStyle(ButtonStyle.Danger).setLabel('Yes, close it'),
        new ButtonBuilder().setCustomId(IDS.closeNo).setStyle(ButtonStyle.Secondary).setLabel('Cancel'))],
    });
  }

  async function fetchAll(channel) {
    const out = [];
    let before;
    for (let page = 0; page < 50; page++) {
      const batch = await channel.messages.fetch({ limit: 100, ...(before ? { before } : {}) });
      if (!batch.size) break;
      out.push(...batch.values());
      before = batch.last().id;
      if (batch.size < 100) break;
    }
    return out.sort((a, b) => a.createdTimestamp - b.createdTimestamp).map((m) => ({
      createdTimestamp: m.createdTimestamp, author: { username: m.author?.username, bot: m.author?.bot }, content: m.content,
      embeds: m.embeds.map((e) => ({ title: e.title, description: e.description, fields: e.fields })),
      attachments: [...m.attachments.values()].map((a) => ({ name: a.name, url: a.url })),
    }));
  }

  /** Shared by the Close button and /ticket close. `respond` sends the "closing" notice. */
  async function closeTicket(i, t, reason, respond) {
    const r = resolve(i.guild);
    if (!db.closeTicket(t.id, { by: i.user.username, reason, now: now() })) return respond({ content: 'This ticket is already being closed.' });
    await respond({ content: `🔒 Ticket closed by **${i.user.username}**. Saving the transcript, this channel is deleted in a few seconds.`, components: [] });
    const channel = i.channel;
    const closed = db.ticketByChannel(channel.id);
    let saved = false;
    let text = null;
    try {
      text = formatTranscript(closed, await fetchAll(channel), { guildName: i.guild.name, now: now() });
      const file = new AttachmentBuilder(Buffer.from(text, 'utf8'), { name: `ticket-${t.id}-${channel.name}.txt` });
      if (r.logs) {
        await r.logs.send({
          allowedMentions: { parse: [] }, files: [file],
          embeds: [{
            color: CRIMSON, title: `Ticket #${t.id} closed`,
            fields: [
              { name: 'User', value: `<@${t.user_id}> (${t.username})`, inline: true },
              { name: 'Category', value: CATEGORIES[t.category]?.label || t.category, inline: true },
              { name: 'Claimed by', value: closed?.claimed_by || '-', inline: true },
              { name: 'Closed by', value: i.user.username, inline: true },
              { name: 'Subject', value: (t.subject || '-').slice(0, 1024) },
              ...(reason ? [{ name: 'Reason', value: reason.slice(0, 1024) }] : []),
            ],
            timestamp: new Date(now()).toISOString(),
          }],
        });
        saved = true;
      }
    } catch (e) { log.error('[tickets] transcript failed:', e?.message || e); }
    await dmCloser(i.guild, closed || t, { channelName: channel.name, closedBy: i.user.username, closedById: i.user.id, reason, transcript: text, logs: r.logs });
    if (!saved) {
      log.error(`[tickets] #${TICKET_LOG_CHANNEL} missing or failed - keeping channel ${channel.id} for ticket ${t.id}`);
      await channel.send({ content: "Couldn't save the transcript, so this channel is kept. A moderator can delete it by hand.", allowedMentions: { parse: [] } }).catch(() => {});
      await channel.permissionOverwrites.edit(t.user_id, { SendMessages: false }).catch(() => {});
      return;
    }
    setTimeout(() => channel.delete(`Ticket #${t.id} closed by ${i.user.username}`).catch((e) => log.error('[tickets] delete failed:', e?.message || e)), deleteDelayMs);
  }

  async function confirmClose(i) {
    const t = db.ticketByChannel(i.channelId);
    if (!t || t.status !== 'open') return i.update({ content: 'This ticket is already closed.', components: [] });
    await i.update({ content: 'Closing...', components: [] });
    return closeTicket(i, t, null, (msg) => i.channel.send({ ...msg, allowedMentions: { parse: [] } }));
  }

  async function ticketCommand(i) {
    const r = resolve(i.guild);
    if (!staffOf(i, r)) return i.reply(eph('Only staff can use /ticket.'));
    const t = db.ticketByChannel(i.channelId);
    if (!t || t.status !== 'open') return i.reply(eph('Use this inside an open ticket channel.'));
    const sub = i.options.getSubcommand();
    if (sub === 'add') {
      const u = i.options.getUser('user', true);
      if (u.bot) return i.reply(eph("Bots can't be added to tickets."));
      await i.deferReply(); // ack first: the permission edit is a REST call
      await i.channel.permissionOverwrites.edit(u.id, { ViewChannel: true, SendMessages: true, ReadMessageHistory: true, AttachFiles: true, EmbedLinks: true },
        { reason: `Added to ticket #${t.id} by ${i.user.username}` });
      return i.editReply({ content: `➕ <@${u.id}> was added to this ticket by **${i.user.username}**.`, allowedMentions: { users: [u.id] } });
    }
    const reason = i.options.getString('reason') || null;
    return closeTicket(i, t, reason, (msg) => i.reply({ ...msg, allowedMentions: { parse: [] } }));
  }

  async function onInteraction(i) {
    if (!i.inGuild() || i.guildId !== config.guildId) return;
    try {
      if (i.isButton()) {
        const id = i.customId;
        if (id === IDS.accept) return await acceptRules(i);
        if (id.startsWith(IDS.openPrefix)) return await openButton(i, id.slice(IDS.openPrefix.length));
        if (id === IDS.claim) return await claim(i);
        if (id === IDS.close) return await askClose(i);
        if (id === IDS.closeYes) return await confirmClose(i);
        if (id === IDS.closeNo) return await i.update({ content: 'OK, the ticket stays open.', components: [] });
      } else if (i.isModalSubmit() && i.customId.startsWith(IDS.modalPrefix)) {
        return await submitModal(i, i.customId.slice(IDS.modalPrefix.length));
      } else if (i.isChatInputCommand() && i.commandName === 'ticket') {
        return await ticketCommand(i);
      }
    } catch (err) {
      logHandlerError(log, `[support] ${i.customId || i.commandName} failed`, err);
      if (isGoneInteraction(err)) return;
      const msg = { content: 'Something went wrong. Please try again in a minute.', components: [] };
      try {
        if (i.deferred || i.replied) await i.followUp({ ...msg, flags: MessageFlags.Ephemeral });
        else await i.reply({ ...msg, flags: MessageFlags.Ephemeral });
      } catch { /* interaction expired */ }
    }
  }

  /**
   * DM the ticket opener that the ticket is closed (RGF21 embed + transcript file when there is one).
   * One DM per close: db.claimTicketCloseDm. Closed DMs (or any DM error) are noted in #ticket-logs.
   */
  async function dmCloser(guild, ticket, { channelName, closedBy, closedById, reason, transcript, logs }) {
    try {
      if (!ticket?.id || !db.claimTicketCloseDm(ticket.id, now())) return false;
      const open = guild.channels?.cache?.find?.((c) => c.type === ChannelType.GuildText && isNamed(c, OPEN_TICKET_CHANNEL));
      const embed = ticketClosedDm({ ticket, channelName, closedBy, closedById, reason, at: ticket.closed_at || now(), hasTranscript: !!transcript,
        openTicketUrl: open ? `https://discord.com/channels/${guild.id}/${open.id}` : null });
      const files = transcript ? [new AttachmentBuilder(Buffer.from(transcript, 'utf8'), { name: `ticket-${ticket.id}-${channelName || 'transcript'}.txt` })] : [];
      try {
        const user = await guild.client.users.fetch(ticket.user_id);
        if (user?.bot) return false;
        await user.send({ embeds: [embed], files });
        return true;
      } catch (e) {
        const closedDms = e?.code === 50007;
        log.warn(`[tickets] close DM to ${ticket.user_id} for ticket #${ticket.id} failed: ${e?.code || ''} ${e?.message || e}`);
        const ch = logs || resolve(guild).logs;
        await ch?.send({ allowedMentions: { parse: [] },
          content: `✉️ Couldn't DM <@${ticket.user_id}> (${ticket.username || ticket.user_id}) that ticket #${ticket.id} was closed: ${closedDms ? 'their DMs are closed' : `error ${e?.code || e?.message || 'unknown'}`}.` }).catch(() => {});
        return false;
      }
    } catch (e) { log.error('[tickets] close DM failed:', e?.message || e); return false; }
  }

  /** A ticket channel deleted by hand: mark it closed so the user can open a new one, and DM them. */
  function onChannelDelete(ch) {
    const t = db.ticketByChannel(ch.id);
    if (t && t.status === 'open' && db.closeTicket(t.id, { by: 'staff (channel deleted)', reason: null, now: now() })) {
      if (ch.guild) return dmCloser(ch.guild, db.ticketById(t.id), { channelName: ch.name, closedBy: 'Staff (channel deleted)', reason: null, transcript: null });
    }
  }

  return { onInteraction, onChannelDelete, resolve, dmCloser };
}
