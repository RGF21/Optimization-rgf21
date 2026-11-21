// Anti-nuke: watches the audit log (and @everyone spam in messages). When one member does too much damage too fast
// (per-executor rolling windows, thresholds below), the bot:
//   1. strips every role it can from them (timeout instead if a role can't be removed; a rogue bot is kicked),
//   2. undoes what it can: kicks bots they added, deletes webhooks / channels / roles they created, restores deleted
//      channels and roles from the last snapshot, reverts permission escalation and dangerous role grants, unbans,
//      removes timeouts, reverts server settings,
//   3. alerts #security-logs (STAFF) and DMs the server owner.
// The server owner and the bot itself are always exempt (and are never acted on). No commands: fixed config only.

export const KV_SECURITY_CHANNEL = 'security_channel_id';
export const SECURITY_CHANNEL = 'security-logs';
const KV_SNAPSHOT = 'antinuke_snapshot';

// Permission bits that make a role dangerous.
const B = (n) => 1n << BigInt(n);
export const DANGEROUS_PERMS = {
  Administrator: B(3), KickMembers: B(1), BanMembers: B(2), ManageChannels: B(4), ManageGuild: B(5),
  MentionEveryone: B(17), ManageRoles: B(28), ManageWebhooks: B(29), ModerateMembers: B(40),
};
const DANGEROUS_MASK = Object.values(DANGEROUS_PERMS).reduce((a, b) => a | b, 0n);
export const dangerousNames = (bits) => Object.entries(DANGEROUS_PERMS).filter(([, b]) => (BigInt(bits || 0) & b) !== 0n).map(([k]) => k);

/** Fixed thresholds: `max` events (weighted) by one executor within `windowSec` triggers the protection. */
export const ANTINUKE_DEFAULTS = Object.freeze({
  enabled: true,
  rules: Object.freeze({
    channelDelete: { max: 3, windowSec: 60, label: 'channel deletes' },
    channelCreate: { max: 5, windowSec: 60, label: 'channel creates' },
    roleDelete: { max: 2, windowSec: 60, label: 'role deletes' },
    roleCreate: { max: 5, windowSec: 60, label: 'role creates' },
    permEscalation: { max: 1, windowSec: 60, label: 'dangerous permission added to a role' },
    dangerousRoleGrant: { max: 2, windowSec: 60, label: 'dangerous roles given to members' },
    ban: { max: 4, windowSec: 60, label: 'bans' },
    kick: { max: 4, windowSec: 60, label: 'kicks' },
    prune: { max: 1, windowSec: 60, label: 'member prune' },
    timeout: { max: 5, windowSec: 60, label: 'timeouts' },
    webhookCreate: { max: 2, windowSec: 300, label: 'webhook creates' },
    webhookDelete: { max: 3, windowSec: 60, label: 'webhook deletes' },
    botAdd: { max: 1, windowSec: 60, label: 'bot added' },
    vanityChange: { max: 1, windowSec: 60, label: 'vanity URL change' },
    guildUpdate: { max: 3, windowSec: 60, label: 'server settings changes' },
    messageDelete: { max: 40, windowSec: 60, label: 'messages of others deleted' },
    everyoneSpam: { max: 2, windowSec: 60, label: '@everyone / @here pings' },
  }),
  quarantineSec: 600,          // after a trigger, anything else they do in this time is undone right away
  timeoutDays: 28,             // Discord's maximum
  snapshotMinutes: 10,
});

// Audit log action types (Discord API).
export const AUDIT = {
  GUILD_UPDATE: 1, CHANNEL_CREATE: 10, CHANNEL_DELETE: 12, MEMBER_KICK: 20, MEMBER_PRUNE: 21, MEMBER_BAN_ADD: 22,
  MEMBER_UPDATE: 24, MEMBER_ROLE_UPDATE: 25, BOT_ADD: 28, ROLE_CREATE: 30, ROLE_UPDATE: 31, ROLE_DELETE: 32,
  WEBHOOK_CREATE: 50, WEBHOOK_DELETE: 52, MESSAGE_DELETE: 72, MESSAGE_BULK_DELETE: 73,
};
const GUILD_REVERT_KEYS = ['name', 'description', 'verification_level', 'explicit_content_filter', 'default_message_notifications',
  'afk_channel_id', 'afk_timeout', 'system_channel_id', 'rules_channel_id', 'public_updates_channel_id'];

