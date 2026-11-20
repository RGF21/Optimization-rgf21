// Turns Stripe events into Premium time. Pure logic + injected dependencies, so it can be unit-tested.
import { extendExpiry, shortenExpiry, isActive } from './premium.js';
import { invoiceDays, subscriptionPlan, planByKey } from './plans.js';

const log = (...a) => console.log('[webhook]', ...a);

// Invoices that mean "a new paid period": the first one and each renewal. Proration invoices
// (billing_reason 'subscription_update') do NOT add time. How many days a paid invoice adds follows
// its plan (src/plans.js): 31 for monthly, 92 for 3 months, 366 for yearly.
const PERIOD_REASONS = new Set(['subscription_create', 'subscription_cycle']);

const idOf = (x) => (x && typeof x === 'object' ? x.id : x) || null;

/** Works with both the newer (2025-03-31 "basil"+) and older invoice shapes. */
function invoiceSubscription(inv) {
  return idOf(inv.parent?.subscription_details?.subscription) || idOf(inv.subscription) || null;
}
function invoiceDiscordId(inv) {
  return inv.parent?.subscription_details?.metadata?.discord_id
      || inv.subscription_details?.metadata?.discord_id
      || inv.metadata?.discord_id
      || null;
}

/**
 * @param {object} deps
 * @param {ReturnType<import('./db.js').openDb>} deps.db
 * @param {{grant:(id:string)=>Promise<boolean>, revoke:(id:string)=>Promise<boolean>, notify?:(id:string,text:string)=>Promise<boolean>}} deps.roles
 * @param {import('stripe').Stripe | {subscriptions:{retrieve:Function}}} deps.stripe
 * @param {{daysPerPayment:number, paymentMode:string, revokeOnRefund:boolean}} deps.config
 * @param {() => number} [deps.now]
 */
