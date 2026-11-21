// Creates the private #command-log channel: only the server owner and the bot can see it.
// - no category (so no category permissions are inherited), placed at the end of the channel list
// - @everyone: deny View Channel; every existing role: deny View Channel (incl. Admin / Moderator / bot roles)
// - member overwrites: the server owner (View + Read History) and the bot (View, Send, Embed Links, Read History)
// Members with Administrator still see every channel (Discord ignores overwrites for them): this script lists them.
// Stores the id in kv command_log_channel_id. Safe to re-run: an existing channel is re-linked, never changed
// (pass --fix-permissions to reset its overwrites to the above).
//   node scripts/create-command-log-channel.js [--dry-run] [--fix-permissions]
import 'dotenv/config';
import { openDb } from '../src/db.js';
import { isNamed } from '../src/channel-names.js';
import { COMMAND_LOG_CHANNEL, KV_COMMAND_LOG_CHANNEL, COMMAND_LOG_TOPIC, commandLogOverwrites } from '../src/command-log.js';

const dry = process.argv.includes('--dry-run');
const fix = process.argv.includes('--fix-permissions');
const TOKEN = (process.env.DISCORD_TOKEN || '').trim();
const GUILD = (process.env.DISCORD_GUILD_ID || '').trim();
if (!TOKEN || !GUILD) { console.error('DISCORD_TOKEN and DISCORD_GUILD_ID are required (.env)'); process.exit(2); }
const NAME = `🔒・${COMMAND_LOG_CHANNEL}`;
const P = { View: 1n << 10n, Send: 1n << 11n, Embed: 1n << 14n, History: 1n << 16n, Admin: 1n << 3n };

async function api(method, path, body) {
  const r = await fetch(`https://discord.com/api/v10${path}`, {
    method, headers: { Authorization: `Bot ${TOKEN}`, 'Content-Type': 'application/json', 'X-Audit-Log-Reason': 'RGF21: private command log (owner + bot only)' },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!r.ok) throw new Error(`${method} ${path} -> ${r.status} ${(await r.text()).slice(0, 200)}`);
  return r.status === 204 ? null : r.json();
}

{
  const guild = await api('GET', `/guilds/${GUILD}`);
  const me = await api('GET', '/users/@me');
  const roles = await api('GET', `/guilds/${GUILD}/roles`);
  const channels = await api('GET', `/guilds/${GUILD}/channels`);
  const overwrites = commandLogOverwrites({ guildId: GUILD, ownerId: guild.owner_id, botId: me.id, roleIds: roles.map((r) => r.id) });

  const adminRoles = roles.filter((r) => BigInt(r.permissions) & P.Admin);
  console.log(`owner: ${guild.owner_id}; bot: ${me.id}`);
  console.log(`roles with Administrator (they bypass channel overwrites): ${adminRoles.map((r) => `${r.name} (${r.id})`).join(', ') || 'none'}`);
  try {
    const members = await api('GET', `/guilds/${GUILD}/members?limit=1000`);
    const ids = new Set(adminRoles.map((r) => r.id));
    for (const m of members) if (m.roles.some((r) => ids.has(r))) console.log(`  administrator: ${m.user.username} (${m.user.id})${m.user.id === guild.owner_id ? ' = owner' : ''}`);
  } catch (e) { console.log('  (member list not readable:', e.message, ')'); }

  let ch = channels.find((c) => c.type === 0 && isNamed(c, COMMAND_LOG_CHANNEL));
  if (ch) {
    console.log(`#${COMMAND_LOG_CHANNEL} exists (${ch.id})${fix ? '' : ': only storing its id'}`);
    if (fix && !dry) { await api('PATCH', `/channels/${ch.id}`, { permission_overwrites: overwrites, parent_id: null }); console.log('permissions reset'); }
  } else if (dry) {
    console.log(`[dry-run] would create ${NAME} (no category, at the end) with ${overwrites.length} overwrites:`);
    for (const o of overwrites) console.log(`  ${o.type ? 'member' : 'role'} ${o.id} allow ${o.allow} deny ${o.deny}`);
    process.exit(0);
  } else {
    const maxPos = Math.max(0, ...channels.map((c) => c.position || 0));
    ch = await api('POST', `/guilds/${GUILD}/channels`, { name: NAME, type: 0, topic: COMMAND_LOG_TOPIC, permission_overwrites: overwrites, position: maxPos + 1 });
    console.log(`created ${ch.name} (${ch.id})`);
  }
  if (!dry && ch) {
    const db = openDb((process.env.DATABASE_PATH || './data/premium.db').trim());
    try { db.setKv(KV_COMMAND_LOG_CHANNEL, ch.id); console.log(`stored ${KV_COMMAND_LOG_CHANNEL} = ${ch.id}`); } finally { db.close(); }
  }
}
