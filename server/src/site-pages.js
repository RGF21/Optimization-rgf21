// HTML for the website. Everything dynamic goes through esc(). No inline scripts or styles (strict CSP).
// Numbers on the site come from real data (v.catalog, v.release, v.changelog - see src/site-data.js), never made up.
import { FRESH_LINKS as L } from './fresh-install-links.js';
const V = '21';   // bump to bust the asset cache
export const esc = (s) => String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));

const I = {
  bolt: '<path d="M13 2 4 14h7l-1 8 9-12h-7z"/>',
  gpu: '<rect x="2" y="7" width="20" height="10" rx="2"/><circle cx="8" cy="12" r="2"/><circle cx="15" cy="12" r="2"/><path d="M6 17v3M18 17v3"/>',
  target: '<circle cx="12" cy="12" r="9"/><circle cx="12" cy="12" r="5"/><circle cx="12" cy="12" r="1"/>',
  shield: '<path d="M12 3 4 6v6c0 5 3.5 8 8 9 4.5-1 8-4 8-9V6z"/><path d="m9 12 2 2 4-4"/>',
  wifi: '<path d="M2 9a15 15 0 0 1 20 0M5 12.5a10 10 0 0 1 14 0M8.5 16a5 5 0 0 1 7 0"/><circle cx="12" cy="19.5" r="1"/>',
  undo: '<path d="M9 14 4 9l5-5"/><path d="M4 9h11a5 5 0 0 1 0 10h-3"/>',
  download: '<path d="M12 3v12m0 0-5-5m5 5 5-5M4 21h16"/>',
  check: '<path d="m5 12 5 5 9-10"/>',
  refresh: '<path d="M21 12a9 9 0 1 1-3-6.7L21 8"/><path d="M21 3v5h-5"/>',
  gift: '<rect x="3" y="8" width="18" height="4" rx="1"/><path d="M12 8v13M5 12v9h14v-9M7.5 8a2.5 2.5 0 1 1 0-5C10 3 12 8 12 8s2-5 4.5-5a2.5 2.5 0 1 1 0 5"/>',
  copy: '<rect x="9" y="9" width="12" height="12" rx="2"/><path d="M5 15H4a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1h10a1 1 0 0 1 1 1v1"/>',
  link: '<path d="M10 14a5 5 0 0 0 7 0l3-3a5 5 0 0 0-7-7l-1 1M14 10a5 5 0 0 0-7 0l-3 3a5 5 0 0 0 7 7l1-1"/>',
  menu: '<path d="M4 7h16M4 12h16M4 17h16"/>',
  arrow: '<path d="M5 12h14m-6-6 6 6-6 6"/>',
  windows: '<path d="M3 5.5 10.5 4.5v7H3zM12 4.3 21 3v8.5h-9zM3 12.5h7.5v7L3 18.5zM12 12.5h9V21l-9-1.3z" fill="currentColor" stroke="none"/>',
  discord: '<path d="M8.5 15.5c3 1.3 4 1.3 7 0M9 11.5h.01M15 11.5h.01"/><path d="M7.2 6.3C8.6 5.7 10 5.4 12 5.4s3.4.3 4.8.9c1.7 2.6 2.6 5.4 2.6 8.6-1.4 1.2-3 2-4.6 2.5l-.8-1.6M7.2 6.3C5.5 8.9 4.6 11.7 4.6 14.9 6 16.1 7.6 16.9 9.2 17.4l.8-1.6"/>',
  chart: '<path d="M3 3v18h18"/><path d="m7 15 4-4 3 3 5-6"/>',
  lock: '<rect x="4" y="11" width="16" height="10" rx="2"/><path d="M8 11V7a4 4 0 0 1 8 0v4"/>',
  sparkle: '<path d="M12 3v4M12 17v4M3 12h4M17 12h4M6 6l2.5 2.5M15.5 15.5 18 18M6 18l2.5-2.5M15.5 8.5 18 6"/>',
  list: '<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
  pc: '<rect x="3" y="4" width="18" height="12" rx="2"/><path d="M8 20h8M12 16v4"/>',
  receipt: '<path d="M5 3h14v18l-3-2-2 2-2-2-2 2-2-2-3 2z"/><path d="M9 8h6M9 12h6"/>',
  help: '<circle cx="12" cy="12" r="9"/><path d="M9.5 9a2.5 2.5 0 1 1 3.5 2.3c-.6.3-1 .9-1 1.5V14M12 17h.01"/>',
  pulse: '<path d="M3 12h4l3-8 4 16 3-8h4"/>',
  key: '<circle cx="8" cy="15" r="4"/><path d="m11 12 9-9M17 6l3 3M15 8l2 2"/>',
  cpu: '<rect x="6" y="6" width="12" height="12" rx="2"/><path d="M9 2v4M15 2v4M9 18v4M15 18v4M2 9h4M2 15h4M18 9h4M18 15h4"/>',
};
const icon = (n) => `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${I[n]}</svg>`;
const avatarUrl = (u) => (u.avatar ? `https://cdn.discordapp.com/avatars/${u.id}/${u.avatar}.png?size=64` : `https://cdn.discordapp.com/embed/avatars/${Number(BigInt(u.id) >> 22n) % 6}.png`);
const when = (ms) => `<time data-ts="${ms}">${esc(new Date(ms).toISOString().slice(0, 16).replace('T', ' '))} UTC</time>`;
const day = (ms) => `<time data-ts="${ms}" data-fmt="date" datetime="${new Date(ms).toISOString()}">${esc(new Date(ms).toLocaleDateString('en-GB', { day: 'numeric', month: 'short', year: 'numeric', timeZone: 'UTC' }))}</time>`;
const csrf = (u) => `<input type="hidden" name="csrf" value="${esc(u.csrf)}">`;
const inviteHref = (v) => esc(v.invite || '#discord');   // DISCORD_INVITE_URL in .env

const X_HANDLE = '@rgf2104';
const X_URL = 'https://x.com/rgf2104';
// Fallbacks only when the data files can't be read (values of RGF21 4.3).
const FALLBACK = { free: 44, premium: 153, version: '4.3' };
const counts = (v) => {
  const c = v.catalog;
  return c?.ok ? { free: c.freeCount, premium: c.premiumCount, total: c.total, installs: c.installCount }
    : { free: FALLBACK.free, premium: FALLBACK.premium, total: FALLBACK.free + FALLBACK.premium, installs: 0 };
};
const appVersion = (v) => v.release?.version || FALLBACK.version;
// Premium plans (src/plans.js -> view.plans): monthly, 3 months, yearly. Fallback = the single $10 plan.
const plansV = (v) => (v.plans?.length ? v.plans : [{ key: 'monthly', name: 'Monthly', period: 'month', every: 'every month', months: 1, days: v.days || 31, price: v.priceText || '$10', perMonth: v.priceText || '$10', savePct: 0, saveAmount: '', refPrice: '', cents: 1000 }]);
const monthlyV = (v) => plansV(v).find((p) => p.months === 1) || plansV(v)[0];
const fromPerMonth = (v) => plansV(v).reduce((a, p) => (Math.floor(p.cents / p.months) < Math.floor(a.cents / a.months) ? p : a)).perMonth;
const perShort = (p) => (p.months === 1 ? 'month' : p.months === 12 ? 'year' : `${p.months} months`);
/** "$10/month, $25 every 3 months or $75/year" */
const priceList = (v) => { const t = plansV(v).map((p) => (p.months === 1 ? `${p.price}/month` : p.months === 12 ? `${p.price}/year` : `${p.price} every ${p.months} months`)); return t.length > 1 ? `${t.slice(0, -1).join(', ')} or ${t[t.length - 1]}` : t[0]; };
/** "31 days (monthly), 92 days (3 months) or 366 days (yearly)" */
const daysList = (v) => { const t = plansV(v).map((p) => `${p.days} days (${p.name.toLowerCase()})`); return t.length > 1 ? `${t.slice(0, -1).join(', ')} or ${t[t.length - 1]}` : `${plansV(v)[0].days} days`; };
const HOME_TITLE = 'RGF21 \u2013 Windows & PC Gaming Tweaks for More FPS';
const defaultDesc = (v) => `RGF21 is a Windows tweaks app for gamers: ${counts(v).total} one-click PC tweaks for more FPS and lower input latency, a free benchmark, a restore point before changes, and Premium from ${fromPerMonth(v)}/month.`;

