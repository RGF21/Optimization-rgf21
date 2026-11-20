// Discord client + the role adapter used by the webhook, the sweep and the commands.
import { Client, GatewayIntentBits, Events, RESTJSONErrorCodes } from 'discord.js';
import { Agent } from 'undici';
import { isNamed } from './channel-names.js';

const STAFF_LOG_NAMES = ['referral-logs', 'bot-logs', 'staff-logs', 'premium-logs', 'ticket-logs'];
const NOT_FOUND = new Set([RESTJSONErrorCodes.UnknownMember, RESTJSONErrorCodes.UnknownUser]);

export function createBot(config) {
  const intents = [GatewayIntentBits.Guilds];
  if (config.memberJoinSync) intents.push(GatewayIntentBits.GuildMembers); // privileged: enable "Server Members Intent"
  // #vouches (src/vouches.js): read new messages there. Message Content is the limited intent already enabled.
  if (config.vouchesEnabled !== false) intents.push(GatewayIntentBits.GuildMessages, GatewayIntentBits.MessageContent);
  // Anti-nuke (src/antinuke.js): audit log entries (GuildModeration) and @everyone pings (GuildMessages).
  if (config.antinuke?.enabled) {
    intents.push(GatewayIntentBits.GuildModeration);
    if (!intents.includes(GatewayIntentBits.GuildMessages)) intents.push(GatewayIntentBits.GuildMessages);
  }
  // REST connection pool to discord.com: keep idle sockets open longer (so the first click after a quiet
  // period doesn't pay for DNS + TCP + TLS), and fail a stuck connect fast so discord.js retries in time.
  const agent = new Agent({
    connect: { timeout: 4_000 },
    keepAliveTimeout: 120_000,
    keepAliveMaxTimeout: 600_000,
    connections: 8,
  });
  const client = new Client({ intents, rest: { agent, timeout: 10_000 } });

  async function member(discordId) {
    const guild = await client.guilds.fetch(config.guildId);
    try {
      return await guild.members.fetch({ user: discordId, force: true });
    } catch (e) {
      if (NOT_FOUND.has(e?.code)) return null;   // not in the server (yet)
      throw e;
    }
  }

  // "Member" unlocks the server (normally given by the Accept rules button). Buyers get it with Premium,
  // so someone who joined through the website's sign-in is never stuck behind the rules gate.
  const memberRoleId = (guild) => config.memberRoleId
    || guild.roles.cache.find((r) => !r.managed && r.name.toLowerCase() === 'member')?.id;

  /** Role adapter. grant/revoke return true when Discord now matches what we want. */
  const roles = {
    async grant(discordId) {
      const m = await member(discordId);
      if (!m) { console.warn(`[roles] ${discordId} is not in the server - role given when they join`); return false; }
      if (!m.roles.cache.has(config.premiumRoleId)) await m.roles.add(config.premiumRoleId, 'RGF21 Premium paid');
      const mid = memberRoleId(m.guild);
      if (mid && !m.roles.cache.has(mid)) await m.roles.add(mid, 'Premium buyer: server access').catch((e) => console.warn('[roles] Member role add failed:', e?.message || e));
      return true;
    },
    async revoke(discordId) {
      const m = await member(discordId);
      if (!m) return true;                         // nobody to take it from
      if (m.roles.cache.has(config.premiumRoleId)) await m.roles.remove(config.premiumRoleId, 'RGF21 Premium expired');
      return true;
    },
    async notify(discordId, text) {
      try {
        const u = await client.users.fetch(discordId);
        await u.send(text);
        return true;
      } catch { return false; }                    // DMs closed - not an error
    },
    /** Posts a line to the staff log channel (REFERRAL_LOG_CHANNEL, else the first staff log channel by name). */
    async staffLog(text) {
      const guild = await client.guilds.fetch(config.guildId);
      const ch = (config.referralLogChannel && guild.channels.cache.get(config.referralLogChannel))
        || STAFF_LOG_NAMES.map((n) => guild.channels.cache.find((c) => c.isTextBased?.() && isNamed(c, n))).find(Boolean);
      if (!ch) return false;
      await ch.send({ content: text, allowedMentions: { parse: [] } });
      return true;
    },
  };

  return { client, roles, Events, memberRoleId };
}
