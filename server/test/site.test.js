import { test } from 'node:test';
import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import http from 'node:http';
import { openDb } from '../src/db.js';
import { createApp } from '../src/server.js';
import { mountSite, statusOf } from '../src/site.js';
import { createCheckout } from '../src/checkout.js';
import { signValue, verifyValue } from '../src/session.js';
import { DAY_MS } from '../src/premium.js';
import { PREMIUM_DIR } from './pack-dirs.js';

const NOW = Date.UTC(2026, 10, 17, 12, 0, 0);
const KEY = crypto.randomBytes(32);
const baseConfig = {
  siteUrl: 'http://127.0.0.1', siteOAuthClientId: '1572210874163134515', discordClientSecret: 'secret_x',
  siteJoinGuild: true, guildId: '1565275272763277323', discordToken: 'bot_tok', stripePriceId: 'price_1',
  paymentMode: 'subscription', enablePortal: true, daysPerPayment: 31, resetPcCooldownDays: 30,
  sitePriceText: '$10', discordInviteUrl: '', siteDownloadFile: '/nonexistent/cali-tweaks.cmd',
  premiumPackDir: PREMIUM_DIR,
};

function fakeStripe() {
  const calls = { checkout: [], portal: [] };
  return {
    calls,
    checkout: { sessions: {
      create: async (p) => { calls.checkout.push(p); return { id: 'cs_test_abc', url: 'https://checkout.stripe.com/c/pay/cs_test_abc' }; },
      retrieve: async (id) => ({ id, status: 'complete', client_reference_id: '123456789012345678' }),
    } },
    billingPortal: { sessions: { create: async (p) => { calls.portal.push(p); return { url: 'https://billing.stripe.com/p/session/x' }; } } },
  };
}

function fakeDiscord(log) {
  return async (url, opts = {}) => {
    log.push([opts.method || 'GET', url]);
    if (url.endsWith('/oauth2/token')) {
      const b = new URLSearchParams(opts.body);
      if (b.get('code') !== 'good_code' || b.get('client_secret') !== 'secret_x') return Response.json({ error: 'invalid_grant' }, { status: 400 });
      return Response.json({ access_token: 'at_1', scope: 'identify guilds.join', token_type: 'Bearer' });
    }
    if (url.endsWith('/users/@me')) return Response.json({ id: '123456789012345678', username: 'buyer', global_name: 'Buyer <b>', avatar: null });
    if (url.includes('/guilds/')) return new Response(null, { status: 201 });
    if (url.endsWith('/revoke')) return new Response(null, { status: 200 });
    return new Response('nope', { status: 404 });
  };
}

async function withSite(over, fn) {
  const db = openDb(':memory:');
  const stripe = fakeStripe();
  const log = [];
  const config = { ...baseConfig, ...over };
  const clock = { t: NOW };
  const app = createApp({ stripe, webhookSecret: 'x', handleEvent: async () => ({}), mountSite: (a) => mountSite(a, { db, stripe, config, sessionKey: KEY, fetchImpl: fakeDiscord(log), now: () => clock.t }) });
  const srv = app.listen(0, '127.0.0.1');
  await new Promise((r) => srv.once('listening', r));
  const base = `http://127.0.0.1:${srv.address().port}`;
  const get = (p, headers = {}) => fetch(base + p, { redirect: 'manual', headers });
  const post = (p, form, headers = {}) => fetch(base + p, { method: 'POST', redirect: 'manual', headers: { 'content-type': 'application/x-www-form-urlencoded', ...headers }, body: new URLSearchParams(form) });
  const rawGet = (p, host) => new Promise((res, rej) => http.get({ host: '127.0.0.1', port: srv.address().port, path: p, headers: { host } }, (r) => { r.resume(); res(r); }).on('error', rej));
  try { await fn({ db, stripe, log, get, post, rawGet, clock, config }); } finally { srv.close(); }
}

