// Reads settings from the environment (.env in development). Never hard-code secrets here.
import 'dotenv/config';
import { plansFromEnv } from './plans.js';
import { ANTINUKE_DEFAULTS } from './antinuke.js';

function req(name) {
  const v = process.env[name];
  if (!v || !v.trim()) throw new Error(`Missing required environment variable ${name} (see .env.example)`);
  return v.trim();
}
const opt = (name, def = '') => (process.env[name] ?? def).toString().trim();
const bool = (name, def = false) => {
  const v = opt(name, def ? 'true' : 'false').toLowerCase();
  return v === 'true' || v === '1' || v === 'yes';
};
const int = (name, def) => {
  const n = parseInt(opt(name, String(def)), 10);
  return Number.isFinite(n) ? n : def;
};

export function loadConfig() {
  const paymentMode = opt('PAYMENT_MODE', 'subscription').toLowerCase();
  if (!['subscription', 'payment'].includes(paymentMode)) {
    throw new Error('PAYMENT_MODE must be "subscription" or "payment"');
  }
  return {
    discordToken: req('DISCORD_TOKEN'),
    discordClientId: req('DISCORD_CLIENT_ID'),
    guildId: req('DISCORD_GUILD_ID'),
    premiumRoleId: req('PREMIUM_ROLE_ID'),
    stripeSecretKey: req('STRIPE_SECRET_KEY'),
    stripeWebhookSecret: req('STRIPE_WEBHOOK_SECRET'),
    stripePriceId: req('STRIPE_PRICE_ID'),                      // monthly plan (existing subscribers)
    // All plans (monthly + STRIPE_PRICE_ID_3MONTHS + STRIPE_PRICE_ID_YEARLY): checkout only accepts these price ids.
    plans: plansFromEnv(process.env, int('DAYS_PER_PAYMENT', 31)),
    paymentMode,                                   // 'subscription' (monthly / 3 months / yearly) or 'payment' (one-time 31 days)
    publicUrl: opt('PUBLIC_URL', 'http://localhost:3000').replace(/\/+$/, ''),
    successUrl: opt('SUCCESS_URL'),
    cancelUrl: opt('CANCEL_URL'),
    port: int('PORT', 3000),
    host: opt('HOST', '127.0.0.1'),                // behind nginx: listen on localhost only
    databasePath: opt('DATABASE_PATH', './data/premium.db'),
    daysPerPayment: int('DAYS_PER_PAYMENT', 31),
    sweepIntervalMinutes: int('SWEEP_INTERVAL_MINUTES', 60),
    reminderDays: int('REMINDER_DAYS', 3),         // 0 = no reminder DMs
    enablePortal: bool('ENABLE_PORTAL', true),
    memberJoinSync: bool('MEMBER_JOIN_SYNC', true), // needs the Server Members intent
    revokeOnRefund: bool('REVOKE_ON_REFUND', true),
    // Hardware lock
    hwidSigningKeyFile: opt('HWID_SIGNING_KEY_FILE', './data/hwid-signing-key.pem'),
    hwidTokenTtlHours: int('HWID_TOKEN_TTL_HOURS', 168),      // signed token lifetime (capped at Premium expiry)
    resetPcCooldownDays: int('RESETPC_COOLDOWN_DAYS', 30),    // UNUSED since staff approval (no monthly limit); kept so old .env files load
    resetRequestsChannel: opt('RESETPC_REQUESTS_CHANNEL'),    // channel id of #reset-requests; empty = id stored by create-reset-requests-channel.js / found by name
    ownerUserId: opt('OWNER_USER_ID', '1277359242138882191'),   // can always approve /resetpc requests
    verifyRatePerIp: int('VERIFY_RATE_PER_IP', 20),           // per 10 minutes
    verifyRatePerUser: int('VERIFY_RATE_PER_USER', 30),       // per hour
    // Premium pack (server-side Premium tweaks, see src/pack.js and premium/edit-premium-pack.md)
    premiumPackDir: opt('PREMIUM_PACK_DIR', './premium'),
    freePackDir: opt('FREE_PACK_DIR', './free'),                // free tweaks/tools pack (4.3.9+)
    freePackRatePerIp: int('FREE_PACK_RATE_PER_IP', 30),        // per 10 minutes
    freePackRatePerUser: int('FREE_PACK_RATE_PER_USER', 20),    // per hour
    packTokenMaxAgeHours: int('PACK_TOKEN_MAX_AGE_HOURS', 24),  // the app must have verified this recently
    packRatePerIp: int('PACK_RATE_PER_IP', 30),                 // per 10 minutes
    packRatePerUser: int('PACK_RATE_PER_USER', 20),             // per hour
    // Website (https://rgf21.com): Discord login + Stripe Checkout + account page
    siteUrl: opt('SITE_URL', 'https://rgf21.com').replace(/\/+$/, ''),
    siteOAuthClientId: opt('SITE_OAUTH_CLIENT_ID', process.env.DISCORD_CLIENT_ID || ''),  // the bot's Discord application
    discordClientSecret: opt('DISCORD_CLIENT_SECRET'),          // empty = website login shows "not configured yet"
    siteJoinGuild: bool('SITE_JOIN_GUILD', true),               // add buyers to the server on sign-in (guilds.join)
    siteSessionSecret: opt('SITE_SESSION_SECRET'),              // empty = derived from the HWID signing key
    siteDownloadFile: opt('SITE_DOWNLOAD_FILE', './downloads/cali-tweaks.cmd'),   // /download/cmd (bare app)
    rgf21OsFile: opt('RGF21_OS_FILE', ''),   // /download/rgf21-os (RGF21 OS playbook zip); empty = downloads/RGF21-OS.zip
    downloadsDir: opt('DOWNLOADS_DIR', './downloads'),                          // version.json + releases/ (scripts/publish-release.js)
    siteDownloadExe: opt('SITE_DOWNLOAD_EXE', './downloads/RGF21.exe'),    // /download (launcher + updater)
    updateSigningKeyFile: opt('UPDATE_SIGNING_KEY_FILE', './data/update-signing-key.pem'),
    sitePriceText: opt('SITE_PRICE_TEXT', '$10'),
    updatesDigestHour: Math.min(23, Math.max(0, Number((process.env.UPDATES_DIGEST_HOUR || '20').trim()) || 20)),  // #updates digest, Europe/Luxembourg
    vouchesEnabled: bool('VOUCHES_ENABLED', true),               // one vouch per 24 h in #vouches (needs Message Content intent)
    legalEmail: opt('LEGAL_EMAIL'),                             // shown on /terms /privacy /refund when set
    legalAddress: opt('LEGAL_ADDRESS'),                         // postal address shown in the legal pages when set
    stripeTosConsent: bool('STRIPE_TOS_CONSENT', false),        // Stripe Checkout terms checkbox (needs the Terms URL set in the Stripe Dashboard)
    discordInviteUrl: opt('DISCORD_INVITE_URL'),
    // Rules gate + tickets: found by name ("Member", "Moderator", "Admin") unless set here
    memberRoleId: opt('MEMBER_ROLE_ID'),
    modRoleId: opt('MOD_ROLE_ID'),
    adminRoleId: opt('ADMIN_ROLE_ID'),
    // Referrals (src/referral.js): friend gets X% off their first purchase, referrer gets N days once.
    referralEnabled: bool('REFERRAL_ENABLED', true),
    referralDiscountPct: int('REFERRAL_DISCOUNT_PCT', 10),
    referralRewardDays: int('REFERRAL_REWARD_DAYS', 30),
    referralCouponId: opt('REFERRAL_COUPON_ID'),             // empty = cali-referral-10-once (created automatically)
    // Anti-nuke: fixed thresholds in src/antinuke.js (ANTINUKE_DEFAULTS); owner + bot always exempt. ANTINUKE=off disables it.
    antinuke: { ...ANTINUKE_DEFAULTS, enabled: String(process.env.ANTINUKE || 'on').trim().toLowerCase() !== 'off' },
    salesChannel: opt('SALES_CHANNEL'),
    // X (@rgf2104) -> #announcements with @everyone (src/x-announce.js). X_BEARER_TOKEN = official X API; empty = FxTwitter.
    xAnnounce: {
      enabled: String(process.env.X_ANNOUNCE || 'on').trim().toLowerCase() !== 'off',
      handle: (process.env.X_ANNOUNCE_HANDLE || 'rgf2104').trim().replace(/^@/, ''),
      bearer: (process.env.X_BEARER_TOKEN || '').trim(),
      channelId: (process.env.X_ANNOUNCE_CHANNEL || '').trim(),
      intervalSec: Math.max(120, Math.min(300, Number(process.env.X_POLL_SECONDS || 180) || 180)),
    },                     // channel id of #sales; empty = id stored by setup-discord.js / found by name
    staffUpdatesChannel: opt('STAFF_UPDATES_CHANNEL'),      // channel id of #staff-updates; empty = id stored by setup-discord.js / found by name
    referralLogChannel: opt('REFERRAL_LOG_CHANNEL'),         // channel id; empty = first staff log channel found by name
    // Automatic bug reports from the app -> staff-only #bugs (src/bugs.js). BUG_REPORTS=off disables the endpoint.
    bugReports: String(process.env.BUG_REPORTS || 'on').trim().toLowerCase() !== 'off',
    // Private #command-log (owner + bot only, src/command-log.js). COMMAND_LOG=off stops it.
    commandLog: String(process.env.COMMAND_LOG || 'on').trim().toLowerCase() !== 'off',
    commandLogChannel: opt('COMMAND_LOG_CHANNEL'),                // channel id; empty = id stored by create-command-log-channel.js
    bugsChannel: opt('BUGS_CHANNEL'),                        // channel id of #bugs; empty = id stored by create-bugs-channel.js / found by name
    bugRatePerIp: int('BUG_RATE_PER_IP', 10),                // reports per 10 minutes per IP
    bugRateGlobal: int('BUG_RATE_GLOBAL', 300),              // reports per hour, all IPs together
    bugPostsPerHour: int('BUG_POSTS_PER_HOUR', 30),          // #bugs posts per hour (the rest waits)
  };
}
