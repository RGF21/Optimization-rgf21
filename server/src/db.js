import Database from 'better-sqlite3';
import fs from 'node:fs';
import path from 'node:path';

/**
 * users:            one row per Discord user. expires_at is a Unix time in milliseconds (0 = never had Premium).
 * processed_events: every Stripe event ID we handled, so a retried/duplicated webhook is ignored.
 * payments:         an audit log of every change to someone's time.
 * users.hwid:       the hashed PC id Premium is locked to (NULL = not bound yet; a staff-approved /resetpc clears it).
 */
export function openDb(file) {
  if (file !== ':memory:') fs.mkdirSync(path.dirname(path.resolve(file)), { recursive: true });
  const db = new Database(file);
  db.pragma('journal_mode = WAL');
  db.pragma('foreign_keys = ON');
  db.exec(`
    CREATE TABLE IF NOT EXISTS users (
      discord_id           TEXT PRIMARY KEY,
      expires_at           INTEGER NOT NULL DEFAULT 0,
      stripe_customer_id   TEXT,
      subscription_id      TEXT,
      subscription_status  TEXT,
      has_role             INTEGER NOT NULL DEFAULT 0,
      reminder_sent_for    INTEGER,
      created_at           INTEGER NOT NULL,
      updated_at           INTEGER NOT NULL
    );
    CREATE INDEX IF NOT EXISTS users_customer ON users(stripe_customer_id);
    CREATE INDEX IF NOT EXISTS users_expires  ON users(expires_at);
    CREATE TABLE IF NOT EXISTS processed_events (
      event_id     TEXT PRIMARY KEY,
      type         TEXT NOT NULL,
      processed_at INTEGER NOT NULL
    );
    CREATE TABLE IF NOT EXISTS payments (
      id          INTEGER PRIMARY KEY AUTOINCREMENT,
      discord_id  TEXT NOT NULL,
      event_id    TEXT NOT NULL,
      kind        TEXT NOT NULL,
      amount      INTEGER,
      currency    TEXT,
      old_expires INTEGER,
      new_expires INTEGER,
      created_at  INTEGER NOT NULL
    );
  `);

  // Migration: hardware lock (one PC per Premium account).
  const cols = new Set(db.prepare('PRAGMA table_info(users)').all().map((c) => c.name));
  if (!cols.has('hwid')) db.exec('ALTER TABLE users ADD COLUMN hwid TEXT');
  if (!cols.has('hwid_bound_at')) db.exec('ALTER TABLE users ADD COLUMN hwid_bound_at INTEGER');
  if (!cols.has('hwid_seen_at')) db.exec('ALTER TABLE users ADD COLUMN hwid_seen_at INTEGER');
  if (!cols.has('hwid_reset_at')) db.exec('ALTER TABLE users ADD COLUMN hwid_reset_at INTEGER');

  // Premium pack fetches (/api/premium/pack and /undo): who got which pack, for leak tracing.
  db.exec(`
    CREATE TABLE IF NOT EXISTS pack_fetches (
      id           INTEGER PRIMARY KEY AUTOINCREMENT,
      discord_id   TEXT,
      ip           TEXT,
      result       TEXT NOT NULL,
      fetch_id     TEXT,
      pack_version TEXT,
      app_version  TEXT,
      created_at   INTEGER NOT NULL
    );
    CREATE INDEX IF NOT EXISTS pack_fetches_user ON pack_fetches(discord_id, created_at);
    CREATE INDEX IF NOT EXISTS pack_fetches_fetch ON pack_fetches(fetch_id);
  `);

  // Support tickets (src/tickets.js). One open ticket per user is enforced by the partial unique index.
  db.exec(`
    CREATE TABLE IF NOT EXISTS tickets (
      id           INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id      TEXT NOT NULL,
      username     TEXT,
      category     TEXT NOT NULL,
      subject      TEXT,
      description  TEXT,
      channel_id   TEXT UNIQUE,
      status       TEXT NOT NULL DEFAULT 'open',
      claimed_by   TEXT,
      closed_by    TEXT,
      close_reason TEXT,
      created_at   INTEGER NOT NULL,
      closed_at    INTEGER
    );
    CREATE UNIQUE INDEX IF NOT EXISTS tickets_one_open ON tickets(user_id) WHERE status = 'open';
    CREATE INDEX IF NOT EXISTS tickets_user ON tickets(user_id, created_at);
  `);
  // closed_dm_at: when the "your ticket was closed" DM to the opener was claimed (one DM per close).
  const tCols = new Set(db.prepare('PRAGMA table_info(tickets)').all().map((c) => c.name));
  if (!tCols.has('closed_dm_at')) db.exec('ALTER TABLE tickets ADD COLUMN closed_dm_at INTEGER');

  // Referrals (src/referral.js). users.ref_code = the user's own link code; referral_reward_at = when
  // they got their one-time referrer reward (NULL = not yet). One referrals row per referred user (PK),
  // so a person can only ever be referred - and discounted - once.
  // Plans (src/plans.js): users.plan = the plan of their subscription (monthly / quarterly / yearly);
  // payments.days = Premium days a payment added, so a refund removes exactly that much.
  const colsP = new Set(db.prepare('PRAGMA table_info(users)').all().map((c) => c.name));
  if (!colsP.has('plan')) {
    db.exec('ALTER TABLE users ADD COLUMN plan TEXT');
    // Before plans existed every subscription was monthly.
    db.exec("UPDATE users SET plan = 'monthly' WHERE subscription_id IS NOT NULL");
  }
  const payCols = new Set(db.prepare('PRAGMA table_info(payments)').all().map((c) => c.name));
  if (!payCols.has('days')) db.exec('ALTER TABLE payments ADD COLUMN days INTEGER');

  // #sales posts (src/sales.js): one row per Stripe event, queued inside the webhook transaction.
  db.exec(`
    CREATE TABLE IF NOT EXISTS sales_posts (
      event_id   TEXT PRIMARY KEY,
      payload    TEXT NOT NULL,
      created_at INTEGER NOT NULL,
      posted_at  INTEGER,
      message_id TEXT,
      attempts   INTEGER NOT NULL DEFAULT 0,
      last_error TEXT
    );
    CREATE INDEX IF NOT EXISTS sales_posts_pending ON sales_posts(posted_at, created_at);
  `);

  // /resetpc approval queue (src/reset-requests.js): one row per request; at most ONE pending per member.
  db.exec(`
    CREATE TABLE IF NOT EXISTS reset_requests (
      id          INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id     TEXT NOT NULL,
      username    TEXT,
      hwid_prefix TEXT,
      reason      TEXT,
      status      TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'denied')),
      created_at  INTEGER NOT NULL,
      decided_by  TEXT,
      decided_at  INTEGER,
      channel_id  TEXT,
      message_id  TEXT
    );
    CREATE UNIQUE INDEX IF NOT EXISTS reset_requests_one_pending ON reset_requests(user_id) WHERE status = 'pending';
    CREATE INDEX IF NOT EXISTS reset_requests_user ON reset_requests(user_id, created_at);
  `);

  // X (@rgf2104) posts announced in #announcements (src/x-announce.js). status: seen (seeded, never posted) | queued | posted.
  db.exec(`
    CREATE TABLE IF NOT EXISTS x_posts (
      post_id    TEXT PRIMARY KEY,
      status     TEXT NOT NULL,
      created_at INTEGER,
      seen_at    INTEGER NOT NULL,
      posted_at  INTEGER,
      message_id TEXT,
      attempts   INTEGER NOT NULL DEFAULT 0,
      last_error TEXT
    );
  `);

  const cols2 = new Set(db.prepare('PRAGMA table_info(users)').all().map((c) => c.name));
  if (!cols2.has('ref_code')) db.exec('ALTER TABLE users ADD COLUMN ref_code TEXT');
  if (!cols2.has('referral_reward_at')) db.exec('ALTER TABLE users ADD COLUMN referral_reward_at INTEGER');
  db.exec(`
    CREATE UNIQUE INDEX IF NOT EXISTS users_ref_code ON users(ref_code) WHERE ref_code IS NOT NULL;
    CREATE TABLE IF NOT EXISTS referrals (
      referred_id    TEXT PRIMARY KEY,
      referrer_id    TEXT NOT NULL,
      code           TEXT,
      status         TEXT NOT NULL DEFAULT 'pending',   -- pending | paid | refunded
      discount_pct   INTEGER NOT NULL DEFAULT 0,
      checkout_id    TEXT,
      created_at     INTEGER NOT NULL,
      paid_at        INTEGER,
      paid_event     TEXT,
      rewarded       INTEGER NOT NULL DEFAULT 0,        -- 1 = this referral gave the referrer their reward
      clawed_back_at INTEGER
    );
    CREATE INDEX IF NOT EXISTS referrals_referrer ON referrals(referrer_id, status);
  `);

  // Small key/value store (update-channel snapshots, last posted app version, …).
  db.exec(`
    CREATE TABLE IF NOT EXISTS kv (
      key        TEXT PRIMARY KEY,
      value      TEXT NOT NULL,
      updated_at INTEGER NOT NULL
    );
  `);

  // #updates daily digest queue: app releases and Premium category changes wait here until the digest posts.
  db.exec(`
    CREATE TABLE IF NOT EXISTS update_queue (
      id          INTEGER PRIMARY KEY AUTOINCREMENT,
      kind        TEXT NOT NULL,            -- 'release' | 'pack'
      version     TEXT,
      notes       TEXT,
      lines       TEXT,                     -- JSON array of vague lines
      created_at  INTEGER NOT NULL,
      digest_day  TEXT                      -- YYYY-MM-DD (Europe/Luxembourg) once posted
    );
    CREATE INDEX IF NOT EXISTS update_queue_pending ON update_queue(digest_day, id);
  `);

  const s = {
    logPack: db.prepare(`INSERT INTO pack_fetches (discord_id, ip, result, fetch_id, pack_version, app_version, created_at)
                         VALUES (@discord_id, @ip, @result, @fetch_id, @pack_version, @app_version, @created_at)`),
    get: db.prepare('SELECT * FROM users WHERE discord_id = ?'),
    byCustomer: db.prepare('SELECT * FROM users WHERE stripe_customer_id = ? ORDER BY updated_at DESC LIMIT 1'),
    ensure: db.prepare(`INSERT INTO users (discord_id, created_at, updated_at) VALUES (?, ?, ?)
                        ON CONFLICT(discord_id) DO NOTHING`),
    setExpiry: db.prepare('UPDATE users SET expires_at = ?, updated_at = ? WHERE discord_id = ?'),
    setCustomer: db.prepare(`UPDATE users SET stripe_customer_id = COALESCE(?, stripe_customer_id), updated_at = ?
                             WHERE discord_id = ?`),
    setSub: db.prepare(`UPDATE users SET subscription_id = COALESCE(?, subscription_id), subscription_status = ?, updated_at = ?
                        WHERE discord_id = ?`),
    setRole: db.prepare('UPDATE users SET has_role = ?, updated_at = ? WHERE discord_id = ?'),
    setReminder: db.prepare('UPDATE users SET reminder_sent_for = ? WHERE discord_id = ?'),
    markEvent: db.prepare('INSERT OR IGNORE INTO processed_events (event_id, type, processed_at) VALUES (?, ?, ?)'),
    unmarkEvent: db.prepare('DELETE FROM processed_events WHERE event_id = ?'),
    logPayment: db.prepare(`INSERT INTO payments (discord_id, event_id, kind, amount, currency, old_expires, new_expires, created_at, days)
                            VALUES (@discord_id, @event_id, @kind, @amount, @currency, @old_expires, @new_expires, @created_at, @days)`),
    bindHwid: db.prepare('UPDATE users SET hwid = ?, hwid_bound_at = ?, hwid_seen_at = ? WHERE discord_id = ? AND hwid IS NULL'),
    touchHwid: db.prepare('UPDATE users SET hwid_seen_at = ? WHERE discord_id = ?'),
    clearHwid: db.prepare('UPDATE users SET hwid = NULL, hwid_bound_at = NULL, hwid_reset_at = COALESCE(?, hwid_reset_at), updated_at = ? WHERE discord_id = ?'),
    expiredWithRole: db.prepare('SELECT * FROM users WHERE has_role = 1 AND expires_at <= ?'),
    activeWithoutRole: db.prepare('SELECT * FROM users WHERE has_role = 0 AND expires_at > ?'),
    active: db.prepare('SELECT * FROM users WHERE expires_at > ?'),
    dueReminder: db.prepare(`SELECT * FROM users WHERE expires_at > ? AND expires_at <= ?
                             AND (reminder_sent_for IS NULL OR reminder_sent_for <> expires_at)
                             AND (subscription_status IS NULL OR subscription_status NOT IN ('active', 'trialing'))`),
  };

  const api = {
    raw: db,
    getUser: (id) => s.get.get(id),
    getUserByCustomer: (cus) => (cus ? s.byCustomer.get(cus) : undefined),
    ensureUser(id, now = Date.now()) { s.ensure.run(id, now, now); return s.get.get(id); },
    setExpiry: (id, ms, now = Date.now()) => s.setExpiry.run(ms, now, id),
    setCustomer: (id, cus, now = Date.now()) => s.setCustomer.run(cus || null, now, id),
    setSubscription: (id, subId, status, now = Date.now()) => s.setSub.run(subId || null, status || null, now, id),
    setHasRole: (id, has, now = Date.now()) => s.setRole.run(has ? 1 : 0, now, id),
    setReminderSent: (id, forExpiry) => s.setReminder.run(forExpiry, id),
    /** true the first time an event ID is seen, false for duplicates. */
    markEvent: (eventId, type, now = Date.now()) => s.markEvent.run(eventId, type, now).changes === 1,
    unmarkEvent: (eventId) => s.unmarkEvent.run(eventId),
    logPayment: (row) => s.logPayment.run({ amount: null, currency: null, old_expires: null, new_expires: null, created_at: Date.now(), days: null, ...row }),
    /** Queues one #sales post per Stripe event (INSERT OR IGNORE = idempotent). */
    queueSale: (eventId, sale, now = Date.now()) => db.prepare('INSERT OR IGNORE INTO sales_posts (event_id, payload, created_at) VALUES (?, ?, ?)')
      .run(eventId, JSON.stringify(sale), now).changes === 1,
    pendingSales: (maxAttempts = 20, limit = 20) => db.prepare('SELECT * FROM sales_posts WHERE posted_at IS NULL AND attempts < ? ORDER BY created_at, rowid LIMIT ?').all(maxAttempts, limit),
    markSalePosted: (eventId, messageId, now = Date.now()) => db.prepare('UPDATE sales_posts SET posted_at = ?, message_id = ?, last_error = NULL WHERE event_id = ?').run(now, messageId, eventId),
    markSaleFailed: (eventId, err) => db.prepare('UPDATE sales_posts SET attempts = attempts + 1, last_error = ? WHERE event_id = ?').run(err, eventId),
    // ---- X posts -> #announcements ----
    xPostCount: () => db.prepare('SELECT COUNT(*) AS n FROM x_posts').get().n,
    getXPost: (id) => db.prepare('SELECT * FROM x_posts WHERE post_id = ?').get(String(id)),
    /** true only the first time a post id is seen (INSERT OR IGNORE). */
    addXPost: (id, status, createdAt, now = Date.now()) => db.prepare('INSERT OR IGNORE INTO x_posts (post_id, status, created_at, seen_at) VALUES (?, ?, ?, ?)')
      .run(String(id), status, createdAt ?? null, now).changes === 1,
    pendingXPosts: (maxAttempts = 10) => db.prepare("SELECT * FROM x_posts WHERE status = 'queued' AND attempts < ? ORDER BY length(post_id), post_id").all(maxAttempts),
    markXPosted: (id, messageId, now = Date.now()) => db.prepare("UPDATE x_posts SET status = 'posted', posted_at = ?, message_id = ?, last_error = NULL WHERE post_id = ?").run(now, messageId, String(id)),
    markXFailed: (id, err) => db.prepare('UPDATE x_posts SET attempts = attempts + 1, last_error = ? WHERE post_id = ?').run(String(err).slice(0, 300), String(id)),
    /** Staff /referralinfo: everyone a user referred, newest first, with their latest plan. */
    referralsBy: (referrerId) => db.prepare(`SELECT r.*, u.plan FROM referrals r LEFT JOIN users u ON u.discord_id = r.referred_id
      WHERE r.referrer_id = ? ORDER BY COALESCE(r.paid_at, r.created_at) DESC`).all(referrerId),
    /** Autocomplete: users who referred someone (most referrals first). */
    topReferrers: (limit = 25) => db.prepare(`SELECT referrer_id, COUNT(*) AS n FROM referrals GROUP BY referrer_id ORDER BY n DESC LIMIT ?`).all(limit),
    setPlan: (id, plan, now = Date.now()) => db.prepare('UPDATE users SET plan = ?, updated_at = ? WHERE discord_id = ?').run(plan || null, now, id),
    /** The purchase a refund belongs to: the latest one with that amount, else the latest purchase. */
    paymentForRefund: (id, amount) => db.prepare(`SELECT * FROM payments WHERE discord_id = ?
      AND (kind LIKE 'invoice:%' OR kind = 'checkout:payment') ORDER BY (amount = ?) DESC, created_at DESC, id DESC LIMIT 1`).get(id, amount ?? -1),
    bindHwid: db.prepare('UPDATE users SET hwid = ?, hwid_bound_at = ?, hwid_seen_at = ? WHERE discord_id = ? AND hwid IS NULL'),
    touchHwid: db.prepare('UPDATE users SET hwid_seen_at = ? WHERE discord_id = ?'),
    clearHwid: db.prepare('UPDATE users SET hwid = NULL, hwid_bound_at = NULL, hwid_reset_at = COALESCE(?, hwid_reset_at), updated_at = ? WHERE discord_id = ?'),
    expiredWithRole: (now = Date.now()) => s.expiredWithRole.all(now),
    activeWithoutRole: (now = Date.now()) => s.activeWithoutRole.all(now),
    activeUsers: (now = Date.now()) => s.active.all(now),
    dueReminders: (now, until) => s.dueReminder.all(now, until),
    /** Binds a PC only if none is bound yet; true when this call bound it. */
    bindHwid: (id, hwid, now = Date.now()) => s.bindHwid.run(hwid, now, now, id).changes === 1,
    touchHwid: (id, now = Date.now()) => s.touchHwid.run(now, id),
    /** Unbinds the PC. resetAt = time to record for the user cooldown (null = admin reset, not counted). */
    clearHwid: (id, resetAt, now = Date.now()) => s.clearHwid.run(resetAt ?? null, now, id),
    logPackFetch: (row) => s.logPack.run({ discord_id: null, ip: null, fetch_id: null, pack_version: null, app_version: null, created_at: Date.now(), ...row }),
    findPackFetch: (fetchId) => db.prepare('SELECT * FROM pack_fetches WHERE fetch_id = ?').get(fetchId),
    // ---- tickets ----
    /** Creates an open ticket row; returns null when the user already has an open one. */
    createTicket(row, now = Date.now()) {
      try {
        const r = db.prepare(`INSERT INTO tickets (user_id, username, category, subject, description, created_at)
                              VALUES (@user_id, @username, @category, @subject, @description, @created_at)`)
          .run({ username: null, subject: null, description: null, ...row, created_at: now });
        return db.prepare('SELECT * FROM tickets WHERE id = ?').get(r.lastInsertRowid);
      } catch (e) {
        if (/UNIQUE/.test(e.message)) return null;
        throw e;
      }
    },
    setTicketChannel: (id, channelId) => db.prepare('UPDATE tickets SET channel_id = ? WHERE id = ?').run(channelId, id),
    deleteTicket: (id) => db.prepare('DELETE FROM tickets WHERE id = ?').run(id),
    openTicketFor: (userId) => db.prepare("SELECT * FROM tickets WHERE user_id = ? AND status = 'open'").get(userId),
    ticketByChannel: (channelId) => db.prepare('SELECT * FROM tickets WHERE channel_id = ?').get(channelId),
    ticketCountFor: (userId) => db.prepare('SELECT COUNT(*) AS n FROM tickets WHERE user_id = ?').get(userId).n,
    claimTicket: (id, staffId) => db.prepare("UPDATE tickets SET claimed_by = ? WHERE id = ? AND status = 'open'").run(staffId, id).changes === 1,
    /** true only for the call that actually closed it (so two clicks don't post two transcripts). */
    closeTicket: (id, { by, reason = null, now = Date.now() } = {}) => db.prepare(
      "UPDATE tickets SET status = 'closed', closed_by = ?, close_reason = ?, closed_at = ? WHERE id = ? AND status = 'open'")
      .run(by || null, reason, now, id).changes === 1,
    /** true only for the first call per closed ticket: the close DM is sent once. */
    claimTicketCloseDm: (id, now = Date.now()) => db.prepare(
      "UPDATE tickets SET closed_dm_at = ? WHERE id = ? AND status = 'closed' AND closed_dm_at IS NULL").run(now, id).changes === 1,
    ticketById: (id) => db.prepare('SELECT * FROM tickets WHERE id = ?').get(id),
    // ---- referrals ----
    getUserByRefCode: (code) => (code ? db.prepare('SELECT * FROM users WHERE ref_code = ?').get(code) : undefined),
    /** Sets the code only if the user has none yet; true when this call set it (false also on a UNIQUE clash). */
    setRefCode(id, code) {
      try { return db.prepare('UPDATE users SET ref_code = ? WHERE discord_id = ? AND ref_code IS NULL').run(code, id).changes === 1; }
      catch (e) { if (/UNIQUE/.test(e.message)) return false; throw e; }
    },
    getReferral: (referredId) => db.prepare('SELECT * FROM referrals WHERE referred_id = ?').get(referredId),
    /** Binds (or re-binds) a still-pending referral. Never touches one that is already paid/refunded. */
    upsertPendingReferral: (row, now = Date.now()) => db.prepare(`
      INSERT INTO referrals (referred_id, referrer_id, code, status, discount_pct, checkout_id, created_at)
      VALUES (@referred_id, @referrer_id, @code, 'pending', @discount_pct, @checkout_id, @created_at)
      ON CONFLICT(referred_id) DO UPDATE SET referrer_id = excluded.referrer_id, code = excluded.code,
        discount_pct = excluded.discount_pct, checkout_id = excluded.checkout_id
      WHERE referrals.status = 'pending'`).run({ checkout_id: null, discount_pct: 0, ...row, created_at: now }).changes === 1,
    setReferralCheckout: (referredId, checkoutId, discountPct) => db.prepare(
      "UPDATE referrals SET checkout_id = ?, discount_pct = ? WHERE referred_id = ? AND status = 'pending'").run(checkoutId, discountPct, referredId),
    /** true only for the call that moved it from pending to paid. */
    markReferralPaid: (referredId, eventId, now = Date.now()) => db.prepare(
      "UPDATE referrals SET status = 'paid', paid_at = ?, paid_event = ? WHERE referred_id = ? AND status = 'pending'").run(now, eventId, referredId).changes === 1,
    setReferralRewarded: (referredId) => db.prepare('UPDATE referrals SET rewarded = 1 WHERE referred_id = ?').run(referredId),
    markReferralRefunded: (referredId, now = Date.now()) => db.prepare(
      "UPDATE referrals SET status = 'refunded', clawed_back_at = ? WHERE referred_id = ? AND status = 'paid'").run(now, referredId).changes === 1,
    /** true only for the call that claimed the one-time reward. */
    claimReferralReward: (referrerId, now = Date.now()) => db.prepare(
      'UPDATE users SET referral_reward_at = ?, updated_at = ? WHERE discord_id = ? AND referral_reward_at IS NULL').run(now, now, referrerId).changes === 1,
    releaseReferralReward: (referrerId, now = Date.now()) => db.prepare(
      'UPDATE users SET referral_reward_at = NULL, updated_at = ? WHERE discord_id = ?').run(now, referrerId),
    referralCounts: (referrerId) => db.prepare(`SELECT
        SUM(status = 'pending') AS pending, SUM(status = 'paid') AS paid, SUM(status = 'refunded') AS refunded
      FROM referrals WHERE referrer_id = ?`).get(referrerId),
    /** Real purchases (not admin gifts / rewards / refunds) logged before `before`. */
    purchasesBefore: (id, before) => db.prepare(`SELECT COUNT(*) AS n FROM payments WHERE discord_id = ? AND created_at < ?
      AND (kind LIKE 'invoice:%' OR kind = 'checkout:payment')`).get(id, before).n,
    purchaseCount: (id) => db.prepare(`SELECT COUNT(*) AS n FROM payments WHERE discord_id = ?
      AND (kind LIKE 'invoice:%' OR kind = 'checkout:payment')`).get(id).n,
    getKv: (key) => db.prepare('SELECT value FROM kv WHERE key = ?').get(key)?.value ?? null,
    setKv: (key, value, now = Date.now()) => db.prepare(
      'INSERT INTO kv (key, value, updated_at) VALUES (?, ?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value, updated_at = excluded.updated_at')
      .run(key, value, now),
    enqueueUpdate: ({ kind, version = null, notes = null, lines = [] }, now = Date.now()) => db.prepare(
      'INSERT INTO update_queue (kind, version, notes, lines, created_at) VALUES (?, ?, ?, ?, ?)')
      .run(kind, version == null ? null : String(version), notes, JSON.stringify(lines || []), now).lastInsertRowid,
    pendingUpdates: () => db.prepare('SELECT * FROM update_queue WHERE digest_day IS NULL ORDER BY id').all()
      .map((r) => ({ ...r, lines: (() => { try { return JSON.parse(r.lines || '[]'); } catch { return []; } })() })),
    markUpdatesPosted: (ids, day) => {
      const st = db.prepare('UPDATE update_queue SET digest_day = ? WHERE id = ? AND digest_day IS NULL');
      db.transaction(() => { for (const id of ids) st.run(day, id); })();
    },
    /** Website account page: the latest payment log rows of one user (purchases, refunds, rewards, staff changes). */
    paymentHistory: (id, limit = 20) => db.prepare(`SELECT kind, amount, currency, old_expires, new_expires, created_at FROM payments
      WHERE discord_id = ? ORDER BY created_at DESC, id DESC LIMIT ?`).all(id, limit),
    /** Website changelog: every queued release / pack change, posted or not (newest first). */
    allUpdates: (limit = 200) => db.prepare('SELECT id, kind, version, notes, lines, created_at FROM update_queue ORDER BY created_at DESC, id DESC LIMIT ?').all(limit)
      .map((r) => ({ ...r, lines: (() => { try { return JSON.parse(r.lines || '[]'); } catch { return []; } })() })),
    transaction: (fn) => db.transaction(fn),
    /** The better-sqlite3 handle, for modules that own their tables (src/bugs.js). */
    raw: db,
    close: () => db.close(),
  };
  return api;
}
