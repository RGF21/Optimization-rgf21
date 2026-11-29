// The public website (https://rgf21.com): landing page, Discord login, Stripe Checkout,
// account status, billing portal, legal pages and the app download.
// Purchases reuse src/checkout.js, so they carry client_reference_id + metadata.discord_id and the
// existing webhook adds the plan's days and gives the Premium role exactly like /premium in Discord.
import express from 'express';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import { fileURLToPath } from 'node:url';
import { createCheckout, createPortal, hasSubscription } from './checkout.js';
import { createRateLimiter } from './hwid.js';
import { isActive, DAY_MS } from './premium.js';
import { signValue, verifyValue, parseCookies, cookieHeader, safeEqual, randomToken } from './session.js';
import * as P from './site-pages.js';
import { planViews, planView, planByKey } from './plans.js';
import { currentRelease, tweakCatalog, changelog } from './site-data.js';
import { normalizeRefCode, resolveReferral, ensureRefCode, referralLink, referralStats, discountedPriceText, createCouponProvider } from './referral.js';

const ASSETS = path.join(path.dirname(fileURLToPath(import.meta.url)), '..', 'site', 'assets');
const DISCORD_API = 'https://discord.com/api/v10';
const SESSION_DAYS = 7;

/** Premium status of a user row, ready for the pages. */
export function statusOf(user, config, now = Date.now()) {
  const active = isActive(user, now);
  const left = active ? user.expires_at - now : 0;
  const leftText = !active ? '' : left >= DAY_MS
    ? `${Math.floor(left / DAY_MS)} day${Math.floor(left / DAY_MS) === 1 ? '' : 's'} left`
    : `${Math.max(1, Math.floor(left / 3600000))} hour${Math.floor(left / 3600000) > 1 ? 's' : ''} left`;
  return {
    active,
    daysLeft: active ? Math.floor(left / DAY_MS) : 0,
    leftText,
    expiresAt: user?.expires_at || 0,
    everHad: !!user?.expires_at,
    pcLinked: !!user?.hwid,
    subscribed: hasSubscription(user, config),
    subStatus: user?.subscription_status || null,
    hasCustomer: !!user?.stripe_customer_id,
    // The plan of their subscription (monthly / 3 months / yearly), for the account page.
    plan: user?.plan && planByKey(config, user.plan) ? planView(config, planByKey(config, user.plan)) : null,
  };
}

/**
 * Mounts the website on `app`. Only requests for the site host (and www) are handled here.
 * @param {import('express').Express} app
 */
