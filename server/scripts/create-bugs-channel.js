// Creates the staff-only #bugs channel (STAFF category) for automatic bug reports, with exactly the
// same permission overwrites as #staff-updates (staff read + react, only the bot posts), and stores its
// id in the kv table (bugs_channel_id) like setup-discord.js does for #staff-updates and #sales.
// Safe to re-run: an existing #bugs is only re-linked (its id stored), never recreated or changed.
//   node scripts/create-bugs-channel.js [--dry-run]
import 'dotenv/config';
import { openDb } from '../src/db.js';
import { isNamed } from '../src/channel-names.js';
import { STAFF_UPDATES_CHANNEL } from '../src/staff-updates.js';
import { BUGS_CHANNEL, KV_BUGS_CHANNEL, BUGS_TOPIC } from '../src/bugs.js';

const dry = process.argv.includes('--dry-run');
const TOKEN = (process.env.DISCORD_TOKEN || '').trim();
const GUILD = (process.env.DISCORD_GUILD_ID || '').trim();
if (!TOKEN || !GUILD) { console.error('DISCORD_TOKEN and DISCORD_GUILD_ID are required (.env)'); process.exit(2); }
const NAME = `🐞・${BUGS_CHANNEL}`;

async function api(method, path, body) {
  const r = await fetch(`https://discord.com/api/v10${path}`, {
    method, headers: { Authorization: `Bot ${TOKEN}`, 'Content-Type': 'application/json', 'X-Audit-Log-Reason': 'RGF21: staff-only bug reports channel' },
    body: body ? JSON.stringify(body) : undefined,
  });
  if (!r.ok) throw new Error(`${method} ${path} -> ${r.status} ${(await r.text()).slice(0, 200)}`);
  return r.status === 204 ? null : r.json();
}

const channels = await api('GET', `/guilds/${GUILD}/channels`);
const staff = channels.find((c) => c.type === 0 && isNamed(c, STAFF_UPDATES_CHANNEL));
if (!staff) { console.error(`#${STAFF_UPDATES_CHANNEL} not found: run scripts/setup-discord.js first`); process.exit(1); }
let bugs = channels.find((c) => c.type === 0 && isNamed(c, BUGS_CHANNEL));
if (bugs) console.log(`#${BUGS_CHANNEL} already exists (${bugs.id}); not changing it`);
else if (dry) console.log(`[dry-run] would create ${NAME} in category ${staff.parent_id} with ${staff.permission_overwrites.length} overwrites copied from #${STAFF_UPDATES_CHANNEL}`);
else {
  const ow = staff.permission_overwrites.map((o) => ({ id: o.id, type: o.type, allow: String(o.allow), deny: String(o.deny) }));
  bugs = await api('POST', `/guilds/${GUILD}/channels`, { name: NAME, type: 0, parent_id: staff.parent_id, topic: BUGS_TOPIC, permission_overwrites: ow });
  // Put it right after #staff-updates.
  try { await api('PATCH', `/guilds/${GUILD}/channels`, [{ id: bugs.id, position: (staff.position ?? 0) + 1 }]); } catch (e) { console.warn('position not set:', e.message); }
  console.log(`created ${bugs.name} (${bugs.id})`);
}
if (bugs && !dry) {
  const db = openDb((process.env.DATABASE_PATH || './data/premium.db').trim());
  try { db.setKv(KV_BUGS_CHANNEL, bugs.id); console.log(`stored ${KV_BUGS_CHANNEL} = ${bugs.id}`); } finally { db.close(); }
}
