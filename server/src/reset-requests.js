// /resetpc approval queue: a member's PC reset is NOT applied right away. /resetpc creates a pending
// request, the bot posts it to the private #reset-requests channel (its own channel, never #staff-updates)
// with exactly two buttons, Approve / Deny, and staff decide. The member gets a DM either way.
//  - One pending request per member (partial unique index), so a second /resetpc while one waits is refused.
//  - No monthly limit: once a request is approved or denied the member can ask again, any number of times.
//  - Buttons survive restarts: the request id lives in the custom_id (resetpc:approve:<id> / resetpc:deny:<id>),
//    no in-memory collectors. A double click is safe: only the click that flips status from 'pending' acts.
//  - Who can decide: the owner (OWNER_USER_ID), Administrator / Manage Server / Manage Channels, or the
//    Moderator / Admin role (same staff check as tickets).
import { MessageFlags, PermissionFlagsBits as PF } from 'discord.js';
import { defaultApi } from './updates.js';
import { isNamed } from './channel-names.js';
import { isStaff } from './tickets.js';
import { resetPc } from './hwid.js';
import { logHandlerError, isGoneInteraction } from './interactions.js';

export const RESET_PREFIX = 'resetpc:';
export const RESET_CHANNEL = 'reset-requests';
export const KV_RESET_CHANNEL = 'reset_requests_channel_id';
export const RESET_TOPIC = 'PC reset requests from /resetpc. Approve or Deny; the member gets a DM either way. Staff only; posted by the bot.';
export const DEFAULT_OWNER_ID = '1277359242138882191';
export const REASON_MAX = 200;
const CRIMSON = 0xE0192B, GREEN = 0x2ECC71, GREY = 0x95A5A6;
const LOGO = 'https://bot.rgf21.com/rgf21-icon.png?v=2';
const ts = (ms) => `<t:${Math.floor(ms / 1000)}:F>`;

/** Table + indexes are created by openDb (src/db.js). */
export function createResetStore(raw) {
  const s = {
    insert: raw.prepare('INSERT INTO reset_requests (user_id, username, hwid_prefix, reason, created_at) VALUES (?, ?, ?, ?, ?)'),
    get: raw.prepare('SELECT * FROM reset_requests WHERE id = ?'),
    pending: raw.prepare("SELECT * FROM reset_requests WHERE user_id = ? AND status = 'pending'"),
    last: raw.prepare('SELECT * FROM reset_requests WHERE user_id = ? ORDER BY id DESC LIMIT 1'),
    setMessage: raw.prepare('UPDATE reset_requests SET channel_id = ?, message_id = ? WHERE id = ?'),
    decide: raw.prepare("UPDATE reset_requests SET status = ?, decided_by = ?, decided_at = ? WHERE id = ? AND status = 'pending'"),
    remove: raw.prepare("DELETE FROM reset_requests WHERE id = ? AND status = 'pending'"),
  };
  return {
    /** @returns {{ ok: true, id } | { ok: false, reason: 'pending', request }} */
    create({ userId, username = null, hwidPrefix = null, reason = null, now = Date.now() }) {
      try {
        const id = Number(s.insert.run(String(userId), username, hwidPrefix, reason ? String(reason).slice(0, REASON_MAX) : null, now).lastInsertRowid);
        return { ok: true, id };
      } catch (e) {
        if (/UNIQUE/i.test(e?.message || '')) return { ok: false, reason: 'pending', request: s.pending.get(String(userId)) };
        throw e;
      }
    },
    get: (id) => s.get.get(id) || null,
    pendingFor: (userId) => s.pending.get(String(userId)) || null,
    lastFor: (userId) => s.last.get(String(userId)) || null,
    setMessage: (id, channelId, messageId) => s.setMessage.run(channelId, messageId, id),
    /** true only for the call that moved the request out of 'pending' (double-click / race safe). */
    decide: (id, status, by, now = Date.now()) => s.decide.run(status, String(by), now, id).changes === 1,
    /** Drops a pending request whose staff post failed, so the member can simply try again. */
    remove: (id) => s.remove.run(id).changes === 1,
  };
}