const change = (e, key) => (e.changes || []).find((c) => c.key === key);

/**
 * Turns one audit log entry into { rule, weight } or null (not watched / harmless).
 * `roleBits(id)` returns a role's current permission bits (for MEMBER_ROLE_UPDATE).
 */
export function classify(e, { roleBits = () => 0n } = {}) {
  switch (e.action) {
    case AUDIT.CHANNEL_DELETE: return { rule: 'channelDelete', weight: 1 };
    case AUDIT.CHANNEL_CREATE: return { rule: 'channelCreate', weight: 1 };
    case AUDIT.ROLE_DELETE: return { rule: 'roleDelete', weight: 1 };
    case AUDIT.ROLE_CREATE: {
      const p = change(e, 'permissions');
      if (p && (BigInt(p.new || 0) & DANGEROUS_MASK)) return { rule: 'permEscalation', weight: 1 };
      return { rule: 'roleCreate', weight: 1 };
    }
    case AUDIT.ROLE_UPDATE: {
      const p = change(e, 'permissions');
      if (!p) return null;
      const added = BigInt(p.new || 0) & ~BigInt(p.old || 0) & DANGEROUS_MASK;
      return added ? { rule: 'permEscalation', weight: 1, added } : null;
    }
    case AUDIT.MEMBER_ROLE_UPDATE: {
      const add = change(e, '$add');
      const risky = (add?.new || []).filter((r) => (BigInt(roleBits(r.id) || 0) & DANGEROUS_MASK) !== 0n);
      return risky.length ? { rule: 'dangerousRoleGrant', weight: risky.length, roles: risky.map((r) => r.id) } : null;
    }
    case AUDIT.MEMBER_BAN_ADD: return { rule: 'ban', weight: 1 };
    case AUDIT.MEMBER_KICK: return { rule: 'kick', weight: 1 };
    case AUDIT.MEMBER_PRUNE: return { rule: 'prune', weight: 1 };
    case AUDIT.MEMBER_UPDATE: {
      const t = change(e, 'communication_disabled_until');
      return t && t.new ? { rule: 'timeout', weight: 1 } : null;
    }
    case AUDIT.BOT_ADD: return { rule: 'botAdd', weight: 1 };
    case AUDIT.WEBHOOK_CREATE: return { rule: 'webhookCreate', weight: 1 };
    case AUDIT.WEBHOOK_DELETE: return { rule: 'webhookDelete', weight: 1 };
    case AUDIT.GUILD_UPDATE:
      if (change(e, 'vanity_url_code')) return { rule: 'vanityChange', weight: 1 };
      return (e.changes || []).length ? { rule: 'guildUpdate', weight: 1 } : null;
    case AUDIT.MESSAGE_DELETE: return { rule: 'messageDelete', weight: Math.max(1, Number(e.extra?.count) || 1) };
    case AUDIT.MESSAGE_BULK_DELETE: return { rule: 'messageDelete', weight: Math.max(1, Number(e.extra?.count) || 1) };
    default: return null;
  }
}

/** Channel / role snapshot from plain objects (the adapter converts discord.js caches). */
export function makeSnapshot({ channels = [], roles = [], at = Date.now() }) {
  return {
    at,
    channels: Object.fromEntries(channels.map((c) => [c.id, c])),
    roles: Object.fromEntries(roles.filter((r) => !r.managed && !r.everyone).map((r) => [r.id, r])),
  };
}

/**
 * The engine. `actions` does the Discord work (see createDiscordActions); everything here is testable with fakes.
 * Owner and bot are exempt; `ownerId()` / `botId()` are read at call time.
 */
