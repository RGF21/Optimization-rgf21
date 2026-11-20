// Referrals: "Refer a friend - they get 10% off, you get 30 days free (one time)".
//  - Every user has a code; the link is <site>/?ref=CODE (stored in a 30-day cookie, survives the Discord login).
//  - The referred buyer gets REFERRAL_DISCOUNT_PCT off their FIRST purchase (a Stripe coupon, duration "once"),
//    only when they never bought before and it is not their own code.
//  - The referrer gets REFERRAL_REWARD_DAYS of Premium ONCE in their lifetime, for their first referred
//    friend whose purchase is actually paid (see webhook.js). Later referrals are counted but give nothing.
import crypto from 'node:crypto';
import { MessageFlags, ActionRowBuilder, ButtonBuilder, ButtonStyle } from 'discord.js';
import { logHandlerError, isGoneInteraction } from './interactions.js';

export const REF_CODE_RE = /^[A-Z0-9]{6,12}$/;
const ALPHABET = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';   // no 0/O/1/I

/** Normalises a ?ref= value; null when it can't be a code. */
export function normalizeRefCode(v) {
  if (typeof v !== 'string') return null;
  const c = v.trim().toUpperCase();
  return REF_CODE_RE.test(c) ? c : null;
}

export function generateRefCode(len = 8) {
  const b = crypto.randomBytes(len);
  let s = '';
  for (let i = 0; i < len; i++) s += ALPHABET[b[i] % ALPHABET.length];
  return s;
}

/** The user's own referral code (created on first use). */
export function ensureRefCode(db, discordId, now = Date.now()) {
  const u = db.ensureUser(discordId, now);
  if (u.ref_code) return u.ref_code;
  for (let i = 0; i < 8; i++) {
    if (db.setRefCode(discordId, generateRefCode())) break;
  }
  const code = db.getUser(discordId).ref_code;
  if (!code) throw new Error('could not create a referral code');
  return code;
}

export const referralLink = (config, code) => `${config.siteUrl}/?ref=${encodeURIComponent(code)}`;

/** Never bought anything: no Stripe customer/subscription, no purchase logged, never referred-and-paid. */
export function isNewBuyer(db, discordId) {
  const u = db.getUser(discordId);
  if (u && (u.stripe_customer_id || u.subscription_id)) return false;
  if (db.purchaseCount(discordId) > 0) return false;
  const r = db.getReferral(discordId);
  return !r || r.status === 'pending';
}

/**
 * Who referred this buyer, if the referral is valid for a discount right now.
 * Uses the code from the cookie; falls back to a still-pending binding made at an earlier checkout.
 * @returns {{referrerId:string, code:string, fromBinding:boolean} | {reason:string}}
 */
export function resolveReferral(db, discordId, refCode) {
  const code = normalizeRefCode(refCode);
  const pending = db.getReferral(discordId);
  if (pending && pending.status !== 'pending') return { reason: 'already_used' };
  if (!isNewBuyer(db, discordId)) return { reason: 'not_new' };
  // The first binding wins, so a second link can't swap who gets the reward.
  if (pending) return { referrerId: pending.referrer_id, code: pending.code, fromBinding: true };
  if (!code) return { reason: 'no_code' };
  const referrer = db.getUserByRefCode(code);
  if (!referrer) return { reason: 'unknown_code' };
  if (referrer.discord_id === discordId) return { reason: 'self' };
  return { referrerId: referrer.discord_id, code, fromBinding: false };
}

/** Lifetime stats for the account page and /referral. */
export function referralStats(db, discordId) {
  const c = db.referralCounts(discordId) || {};
  const u = db.getUser(discordId);
  return {
    pending: c.pending || 0,
    paid: c.paid || 0,
    refunded: c.refunded || 0,
    signups: (c.pending || 0) + (c.paid || 0) + (c.refunded || 0),
    rewardAt: u?.referral_reward_at || 0,
  };
}

/** "$10" -> "$9" for 10% off (keeps the currency sign; falls back to the original text). */
export function discountedPriceText(priceText, pct) {
  const m = /^(\D*)(\d+(?:\.\d+)?)(.*)$/.exec(String(priceText || ''));
  if (!m) return priceText;
  const n = Number(m[2]) * (100 - pct) / 100;
  return `${m[1]}${Number.isInteger(n) ? n : n.toFixed(2)}${m[3]}`;
}

