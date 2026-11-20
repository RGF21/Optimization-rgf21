// Staff command /referralinfo user:<member> - one member's referral code, signups, purchases, the people
// they referred and their reward status. Admin/Moderator only: default_member_permissions (Timeout
// Members, which the Moderator role has) plus a role check at run time. Replies are ephemeral.
// The user option autocompletes from the server: Discord username, global (display) name or server
// nickname, case-insensitive, anywhere in the name.
import { SlashCommandBuilder, PermissionFlagsBits, MessageFlags } from 'discord.js';
import { isStaff } from './tickets.js';
import { referralStats, referralLink } from './referral.js';
import { planByKey } from './plans.js';
import { logHandlerError, isGoneInteraction } from './interactions.js';

export const REFERRALINFO = 'referralinfo';

export function referralInfoDefinition() {
  return new SlashCommandBuilder().setName(REFERRALINFO).setDescription('Staff: referral code, signups, purchases and reward of a member')
    .setDefaultMemberPermissions(PermissionFlagsBits.ModerateMembers)
    .addStringOption((o) => o.setName('user').setDescription('Member: username, display name or server nickname').setRequired(true).setAutocomplete(true));
}

const lc = (s) => String(s || '').toLowerCase();
/** Does a member match the search text (username, global name or nickname, case-insensitive substring)? */
export function memberMatches(m, query) {
  const q = lc(query).trim().replace(/^@/, '');
  if (!q) return true;
  return [m.user?.username, m.user?.globalName, m.nickname].some((x) => lc(x).includes(q));
}
/** Exact (case-insensitive) match on any of the three names. */
const memberExact = (m, query) => { const q = lc(query).trim().replace(/^@/, ''); return [m.user?.username, m.user?.globalName, m.nickname].some((x) => lc(x) === q); };
export const memberLabel = (m) => {
  const shown = m.nickname || m.user?.globalName || m.user?.username || m.id;
  return `${shown}${m.user?.username && m.user.username !== shown ? ` (@${m.user.username})` : ''}`.slice(0, 100);
};

/**
 * Searches the server's members. Uses the member cache (refreshed at most every 10 minutes) plus
 * Discord's member search (prefix on username / nickname), deduplicated.
 */
export function createMemberSearch({ now = () => Date.now() } = {}) {
  let fetchedAt = 0;
  let fetching = null;
  async function warm(guild) {
    if (now() - fetchedAt < 10 * 60 * 1000) return;
    if (!fetching) {
      fetching = guild.members.fetch({ time: 5000 }).then(() => { fetchedAt = now(); }).catch(() => { fetchedAt = now() - 9 * 60 * 1000; }).finally(() => { fetching = null; });
    }
    await Promise.race([fetching, new Promise((r) => setTimeout(r, 1200))]);
  }
  return async function search(guild, query, limit = 25, preferIds = []) {
    await warm(guild);
    const out = new Map();
    const cache = [...guild.members.cache.values()].filter((m) => !m.user?.bot);
    for (const id of preferIds) { const m = guild.members.cache.get(id); if (m && memberMatches(m, query)) out.set(m.id, m); }
    const hits = cache.filter((m) => memberMatches(m, query))
      .sort((a, b) => Number(memberExact(b, query)) - Number(memberExact(a, query)) || memberLabel(a).localeCompare(memberLabel(b)));
    for (const m of hits) { if (out.size >= limit) break; out.set(m.id, m); }
    if (String(query || '').trim() && out.size < limit) {
      try {
        const r = await guild.members.search({ query: String(query).trim().replace(/^@/, '').slice(0, 32), limit });
        for (const m of r.values()) { if (out.size >= limit) break; if (!m.user?.bot) out.set(m.id, m); }
      } catch { /* search is best effort */ }
    }
    return [...out.values()].slice(0, limit);
  };
}

const day = (ms) => (ms ? `<t:${Math.floor(ms / 1000)}:d>` : '-');
const STATUS = { pending: 'signed up, not bought', paid: 'bought', refunded: 'refunded' };