const sessCookie = (id = '123456789012345678', c = 'csrf_tok_abcdefghijk') => `cali_s=${encodeURIComponent(signValue(KEY, { id, n: 'Buyer', a: '', c, x: NOW + DAY_MS }))}`;
const cookieVal = (res, name) => (res.headers.getSetCookie().find((c) => c.startsWith(name + '=')) || '').split(';')[0];

test('pages render (200) with strict security headers; legal pages are complete', async () => {
  await withSite({}, async ({ get }) => {
    for (const p of ['/', '/terms', '/privacy', '/refund', '/windows-tweaks', '/install', '/fresh-install', '/changelog', '/support', '/status', '/site.webmanifest', '/assets/site.css', '/assets/logo-128.png', '/assets/icon-48.png', '/robots.txt']) {
      assert.equal((await get(p)).status, 200, p);
    }
    const home = await get('/');
    const html = await home.text();
    assert.match(home.headers.get('content-security-policy'), /script-src 'self'/);
    assert.equal(home.headers.get('x-frame-options'), 'DENY');
    for (const s of ['Buy Premium', 'Free vs Premium', '$10', '31 days', 'No monthly limit', '/resetpc', 'href="/download"', '/terms']) assert.ok(html.includes(s), s);
    assert.ok(!/<script>|style="/.test(html), 'no inline script/style (CSP)');
    // SEO: brand in title and h1, canonical, social cards, JSON-LD, robots + sitemap
    assert.match(html, /<title>RGF21 \u2013 Windows &amp; PC Gaming Tweaks for More FPS<\/title>/);
    assert.match(html, /<h1[^>]*>.*RGF21/);
    assert.match(html, /<link rel="canonical" href="[^"]+\/">/);
    for (const s of ['og:title', 'og:image', 'twitter:card', 'application/ld+json', '"SoftwareApplication"', '"Organization"', '"price":"10.00"', 'https://x.com/rgf2104']) assert.ok(html.includes(s), s);
    assert.ok(!/cali/i.test(html), 'no old brand on the home page');
    const robots = await (await get('/robots.txt')).text();
    for (const s of ['Disallow: /account', 'Disallow: /auth/', 'Disallow: /api/', 'Sitemap: ']) assert.ok(robots.includes(s), s);
    const sm = await (await get('/sitemap.xml')).text();
    assert.match(sm, /<loc>[^<]+\/<\/loc>/); assert.ok(!sm.includes('/account'));
    assert.match((await get('/account')).headers.get('x-robots-tag') || '', /noindex/);
    assert.match((await get('/api/version')).headers.get('x-robots-tag') || '', /noindex/);
    for (const p of ['/terms', '/privacy', '/refund']) {
      const t = await (await get(p)).text();
      assert.match(t, /Rafael Gon|Refund Policy/); assert.ok(!/\[[A-Z ]{4,}\]/.test(t), `no [PLACEHOLDER] left on ${p}`); assert.ok(!/cali/i.test(t), p);
    }
    const tos = await (await get('/terms')).text();
    for (const s of ['Luxembourg', '/resetpc', 'Limitation of liability', 'own risk', 'clawed back']) assert.ok(tos.includes(s), s);
    const pp = await (await get('/privacy')).text();
    for (const s of ['Stripe', 'Discord', 'Contabo', 'Cloudflare', 'HWID', 'CNPD', 'IP address']) assert.ok(pp.includes(s), s);
    assert.match(await (await get('/refund')).text(), /Article 16\(m\)/);
    assert.match(html, /href="https:\/\/x\.com\/rgf2104"/);
    assert.equal((await get('/nope')).status, 404);
  });
});

test('login not configured -> friendly 503 page, never a redirect', async () => {
  await withSite({ discordClientSecret: '' }, async ({ get }) => {
    const r = await get('/auth/login?next=buy');
    assert.equal(r.status, 503);
    assert.match(await r.text(), /not configured yet/);
  });
});

test('login redirects to Discord with state, scopes and the site redirect URI', async () => {
  await withSite({}, async ({ get }) => {
    const r = await get('/auth/login?next=buy');
    assert.equal(r.status, 302);
    const u = new URL(r.headers.get('location'));
    assert.equal(u.origin, 'https://discord.com');
    assert.equal(u.searchParams.get('client_id'), '1572210874163134515');
    assert.equal(u.searchParams.get('scope'), 'identify guilds.join');
    assert.equal(u.searchParams.get('redirect_uri'), 'http://127.0.0.1/auth/callback');
    assert.ok(u.searchParams.get('state').length >= 24);
    const oc = r.headers.getSetCookie().find((c) => c.startsWith('cali_o='));
    assert.match(oc, /HttpOnly/); assert.match(oc, /SameSite=Lax/);
  });
});

test('login does not send prompt=none (first-time users must see the Discord consent screen)', async () => {
  await withSite({}, async ({ get }) => {
    const u = new URL((await get('/auth/login?next=buy&plan=yearly')).headers.get('location'));
    assert.equal(u.searchParams.has('prompt'), false);
  });
});

test('callback with a Discord error shows "Sign-in failed", not the Stripe "Checkout cancelled" message', async () => {
  await withSite({}, async ({ get }) => {
    for (const err of ['access_denied', 'interaction_required', 'consent_required']) {
      const r = await get(`/auth/callback?error=${err}`);
      assert.equal(r.status, 302);
      assert.equal(r.headers.get('location'), '/?m=signin_failed');
    }
    const home = await (await get('/?m=signin_failed')).text();
    assert.match(home, /Sign-in failed, please try again\./);
    assert.ok(!home.includes('Checkout cancelled'));
    assert.match(await (await get('/?m=cancelled')).text(), /Checkout cancelled - nothing was charged\./);   // real Stripe cancel keeps its message
  });
});

test('bot host /auth/login redirects to the website login with the query string kept', async () => {
  await withSite({ siteUrl: 'https://rgf21.com' }, async ({ rawGet }) => {
    const r = await rawGet('/auth/login?next=buy&plan=monthly', 'bot.rgf21.com');
    assert.equal(r.statusCode, 302);
    assert.equal(r.headers.location, 'https://rgf21.com/auth/login?next=buy&plan=monthly');
    const r2 = await rawGet('/auth/login', 'bot.rgf21.com');
    assert.equal(r2.headers.location, 'https://rgf21.com/auth/login');
    assert.equal((await rawGet('/health', 'bot.rgf21.com')).statusCode, 200);
  });
});

test('callback: bad/missing state rejected; good one -> session, guild join, token revoked, Stripe checkout with discord id', async () => {
  await withSite({}, async ({ get, post, stripe, log }) => {
    assert.equal((await get('/auth/callback?code=good_code&state=forged')).status, 400);
    const login = await get('/auth/login?next=buy');
    const state = new URL(login.headers.get('location')).searchParams.get('state');
    const oc = cookieVal(login, 'cali_o');
    assert.equal((await get(`/auth/callback?code=good_code&state=wrong${state.slice(5)}`, { cookie: oc })).status, 400);
    const cb = await get(`/auth/callback?code=good_code&state=${state}`, { cookie: oc });
    assert.equal(cb.status, 303);
    assert.equal(cb.headers.get('location'), '/account#buy');   // Buy needs the withdrawal-waiver checkbox first
    assert.equal(stripe.calls.checkout.length, 0);
    const sc0 = cb.headers.getSetCookie().find((c) => c.startsWith('cali_s=')).split(';')[0];
    const acct0 = await (await get('/account', { cookie: sc0 })).text();
    assert.match(acct0, /name="waiver" value="1" required/);
    const csrfTok = (acct0.match(/name="csrf" value="([^"]+)"/) || [])[1];
    assert.equal((await post('/checkout', { csrf: csrfTok }, { cookie: sc0 })).status, 400);   // box not ticked
    const go = await post('/checkout', { csrf: csrfTok, waiver: '1' }, { cookie: sc0 });
    assert.equal(go.headers.get('location'), 'https://checkout.stripe.com/c/pay/cs_test_abc');
    const p = stripe.calls.checkout[0];
    assert.equal(p.metadata.withdrawal_waiver, 'website-checkbox');
    assert.match(p.custom_text.submit.message, /14-day right of withdrawal/);
    assert.equal(p.mode, 'subscription');
    assert.equal(p.client_reference_id, '123456789012345678');
    assert.equal(p.metadata.discord_id, '123456789012345678');
    assert.equal(p.subscription_data.metadata.discord_id, '123456789012345678');
    assert.deepEqual(p.line_items, [{ price: 'price_1', quantity: 1 }]);
    assert.match(p.success_url, /\/success\?session_id=\{CHECKOUT_SESSION_ID\}$/);
    assert.ok(log.some(([m, u]) => m === 'PUT' && u.endsWith('/guilds/1565275272763277323/members/123456789012345678')));
    assert.ok(log.some(([, u]) => u.endsWith('/oauth2/token/revoke')));
    const sc = cb.headers.getSetCookie().find((c) => c.startsWith('cali_s='));
    assert.match(sc, /HttpOnly/);
    const acct = await get('/account', { cookie: sc.split(';')[0] });
    const html = await acct.text();
    assert.equal(acct.status, 200);
    assert.ok(html.includes('Buyer &lt;b&gt;'), 'name is escaped');
  });
});

test('account shows days left + PC linked; checkout needs CSRF; already subscribed -> no second checkout; billing portal', async () => {
  await withSite({}, async ({ db, get, post, stripe }) => {
    const id = '123456789012345678';
    db.ensureUser(id, NOW); db.setExpiry(id, NOW + 12.5 * DAY_MS, NOW);
    db.raw.prepare('UPDATE users SET hwid = ? WHERE discord_id = ?').run('a'.repeat(64), id);
    const ck = sessCookie();
    let html = await (await get('/account', { cookie: ck })).text();
    assert.match(html, /12 days left/); assert.match(html, /PC linked<\/span><span>Yes/);
    assert.equal((await post('/checkout', {}, { cookie: ck })).status, 403);
    assert.equal((await post('/checkout', { csrf: 'csrf_tok_abcdefghijk' }, { cookie: ck, origin: 'https://evil.example' })).status, 403);
    const ok = await post('/checkout', { csrf: 'csrf_tok_abcdefghijk', waiver: '1' }, { cookie: ck });
    assert.equal(ok.status, 303); assert.match(ok.headers.get('location'), /^https:\/\/checkout\.stripe\.com\//);
    assert.equal((await post('/checkout', { csrf: 'x' })).headers.get('location'), '/auth/login?next=buy');   // logged out

    db.setSubscription(id, 'sub_1', 'active', NOW); db.setCustomer(id, 'cus_1', NOW);
    const n = stripe.calls.checkout.length;
    const again = await post('/checkout', { csrf: 'csrf_tok_abcdefghijk', waiver: '1' }, { cookie: ck });
    assert.equal(again.headers.get('location'), '/account?m=already');
    assert.equal(stripe.calls.checkout.length, n);
    html = await (await get('/', { cookie: ck })).text();
    assert.match(html, /Manage billing/);
    const b = await post('/billing', { csrf: 'csrf_tok_abcdefghijk' }, { cookie: ck });
    assert.equal(b.headers.get('location'), 'https://billing.stripe.com/p/session/x');
    assert.equal(stripe.calls.portal[0].customer, 'cus_1');
    // Tampered cookie = logged out
    assert.equal((await get('/account', { cookie: ck.slice(0, -3) + 'abc' })).headers.get('location'), '/auth/login?next=account');
  });
});

test('success page shows Premium active; download 404 then 200; www and other hosts redirect', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'site-'));
  const file = path.join(dir, 'cali-tweaks.cmd');
  await withSite({ siteDownloadFile: file, downloadsDir: dir }, async ({ db, get, rawGet }) => {
    db.ensureUser('123456789012345678', NOW); db.setExpiry('123456789012345678', NOW + 31 * DAY_MS, NOW);
    assert.match(await (await get('/success?session_id=cs_test_abcdefghijkl')).text(), /Premium is active/);
    assert.equal((await get('/download')).status, 404);
    assert.equal((await get('/download/cmd')).status, 404);
    fs.writeFileSync(file, 'echo hi\r\n');
    fs.writeFileSync(path.join(dir, 'CaliTweaks.exe'), 'MZ-old');   // only the pre-rename launcher exists: still served, as RGF21.exe
    const d0 = await get('/download');
    assert.equal(d0.status, 200); assert.match(d0.headers.get('content-disposition'), /filename="?RGF21\.exe"?$/); assert.equal(await d0.text(), 'MZ-old');
    assert.match(d0.headers.get('x-robots-tag') || '', /noindex/);
    fs.writeFileSync(path.join(dir, 'RGF21.exe'), 'MZ');
    const d = await get('/download');
    assert.equal(d.status, 200); assert.match(d.headers.get('content-disposition'), /filename="?RGF21\.exe"?$/); assert.equal(await d.text(), 'MZ');
    const c = await get('/download/cmd');
    assert.equal(c.status, 200); assert.match(c.headers.get('content-disposition'), /rgf21\.cmd/);
    const w = await rawGet('/terms?x=1', 'www.127.0.0.1');
    assert.equal(w.statusCode, 301); assert.equal(w.headers.location, 'http://127.0.0.1/terms?x=1');
    const b = await rawGet('/', 'bot.rgf21.com');
    assert.equal(b.statusCode, 302); assert.equal(b.headers.location, 'http://127.0.0.1');
    assert.equal((await rawGet('/terms', 'bot.rgf21.com')).statusCode, 404);
  });
});