/** Can this member approve / deny? Owner always; else Administrator, Manage Server, or the tickets staff check. */
export function canDecide({ userId, roleIds = [], permissions }, { ownerId = DEFAULT_OWNER_ID, modRoleId, adminRoleId } = {}) {
  if (ownerId && String(userId) === String(ownerId)) return true;
  if (permissions?.has?.(PF.ManageGuild)) return true;
  return isStaff({ roleIds, permissions }, { modRoleId, adminRoleId });
}

export function parseResetId(customId = '') {
  const m = /^resetpc:(approve|deny):(\d+)$/.exec(String(customId));
  return m ? { action: m[1], id: Number(m[2]) } : null;
}

export function requestMessage(req, { status = req.status, by = req.decided_by, at = req.decided_at, note = '' } = {}) {
  const fields = [
    { name: 'Member', value: `<@${req.user_id}>${req.username ? ` (${req.username})` : ''}\nID ${req.user_id}`, inline: true },
    { name: 'Linked PC', value: req.hwid_prefix ? `id ${req.hwid_prefix}...` : 'none', inline: true },
    { name: 'Requested', value: ts(req.created_at), inline: true },
  ];
  if (req.reason) fields.push({ name: 'Reason', value: String(req.reason).slice(0, 1024) });
  if (status !== 'pending') fields.push({ name: status === 'approved' ? '✅ Approved' : '❌ Denied', value: `by <@${by}> ${at ? ts(at) : ''}${note ? `\n${note}` : ''}` });
  const embed = {
    title: `🖥️ PC reset request #${req.id}`,
    description: status === 'pending' ? 'This member wants to move Premium to another PC. Approve to unlink their PC now, or deny.' : null,
    color: status === 'pending' ? CRIMSON : status === 'approved' ? GREEN : GREY,
    fields, footer: { text: 'RGF21 staff • /resetpc', icon_url: LOGO }, timestamp: new Date(req.created_at).toISOString(),
  };
  const components = status === 'pending' ? [{ type: 1, components: [
    { type: 2, style: 3, label: 'Approve', emoji: { name: '✅' }, custom_id: `${RESET_PREFIX}approve:${req.id}` },
    { type: 2, style: 4, label: 'Deny', emoji: { name: '✖️' }, custom_id: `${RESET_PREFIX}deny:${req.id}` },
  ] }] : [];
  return { embeds: [embed], components, allowed_mentions: { parse: [] } };
}

/**
 * Member side (/resetpc) + staff side (Approve / Deny buttons).
 * @param deps.notify (discordId, text) => Promise<boolean>   DM helper (roles.notify); failures are fine.
 */
