// #vouches: members can leave one vouch (feedback) per 24 hours. Discord slowmode tops out at 6 hours,
// so the bot enforces the 24 h limit: a second message inside the window is deleted and the author gets
// a DM (or a short self-deleting reply) with the time left. Links and @mentions are removed too.
// Staff (Manage Messages, or the Moderator/Admin role) and bots are exempt.

import { isNamed } from './channel-names.js';
export const VOUCH_CHANNEL = 'vouches';
export const VOUCH_WINDOW_MS = 24 * 60 * 60 * 1000;
const LINK = /(https?:\/\/|www\.|discord\.gg\/|discord(?:app)?\.com\/invite\/)\S+/i;

export function ensureVouchTable(raw) {
  raw.exec(`CREATE TABLE IF NOT EXISTS vouches (
    user_id    TEXT PRIMARY KEY,
    last_at    INTEGER NOT NULL,
    message_id TEXT,
    count      INTEGER NOT NULL DEFAULT 0
  )`);
}

/** "5 h 12 min" style. */
export function fmtLeft(ms) {
  const m = Math.max(1, Math.ceil(ms / 60000));
  const h = Math.floor(m / 60), r = m % 60;
  return h ? `${h} h${r ? ` ${r} min` : ''}` : `${r} min`;
}

/**
 * Decides what to do with one message in #vouches (pure, no Discord calls).
 * @param {{ authorId: string, isBot?: boolean, isStaff?: boolean, content?: string, mentions?: number }} m
 * @returns {{ action: 'ignore' | 'accept' | 'delete', reason?: 'cooldown' | 'link' | 'mention', left?: number }}
 */
export function judgeVouch(raw, m, now = Date.now()) {
  if (m.isBot || m.isStaff) return { action: 'ignore' };
  if (LINK.test(m.content || '')) return { action: 'delete', reason: 'link' };
  if ((m.mentions || 0) > 0) return { action: 'delete', reason: 'mention' };
  const row = raw.prepare('SELECT last_at FROM vouches WHERE user_id = ?').get(m.authorId);
  if (row && now - row.last_at < VOUCH_WINDOW_MS) return { action: 'delete', reason: 'cooldown', left: VOUCH_WINDOW_MS - (now - row.last_at) };
  return { action: 'accept' };
}

export function recordVouch(raw, userId, messageId, now = Date.now()) {
  raw.prepare(`INSERT INTO vouches (user_id, last_at, message_id, count) VALUES (?, ?, ?, 1)
    ON CONFLICT(user_id) DO UPDATE SET last_at = excluded.last_at, message_id = excluded.message_id, count = count + 1`).run(userId, now, messageId);
}

export function noticeText(v) {
  if (v.reason === 'link') return 'Your vouch in **#vouches** was removed because it contained a link. Please write your feedback as text (screenshots are welcome).';
  if (v.reason === 'mention') return 'Your vouch in **#vouches** was removed because it mentioned someone. Please post it again without @mentions.';
  return `You can leave **one vouch per day** in **#vouches**. You can post again in **${fmtLeft(v.left)}**. Your extra message was removed.`;
}

/** Hooks the rule into the discord.js client (needs the Guild Messages + Message Content intents). */
export function registerVouches({ client, db, config, Events }) {
  const raw = db.raw;
  ensureVouchTable(raw);
  const staffRoleNames = new Set(['moderator', 'admin']);
  client.on(Events.MessageCreate, async (msg) => {
    try {
      if (!msg.guild || msg.guild.id !== config.guildId || !isNamed(msg.channel, VOUCH_CHANNEL)) return;
      if (msg.system || msg.webhookId) return;
      const member = msg.member;
      const isStaff = !!member && (member.permissions?.has?.('ManageMessages')
        || member.roles?.cache?.some((r) => staffRoleNames.has(r.name.toLowerCase())));
      const v = judgeVouch(raw, {
        authorId: msg.author.id, isBot: msg.author.bot, isStaff,
        content: msg.content, mentions: (msg.mentions?.users?.filter((u) => u.id !== msg.author.id).size || 0) + (msg.mentions?.roles?.size || 0) + (msg.mentions?.everyone ? 1 : 0),
      });
      if (v.action === 'ignore') return;
      if (v.action === 'accept') { recordVouch(raw, msg.author.id, msg.id); return; }
      await msg.delete().catch((e) => console.warn('[vouches] delete failed (bot needs Manage Messages in #vouches):', e?.message || e));
      const text = noticeText(v);
      const dm = await msg.author.send(text).then(() => true).catch(() => false);
      if (!dm) {
        const r = await msg.channel.send({ content: `<@${msg.author.id}> ${text}`, allowedMentions: { users: [msg.author.id] } }).catch(() => null);
        if (r) setTimeout(() => r.delete().catch(() => {}), 12_000);
      }
    } catch (e) { console.error('[vouches]', e?.message || e); }
  });
}
