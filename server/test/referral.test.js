import { test } from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { openDb } from '../src/db.js';
import { createApp } from '../src/server.js';
import { mountSite } from '../src/site.js';
import { createCheckout } from '../src/checkout.js';
import { createWebhookHandler } from '../src/webhook.js';
import { signValue } from '../src/session.js';
import { DAY_MS } from '../src/premium.js';
import {
  normalizeRefCode, ensureRefCode, resolveReferral, discountedPriceText, createCouponProvider, referralStats,
  referralMessage, createReferralHandlers, REFERRAL_BUTTON_ID, referralLink,
} from '../src/referral.js';
import { MessageFlags } from 'discord.js';

const NOW = Date.UTC(2026, 10, 17, 12, 0, 0);
const KEY = crypto.randomBytes(32);
const A = '111111111111111111';   // referrer
const B = '222222222222222222';   // referred friend
const C = '333333333333333333';   // second referred friend
const CONFIG = {
  siteUrl: 'http://127.0.0.1', siteOAuthClientId: '1572210874163134515', discordClientSecret: 'secret_x',
  siteJoinGuild: false, guildId: '1565275272763277323', discordToken: 'bot_tok', stripePriceId: 'price_1',
  paymentMode: 'subscription', enablePortal: true, daysPerPayment: 31, resetPcCooldownDays: 30, revokeOnRefund: true,
  sitePriceText: '$10', discordInviteUrl: '', siteDownloadFile: '/nonexistent/x.cmd',
  referralEnabled: true, referralDiscountPct: 10, referralRewardDays: 30,
};

function fakeStripe({ couponExists = false } = {}) {
  const calls = { checkout: [], couponCreate: 0, couponRetrieve: 0 };
  let n = 0;
  return {
    calls,
    coupons: {
      retrieve: async (id) => {
        calls.couponRetrieve++;
        if (couponExists || calls.couponCreate) return { id, valid: true };
        throw Object.assign(new Error('No such coupon'), { code: 'resource_missing', statusCode: 404 });
      },
      create: async (p) => { calls.couponCreate++; calls.lastCoupon = p; return { id: p.id }; },
    },
    checkout: { sessions: {
      create: async (p) => { calls.checkout.push(p); n++; return { id: `cs_test_${n}`, url: `https://checkout.stripe.com/c/pay/cs_test_${n}` }; },
      retrieve: async (id) => ({ id, status: 'complete' }),
    } },
    billingPortal: { sessions: { create: async () => ({ url: 'https://billing.stripe.com/p/x' }) } },
    subscriptions: { retrieve: async () => ({ metadata: {} }) },
  };
}
function fakeRoles() {
  const r = { granted: [], revoked: [], dms: [], logs: [] };
  r.grant = async (id) => { r.granted.push(id); return true; };
  r.revoke = async (id) => { r.revoked.push(id); return true; };
  r.notify = async (id, text) => { r.dms.push({ id, text }); return true; };
  r.staffLog = async (text) => { r.logs.push(text); return true; };
  return r;
}
const paidSession = (evt, discordId, extra = {}) => ({
  id: evt, type: 'checkout.session.completed',
  data: { object: { id: `cs_${evt}`, mode: 'subscription', client_reference_id: discordId, customer: `cus_${discordId}`,
    subscription: `sub_${discordId}`, payment_status: 'paid', metadata: { discord_id: discordId }, ...extra } },
});

test('codes: normalised, stable per user, unique; discount text', () => {
  const db = openDb(':memory:');
  assert.equal(normalizeRefCode(' abcd2345 '), 'ABCD2345');
  for (const bad of ['', 'ab', 'abc-def', 'x'.repeat(20), null, 5, ['ABCDEF']]) assert.equal(normalizeRefCode(bad), null);
  const a = ensureRefCode(db, A, NOW);
  assert.match(a, /^[A-Z2-9]{8}$/);
  assert.equal(ensureRefCode(db, A, NOW), a);
  assert.notEqual(ensureRefCode(db, B, NOW), a);
  assert.equal(db.getUserByRefCode(a).discord_id, A);
  assert.equal(discountedPriceText('$10', 10), '$9');
  assert.equal(discountedPriceText('$9.99', 10), '$8.99');
  assert.equal(discountedPriceText('€10', 15), '€8.50');
});

