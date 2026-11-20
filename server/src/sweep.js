// Removes the role from expired users, (re)gives it to paid users who don't have it yet,
// and optionally DMs people whose Premium ends soon and won't renew by itself.
import { DAY_MS, unix } from './premium.js';

export async function runSweep({ db, roles, config, now = Date.now(), reconcile = true }) {
  const out = { revoked: 0, granted: 0, reminded: 0, errors: 0 };

  for (const u of db.expiredWithRole(now)) {
    try { if (await roles.revoke(u.discord_id)) { db.setHasRole(u.discord_id, false); out.revoked++; } }
    catch (e) { out.errors++; console.error(`[sweep] revoke ${u.discord_id}:`, e?.message || e); }
  }

  if (reconcile) {
    for (const u of db.activeWithoutRole(now)) {
      try { if (await roles.grant(u.discord_id)) { db.setHasRole(u.discord_id, true); out.granted++; } }
      catch (e) { out.errors++; console.error(`[sweep] grant ${u.discord_id}:`, e?.message || e); }
    }
  }

  if (config.reminderDays > 0 && roles.notify) {
    for (const u of db.dueReminders(now, now + config.reminderDays * DAY_MS)) {
      const ok = await roles.notify(u.discord_id,
        `⏰ Your RGF21 Premium ends <t:${unix(u.expires_at)}:R> (<t:${unix(u.expires_at)}:f>). ` +
        'Run `/premium` in the server to add 31 more days.');
      db.setReminderSent(u.discord_id, u.expires_at);   // once per expiry date, even if DMs are closed
      if (ok) out.reminded++;
    }
  }

  if (out.revoked || out.granted || out.reminded || out.errors) console.log('[sweep]', out);
  return out;
}
