#!/usr/bin/env node
// One-time RGF21 rename for Discord (idempotent): bot username + avatar, server name + icon,
// role names that still say "Cali", application icon/description. IDs never change.
// Usage: node scripts/rebrand-discord.js [--dry-run]   (logo: LOGO_FILE or /var/www/cali-assets/logo.png)
import 'dotenv/config';
import fs from 'node:fs';

const TOKEN = process.env.DISCORD_TOKEN;
const GUILD = process.env.DISCORD_GUILD_ID;
const DRY = process.argv.includes('--dry-run');
const NAME = 'RGF21';
const LOGO_FILE = process.env.LOGO_FILE || '/var/www/cali-assets/logo.png';
if (!TOKEN || !GUILD) { console.error('DISCORD_TOKEN and DISCORD_GUILD_ID are required'); process.exit(1); }
const API = 'https://discord.com/api/v10';

async function api(method, path, body) {
  if (DRY && method !== 'GET') { console.log(`[dry-run] ${method} ${path}`, body ? Object.keys(body).join(',') : ''); return {}; }
  for (let i = 0; i < 4; i++) {
    const r = await fetch(API + path, { method, headers: { Authorization: `Bot ${TOKEN}`, 'Content-Type': 'application/json', 'X-Audit-Log-Reason': 'Rename to RGF21' }, body: body ? JSON.stringify(body) : undefined });
    if (r.status === 429) { const j = await r.json(); if ((j.retry_after || 0) > 60) throw new Error(`${method} ${path} rate limited for ${Math.round(j.retry_after)}s`); await new Promise((s) => setTimeout(s, (j.retry_after || 1) * 1000 + 200)); continue; }
    if (r.status === 204) return {};
    const j = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(`${method} ${path} -> ${r.status} ${JSON.stringify(j)}`);
    return j;
  }
  throw new Error('rate limited');
}
const step = async (label, fn) => { try { const out = await fn(); console.log('OK  ', label, out || ''); } catch (e) { console.log('FAIL', label, String(e.message || e)); } };
const logo = `data:image/png;base64,${fs.readFileSync(LOGO_FILE).toString('base64')}`;
const rebrand = (s) => s.replace(/cali\s*tweaks?|cali\s*premium|\bcali\b/ig, NAME).replace(/RGF21\s+RGF21/g, NAME).trim();

const me = await api('GET', '/users/@me');
await step(`bot user "${me.username}" -> "${NAME}" + avatar`, async () => {
  const body = { avatar: logo };
  if (me.username !== NAME) body.username = NAME;
  const u = await api('PATCH', '/users/@me', body);
  return u.username ? `now ${u.username}` : '';
});

const guild = await api('GET', `/guilds/${GUILD}`);
await step(`server "${guild.name}" -> "${NAME}" + icon`, async () => {
  const g = await api('PATCH', `/guilds/${GUILD}`, { name: NAME, icon: logo });
  return g.name ? `now ${g.name}` : '';
});

const roles = await api('GET', `/guilds/${GUILD}/roles`);
for (const r of roles.filter((x) => /cali/i.test(x.name))) {
  const to = rebrand(r.name) || NAME;
  await step(`role "${r.name}" (${r.id}${r.managed ? ', managed' : ''}) -> "${to}"`, () => api('PATCH', `/guilds/${GUILD}/roles/${r.id}`, { name: to }).then((x) => (x.name ? `now ${x.name}` : '')));
}

const channels = await api('GET', `/guilds/${GUILD}/channels`);
for (const c of channels.filter((x) => /cali/i.test(x.name))) {
  const to = rebrand(c.name).toLowerCase().replace(/\s+/g, '-');
  await step(`channel "${c.name}" -> "${to}"`, () => api('PATCH', `/channels/${c.id}`, { name: c.type === 4 || c.type === 2 ? rebrand(c.name) : to }));
}

await step('application icon + description', async () => {
  const a = await api('PATCH', '/applications/@me', { icon: logo, description: 'The RGF21 bot: RGF21 Premium, tickets and referrals. Windows, tuned for games - https://rgf21.com' });
  return a.name ? `app name is "${a.name}" (the name itself can only be changed in the Developer Portal)` : '';
});
