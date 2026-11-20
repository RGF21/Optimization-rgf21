import { test } from 'node:test';
import assert from 'node:assert/strict';
import { openDb } from '../src/db.js';
import { createWebhookHandler } from '../src/webhook.js';
import { salesEmbed, createSalesPoster, KV_SALES_CHANNEL } from '../src/sales.js';
import { plansFromEnv } from '../src/plans.js';
import { DAY_MS } from '../src/premium.js';
import { memberMatches, memberLabel, referralInfoText, createReferralInfoHandlers, createMemberSearch } from '../src/referral-admin.js';
import { commandDefinitions } from '../src/commands.js';
import { ensureRefCode, referralMessage } from '../src/referral.js';

const NOW = Date.UTC(2026, 10, 18, 12, 0, 0);
const PLANS = plansFromEnv({ STRIPE_PRICE_ID: 'price_month', STRIPE_PRICE_ID_3MONTHS: 'price_3m', STRIPE_PRICE_ID_YEARLY: 'price_year' }, 31);
const CONFIG = { plans: PLANS, stripePriceId: 'price_month', daysPerPayment: 31, paymentMode: 'subscription', revokeOnRefund: true,
  referralEnabled: true, referralDiscountPct: 10, referralRewardDays: 30, siteUrl: 'https://rgf21.com', enablePortal: true };

function setup() {
  const db = openDb(':memory:');
  const roles = { grant: async () => true, revoke: async () => true, notify: async () => true };
  const flushed = [];
  const h = createWebhookHandler({ db, roles, stripe: { subscriptions: { retrieve: async () => ({ metadata: {} }) } }, config: CONFIG, now: () => NOW, sales: { flush: async () => { flushed.push(1); } } });
  return { db, flushed, ...h };
}
const paid = (id, discordId, price, amount, reason = 'subscription_create') => ({ id, type: 'invoice.paid', data: { object: {
  id: `in_${id}`, billing_reason: reason, customer: 'cus_1', customer_email: 'secret@example.com', amount_paid: amount, currency: 'usd',
  parent: { type: 'subscription_details', subscription_details: { subscription: 'sub_1', metadata: { discord_id: discordId } } },
  lines: { data: [{ pricing: { price_details: { price } } }] } } } });
const sales = (db) => db.raw.prepare('SELECT * FROM sales_posts ORDER BY rowid').all().map((r) => ({ id: r.event_id, ...JSON.parse(r.payload) }));

test('sales: new purchase (with referral), renewal, refund, partial refund, cancel / resume / ended - one post per event', async () => {
  const { db, flushed, handleEvent } = setup();
  db.ensureUser('999', NOW - DAY_MS);
  db.upsertPendingReferral({ referred_id: '111', referrer_id: '999', code: 'ABCDEFGH', discount_pct: 10 }, NOW - 1000);
  await handleEvent(paid('e1', '111', 'price_year', 6750));
  await handleEvent(paid('e1', '111', 'price_year', 6750));                       // Stripe re-delivery
  await handleEvent(paid('e2', '111', 'price_year', 7500, 'subscription_cycle'));
  await handleEvent(paid('e3', '111', 'price_year', 0, 'subscription_update'));    // proration: not a sale
  const sub = (id, prev, cur) => ({ id, type: 'customer.subscription.updated', data: { object: { id: 'sub_1', customer: 'cus_1', status: 'active', items: { data: [{ price: { id: 'price_year' } }] }, metadata: { discord_id: '111' }, ...cur }, previous_attributes: prev } });
  await handleEvent(sub('u1', { default_payment_method: 'pm_old' }, { cancel_at_period_end: false }));   // card change: not a sale
  await handleEvent(sub('u2', { cancel_at_period_end: false }, { cancel_at_period_end: true }));
  await handleEvent(sub('u3', { cancel_at_period_end: true }, { cancel_at_period_end: false }));
  await handleEvent({ id: 'r1', type: 'charge.refunded', data: { object: { id: 'ch_1', refunded: false, amount: 7500, amount_refunded: 500, currency: 'usd', metadata: { discord_id: '111' } } } });
  await handleEvent({ id: 'r2', type: 'charge.refunded', data: { object: { id: 'ch_2', refunded: true, amount: 7500, amount_refunded: 7500, currency: 'usd', billing_details: { email: 'x@y.z' }, metadata: { discord_id: '111' } } } });
  await handleEvent({ id: 'd1', type: 'customer.subscription.deleted', data: { object: { id: 'sub_1', customer: 'cus_1', metadata: { discord_id: '111' } } } });
  const s = sales(db);
  assert.deepEqual(s.map((x) => [x.id, x.kind]), [['e1', 'new'], ['e2', 'renewal'], ['u2', 'cancel'], ['u3', 'resume'], ['r1', 'partial_refund'], ['r2', 'refund'], ['d1', 'ended']]);
  assert.equal(s[0].referrerId, '999'); assert.equal(s[0].discountPct, 10); assert.equal(s[0].amount, 6750); assert.equal(s[0].planName, 'Yearly'); assert.equal(s[0].days, 366);
  assert.equal(s[0].expiresAt, NOW + 366 * DAY_MS);
  assert.equal(s[1].referrerId, undefined);                                       // renewals don't repeat the referral
  assert.equal(s[5].days, -366);
  assert.ok(flushed.length >= 7);
  const all = JSON.stringify(s) + JSON.stringify(s.map((x) => salesEmbed(x)));
  assert.ok(!/secret@example\.com|x@y\.z|pm_old|card/i.test(all), 'no email or card details');
});

