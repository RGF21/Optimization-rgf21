import { test } from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import { openDb } from '../src/db.js';
import { createApp } from '../src/server.js';
import { mountSite } from '../src/site.js';
import { createCheckout, checkoutNotice } from '../src/checkout.js';
import { createWebhookHandler } from '../src/webhook.js';
import { signValue } from '../src/session.js';
import { DAY_MS } from '../src/premium.js';
import { plansFromEnv, plansOf, planView, planByKey, isAllowedPrice, invoiceDays, subscriptionPlan, money } from '../src/plans.js';
import { commandDefinitions } from '../src/commands.js';

const NOW = Date.UTC(2026, 10, 18, 12, 0, 0);
const KEY = crypto.randomBytes(32);
const ENV = { STRIPE_PRICE_ID: 'price_month', STRIPE_PRICE_ID_3MONTHS: 'price_3m', STRIPE_PRICE_ID_YEARLY: 'price_year' };
const PLANS = plansFromEnv(ENV, 31);
const CONFIG = {
  siteUrl: 'http://127.0.0.1', siteOAuthClientId: '1572210874163134515', discordClientSecret: 'secret_x',
  siteJoinGuild: false, guildId: '1565275272763277323', discordToken: 'bot_tok', stripePriceId: 'price_month', plans: PLANS,
  paymentMode: 'subscription', enablePortal: true, daysPerPayment: 31, resetPcCooldownDays: 30, revokeOnRefund: true,
  sitePriceText: '$10', discordInviteUrl: '', siteDownloadFile: '/nonexistent/x.cmd', referralEnabled: true, referralDiscountPct: 10, referralRewardDays: 30,
};

function fakeStripe() {
  const calls = { checkout: [] };
  return {
    calls,
    checkout: { sessions: { create: async (p) => { calls.checkout.push(p); return { id: `cs_test_${calls.checkout.length}`, url: `https://checkout.stripe.com/c/pay/cs_test_${calls.checkout.length}` }; },
      retrieve: async (id) => ({ id, status: 'complete' }) } },
    billingPortal: { sessions: { create: async () => ({ url: 'https://billing.stripe.com/p/x' }) } },
    subscriptions: { retrieve: async () => ({ metadata: {} }) },
  };
}

test('plans: three plans from .env, prices, $8.33/mo (17%) and $6.25/mo (37%) savings', () => {
  assert.deepEqual(PLANS.map((p) => [p.key, p.priceId, p.cents, p.months, p.days]),
    [['monthly', 'price_month', 1000, 1, 31], ['quarterly', 'price_3m', 2500, 3, 92], ['yearly', 'price_year', 7500, 12, 366]]);
  const [m, q, y] = PLANS.map((p) => planView(CONFIG, p, 10));
  assert.equal(m.price, '$10'); assert.equal(m.savePct, 0); assert.equal(m.refPrice, '$9');
  assert.equal(q.price, '$25'); assert.equal(q.perMonth, '$8.33'); assert.equal(q.savePct, 17); assert.equal(q.saveAmount, '$5'); assert.equal(q.refPrice, '$22.50');
  assert.equal(y.price, '$75'); assert.equal(y.perMonth, '$6.25'); assert.equal(y.savePct, 37); assert.equal(y.saveAmount, '$45'); assert.equal(y.refPrice, '$67.50');
  assert.equal(money(833), '$8.33');
  // Missing price id = plan not offered; old configs = monthly only.
  assert.deepEqual(plansFromEnv({ STRIPE_PRICE_ID: 'p' }).map((p) => p.key), ['monthly']);
  assert.deepEqual(plansOf({ stripePriceId: 'p1', daysPerPayment: 31 }).map((p) => [p.key, p.priceId, p.days]), [['monthly', 'p1', 31]]);
  assert.ok(isAllowedPrice(CONFIG, 'price_year')); assert.ok(!isAllowedPrice(CONFIG, 'price_evil')); assert.equal(planByKey(CONFIG, 'lifetime'), null);
});

