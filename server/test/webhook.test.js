import { test } from 'node:test';
import assert from 'node:assert/strict';
import Stripe from 'stripe';
import { openDb } from '../src/db.js';
import { createWebhookHandler } from '../src/webhook.js';
import { createApp } from '../src/server.js';
import { runSweep } from '../src/sweep.js';
import { DAY_MS, extendExpiry } from '../src/premium.js';

const NOW = Date.UTC(2026, 10, 17, 12, 0, 0);
const CONFIG = { daysPerPayment: 31, paymentMode: 'subscription', revokeOnRefund: true, reminderDays: 3 };

function fakeRoles() {
  const r = { granted: [], revoked: [], dms: [], inGuild: true };
  r.grant = async (id) => { if (!r.inGuild) return false; r.granted.push(id); return true; };
  r.revoke = async (id) => { r.revoked.push(id); return true; };
  r.notify = async (id, text) => { r.dms.push({ id, text }); return true; };
  return r;
}
function setup({ now = NOW, config = CONFIG, stripe } = {}) {
  const db = openDb(':memory:');
  const roles = fakeRoles();
  const clock = { t: now };
  const h = createWebhookHandler({ db, roles, stripe: stripe || { subscriptions: { retrieve: async () => ({ metadata: {} }) } }, config, now: () => clock.t });
  return { db, roles, clock, ...h };
}
const invoicePaid = (id, discordId, reason = 'subscription_cycle', extra = {}) => ({
  id, type: 'invoice.paid',
  data: { object: { id: `in_${id}`, object: 'invoice', billing_reason: reason, customer: 'cus_1', amount_paid: 1000, currency: 'usd',
    parent: { type: 'subscription_details', subscription_details: { subscription: 'sub_1', metadata: discordId ? { discord_id: discordId } : {} } }, ...extra } },
});

test('extendExpiry stacks on remaining time and never on a past date', () => {
  assert.equal(extendExpiry(0, NOW, 31), NOW + 31 * DAY_MS);
  assert.equal(extendExpiry(NOW - 5 * DAY_MS, NOW, 31), NOW + 31 * DAY_MS);
  assert.equal(extendExpiry(NOW + 10 * DAY_MS, NOW, 31), NOW + 41 * DAY_MS);
});

test('invoice.paid adds 31 days, gives the role, links customer + subscription', async () => {
  const { db, roles, handleEvent } = setup();
  const r = await handleEvent(invoicePaid('evt_1', '111', 'subscription_create'));
  assert.equal(r.handled, true);
  const u = db.getUser('111');
  assert.equal(u.expires_at, NOW + 31 * DAY_MS);
  assert.equal(u.stripe_customer_id, 'cus_1');
  assert.equal(u.subscription_id, 'sub_1');
  assert.equal(u.subscription_status, 'active');
  assert.equal(u.has_role, 1);
  assert.deepEqual(roles.granted, ['111']);
  assert.equal(roles.dms.length, 1);
});

test('renewal stacks on top of remaining time', async () => {
  const { db, clock, handleEvent } = setup();
  await handleEvent(invoicePaid('evt_1', '111', 'subscription_create'));
  clock.t = NOW + 30 * DAY_MS;                       // renews 1 day before running out
  await handleEvent(invoicePaid('evt_2', '111'));
  assert.equal(db.getUser('111').expires_at, NOW + 62 * DAY_MS);
});

test('duplicate event IDs are ignored (no double time)', async () => {
  const { db, roles, handleEvent } = setup();
  await handleEvent(invoicePaid('evt_dup', '111', 'subscription_create'));
  const r = await handleEvent(invoicePaid('evt_dup', '111', 'subscription_create'));
  assert.deepEqual(r, { duplicate: true });
  assert.equal(db.getUser('111').expires_at, NOW + 31 * DAY_MS);
  assert.equal(roles.granted.length, 1);
});

test('proration invoices (subscription_update) do not add time', async () => {
  const { db, handleEvent } = setup();
  const r = await handleEvent(invoicePaid('evt_p', '111', 'subscription_update'));
  assert.equal(r.handled, false);
  assert.equal(db.getUser('111'), undefined);
});

test('invoice without metadata falls back to the customer, then to the subscription', async () => {
  const stripe = { subscriptions: { retrieve: async (id) => ({ id, metadata: { discord_id: '333' } }) } };
  const { db, handleEvent } = setup({ stripe });
  // Unknown customer -> asks Stripe for the subscription metadata
  await handleEvent(invoicePaid('evt_a', null, 'subscription_create', { customer: 'cus_new' }));
  assert.equal(db.getUser('333').expires_at, NOW + 31 * DAY_MS);
  // Known customer -> found in the database
  await handleEvent(invoicePaid('evt_b', null, 'subscription_cycle', { customer: 'cus_new' }));
  assert.equal(db.getUser('333').expires_at, NOW + 62 * DAY_MS);
});

test('unknown payer throws (Stripe retries) and the event is NOT marked processed', async () => {
  const { db, handleEvent } = setup();
  await assert.rejects(handleEvent(invoicePaid('evt_x', null, 'subscription_create', { customer: 'cus_zzz' })));
  assert.equal(db.markEvent('evt_x', 'invoice.paid'), true);
});