/** The reply text for one member (pure, testable). `names` maps discord id -> username. */
export function referralInfoText({ db, config, userId, label, names = {} }) {
  const u = db.getUser(userId);
  const st = referralStats(db, userId);
  const rows = db.referralsBy(userId);
  const days = config.referralRewardDays ?? 30;
  const rewardRow = rows.find((r) => r.rewarded);
  const lines = [
    `**Referral info for <@${userId}>**${label ? ` - ${label}` : ''}`,
    `Code: ${u?.ref_code ? `\`${u.ref_code}\` - ${referralLink(config, u.ref_code)}` : 'none yet (created the first time they open /referral or their account page)'}`,
    `Signed up with their link: **${st.signups}** · Bought Premium: **${st.paid}**${st.refunded ? ` · Refunded: **${st.refunded}**` : ''} · Not bought yet: **${st.pending}**`,
    `${days}-day reward: ${st.rewardAt ? `**received** ${day(st.rewardAt)}${rewardRow ? ` (for <@${rewardRow.referred_id}>)` : ''}` : '**not received yet**'}`,
  ];
  const buyers = rows.filter((r) => r.status !== 'pending');
  if (buyers.length) {
    lines.push('', `**Referred buyers** (${buyers.length}):`);
    for (const r of buyers.slice(0, 15)) {
      const plan = planByKey(config, r.plan)?.name || (r.plan || '-');
      lines.push(`• <@${r.referred_id}>${names[r.referred_id] ? ` @${names[r.referred_id]}` : ''} - ${day(r.paid_at || r.created_at)} - ${plan} - ${STATUS[r.status] || r.status}${r.rewarded ? ' - gave the reward' : ''}`);
    }
    if (buyers.length > 15) lines.push(`…and ${buyers.length - 15} more.`);
  } else {
    lines.push('', 'No referred buyers yet.');
  }
  const pending = rows.filter((r) => r.status === 'pending');
  if (pending.length) lines.push(`Signed up, not bought yet: ${pending.slice(0, 10).map((r) => `<@${r.referred_id}>`).join(' ')}${pending.length > 10 ? ` +${pending.length - 10}` : ''}`);
  return lines.join('\n').slice(0, 1990);
}

/** Interaction handler for /referralinfo (autocomplete + command). */
export function createReferralInfoHandlers({ db, config, search = createMemberSearch(), log = console }) {
  const roleId = (guild, id, name) => id || guild?.roles?.cache?.find?.((r) => r.name === name)?.id || null;
  const staff = (i) => isStaff({ roleIds: [...(i.member?.roles?.cache?.keys?.() || i.member?.roles || [])], permissions: i.memberPermissions },
    { modRoleId: roleId(i.guild, config.modRoleId, 'Moderator'), adminRoleId: roleId(i.guild, config.adminRoleId, 'Admin') });

  async function autocomplete(i) {
    if (!i.guild || !staff(i)) return i.respond([]);
    const q = String(i.options.getFocused() || '');
    const prefer = q.trim() ? [] : db.topReferrers(25).map((r) => r.referrer_id);
    const members = await search(i.guild, q, 25, prefer);
    return i.respond(members.map((m) => ({ name: memberLabel(m), value: m.id })));
  }

  async function run(i) {
    if (!i.guild || !staff(i)) return i.reply({ flags: MessageFlags.Ephemeral, content: 'This command is for Admins and Moderators.' });
    await i.deferReply({ flags: MessageFlags.Ephemeral });
    const raw = String(i.options.getString('user', true) || '').trim();
    const mention = /^<@!?(\d{17,20})>$/.exec(raw);
    let userId = mention ? mention[1] : /^\d{17,20}$/.test(raw) ? raw : null;
    let member = null;
    if (userId) member = await i.guild.members.fetch(userId).catch(() => null);
    else {
      const hits = await search(i.guild, raw, 25);
      member = hits.find((m) => memberExact(m, raw)) || hits[0] || null;
      userId = member?.id || null;
    }
    if (!userId) return i.editReply({ content: `No member found for "${raw.slice(0, 50)}". Try their username, display name or server nickname.` });
    let label = member ? memberLabel(member) : '';
    if (!member) { const u = await i.client.users.fetch(userId).catch(() => null); if (u) label = `@${u.username} (not in the server)`; }
    const names = {};
    const ids = db.referralsBy(userId).filter((r) => r.status !== 'pending').slice(0, 15).map((r) => r.referred_id);
    await Promise.all(ids.map(async (id) => {
      const m = i.guild.members.cache.get(id);
      const u = m?.user || await i.client.users.fetch(id).catch(() => null);
      if (u?.username) names[id] = u.username;
    }));
    return i.editReply({ content: referralInfoText({ db, config, userId, label, names }), allowedMentions: { parse: [] } });
  }

  return async function onInteraction(i) {
    if (i.commandName !== REFERRALINFO) return;
    if (config.guildId && i.guildId && i.guildId !== config.guildId) return;
    try {
      if (i.isAutocomplete?.()) return await autocomplete(i);
      if (i.isChatInputCommand?.()) return await run(i);
    } catch (err) {
      logHandlerError(log, `[referralinfo] failed`, err);
      if (isGoneInteraction(err) || i.isAutocomplete?.()) return;
      try {
        if (i.deferred || i.replied) await i.editReply({ content: 'Something went wrong. Please try again in a minute.' });
        else await i.reply({ flags: MessageFlags.Ephemeral, content: 'Something went wrong. Please try again in a minute.' });
      } catch { /* expired */ }
    }
  };
}
