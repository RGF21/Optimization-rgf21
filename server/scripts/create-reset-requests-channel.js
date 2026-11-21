// Creates the private #reset-requests channel for /resetpc approvals (src/reset-requests.js), in the STAFF
// category next to #staff-updates. Overwrites (explicit, so nothing is inherited from the category):
// - @everyone: deny View Channel
// - the bot: View, Send, Embed Links, Read History (it posts the requests). Pinning the explainer needs Manage
//   Messages, which the bot doesn't have server-wide; if the pin fails, pin it by hand.
// - Admin role, Moderator role (if it exists) and the owner (OWNER_USER_ID): View + Read History, deny Send
//   (the Approve / Deny buttons work without Send, so the channel stays clean)
// Stores the id in kv reset_requests_channel_id and pins a one-line explainer. Safe to re-run: an existing channel
// is re-linked, never changed (pass --fix-permissions to reset its overwrites to the above).
//   node scripts/create-reset-requests-channel.js [--dry-run] [--fix-permissions]
import 'dotenv/config';
import { openDb } from '../src/db.js';
import { isNamed, baseName } from '../src/channel-names.js';
import { RESET_CHANNEL, KV_RESET_CHANNEL, RESET_TOPIC, DEFAULT_OWNER_ID } from '../src/reset-requests.js';
import { STAFF_UPDATES_CHANNEL } from '../src/staff-updates.js';

const dry = process.argv.includes('--dry-run');
const fix = process.argv.includes('--fix-permissions');
const TOKEN = (process.env.DISCORD_TOKEN || '').trim();
const GUILD = (process.env.DISCORD_GUILD_ID || '').trim();
const OWNER = (process.env.OWNER_USER_ID || DEFAULT_OWNER_ID).trim();
if (!TOKEN || !GUILD) { console.error('DISCORD_TOKEN and DISCORD_GUILD_ID are required (.env)'); process.exit(2); }
const NAME = `🔄・${RESET_CHANNEL}`;
const P = { View: 1n << 10n, Send: 1n << 11n, Embed: 1n << 14n, History: 1n << 16n, Threads: (1n << 35n) | (1n << 36n) | (1n << 38n) };
const s = (n) => String(n);

async function api(method, path, body) {
  const r = await fetch(`https://discord.com/api/v10${path}`, {
    method, headers: { Authorization: `Bot ${TOKEN}`, 'Content-Type': 'application/json', 'X-Audit-Log-Reason': 'RGF21: private PC reset request queue' },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!r.ok) throw new Error(`${method} ${path} -> ${r.status} ${(await r.text()).slice(0, 200)}`);
  return r.status === 204 ? null : r.json();
}

export function resetChannelOverwrites({ guildId, botId, ownerId, adminRoleId, modRoleId }) {
  const read = { allow: s(P.View | P.History), deny: s(P.Send | P.Threads) };
  const out = [
    { id: guildId, type: 0, allow: '0', deny: s(P.View) },
    { id: botId, type: 1, allow: s(P.View | P.Send | P.Embed | P.History), deny: '0' },
    { id: ownerId, type: 1, ...read },
  ];
  if (adminRoleId) out.push({ id: adminRoleId, type: 0, ...read });
  if (modRoleId) out.push({ id: modRoleId, type: 0, ...read });
  return out;
}

{
  const me = await api('GET', '/users/@me');
  const roles = await api('GET', `/guilds/${GUILD}/roles`);
  const channels = await api('GET', `/guilds/${GUILD}/channels`);
  const byName = (n) => roles.find((r) => !r.managed && r.name.toLowerCase() === n);
  const adminRoleId = (process.env.ADMIN_ROLE_ID || '').trim() || byName('admin')?.id;
  const modRoleId = (process.env.MOD_ROLE_ID || '').trim() || byName('moderator')?.id;
  const overwrites = resetChannelOverwrites({ guildId: GUILD, botId: me.id, ownerId: OWNER, adminRoleId, modRoleId });
  const staffUpdates = channels.find((c) => c.type === 0 && isNamed(c, STAFF_UPDATES_CHANNEL));
  const parent = staffUpdates?.parent_id || channels.find((c) => c.type === 4 && baseName(c.name) === 'staff')?.id || null;
  console.log(`bot ${me.id}; owner ${OWNER}; admin role ${adminRoleId || '-'}; moderator role ${modRoleId || '-'}; category ${parent || 'none'}`);

  let ch = channels.find((c) => c.type === 0 && isNamed(c, RESET_CHANNEL));
  let created = false;
  if (ch) {
    console.log(`#${RESET_CHANNEL} exists (${ch.id})${fix ? '' : ': only storing its id'}`);
    if (fix && !dry) { await api('PATCH', `/channels/${ch.id}`, { permission_overwrites: overwrites }); console.log('permissions reset'); }
  } else if (dry) {
    console.log(`[dry-run] would create ${NAME} in ${parent || 'no category'} with ${overwrites.length} overwrites:`);
    for (const o of overwrites) console.log(`  ${o.type ? 'member' : 'role'} ${o.id} allow ${o.allow} deny ${o.deny}`);
    process.exit(0);
  } else {
    const position = staffUpdates ? staffUpdates.position + 1 : undefined;
    ch = await api('POST', `/guilds/${GUILD}/channels`, { name: NAME, type: 0, topic: RESET_TOPIC, parent_id: parent, permission_overwrites: overwrites, ...(position != null ? { position } : {}) });
    created = true;
    console.log(`created ${ch.name} (${ch.id})`);
  }
  if (!dry && ch) {
    const db = openDb((process.env.DATABASE_PATH || './data/premium.db').trim());
    try { db.setKv(KV_RESET_CHANNEL, ch.id); console.log(`stored ${KV_RESET_CHANNEL} = ${ch.id}`); } finally { db.close(); }
    if (created) {
      const msg = await api('POST', `/channels/${ch.id}/messages`, { content: '🔄 PC reset requests appear here. **Approve** or **Deny** - the member gets a DM either way.', allowed_mentions: { parse: [] } });
      await api('PUT', `/channels/${ch.id}/pins/${msg.id}`).then(() => console.log('explainer pinned')).catch((e) => console.log('pin failed:', e.message));
    }
  }
}