test('invoiceDays follows the plan of the invoice line (new and old invoice shapes), unknown price = billed period', () => {
  const basil = (price) => ({ lines: { data: [{ pricing: { price_details: { price } }, period: { start: 1, end: 2 } }] } });
  assert.equal(invoiceDays(CONFIG, basil('price_month')).days, 31);
  assert.equal(invoiceDays(CONFIG, basil('price_3m')).days, 92);
  assert.equal(invoiceDays(CONFIG, basil('price_year')).plan.key, 'yearly');
  assert.equal(invoiceDays(CONFIG, { lines: { data: [{ price: { id: 'price_year' } }] } }).days, 366);
  const s = Math.floor(NOW / 1000);
  assert.equal(invoiceDays(CONFIG, { lines: { data: [{ price: { id: 'price_other' }, period: { start: s, end: s + 14 * 86400 } }] } }).days, 15);
  assert.equal(invoiceDays(CONFIG, {}, 31).days, 31);
  assert.equal(subscriptionPlan(CONFIG, { items: { data: [{ price: { id: 'price_3m' } }] } }).key, 'quarterly');
});

test('checkout: each plan uses its own allowlisted price; referral coupon on any plan; unknown plan refused', async () => {
  for (const [key, price] of [['monthly', 'price_month'], ['quarterly', 'price_3m'], ['yearly', 'price_year'], [null, 'price_month']]) {
    const db = openDb(':memory:'); const stripe = fakeStripe();
    const r = await createCheckout({ db, stripe, config: CONFIG, discordId: '111', username: 'a', successUrl: 's', cancelUrl: 'c', plan: key });
    const p = stripe.calls.checkout[0];
    assert.deepEqual(p.line_items, [{ price, quantity: 1 }]);
    assert.equal(p.mode, 'subscription');
    assert.equal(p.metadata.plan, key || 'monthly'); assert.equal(p.subscription_data.metadata.plan, key || 'monthly');
    assert.equal(r.plan.key, key || 'monthly');
  }
  assert.match(checkoutNotice(CONFIG, PLANS[2]), /Renews every year \(366 days/);
  // Referral discount applies to the first payment of a yearly plan too.
  const db = openDb(':memory:'); const stripe = fakeStripe();
  db.ensureUser('999'); const code = (await import('../src/referral.js')).ensureRefCode(db, '999');
  await createCheckout({ db, stripe, config: CONFIG, discordId: '222', username: 'b', successUrl: 's', cancelUrl: 'c', plan: 'yearly', refCode: code, referralCoupon: async () => 'cali-referral-10-once' });
  const p = stripe.calls.checkout[0];
  assert.deepEqual(p.discounts, [{ coupon: 'cali-referral-10-once' }]);
  assert.deepEqual(p.line_items, [{ price: 'price_year', quantity: 1 }]);
  assert.equal(p.metadata.referrer_id, '999');
  await assert.rejects(createCheckout({ db, stripe, config: CONFIG, discordId: '333', successUrl: 's', cancelUrl: 'c', plan: 'lifetime' }), /unknown plan/);
  await assert.rejects(createCheckout({ db, stripe, config: { ...CONFIG, plans: [{ ...PLANS[0] }, { ...PLANS[1], priceId: '' }] }, discordId: '333', successUrl: 's', cancelUrl: 'c', plan: 'quarterly' }), /unknown plan/);
});

function wh(config = CONFIG) {
  const db = openDb(':memory:');
  const roles = { granted: [], revoked: [], dms: [], grant: async (id) => { roles.granted.push(id); return true; }, revoke: async (id) => { roles.revoked.push(id); return true; }, notify: async (id, t) => { roles.dms.push(t); return true; } };
  const clock = { t: NOW };
  const h = createWebhookHandler({ db, roles, stripe: fakeStripe(), config, now: () => clock.t });
  return { db, roles, clock, ...h };
}
const paid = (id, discordId, price, amount, reason = 'subscription_create') => ({ id, type: 'invoice.paid', data: { object: {
  id: `in_${id}`, billing_reason: reason, customer: 'cus_1', amount_paid: amount, currency: 'usd',
  parent: { type: 'subscription_details', subscription_details: { subscription: `sub_${discordId}`, metadata: { discord_id: discordId, plan: 'x' } } },
  lines: { data: [{ pricing: { price_details: { price } } }] } } } });
const refund = (id, discordId, amount) => ({ id, type: 'charge.refunded', data: { object: { id: `ch_${id}`, refunded: true, amount, amount_refunded: amount, currency: 'usd', metadata: { discord_id: discordId } } } });

test('webhook: 3-month and yearly payments add 92 / 366 days, renewals stack, plan is stored', async () => {
  const { db, clock, handleEvent } = wh();
  await handleEvent(paid('e1', '111', 'price_3m', 2500));
  assert.equal(db.getUser('111').expires_at, NOW + 92 * DAY_MS);
  assert.equal(db.getUser('111').plan, 'quarterly');
  clock.t = NOW + 91 * DAY_MS;
  await handleEvent(paid('e2', '111', 'price_3m', 2500, 'subscription_cycle'));
  assert.equal(db.getUser('111').expires_at, NOW + 184 * DAY_MS);
  await handleEvent(paid('e3', '222', 'price_year', 7500));
  assert.equal(db.getUser('222').expires_at, NOW + 91 * DAY_MS + 366 * DAY_MS);
  assert.equal(db.getUser('222').plan, 'yearly');
  // Existing monthly subscribers are unchanged: 31 days.
  await handleEvent(paid('e4', '333', 'price_month', 1000));
  assert.equal(db.getUser('333').expires_at, NOW + 91 * DAY_MS + 31 * DAY_MS);
  assert.equal(db.getUser('333').plan, 'monthly');
  // Duplicate delivery adds nothing.
  assert.equal((await handleEvent(paid('e3', '222', 'price_year', 7500))).duplicate, true);
});

test('webhook: refund takes back exactly the refunded plan\'s days; cancel keeps paid time; subscription.updated stores plan', async () => {
  const { db, roles, clock, handleEvent } = wh();
  await handleEvent(paid('e1', '111', 'price_year', 7500));
  clock.t = NOW + 2 * DAY_MS;
  await handleEvent(refund('r1', '111', 7500));
  assert.equal(db.getUser('111').expires_at, NOW + 2 * DAY_MS);           // 366 days removed, never below now
  assert.deepEqual(roles.revoked, ['111']);
  await handleEvent(paid('e2', '444', 'price_month', 1000));
  await handleEvent(paid('e3', '444', 'price_month', 1000, 'subscription_cycle'));
  await handleEvent(refund('r2', '444', 1000));
  assert.equal(db.getUser('444').expires_at, NOW + 2 * DAY_MS + 31 * DAY_MS);   // only one month taken back
  await handleEvent({ id: 'u1', type: 'customer.subscription.updated', data: { object: { id: 'sub_444', customer: 'cus_1', status: 'active', cancel_at_period_end: true, items: { data: [{ price: { id: 'price_month' } }] }, metadata: { discord_id: '444' } } } });
  assert.equal(db.getUser('444').subscription_status, 'canceling');
  await handleEvent({ id: 'd1', type: 'customer.subscription.deleted', data: { object: { id: 'sub_444', customer: 'cus_1', metadata: { discord_id: '444' } } } });
  assert.equal(db.getUser('444').subscription_status, 'canceled');
  assert.equal(db.getUser('444').expires_at, NOW + 2 * DAY_MS + 31 * DAY_MS);    // cancelling never removes paid time
  const hist = db.paymentHistory('444');
  assert.ok(hist.length >= 3);
});

test('webhook: referral reward (+30 days, unchanged) on a referred yearly purchase', async () => {
  const { db, handleEvent } = wh();
  const { ensureRefCode } = await import('../src/referral.js');
  db.ensureUser('999', NOW - DAY_MS); ensureRefCode(db, '999', NOW - DAY_MS);
  db.upsertPendingReferral({ referred_id: '555', referrer_id: '999', code: 'x', discount_pct: 10 }, NOW - 1000);
  await handleEvent({ id: 'c1', type: 'checkout.session.completed', data: { object: { id: 'cs_1', mode: 'subscription', payment_status: 'paid', client_reference_id: '555', customer: 'cus_5', subscription: 'sub_5', metadata: { discord_id: '555', plan: 'yearly', referrer_id: '999' } } } });
  assert.equal(db.getUser('999').expires_at, NOW + 30 * DAY_MS);
  assert.equal(db.getUser('555').plan, 'yearly');
  await handleEvent(paid('e9', '555', 'price_year', 6750));
  assert.equal(db.getUser('555').expires_at, NOW + 366 * DAY_MS);
});

async function withSite(fn) {
  const db = openDb(':memory:');
  const stripe = fakeStripe();
  const app = createApp({ stripe, webhookSecret: 'x', handleEvent: async () => ({}), mountSite: (a) => mountSite(a, { db, stripe, config: CONFIG, sessionKey: KEY, fetchImpl: async () => new Response('', { status: 404 }), now: () => NOW, referralCoupon: async () => null }) });
  const srv = app.listen(0, '127.0.0.1');
  await new Promise((r) => srv.once('listening', r));
  const base = `http://127.0.0.1:${srv.address().port}`;
  const get = (p, headers = {}) => fetch(base + p, { redirect: 'manual', headers });
  const post = (p, form, headers = {}) => fetch(base + p, { method: 'POST', redirect: 'manual', headers: { 'content-type': 'application/x-www-form-urlencoded', ...headers }, body: new URLSearchParams(form) });
  try { await fn({ db, stripe, get, post }); } finally { srv.close(); }
}
const ck = `cali_s=${encodeURIComponent(signValue(KEY, { id: '123456789012345678', n: 'Buyer', a: '', c: 'csrf_tok_abcdefghijk', x: NOW + DAY_MS }))}`;

test('site: pricing shows 3 plan cards with $8.33/mo, JSON-LD has 3 offers, compare table has prices', async () => {
  await withSite(async ({ get }) => {
    const html = await (await get('/')).text();
    for (const s of ['Go monthly', 'Get 3 months', 'Get 1 year', '$25', '$75', '$8.33/mo', '$6.25/mo', 'SAVE 17%', 'SAVE 37%', 'save $5', 'save $45', 'Yearly</b> works out to <b>$6.25/month</b> (37% less', '92 days per payment', '366 days per payment',
      'href="/auth/login?next=buy&amp;plan=yearly"', '"price":"25.00"', '"price":"75.00"', '"price":"10.00"', 'from $6.25/mo', 'Which plan should I pick?', '$10/month']) assert.ok(html.includes(s), s);
    assert.equal((html.match(/class="plan[ "]/g) || []).length, 3);
    assert.ok(!html.includes('$100') && !html.includes('SAVE 38%'), 'old yearly price gone, 37.5% rounds down');
    assert.ok(!/<script>|style="/.test(html));
    const terms = await (await get('/terms')).text();
    for (const s of ['$25, renews every 3 months', '$75, renews every year', '366-day Premium pass', '$10, renews every month']) assert.ok(terms.includes(s), s);
    const refund = await (await get('/refund')).text();
    assert.match(refund, /92 days \(3 months\)/);
  });
});

test('site: use-at-your-own-risk section in Terms, notice on pricing, download page and footer', async () => {
  await withSite(async ({ get }) => {
    const terms = await (await get('/terms')).text();
    for (const s of ['id="risk">2. Use at your own risk', 'Restore point and undo', 'No warranty', 'account bans', 'No anti-cheat bypass', 'does not bypass, disable or interfere with anti-cheat', 'not affiliated with, endorsed by or sponsored by Microsoft, NVIDIA, AMD, Epic Games, Valve']) assert.ok(terms.includes(s), s);
    const home = await (await get('/')).text();
    assert.match(home, /class="risknote rv">RGF21 changes Windows and game settings: use it at your own risk/);
    assert.match(home, /<a href="\/terms#risk">Use at your own risk<\/a>/);   // footer
    const dl = await (await get('/install')).text();
    assert.match(dl, /class="risknote">RGF21 changes Windows and game settings, so use it at your own risk/);
  });
});

test('site: signed-in checkout takes a plan from the allowlist; login carries the plan to the account page', async () => {
  await withSite(async ({ stripe, get, post, db }) => {
    const home = await (await get('/', { cookie: ck })).text();
    assert.match(home, /form="buy" name="plan" value="quarterly"/);
    const acc = await (await get('/account?plan=yearly', { cookie: ck })).text();
    assert.match(acc, /value="yearly" checked/);
    for (const [plan, price] of [['monthly', 'price_month'], ['quarterly', 'price_3m'], ['yearly', 'price_year']]) {
      const r = await post('/checkout', { csrf: 'csrf_tok_abcdefghijk', waiver: '1', plan }, { cookie: ck });
      assert.equal(r.status, 303);
      assert.deepEqual(stripe.calls.checkout.at(-1).line_items, [{ price, quantity: 1 }]);
    }
    const n = stripe.calls.checkout.length;
    assert.equal((await post('/checkout', { csrf: 'csrf_tok_abcdefghijk', waiver: '1', plan: 'price_evil' }, { cookie: ck })).status, 400);
    assert.equal(stripe.calls.checkout.length, n);
    // Old pages without a plan field still buy monthly.
    await post('/checkout', { csrf: 'csrf_tok_abcdefghijk', waiver: '1' }, { cookie: ck });
    assert.deepEqual(stripe.calls.checkout.at(-1).line_items, [{ price: 'price_month', quantity: 1 }]);
    const lg = await get('/auth/login?next=buy&plan=yearly');
    assert.equal(lg.status, 302);
    assert.equal((await get('/buy?plan=quarterly')).headers.get('location'), '/auth/login?next=buy&plan=quarterly');
    // Subscribed: account shows the plan, no second checkout.
    db.ensureUser('123456789012345678'); db.setSubscription('123456789012345678', 'sub_1', 'active'); db.setPlan('123456789012345678', 'quarterly'); db.setExpiry('123456789012345678', NOW + 50 * DAY_MS);
    const acc2 = await (await get('/account', { cookie: ck })).text();
    assert.match(acc2, /3 months &middot; \$25\/3 months/);
    assert.match(acc2, /Premium \(3 months\)/);
  });
});

test('discord: /premium has a plan option with the three plans', () => {
  const defs = commandDefinitions({ ...CONFIG, enablePortal: true });
  const prem = defs.find((d) => d.name === 'premium');
  assert.ok(prem.description.length <= 100);
  const opt = prem.options.find((o) => o.name === 'plan');
  assert.deepEqual(opt.choices.map((c) => c.value), ['monthly', 'quarterly', 'yearly']);
  assert.match(opt.choices[2].name, /Yearly - \$75 \(\$6\.25\/mo\)/);
  assert.match(prem.description, /\$75 yearly/);
});

test('site data: free tweak count comes from the server free pack (4.3.9+), not the app file', async () => {
  const fs = await import('node:fs'); const os = await import('node:os'); const path = await import('node:path');
  const { tweakCatalog } = await import('../src/site-data.js');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'cat-'));
  fs.mkdirSync(path.join(dir, 'dl')); fs.mkdirSync(path.join(dir, 'free')); fs.mkdirSync(path.join(dir, 'prem'));
  fs.writeFileSync(path.join(dir, 'dl', 'rgf21.cmd'), "@{ Id = 'x'; Cat = 'Tools'; Name = 'Install' }\n");     // app without tweak code
  fs.writeFileSync(path.join(dir, 'free', 'engine.ps1'), "@{ Id = 'a'; Cat = 'Privacy'; Level = 'Safe' }\n@{ Id = 'b'; Cat = 'Gaming'; Level = 'Safe' }\n@{ Id = 'c'; Cat = 'Tools'; Name = 'i' }\n");
  fs.writeFileSync(path.join(dir, 'prem', 'tweaks.json'), JSON.stringify([{ Cat: 'NVIDIA' }, { Cat: 'Power' }, { Cat: 'Power' }]));
  const c = tweakCatalog({ downloadsDir: path.join(dir, 'dl'), premiumPackDir: path.join(dir, 'prem'), freePackDir: path.join(dir, 'free') });
  assert.equal(c.freeCount, 2); assert.equal(c.premiumCount, 3); assert.equal(c.total, 5); assert.equal(c.installCount, 1); assert.ok(c.ok);
  const old = tweakCatalog({ downloadsDir: path.join(dir, 'dl'), premiumPackDir: path.join(dir, 'prem'), freePackDir: path.join(dir, 'nope') });
  assert.equal(old.freeCount, 0);
  fs.rmSync(dir, { recursive: true, force: true });
});