export function createAntiNuke({ db, settings = ANTINUKE_DEFAULTS, actions, ownerId, botId, now = () => Date.now(), log = console }) {
  const hist = new Map();            // `${executor}:${rule}` -> [{ at, weight, entry }]
  const quarantined = new Map();     // executor -> until (ms)
  const idMap = new Map();           // restored: old id -> new id
  let snapshot = null;
  try { const s = db?.getKv?.(KV_SNAPSHOT); if (s) snapshot = JSON.parse(s); } catch { snapshot = null; }

  const exempt = (id) => !id || id === ownerId() || id === botId();

  /** Replace the snapshot, unless channels/roles were deleted recently (the snapshot must still hold them). */
  function saveSnapshot(s, { force = false } = {}) {
    if (!force) {
      const recent = now() - settings.quarantineSec * 1000;
      for (const [key, list] of hist) if (/:(channelDelete|roleDelete)$/.test(key) && list.some((x) => x.at > recent)) return false;
    }
    snapshot = s;
    try { db?.setKv?.(KV_SNAPSHOT, JSON.stringify(s)); } catch (e) { log.warn?.('[antinuke] snapshot not saved:', e?.message || e); }
    return true;
  }

  /** Undo one entry (best effort). Returns a short line for the alert. */
  async function revert(rule, e, info = {}) {
    const t = e.targetId;
    try {
      switch (rule) {
        case 'botAdd': return (await actions.kick(t, 'Anti-nuke: bot added by an untrusted member')) ? `kicked bot <@${t}>` : `could not kick bot <@${t}>`;
        case 'webhookCreate': return (await actions.deleteWebhook(t)) ? `deleted webhook ${t}` : `webhook ${t} not deleted`;
        case 'channelCreate': return (await actions.deleteChannel(t)) ? `deleted channel ${change(e, 'name')?.new || t}` : `channel ${t} not deleted`;
        case 'roleCreate': return (await actions.deleteRole(t)) ? `deleted role ${change(e, 'name')?.new || t}` : `role ${t} not deleted`;
        case 'channelDelete': {
          const snap = snapshot?.channels?.[t];
          if (!snap) return `channel ${change(e, 'name')?.old || t} deleted - not in the snapshot, not restored`;
          const id = await actions.restoreChannel(snap, idMap, snapshot);
          if (id) idMap.set(t, id);
          return id ? `restored #${snap.name}` : `could not restore #${snap.name}`;
        }
        case 'roleDelete': {
          const snap = snapshot?.roles?.[t];
          if (!snap) return `role ${change(e, 'name')?.old || t} deleted - not in the snapshot, not restored`;
          const id = await actions.restoreRole(snap);
          if (id) idMap.set(t, id);
          return id ? `restored role @${snap.name} (members must be given it again)` : `could not restore role @${snap.name}`;
        }
        case 'permEscalation': {
          const p = change(e, 'permissions');
          if (e.action === AUDIT.ROLE_CREATE) return (await actions.deleteRole(t)) ? `deleted new role with ${dangerousNames(p?.new).join(', ')}` : `role ${t} not deleted`;
          return (await actions.setRolePermissions(t, String(p?.old ?? '0'))) ? `reverted permissions of role ${t} (removed ${dangerousNames(BigInt(p.new) & ~BigInt(p.old || 0)).join(', ')})` : `could not revert role ${t}`;
        }
        case 'dangerousRoleGrant': return (await actions.removeMemberRoles(t, info.roles || [])) ? `removed ${info.roles.map((r) => `<@&${r}>`).join(' ')} from <@${t}>` : `could not remove roles from <@${t}>`;
        case 'ban': return (await actions.unban(t)) ? `unbanned <@${t}>` : `could not unban <@${t}>`;
        case 'timeout': return (await actions.untimeout(t)) ? `removed timeout of <@${t}>` : `could not remove timeout of <@${t}>`;
        case 'guildUpdate': case 'vanityChange': {
          const patch = {};
          for (const c of e.changes || []) if (GUILD_REVERT_KEYS.includes(c.key)) patch[c.key] = c.old ?? null;
          const vanity = change(e, 'vanity_url_code');
          const parts = [];
          if (Object.keys(patch).length) parts.push((await actions.revertGuild(patch)) ? `reverted server ${Object.keys(patch).join(', ')}` : 'could not revert server settings');
          if (vanity) parts.push(`vanity URL changed ${vanity.old || '-'} -> ${vanity.new || '-'} (bots can't change it back: fix it in Server Settings)`);
          return parts.join('; ') || 'server settings changed';
        }
        case 'kick': return `kicked <@${t}> (can't be undone - re-invite)`;
        case 'prune': return `pruned ${e.extra?.removed ?? e.extra?.members_removed ?? '?'} members (can't be undone)`;
        case 'webhookDelete': return `deleted webhook ${change(e, 'name')?.old || t} (can't be undone)`;
        case 'messageDelete': return `deleted ${e.extra?.count || 1} message(s) (can't be undone)`;
        default: return null;
      }
    } catch (err) {
      log.error?.(`[antinuke] revert ${rule} failed:`, err?.message || err);
      return `${rule} ${t}: undo failed (${err?.code || err?.message || 'error'})`;
    }
  }

  async function trigger(executor, rule, ruleItems, { isWebhook = false } = {}) {
    // Undo everything this executor did inside the windows, not only the rule that tripped.
    const items = [];
    for (const [key, list] of hist) if (key.startsWith(`${executor}:`)) items.push(...list.filter((x) => !x.reverted));
    const count = ruleItems.reduce((a, x) => a + x.weight, 0);
    const first = !quarantined.has(executor) || quarantined.get(executor) < now();
    quarantined.set(executor, now() + settings.quarantineSec * 1000);
    let punished = null;
    if (first) punished = isWebhook ? { webhook: (await actions.deleteWebhook(executor).catch(() => false)) } : await actions.punish(executor).catch((err) => ({ error: err?.message || String(err) }));
    const undone = [];
    // categories / roles first so restored channels land in restored categories with remapped overwrites
    const order = (x) => (x.rule === 'roleDelete' ? 0 : x.rule === 'channelDelete' && snapshot?.channels?.[x.entry.targetId]?.type === 4 ? 1 : 2);
    for (const it of [...items].sort((a, b) => order(a) - order(b))) {
      if (it.reverted) continue;
      it.reverted = true;
      if (it.entry.messageIds) { await actions.deleteMessages?.(it.entry.channelId, it.entry.messageIds).catch(() => {}); undone.push('deleted the @everyone messages'); continue; }
      const line = await revert(it.rule, it.entry, it.info);
      if (line) undone.push(line);
    }
    const r = settings.rules[rule];
    const report = { executor, rule, label: r?.label || rule, count, max: r?.max, windowSec: r?.windowSec, first, punished, undone, at: now(), isWebhook };
    try { await actions.alert(report); } catch (err) { log.error?.('[antinuke] alert failed:', err?.message || err); }
    return report;
  }

  /** Record one weighted event for an executor; trigger when the window total reaches the rule's max. */
  async function record(executor, rule, weight, entry, info, opts) {
    const r = settings.rules[rule];
    if (!r) return null;
    const key = `${executor}:${rule}`;
    const cutoff = now() - r.windowSec * 1000;
    const list = (hist.get(key) || []).filter((x) => x.at > cutoff);
    list.push({ at: now(), weight, entry, info, rule });
    hist.set(key, list);
    const inQuarantine = (quarantined.get(executor) || 0) > now();
    const total = list.reduce((a, x) => a + x.weight, 0);
    if (inQuarantine || total >= r.max) return trigger(executor, rule, list.filter((x) => !x.reverted), opts);
    return null;
  }

  return {
    exempt,
    get snapshot() { return snapshot; },
    saveSnapshot,
    /** Audit log entry: { action, executorId, targetId, changes, extra }. */
    async handleAuditEntry(e) {
      if (!settings.enabled || !e || exempt(e.executorId)) return null;
      const c = classify(e, { roleBits: (id) => actions.roleBits?.(id) ?? 0n });
      if (!c) return null;
      return record(e.executorId, c.rule, c.weight, e, c);
    },
    /** A message that pinged @everyone/@here: { authorId, webhookId, channelId, id, everyone }. */
    async handleMessage(m) {
      if (!settings.enabled || !m?.everyone) return null;
      const executor = m.webhookId || m.authorId;
      if (!m.webhookId && exempt(m.authorId)) return null;
      return record(executor, 'everyoneSpam', 1, { channelId: m.channelId, messageIds: [m.id], targetId: m.id }, {}, { isWebhook: !!m.webhookId });
    },
  };
}