test('resolveReferral: self, unknown, not new, first binding wins', () => {
  const db = openDb(':memory:');
  const codeA = ensureRefCode(db, A, NOW);
  const codeC = ensureRefCode(db, C, NOW);
  assert.equal(resolveReferral(db, A, codeA).reason, 'self');
  assert.equal(resolveReferral(db, B, 'ZZZZZZZZ').reason, 'unknown_code');
  assert.equal(resolveReferral(db, B, null).reason, 'no_code');
  assert.equal(resolveReferral(db, B, codeA).referrerId, A);
  db.upsertPendingReferral({ referred_id: B, referrer_id: A, code: codeA, discount_pct: 10 }, NOW);
  const r = resolveReferral(db, B, codeC);   // another link later: still A
  assert.equal(r.referrerId, A); assert.equal(r.fromBinding, true);
  // Someone who already bought is not new
  db.ensureUser('444444444444444444', NOW); db.setCustomer('444444444444444444', 'cus_old', NOW);
  assert.equal(resolveReferral(db, '444444444444444444', codeA).reason, 'not_new');
  db.logPayment({ discord_id: '555555555555555555', event_id: 'e', kind: 'invoice:subscription_create', created_at: NOW });
  assert.equal(resolveReferral(db, '555555555555555555', codeA).reason, 'not_new');
});

test('coupon provider: creates the 10%-once coupon when missing, then caches it', async () => {
  const stripe = fakeStripe();
  const get = createCouponProvider({ stripe, config: CONFIG, log: { log() {}, error() {} } });
  assert.equal(await get(), 'cali-referral-10-once');
  assert.equal(await get(), 'cali-referral-10-once');
  assert.equal(stripe.calls.couponCreate, 1);
  assert.deepEqual({ ...stripe.calls.lastCoupon, metadata: undefined }, { id: 'cali-referral-10-once', percent_off: 10, duration: 'once', name: 'Referral 10% off', metadata: undefined });
  // Configured id: trusted without any Stripe call
  const st2 = fakeStripe();
  assert.equal(await createCouponProvider({ stripe: st2, config: { ...CONFIG, referralCouponId: 'my-coupon' } })(), 'my-coupon');
  assert.equal(st2.calls.couponRetrieve, 0);
  const broken = { coupons: { retrieve: async () => { throw Object.assign(new Error('down'), { code: 'api_error' }); } } };
  assert.equal(await createCouponProvider({ stripe: broken, config: CONFIG, log: { log() {}, error() {} } })(), null);
});

test('checkout: eligible friend gets the coupon + referrer metadata; self / existing buyer do not', async () => {
  const db = openDb(':memory:');
  const stripe = fakeStripe({ couponExists: true });
  const coupon = createCouponProvider({ stripe, config: CONFIG });
  const codeA = ensureRefCode(db, A, NOW);
  const args = { db, stripe, config: CONFIG, successUrl: 's', cancelUrl: 'c', referralCoupon: coupon };

  const r = await createCheckout({ ...args, discordId: B, username: 'b', refCode: codeA });
  const p = stripe.calls.checkout[0];
  assert.deepEqual(p.discounts, [{ coupon: 'cali-referral-10-once' }]);
  assert.equal(p.allow_promotion_codes, undefined);
  assert.equal(p.metadata.referrer_id, A);
  assert.equal(p.metadata.ref_code, codeA);
  assert.equal(p.metadata.referral_discount_pct, '10');
  assert.equal(p.subscription_data.metadata.referrer_id, A);
  assert.equal(r.referral.referrerId, A);
  const row = db.getReferral(B);
  assert.equal(row.status, 'pending'); assert.equal(row.checkout_id, 'cs_test_1'); assert.equal(row.discount_pct, 10);

  // Later checkout without the cookie (e.g. /premium in Discord) still gets it from the binding
  await createCheckout({ ...args, discordId: B, username: 'b' });
  assert.deepEqual(stripe.calls.checkout[1].discounts, [{ coupon: 'cali-referral-10-once' }]);

  // Self-referral: no discount, promo codes allowed as usual
  await createCheckout({ ...args, discordId: A, username: 'a', refCode: codeA });
  assert.equal(stripe.calls.checkout[2].discounts, undefined);
  assert.equal(stripe.calls.checkout[2].allow_promotion_codes, true);
  assert.equal(db.getReferral(A), undefined);

  // Coupon rejected by Stripe -> the sale still goes through without the discount
  const bad = fakeStripe({ couponExists: true });
  const orig = bad.checkout.sessions.create;
  bad.checkout.sessions.create = async (p) => { if (p.discounts) throw new Error('No such coupon'); return orig(p); };
  const r2 = await createCheckout({ ...args, stripe: bad, discordId: '666666666666666666', username: 'x', refCode: codeA });
  assert.ok(r2.session.url);
  assert.equal(bad.calls.checkout[0].discounts, undefined);
  assert.equal(db.getReferral('666666666666666666').discount_pct, 0);

  // Existing customer: no discount
  db.ensureUser(C, NOW); db.setCustomer(C, 'cus_c', NOW);
  await createCheckout({ ...args, discordId: C, username: 'c', refCode: codeA });
  assert.equal(stripe.calls.checkout[3].discounts, undefined);
  assert.equal(db.getReferral(C), undefined);
});