/**
 * The 10%-off-once coupon, created in Stripe the first time it's needed (fixed id, so it is created once).
 * Cached per process. Returns the coupon id, or null when Stripe is unavailable (checkout then goes ahead
 * without the discount rather than failing).
 */
export function createCouponProvider({ stripe, config, log = console }) {
  const id = config.referralCouponId || `cali-referral-${config.referralDiscountPct}-once`;
  // A coupon id set in REFERRAL_COUPON_ID is trusted as is (the server's restricted key may not be
  // allowed to read coupons; Checkout only needs the id).
  let cached = config.referralCouponId || null;
  return async function couponId() {
    if (cached) return cached;
    try {
      const c = await stripe.coupons.retrieve(id);
      if (c && !c.deleted && c.valid !== false) { cached = c.id; return cached; }
      throw Object.assign(new Error('coupon invalid'), { code: 'coupon_invalid' });
    } catch (e) {
      if (e?.code !== 'resource_missing' && e?.statusCode !== 404) {
        log.error('[referral] coupon lookup failed:', e?.message || e);
        return null;
      }
    }
    try {
      const c = await stripe.coupons.create({
        id, percent_off: config.referralDiscountPct, duration: 'once',
        name: `Referral ${config.referralDiscountPct}% off`, metadata: { purpose: 'cali-referral' },
      });
      log.log(`[referral] created Stripe coupon ${c.id}`);
      cached = c.id;
      return cached;
    } catch (e) {
      if (e?.code === 'resource_already_exists') { cached = id; return cached; }
      log.error('[referral] coupon create failed:', e?.message || e);
      return null;
    }
  };
}


export const REFERRAL_BUTTON_ID = 'cali-get-referral';

function fmtTs(ms) {
  const s = Math.floor(ms / 1000);
  return `<t:${s}:F> (<t:${s}:R>)`;
}

/** Payload for /referral and the "Get my referral link" button (same wording). */
export function referralMessage(db, config, discordId) {
  const pct = config.referralDiscountPct ?? 10;
  const days = config.referralRewardDays ?? 30;
  const code = ensureRefCode(db, discordId);
  const st = referralStats(db, discordId);
  const reward = st.rewardAt
    ? `✅ You already got your one-time **${days}-day** reward (${fmtTs(st.rewardAt)}). Friends still get ${pct}% off with your link.`
    : `🎁 When your **first** referred friend buys Premium, you get **${days} days free** (one-time reward).`;
  return {
    content:
      `**Your referral link:** ${referralLink(config, code)}\n` +
      `New customers who open it get **${pct}% off** their first payment on any plan.\n${reward}\n\n` +
      `**Your referral stats**\n` +
      `• Signed up with your link: **${st.signups}**\n` +
      `• Bought Premium: **${st.paid}**${st.refunded ? ` (+${st.refunded} refunded)` : ''}\n` +
      `• ${days}-day reward: ${st.rewardAt ? `**received** ${fmtTs(st.rewardAt)}` : '**not yet** - you get it when your first referred friend buys'}`,
    components: [
      new ActionRowBuilder().addComponents(
        new ButtonBuilder().setStyle(ButtonStyle.Link).setLabel('Open your account page').setURL(`${config.siteUrl}/account#referral`),
      ),
    ],
  };
}

/** Button handler: acknowledge first (defer ephemeral), then send the same payload as /referral. */
export function createReferralHandlers({ db, config, log = console }) {
  return async function onInteraction(i) {
    if (!i.isButton?.() || i.customId !== REFERRAL_BUTTON_ID) return;
    if (config.guildId && i.guildId && i.guildId !== config.guildId) return;
    try {
      await i.deferReply({ flags: MessageFlags.Ephemeral });
      if (config.referralEnabled === false) {
        return i.editReply({ content: "Referrals aren't available right now." });
      }
      return i.editReply(referralMessage(db, config, i.user.id));
    } catch (err) {
      logHandlerError(log, `[referral] ${i.customId} failed`, err);
      if (isGoneInteraction(err)) return;
      const msg = { content: 'Something went wrong. Please try again in a minute.', components: [] };
      try {
        if (i.deferred || i.replied) await i.editReply(msg);
        else await i.reply({ ...msg, flags: MessageFlags.Ephemeral });
      } catch { /* interaction expired */ }
    }
  };
}