export function createWebhookHandler({ db, roles, stripe, config, now = () => Date.now(), sales = null }) {
  const days = config.daysPerPayment ?? 31;
  const rewardDays = config.referralRewardDays ?? 30;
  /** Queues one #sales post for this Stripe event (same transaction as the event id, so never twice). */
  function queueSale(tx, event, sale) {
    if (!db.queueSale) return;
    const planName = sale.plan ? (planByKey(config, sale.plan)?.name || sale.plan) : null;
    db.queueSale(event.id, { ...sale, planName, at: now() }, now());
    if (sales && !tx.salesQueued) { tx.salesQueued = true; tx.after.push(() => sales.flush()); }
  }
  /** Referral shown on a new purchase: who referred them (unless that referral was refunded). */
  function saleReferral(discordId) {
    const ref = db.getReferral ? db.getReferral(discordId) : null;
    return ref && ref.status !== 'refunded' && ref.referrer_id !== discordId ? { referrerId: ref.referrer_id, discountPct: ref.discount_pct || 0 } : {};
  }
  const staffLog = (text) => (roles.staffLog ? safe(() => roles.staffLog(text)) : Promise.resolve(false));

  /**
   * Referral bookkeeping for a PAID checkout (runs inside the event transaction).
   * The referred user's first paid purchase marks the referral paid; if the referrer has never had
   * their one-time reward, they get +rewardDays (same stacking as a purchase) and the Premium role.
   */
  function handleReferralPaid(tx, { discordId, session, event }) {
    if (config.referralEnabled === false) return;
    const t = now();
    let ref = db.getReferral(discordId);
    const metaReferrer = session.metadata?.referrer_id;
    if (!ref && metaReferrer && metaReferrer !== discordId) {
      // Binding row missing (should not happen): rebuild it from the Checkout metadata.
      db.upsertPendingReferral({ referred_id: discordId, referrer_id: metaReferrer, code: session.metadata?.ref_code || null,
        discount_pct: Number(session.metadata?.referral_discount_pct) || 0, checkout_id: session.id || null }, t);
      ref = db.getReferral(discordId);
    }
    if (!ref || ref.status !== 'pending') return;
    if (ref.referrer_id === discordId) return;                         // self-referral
    if (db.purchasesBefore(discordId, ref.created_at) > 0) {           // bought before the referral binding
      log(`referral: ${discordId} was not a new buyer - no reward`);
      return;
    }
    if (!db.markReferralPaid(discordId, event.id, t)) return;          // already handled (idempotent per referred user)
    tx.result.referral = { referrerId: ref.referrer_id, rewarded: false };
    const referrerId = ref.referrer_id;
    db.ensureUser(referrerId, t);
    if (!db.claimReferralReward(referrerId, t)) {
      log(`referral: ${referrerId} referred ${discordId} (paid) - reward already used, nothing added`);
      tx.after.push(() => staffLog(`🤝 Referral: <@${discordId}> bought Premium via <@${referrerId}>'s link (one-time reward already used, nothing added).`));
      return;
    }
    db.setReferralRewarded(discordId);
    const u = db.ensureUser(referrerId, t);
    const next = extendExpiry(u.expires_at, t, rewardDays);
    db.setExpiry(referrerId, next, t);
    db.logPayment({ discord_id: referrerId, event_id: `referral:${discordId}`, kind: 'referral_reward', amount: 0, currency: null, old_expires: u.expires_at, new_expires: next, created_at: t });
    tx.result.referral.rewarded = true;
    tx.result.referral.expiresAt = next;
    log(`referral reward: +${rewardDays}d for ${referrerId} (referred ${discordId}, event ${event.id}) -> ${new Date(next).toISOString()}`);
    tx.after.push(async () => {
      if (await safe(() => roles.grant(referrerId))) db.setHasRole(referrerId, true);
      if (roles.notify) {
        await safe(() => roles.notify(referrerId,
          `🎁 A friend you referred just bought RGF21 Premium - you got **${rewardDays} days of Premium free**! ` +
          `It's active until <t:${Math.floor(next / 1000)}:F>. (The referral reward is one-time, thanks for spreading the word!)`));
      }
      await staffLog(`🎁 Referral reward: <@${referrerId}> got +${rewardDays} days because <@${discordId}> bought Premium with their link.`);
    });
  }

  /** A full refund of the referred user's first purchase (within a payment period) takes the reward back. */
  function handleReferralRefund(tx, { discordId, periodDays = days }) {
    const ref = db.getReferral(discordId);
    if (!ref || ref.status !== 'paid') return;
    const t = now();
    if (t - (ref.paid_at || 0) > periodDays * 86400000) return;
    if (!db.markReferralRefunded(discordId, t)) return;
    if (!ref.rewarded) return;
    const referrerId = ref.referrer_id;
    const u = db.ensureUser(referrerId, t);
    const next = shortenExpiry(u.expires_at, t, rewardDays);
    db.setExpiry(referrerId, next, t);
    db.releaseReferralReward(referrerId, t);                           // they can earn it again with a real friend
    db.logPayment({ discord_id: referrerId, event_id: `referral-refund:${discordId}`, kind: 'referral_clawback', amount: 0, currency: null, old_expires: u.expires_at, new_expires: next, created_at: t });
    log(`referral clawback: -${rewardDays}d for ${referrerId} (referred ${discordId} was refunded)`);
    if (!isActive({ expires_at: next }, t)) {
      tx.after.push(async () => { if (await safe(() => roles.revoke(referrerId))) db.setHasRole(referrerId, false); });
    }
    tx.after.push(() => staffLog(`↩️ Referral reward taken back from <@${referrerId}>: <@${discordId}>'s purchase was refunded.`));
  }

  /** Adds `days` to a user inside the same transaction that marks the event as processed. */
  function addTime(tx, { discordId, event, kind, amount, currency, customerId, addDays = days }) {
    const t = now();
    const user = db.ensureUser(discordId, t);
    const next = extendExpiry(user.expires_at, t, addDays);
    db.setExpiry(discordId, next, t);
    if (customerId) db.setCustomer(discordId, customerId, t);
    db.logPayment({ discord_id: discordId, event_id: event.id, kind, amount, currency, old_expires: user.expires_at, new_expires: next, created_at: t, days: addDays });
    tx.after.push(async () => {
      if (await safe(() => roles.grant(discordId))) db.setHasRole(discordId, true);
      if (roles.notify) {
        await safe(() => roles.notify(discordId,
          `✅ Payment received - RGF21 Premium is active until <t:${Math.floor(next / 1000)}:F>. ` +
          'In the app, open Premium and press **Re-check** (or restart it).'));
      }
    });
    log(`${kind}: +${addDays}d for ${discordId} -> ${new Date(next).toISOString()} (event ${event.id})`);
    return next;
  }

  async function resolveInvoiceUser(inv) {
    let id = invoiceDiscordId(inv);
    if (id) return id;
    const byCus = db.getUserByCustomer(idOf(inv.customer));
    if (byCus) return byCus.discord_id;
    const subId = invoiceSubscription(inv);
    if (subId && stripe?.subscriptions?.retrieve) {
      const sub = await stripe.subscriptions.retrieve(subId);
      id = sub?.metadata?.discord_id;
    }
    return id || null;
  }

  async function resolveChargeUser(charge) {
    if (charge.metadata?.discord_id) return charge.metadata.discord_id;
    const byCus = db.getUserByCustomer(idOf(charge.customer));
    return byCus?.discord_id || null;
  }

  /**
   * Handles one verified Stripe event. Returns a short result object.
   * Throws on errors that should make Stripe retry (nothing is recorded in that case).
   */
  async function handleEvent(event) {
    // 1) Async lookups first (they can't run inside a SQLite transaction).
    const obj = event.data?.object || {};
    let discordId = null;
    switch (event.type) {
      case 'invoice.paid':
        if (!PERIOD_REASONS.has(obj.billing_reason)) break;
        discordId = await resolveInvoiceUser(obj);
        if (!discordId) throw new Error(`invoice ${obj.id}: could not find the Discord user (no discord_id metadata, unknown customer)`);
        break;
      case 'checkout.session.completed':
      case 'checkout.session.async_payment_succeeded':
        discordId = obj.client_reference_id || obj.metadata?.discord_id || null;
        if (!discordId) { log(`checkout ${obj.id} has no client_reference_id - not from this bot, ignored`); }
        break;
      case 'customer.subscription.updated':
      case 'customer.subscription.deleted':
        discordId = obj.metadata?.discord_id || db.getUserByCustomer(idOf(obj.customer))?.discord_id || null;
        break;
      case 'charge.refunded':
        if (config.revokeOnRefund) discordId = await resolveChargeUser(obj);
        break;
      default:
        break;
    }

    // 2) Everything that changes the database happens in one transaction together with
    //    recording the event ID, so a duplicate delivery can never add time twice.
    const tx = { after: [], result: { handled: false } };
    const run = db.transaction(() => {
      if (!db.markEvent(event.id, event.type, now())) { tx.result = { duplicate: true }; return; }
      tx.result = { handled: true, type: event.type };
      const t = now();
      switch (event.type) {
        case 'invoice.paid': {
          if (!discordId) { tx.result = { handled: false, reason: `billing_reason ${obj.billing_reason}` }; return; }
          const { days: addDays, plan } = invoiceDays(config, obj, days);
          tx.result.expiresAt = addTime(tx, {
            discordId, event, kind: `invoice:${obj.billing_reason}`,
            amount: obj.amount_paid, currency: obj.currency, customerId: idOf(obj.customer), addDays,
          });
          tx.result.days = addDays;
          const subId = invoiceSubscription(obj);
          if (subId) db.setSubscription(discordId, subId, 'active', t);
          if (plan) db.setPlan(discordId, plan.key, t);
          const isNew = obj.billing_reason === 'subscription_create';
          queueSale(tx, event, { kind: isNew ? 'new' : 'renewal', discordId, plan: plan?.key || db.getUser(discordId)?.plan || null,
            amount: obj.amount_paid, currency: obj.currency, days: addDays, expiresAt: tx.result.expiresAt, subscriptionId: subId,
            ...(isNew ? saleReferral(discordId) : {}) });
          return;
        }
        case 'checkout.session.completed':
        case 'checkout.session.async_payment_succeeded': {
          if (!discordId) { tx.result = { handled: false, reason: 'no discord id' }; return; }
          db.ensureUser(discordId, t);
          db.setCustomer(discordId, idOf(obj.customer), t);
          if (obj.mode === 'subscription') {
            // Time for subscriptions is added by invoice.paid (first period + every renewal).
            db.setSubscription(discordId, idOf(obj.subscription), 'active', t);
            const plan = planByKey(config, obj.metadata?.plan);
            if (plan) db.setPlan(discordId, plan.key, t);
            tx.result.linked = true;
            if (obj.payment_status === 'paid') handleReferralPaid(tx, { discordId, session: obj, event });
            return;
          }
          if (obj.mode === 'payment' && obj.payment_status === 'paid') {
            tx.result.expiresAt = addTime(tx, {
              discordId, event, kind: 'checkout:payment',
              amount: obj.amount_total, currency: obj.currency, customerId: idOf(obj.customer),
            });
            handleReferralPaid(tx, { discordId, session: obj, event });
            queueSale(tx, event, { kind: 'new', discordId, plan: obj.metadata?.plan || 'monthly', amount: obj.amount_total, currency: obj.currency,
              days, expiresAt: tx.result.expiresAt, ...saleReferral(discordId) });
          } else {
            tx.result = { handled: false, reason: `payment_status ${obj.payment_status}` };
          }
          return;
        }
        case 'customer.subscription.updated': {
          if (!discordId) { tx.result = { handled: false, reason: 'unknown subscription' }; return; }
          db.ensureUser(discordId, t);
          // cancel_at_period_end = they cancelled in the portal but are paid up: show "won't renew".
          const status = obj.cancel_at_period_end || obj.cancel_at ? 'canceling' : obj.status;
          db.setSubscription(discordId, obj.id, status, t);
          db.setCustomer(discordId, idOf(obj.customer), t);
          const plan = subscriptionPlan(config, obj);
          if (plan) db.setPlan(discordId, plan.key, t);
          // Only a change of the "will cancel" state is a sales event (not card updates etc.).
          const prev = event.data?.previous_attributes || {};
          if ('cancel_at_period_end' in prev || 'cancel_at' in prev) {
            const wasCanceling = !!(prev.cancel_at_period_end ?? obj.cancel_at_period_end) || !!(('cancel_at' in prev) ? prev.cancel_at : obj.cancel_at);
            const nowCanceling = status === 'canceling';
            if (wasCanceling !== nowCanceling) {
              const u = db.getUser(discordId);
              queueSale(tx, event, { kind: nowCanceling ? 'cancel' : 'resume', discordId, plan: plan?.key || u?.plan || null, expiresAt: u?.expires_at || 0, subscriptionId: obj.id,
                note: nowCanceling ? 'No more payments; Premium stays until the date above.' + (obj.cancellation_details?.feedback ? ` Reason: ${obj.cancellation_details.feedback}` : '') : 'The subscription renews again.' });
            }
          }
          return;
        }
        case 'customer.subscription.deleted': {
          // The subscription ended. Paid time is NOT taken away: the role stays until expires_at,
          // and the expiry sweep removes it then.
          if (!discordId) { tx.result = { handled: false, reason: 'unknown subscription' }; return; }
          db.ensureUser(discordId, t);
          db.setSubscription(discordId, obj.id, 'canceled', t);
          { const u = db.getUser(discordId); queueSale(tx, event, { kind: 'ended', discordId, plan: subscriptionPlan(config, obj)?.key || u?.plan || null, expiresAt: u?.expires_at || 0, subscriptionId: obj.id, note: 'Paid time is kept until it runs out.' }); }
          log(`subscription ${obj.id} for ${discordId} ended; Premium stays until expiry`);
          return;
        }
        case 'charge.refunded': {
          if (!discordId) { tx.result = { handled: false, reason: config.revokeOnRefund ? 'unknown charge' : 'refund revocation off' }; return; }
          if (!obj.refunded) {
            const u = db.getUser(discordId);
            queueSale(tx, event, { kind: 'partial_refund', discordId, plan: u?.plan || null, amount: obj.amount_refunded, currency: obj.currency, expiresAt: u?.expires_at || 0, note: 'Partial refund: Premium time left as is.' });
            tx.result = { handled: false, reason: 'partial refund - left as is' }; return;
          }
          const user = db.ensureUser(discordId, t);
          // Take back exactly what the refunded payment added (31 / 92 / 366 days, see src/plans.js).
          const paid = db.paymentForRefund ? db.paymentForRefund(discordId, obj.amount) : null;
          const back = paid?.days || days;
          const next = shortenExpiry(user.expires_at, t, back);
          db.setExpiry(discordId, next, t);
          db.logPayment({ discord_id: discordId, event_id: event.id, kind: 'refund', amount: -obj.amount_refunded, currency: obj.currency, old_expires: user.expires_at, new_expires: next, created_at: t, days: -back });
          if (!isActive({ expires_at: next }, t)) {
            tx.after.push(async () => { if (await safe(() => roles.revoke(discordId))) db.setHasRole(discordId, false); });
          }
          tx.result.expiresAt = next;
          handleReferralRefund(tx, { discordId, periodDays: back });
          queueSale(tx, event, { kind: 'refund', discordId, plan: db.getUser(discordId)?.plan || null, amount: obj.amount_refunded, currency: obj.currency, days: -back, expiresAt: next });
          log(`refund: -${back}d for ${discordId} -> ${new Date(next).toISOString()}`);
          return;
        }
        default:
          tx.result = { handled: false, reason: 'event type not used' };
      }
    });
    run();

    // 3) Discord calls happen after the commit. If one fails, has_role stays 0 and the
    //    hourly sweep retries giving the role, so a Discord hiccup never loses a payment.
    for (const fn of tx.after) await fn();
    return tx.result;
  }

  return { handleEvent };
}

async function safe(fn) {
  try { return await fn(); } catch (e) { console.error('[webhook] side effect failed:', e?.message || e); return false; }
}