// ---------------------------------------------------------------------------------------------------
// discord.js adapter
// ---------------------------------------------------------------------------------------------------
const plainChannel = (c) => ({
  id: c.id, name: c.name, type: c.type, parent_id: c.parentId || null, position: c.rawPosition ?? c.position ?? 0,
  topic: c.topic ?? null, nsfw: !!c.nsfw, rate_limit_per_user: c.rateLimitPerUser || 0, bitrate: c.bitrate ?? undefined, user_limit: c.userLimit ?? undefined,
  permission_overwrites: [...(c.permissionOverwrites?.cache?.values?.() || [])].map((o) => ({ id: o.id, type: o.type, allow: String(o.allow?.bitfield ?? 0n), deny: String(o.deny?.bitfield ?? 0n) })),
});
const plainRole = (r) => ({ id: r.id, name: r.name, color: r.color, hoist: r.hoist, mentionable: r.mentionable, permissions: String(r.permissions?.bitfield ?? 0n), position: r.position, managed: r.managed, everyone: r.id === r.guild?.id });

export function snapshotGuild(guild, at = Date.now()) {
  const channels = [...guild.channels.cache.values()].filter((c) => !c.isThread?.()).map(plainChannel);
  const roles = [...guild.roles.cache.values()].map(plainRole);
  return makeSnapshot({ channels, roles, at });
}

