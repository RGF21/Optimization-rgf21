// Pure time math, kept separate so it is easy to test.
export const DAY_MS = 24 * 60 * 60 * 1000;

/** New expiry when a payment adds `days`: time stacks on top of what is left, never on a past date. */
export function extendExpiry(currentExpiresAt, now, days) {
  const base = Math.max(now, currentExpiresAt || 0);
  return base + days * DAY_MS;
}

/** New expiry when a payment is refunded: take the time back, but never below "now". */
export function shortenExpiry(currentExpiresAt, now, days) {
  if (!currentExpiresAt) return 0;
  return Math.max(now, currentExpiresAt - days * DAY_MS);
}

export const isActive = (user, now = Date.now()) => !!user && user.expires_at > now;

export const unix = (ms) => Math.floor(ms / 1000);