function hookSetup() {
  const db = openDb(':memory:');
  const roles = fakeRoles();
  const clock = { t: NOW };
  const { handleEvent } = createWebhookHandler({ db, roles, stripe: fakeStripe(), config: CONFIG, now: () => clock.t });
  return { db, roles, clock, handleEvent };
}

test('webhook: first paid referral gives the referrer +30 days ONCE (role, DM, staff log); idempotent', async () => {
  const { db, roles, clock, handleEvent } = hookSetup();
  const codeA = ensureRefCode(db, A, NOW);
  db.upsertPendingReferral({ referred_id: B, referrer_id: A, code: codeA, discount_pct: 10 }, NOW);
  db.upsertPendingReferral({ referred_id: C, referrer_id: A, code: codeA, discount_pct: 10 }, NOW);
  clock.t = NOW + 60_000;

  // Unpaid (e.g. async payment pending) -> nothing
  let r = await handleEvent(paidSession('evt_u', B, { payment_status: 'unpaid' }));
  assert.equal(r.referral, undefined);
  assert.equal(db.getUser(A).expires_at, 0);

  r = await handleEvent(paidSession('evt_1', B));
  assert.equal(r.referral.rewarded, true);
  const a1 = db.getUser(A);
  assert.equal(a1.expires_at, clock.t + 30 * DAY_MS);           // works even though A never bought
  assert.equal(a1.referral_reward_at, clock.t);
  assert.equal(a1.has_role, 1);
  assert.deepEqual(roles.granted, [A]);
  assert.match(roles.dms.find((d) => d.id === A).text, /30 days of Premium free/);
  assert.match(roles.logs[0], /Referral reward/);
  assert.equal(db.getReferral(B).status, 'paid');
  assert.equal(db.getReferral(B).rewarded, 1);

  // Same event again, and a different event for the same referred user: nothing more
  assert.equal((await handleEvent(paidSession('evt_1', B))).duplicate, true);
  r = await handleEvent({ ...paidSession('evt_1b', B), type: 'checkout.session.async_payment_succeeded' });
  assert.equal(r.referral, undefined);
  assert.equal(db.getUser(A).expires_at, a1.expires_at);

  // Second friend pays: counted, but the one-time reward is used
  r = await handleEvent(paidSession('evt_2', C));
  assert.equal(r.referral.rewarded, false);
  assert.equal(db.getUser(A).expires_at, a1.expires_at);
  assert.equal(db.getReferral(C).status, 'paid');
  assert.equal(db.getReferral(C).rewarded, 0);
  assert.match(roles.logs.at(-1), /reward already used/);
  assert.deepEqual(referralStats(db, A), { pending: 0, paid: 2, refunded: 0, signups: 2, rewardAt: a1.referral_reward_at });
  assert.equal(db.raw.prepare("SELECT COUNT(*) n FROM payments WHERE discord_id = ? AND kind = 'referral_reward'").get(A).n, 1);
});