/** Security alert embed (also used for the owner DM). */
export function alertEmbed(r) {
  const p = r.punished || {};
  const did = r.isWebhook ? (p.webhook ? 'webhook deleted' : 'webhook could not be deleted')
    : !r.first ? 'already handled (repeat activity undone)'
      : p.skipped ? `not acted on: ${p.skipped}`
        : [p.stripped?.length ? `removed roles: ${p.stripped.map((id) => `<@&${id}>`).join(' ')}` : null, p.timedOut ? 'timed out 28 days' : null, p.kicked ? 'kicked (bot)' : null, p.error ? `failed: ${p.error}` : null, p.left?.length ? `could NOT remove: ${p.left.map((id) => `<@&${id}>`).join(' ')}` : null].filter(Boolean).join('\n') || 'nothing to remove';
  return {
    color: 0xE0192B,
    title: `🚨 Anti-nuke: ${r.label}`,
    description: `${r.isWebhook ? `Webhook \`${r.executor}\`` : `<@${r.executor}> (\`${r.executor}\`)`} hit the limit: **${r.count}** ${r.label} (limit ${r.max} in ${r.windowSec}s).`,
    fields: [
      { name: 'Action on the executor', value: did.slice(0, 1024) },
      { name: 'Undone', value: (r.undone.length ? r.undone.map((x) => `• ${x}`).join('\n') : 'nothing to undo').slice(0, 1024) },
    ],
    footer: { text: 'RGF21 security • anti-nuke' },
    timestamp: new Date(r.at).toISOString(),
  };
}

export function createDiscordActions({ client, guildId, db, settings = ANTINUKE_DEFAULTS, log = console }) {
  const guild = () => client.guilds.cache.get(guildId);
  const me = () => guild()?.members?.me;
  const ok = (p) => p.then(() => true).catch((e) => { log.warn?.('[antinuke]', e?.code || '', e?.message || e); return false; });
  const reason = 'RGF21 anti-nuke';
  return {
    roleBits: (id) => guild()?.roles?.cache?.get(id)?.permissions?.bitfield ?? 0n,
    async punish(id) {
      const g = guild();
      if (!g || id === g.ownerId || id === client.user.id) return { skipped: 'owner or bot' };
      const m = await g.members.fetch(id).catch(() => null);
      if (!m) return { skipped: 'not a member any more' };
      const top = me()?.roles?.highest?.position ?? 0;
      const removable = [...m.roles.cache.values()].filter((r) => r.id !== g.id && !r.managed && r.position < top).map((r) => r.id);
      const out = { stripped: [], left: [] };
      if (removable.length) { if (await ok(m.roles.remove(removable, reason))) out.stripped = removable; }
      out.left = [...m.roles.cache.values()].filter((r) => r.id !== g.id && !out.stripped.includes(r.id)).map((r) => r.id);
      if (out.left.length) {
        if (m.user?.bot) out.kicked = await ok(m.kick(reason));
        else out.timedOut = await ok(m.timeout(settings.timeoutDays * 24 * 3600 * 1000 - 60_000, reason));
      }
      return out;
    },
    kick: async (id) => { const g = guild(); if (!g || id === g.ownerId || id === client.user.id) return false; const m = await g.members.fetch(id).catch(() => null); return m ? ok(m.kick(reason)) : false; },
    deleteWebhook: async (id) => ok(client.fetchWebhook(id).then((w) => w.delete(reason))),
    deleteChannel: async (id) => { const c = guild()?.channels?.cache?.get(id); return c ? ok(c.delete(reason)) : false; },
    deleteRole: async (id) => { const r = guild()?.roles?.cache?.get(id); return r && !r.managed ? ok(r.delete(reason)) : false; },
    deleteMessages: async (channelId, ids) => { const c = guild()?.channels?.cache?.get(channelId); if (c) for (const id of ids) await ok(c.messages.delete(id)); },
    setRolePermissions: async (id, bits) => { const r = guild()?.roles?.cache?.get(id); return r ? ok(r.setPermissions(BigInt(bits), reason)) : false; },
    removeMemberRoles: async (memberId, roleIds) => { const g = guild(); if (!g || memberId === g.ownerId) return false; const m = await g.members.fetch(memberId).catch(() => null); return m ? ok(m.roles.remove(roleIds, reason)) : false; },
    unban: async (id) => ok(guild().bans.remove(id, reason)),
    untimeout: async (id) => { const m = await guild().members.fetch(id).catch(() => null); return m ? ok(m.timeout(null, reason)) : false; },
    revertGuild: async (patch) => ok(client.rest.patch(`/guilds/${guildId}`, { body: patch, reason })),
    async restoreRole(s) {
      const g = guild();
      const r = await g.roles.create({ name: s.name, color: s.color, hoist: s.hoist, mentionable: s.mentionable, permissions: BigInt(s.permissions), reason }).catch((e) => { log.warn?.('[antinuke] role restore:', e?.message); return null; });
      if (r && s.position) await r.setPosition(Math.min(s.position, (me()?.roles?.highest?.position ?? 1) - 1)).catch(() => {});
      return r?.id || null;
    },
    async restoreChannel(s, idMap, snap) {
      const g = guild();
      const mapId = (id) => idMap.get(id) || id;
      const parent = s.parent_id ? mapId(s.parent_id) : null;
      const ch = await g.channels.create({
        name: s.name, type: s.type, topic: s.topic || undefined, nsfw: s.nsfw, rateLimitPerUser: s.rate_limit_per_user || undefined,
        bitrate: s.type === 2 ? s.bitrate : undefined, userLimit: s.type === 2 ? s.user_limit : undefined,
        parent: parent && g.channels.cache.has(parent) ? parent : undefined,
        permissionOverwrites: (s.permission_overwrites || []).map((o) => ({ id: mapId(o.id), type: o.type, allow: BigInt(o.allow), deny: BigInt(o.deny) }))
          .filter((o) => o.type === 1 || g.roles.cache.has(o.id)),
        position: s.position, reason,
      }).catch((e) => { log.warn?.('[antinuke] channel restore:', e?.message); return null; });
      // A restored category: move its surviving channels (now without a category) back under it.
      if (ch && s.type === 4) {
        for (const kid of Object.values(snap?.channels || {}).filter((x) => x.parent_id === s.id)) {
          const c = g.channels.cache.get(mapId(kid.id));
          if (c && !c.parentId) await c.setParent(ch.id, { lockPermissions: false, reason }).catch(() => {});
        }
      }
      return ch?.id || null;
    },
    async alert(report) {
      const g = guild();
      if (!g) return;
      const embed = alertEmbed(report);
      const id = db?.getKv?.(KV_SECURITY_CHANNEL);
      const ch = (id && g.channels.cache.get(id)) || g.channels.cache.find((c) => c.isTextBased?.() && String(c.name).toLowerCase().replace(/^[^\p{L}\p{N}]+/u, '') === SECURITY_CHANNEL);
      if (ch) await ch.send({ embeds: [embed], allowedMentions: { parse: [] } }).catch((e) => log.error?.('[antinuke] #security-logs post failed:', e?.message));
      else log.error?.('[antinuke] #security-logs not found');
      const owner = await client.users.fetch(g.ownerId).catch(() => null);
      await owner?.send({ content: `Security alert in **${g.name}**:`, embeds: [embed] }).catch((e) => log.warn?.('[antinuke] owner DM failed:', e?.message));
    },
  };
}

/** Wire it to a discord.js client: audit log entries, @everyone messages, snapshots. Returns { engine, stop }. */
export function startAntiNuke({ client, config, db, Events, onReport, log = console }) {
  const settings = config.antinuke || ANTINUKE_DEFAULTS;
  if (!settings.enabled) { log.log('[antinuke] disabled'); return { stop() {} }; }
  const actions = createDiscordActions({ client, guildId: config.guildId, db, settings, log });
  if (onReport) { const alert = actions.alert; actions.alert = async (r) => { try { onReport(r); } catch { /* log only */ } return alert(r); }; }
  const engine = createAntiNuke({ db, settings, actions, ownerId: () => client.guilds.cache.get(config.guildId)?.ownerId, botId: () => client.user?.id, log });
  const snap = () => { const g = client.guilds.cache.get(config.guildId); if (g) engine.saveSnapshot(snapshotGuild(g)); };
  // Snapshot before every change too: keep it current, but never right after a destructive burst (the snapshot must hold
  // what was deleted). So: periodic only, plus once at start.
  snap();
  const timer = setInterval(snap, settings.snapshotMinutes * 60 * 1000);
  const onAudit = (entry, guild) => {
    if (guild?.id !== config.guildId) return;
    engine.handleAuditEntry({ action: entry.action, executorId: entry.executorId, targetId: entry.targetId, changes: entry.changes, extra: entry.extra && typeof entry.extra === 'object' ? { count: entry.extra.count, removed: entry.extra.removed } : null })
      .catch((e) => log.error('[antinuke] audit entry failed:', e));
  };
  const onMessage = (m) => {
    if (m.guildId !== config.guildId || !m.mentions?.everyone) return;
    engine.handleMessage({ authorId: m.author?.id, webhookId: m.webhookId, channelId: m.channelId, id: m.id, everyone: true }).catch((e) => log.error('[antinuke] message failed:', e));
  };
  client.on(Events.GuildAuditLogEntryCreate, onAudit);
  client.on(Events.MessageCreate, onMessage);
  log.log(`[antinuke] on: ${Object.keys(settings.rules).length} rules, snapshot every ${settings.snapshotMinutes} min`);
  return { engine, stop() { clearInterval(timer); client.off(Events.GuildAuditLogEntryCreate, onAudit); client.off(Events.MessageCreate, onMessage); } };
}