test('auth endpoints are rate limited per IP', async () => {
  await withSite({}, async ({ get }) => {
    let last;
    for (let i = 0; i < 31; i++) last = await get('/auth/login');
    assert.equal(last.status, 429);
  });
});

test('signed values: tamper and expiry rejected; statusOf; shared checkout refuses a second subscription', async () => {
  const v = signValue(KEY, { id: '1', x: NOW + 1000 });
  assert.equal(verifyValue(KEY, v, NOW).id, '1');
  assert.equal(verifyValue(KEY, v, NOW + 2000), null);
  assert.equal(verifyValue(crypto.randomBytes(32), v, NOW), null);
  assert.equal(statusOf({ expires_at: NOW + 3 * 3600000 }, baseConfig, NOW).leftText, '3 hours left');
  assert.equal(statusOf(undefined, baseConfig, NOW).active, false);
  const db = openDb(':memory:'); db.ensureUser('9'); db.setSubscription('9', 'sub', 'canceling');
  const r = await createCheckout({ db, stripe: fakeStripe(), config: baseConfig, discordId: '9', successUrl: 's', cancelUrl: 'c' });
  assert.ok(r.already);
});

test('update API: /api/version serves version.json, /releases only serves safe release names', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'rel-site-'));
  await withSite({ downloadsDir: dir }, async ({ get }) => {
    assert.equal((await get('/api/version')).status, 404);
    fs.mkdirSync(path.join(dir, 'releases'));
    fs.writeFileSync(path.join(dir, 'version.json'), JSON.stringify({ version: '4.0', url: 'https://x/releases/cali-tweaks-4.0.cmd' }));
    fs.writeFileSync(path.join(dir, 'releases', 'cali-tweaks-4.0.cmd'), '<# : x');
    const v = await get('/api/version');
    assert.equal(v.status, 200); assert.match(v.headers.get('content-type'), /application\/json/);
    assert.match(v.headers.get('cache-control'), /no-cache/);
    assert.equal((await v.json()).version, '4.0');
    const r = await get('/releases/cali-tweaks-4.0.cmd');
    assert.equal(r.status, 200); assert.equal(await r.text(), '<# : x');
    for (const bad of ['/releases/..%2Fversion.json', '/releases/version.json', '/releases/cali-tweaks-4.1.cmd', '/releases/evil.exe']) assert.equal((await get(bad)).status, 404, bad);
  });
});