test('checkout.session.completed: subscription mode links only; payment mode adds time', async () => {
  const { db, handleEvent } = setup();
  await handleEvent({ id: 'evt_c1', type: 'checkout.session.completed', data: { object: { id: 'cs_1', mode: 'subscription', client_reference_id: '111', customer: 'cus_1', subscription: 'sub_1', payment_status: 'paid' } } });
  assert.equal(db.getUser('111').expires_at, 0);
  assert.equal(db.getUser('111').stripe_customer_id, 'cus_1');

  await handleEvent({ id: 'evt_c2', type: 'checkout.session.completed', data: { object: { id: 'cs_2', mode: 'payment', client_reference_id: '222', customer: 'cus_2', payment_status: 'paid', amount_total: 1000, currency: 'usd' } } });
  assert.equal(db.getUser('222').expires_at, NOW + 31 * DAY_MS);

  // async payment methods: not paid yet -> nothing; paid later -> time added
  await handleEvent({ id: 'evt_c3', type: 'checkout.session.completed', data: { object: { id: 'cs_3', mode: 'payment', client_reference_id: '444', payment_status: 'unpaid' } } });
  assert.equal(db.getUser('444').expires_at, 0);
  await handleEvent({ id: 'evt_c4', type: 'checkout.session.async_payment_succeeded', data: { object: { id: 'cs_3', mode: 'payment', client_reference_id: '444', payment_status: 'paid' } } });
  assert.equal(db.getUser('444').expires_at, NOW + 31 * DAY_MS);
});

test('subscription deleted keeps the paid time; sweep removes role only after expiry', async () => {
  const { db, roles, clock, handleEvent } = setup();
  await handleEvent(invoicePaid('evt_1', '111', 'subscription_create'));
  await handleEvent({ id: 'evt_d', type: 'customer.subscription.deleted', data: { object: { id: 'sub_1', customer: 'cus_1', status: 'canceled', metadata: { discord_id: '111' } } } });
  const u = db.getUser('111');
  assert.equal(u.subscription_status, 'canceled');
  assert.equal(u.expires_at, NOW + 31 * DAY_MS);

  let s = await runSweep({ db, roles, config: CONFIG, now: NOW + 10 * DAY_MS });
  assert.equal(s.revoked, 0);
  s = await runSweep({ db, roles, config: CONFIG, now: NOW + 29 * DAY_MS });   // 2 days left, won't renew
  assert.equal(s.reminded, 1);
  s = await runSweep({ db, roles, config: CONFIG, now: NOW + 29.5 * DAY_MS });
  assert.equal(s.reminded, 0, 'reminder only once per expiry date');
  s = await runSweep({ db, roles, config: CONFIG, now: NOW + 31 * DAY_MS + 1 });
  assert.equal(s.revoked, 1);
  assert.deepEqual(roles.revoked, ['111']);
  assert.equal(db.getUser('111').has_role, 0);
});

test('no reminder for active auto-renewing subscriptions', async () => {
  const { db, roles, handleEvent } = setup();
  await handleEvent(invoicePaid('evt_1', '111', 'subscription_create'));
  const s = await runSweep({ db, roles, config: CONFIG, now: NOW + 29 * DAY_MS });
  assert.equal(s.reminded, 0);
});

test('payer not in the server yet: time saved, role given by a later sweep', async () => {
  const { db, roles, handleEvent } = setup();
  roles.inGuild = false;
  await handleEvent(invoicePaid('evt_1', '555', 'subscription_create'));
  assert.equal(db.getUser('555').has_role, 0);
  roles.inGuild = true;
  const s = await runSweep({ db, roles, config: CONFIG, now: NOW + DAY_MS });
  assert.equal(s.granted, 1);
  assert.equal(db.getUser('555').has_role, 1);
});

test('full refund takes the 31 days back and removes the role if nothing is left', async () => {
  const { db, roles, handleEvent } = setup();
  await handleEvent(invoicePaid('evt_1', '111', 'subscription_create'));
  await handleEvent({ id: 'evt_r', type: 'charge.refunded', data: { object: { id: 'ch_1', customer: 'cus_1', refunded: true, amount_refunded: 1000, currency: 'usd', metadata: {} } } });
  assert.equal(db.getUser('111').expires_at, NOW);
  assert.deepEqual(roles.revoked, ['111']);
});

test('HTTP: signed webhook accepted, bad signature rejected, duplicate ignored', async () => {
  const secret = 'whsec_test_dummy_secret';
  const stripe = new Stripe('sk_test_dummy_not_a_real_key');
  const { db, handleEvent } = setup();
  const app = createApp({ stripe, webhookSecret: secret, handleEvent });
  const server = app.listen(0, '127.0.0.1');
  await new Promise((r) => server.once('listening', r));
  const url = `http://127.0.0.1:${server.address().port}/stripe/webhook`;
  try {
    const payload = JSON.stringify(invoicePaid('evt_http', '777', 'subscription_create'));
    const header = stripe.webhooks.generateTestHeaderString({ payload, secret });
    let res = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json', 'stripe-signature': header }, body: payload });
    assert.equal(res.status, 200);
    assert.equal(db.getUser('777').expires_at, NOW + 31 * DAY_MS);

    res = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json', 'stripe-signature': header }, body: payload });
    assert.equal(res.status, 200);
    assert.equal((await res.json()).duplicate, true);
    assert.equal(db.getUser('777').expires_at, NOW + 31 * DAY_MS);

    const bad = stripe.webhooks.generateTestHeaderString({ payload, secret: 'whsec_wrong' });
    res = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json', 'stripe-signature': bad }, body: payload });
    assert.equal(res.status, 400);
    res = await fetch(url, { method: 'POST', headers: { 'content-type': 'application/json' }, body: payload });
    assert.equal(res.status, 400);
  } finally {
    server.close();
  }
});