test('site data: retired tweaks (Section Retired, kept only for undo) are not counted', async () => {
  const fs = await import('node:fs'); const os = await import('node:os'); const path = await import('node:path');
  const { tweakCatalog } = await import('../src/site-data.js');
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'cat-'));
  fs.mkdirSync(path.join(dir, 'dl')); fs.mkdirSync(path.join(dir, 'free')); fs.mkdirSync(path.join(dir, 'prem'));
  fs.writeFileSync(path.join(dir, 'free', 'engine.ps1'), "@{ Id = 'a'; Cat = 'Privacy'; Level = 'Safe' }\n@{ Id = 'b'; Cat = 'Gaming'; Level = 'Safe'; Section = 'Retired' }\n");
  fs.writeFileSync(path.join(dir, 'prem', 'tweaks.json'), JSON.stringify([{ Cat: 'Network' }, { Cat: 'Network', Section: 'Retired' }, { Cat: 'AMD', Section: 'Retired' }]));
  const c = tweakCatalog({ downloadsDir: path.join(dir, 'dl'), premiumPackDir: path.join(dir, 'prem'), freePackDir: path.join(dir, 'free') });
  assert.equal(c.freeCount, 1); assert.equal(c.premiumCount, 1); assert.equal(c.total, 2);
  assert.deepEqual(c.premium.map((r) => r.key), ['Network']);
  fs.rmSync(dir, { recursive: true, force: true });
});