// JSON-LD for search engines (data only, not executed, so the strict CSP still holds).
function jsonLd(v, extra = []) {
  const logo = `${v.siteUrl}/assets/icon-512.png`;
  const sameAs = [X_URL, v.invite].filter((x) => x && /^https:\/\//.test(x));
  const data = [
    { '@context': 'https://schema.org', '@type': 'Organization', '@id': `${v.siteUrl}/#org`, name: 'RGF21', url: `${v.siteUrl}/`,
      logo: { '@type': 'ImageObject', url: logo, width: 512, height: 512 }, sameAs },
    { '@context': 'https://schema.org', '@type': 'WebSite', '@id': `${v.siteUrl}/#website`, name: 'RGF21', alternateName: ['RGF21 Windows Tweaks', 'rgf21.com'],
      url: `${v.siteUrl}/`, publisher: { '@id': `${v.siteUrl}/#org` }, inLanguage: 'en' },
    { '@context': 'https://schema.org', '@type': 'SoftwareApplication', name: 'RGF21', alternateName: 'RGF21 Windows tweaks', url: `${v.siteUrl}/`,
      applicationCategory: 'UtilitiesApplication', applicationSubCategory: 'Windows gaming tweaks', operatingSystem: 'Windows 10, Windows 11',
      softwareVersion: appVersion(v), image: logo, screenshot: `${v.siteUrl}/assets/shot-essentials.png`,
      description: defaultDesc(v), downloadUrl: `${v.siteUrl}/download`, publisher: { '@id': `${v.siteUrl}/#org` },
      ...(v.release?.published ? { dateModified: new Date(v.release.published).toISOString().slice(0, 10) } : {}),
      offers: [
        { '@type': 'Offer', name: 'RGF21 Free', price: '0', priceCurrency: 'USD', url: `${v.siteUrl}/install` },
        ...plansV(v).map((p) => ({ '@type': 'Offer', name: `RGF21 Premium - ${p.name}`, price: (p.cents / 100).toFixed(2), priceCurrency: 'USD', url: `${v.siteUrl}/#pricing`,
          category: 'subscription', priceSpecification: { '@type': 'UnitPriceSpecification', price: (p.cents / 100).toFixed(2), priceCurrency: 'USD',
            billingDuration: p.months, unitCode: 'MON', referenceQuantity: { '@type': 'QuantitativeValue', value: p.months, unitCode: 'MON' } } })),
      ] },
    ...extra,
  ];
  return `<script type="application/ld+json">${JSON.stringify(data).replace(/</g, '\\u003c')}</script>`;
}
const crumbs = (v, name, path) => ({ '@context': 'https://schema.org', '@type': 'BreadcrumbList', itemListElement: [
  { '@type': 'ListItem', position: 1, name: 'RGF21', item: `${v.siteUrl}/` },
  { '@type': 'ListItem', position: 2, name, item: `${v.siteUrl}${path}` }] });

const NAV = [['/windows-tweaks', 'Tweaks'], ['/#pricing', 'Pricing'], ['/changelog', 'Changelog'], ['/install', 'Download'], ['/rgf21-os', 'RGF21 OS'], ['/support', 'Support']];

function layout(v, u, { title, desc, body, refresh = '', path = '/', noindex = false, ld = false, ldExtra = [], active = '' }) {
  const t = title ? `${title} | RGF21` : HOME_TITLE;
  const d = desc || defaultDesc(v);
  const url = v.siteUrl + path;
  const img = `${v.siteUrl}/assets/og.png?v=${V}`;
  return `<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1"><title>${esc(t)}</title>
<meta name="description" content="${esc(d)}"><meta name="theme-color" content="#07070a"><meta name="color-scheme" content="dark">
<meta name="robots" content="${noindex ? 'noindex, nofollow' : 'index, follow, max-image-preview:large'}">
${refresh ? `<meta http-equiv="refresh" content="3;url=${esc(refresh)}">` : ''}
${noindex ? '' : `<link rel="canonical" href="${esc(url)}">`}
<meta property="og:type" content="website"><meta property="og:site_name" content="RGF21"><meta property="og:locale" content="en_US"><meta property="og:url" content="${esc(url)}">
<meta property="og:title" content="${esc(t)}"><meta property="og:description" content="${esc(d)}">
<meta property="og:image" content="${esc(img)}"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta property="og:image:alt" content="RGF21 - Windows tweaks for gaming">
<meta name="twitter:card" content="summary_large_image"><meta name="twitter:site" content="${X_HANDLE}"><meta name="twitter:title" content="${esc(t)}"><meta name="twitter:description" content="${esc(d)}"><meta name="twitter:image" content="${esc(img)}">
<link rel="icon" href="/favicon.ico" sizes="16x16 32x32 48x48 64x64"><link rel="icon" type="image/png" sizes="48x48" href="/assets/icon-48.png?v=${V}"><link rel="icon" type="image/png" sizes="96x96" href="/assets/icon-96.png?v=${V}"><link rel="icon" type="image/png" sizes="192x192" href="/assets/icon-192.png?v=${V}"><link rel="apple-touch-icon" href="/assets/apple-touch-icon.png?v=${V}"><link rel="manifest" href="/site.webmanifest">
${ld ? jsonLd(v, ldExtra) : ldExtra.length ? `<script type="application/ld+json">${JSON.stringify(ldExtra).replace(/</g, '\\u003c')}</script>` : ''}
<link rel="preload" as="font" type="font/woff2" href="/assets/sora-var.woff2" crossorigin><link rel="preload" as="font" type="font/woff2" href="/assets/inter-var.woff2" crossorigin>
<link rel="stylesheet" href="/assets/site.css?v=${V}"><script src="/assets/boot.js?v=${V}"></script></head><body>
<a class="skip" href="#main">Skip to content</a>
<header class="nav"><div class="wrap">
<a class="brand" href="/" aria-label="RGF21 home"><img src="/assets/icon-128.png?v=${V}" width="44" height="44" alt="RGF21"></a>
<nav id="menu" aria-label="Main">${NAV.map(([h, l]) => `<a href="${h}"${active === h ? ' aria-current="page"' : ''}>${l}</a>`).join('')}<a class="show-sm" href="${u ? '/account' : '/auth/login?next=account'}">${u ? 'Your account' : 'Sign in'}</a></nav>
<div class="right">${u
    ? `<a class="user" href="/account"><img class="avatar" src="${esc(avatarUrl(u))}" width="28" height="28" alt=""><span class="hide-sm">${esc(u.name)}</span></a>`
    : `<a class="btn sm ghost hide-sm" href="/auth/login?next=account">Sign in</a>`}
<a class="btn sm red" href="/#pricing">Buy Premium</a>
<button class="menu-btn" type="button" aria-label="Menu" aria-controls="menu" aria-expanded="false">${icon('menu')}</button></div></div></header>
<main id="main">${body}</main>
<footer><div class="wrap"><div class="fgrid">
<div><a class="brand" href="/" aria-label="RGF21 home"><img src="/assets/icon-128.png?v=${V}" width="44" height="44" alt="RGF21"></a>
<p>One-click Windows, GPU and game tweaks for more FPS and lower latency. Every change is reversible.</p>
<a class="vbadge" href="/changelog"><span class="dot" aria-hidden="true"></span>RGF21 v${esc(appVersion(v))}${v.release?.published ? ` &middot; ${day(v.release.published)}` : ''}</a>
<div class="socials"><a href="${X_URL}" rel="noopener me" aria-label="RGF21 on X" title="@rgf2104 on X"><svg viewBox="0 0 24 24" width="18" height="18" aria-hidden="true"><path fill="currentColor" d="M18.244 2.25h3.308l-7.227 8.26 8.502 11.24H16.17l-5.214-6.817L4.99 21.75H1.68l7.73-8.835L1.254 2.25H8.08l4.713 6.231zm-1.161 17.52h1.833L7.084 4.126H5.117z"/></svg></a><a href="${inviteHref(v)}" rel="noopener" aria-label="RGF21 on Discord" title="Join the RGF21 Discord"><svg viewBox="0 0 24 24" width="20" height="20" aria-hidden="true"><path fill="currentColor" d="M20.317 4.37a19.79 19.79 0 0 0-4.885-1.515.074.074 0 0 0-.079.037c-.21.375-.444.864-.608 1.25a18.27 18.270 0 0 0-5.487 0 12.64 12.64 0 0 0-.617-1.25.077.077 0 0 0-.079-.037A19.74 19.74 0 0 0 3.677 4.37a.07.07 0 0 0-.032.027C.533 9.046-.32 13.58.099 18.057a.082.082 0 0 0 .031.057 19.9 19.9 0 0 0 5.993 3.03.078.078 0 0 0 .084-.028c.462-.63.874-1.295 1.226-1.994a.076.076 0 0 0-.041-.106 13.1 13.1 0 0 1-1.872-.892.077.077 0 0 1-.008-.128c.126-.094.252-.192.372-.292a.074.074 0 0 1 .077-.01c3.928 1.793 8.18 1.793 12.062 0a.074.074 0 0 1 .078.01c.12.098.246.198.373.292a.077.077 0 0 1-.006.127 12.3 12.3 0 0 1-1.873.892.077.077 0 0 0-.041.107c.36.698.772 1.362 1.225 1.993a.076.076 0 0 0 .084.028 19.84 19.84 0 0 0 6.002-3.03.077.077 0 0 0 .032-.054c.5-5.177-.838-9.674-3.549-13.66a.061.061 0 0 0-.031-.03zM8.02 15.33c-1.183 0-2.157-1.085-2.157-2.419 0-1.333.956-2.419 2.157-2.419 1.21 0 2.176 1.096 2.157 2.42 0 1.333-.956 2.418-2.157 2.418zm7.975 0c-1.183 0-2.157-1.085-2.157-2.419 0-1.333.955-2.419 2.157-2.419 1.21 0 2.176 1.096 2.157 2.42 0 1.333-.946 2.418-2.157 2.418z"/></svg></a></div></div>
<div><h4>Product</h4><ul><li><a href="/windows-tweaks">Windows tweaks</a></li><li><a href="/#compare">Free vs Premium</a></li><li><a href="/#pricing">Pricing</a></li><li><a href="/install">Download for Windows</a></li><li><a href="/changelog">Changelog</a></li></ul></div>
<div><h4>Help</h4><ul><li><a href="/support">Support</a></li><li><a href="/fresh-install">Fresh Windows install</a></li><li><a href="/#faq">FAQ</a></li><li><a href="/status">Status</a></li><li><a href="/account">Your account</a></li><li><a href="${inviteHref(v)}" rel="noopener">Discord</a></li></ul></div>
<div><h4>Legal</h4><ul><li><a href="/terms">Terms</a></li><li><a href="/privacy">Privacy</a></li><li><a href="/refund">Refunds</a></li></ul></div>
</div>
<div class="fbot"><span>&copy; ${new Date().getUTCFullYear()} RGF21. Payments by Stripe.</span><span>Not affiliated with Microsoft, NVIDIA, AMD, Epic Games or Valve. <a href="/terms#risk">Use at your own risk</a>.</span></div></div></footer>
<script src="/assets/site.js?v=${V}" defer></script></body></html>`;
}

/** Small page header used by the inner pages. */
const pageHead = (kicker, h1, sub) => `<div class="phead"><div class="aura" aria-hidden="true"></div><div class="wrap"><div class="kicker">${kicker}</div><h1>${h1}</h1>${sub ? `<p class="sub">${sub}</p>` : ''}</div></div>`;

function countdown(st) {
  if (!st?.active) return '';
  return `<span class="countdown" data-until="${st.expiresAt}">${esc(st.leftText)}</span>`;
}

function statusBox(st, v) {
  if (!st) return '';
  const pd = st.plan?.days || v.days;
  const sub = { active: 'Renews automatically', trialing: 'Renews automatically', canceling: "Cancelled - won't renew", canceled: 'No subscription', past_due: 'Payment failed - update your card' }[st.subStatus] || 'No subscription';
  return `<div class="status">
<div class="row"><span>Premium</span><b class="${st.active ? 'ok' : ''}">${st.active ? countdown(st) : (st.everHad ? 'Expired' : 'Not active')}</b></div>
${st.active ? `<div class="row"><span>Active until</span><span>${when(st.expiresAt)}</span></div><meter class="left" min="0" max="${Math.max(pd, st.daysLeft)}" value="${st.daysLeft}" aria-label="Days left">${st.daysLeft} days</meter>` : ''}
${st.plan && st.subscribed ? `<div class="row"><span>Plan</span><span>${esc(st.plan.name)} &middot; ${esc(st.plan.price)}/${esc(perShort(st.plan))}</span></div>` : ''}
<div class="row"><span>Subscription</span><span class="${st.subStatus === 'past_due' ? 'warn' : ''}">${esc(sub)}</span></div>
<div class="row"><span>PC linked</span><span>${st.pcLinked ? 'Yes' : 'No'}</span></div></div>`;
}

/** Banner for a visitor who came through a friend's referral link. */
function refBanner(ref) {
  if (!ref) return '';
  if (ref.state === 'self') return `<div class="refnote">That's your own referral link - share it with friends instead. The discount is for them.</div>`;
  return `<div class="refnote ok">${icon('gift')}<span><b>${ref.pct}% off applied</b> - a friend referred you. ${ref.state === 'applied' ? 'It comes off your first payment on any plan.' : 'Sign in and it comes off your first payment on any plan (new customers only).'}</span></div>`;
}

const consentBox = () => `<label class="consent"><input type="checkbox" name="waiver" value="1" required> <span>${esc(WAIVER_TEXT)} I agree to the <a href="/terms">Terms</a> and have read the <a href="/privacy">Privacy Policy</a> and <a href="/refund">Refund Policy</a>.</span></label>`;
const billingForm = (u, st) => (st?.hasCustomer ? `<form method="post" action="/billing">${csrf(u)}<button class="btn lg block" type="submit">Manage billing</button></form>` : '');

/** The button on one plan card (home page). Signed in and free to buy: submits the shared #buy form. */
function planCta(v, u, st, p, ref) {
  const applied = ref && ref.state !== 'self' && p.refPrice;
  const name = { monthly: 'Go monthly', quarterly: 'Get 3 months', yearly: 'Get 1 year' }[p.key] || `Get ${esc(p.name)}`;
  const label = `${name}${applied ? ` - ${esc(p.refPrice)} first payment` : ''}`;
  const cls = `btn ${p.key === 'yearly' ? 'red' : ''} lg block`;
  if (!u) return `<a class="${cls}" href="/auth/login?next=buy&amp;plan=${esc(p.key)}">${label}</a>`;
  if (st?.subscribed) return st.plan?.key === p.key || (!st.plan && p.months === 1) ? '<span class="btn lg block current" aria-disabled="true">Your plan</span>' : '';
  return `<button class="${cls}" type="submit" form="buy" name="plan" value="${esc(p.key)}">${label}</button>`;
}

/** Below the plan cards (home): sign-in note, or status + the consent form the card buttons submit. */
function pricingActions(v, u, st, loginReady, ref = null) {
  if (!u) return `<div class="buybox">${refBanner(ref)}${loginReady ? '<p class="note">Secure checkout by Stripe. You sign in with Discord so Premium lands on your account. Cancel anytime.</p>' : '<p class="note">Website sign-in is being set up - you can also type <code>/premium</code> in our Discord.</p>'}</div>`;
  const billing = billingForm(u, st);
  if (st.subscribed) {
    return `<div class="buybox">${statusBox(st, v)}${billing}<p class="note">Your subscription adds Premium time with every payment. To change plan, cancel in <b>Manage billing</b> and pick a new plan when it runs out. <a href="/install">Download the app</a>.</p></div>`;
  }
  return `<div class="buybox">${statusBox(st, v)}${refBanner(ref)}<form method="post" action="/checkout" id="buy">${csrf(u)}${consentBox()}<p class="note">Tick the box, then pick a plan above. Signed in as ${esc(u.name)}. Secure checkout by Stripe.</p></form>
${billing ? `<div class="gap"></div>${billing}` : ''}</div>`;
}

/** Account page: plan picker (radio cards) + consent + one Buy button. */
function buyForm(v, u, st, ref = null, selected = '') {
  const plans = plansV(v);
  const sel = plans.find((p) => p.key === selected) || plans[0];
  const applied = ref && ref.state === 'applied';
  const opts = plans.map((p) => `<label class="pick${p.key === 'yearly' ? ' best' : ''}"><input type="radio" name="plan" value="${esc(p.key)}"${p === sel ? ' checked' : ''} required>
<span class="pk"><b>${esc(p.name)}</b><span class="pp">${applied && p.refPrice ? `<s>${esc(p.price)}</s> ${esc(p.refPrice)}` : esc(p.price)}<small>/${esc(perShort(p))}</small></span>
<span class="pm">${p.months > 1 ? `${esc(p.perMonth)}/mo &middot; save ${p.savePct}%` : 'Billed monthly'}</span></span></label>`).join('');
  return `${statusBox(st, v)}${refBanner(ref)}<form method="post" action="/checkout" id="buy">${csrf(u)}<fieldset class="picks"><legend>Choose your plan</legend>${opts}</fieldset>${consentBox()}<button class="btn red lg block" type="submit">${st.active ? 'Subscribe and add time' : 'Buy Premium'}</button></form>
${billingForm(u, st) ? `<div class="gap"></div>${billingForm(u, st)}` : ''}<p class="note">Signed in as ${esc(u.name)}. Every plan has every feature and renews until you cancel. Secure checkout by Stripe.</p>`;
}

const FEATURES = [
  ['bolt', 'Game essentials', 'Hardware GPU scheduling, Game Mode, background recording off, a bigger shader cache and CPU priority for games.', 'Free'],
  ['chart', 'Free benchmark', 'Measure before and after: a benchmark score and an FPS capture, so you see what your tweaks really changed.', 'Free'],
  ['gpu', 'GPU driver tuning', 'Low-latency NVIDIA and AMD driver profiles and a stripped-down driver with no telemetry or extra services.'],
  ['target', 'Game Profiles', 'Finds the supported games installed on your PC (Fortnite, ROB RUN on Steam) and applies a best-performance profile, with a Play button and a free Undo.'],
  ['wifi', 'Network, mouse and power', 'Steadier ping, raw mouse input, the RGF21 Ultimate Performance power plan and a snappier Windows.'],
  ['shield', 'Debloat and privacy', 'Remove ads, Bing, Widgets and Copilot, stop telemetry, uninstall preinstalled apps and trim startup apps.', 'Free'],
  ['cpu', 'MSI and interrupts', 'Moves your graphics card, mouse and keyboard USB and network card onto their own CPU cores, MSI mode on, and USB controllers that never sleep.'],
  ['pulse', 'RAM cleaner and DNS', 'Free up standby memory in one click (automatic with Premium) and pick the fastest DNS server after a quick speed test.', 'Free'],
  ['refresh', 'Clean driver install', 'A clean NVIDIA driver install and the official DDU and NVCleanstall tools. Premium does a one-click clean reinstall.', 'Free'],
];
const SAFETY = [
  ['refresh', 'Restore point first', 'RGF21 can create a Windows restore point before it applies anything, so you can always roll back.'],
  ['undo', 'Undo every switch', 'Every tweak can be switched back off, and Game Profiles keep a copy of your settings.'],
  ['key', 'Signed updates', 'Each update is checked against a digital signature before it is installed. Only genuine RGF21 files run.'],
  ['list', 'Nothing hidden', 'Each switch says what it changes, how safe it is and whether a restart is needed.'],
];
const COMPARE = [
  ['Overview and health checks', 1], ['Free benchmark (before/after score and FPS capture)', 1], ['Game essentials', 1], ['Sound (low-latency audio)', 1], ['Privacy, Ads and Start', 1], ['Connection test, runtimes and drivers', 1], ['RAM cleaner and DNS picker', 1], ['Clean driver install (NVIDIA clean install, DDU)', 1],
  ['Quick presets', 0], ['GPU performance (NVIDIA / AMD)', 0], ['Game Profiles (Fortnite, ROB RUN)', 0],
  ['MSI and interrupts (GPU, USB, network)', 0], ['Automatic RAM cleaning and one-click clean driver reinstall', 0], ['Mouse and keyboard, Responsiveness, Power', 0], ['Network tweaks', 0], ['System and Services', 0],
  ['Remove apps and Startup apps', 0], ['Gaming session, Discord, Tools and Restore points', 0],
];
const faq = (v) => [
  ['How do I activate Premium in the app?', `Buy Premium here (you sign in with Discord). Then open RGF21, go to the <b>Premium</b> page and press <b>Connect Discord</b> with the same account. If you're already connected, press <b>Re-check</b>. Premium unlocks within seconds, and the app re-checks at launch and every few hours.`],
  ['Is Premium locked to one PC?', `Yes. Premium works on <b>1 PC</b> at a time (hardware lock). The first PC that opens RGF21 with your Discord account gets linked. New PC or reinstalled Windows? Type <code>/resetpc</code> in our Discord to ask staff to move it - once they approve, the next PC you open RGF21 on gets linked. No monthly limit.`],
  ['How does billing work?', `Premium is a subscription through Stripe: <b>${esc(priceList(v))}</b>. Every plan has every feature. Each payment adds <b>${esc(daysList(v))}</b> to your account, on top of any time you still have, and the subscription renews until you cancel. Cancel anytime from <b>Manage billing</b> - you keep the days you already paid for.`],
  ...(plansV(v).length > 1 ? [['Which plan should I pick?', `They all unlock the same features. ${plansV(v).filter((p) => p.months > 1).map((p) => `<b>${esc(p.name)}</b> works out to <b>${esc(p.perMonth)}/month</b> (${p.savePct}% less than paying monthly)`).join(' and ')}. Monthly is the most flexible. To switch plan, cancel in <b>Manage billing</b>, then buy the new plan when your time runs out (or right away - time always stacks).`]] : []),
  ['Do these Windows tweaks really give more FPS?', 'They remove the things that cost frames and add input delay: background recording, power saving, driver overhead, network throttling and background apps. How much you gain depends on your PC and games, so RGF21 includes a free benchmark: run it before and after and compare.'],
  ['How do updates work?', 'Open RGF21 with <b>RGF21.exe</b> (or the Start Menu shortcut it creates). Every time it starts it checks for a new version and installs it before the app opens. Each update is checked against a digital signature first, so only genuine RGF21 files are installed. Offline? It simply opens the version you already have. See the <a href="/changelog">changelog</a> for what changed.'],
  ['Windows says "Windows protected your PC" - is that normal?', 'Yes, for now. RGF21.exe is new and not code-signed yet, so Microsoft SmartScreen doesn\'t know it. Click <b>More info</b>, then <b>Run anyway</b>. Only download RGF21 from this website. The <a href="/install">download page</a> shows it step by step.'],
  ['Do I need to be in the Discord server?', 'Premium is tied to your Discord account and the bot gives you the Premium role in our server. When you sign in here we add you to the server automatically, so there is nothing else to do.'],
  ['Is it safe for my PC?', 'RGF21 makes a restore point before risky changes, and every switch can be turned back off. Each tweak shows exactly which Windows setting it changes. Premium switches you turned on can still be turned off after Premium ends.'],
  ...(v.referral ? [['How does Refer a friend work?', `Copy your link on <a href="/account#referral">your account page</a> (or type <code>/referral</code> in Discord). New customers who use it get <b>${v.refPct}% off</b> their first payment. When your first referred friend's payment goes through, you get <b>${v.refDays} days of Premium free</b>. That reward is one-time per account.`]] : []),
  ['What do I need?', 'A Windows 10 or Windows 11 PC and an administrator account. Download RGF21.exe and run it: it installs RGF21, keeps it up to date and asks for admin rights because it changes Windows settings.'],
];

const shot = (name, alt, eager) => `<picture><source type="image/webp" srcset="/assets/shot-${name}-800.webp?v=${V} 800w, /assets/shot-${name}.webp?v=${V} 1320w" sizes="(max-width:1100px) 100vw, 1080px"><img src="/assets/shot-${name}.png?v=${V}" width="1320" height="880" alt="${alt}"${eager ? ' fetchpriority="high"' : ' loading="lazy" decoding="async"'}></picture>`;
const GALLERY = [
  ['essentials', 'Game essentials', 'Game essentials page with GPU and display switches'],
  ['gpu', 'GPU performance', 'GPU performance page with the NVIDIA low-latency driver profile'],
  ['profiles', 'Game Profiles', 'Game Profiles page with Fortnite and ROB RUN and a Play button'],
  ['premium', 'Premium', 'Premium page showing the days left and the PC lock'],
];

/** Homepage "Refer a friend" section. */
function referSection(v, u) {
  if (!v.referral) return '';
  return `<section id="refer"><div class="wrap"><div class="head rv"><div class="kicker">Refer a friend</div><h2>They get ${v.refPct}% off. You get ${v.refDays} days free.</h2>
<p class="sub">Share your personal link. Your friend saves ${v.refPct}% on their first payment, and when your first friend buys Premium you get ${v.refDays} days of Premium for free - a <b>one-time reward</b>.</p></div>
<div class="steps3">
<div class="step rv d1"><div class="n">1</div><h3>Get your link</h3><p>Sign in and open <b>Your account</b> (or type <code>/referral</code> in our Discord) and copy your link.</p></div>
<div class="step rv d2"><div class="n">2</div><h3>Your friend saves ${v.refPct}%</h3><p>New customers who open your link get <b>${v.refPct}% off</b> their first payment, applied automatically at checkout.</p></div>
<div class="step rv d3"><div class="n">3</div><h3>You get ${v.refDays} days free</h3><p>When your first referred friend's payment goes through, ${v.refDays} days of Premium are added to your account. One time per account.</p></div>
</div>
<div class="cta center-cta rv">${u ? `<a class="btn red lg" href="/account#referral">${icon('link')}Get your referral link</a>` : `<a class="btn red lg" href="/auth/login?next=account">${icon('link')}Sign in to get your link</a>`}</div></div></section>`;
}

/** "Latest update" card (home page). */
function latestCard(v) {
  const r = v.changelog?.[0];
  if (!r) return '';
  return `<section id="latest" class="alt"><div class="wrap"><div class="latest rv">
<div class="lhead"><span class="ver">v${esc(r.version)}</span><div><div class="kicker">Latest update</div>${r.date ? `<span class="muted">Released ${day(r.date)}</span>` : ''}</div></div>
<ul class="clist">${r.lines.slice(0, 4).map((l) => `<li>${esc(l)}</li>`).join('')}${r.premium.map((l) => `<li><span class="ptag">Premium</span>${esc(l)}</li>`).join('')}</ul>
<a class="btn" href="/changelog">${icon('list')}Full changelog</a></div></div></section>`;
}

/** Category chips with real counts (home + tweaks page). */
function catChips(v, limit = 99) {
  const c = v.catalog;
  if (!c?.ok) return '';
  return `<div class="chips">${c.free.map((r) => `<span class="chip free">${esc(r.name)}<b>${r.n}</b></span>`).join('')}${c.premium.slice(0, limit).map((r) => `<span class="chip">${esc(r.name)}<b>${r.n}</b></span>`).join('')}</div>`;
}

export function home(v, u, st, { loginReady, flash, ref = null }) {
  const n = counts(v);
  const body = `<div class="hero"><div class="aura" aria-hidden="true"></div><div class="grid-bg" aria-hidden="true"></div><div class="wrap">
${flash ? `<div class="flash">${esc(flash)}</div><br>` : ''}
${ref && ref.state !== 'self' ? `<div class="rv">${refBanner(ref)}</div>` : ''}
<a class="pill rv" href="/changelog"><span class="dot">v${esc(appVersion(v))}</span>${v.changelog?.[0]?.lines?.[0] ? 'See what\'s new in the latest update' : 'Now called RGF21'} ${icon('arrow')}</a>
<h1 class="rv d1"><span class="h1brand">RGF21</span>Windows tweaks for<br><span class="grad">more FPS.</span></h1>
<p class="lead rv d2">${n.total} one-click Windows, GPU and game tweaks for higher FPS, lower input latency and less background noise. A restore point first, and every switch can be turned back off.</p>
<div class="cta rv d3"><a class="btn red lg" href="/install">${icon('windows')}Download free</a><a class="btn lg" href="#pricing">Get Premium - from ${esc(fromPerMonth(v))}/mo ${icon('arrow')}</a></div>
<p class="small rv d4"><span>${icon('check')}${n.free} free tweaks, no account</span><span>${icon('check')}Windows 10 and 11</span><span>${icon('check')}Updates itself</span></p>
<div class="stage rv d4"><div class="tilt"><div class="float"><div class="frame">${shot('essentials', 'The RGF21 app showing the Game essentials page', true)}</div></div></div>
<div class="reflect" aria-hidden="true"><div class="frame"><img src="/assets/shot-essentials-800.webp?v=${V}" width="800" height="533" alt="" loading="lazy" decoding="async"></div></div></div>
</div></div>

<div class="stats"><div class="wrap"><ul class="rv">
<li><b>${n.total}</b><span>one-click tweaks</span></li>
<li><b>${n.free}</b><span>free forever</span></li>
<li><b>Restore point</b><span>before changes</span></li>
<li><b>Signed updates</b><span>checked on every launch</span></li>
<li><b>Win 10 &amp; 11</b><span>both supported</span></li>
</ul></div></div>

<section id="features"><div class="wrap"><div class="head rv"><div class="kicker">Features</div><h2>PC gaming tweaks that make games feel faster</h2>
<p class="sub">The FPS tweaks competitive players change by hand, explained in plain words and applied in one click.</p></div>
<div class="grid">${FEATURES.map(([i, h, p, badge], k) => `<div class="card feat rv d${(k % 3) + 1}">${badge ? `<span class="badge">${badge}</span>` : ''}<div class="ic">${icon(i)}</div><h3>${h}</h3><p>${p}</p></div>`).join('')}</div>
${v.catalog?.ok ? `<div class="cats rv"><h3>Every tweak category in RGF21</h3>${catChips(v)}<p class="note"><span class="chip free mini">Free</span> categories are included in the free version. <a href="/windows-tweaks">See all Windows tweaks by category</a>.</p></div>` : ''}
</div></section>

<section id="safety" class="alt"><div class="wrap"><div class="head rv"><div class="kicker">Safe by design</div><h2>Tweak with confidence</h2>
<p class="sub">Changing Windows settings should never be a gamble.</p></div>
<div class="grid four">${SAFETY.map(([i, h, p], k) => `<div class="card mini rv d${(k % 4) + 1}"><div class="ic">${icon(i)}</div><h3>${h}</h3><p>${p}</p></div>`).join('')}</div></div></section>

<section id="how"><div class="wrap"><div class="head rv"><div class="kicker">How it works</div><h2>Tuned in three steps</h2>
<p class="sub">No guides, no registry editing, no guesswork.</p></div>
<div class="steps3">
<div class="step rv d1"><div class="n">1</div><h3>Download and run</h3><p>Get <b>RGF21.exe</b>. It installs the app, adds a Start Menu shortcut and keeps itself up to date.</p></div>
<div class="step rv d2"><div class="n">2</div><h3>Pick your tweaks</h3><p>Flip the switches you want or press <b>Recommended</b>. Each one says what it changes and how safe it is.</p></div>
<div class="step rv d3"><div class="n">3</div><h3>Apply and play</h3><p>RGF21 makes a restore point, applies everything in one go and you're back in game. Run the benchmark to compare.</p></div>
</div></div></section>

<section id="gallery" class="alt"><div class="wrap"><div class="head rv"><div class="kicker">Screenshots</div><h2>Clean, fast and clear</h2>
<p class="sub">A dark, focused app that shows the real state of your PC.</p></div>
<div class="tabs rv" role="tablist" aria-label="Screenshots">${GALLERY.map(([, l], k) => `<button type="button" role="tab" id="tab-${k + 1}" aria-controls="slide-${k + 1}" aria-selected="${k === 0}"${k ? ' tabindex="-1"' : ''}>${l}</button>`).join('')}</div>
<div class="gallery rv">${GALLERY.map(([nm, , alt], k) => `<div class="slide${k === 0 ? ' on' : ''}" id="slide-${k + 1}" role="tabpanel" aria-labelledby="tab-${k + 1}"><div class="frame"><div class="chrome" aria-hidden="true"><i></i><i></i><i></i></div>${shot(nm, alt)}</div></div>`).join('')}
</div><p class="caption">Rendered previews of RGF21. Your switches and numbers depend on your PC.</p></div></section>

<section id="compare"><div class="wrap"><div class="head rv"><div class="kicker">Free vs Premium</div><h2>Start free. Unlock everything.</h2>
<p class="sub">The free version covers the essentials. Premium opens every page in the app.</p></div>
<div class="cmp rv"><table><thead><tr><th>Feature</th><th>Free</th><th class="p">Premium</th></tr></thead><tbody>
<tr class="tot"><td>One-click tweaks</td><td>${n.free}</td><td class="p">${n.total}</td></tr>
${COMPARE.map(([f, free]) => `<tr><td>${f}</td><td>${free ? '<span class="yes" aria-label="Yes">&#10003;</span>' : '<span class="no" aria-label="No">&mdash;</span>'}</td><td class="p"><span class="yes" aria-label="Yes">&#10003;</span></td></tr>`).join('')}
<tr class="tot"><td>Price</td><td>$0</td><td class="p">${plansV(v).length > 1 ? `from ${esc(fromPerMonth(v))}/mo` : `${esc(plansV(v)[0].price)}/mo`}</td></tr>
</tbody></table></div></div></section>

<section id="pricing" class="alt"><div class="wrap"><div class="head rv"><div class="kicker">Pricing</div><h2>Simple, honest pricing</h2>
<p class="sub">Every plan unlocks all ${n.total} tweaks and every page.${plansV(v).length > 1 ? ` Pay monthly, or save with ${plansV(v).filter((p) => p.months > 1).map((p) => `${p.months === 12 ? 'a year' : `${p.months} months`} (${esc(p.perMonth)}/mo)`).join(' or ')}.` : ''} Cancel anytime.</p></div>
<div class="plans${plansV(v).length > 1 ? ' three' : ''}">
${plansV(v).map((p, k) => `<div class="plan${p.key === 'yearly' || plansV(v).length === 1 ? ' pro' : ''} rv d${k + 1}">${p.savePct ? `<span class="tag">SAVE ${p.savePct}%</span>` : ''}<h3><img src="/assets/icon-64.png?v=${V}" width="28" height="28" alt="">${esc(p.name)}</h3>
<p class="desc">${p.months === 1 ? 'Flexible. Pay as you go, cancel anytime.' : p.months === 12 ? `A full year of Premium, ${esc(p.saveAmount)} less than monthly.` : `Three months of Premium, ${esc(p.saveAmount)} less than monthly.`}</p>
<div class="amount"><b>${esc(p.price)}</b><span>/ ${esc(perShort(p))}</span></div>
<p class="permo">${p.months > 1 ? `<b>${esc(p.perMonth)}/mo</b><span class="save">save ${esc(p.saveAmount)}</span>` : '<span>Billed every month</span>'}</p>
<ul><li><span>All ${n.total} tweaks, every page, GPU tuning and Game Profiles</span></li><li><span>${p.days} days per payment, added on top of any time left</span></li><li><span>Works on 1 PC - staff move it to a new PC on request</span></li><li><span>Renews ${esc(p.every)} - cancel anytime, keep your days</span></li></ul>
${planCta(v, u, st, p, ref)}</div>`).join('\n')}
</div>
${pricingActions(v, u, st, loginReady, ref)}
<div class="freebar rv"><div class="fb"><b>Free</b><span>$0 forever</span></div><p>${n.free} tweaks: Game essentials, Sound, Privacy, Ads and Start, the free benchmark, RAM cleaner, DNS picker, clean driver install, health checks and automatic updates. No account needed.</p><a class="btn" href="/download">${icon('download')}Download free</a></div>
<p class="risknote rv">RGF21 changes Windows and game settings: use it at your own risk. A restore point and undo are built in. <a href="/terms#risk">Details</a></p>
</div></section>

${referSection(v, u)}

${latestCard(v)}

<section id="faq"><div class="wrap"><div class="head rv"><div class="kicker">FAQ</div><h2>Questions</h2></div>
<div class="faq rv">${faq(v).map(([q, a], i) => `<details${i === 0 ? ' open' : ''}><summary>${q}</summary><p>${a}</p></details>`).join('')}</div>
<p class="center-note rv">Still stuck? <a href="/support">Get support</a>.</p></div></section>

<div class="band" id="discord"><div class="wrap"><div class="inner rv">
<div><h2>Join the RGF21 Discord</h2><p>Get help, see what's new and manage Premium with <code>/status</code>, <code>/manage</code> and <code>/resetpc</code>.</p></div>
<div class="cta"><a class="btn lg discord" href="${inviteHref(v)}" rel="noopener">${icon('discord')}Join Discord</a><a class="btn lg" href="/install">${icon('download')}Download</a></div>
</div></div></div>`;
  return layout(v, u, { body, ld: true });
}

// ---------------- Windows tweaks (keyword page) ----------------
const FREE_DESC = {
  Gaming: 'The basics every game benefits from: hardware-accelerated GPU scheduling, Game Mode, background recording off, shader cache and CPU priority.',
  Privacy: 'Telemetry, tracking and data collection switched off, so less runs in the background while you play.',
  Ads: 'Ads, suggestions, Bing in Start, Widgets and Copilot removed for a cleaner, quieter Windows.',
};
const PREMIUM_DESC = {
  NVIDIA: 'A low-latency NVIDIA driver profile and a driver without telemetry or extra services.',
  AMD: 'Low-latency AMD driver settings for steadier frame times.',
  Fortnite: 'Game Profiles: best-performance settings for the supported games installed on your PC.',
  Responsiveness: 'A snappier Windows: less waiting in menus, windows and background tasks.',
  System: 'Deeper Windows settings for gaming, scheduling and memory.',
  Power: 'The RGF21 Ultimate Performance power plan and power settings that keep your CPU and GPU awake.',
  Network: 'Network settings for steadier ping and fewer lag spikes.',
  Input: 'Raw mouse input and faster keyboard response.',
  Discord: 'A lighter Discord while you play.',
  Services: 'Windows services most gamers never use, switched off.',
};
export function windowsTweaks(v, u) {
  const n = counts(v);
  const c = v.catalog;
  const row = (r, desc, free) => `<tr><th scope="row">${esc(r.name)}${free ? ' <span class="chip free mini">Free</span>' : ''}</th><td>${esc(desc[r.key] || '')}</td><td class="num">${r.n}</td></tr>`;
  const body = `${pageHead('Windows tweaks', 'Windows tweaks for gaming: more FPS, less input lag', `RGF21 bundles ${n.total} Windows and PC gaming tweaks into one app. Each tweak is a single switch that says what it changes, and every one can be turned back off.`)}
<section class="tight"><div class="wrap narrow">
<div class="cta center-cta"><a class="btn red lg" href="/install">${icon('windows')}Download free</a><a class="btn lg" href="/#pricing">Get all ${n.total} tweaks</a></div>
<div class="prose">
<h2>What are Windows tweaks?</h2>
<p>Windows ships with settings made for office PCs: power saving, background recording, telemetry, ads and services that run all the time. Windows tweaks change those settings for gaming. The right PC tweaks give you higher and steadier FPS, lower input latency and fewer stutters, because your CPU, GPU and network spend less time on things that are not your game.</p>
<p>Doing this by hand means registry edits, driver panels and long guides. RGF21 turns each one into a switch with a plain-English explanation, a safety level and an Undo.</p>
</div>
${c?.ok ? `<h2 class="th">Free tweaks (${n.free})</h2>
<div class="cmp"><table class="cat"><thead><tr><th>Category</th><th>What it does</th><th class="num">Tweaks</th></tr></thead><tbody>${c.free.map((r) => row(r, FREE_DESC, true)).join('')}</tbody></table></div>
${n.installs ? `<p class="note">The free version also installs ${n.installs} game essentials in one click: Visual C++ runtimes, DirectX, .NET, drivers, launchers and tools.</p>` : ''}
<h2 class="th">Premium tweaks (${n.premium})</h2>
<div class="cmp"><table class="cat"><thead><tr><th>Category</th><th>What it does</th><th class="num">Tweaks</th></tr></thead><tbody>${c.premium.map((r) => row(r, PREMIUM_DESC, false)).join('')}</tbody></table></div>` : ''}
<div class="prose">
<h2>FPS tweaks</h2>
<p>Game essentials and GPU tweaks target frame rate directly: hardware GPU scheduling, Game Mode, a bigger shader cache, CPU priority for games, and NVIDIA or AMD driver profiles tuned for low latency instead of power saving.</p>
<h2>Input latency and responsiveness</h2>
<p>Mouse and keyboard tweaks use raw mouse input and faster key response, and responsiveness tweaks make Windows react faster, so what you do reaches the game sooner.</p>
<h2>Network tweaks for steadier ping</h2>
<p>Network tweaks reduce throttling and background traffic so your ping stays steadier in online games. RGF21 also has a free connection test.</p>
<h2>Debloat and privacy</h2>
<p>Removing ads, Widgets, Copilot, preinstalled apps and telemetry frees memory and CPU time and makes Windows quieter. These privacy tweaks are free.</p>
<h2>Are Windows tweaks safe?</h2>
<p>RGF21 can create a Windows restore point before it applies changes, every switch can be turned back off, and each tweak shows its safety level. A few tweaks lower security (for example turning off Windows Update); the app marks those clearly and never turns them on for you. Results depend on your hardware, so use the free benchmark to measure before and after.</p>
</div>
<div class="band small"><div class="inner"><div><h2>Try the free Windows tweaks</h2><p>${n.free} tweaks and the benchmark are free. No account needed.</p></div>
<div class="cta"><a class="btn red lg" href="/install">${icon('download')}Download RGF21</a><a class="btn lg" href="/changelog">Changelog</a></div></div></div>
</div></section>`;
  return layout(v, u, { title: 'Windows Tweaks for Gaming - More FPS, Less Input Lag', path: '/windows-tweaks', active: '/windows-tweaks',
    desc: `${n.total} Windows and PC gaming tweaks in one app: FPS tweaks, GPU driver tuning, network and input latency tweaks, debloat and privacy. ${n.free} free. Every tweak can be undone.`,
    body, ld: true, ldExtra: [crumbs(v, 'Windows tweaks', '/windows-tweaks')] });
}

// ---------------- Download page ----------------
const fmtSize = (b) => (b ? `${(b / 1024 / 1024).toFixed(b < 1024 * 1024 ? 2 : 1)} MB` : '');
export function install(v, u, { exe = null } = {}) {
  const r = v.release;
  const body = `${pageHead('Download', 'Download RGF21 for Windows', 'Free Windows tweaks app for gamers. One small installer that keeps itself up to date.')}
<section class="tight"><div class="wrap narrow">
<div class="dlcard">
<div class="dlmain"><img src="/assets/icon-128.png?v=${V}" width="72" height="72" alt="">
<div><h2>RGF21.exe</h2><p class="muted">App v${esc(appVersion(v))}${r?.launcherVersion ? ` &middot; launcher v${esc(r.launcherVersion)}` : ''}${exe?.size ? ` &middot; ${fmtSize(exe.size)}` : ''}${r?.published ? ` &middot; updated ${day(r.published)}` : ''}</p></div></div>
<a class="btn red lg" href="/download">${icon('windows')}Download for Windows</a>
${exe?.sha256 ? `<p class="hash"><span>SHA-256</span><code>${esc(exe.sha256)}</code></p>` : ''}
</div>
<div class="grid two">
<div class="card mini"><div class="ic">${icon('pc')}</div><h3>System requirements</h3><ul class="ticks"><li>Windows 10 or Windows 11</li><li>An administrator account (it changes Windows settings)</li><li>Internet for the first install and updates</li></ul></div>
<div class="card mini"><div class="ic">${icon('refresh')}</div><h3>What RGF21.exe does</h3><ul class="ticks"><li>Installs RGF21 and adds a Start Menu shortcut</li><li>Checks for updates every time it starts</li><li>Verifies each update's digital signature</li><li>Opens your installed version when offline</li></ul></div>
</div>
<p class="guide-cta">Starting from a wiped PC? Follow the <a href="/fresh-install">fresh Windows install guide</a> first, then come back here.</p>
<h2 class="th">Install in 4 steps</h2>
<ol class="install">
<li><b>Download RGF21.exe</b><span>Use the button above. Only download RGF21 from rgf21.com.</span></li>
<li><b>Run it</b><span>Open the file from your Downloads folder.</span></li>
<li><b>If Windows shows "Windows protected your PC"</b><span>Click <b>More info</b>, then <b>Run anyway</b>. This appears because RGF21.exe is new and not code-signed yet, so Microsoft SmartScreen doesn't know it.</span>
<div class="ss" aria-hidden="true"><div class="ss-win"><div class="ss-t">Windows protected your PC</div><div class="ss-p">Microsoft Defender SmartScreen prevented an unrecognized app from starting.</div><div class="ss-l">More info</div><div class="ss-b"><span class="ss-btn hl">Run anyway</span><span class="ss-btn">Don't run</span></div></div></div></li>
<li><b>Allow admin rights</b><span>Windows asks because RGF21 changes system settings. Then pick your tweaks, keep <b>Restore point first</b> on and press Apply.</span></li>
</ol>
<p class="risknote">RGF21 changes Windows and game settings, so use it at your own risk: keep <b>Restore point first</b> on and back up important files. RGF21 doesn't touch anti-cheat or game files. <a href="/terms#risk">Use at your own risk</a></p>
<div class="prose"><h2>Other downloads</h2><p>Prefer the bare script with no installer and no auto-update? <a href="/download/cmd">Download rgf21.cmd</a>. Release notes for every version are in the <a href="/changelog">changelog</a>.</p></div>
</div></section>`;
  return layout(v, u, { title: 'Download RGF21 for Windows 10 and 11', path: '/install', active: '/install',
    desc: `Download RGF21 v${appVersion(v)}, the free Windows tweaks app for gaming. Windows 10 and 11, updates itself, restore point before changes.`,
    body, ldExtra: [crumbs(v, 'Download', '/install')] });
}

// ---------------- RGF21 OS (AME Wizard playbook) ----------------
export const RGF21_OS_VERSION = '1.1.0';
export function rgf21Os(v, u, { file = null } = {}) {
  const ready = !!file;
  const dl = ready
    ? `<a class="btn lg red" href="/download/rgf21-os">${icon('download')}Download RGF21 OS ${RGF21_OS_VERSION}</a><p class="note">RGF21-OS.zip${file.size ? ` · ${fmtSize(file.size)}` : ''}${file.sha256 ? ` · SHA-256 <code>${esc(file.sha256)}</code>` : ''}</p>`
    : '<p class="note"><b>Coming soon.</b> RGF21 OS is in final testing. Watch our Discord for the release.</p>';
  const body = `${pageHead('RGF21 OS', 'RGF21 OS — gaming-tuned Windows', 'A free AME Wizard playbook that turns a fresh Windows 11 install into a lean, low-latency gaming system, then installs the RGF21 app.')}
<section class="tight"><div class="wrap narrow">
<div class="gwarn"><b>Read before you install.</b> By default RGF21 OS <b>removes Windows Defender</b>, <b>turns Windows Update off</b> and <b>turns off CPU and security mitigations</b> (Spectre/Meltdown fixes, Control Flow Guard, Memory integrity, LSA protection). That gives a few % more FPS and less background work, but leaves the PC with no antivirus, no security fixes and weaker protection against exploits. Each one has its own page in the installer — pick <b>Keep</b> there if you want the protection. Some anti-cheats (Vanguard, FACEIT) may need the protections back on.</div>
<p class="gnote-line"><b>Free.</b> Made for a <b>fresh</b> Windows 11 install (22H2, 23H2, 24H2 or 25H2), not a PC you already use. <b>Back up your files first</b>, or test it in a VM snapshot.</p>
<div class="card">
<h2>What you get</h2>
<ul>
<li>No Edge, OneDrive, Copilot, Recall, widgets, ads or telemetry; most preinstalled apps removed.</li>
<li>RGF21 power plan, MSI interrupts, game priority (MMCSS), no network throttling, shader cache kept.</li>
<li>Dual-CCD Ryzen X3D aware: Game Mode, Game Bar detection and Balanced plan stay on where AMD's V-Cache driver needs them.</li>
<li>Your choices: Defender, Windows Update, mitigations, Microsoft Store, Xbox apps, UAC, browser.</li>
<li>The RGF21 app installed at the end (optional), from rgf21.com.</li>
<li>Scripts to turn Windows Update, the Store, UAC and the security mitigations back on later.</li>
</ul>
${dl}
</div>
<ol class="install gsteps">
<li><b>Install Windows 11 fresh</b><span>Follow our <a href="/fresh-install">fresh install guide</a>, then connect to the internet and plug laptops in.</span></li>
<li><b>Get AME Wizard</b><span>Download it from the official site only.</span>${stepLinks(extBtn('https://ameliorated.io', 'ameliorated.io'))}</li>
<li><b>Run the playbook</b><span>Unzip RGF21-OS.zip, open <b>RGF21.apbx</b> in AME Wizard, read every choice page, and let it run (about 15 minutes, the PC restarts at the end).</span></li>
<li><b>Read the guide on the desktop</b><span><b>What RGF21 OS does.txt</b> lists every change and how to undo the main ones.</span></li>
</ol>
<p class="note">RGF21 OS is used at your own risk. Undo for most changes means reinstalling Windows. <a href="/terms#risk">Terms</a></p>
${stepLinks(extBtn(L.ticketHelp, 'Get help'))}
</div></section>`;
  return layout(v, u, { title: 'RGF21 OS - Free Gaming-Tuned Windows Playbook', path: '/rgf21-os', active: '/rgf21-os',
    desc: 'RGF21 OS is a free AME Wizard playbook for a fresh Windows 11 install: debloated, low-latency gaming settings, and the RGF21 app. Defender, Windows Update and mitigations are your choice.',
    body, ldExtra: [crumbs(v, 'RGF21 OS', '/rgf21-os')] });
}

// ---------------- Fresh Windows install guide ----------------
const extBtn = (href, label) => `<a class="btn sm" href="${esc(href)}" rel="noopener" target="_blank">${esc(label)}</a>`;
const stepLinks = (...btns) => `<div class="glinks">${btns.join('')}</div>`;

export function freshInstall(v, u) {
  const body = `${pageHead('Setup guide', 'Fresh Windows install', 'Official Microsoft Windows first — then RGF21 OS (optional) and the RGF21 app.')}
<section class="tight"><div class="wrap narrow">
<div class="gwarn"><b>This erases the Windows drive.</b> Photos, documents, games and apps on that disk will be gone. Copy anything you care about to another drive or the cloud before you start.</div>
<p class="gnote-line">Always start from official Microsoft Windows. Random pre-modified Windows ISOs from the internet are not recommended: you can’t see what was changed, and some remove security or break updates. If you want a lighter Windows, install official Windows first and then apply <a href="/rgf21-os">RGF21 OS</a> on top (optional, step 6) — it shows every choice and lists every change.</p>

<ol class="install gsteps">
<li><b>Download the official Media Creation Tool</b>
<span>This is Microsoft’s program that puts Windows on a USB stick. Use <b>Windows 11</b> unless you have a reason to stay on Windows 10. You need a USB stick of <b>8 GB or more</b> — the tool will erase everything on that stick.</span>
${stepLinks(extBtn(L.win11, 'Windows 11 Media Creation Tool'), extBtn(L.win10, 'Windows 10 Media Creation Tool'))}</li>

<li><b>Make the USB</b>
<span>Plug the USB stick in, run the tool, accept the terms, and choose <b>Create installation media</b> and <b>USB flash drive</b>.</span></li>

<li><b>Boot from the USB</b>
<span>Shut the PC down, leave the stick plugged in, and turn the PC on. Right away, press the boot-menu key — often <b>F12</b>, <b>F10</b>, <b>Esc</b> or <b>Delete</b> (it depends on the PC). Choose the USB stick.</span></li>

<li><b>Clean install Windows</b>
<span>Follow Microsoft’s official steps. Choose a clean install, and delete the old Windows partitions <b>only on the disk Windows was on</b> (usually Disk 0). That disk will be erased. Do not touch other disks. If you are unsure, open a ticket — do not guess.</span></li>

<li><b>Run Windows Update</b>
<span>When setup has finished, connect to the internet, open <b>Windows Update</b> and install everything it offers, then restart if it asks.</span></li>

<li><b>Optional: apply RGF21 OS</b>
<span>Want a stripped-down, gaming-tuned Windows 11? Download <a href="/rgf21-os">RGF21 OS</a> (free) and run it with <b>AME Wizard</b> on this fresh install. <b>Back up first</b> (or snapshot a VM): most changes can only be undone by reinstalling Windows. By default it removes Windows Defender, turns Windows Update off and turns off security mitigations — each has a choice page where you can keep it. RGF21 OS can install the RGF21 app for you at the end.</span>
${stepLinks(`<a class="btn sm" href="/rgf21-os">RGF21 OS</a>`, extBtn('https://ameliorated.io', 'AME Wizard (official)'))}</li>
</ol>

<p class="gnext">Then <a href="/install">download RGF21</a>.</p>
${stepLinks(extBtn(L.ticketHelp, 'Get help'))}
</div></section>`;
  const ld = {
    '@context': 'https://schema.org', '@type': 'HowTo',
    name: 'Fresh Windows install before RGF21',
    description: 'Clean install official Windows 10 or 11 with Microsoft’s Media Creation Tool, then download RGF21.',
    step: [
      { '@type': 'HowToStep', name: 'Download the Media Creation Tool', text: 'Download Microsoft’s official Windows 11 or Windows 10 Media Creation Tool. You need a USB stick of 8 GB or more.', url: L.win11 },
      { '@type': 'HowToStep', name: 'Make the USB', text: 'Run the tool and create installation media on a USB flash drive.' },
      { '@type': 'HowToStep', name: 'Boot from the USB', text: 'Restart the PC and choose the USB stick from the boot menu.' },
      { '@type': 'HowToStep', name: 'Clean install Windows', text: 'Delete partitions only on the Windows drive, then install Windows.' },
      { '@type': 'HowToStep', name: 'Run Windows Update', text: 'After setup, install all Windows Updates.' },
      { '@type': 'HowToStep', name: 'Optional: apply RGF21 OS', text: 'Back up first, then run the free RGF21 OS playbook with AME Wizard on the fresh install.', url: `${v.siteUrl}/rgf21-os` },
      { '@type': 'HowToStep', name: 'Download RGF21', text: 'Download RGF21 from rgf21.com.', url: `${v.siteUrl}/install` },
    ],
  };
  return layout(v, u, {
    title: 'Fresh Windows Install Guide', path: '/fresh-install',
    desc: 'How to clean install official Windows 10 or 11 with Microsoft’s Media Creation Tool, then download RGF21.',
    body, ldExtra: [crumbs(v, 'Fresh Windows install', '/fresh-install'), ld],
  });
}

// ---------------- Changelog ----------------
export function changelogPage(v, u) {
  const list = v.changelog || [];
  const body = `${pageHead('Changelog', 'RGF21 changelog', 'Every RGF21 update, newest first. The app installs updates by itself when it starts.')}
<section class="tight"><div class="wrap narrow"><div class="timeline">
${list.length ? list.map((r, k) => `<article class="rel" id="v${esc(r.version)}"><div class="rhead"><a class="ver" href="#v${esc(r.version)}">v${esc(r.version)}</a>${k === 0 ? '<span class="chip free mini">Latest</span>' : ''}${r.date ? day(r.date) : ''}</div>
<ul class="clist">${r.lines.map((l) => `<li>${esc(l)}</li>`).join('')}${r.premium.map((l) => `<li><span class="ptag">Premium</span>${esc(l)}</li>`).join('')}</ul></article>`).join('')
    : '<p class="muted">No releases yet.</p>'}
</div><p class="note">Premium changes are listed by category. Follow updates in the <b>#updates</b> channel of our <a href="${inviteHref(v)}" rel="noopener">Discord</a>.</p></div></section>`;
  return layout(v, u, { title: 'Changelog - What\'s New in RGF21', path: '/changelog', active: '/changelog',
    desc: `What's new in RGF21: release notes for every version of the Windows tweaks app. Latest: v${appVersion(v)}.`,
    body, ldExtra: [crumbs(v, 'Changelog', '/changelog')] });
}

// ---------------- Status ----------------
export function status(v, u, { checks = [] } = {}) {
  const ok = checks.every((c) => c.ok);
  const r = v.release;
  const body = `${pageHead('Status', ok ? 'All systems working' : 'Some systems need attention', 'Live status of the RGF21 website, updates and downloads.')}
<section class="tight"><div class="wrap narrow">
<div class="statlist">${checks.map((c) => `<div class="srow"><span class="sdot ${c.ok ? 'up' : 'down'}" aria-hidden="true"></span><div><b>${esc(c.name)}</b><span class="muted">${esc(c.detail || '')}</span></div><span class="sstate ${c.ok ? 'up' : 'down'}">${c.ok ? 'Operational' : 'Unavailable'}</span></div>`).join('')}</div>
${r ? `<div class="card verbox"><h2>Latest release</h2><div class="status">
<div class="row"><span>App version</span><b>v${esc(r.version)}</b></div>
${r.launcherVersion ? `<div class="row"><span>Launcher (RGF21.exe)</span><span>v${esc(r.launcherVersion)}</span></div>` : ''}
${r.published ? `<div class="row"><span>Published</span><span>${when(r.published)}</span></div>` : ''}
<div class="row"><span>Update check</span><span><a href="/api/version">/api/version</a></span></div></div>
<a class="btn" href="/changelog">${icon('list')}Release notes</a></div>` : ''}
<p class="note">Checked when this page loaded (${when(v.now || Date.now())}). Problems? Open a ticket in our <a href="${inviteHref(v)}" rel="noopener">Discord</a>.</p>
</div></section>`;
  return layout(v, u, { title: 'Status', path: '/status', desc: 'Live status of the RGF21 website, app updates and downloads, and the latest released version.', body });
}

// ---------------- Support ----------------
const HELP = (v) => [
  ['Premium does not unlock in the app', 'Open the <b>Premium</b> page in RGF21 and press <b>Re-check</b>. Make sure you connected the same Discord account you bought with. Your <a href="/account">account page</a> shows whether Premium is active.'],
  ['New PC or reinstalled Windows', `Follow the <a href="/fresh-install">fresh Windows install guide</a> if you are wiping the PC. Premium is linked to one PC: type <code>/resetpc</code> in our Discord to ask staff to move it. You get a DM when it's approved.`],
  ['"Windows protected your PC" when I open RGF21.exe', 'Click <b>More info</b>, then <b>Run anyway</b>. See the <a href="/install">download page</a> for the full guide.'],
  ['Something feels wrong after a tweak', 'Turn the switch back off in RGF21 and apply, or use the Windows restore point RGF21 created before the change (right-click <b>Restore point first</b> in the app to open System Restore).'],
  ['Billing, refunds and cancelling', `Use <b>Manage billing</b> on <a href="/account">your account</a> or <code>/manage</code> in Discord. Read the <a href="/refund">Refund Policy</a>.`],
];
export function support(v, u) {
  const body = `${pageHead('Support', 'How can we help?', 'Most answers are below. For anything else, open a ticket in our Discord and the team will help you.')}
<section class="tight"><div class="wrap narrow">
<div class="grid two">
<a class="card mini link" href="${inviteHref(v)}" rel="noopener"><div class="ic">${icon('discord')}</div><h3>Open a ticket</h3><p>Join our Discord and press the ticket button in <b>#open-a-ticket</b>. Private, just you and the staff.</p><span class="more">Join Discord ${icon('arrow')}</span></a>
<a class="card mini link" href="/account"><div class="ic">${icon('receipt')}</div><h3>Your account</h3><p>Premium status, days left, payment history, billing and your referral link.</p><span class="more">Open account ${icon('arrow')}</span></a>
<a class="card mini link" href="/fresh-install"><div class="ic">${icon('windows')}</div><h3>Fresh Windows install</h3><p>How to clean install official Windows before using RGF21.</p><span class="more">Open the guide ${icon('arrow')}</span></a>
</div>
<h2 class="th">Quick fixes</h2>
<div class="faq">${HELP(v).map(([q, a], i) => `<details${i === 0 ? ' open' : ''}><summary>${q}</summary><p>${a}</p></details>`).join('')}</div>
<div class="prose"><h2>Discord commands</h2><ul class="cmds"><li><code>/status</code> your Premium status</li><li><code>/premium</code> buy Premium</li><li><code>/manage</code> manage billing</li><li><code>/resetpc</code> move Premium to a new PC</li>${v.referral ? '<li><code>/referral</code> your referral link</li>' : ''}</ul>
${v.legalEmail ? `<p>Prefer email? Write to <a href="mailto:${esc(v.legalEmail)}">${esc(v.legalEmail)}</a>.</p>` : ''}
<p>See also the <a href="/fresh-install">fresh Windows install guide</a>, the <a href="/#faq">FAQ</a>, the <a href="/status">status page</a> and the <a href="/changelog">changelog</a>.</p></div>
</div></section>`;
  return layout(v, u, { title: 'Support', path: '/support', active: '/support', desc: 'Get help with RGF21: Premium activation, moving to a new PC, SmartScreen, undoing tweaks, billing. Open a ticket in our Discord.', body, ldExtra: [crumbs(v, 'Support', '/support')] });
}

// ---------------- Account dashboard ----------------
/** Account page referral card: link + copy button + lifetime stats. */
function referralCard(v, r) {
  if (!r) return '';
  const reward = r.rewardAt
    ? `<b class="ok">Earned</b> <span class="muted">(${when(r.rewardAt)})</span>`
    : '<span>Not earned yet</span>';
  return `<div class="card refcard" id="referral"><h2>${icon('gift')}Refer a friend</h2>
<p>They get <b>${v.refPct}% off</b> their first payment, you get <b>${v.refDays} days free</b> (one-time reward).</p>
<div class="reflink"><input id="reflink" type="text" readonly value="${esc(r.link)}" aria-label="Your referral link"><button class="btn red" type="button" data-copy="reflink">${icon('copy')}<span>Copy</span></button></div>
<div class="status">
<div class="row"><span>Friends who signed in with your link</span><span>${r.pending + r.paid}</span></div>
<div class="row"><span>Friends who bought Premium</span><span>${r.paid}</span></div>
<div class="row"><span>Your ${v.refDays}-day reward</span><span>${reward}</span></div></div>
<p class="note">${r.rewardAt
    ? `You already got your one-time reward - thank you! Friends still get ${v.refPct}% off with your link.`
    : `The reward is given once, for the first friend who buys. Your own purchases don't count.`}</p></div>`;
}

const KIND = (k) => (k.startsWith('invoice:') || k === 'checkout:payment' ? 'Premium payment'
  : { refund: 'Refund', referral_reward: 'Referral reward', referral_clawback: 'Referral reward removed', admin: 'Changed by staff' }[k] || 'Change');
const money = (amount, cur) => (amount == null || !cur ? '' : `${amount < 0 ? '-' : ''}${cur.toLowerCase() === 'usd' ? '$' : cur.toLowerCase() === 'eur' ? '\u20ac' : `${cur.toUpperCase()} `}${(Math.abs(amount) / 100).toFixed(2)}`);
function historyCard(rows) {
  const body = rows?.length ? `<div class="tscroll"><table class="hist"><thead><tr><th>Date</th><th>What</th><th class="num">Amount</th><th class="num">Days</th></tr></thead><tbody>${rows.map((p) => {
    const d = p.new_expires != null && p.old_expires != null ? Math.round((p.new_expires - Math.max(p.old_expires, p.created_at)) / 86400000) : null;
    return `<tr><td>${day(p.created_at)}</td><td>${esc(KIND(p.kind))}</td><td class="num">${esc(money(p.amount, p.currency)) || '&mdash;'}</td><td class="num">${d == null || d === 0 ? '&mdash;' : `${d > 0 ? '+' : ''}${d}`}</td></tr>`;
  }).join('')}</tbody></table></div><p class="note">Invoices and receipts: <b>Manage billing</b> (Stripe).</p>` : '<p class="muted">No payments yet.</p>';
  return `<div class="card dcard" id="history"><h2>${icon('receipt')}Payment history</h2>${body}</div>`;
}
function pcCard(v, st, pc) {
  const pending = pc?.pending;
  return `<div class="card dcard" id="pc"><h2>${icon('pc')}PC license</h2><div class="status">
<div class="row"><span>Linked PC</span><span>${st.pcLinked ? `Yes${pc?.boundAt ? ` (since ${day(pc.boundAt)})` : ''}` : 'None yet'}</span></div>
<div class="row"><span>Last PC reset</span><span>${pc?.resetAt ? day(pc.resetAt) : 'Never'}</span></div>
<div class="row"><span>Reset request</span><span class="${pending ? '' : 'ok'}">${pending ? `Waiting for staff (sent ${day(pending)})` : 'None'}</span></div></div>
<p class="note">${st.pcLinked ? 'Premium works on one PC. New PC? Type <code>/resetpc</code> in our Discord - staff approve it and you get a DM. One request at a time, no monthly limit.' : 'Open RGF21 and connect Discord - the first PC you use gets linked.'}</p></div>`;
}

export function account(v, u, st, { flash, ref = null, referral = null, history = [], pc = null, selected = '' }) {
  const body = `<div class="dash"><div class="wrap">
<div class="dhead"><img class="avatar big" src="${esc(avatarUrl(u))}" width="64" height="64" alt=""><div><div class="kicker">Your account</div><h1>${esc(u.name)}</h1>
<p class="muted">${st.active ? `Premium${st.plan && st.subscribed ? ` (${esc(st.plan.name)})` : ''} &middot; ${countdown(st)}` : st.everHad ? 'Premium expired' : 'Free plan'}</p></div>
<div class="dact"><a class="btn" href="/install">${icon('download')}Download app</a><form class="inline" method="post" action="/auth/logout">${csrf(u)}<button class="btn ghost" type="submit">Sign out</button></form></div></div>
${flash ? `<div class="flash">${esc(flash)}</div>` : ''}
<div class="dgrid"><div class="dcol">
<div class="card dcard" id="premium"><h2>${icon('sparkle')}Premium</h2>
${st.subscribed ? statusBox(st, v) + (st.hasCustomer ? `<form method="post" action="/billing">${csrf(u)}<button class="btn lg block" type="submit">Manage billing</button></form>` : '') : buyForm(v, u, st, ref, selected)}
</div>
${pcCard(v, st, pc)}
</div><div class="dcol">
${historyCard(history)}
${referralCard(v, referral)}
</div></div></div></div>`;
  return layout(v, u, { title: 'Your account', body, path: '/account', noindex: true });
}

export function success(v, u, { active, status: s, paid, refresh }) {
  const steps = `<ol class="steps"><li><a href="/install">Download RGF21</a> (or open it if you have it).</li><li>Go to the <b>Premium</b> page and press <b>Connect Discord</b> - or <b>Re-check</b> if you're already connected.</li><li>Every page unlocks on this PC.</li></ol>`;
  const body = `<div class="center"><div class="card"><img class="logo" src="/assets/icon-128.png?v=${V}" width="72" height="72" alt="">
${active
    ? `<h1>Premium is active</h1><p>${esc(s.leftText)}. Open the app and connect Discord.</p>${steps}`
    : paid
      ? `<h1>Payment received</h1><p>Activating your Premium - this page refreshes by itself. It usually takes a few seconds.</p>${steps}`
      : `<h1>Thanks!</h1><p>If you just paid, Premium is added to your Discord account within a few seconds. Then open the app and connect Discord.</p>${steps}`}
<div class="cta"><a class="btn red" href="/download">${icon('download')}Download app</a><a class="btn" href="/account">Your account</a></div></div></div>`;
  return layout(v, u, { title: active ? 'Premium is active' : 'Thank you', body, refresh, path: '/success', noindex: true });
}

export function message(v, u, title, html) {
  return layout(v, u, { title, noindex: true, body: `<div class="center"><div class="card"><img class="logo" src="/assets/icon-128.png?v=${V}" width="72" height="72" alt=""><h1>${esc(title)}</h1><p>${html}</p><div class="cta"><a class="btn" href="/">Home</a></div></div></div>` });
}

export function notFound(v, u) {
  return layout(v, u, { title: 'Page not found', noindex: true, body: `<div class="center"><div class="card"><div class="big404" aria-hidden="true">404</div><h1>Page not found</h1><p>That page does not exist or has moved.</p>
<div class="links404"><a href="/">Home</a><a href="/windows-tweaks">Windows tweaks</a><a href="/install">Download</a><a href="/fresh-install">Fresh install guide</a><a href="/changelog">Changelog</a><a href="/support">Support</a></div>
<div class="cta"><a class="btn red" href="/">${icon('arrow')}Go home</a></div></div></div>` });
}

// ---------------- Legal pages (Terms, Privacy, Refunds). Templates: have them reviewed before relying on them. ----------------
const UPDATED = 'Last updated: 21 November 2026';
const OPERATOR = 'Rafael Gonçalves Fernandes';
const doc = (v, u, title, path, desc, html) => layout(v, u, { title, path, desc, body: `<article class="doc"><h1>${title}</h1><p class="meta">${UPDATED}</p>${html}</article>` });
const contactLine = (v) => `${v.legalEmail ? `by email at <a href="mailto:${esc(v.legalEmail)}">${esc(v.legalEmail)}</a> or ` : ''}by opening a ticket in our <a href="${inviteHref(v)}">Discord server</a> (channel <b>#open-a-ticket</b>)`;
const operatorLine = (v) => `${OPERATOR}${v.legalAddress ? `, ${esc(v.legalAddress)}` : ''}, Luxembourg`;

/** The consent shown next to the Buy button and on Stripe Checkout (EU withdrawal right for digital content). */
export const WAIVER_TEXT = 'I want Premium to start right away. I understand that once Premium is unlocked I lose my 14-day right of withdrawal.';

export function terms(v, u) {
  return doc(v, u, 'Terms of Service', '/terms', 'The terms for the RGF21 app, rgf21.com and RGF21 Premium.', `
<p>These terms apply to the RGF21 app, the website rgf21.com, our Discord server and the paid tier RGF21 Premium (together, "RGF21"). RGF21 is run by ${operatorLine(v)} ("we", "us"). By downloading the app, signing in or buying Premium you agree to these terms. Please also read our <a href="/privacy">Privacy Policy</a> and <a href="/refund">Refund Policy</a>.</p>
<h2>1. What RGF21 does</h2><p>RGF21 is a Windows app that changes Windows, driver, network and game settings to make games run better. You decide which changes are applied. Most changes can be turned back off in the app, and the app can create a Windows restore point before it applies changes.</p>
<h2 id="risk">2. Use at your own risk</h2><p>RGF21 changes Windows, driver, network and game settings. Changing system settings always carries some risk, and you use RGF21 <b>at your own risk</b>.</p><ul>
<li><b>Restore point and undo.</b> The app can create a Windows restore point before it applies changes (keep this option on), most changes can be switched off again, and <b>Undo Premium changes</b> works even after Premium ends. Back up important files before you apply changes.</li>
<li><b>No warranty.</b> RGF21 is provided "as is" and "as available", without warranties of any kind, to the extent the law allows. Results depend on your hardware, drivers and Windows version, and we do not promise a specific performance gain.</li>
<li><b>Security trade-offs.</b> Some changes (for example turning off Windows Update, Defender features or memory integrity) lower your PC's security. The app marks these clearly, and you apply them at your own choice.</li>
<li><b>Damage, data loss, bans and instability.</b> To the extent the law allows, we are not liable for damage to your PC, lost data, system or game instability, or account bans or restrictions in games or other services that follow from changes you applied (see also section 10).</li>
<li><b>No anti-cheat bypass.</b> RGF21 only changes settings. It does not bypass, disable or interfere with anti-cheat software, and it does not modify, inject into or patch game files. Follow the rules of each game you play.</li>
<li><b>Not affiliated.</b> RGF21 is an independent product and is not affiliated with, endorsed by or sponsored by Microsoft, NVIDIA, AMD, Epic Games, Valve or any game publisher. Their names are only used to describe compatibility.</li></ul>
<h2>3. Your account</h2><p>You sign in with Discord. Premium is tied to your Discord account, and you are responsible for keeping it secure. Discord's own terms also apply. You must be old enough to use Discord in your country and, if you are under 18, have a parent's or guardian's permission to buy Premium.</p>
<h2>4. RGF21 Premium</h2><p>Premium is sold as a subscription with ${plansV(v).length > 1 ? 'these plans' : 'one plan'}: ${plansV(v).map((p) => `<b>${esc(p.name)}</b> - ${esc(p.price)}, renews ${esc(p.every)}, each payment gives a prepaid <b>${p.days}-day Premium pass</b>`).join('; ')} (prices include any VAT that applies). Every plan unlocks the same features. The pass is added to your Discord account on top of any time you still have, and the subscription renews automatically at the end of each billing period until you cancel. Payments are processed by Stripe. If we change the price, we tell you before it applies to your next renewal, and you can cancel before then.</p>
<h2>5. One PC at a time (HWID lock)</h2><p>Premium is for your personal use on one PC at a time. When you first unlock Premium, the app links it to a one-way hashed ID of your PC (see the Privacy Policy). To move Premium to another PC, type <code>/resetpc</code> in our Discord to send a reset request; staff review each request and, once approved, the next PC you sign in on gets linked. You can have one request open at a time. Staff can also help in a ticket if your PC breaks or you reinstall Windows.</p>
<h2>6. Acceptable use</h2><ul>
<li>Do not share, resell, rent or give away Premium, your account or Premium content.</li>
<li>Do not try to bypass the licence check, the PC lock or the payment, and do not decompile, copy or redistribute the Premium tweak pack.</li>
<li>Do not abuse the referral program, the website or our Discord (for example spam, fake accounts, or attacks on our servers).</li>
<li>Follow the rules of our Discord server and the terms of the games you play. Some games forbid certain modifications; RGF21 only changes settings, but you are responsible for how you use it.</li></ul>
<p>If you break these rules we may remove Premium or your access to the Discord server, without refund where the law allows.</p>
<h2>7. Cancelling</h2><p>You can cancel anytime with <b>Manage billing</b> on rgf21.com or <code>/manage</code> in Discord. No new payments are taken after you cancel, and Premium stays active until your current pass runs out. Refunds and the EU right of withdrawal are explained in the <a href="/refund">Refund Policy</a>.</p>
${v.referral ? `<h2>8. Referral program</h2><p>Every account has a personal referral link. A new customer (someone who has never bought Premium) who uses it gets ${v.refPct}% off their first payment, once. The person who shared the link gets ${v.refDays} free days of Premium when the first referred payment succeeds. Self-referrals and referrals between your own accounts are not allowed. If the referred payment is refunded, charged back or found to be abusive, the reward is removed (clawed back). Rewards have no cash value, cannot be transferred, and we may change or end the program at any time for future referrals.</p>` : ''}
<h2>9. Changes to RGF21</h2><p>We regularly update the app and the tweak list. Tweaks may be added, changed or removed, for example when Windows or a game changes. We try to keep RGF21 available, but cannot guarantee it is always online or free of errors.</p>
<h2>10. Limitation of liability</h2><p>To the extent the law allows, we are not liable for indirect or consequential damage, lost data, lost profits, or problems caused by settings you applied, by third-party software, drivers or games, or by Windows updates. Our total liability for any claim about Premium is limited to the amount you paid us in the 12 months before the claim. Nothing in these terms limits liability for intent or gross negligence, for death or personal injury, or any rights you have as a consumer that cannot be excluded by law.</p>
<h2>11. Changes to these terms</h2><p>We may update these terms. If a change matters for paying customers, we announce it in our Discord at least 14 days before it applies. The date at the top shows the latest version.</p>
<h2>12. Governing law and disputes</h2><p>These terms are governed by the laws of the Grand Duchy of Luxembourg. If you are a consumer living in the EU, you also keep the protection of the mandatory consumer laws of your country, and you can bring a claim in the courts of Luxembourg or of your country. EU consumers can also use the European Commission's <a href="https://consumer-redress.ec.europa.eu/" rel="noopener">consumer redress / dispute resolution information</a>.</p>
<h2>13. Contact</h2><p>Questions about these terms: contact us ${contactLine(v)}.</p>`);
}

export function privacy(v, u) {
  return doc(v, u, 'Privacy Policy', '/privacy', 'What data RGF21 collects, why, who processes it, how long it is kept and your GDPR rights.', `
<p>This policy explains how RGF21 handles personal data, in line with the EU General Data Protection Regulation (GDPR).</p>
<h2>1. Who is responsible</h2><p>The controller is ${operatorLine(v)}. Contact: ${contactLine(v)}.</p>
<h2>2. What we collect and why</h2><ul>
<li><b>Discord account:</b> your Discord user ID, username and avatar, when you sign in on rgf21.com, in the app, or use our Discord bot. Used to give you Premium and the Premium role, and to run support tickets. We never see your Discord password and do not store your Discord login token. <i>Legal basis: performance of the contract (Art. 6(1)(b) GDPR).</i></li>
<li><b>Premium and billing record:</b> your subscription status, when your Premium pass ends, your Stripe customer ID and payment events (amount, date, status). If Stripe gives it to us, the email address you entered at checkout, used only for billing questions. Stripe handles your card details; we never see your full card number. <i>Basis: contract, and legal obligations for accounting records (Art. 6(1)(c)).</i></li>
<li><b>PC link (HWID hash):</b> a one-way hashed ID of the PC Premium is linked to, and when it was linked or reset. The hash cannot be turned back into your hardware details. Used to enforce one PC per subscription. <i>Basis: contract and our legitimate interest in preventing licence sharing (Art. 6(1)(f)).</i></li>
<li><b>Referrals:</b> who referred whom, the discount used and the reward given. <i>Basis: contract.</i></li>
<li><b>Support tickets:</b> what you write in a ticket, and a transcript saved for staff when it is closed. <i>Basis: contract and legitimate interest.</i></li>
<li><b>Server and security logs:</b> IP address, time, the page or API called and the browser or app version, for security, abuse prevention and rate limiting. The app also contacts our server to check for updates. <i>Basis: legitimate interest.</i></li>
<li><b>Automatic bug reports (app):</b> when something in the app fails (a crash, a tweak or install that fails, a download that fails its security check), the app sends a short report: app version, Windows build, which part failed, the error message and the last 40 lines of the app's activity log. Your Windows user name, PC name and user folders are removed on your PC before sending, and our server removes e-mail addresses, IP addresses, tokens, keys and IDs again before storing it. Your Discord user ID is added only if you are signed in to the app. At most 5 reports per app session. Reports are grouped by error and shown to our staff to fix bugs; we do not store your IP address with them. You can turn this off at any time in the app under Settings, "Send automatic bug reports" (on by default). <i>Basis: legitimate interest in finding and fixing errors (Art. 6(1)(f)).</i></li></ul>
<p>The RGF21 app itself does not upload your files, game data or browsing history. Tweak settings are stored locally on your PC.</p>
<h2>3. Cookies</h2><p>We only use cookies that are needed for the site to work: a sign-in cookie (7 days), a short cookie for the Discord login step (10 minutes) and, if you open a referral link, a referral cookie (30 days). No advertising, analytics or tracking cookies, so no cookie banner is needed.</p>
<h2>4. Who processes your data</h2><ul>
<li><b>Stripe</b> (payments and billing portal) - Stripe Payments Europe Ltd., Ireland, and Stripe, Inc., USA.</li>
<li><b>Discord</b> (sign-in, roles, our server and tickets) - Discord Netherlands B.V. / Discord Inc., USA.</li>
<li><b>Contabo GmbH</b> (server hosting) - Germany.</li>
<li><b>Cloudflare</b> (DNS for rgf21.com) - Cloudflare, Inc., USA.</li></ul>
<p>Some of these providers may process data in the USA. Such transfers rely on the EU-US Data Privacy Framework and/or the European Commission's Standard Contractual Clauses. We do not sell your data or share it for advertising.</p>
<h2>5. How long we keep it</h2><ul>
<li>Account, Premium, PC link and referral data: while you use RGF21, and deleted 24 months after your last Premium pass ended or your last sign-in, whichever is later. You can ask for earlier deletion.</li>
<li>Payment and invoice records: 10 years, as required by Luxembourg accounting law.</li>
<li>Support ticket transcripts: 12 months after the ticket is closed.</li>
<li>Server logs: up to 14 days, unless needed longer to investigate abuse.</li>
<li>Bug reports: 12 months after the same error was last reported, then deleted automatically.</li></ul>
<h2>6. Your rights</h2><p>You have the right to access, correct, delete, restrict or object to the processing of your data, and to data portability. To use them, contact us ${contactLine(v)}; we answer within one month. Deleting your data ends Premium on your account. You can also complain to a data protection authority, in Luxembourg the <a href="https://cnpd.public.lu/" rel="noopener">Luxembourg data protection authority (CNPD)</a>, or the authority where you live.</p>
<h2>7. Children</h2><p>RGF21 is not meant for children under the minimum age to use Discord in their country.</p>
<h2>8. Changes</h2><p>We update this policy when what we do changes. The date at the top shows the latest version.</p>`);
}

export function refund(v, u) {
  return doc(v, u, 'Refund Policy', '/refund', 'Cancelling, refunds and the EU 14-day right of withdrawal for RGF21 Premium.', `
<h2>1. Cancel anytime</h2><p>Cancel your subscription anytime with <b>Manage billing</b> on rgf21.com or <code>/manage</code> in Discord. No new payments are taken after you cancel, and Premium stays active until your current pass runs out (${esc(daysList(v))}). There are no partial refunds for the unused part of a 3-month or yearly period, except as described below.</p>
<h2>2. EU 14-day right of withdrawal</h2><p>If you are a consumer in the EU, you normally have 14 days to withdraw from an online purchase. Premium is digital content that is unlocked immediately. Before you pay, we ask you to confirm: <i>"${WAIVER_TEXT}"</i> By giving that consent, your right of withdrawal ends once Premium has been delivered (unlocked on your account), as allowed by Article 16(m) of the EU Consumer Rights Directive (2011/83/EU). We send a confirmation of your purchase by email (via Stripe).</p>
<h2>3. Refunds we still give</h2><p>Even after the withdrawal right has ended, you can ask for a refund within 14 days of a payment if:</p><ul>
<li>you have not used Premium yet (no Premium tweak was applied after the payment), or</li>
<li>Premium did not work for you because of a technical problem we could not fix, or</li>
<li>you were charged twice or by mistake (for example a renewal right after you meant to cancel).</li></ul>
<p>To ask, open a ticket in our <a href="${inviteHref(v)}">Discord server</a>${v.legalEmail ? ` or email <a href="mailto:${esc(v.legalEmail)}">${esc(v.legalEmail)}</a>` : ''} with your Discord username and the payment date. Approved refunds go back to the original payment method through Stripe, usually within 5-10 days.</p>
<h2>4. What happens after a refund</h2><p>When a payment is refunded, the days it added (${esc(daysList(v))}) are removed from your account. ${v.referral ? `If that payment earned someone a referral reward, the ${v.refDays} free days are removed from their account (clawed back), and a referral discount cannot be used again.` : ''} Chargebacks are treated like refunds.</p>
<h2>5. No refunds</h2><p>We do not refund passes that were used and have run out, or the unused part of a monthly, 3-month or yearly period after cancelling, or Premium removed because of a breach of the <a href="/terms">Terms</a> (for example sharing or reselling), except where the law requires it.</p>
<h2>6. Your legal rights</h2><p>This policy does not limit any rights you have under mandatory consumer law, for example if Premium does not work as described.</p>`);
}
