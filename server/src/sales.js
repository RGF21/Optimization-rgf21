// Staff-only #sales (STAFF category): one embed per Stripe event that is a sale or a change to one:
// new purchase, renewal, refund, cancellation scheduled / resumed, subscription ended.
// The webhook queues the sale in the same SQLite transaction that records the Stripe event
// (sales_posts, keyed by event id), so a Stripe re-delivery never posts twice; posting happens after
// the commit and failed posts are retried. Never contains card or email details.
import { defaultApi } from './updates.js';
import { money } from './plans.js';
import { isNamed } from './channel-names.js';

export const SALES_CHANNEL = 'sales';
export const KV_SALES_CHANNEL = 'sales_channel_id';
const LOGO = 'https://bot.rgf21.com/rgf21-icon.png?v=2';

const KINDS = {
  new:      { title: '💰 New Premium purchase', color: 0x3ddc84 },
  renewal:  { title: '🔁 Premium renewal', color: 0x5865f2 },
  refund:   { title: '↩️ Refund', color: 0xffb020 },
  partial_refund: { title: '↩️ Partial refund', color: 0xffb020 },
  cancel:   { title: '🛑 Cancellation scheduled', color: 0xe0192b },
  resume:   { title: '▶️ Cancellation undone', color: 0x3ddc84 },
  ended:    { title: '⏹️ Subscription ended', color: 0x6b6b78 },
};
export const SALE_KINDS = Object.keys(KINDS);

const ts = (ms) => `<t:${Math.floor(ms / 1000)}:F> (<t:${Math.floor(ms / 1000)}:R>)`;
const amountText = (cents, cur) => (cents == null ? '' : `${cents < 0 ? '-' : ''}${money(Math.abs(cents), cur || 'usd')}${cur && !['usd', 'eur'].includes(cur.toLowerCase()) ? ` ${cur.toUpperCase()}` : ''}`);

/**
 * Embed for one queued sale. `who` = { username, globalName } from Discord when known.
 * sale: { kind, discordId, plan, planName, amount, currency, expiresAt, days, referrerId, discountPct, subscriptionId, at }
 */
export function salesEmbed(sale, who = null) {
  const k = KINDS[sale.kind] || { title: 'Premium event', color: 0xe0192b };
  const name = who ? `${who.globalName && who.globalName !== who.username ? `${who.globalName} ` : ''}(@${who.username})` : '';
  const fields = [
    { name: 'Buyer', value: `<@${sale.discordId}>${name ? ` ${name}` : ''}\n\`${sale.discordId}\``, inline: true },
  ];
  if (sale.planName) fields.push({ name: 'Plan', value: sale.planName, inline: true });
  if (sale.amount != null) fields.push({ name: ['refund', 'partial_refund'].includes(sale.kind) ? 'Refunded' : 'Amount paid', value: amountText(sale.amount, sale.currency) || '-', inline: true });
  if (sale.kind === 'new' || sale.kind === 'renewal') {
    fields.push({ name: 'Type', value: sale.kind === 'new' ? 'New purchase' : 'Renewal', inline: true });
    fields.push({ name: 'Referral', value: sale.referrerId ? `Yes - referred by <@${sale.referrerId}>${sale.discountPct ? ` (${sale.discountPct}% off)` : ''}` : 'No', inline: true });
  }
  if (sale.days) fields.push({ name: 'Premium time', value: `${sale.days > 0 ? '+' : ''}${sale.days} days`, inline: true });
  if (sale.expiresAt != null) fields.push({ name: 'Premium until', value: sale.expiresAt > (sale.at || 0) ? ts(sale.expiresAt) : 'Not active', inline: false });
  if (sale.note) fields.push({ name: 'Note', value: String(sale.note).slice(0, 1000), inline: false });
  return {
    title: k.title, color: k.color, fields,
    footer: { text: `RGF21 staff • sales${sale.eventId ? ` • ${sale.eventId}` : ''}`, icon_url: LOGO },
    timestamp: new Date(sale.at || Date.now()).toISOString(),
  };
}

export function findSalesChannel(channels = []) {
  return (Array.isArray(channels) ? channels : []).find((c) => c.type === 0 && isNamed(c, SALES_CHANNEL));
}

/** Posts queued sales (oldest first). Safe to call often: one flush at a time, retries failed posts. */
export function createSalesPoster({ db, token, guildId, channelId = '', api = defaultApi, log = console, maxAttempts = 20 }) {
  let running = null;
  async function channel() {
    if (channelId) return channelId;
    const stored = db.getKv(KV_SALES_CHANNEL);
    if (stored) return stored;
    const ch = findSalesChannel(await api('GET', `/guilds/${guildId}/channels`, { token }));
    if (!ch) throw new Error(`#${SALES_CHANNEL} not found (run scripts/setup-discord.js)`);
    db.setKv(KV_SALES_CHANNEL, ch.id);
    return ch.id;
  }
  async function who(id) {
    try { const u = await api('GET', `/users/${id}`, { token }); return u?.username ? { username: u.username, globalName: u.global_name || '' } : null; }
    catch { return null; }
  }
  async function run() {
    const rows = db.pendingSales(maxAttempts);
    if (!rows.length) return { posted: 0 };
    let posted = 0;
    const id = await channel();
    for (const r of rows) {
      let sale; try { sale = JSON.parse(r.payload); } catch { db.markSaleFailed(r.event_id, 'bad payload'); continue; }
      try {
        const msg = await api('POST', `/channels/${id}/messages`, { token, body: { embeds: [salesEmbed({ ...sale, eventId: r.event_id }, await who(sale.discordId))], allowed_mentions: { parse: [] } } });
        db.markSalePosted(r.event_id, msg?.id || null);
        posted++;
      } catch (e) {
        db.markSaleFailed(r.event_id, String(e?.message || e).slice(0, 300));
        log.error?.('[sales] post failed (will retry):', e?.message || e);
        if (/-> 404/.test(String(e?.message))) db.setKv(KV_SALES_CHANNEL, '');   // channel gone: look it up again
        break;
      }
    }
    return { posted };
  }
  return {
    flush() {
      if (!token || !guildId) return Promise.resolve({ posted: 0 });
      if (!running) running = run().catch((e) => { log.error?.('[sales] flush failed:', e?.message || e); return { posted: 0 }; }).finally(() => { running = null; });
      return running;
    },
  };
}