export function mountSite(app, { db, stripe, config, sessionKey, fetchImpl: rawFetch = globalThis.fetch, now = () => Date.now(), referralCoupon = null, botReady = null }) {
  // Connections from the VPS to Discord sometimes time out while connecting. A connect timeout means
  // the request was never sent, so it is safe to try once more.
  const fetchImpl = async (url, opts = {}) => {
    try { return await rawFetch(url, opts); } catch (e) {
      if (e?.cause?.code !== 'UND_ERR_CONNECT_TIMEOUT') throw e;
      return rawFetch(url, { ...opts, signal: AbortSignal.timeout(10000) });
    }
  };
  const siteUrl = config.siteUrl;
  const site = new URL(siteUrl);
  const host = site.hostname;
  const secure = site.protocol === 'https:';
  const redirectUri = `${siteUrl}/auth/callback`;
  const SESS = secure ? '__Host-cali_s' : 'cali_s';
  const OAUTH = secure ? '__Host-cali_o' : 'cali_o';
  const REF = secure ? '__Host-cali_r' : 'cali_r';
  const REF_DAYS = 30;
  const refOn = config.referralEnabled !== false;
  const refPct = config.referralDiscountPct ?? 10;
  const coupon = referralCoupon || (stripe?.coupons ? createCouponProvider({ stripe, config }) : null);
  const loginReady = () => !!(config.siteOAuthClientId && config.discordClientSecret);
  const scopes = config.siteJoinGuild ? 'identify guilds.join' : 'identify';
  const downloadsDir = path.resolve(config.downloadsDir || path.dirname(config.siteDownloadFile || './downloads/x'));
  const premiumPackDir = path.resolve(config.premiumPackDir || './premium');
  const view = { priceText: config.sitePriceText, days: config.daysPerPayment, plans: planViews(config, config.referralEnabled !== false ? (config.referralDiscountPct ?? 10) : 0), resetDays: config.resetPcCooldownDays, invite: config.discordInviteUrl, siteUrl,
    referral: refOn, refPct, refDays: config.referralRewardDays ?? 30,
    legalEmail: config.legalEmail || '', legalAddress: config.legalAddress || '',
    // Real data (cached by file mtime): current release, tweak counts per category, release history.
    get release() { return currentRelease(downloadsDir); },
    get catalog() { return tweakCatalog({ downloadsDir, premiumPackDir, freePackDir: config.freePackDir ? path.resolve(config.freePackDir) : null }); },
    get changelog() { return changelog({ db, downloadsDir }); },
    get now() { return now(); } };

  const limitAuth = createRateLimiter({ limit: 30, windowMs: 10 * 60 * 1000, now });
  const limitPay = createRateLimiter({ limit: 15, windowMs: 10 * 60 * 1000, now });
  const limitDl = createRateLimiter({ limit: 30, windowMs: 10 * 60 * 1000, now });

  const router = express.Router();

  // www -> apex (nginx does this too; this is the fallback).
  router.use((req, res, next) => {
    if (req.hostname === `www.${host}`) return res.redirect(301, siteUrl + req.originalUrl);
    next();
  });

  // Security headers on every site response.
  router.use((req, res, next) => {
    res.set({
      'Content-Security-Policy': "default-src 'none'; img-src 'self' data: https://cdn.discordapp.com; style-src 'self'; font-src 'self'; script-src 'self'; " +
        "connect-src 'self'; manifest-src 'self'; form-action 'self' https://checkout.stripe.com https://billing.stripe.com; frame-ancestors 'none'; base-uri 'none'",
      'X-Content-Type-Options': 'nosniff',
      'X-Frame-Options': 'DENY',
      'Referrer-Policy': 'strict-origin-when-cross-origin',
      'Permissions-Policy': 'camera=(), microphone=(), geolocation=(), interest-cohort=()',
      'Cross-Origin-Opener-Policy': 'same-origin',
    });
    next();
  });

  router.use('/assets', express.static(ASSETS, { maxAge: '7d', index: false }));
  // Private / non-content URLs: never indexed (header works for files and redirects too).
  router.use((req, res, next) => {
    if (/^\/(account|auth|api|success|buy|download|releases|checkout|portal|logout)(\/|$)/.test(req.path)) res.set('X-Robots-Tag', 'noindex, nofollow');
    next();
  });
  const FAVICON = path.join(ASSETS, 'favicon.ico');
  router.get('/favicon.ico', (_req, res) => (fs.existsSync(FAVICON)
    ? res.set('Cache-Control', 'public, max-age=604800').type('image/x-icon').sendFile(FAVICON)
    : res.redirect(301, '/assets/favicon-32.png')));
  router.get('/robots.txt', (_req, res) => res.type('text/plain').send(
    `User-agent: *\nAllow: /\nAllow: /favicon.ico\nAllow: /assets/\nDisallow: /auth/\nDisallow: /account\nDisallow: /api/\nDisallow: /success\nDisallow: /buy\nDisallow: /releases/\nSitemap: ${siteUrl}/sitemap.xml\n`));
  const SITEMAP_LASTMOD = new Date().toISOString().slice(0, 10);   // the day this build started
  const LEGAL_LASTMOD = '2026-11-21';
  router.get('/sitemap.xml', (_req, res) => {
    // Pages that change with each release get the release date (or the build day, whichever is newer).
    const rel = view.release?.published ? new Date(view.release.published).toISOString().slice(0, 10) : '';
    const fresh = rel > SITEMAP_LASTMOD ? rel : SITEMAP_LASTMOD;
    const pages = [['/', '1.0', fresh], ['/windows-tweaks', '0.9', fresh], ['/install', '0.8', fresh], ['/fresh-install', '0.6', SITEMAP_LASTMOD], ['/rgf21-os', '0.7', SITEMAP_LASTMOD], ['/changelog', '0.7', fresh], ['/support', '0.5', SITEMAP_LASTMOD],
      ['/status', '0.3', SITEMAP_LASTMOD], ['/terms', '0.3', LEGAL_LASTMOD], ['/privacy', '0.3', LEGAL_LASTMOD], ['/refund', '0.3', LEGAL_LASTMOD]];
    res.type('application/xml').send(`<?xml version="1.0" encoding="UTF-8"?><urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">${pages.map(([p, pr, lm]) => `<url><loc>${siteUrl}${p}</loc><lastmod>${lm}</lastmod><priority>${pr}</priority></url>`).join('')}</urlset>`);
  });
  router.get('/site.webmanifest', (_req, res) => res.set('Cache-Control', 'public, max-age=86400').type('application/manifest+json').send(JSON.stringify({
    name: 'RGF21 - Windows tweaks for gaming', short_name: 'RGF21', start_url: '/', display: 'standalone', background_color: '#07070a', theme_color: '#07070a',
    icons: [48, 96, 192, 512].map((n) => ({ src: `/assets/icon-${n}.png`, sizes: `${n}x${n}`, type: 'image/png' })),
  })));

  // ---- Updates for RGF21.exe and the older CaliTweaks.exe (no cookies needed) ----
  const limitRel = createRateLimiter({ limit: 60, windowMs: 10 * 60 * 1000, now });
  router.get('/api/version', (req, res) => {
    const file = path.join(downloadsDir, 'version.json');
    res.set({ 'Cache-Control': 'no-cache, max-age=0', 'Access-Control-Allow-Origin': '*' });
    if (!fs.existsSync(file)) return res.status(404).json({ error: 'no_release' });
    res.type('application/json').send(fs.readFileSync(file));
  });
  router.get('/releases/:name', (req, res) => {
    const name = req.params.name;
    if (!/^((cali-tweaks|rgf21)-\d+(\.\d+){0,3}\.cmd|(CaliTweaks|RGF21)-\d+(\.\d+){0,3}\.exe)$/.test(name)) return res.status(404).type('text/plain').send('Not found');
    const wait = limitRel.hit(`ip:${ip(req)}`);
    if (wait) { res.set('Retry-After', String(wait)); return res.status(429).type('text/plain').send('Too many requests'); }
    const file = path.join(downloadsDir, 'releases', name);
    if (!fs.existsSync(file)) return res.status(404).type('text/plain').send('Not found');
    res.set('Cache-Control', 'public, max-age=31536000, immutable');
    res.download(file, name, { headers: { 'Content-Type': 'application/octet-stream', 'X-Content-Type-Options': 'nosniff' } });
  });

  // Session: a signed, httpOnly cookie with the Discord id, display name and a per-session CSRF token.
  router.use((req, res, next) => {
    const c = parseCookies(req.headers.cookie);
    req.cookiesParsed = c;
    const s = verifyValue(sessionKey, c[SESS], now());
    req.sess = s && /^\d{15,22}$/.test(s.id) ? s : null;
    res.set('Cache-Control', 'no-store');
    // Referral link (?ref=CODE): remembered for 30 days in a cookie, so it survives the Discord login.
    req.refCode = refOn ? normalizeRefCode(c[REF]) : null;
    const q = refOn && req.method === 'GET' ? normalizeRefCode(req.query.ref) : null;
    if (q && db.getUserByRefCode(q)) {
      req.refCode = q;
      res.append('Set-Cookie', cookieHeader(REF, q, { maxAge: REF_DAYS * 86400, secure }));
    }
    next();
  });

  /** What the pages show about a referral discount for this visitor (null = nothing to show). */
  function refView(req) {
    if (!refOn || !req.refCode) return null;
    const referrer = db.getUserByRefCode(req.refCode);
    if (!referrer) return null;
    const base = { pct: refPct, price: discountedPriceText(config.sitePriceText, refPct) };   // monthly; per plan: view.plans[].refPrice
    if (!req.sess) return { ...base, state: 'pending' };          // signed out: applied at checkout if eligible
    const r = resolveReferral(db, req.sess.id, req.refCode);
    if (r.referrerId) return { ...base, state: 'applied' };
    return r.reason === 'self' ? { ...base, state: 'self' } : null;
  }

  const ip = (req) => req.ip || 'x';
  const tooMany = (res, wait) => { res.set('Retry-After', String(wait)); return res.status(429).send(P.message(view, null, 'Slow down', 'Too many requests. Please wait a few minutes and try again.')); };
  const userView = (req) => (req.sess ? { id: req.sess.id, name: req.sess.n, avatar: req.sess.a, csrf: req.sess.c } : null);
  const statusFor = (req) => (req.sess ? statusOf(db.getUser(req.sess.id), config, now()) : null);
  const flashOf = (q) => ({ nopurchase: 'No purchase found on this Discord account yet.', already: 'You already have a running subscription - manage it below.', login: 'Signed in.', error: 'Something went wrong. Please try again in a minute.', cancelled: 'Checkout cancelled - nothing was charged.', signin_failed: 'Sign-in failed, please try again.' }[q] || '');

  /** CSRF check for POSTs: session token in the form + same-origin Origin header (when sent). */
  function checkPost(req) {
    if (!req.sess) return false;
    const origin = req.get('origin');
    if (origin && origin !== site.origin) return false;
    return safeEqual(req.body?.csrf, req.sess.c);
  }

  /** Size + SHA-256 of the launcher on the download page (cached per file version). */
  let exeCache = null;
  function exeInfo() {
    try {
      let file = path.resolve(config.siteDownloadExe || path.join(downloadsDir, 'RGF21.exe'));
      if (!fs.existsSync(file)) file = path.join(downloadsDir, 'CaliTweaks.exe');
      const st = fs.statSync(file);
      if (exeCache && exeCache.file === file && exeCache.mtime === st.mtimeMs) return exeCache.info;
      const info = { size: st.size, sha256: crypto.createHash('sha256').update(fs.readFileSync(file)).digest('hex') };
      exeCache = { file, mtime: st.mtimeMs, info };
      return info;
    } catch { return null; }
  }
  function statusChecks() {
    const rel = view.release;
    const exe = exeInfo();
    const cat = view.catalog;
    const checks = [
      { name: 'Website', ok: true, detail: 'rgf21.com' },
      { name: 'App updates', ok: !!rel?.version, detail: rel?.version ? `Serving v${rel.version}` : 'No release found' },
      { name: 'Download (RGF21.exe)', ok: !!exe, detail: exe ? 'Available' : 'Not available' },
      { name: 'Premium tweaks', ok: !!cat?.premiumCount, detail: cat?.premiumCount ? 'Premium pack available' : 'Not available' },
      { name: 'Sign in with Discord', ok: loginReady(), detail: loginReady() ? 'Configured' : 'Not configured' },
    ];
    if (typeof botReady === 'function') {
      let up = false; try { up = !!botReady(); } catch { up = false; }
      checks.push({ name: 'Discord bot', ok: up, detail: up ? 'Online' : 'Offline' });
    }
    return checks;
  }

  router.get('/', (req, res) => {
    res.send(P.home(view, userView(req), statusFor(req), { loginReady: loginReady(), flash: flashOf(req.query.m), ref: refView(req) }));
  });
  router.get('/windows-tweaks', (req, res) => res.send(P.windowsTweaks(view, userView(req))));
  router.get(['/features', '/tweaks'], (_req, res) => res.redirect(301, '/windows-tweaks'));
  router.get('/install', (req, res) => res.send(P.install(view, userView(req), { exe: exeInfo() })));
  router.get('/fresh-install', (req, res) => res.send(P.freshInstall(view, userView(req))));
  // RGF21 OS playbook: the page shows the download only once RGF21_OS_FILE (default downloads/RGF21-OS.zip) exists.
  const osFile = () => path.resolve(config.rgf21OsFile || path.join(downloadsDir, 'RGF21-OS.zip'));
  const osInfo = () => {
    const f = osFile();
    if (!fs.existsSync(f)) return null;
    const shaFile = f + '.sha256';
    const sha256 = fs.existsSync(shaFile) ? (fs.readFileSync(shaFile, 'utf8').match(/[a-f0-9]{64}/i) || [''])[0].toLowerCase() : '';
    return { size: fs.statSync(f).size, sha256 };
  };
  router.get('/rgf21-os', (req, res) => res.send(P.rgf21Os(view, userView(req), { file: osInfo() })));
  router.get(['/os', '/playbook'], (_req, res) => res.redirect(301, '/rgf21-os'));
  router.get(['/guide', '/clean-install', '/fresh-windows'], (_req, res) => res.redirect(301, '/fresh-install'));
  router.get('/changelog', (req, res) => res.send(P.changelogPage(view, userView(req))));
  router.get('/support', (req, res) => res.send(P.support(view, userView(req))));
  router.get('/status', (req, res) => res.send(P.status(view, userView(req), { checks: statusChecks() })));
  router.get('/terms', (req, res) => res.send(P.terms(view, userView(req))));
  router.get('/privacy', (req, res) => res.send(P.privacy(view, userView(req))));
  router.get('/refund', (req, res) => res.send(P.refund(view, userView(req))));

  router.get('/buy', (req, res) => {
    const pl = typeof req.query.plan === 'string' && planByKey(config, req.query.plan) ? req.query.plan : '';
    if (req.sess) return res.redirect(302, pl ? `/account?plan=${pl}#buy` : '/account');
    return res.redirect(302, `/auth/login?next=buy${pl ? `&plan=${pl}` : ''}`);
  });

  router.get('/account', (req, res) => {
    if (!req.sess) return res.redirect(302, '/auth/login?next=account');
    let referral = null;
    if (refOn) {
      const code = ensureRefCode(db, req.sess.id, now());
      referral = { code, link: referralLink(config, code), ...referralStats(db, req.sess.id) };
    }
    const row = db.getUser(req.sess.id);
    const history = db.paymentHistory ? db.paymentHistory(req.sess.id, 20) : [];
    let pending = 0;
    try { pending = db.raw?.prepare("SELECT created_at FROM reset_requests WHERE user_id = ? AND status = 'pending'").get(req.sess.id)?.created_at || 0; } catch { /* table missing in old test dbs */ }
    const pc = row ? { boundAt: row.hwid_bound_at || 0, resetAt: row.hwid_reset_at || 0, pending } : null;
    const selected = typeof req.query.plan === 'string' && planByKey(config, req.query.plan) ? req.query.plan : '';
    res.send(P.account(view, userView(req), statusFor(req), { flash: flashOf(req.query.m), ref: refView(req), referral, history, pc, selected }));
  });

  // --- Discord OAuth2 (authorization code flow, state in a signed short-lived cookie) ---
  router.get('/auth/login', (req, res) => {
    const wait = limitAuth.hit(`ip:${ip(req)}`);
    if (wait) return tooMany(res, wait);
    if (!loginReady()) {
      return res.status(503).send(P.message(view, null, 'Login is not configured yet',
        'Discord sign-in for the website is being set up. Meanwhile you can buy Premium in our Discord server: type <code>/premium</code> in any channel.'));
    }
    const next = ['buy', 'account'].includes(req.query.next) ? req.query.next : 'home';
    const pl = typeof req.query.plan === 'string' && planByKey(config, req.query.plan) ? req.query.plan : '';
    const state = randomToken(24);
    res.append('Set-Cookie', cookieHeader(OAUTH, signValue(sessionKey, { s: state, nx: next, pl, x: now() + 10 * 60 * 1000 }), { maxAge: 600, secure }));
    const q = new URLSearchParams({ client_id: config.siteOAuthClientId, response_type: 'code', redirect_uri: redirectUri, scope: scopes, state });   // no prompt=none: first-time users must see Discord's consent screen (prompt=none made every new visitor fail)
    res.redirect(302, `https://discord.com/oauth2/authorize?${q}`);
  });

  router.get('/auth/callback', async (req, res, next) => {
    try {
      const wait = limitAuth.hit(`ip:${ip(req)}`);
      if (wait) return tooMany(res, wait);
      if (!loginReady()) return res.redirect(302, '/');
      const st = verifyValue(sessionKey, req.cookiesParsed[OAUTH], now());
      res.append('Set-Cookie', cookieHeader(OAUTH, '', { maxAge: 0, secure }));
      if (req.query.error) return res.redirect(302, '/?m=signin_failed');   // Discord denied / user cancelled consent; not a Stripe cancel
      const code = typeof req.query.code === 'string' ? req.query.code : '';
      if (!st || !code || code.length > 200 || !safeEqual(req.query.state, st.s)) {
        return res.status(400).send(P.message(view, null, 'Sign-in expired', 'That sign-in link expired or was opened in another browser. <a href="/auth/login">Try again</a>.'));
      }

      // Code -> token
      const tr = await fetchImpl(`${DISCORD_API}/oauth2/token`, {
        method: 'POST',
        headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body: new URLSearchParams({ grant_type: 'authorization_code', code, redirect_uri: redirectUri, client_id: config.siteOAuthClientId, client_secret: config.discordClientSecret }),
        signal: AbortSignal.timeout(10000),
      });
      const tok = await tr.json().catch(() => null);
      if (!tr.ok || !tok?.access_token) {
        console.warn('[site] token exchange failed:', tr.status, tok?.error || '');
        return res.status(502).send(P.message(view, null, 'Sign-in failed', 'Discord did not accept the sign-in. <a href="/auth/login">Try again</a>.'));
      }
      const ur = await fetchImpl(`${DISCORD_API}/users/@me`, { headers: { Authorization: `Bearer ${tok.access_token}` }, signal: AbortSignal.timeout(8000) });
      const u = await ur.json().catch(() => null);
      if (!ur.ok || !u?.id) return res.status(502).send(P.message(view, null, 'Sign-in failed', 'Could not read your Discord account. <a href="/auth/login">Try again</a>.'));

      // Nice to have: put the buyer in the server so the bot can give the Premium role.
      if (config.siteJoinGuild && String(tok.scope || '').split(' ').includes('guilds.join')) {
        try {
          const jr = await fetchImpl(`${DISCORD_API}/guilds/${config.guildId}/members/${u.id}`, {
            method: 'PUT',
            headers: { Authorization: `Bot ${config.discordToken}`, 'Content-Type': 'application/json' },
            body: JSON.stringify({ access_token: tok.access_token }),
            signal: AbortSignal.timeout(8000),
          });
          if (jr.status === 201) console.log(`[site] added ${u.id} to the server`);
          else if (jr.status !== 204) console.warn(`[site] guild join for ${u.id} returned ${jr.status}`);
        } catch (e) { console.warn('[site] guild join failed:', e?.message || e); }
      }
      // We never store the Discord token: revoke it right away (best effort).
      fetchImpl(`${DISCORD_API}/oauth2/token/revoke`, {
        method: 'POST', headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
        body: new URLSearchParams({ token: tok.access_token, token_type_hint: 'access_token', client_id: config.siteOAuthClientId, client_secret: config.discordClientSecret }),
        signal: AbortSignal.timeout(8000),
      }).catch(() => {});

      const name = String(u.global_name || u.username || 'Discord user').slice(0, 64);
      const sess = { id: String(u.id), n: name, a: /^(a_)?[a-f0-9]{32}$/.test(u.avatar || '') ? u.avatar : '', c: randomToken(18), x: now() + SESSION_DAYS * DAY_MS };
      res.append('Set-Cookie', cookieHeader(SESS, signValue(sessionKey, sess), { maxAge: SESSION_DAYS * 86400, secure }));

      if (st.nx === 'buy') {
        // Buying needs the withdrawal-waiver checkbox, so send them to the Buy button on their account page.
        return res.redirect(303, st.pl && planByKey(config, st.pl) ? `/account?plan=${encodeURIComponent(st.pl)}#buy` : '/account#buy');
      }
      return res.redirect(303, st.nx === 'account' ? '/account' : '/account?m=login');
    } catch (e) { next(e); }
  });

  router.post('/auth/logout', express.urlencoded({ extended: false, limit: '2kb' }), (req, res) => {
    if (checkPost(req)) res.append('Set-Cookie', cookieHeader(SESS, '', { maxAge: 0, secure }));
    res.redirect(303, '/');
  });

  async function startCheckout(discordId, username, refCode = null, consent = '', plan = null) {
    const r = await createCheckout({
      db, stripe, config, discordId, username, source: 'website', refCode, referralCoupon: coupon, consent, plan,
      successUrl: `${siteUrl}/success?session_id={CHECKOUT_SESSION_ID}`,
      cancelUrl: `${siteUrl}/?m=cancelled#pricing`,
    });
    return r.already ? { already: true } : { url: r.session.url };
  }

  router.post('/checkout', express.urlencoded({ extended: false, limit: '2kb' }), async (req, res, next) => {
    try {
      const wait = limitPay.hit(`ip:${ip(req)}`) || (req.sess ? limitPay.hit(`u:${req.sess.id}`) : 0);
      if (wait) return tooMany(res, wait);
      if (!req.sess) return res.redirect(303, '/auth/login?next=buy');
      if (!checkPost(req)) return res.status(403).send(P.message(view, userView(req), 'Please try again', 'This page was open too long. <a href="/account">Reload it</a> and press Buy again.'));
      if (req.body?.waiver !== '1') return res.status(400).send(P.message(view, userView(req), 'Please tick the box', 'To buy Premium, tick the box above the Buy button to confirm Premium may start right away (EU withdrawal right). <a href="/account#buy">Back to your account</a>.'));
      // Plan allowlist: only monthly / quarterly / yearly (src/plans.js); no plan = monthly (older pages).
      const planKey = req.body?.plan === undefined || req.body.plan === '' ? null : String(req.body.plan);
      if (planKey !== null && !planByKey(config, planKey)) return res.status(400).send(P.message(view, userView(req), 'Unknown plan', 'That plan does not exist. <a href="/#pricing">Pick a plan</a> and try again.'));
      const r = await startCheckout(req.sess.id, req.sess.n, req.refCode, 'website-checkbox', planKey);
      return res.redirect(303, r.url || '/account?m=already');
    } catch (e) { next(e); }
  });

  router.post('/billing', express.urlencoded({ extended: false, limit: '2kb' }), async (req, res, next) => {
    try {
      const wait = limitPay.hit(`ip:${ip(req)}`);
      if (wait) return tooMany(res, wait);
      if (!req.sess) return res.redirect(303, '/auth/login?next=account');
      if (!checkPost(req)) return res.status(403).send(P.message(view, userView(req), 'Please try again', '<a href="/account">Reload the page</a> and try again.'));
      if (!config.enablePortal) return res.redirect(303, '/account');
      const portal = await createPortal({ db, stripe, discordId: req.sess.id, returnUrl: `${siteUrl}/account` });
      return res.redirect(303, portal ? portal.url : '/account?m=nopurchase');
    } catch (e) { next(e); }
  });

  router.get('/success', async (req, res) => {
    const sid = typeof req.query.session_id === 'string' && /^cs_(live|test)_[A-Za-z0-9]{10,200}$/.test(req.query.session_id) ? req.query.session_id : '';
    let paid = false;
    let owner = req.sess?.id || null;
    if (sid) {
      try {
        const cs = await stripe.checkout.sessions.retrieve(sid);
        paid = cs.status === 'complete';
        owner = cs.client_reference_id || owner;
        if (req.sess && cs.client_reference_id && cs.client_reference_id !== req.sess.id) owner = req.sess.id;
      } catch { /* unknown session id: just show the generic page */ }
    }
    const st = owner ? statusOf(db.getUser(owner), config, now()) : null;
    const tries = Math.min(parseInt(req.query.t, 10) || 0, 10);
    res.send(P.success(view, userView(req), { active: !!st?.active, status: st, paid, refresh: !st?.active && paid && tries < 8 ? `/success?session_id=${sid}&t=${tries + 1}` : '' }));
  });

  // The download is the Windows launcher (RGF21.exe): it installs the app and keeps it updated.
  const sendDownload = (req, res, file, name) => {
    const wait = limitDl.hit(`ip:${ip(req)}`);
    if (wait) return tooMany(res, wait);
    if (!fs.existsSync(file)) return res.status(404).send(P.message(view, userView(req), 'Download not available', 'The download is being updated. Please try again in a few minutes or ask in our Discord.'));
    res.set('Cache-Control', 'no-cache');
    res.download(file, name, { headers: { 'Content-Type': 'application/octet-stream', 'X-Content-Type-Options': 'nosniff' } });
  };
  router.get('/download', (req, res) => {
    let file = path.resolve(config.siteDownloadExe || path.join(downloadsDir, 'RGF21.exe'));
    if (!fs.existsSync(file)) file = path.join(downloadsDir, 'CaliTweaks.exe');   // before the first RGF21 launcher release
    sendDownload(req, res, file, 'RGF21.exe');
  });
  // The bare .cmd (no installer, no auto-update) for people who prefer it.
  router.get('/download/rgf21-os', (req, res) => sendDownload(req, res, osFile(), 'RGF21-OS.zip'));
  router.get('/download/cmd', (req, res) => sendDownload(req, res, path.resolve(config.siteDownloadFile), 'rgf21.cmd'));

  router.use((req, res) => res.status(404).send(P.notFound(view, userView(req))));

  // Only the site host (and www) goes through the router; bot.rgf21.com keeps its API/webhook.
  app.use((req, res, next) => {
    const h = req.hostname;
    if (h === host || h === `www.${host}`) return router(req, res, next);
    // bot.rgf21.com/auth/login (old links, bots): send people to the real website login, query string kept.
    if (req.method === 'GET' && req.path === '/auth/login') return res.redirect(302, `${siteUrl}/auth/login${req.url.includes('?') ? req.url.slice(req.url.indexOf('?')) : ''}`);
    if (req.method === 'GET' && req.path === '/') return res.redirect(302, siteUrl);
    next();
  });
}

/** Session key: SITE_SESSION_SECRET when set, else derived from the HWID signing key (stable, never leaves the server). */
export function deriveSessionKey(config, privateKey) {
  if (config.siteSessionSecret) return crypto.createHash('sha256').update(config.siteSessionSecret).digest();
  const pem = privateKey.export({ type: 'pkcs8', format: 'pem' });
  return crypto.createHmac('sha256', pem).update('cali-site-session-v1').digest();
}