export function createResetRequests({ db, config, notify = async () => false, api = defaultApi, now = () => Date.now(), log = console }) {
  const store = createResetStore(db.raw);
  const ownerId = config.ownerUserId || DEFAULT_OWNER_ID;
  /** RESETPC_REQUESTS_CHANNEL, else the id stored by scripts/create-reset-requests-channel.js, else by name. Never #staff-updates. */
  async function channelId() {
    if (config.resetRequestsChannel) return config.resetRequestsChannel;
    const stored = db.getKv?.(KV_RESET_CHANNEL);
    if (stored) return stored;
    const ch = (await api('GET', `/guilds/${config.guildId}/channels`, { token: config.discordToken }))
      .find?.((c) => c.type === 0 && isNamed(c, RESET_CHANNEL));
    if (!ch) throw new Error(`#${RESET_CHANNEL} not found (run scripts/create-reset-requests-channel.js)`);
    db.setKv?.(KV_RESET_CHANNEL, ch.id);
    return ch.id;
  }

  /** /resetpc: queue a request. Returns the ephemeral text for the member. */
  async function request({ userId, username, reason = null }) {
    const u = db.getUser(userId);
    if (!u || !u.hwid) return "Your Premium isn't linked to any PC yet - just open RGF21 on the PC you want to use (Premium > **Re-check**).";
    const r = store.create({ userId, username, hwidPrefix: u.hwid.slice(0, 8), reason, now: now() });
    if (!r.ok) return `You already have a PC reset request waiting for staff (sent ${ts(r.request.created_at)}). You can only have one at a time - you'll get a DM when it's approved or denied.`;
    const req = store.get(r.id);
    try {
      const ch = await channelId();
      const msg = await api('POST', `/channels/${ch}/messages`, { token: config.discordToken, body: requestMessage(req) });
      store.setMessage(r.id, ch, msg.id);
    } catch (e) {
      log.error('[resetpc] staff post failed:', e?.message || e);
      store.remove(r.id);
      return "Couldn't send your request to staff right now. Please try `/resetpc` again in a minute, or open a ticket.";
    }
    log.log(`[resetpc] request #${r.id} from ${userId} queued for staff`);
    return '📨 Request sent. Staff will check it and you\'ll get a **DM** when your PC reset is approved or denied. ' +
      'After it\'s approved, open RGF21 on the new PC (Premium > **Re-check**) and it links to that one.';
  }

  const memberOf = (i) => ({
    userId: i.user.id,
    roleIds: [...(i.member?.roles?.cache?.keys?.() || (Array.isArray(i.member?.roles) ? i.member.roles : []))],
    permissions: i.memberPermissions,
  });
  const eph = (content) => ({ content, flags: MessageFlags.Ephemeral, allowedMentions: { parse: [] } });

  async function onButton(i) {
    const p = parseResetId(i.customId);
    if (!p) return;
    const roleBy = (name) => i.guild?.roles?.cache?.find?.((r) => !r.managed && r.name.toLowerCase() === name)?.id;
    if (!canDecide(memberOf(i), { ownerId, modRoleId: config.modRoleId || roleBy('moderator'), adminRoleId: config.adminRoleId || roleBy('admin') })) {
      return i.reply(eph('Only staff can approve or deny PC reset requests.'));
    }
    const req = store.get(p.id);
    if (!req) return i.reply(eph(`Request #${p.id} no longer exists.`));
    const t = now();
    const status = p.action === 'approve' ? 'approved' : 'denied';
    let note = '';
    // Claim + apply in one transaction: only the first click acts, and the reset happens with the claim.
    const claimed = db.transaction(() => {
      if (!store.decide(p.id, status, i.user.id, t)) return false;
      if (status === 'approved') {
        const r = resetPc(db, req.user_id, { now: t, record: true });
        note = r.ok ? 'PC unlinked.' : 'No PC was linked any more (nothing to unlink).';
      }
      return true;
    })();
    const cur = store.get(p.id);
    const view = (m) => ({ embeds: m.embeds, components: m.components, allowedMentions: { parse: [] } });
    if (!claimed) {
      await i.update(view(requestMessage(cur))).catch(() => {});   // refresh a stale message
      return i.followUp(eph(`Request #${p.id} was already ${cur.status} by <@${cur.decided_by}>.`)).catch(() => {});
    }
    await i.update(view(requestMessage(cur, { note })));
    log.log(`[resetpc] request #${p.id} ${status} by ${i.user.id}`);
    const dm = status === 'approved'
      ? '✅ Your RGF21 PC reset was **approved** - Premium is no longer linked to your old PC. Open RGF21 on the PC you want to use (Premium > **Re-check**) and it links to that one.'
      : "❌ Your RGF21 PC reset request was **denied** by staff. If you think that's a mistake, open a ticket in the RGF21 Discord. You can send a new `/resetpc` request any time.";
    const sent = await notify(req.user_id, dm).catch(() => false);
    if (!sent) await i.followUp(eph(`Done, but I couldn't DM <@${req.user_id}> (DMs closed). Let them know in a ticket if needed.`)).catch(() => {});
  }

  async function onInteraction(i) {
    if (!i.isButton?.() || !String(i.customId || '').startsWith(RESET_PREFIX)) return;
    if (!i.inGuild?.() || i.guildId !== config.guildId) return;
    try {
      await onButton(i);
    } catch (err) {
      logHandlerError(log, `[resetpc] ${i.customId} failed`, err);
      if (isGoneInteraction(err)) return;
      try {
        if (i.deferred || i.replied) await i.followUp(eph('Something went wrong. Please try again.'));
        else await i.reply(eph('Something went wrong. Please try again.'));
      } catch { /* expired */ }
    }
  }

  return { store, request, onInteraction };
}