test('webhook: reward stacks on the referrer\'s time; self-referral metadata and old buyers are ignored', async () => {
  const { db, clock, handleEvent } = hookSetup();
  db.ensureUser(A, NOW); db.setExpiry(A, NOW + 10 * DAY_MS, NOW);
  const codeA = ensureRefCode(db, A, NOW);
  // Missing binding row is rebuilt from metadata
  await handleEvent(paidSession('evt_m', B, { metadata: { discord_id: B, referrer_id: A, ref_code: codeA, referral_discount_pct: '10' } }));
  assert.equal(db.getUser(A).expires_at, NOW + 40 * DAY_MS);
  // Self-referral in metadata -> ignored
  const { db: db2, handleEvent: h2 } = hookSetup();
  await h2(paidSession('evt_s', A, { metadata: { discord_id: A, referrer_id: A } }));
  assert.equal(db2.getReferral(A), undefined);
  assert.equal(db2.getUser(A).referral_reward_at, null);
  // Bought before the referral was bound -> no reward
  const { db: db3, clock: c3, handleEvent: h3 } = hookSetup();
  db3.logPayment({ discord_id: B, event_id: 'old', kind: 'invoice:subscription_create', created_at: NOW - DAY_MS });
  db3.upsertPendingReferral({ referred_id: B, referrer_id: A, code: 'X', discount_pct: 10 }, NOW);
  c3.t = NOW + 1000;
  const r = await h3(paidSession('evt_o', B));
  assert.equal(r.referral, undefined);
  assert.equal(db3.getUser(A)?.expires_at || 0, 0);
  void clock;
});

test('webhook: full refund of the referred purchase takes the reward back and frees it again', async () => {
  const { db, roles, clock, handleEvent } = hookSetup();
  db.upsertPendingReferral({ referred_id: B, referrer_id: A, code: 'X', discount_pct: 10 }, NOW);
  await handleEvent(paidSession('evt_1', B));
  await handleEvent({ id: 'evt_inv', type: 'invoice.paid', data: { object: { id: 'in_1', billing_reason: 'subscription_create', customer: `cus_${B}`, amount_paid: 900, currency: 'usd',
    parent: { subscription_details: { subscription: `sub_${B}`, metadata: { discord_id: B } } } } } });
  assert.equal(db.getUser(A).expires_at, NOW + 30 * DAY_MS);
  clock.t = NOW + DAY_MS;
  await handleEvent({ id: 'evt_rf', type: 'charge.refunded', data: { object: { id: 'ch_1', refunded: true, amount_refunded: 900, currency: 'usd', customer: `cus_${B}`, metadata: {} } } });
  assert.equal(db.getReferral(B).status, 'refunded');
  assert.equal(db.getUser(A).expires_at, clock.t);              // 30 days back (never below now)
  assert.equal(db.getUser(A).referral_reward_at, null);
  assert.ok(roles.revoked.includes(A));
});

// ---------------- website ----------------
async function withSite(fn) {
  const db = openDb(':memory:');
  const stripe = fakeStripe({ couponExists: true });
  const clock = { t: NOW };
  const app = createApp({ stripe, webhookSecret: 'x', handleEvent: async () => ({}),
    mountSite: (a) => mountSite(a, { db, stripe, config: CONFIG, sessionKey: KEY, fetchImpl: async () => new Response('x', { status: 404 }), now: () => clock.t }) });
  const srv = app.listen(0, '127.0.0.1');
  await new Promise((r) => srv.once('listening', r));
  const base = `http://127.0.0.1:${srv.address().port}`;
  const get = (p, headers = {}) => fetch(base + p, { redirect: 'manual', headers });
  const post = (p, form, headers = {}) => fetch(base + p, { method: 'POST', redirect: 'manual', headers: { 'content-type': 'application/x-www-form-urlencoded', ...headers }, body: new URLSearchParams(form) });
  try { await fn({ db, stripe, get, post }); } finally { srv.close(); }
}
const sess = (id) => `cali_s=${encodeURIComponent(signValue(KEY, { id, n: 'User', a: '', c: 'csrf_tok_abcdefghijk', x: NOW + DAY_MS }))}`;