test('sales embed: buyer mention + username, plan, amount, referral, type, expiry', () => {
  const e = salesEmbed({ kind: 'new', discordId: '111', planName: '3 months', amount: 2250, currency: 'usd', referrerId: '999', discountPct: 10, days: 92, expiresAt: NOW + 92 * DAY_MS, at: NOW, eventId: 'evt_1' },
    { username: 'buyer', globalName: 'Buyer B' });
  const txt = JSON.stringify(e);
  for (const x of ['<@111>', '@buyer', 'Buyer B', '3 months', '$22.50', 'referred by <@999> (10% off)', 'New purchase', '+92 days', `<t:${Math.floor((NOW + 92 * DAY_MS) / 1000)}:F>`, 'evt_1']) assert.ok(txt.includes(x), x);
  assert.match(JSON.stringify(salesEmbed({ kind: 'refund', discordId: '1', amount: 7500, currency: 'usd', at: NOW })), /Refunded.*\$75/);
});

test('sales poster: posts each queued sale once, retries a failure, finds #sales by name', async () => {
  const db = openDb(':memory:');
  db.queueSale('e1', { kind: 'new', discordId: '111', amount: 1000, currency: 'usd', at: NOW });
  db.queueSale('e1', { kind: 'new', discordId: '111' });                          // duplicate ignored
  db.queueSale('e2', { kind: 'renewal', discordId: '222', amount: 1000, currency: 'usd', at: NOW });
  const calls = []; let fail = true;
  const api = async (method, path, opts = {}) => {
    calls.push([method, path]);
    if (path.endsWith('/channels')) return [{ id: 'c1', type: 0, name: 'staff-updates' }, { id: 'c9', type: 0, name: 'sales' }];
    if (path.startsWith('/users/')) return { username: 'u' + path.slice(7), global_name: null };
    if (method === 'POST') { if (opts.body.embeds[0].fields[0].value.includes('222') && fail) { fail = false; throw new Error('POST -> 500 {}'); } return { id: 'm' + calls.length }; }
    return {};
  };
  const p = createSalesPoster({ db, token: 't', guildId: 'g', api, log: { error() {} } });
  assert.equal((await p.flush()).posted, 1);
  assert.equal(db.getKv(KV_SALES_CHANNEL), 'c9');
  assert.equal((await p.flush()).posted, 1);                                       // retried e2
  assert.equal((await p.flush()).posted, 0);
  assert.equal(calls.filter(([m, path]) => m === 'POST' && path === '/channels/c9/messages').length, 3);   // e1, e2 (failed), e2
  assert.equal(db.pendingSales().length, 0);
});

const member = (id, username, globalName, nickname, roles = []) => ({ id, user: { id, username, globalName, bot: false }, nickname, roles: { cache: new Map(roles.map((r) => [r, {}])) } });
function fakeGuild(members) {
  const cache = new Map(members.map((m) => [m.id, m]));
  return { id: 'g', members: { cache, fetch: async (x) => (typeof x === 'string' ? cache.get(x) || Promise.reject(new Error('unknown')) : cache), search: async () => new Map() },
    roles: { cache: { find: (f) => [{ id: 'r_mod', name: 'Moderator' }, { id: 'r_admin', name: 'Admin' }].find(f) } } };
}

