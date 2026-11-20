// Premium plans: one Stripe product, one recurring price per plan. Everything that shows a price or
// turns a payment into Premium time goes through here, so the website, Discord, Checkout and the
// webhook always agree. Price ids come from .env (STRIPE_PRICE_ID, STRIPE_PRICE_ID_3MONTHS,
// STRIPE_PRICE_ID_YEARLY); a plan without a price id is simply not offered.
export const DAY = 86400000;

/** Built-in plan table. `days` = Premium time per paid invoice (covers the longest possible period). */
export const PLAN_DEFS = [
  { key: 'monthly',   name: 'Monthly',  period: 'month',    every: 'every month',    months: 1,  days: 31,  cents: 1000,  env: 'STRIPE_PRICE_ID' },
  { key: 'quarterly', name: '3 months', period: '3 months', every: 'every 3 months', months: 3,  days: 92,  cents: 2500,  env: 'STRIPE_PRICE_ID_3MONTHS' },
  { key: 'yearly',    name: 'Yearly',   period: 'year',     every: 'every year',     months: 12, days: 366, cents: 7500,  env: 'STRIPE_PRICE_ID_YEARLY' },
];

/** "$10", "$8.33", "$22.50" (whole dollars without cents). */
export function money(cents, currency = 'usd') {
  const sign = currency.toLowerCase() === 'eur' ? '\u20ac' : '$';
  const v = Math.round(cents) / 100;
  return `${sign}${Number.isInteger(v) ? v : v.toFixed(2)}`;
}

/** Reads the plans from the environment (used by config.js). */
export function plansFromEnv(env = process.env, monthlyDays = 31) {
  const out = [];
  for (const d of PLAN_DEFS) {
    const priceId = String(env[d.env] || '').trim();
    if (!priceId) continue;
    const up = d.key.toUpperCase();
    const cents = parseInt(env[`PLAN_${up}_CENTS`] || '', 10);
    const days = parseInt(env[`PLAN_${up}_DAYS`] || '', 10);
    out.push({ ...d, priceId, cents: Number.isFinite(cents) && cents > 0 ? cents : d.cents,
      days: Number.isFinite(days) && days > 0 ? days : (d.key === 'monthly' ? monthlyDays : d.days) });
  }
  return out;
}

/** The plans for a config. Older configs (tests, one price) get a single monthly plan. */
export function plansOf(config) {
  if (Array.isArray(config?.plans) && config.plans.length) return config.plans;
  const m = /(\d+(?:\.\d+)?)/.exec(String(config?.sitePriceText || '$10'));
  const cents = m ? Math.round(Number(m[1]) * 100) : 1000;
  return [{ ...PLAN_DEFS[0], priceId: config?.stripePriceId || '', cents, days: config?.daysPerPayment ?? 31 }];
}

export const defaultPlan = (config) => plansOf(config)[0];
export const planByKey = (config, key) => plansOf(config).find((p) => p.key === key) || null;
export const planByPrice = (config, priceId) => (priceId ? plansOf(config).find((p) => p.priceId === priceId) || null : null);
/** Allowlist check for the price id sent to Stripe. */
export const isAllowedPrice = (config, priceId) => !!planByPrice(config, priceId);

/** Display facts for one plan: price, per-month price, savings against paying monthly. */
export function planView(config, plan, refPct = 0) {
  const base = plansOf(config).find((p) => p.months === 1) || plansOf(config)[0];
  const full = base.cents * plan.months;
  // Rounded half down so it is never overstated: 16.7% -> 17, 37.5% -> 37.
  const savePct = plan.months > 1 && full > plan.cents ? Math.ceil((1 - plan.cents / full) * 100 - 0.5 - 1e-9) : 0;
  return {
    key: plan.key, name: plan.name, period: plan.period, every: plan.every, months: plan.months, days: plan.days,
    price: money(plan.cents),
    perMonth: money(Math.floor(plan.cents / plan.months)),     // $8.33 (rounded down, never overstated)
    savePct, saveAmount: savePct ? money(full - plan.cents) : '',
    refPrice: refPct ? money(Math.round(plan.cents * (100 - refPct) / 100)) : '',
    cents: plan.cents,
  };
}
export const planViews = (config, refPct = 0) => plansOf(config).map((p) => planView(config, p, refPct));

/** The Stripe price id on an invoice line (new "basil" shape and older shapes). */
function linePriceId(line) {
  const p = line?.pricing?.price_details?.price ?? line?.price ?? line?.plan;
  return (p && typeof p === 'object' ? p.id : p) || null;
}

/**
 * Premium days for a paid invoice: the plan of its price; for an unknown price, the length of the
 * billed period (+1 day, like the 31-day month); otherwise the default.
 */
export function invoiceDays(config, inv, fallback = 31) {
  const lines = inv?.lines?.data || [];
  for (const l of lines) {
    const plan = planByPrice(config, linePriceId(l));
    if (plan) return { days: plan.days, plan };
  }
  for (const l of lines) {
    const s = l?.period?.start; const e = l?.period?.end;
    if (s && e && e > s && linePriceId(l)) return { days: Math.min(400, Math.ceil(((e - s) * 1000) / DAY) + 1), plan: null };
  }
  const metaPlan = planByKey(config, inv?.parent?.subscription_details?.metadata?.plan || inv?.subscription_details?.metadata?.plan);
  if (metaPlan) return { days: metaPlan.days, plan: metaPlan };
  return { days: fallback, plan: null };
}

/** The plan of a subscription object (customer.subscription.*). */
export function subscriptionPlan(config, sub) {
  for (const it of sub?.items?.data || []) {
    const plan = planByPrice(config, (typeof it.price === 'object' ? it.price?.id : it.price) || it.plan?.id);
    if (plan) return plan;
  }
  return planByKey(config, sub?.metadata?.plan);
}