test('site: /?ref= sets a 30-day cookie and shows 10% off; account has link, copy button, one-time note; checkout applies it', async () => {
  await withSite(async ({ db, stripe, get, post }) => {
    const codeA = ensureRefCode(db, A, NOW);
    // Unknown code: no cookie
    assert.equal((await get('/?ref=ZZZZZZZZ')).headers.getSetCookie().some((c) => c.startsWith('cali_r=')), false);
    const res = await get(`/?ref=${codeA.toLowerCase()}`);
    const rc = res.headers.getSetCookie().find((c) => c.startsWith('cali_r='));
    assert.match(rc, new RegExp(`^cali_r=${codeA};.*Max-Age=2592000`));
    assert.match(rc, /HttpOnly/);
    let html = await res.text();
    assert.match(html, /10% off applied/);
    assert.match(html, /\$9 first payment/);
    assert.match(html, /Refer a friend/);
    assert.match(html, /one-time reward/);

    // Friend B, signed in, with the cookie
    const ck = `${sess(B)}; cali_r=${codeA}`;
    html = await (await get('/account', { cookie: ck })).text();
    assert.match(html, /10% off applied/);
    assert.match(html, /<s>\$10<\/s> \$9/);                // plan picker shows the discounted first payment
    assert.match(html, /id="reflink"[^>]*value="http:\/\/127\.0\.0\.1\/\?ref=[A-Z2-9]{8}"/);
    assert.match(html, /data-copy="reflink"/);
    assert.ok(!/<script>|style="/.test(html), 'CSP: no inline script/style');
    const out = await post('/checkout', { csrf: 'csrf_tok_abcdefghijk', waiver: '1' }, { cookie: ck });
    assert.equal(out.status, 303);
    const p = stripe.calls.checkout.at(-1);
    assert.deepEqual(p.discounts, [{ coupon: 'cali-referral-10-once' }]);
    assert.equal(p.metadata.referrer_id, A);

    // Referrer A sees own stats + "your own link" note
    html = await (await get('/account', { cookie: `${sess(A)}; cali_r=${codeA}` })).text();
    assert.match(html, /your own referral link/);
    assert.match(html, /Friends who signed in with your link<\/span><span>1/);
    assert.match(html, /Not earned yet/);
    const t = await (await get('/terms')).text();
    assert.match(t, /Referral program/);
  });
});

test('referralMessage: personal link, 10% off, one-time 30-day reward, stats', () => {
  const db = openDb(':memory:');
  const code = ensureRefCode(db, A, NOW);
  const msg = referralMessage(db, CONFIG, A);
  assert.match(msg.content, new RegExp(`Your referral link:.*${code}`));
  assert.match(msg.content, /http:\/\/127\.0\.0\.1\/\?ref=/);
  assert.match(msg.content, /10% off/);
  assert.match(msg.content, /30 days free/);
  assert.match(msg.content, /first.*referred friend/i);
  assert.match(msg.content, /Signed up with your link: \*\*0\*\*\n• Bought Premium: \*\*0\*\*/);
  assert.equal(msg.components.length, 1);
  const btn = msg.components[0].components[0];
  assert.equal(btn.data.style, 5);
  assert.equal(btn.data.url, 'http://127.0.0.1/account#referral');
});

test('Get my referral link button defers first, then replies with the same payload as /referral', async () => {
  const db = openDb(':memory:');
  const h = createReferralHandlers({ db, config: { ...CONFIG, guildId: 'g' } });
  const calls = [];
  const expected = referralMessage(db, CONFIG, A);
  const i = {
    guildId: 'g', user: { id: A }, customId: REFERRAL_BUTTON_ID,
    deferred: false, replied: false,
    isButton: () => true,
    deferReply: async (opts) => { calls.push(['deferReply', opts]); i.deferred = true; },
    editReply: async (opts) => { calls.push(['editReply', opts]); return opts; },
    reply: async () => { throw new Error('should defer first, not reply'); },
  };
  await h(i);
  assert.equal(calls[0][0], 'deferReply');
  assert.equal(calls[0][1].flags, MessageFlags.Ephemeral);
  assert.equal(calls[1][0], 'editReply');
  assert.equal(calls[1][1].content, expected.content);
  assert.match(calls[1][1].content, /Your referral link:/);
  assert.match(calls[1][1].content, /\?ref=/);
});

test('referral button ignores other buttons and other guilds; respects referralEnabled', async () => {
  const db = openDb(':memory:');
  const h = createReferralHandlers({ db, config: { ...CONFIG, guildId: 'g' } });
  const i = { guildId: 'g', user: { id: A }, customId: 'something-else', isButton: () => true,
    deferReply: async () => { throw new Error('should ignore'); } };
  await h(i);
  const otherGuild = { guildId: 'other', user: { id: A }, customId: REFERRAL_BUTTON_ID, isButton: () => true,
    deferReply: async () => { throw new Error('should ignore other guild'); } };
  await h(otherGuild);
  const off = createReferralHandlers({ db, config: { ...CONFIG, guildId: 'g', referralEnabled: false } });
  const calls = [];
  const j = { guildId: 'g', user: { id: A }, customId: REFERRAL_BUTTON_ID, isButton: () => true,
    deferred: false, deferReply: async () => { calls.push('defer'); j.deferred = true; },
    editReply: async (o) => { calls.push(o.content); } };
  await off(j);
  assert.deepEqual(calls[0], 'defer');
  assert.match(calls[1], /aren't available/i);
});