test('site v2: SEO pages, changelog, status, 404, account dashboard', async () => {
  const dl = path.join(os.tmpdir(), `rgf21-dl-${process.pid}`);
  fs.mkdirSync(dl, { recursive: true });
  fs.writeFileSync(path.join(dl, 'rgf21.cmd'), "@{ Id = 'a'; Cat = 'Gaming'; Name = 'A'; Level = 'Safe'\n@{ Id = 'b'; Cat = 'Runtimes'; Name = 'B'\n");
  fs.writeFileSync(path.join(dl, 'version.json'), JSON.stringify({ version: '9.9.0', published: '2026-11-18T00:00:00Z', notes: 'Old notes.' }));
  await withSite({ downloadsDir: dl }, async ({ get, db, clock }) => {
    const t = await (await get('/windows-tweaks')).text();
    assert.match(t, /<h1>Windows tweaks for gaming/);
    for (const s of ['<link rel="canonical" href="http://127.0.0.1/windows-tweaks">', '"BreadcrumbList"', '"SoftwareApplication"', 'Premium tweaks (', 'Free tweaks (']) assert.ok(t.includes(s), s);
    assert.ok(!/<script>|style="/.test(t), 'CSP');
    assert.ok(!/cali/i.test(t), 'no old brand');
    assert.equal((await get('/features')).status, 301);
    const home = await (await get('/')).text();
    assert.ok(home.includes('"alternateName":["RGF21 Windows Tweaks","rgf21.com"]'));
    assert.ok(home.includes('rel="manifest"') && home.includes('sizes="48x48"'));
    const sm = await (await get('/sitemap.xml')).text();
    for (const p of ['/windows-tweaks', '/install', '/fresh-install', '/rgf21-os', '/changelog', '/support']) assert.ok(sm.includes(`<loc>http://127.0.0.1${p}</loc>`), p);
    const robots = await (await get('/robots.txt')).text();
    assert.ok(robots.includes('Allow: /favicon.ico'));
    const man = await (await get('/site.webmanifest')).json();
    assert.equal(man.short_name, 'RGF21');
    db.enqueueUpdate({ kind: 'release', version: '9.9.1', notes: 'Faster apply. New switch.' }, clock.t);
    db.enqueueUpdate({ kind: 'pack', lines: ['NVIDIA tweaks updated'] }, clock.t + 1000);
    const cl = await (await get('/changelog')).text();
    assert.match(cl, /v9\.9\.1/); assert.match(cl, /<li>Faster apply\.<\/li>/); assert.match(cl, /Premium<\/span>NVIDIA tweaks updated/);
    assert.match(await (await get('/status')).text(), /Website/);
    const nf = await get('/does-not-exist');
    assert.equal(nf.status, 404); assert.match(await nf.text(), /Page not found/);
    db.ensureUser('123456789012345678', clock.t);
    db.setExpiry('123456789012345678', clock.t + 5 * DAY_MS, clock.t);
    db.logPayment({ discord_id: '123456789012345678', event_id: 'evt_1', kind: 'invoice:subscription_create', amount: 1000, currency: 'usd', old_expires: 0, new_expires: clock.t + 31 * DAY_MS, created_at: clock.t });
    const acct = await (await get('/account', { cookie: sessCookie() })).text();
    for (const s of ['Payment history', 'Premium payment', '$10.00', '+31', 'PC license', 'Reset request', 'data-until=']) assert.ok(acct.includes(s), s);
    assert.match(t, /Free tweaks \(1\)/);
  });
});

test('fresh Windows install guide covers official Windows only', async () => {
  const { FRESH_LINKS: L } = await import('../src/fresh-install-links.js');
  await withSite({}, async ({ get }) => {
    for (const from of ['/guide', '/clean-install', '/fresh-windows']) {
      const r = await get(from);
      assert.equal(r.status, 301, from);
      assert.equal(r.headers.get('location'), '/fresh-install');
    }
    const res = await get('/fresh-install');
    assert.equal(res.status, 200);
    const html = await res.text();
    assert.ok(!/<script>|style="/.test(html), 'no inline script/style (CSP)');
    assert.match(html, /<link rel="canonical" href="http:\/\/127\.0\.0\.1\/fresh-install">/);
    assert.match(html, /<h1>Fresh Windows install</);
    assert.ok(html.includes('"@type":"HowTo"'));
    for (const s of ['This erases the Windows drive', 'not recommended', 'Media Creation Tool', '8 GB or more', 'Windows Update', 'Then ', 'download RGF21', 'Optional: apply RGF21 OS', 'Back up first', 'href="/rgf21-os"', 'AME Wizard']) {
      assert.ok(html.includes(s), s);
    }
    for (const s of ['Task Manager', 'NVIDIA drivers', 'AMD chipset', 'Download Steam', 'Download Epic', '2–4 hours', '15–60 min', 'Should I reinstall']) {
      assert.ok(!html.includes(s), 'should not include ' + s);
    }
    for (const url of [L.win11, L.win10, L.ticketHelp]) assert.ok(html.includes(`href="${url}"`), url);
    assert.ok(html.includes('href="/install"'));
    assert.ok(html.includes('Get help'));
    assert.ok(!html.includes(L.reinstall), 'should not include Microsoft clean install help link');
    assert.ok(!html.includes('Clean install help'), 'should not include Clean install help');
    const home = await (await get('/')).text();
    assert.ok(home.includes('href="/fresh-install"'));
    const install = await (await get('/install')).text();
    assert.ok(install.includes('href="/fresh-install"'));
    const support = await (await get('/support')).text();
    assert.ok(support.includes('href="/fresh-install"'));
  });
});

test('RGF21 OS page: honest defaults warning, download only when the zip exists', async () => {
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'rgf21os-'));
  const zip = path.join(dir, 'RGF21-OS.zip');
  await withSite({ rgf21OsFile: zip }, async ({ get }) => {
    for (const from of ['/os', '/playbook']) {
      const r = await get(from);
      assert.equal(r.status, 301, from);
      assert.equal(r.headers.get('location'), '/rgf21-os');
    }
    let res = await get('/rgf21-os');
    assert.equal(res.status, 200);
    let html = await res.text();
    assert.ok(!/<script>|style="/.test(html), 'no inline script/style (CSP)');
    assert.match(html, /<link rel="canonical" href="http:\/\/127\.0\.0\.1\/rgf21-os">/);
    for (const s of ['removes Windows Defender', 'turns Windows Update off', 'mitigations', 'Keep', 'Coming soon', 'href="/rgf21-os" aria-current="page"', 'href="https://ameliorated.io"', 'href="/fresh-install"']) assert.ok(html.includes(s), s);
    assert.ok(!html.includes('href="/download/rgf21-os"'));
    assert.equal((await get('/download/rgf21-os')).status, 404);
    fs.writeFileSync(zip, 'PK\x03\x04test');
    fs.writeFileSync(zip + '.sha256', 'a'.repeat(64) + '  RGF21-OS.zip\n');
    html = await (await get('/rgf21-os')).text();
    assert.ok(html.includes('href="/download/rgf21-os"'));
    assert.ok(html.includes('a'.repeat(64)));
    res = await get('/download/rgf21-os');
    assert.equal(res.status, 200);
    assert.match(res.headers.get('content-disposition') || '', /RGF21-OS\.zip/);
  });
  fs.rmSync(dir, { recursive: true, force: true });
});
