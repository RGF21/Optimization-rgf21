// Stripe Checkout + billing portal, shared by the /premium and /manage commands and the website,
// so every purchase carries the same client_reference_id / metadata.discord_id and goes through
// the same webhook (31 / 92 / 366 days per paid invoice depending on the plan + the Premium role).
import { resolveReferral } from './referral.js';
import { plansOf, planByKey, isAllowedPrice } from './plans.js';

/** Shown above the Pay button on Stripe Checkout (max 1200 characters). */
export function checkoutNotice(config, plan = plansOf(config)[0]) {
  const site = (config.siteUrl || 'https://rgf21.com').replace(/\/+$/, '');
  return `By paying, you ask for RGF21 Premium to start right away and acknowledge that you lose your 14-day right of withdrawal once Premium is unlocked on your account. You agree to the [Terms](${site}/terms) and have read the [Privacy Policy](${site}/privacy) and [Refund Policy](${site}/refund). Renews ${plan?.every || 'every month'} (${plan?.days || config.daysPerPayment || 31} days of Premium per payment) until you cancel.`;
}

/** Subscription states that mean "already subscribed - don't sell a second one". */
export const SUBSCRIBED = ['active', 'trialing', 'past_due', 'canceling'];

export function hasSubscription(user, config) {
  return config.paymentMode === 'subscription' && !!user && SUBSCRIBED.includes(user.subscription_status);
}

/**
 * Creates a Checkout session for one Discord user.
 * @returns {Promise<{session?: import('stripe').Stripe.Checkout.Session, already?: object}>}
 *          `already` (the user row) when they already have a running subscription.
 */
export async function createCheckout({ db, stripe, config, discordId, username, successUrl, cancelUrl, source = 'discord', refCode = null, referralCoupon = null, consent = '', plan: planKey = null }) {
  // Plan allowlist: only the price ids from .env (src/plans.js) can ever be sent to Stripe.
  const plan = planKey ? planByKey(config, planKey) : plansOf(config)[0];
  if (!plan || !plan.priceId || !isAllowedPrice(config, plan.priceId)) {
    const e = new Error(`unknown plan ${JSON.stringify(planKey)}`); e.code = 'BAD_PLAN'; throw e;
  }
  if (config.paymentMode !== 'subscription' && plan !== plansOf(config)[0]) {
    const e = new Error('only the monthly plan can be bought in one-time payment mode'); e.code = 'BAD_PLAN'; throw e;
  }
  const user = db.ensureUser(discordId);
  if (hasSubscription(user, config)) return { already: user };

  // Referral: bind the buyer to the referrer (first binding wins) and give the one-time discount.
  let referral = null;
  if (config.referralEnabled !== false) {
    const r = resolveReferral(db, discordId, refCode);
    if (r.referrerId) {
      const coupon = referralCoupon ? await referralCoupon() : null;
      const pct = coupon ? (config.referralDiscountPct ?? 10) : 0;
      if (!r.fromBinding) db.upsertPendingReferral({ referred_id: discordId, referrer_id: r.referrerId, code: r.code, discount_pct: pct });
      referral = { referrerId: r.referrerId, code: r.code, coupon, pct };
    }
  }

  const base = {
    line_items: [{ price: plan.priceId, quantity: 1 }],
    client_reference_id: discordId,
    metadata: { discord_id: discordId, discord_tag: username || '', source, plan: plan.key },
    success_url: successUrl,
    cancel_url: cancelUrl,
    allow_promotion_codes: true,
    // EU right of withdrawal: Premium is digital content delivered at once, so the buyer agrees to immediate
    // delivery and acknowledges losing the 14-day withdrawal right (website: required checkbox; here: notice).
    custom_text: { submit: { message: checkoutNotice(config, plan) } },
  };
  base.metadata.withdrawal_waiver = consent || 'checkout-notice';
  base.metadata.consent_at = new Date().toISOString();
  if (config.stripeTosConsent) base.consent_collection = { terms_of_service: 'required' };
  if (user.stripe_customer_id) base.customer = user.stripe_customer_id;
  if (referral) {
    Object.assign(base.metadata, { referrer_id: referral.referrerId, ref_code: referral.code || '', referral_discount_pct: String(referral.pct) });
    if (referral.coupon) {
      base.discounts = [{ coupon: referral.coupon }];
      delete base.allow_promotion_codes;            // Stripe doesn't allow both on one session
    }
  }

  const params = config.paymentMode === 'subscription'
    ? { ...base, mode: 'subscription', subscription_data: { metadata: { discord_id: discordId, plan: plan.key, ...(referral ? { referrer_id: referral.referrerId } : {}) } } }
    : { ...base, mode: 'payment', payment_intent_data: { metadata: { discord_id: discordId } },
        ...(user.stripe_customer_id ? {} : { customer_creation: 'always' }) };

  let session;
  try {
    session = await stripe.checkout.sessions.create(params);
  } catch (e) {
    // A deleted/invalid coupon must not block a sale: retry once without the discount.
    if (!params.discounts) throw e;
    console.error('[referral] checkout with coupon failed, retrying without it:', e?.message || e);
    delete params.discounts;
    params.allow_promotion_codes = true;
    params.metadata = { ...params.metadata, referral_discount_pct: '0' };
    if (referral) referral.pct = 0;
    session = await stripe.checkout.sessions.create(params);
  }
  if (referral) db.setReferralCheckout(discordId, session.id || null, referral.pct);
  return { session, referral, plan };
}

/** Billing portal link for a user, or null when they never bought anything. */
export async function createPortal({ db, stripe, discordId, returnUrl }) {
  const user = db.getUser(discordId);
  if (!user?.stripe_customer_id) return null;
  return stripe.billingPortal.sessions.create({ customer: user.stripe_customer_id, return_url: returnUrl });
}