test('referralinfo: search matches username, display name and nickname case-insensitively', async () => {
  const a = member('100000000000000001', 'speedy_gamer', 'Speedy', 'FPS King');
  const b = member('100000000000000002', 'other', null, null);
  assert.ok(memberMatches(a, 'SPEEDY_g')); assert.ok(memberMatches(a, 'speedy')); assert.ok(memberMatches(a, 'fps king')); assert.ok(memberMatches(a, '@Speedy'));
  assert.ok(!memberMatches(b, 'speedy'));
  assert.equal(memberLabel(a), 'FPS King (@speedy_gamer)');
  const search = createMemberSearch();
  const g = fakeGuild([a, b]);
  assert.deepEqual((await search(g, 'king')).map((m) => m.id), [a.id]);
  assert.equal((await search(g, '')).length, 2);
});

test('referralinfo: staff-only, autocomplete returns member ids, reply lists code, counts, buyers and reward', async () => {
  const db = openDb(':memory:');
  const A = '100000000000000001';
  const staffM = member('100000000000000009', 'mod', null, null, ['r_mod']);
  const guild = fakeGuild([member(A, 'speedy_gamer', 'Speedy', 'FPS King'), staffM, member('100000000000000003', 'friend', null, null)]);
  db.ensureUser(A, NOW); const code = ensureRefCode(db, A, NOW);
  db.upsertPendingReferral({ referred_id: '100000000000000003', referrer_id: A, code, discount_pct: 10 }, NOW);
  db.markReferralPaid('100000000000000003', 'evt', NOW); db.setReferralRewarded('100000000000000003'); db.claimReferralReward(A, NOW);
  db.ensureUser('100000000000000003'); db.setPlan('100000000000000003', 'quarterly');
  db.upsertPendingReferral({ referred_id: '100000000000000004', referrer_id: A, code, discount_pct: 10 }, NOW);

  const text = referralInfoText({ db, config: CONFIG, userId: A, label: 'FPS King (@speedy_gamer)', names: { '100000000000000003': 'friend' } });
  for (const x of [`\`${code}\``, 'Signed up with their link: **2**', 'Bought Premium: **1**', 'Not bought yet: **1**', '30-day reward: **received**', '<@100000000000000003> @friend', '3 months', 'bought', 'gave the reward']) assert.ok(text.includes(x), x);

  const h = createReferralInfoHandlers({ db, config: CONFIG, log: { error() {}, warn() {} } });
  const mk = (m, extra) => ({ commandName: 'referralinfo', guild, guildId: 'g', member: m, memberPermissions: { has: () => false }, client: { users: { fetch: async () => null } }, ...extra });
  let responded = null;
  await h(mk(staffM, { isAutocomplete: () => true, options: { getFocused: () => 'fps' }, respond: async (c) => { responded = c; } }));
  assert.deepEqual(responded, [{ name: 'FPS King (@speedy_gamer)', value: A }]);
  await h(mk(member('5', 'rando', null, null), { isAutocomplete: () => true, options: { getFocused: () => '' }, respond: async (c) => { responded = c; } }));
  assert.deepEqual(responded, []);                                                // non-staff: nothing
  let reply = null;
  await h(mk(member('5', 'rando', null, null), { isAutocomplete: () => false, isChatInputCommand: () => true, reply: async (r) => { reply = r; } }));
  assert.match(reply.content, /only for Admins and Moderators|for Admins and Moderators/);
  assert.equal(reply.flags, 64);
  let edited = null;
  for (const input of [A, 'speedy']) {
    await h(mk(staffM, { isAutocomplete: () => false, isChatInputCommand: () => true, options: { getString: () => input }, deferReply: async (o) => { assert.equal(o.flags, 64); }, editReply: async (r) => { edited = r; } }));
    assert.match(edited.content, /Referral info for <@100000000000000001>/);
    assert.deepEqual(edited.allowedMentions, { parse: [] });
  }
});

test('commands: /referralinfo is registered for staff with autocomplete; /referral shows stats', () => {
  const defs = commandDefinitions(CONFIG);
  const ri = defs.find((d) => d.name === 'referralinfo');
  assert.equal(ri.default_member_permissions, String(1n << 40n));                // Timeout Members (Moderator role has it)
  assert.equal(ri.options[0].autocomplete, true);
  const db = openDb(':memory:');
  const msg = referralMessage(db, CONFIG, '100000000000000001');
  assert.match(msg.content, /Your referral stats/); assert.match(msg.content, /30-day reward: \*\*not yet\*\*/);
});
