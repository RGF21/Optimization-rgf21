// Entry point: database + Stripe + Discord bot + HTTP server + expiry sweep.
import Stripe from 'stripe';
import { loadConfig } from './config.js';
import { openDb } from './db.js';
import { createBot } from './bot.js';
import { registerVouches } from './vouches.js';
import { createWebhookHandler } from './webhook.js';
import { createApp } from './server.js';
import { createCommandHandlers } from './commands.js';
import { runSweep } from './sweep.js';
import { isActive } from './premium.js';
import { loadSigningKey, createVerifyHandler } from './hwid.js';
import { mountSite, deriveSessionKey } from './site.js';
import { createPackStore, createPackHandlers } from './pack.js';
import { createFreePackStore, createFreePackHandler } from './free-pack.js';
import { createSupportHandlers } from './tickets.js';
import { createPackWatcher, enqueuePackDiff, createDigestScheduler, postUpdatesEmbed, PACK_DEBOUNCE_MS } from './updates.js';
import { instrumentInteraction } from './interactions.js';
import { createStaffPackWatcher, postStaffEmbed, announceDeploy, freePackSnapshot, FREE_PACK_LABELS, KV_STAFF_FREE_PACK } from './staff-updates.js';
import { Routes } from 'discord.js';
import { createCouponProvider, createReferralHandlers } from './referral.js';
import { createSalesPoster } from './sales.js';
import { createBugPoster, createBugReportHandler, purgeOldBugs } from './bugs.js';
import { createReferralInfoHandlers } from './referral-admin.js';
import { startAntiNuke } from './antinuke.js';
import { createCommandLog, KV_COMMAND_LOG_CHANNEL } from './command-log.js';
import { createResetRequests } from './reset-requests.js';
import { createXWatcher, fetchFx, fetchXApi, announceMessage, withRetry } from './x-announce.js';
import { isNamed } from './channel-names.js';

const config = loadConfig();
const db = openDb(config.databasePath);
const stripe = new Stripe(config.stripeSecretKey, { maxNetworkRetries: 2, appInfo: { name: 'cali-premium-bot' } });
const { client, roles, Events, memberRoleId } = createBot(config);

// Staff-only #sales: one post per purchase / renewal / refund / cancellation (queued by the webhook).
const sales = createSalesPoster({ db, token: config.discordToken, guildId: config.guildId, channelId: config.salesChannel });
const { handleEvent } = createWebhookHandler({ db, roles, stripe, config, sales });
const referralCoupon = createCouponProvider({ stripe, config });
const privateKey = loadSigningKey(config.hwidSigningKeyFile);
const verify = createVerifyHandler({ db, config, privateKey });
const packStore = createPackStore(config.premiumPackDir);
try { packStore.load(); } catch (e) { console.error('[pack] not available yet:', e.message); }
const packWatch = createPackWatcher({
  getTweaks: () => packStore.load().tweaks,
  db,
  // queued for the daily #updates digest (no immediate post)
  post: async (diff) => { enqueuePackDiff(db, diff); },
  debounceMs: PACK_DEBOUNCE_MS,
  watchPath: `${config.premiumPackDir}/tweaks.json`,
  log: console,
});
const digest = createDigestScheduler({
  db, hour: config.updatesDigestHour,
  post: async (embed) => postUpdatesEmbed({ token: config.discordToken, guildId: config.guildId, embed }),
});
// Staff-only #staff-updates: exact Premium pack changes and server deploys, posted right away.
const staffPost = (embed) => postStaffEmbed({ token: config.discordToken, guildId: config.guildId, channelId: config.staffUpdatesChannel, db, embed });
const staffPackWatch = createStaffPackWatcher({ load: () => packStore.load(), db, post: staffPost });
const pack = createPackHandlers({ db, config, privateKey, store: packStore });
// Free pack (4.3.9+): the free tweaks and tools, for any signed-in Discord user.
const freePackStore = createFreePackStore(config.freePackDir, { premiumStore: packStore });
try { freePackStore.load(); } catch (e) { console.error('[free-pack] not available yet:', e.message); }
const freePack = createFreePackHandler({ db, config, privateKey, store: freePackStore });
const staffFreePackWatch = createStaffPackWatcher({ load: () => freePackStore.load(), db, post: staffPost,
  kvKey: KV_STAFF_FREE_PACK, snapshot: freePackSnapshot, labels: FREE_PACK_LABELS, name: 'free pack' });
// Automatic bug reports from the app -> staff-only #bugs (posted shortly after, never inside the request).
const bugs = createBugPoster({ raw: db.raw, db, token: config.discordToken, guildId: config.guildId, channelId: config.bugsChannel, maxPerHour: config.bugPostsPerHour });
let bugFlushTimer = null;
const bugReport = config.bugReports ? createBugReportHandler({ raw: db.raw, config, onRecorded: () => {
  if (!bugFlushTimer) bugFlushTimer = setTimeout(() => { bugFlushTimer = null; if (client.isReady()) bugs.flush(); }, 3000);
} }) : null;
const sessionKey = deriveSessionKey(config, privateKey);
const app = createApp({
  stripe, webhookSecret: config.stripeWebhookSecret, handleEvent, verify, pack, freePack, bugReport,
  mountSite: (a) => mountSite(a, { db, stripe, config, sessionKey, referralCoupon, botReady: () => client.isReady() }),
});
if (!config.discordClientSecret) console.warn('[site] DISCORD_CLIENT_SECRET is not set - website login shows "not configured yet"');
const server = app.listen(config.port, config.host, () => console.log(`[http] listening on ${config.host}:${config.port}`));

// Private #command-log (owner + bot only): every interaction, anti-nuke action and (with View Audit Log) audit event.
const commandLog = createCommandLog({
  getChannelId: () => (config.commandLog ? (config.commandLogChannel || db.getKv(KV_COMMAND_LOG_CHANNEL)) : null),
  send: (id, content) => client.rest.post(Routes.channelMessages(id), { body: { content, allowedMentions: { parse: [] } } }),
});
if (config.commandLog) commandLog.attach(client, Events);
// Registered first so every handler's first ack (defer/reply/update/showModal) is timed: "[ack] ... total=XXXms".
client.on(Events.InteractionCreate, (i) => { try { instrumentInteraction(i); } catch (e) { console.error('[ack] instrument failed:', e); } });
// /resetpc approval queue: requests -> #staff-updates with Approve / Deny buttons (one pending per member).
const resetRequests = createResetRequests({ db, config, notify: (id, text) => roles.notify(id, text) });
client.on(Events.InteractionCreate, createCommandHandlers({ db, stripe, roles, config, referralCoupon, resetRequests }));
client.on(Events.InteractionCreate, resetRequests.onInteraction);
client.on(Events.InteractionCreate, createReferralHandlers({ db, config }));
client.on(Events.InteractionCreate, createReferralInfoHandlers({ db, config }));   // staff /referralinfo (+ autocomplete)
// Rules gate (Accept rules button) + support tickets (buttons, modal, /ticket)
const support = createSupportHandlers({ db, config });
client.on(Events.InteractionCreate, support.onInteraction);
if (config.vouchesEnabled !== false) registerVouches({ client, db, config, Events });
client.on(Events.ChannelDelete, (ch) => { try { support.onChannelDelete(ch); } catch (e) { console.error('[tickets] channel delete:', e); } });

if (config.memberJoinSync) {
  // Someone paid before joining (or left and came back): give the role as soon as they join.
  client.on(Events.GuildMemberAdd, async (m) => {
    if (m.guild.id !== config.guildId) return;
    const u = db.getUser(m.id);
    if (isActive(u)) {
      try {
        const mid = memberRoleId(m.guild);
        await m.roles.add([config.premiumRoleId, ...(mid ? [mid] : [])], 'RGF21 Premium paid');
        db.setHasRole(m.id, true);
      }
      catch (e) { console.error('[join] role add failed:', e?.message || e); }
    }
  });
}

let sweeping = false;
async function sweep(reconcile) {
  if (sweeping) return;
  sweeping = true;
  try { await runSweep({ db, roles, config, now: Date.now(), reconcile }); }
  catch (e) { console.error('[sweep] failed:', e); }
  finally { sweeping = false; }
}

// Keep a warm HTTPS connection to discord.com: a tiny unauthenticated GET /gateway every 40 s, so an
// interaction ack never has to open a new connection. Logs REST + gateway latency every ~5 minutes.
let warmTimer;
let warmCount = 0;
async function warmRest() {
  const t0 = Date.now();
  try {
    await client.rest.get(Routes.gateway(), { auth: false });
    const ms = Date.now() - t0;
    if (ms > 1500) console.warn(`[net] slow REST keep-warm: ${ms}ms (gateway ping ${client.ws.ping}ms)`);
    else if (warmCount % 8 === 0) console.log(`[net] REST ${ms}ms, gateway ping ${client.ws.ping}ms`);
  } catch (e) {
    console.warn(`[net] REST keep-warm failed after ${Date.now() - t0}ms: ${e?.message || e}`);
  }
  warmCount++;
}

let timer;
let salesTimer;
let bugsTimer;
let antinuke = { stop() {} };
let xWatcher = { stop() {} };
client.once(Events.ClientReady, async (c) => {
  console.log(`[discord] logged in as ${c.user.tag}`);
  warmRest();
  warmTimer = setInterval(warmRest, 40_000);
  await sweep(true);                                     // on-startup sweep (catches anything missed while offline)
  timer = setInterval(() => sweep(true), config.sweepIntervalMinutes * 60 * 1000);
  try { packWatch.start(); } catch (e) { console.error('[updates] pack watch failed to start:', e); }
  try { digest.start(); } catch (e) { console.error('[updates] digest scheduler failed to start:', e); }
  try { staffPackWatch.start(); } catch (e) { console.error('[staff-updates] pack watch failed to start:', e); }
  try { staffFreePackWatch.start(); } catch (e) { console.error('[staff-updates] free pack watch failed to start:', e); }
  try { antinuke = startAntiNuke({ client, config, db, Events, onReport: (r) => commandLog.antinuke(r) }); } catch (e) { console.error('[antinuke] failed to start:', e); }
  if (config.xAnnounce.enabled) {
    const xa = config.xAnnounce;
    const source = xa.bearer ? () => fetchXApi(xa.handle, { bearer: xa.bearer, db }) : () => withRetry(() => fetchFx(xa.handle));
    const post = async (url) => {
      const g = await client.guilds.fetch(config.guildId);
      const ch = (xa.channelId && g.channels.cache.get(xa.channelId)) || g.channels.cache.find((x) => x.isTextBased?.() && isNamed(x, 'announcements'));
      if (!ch) throw new Error('#announcements not found');
      return (await ch.send(announceMessage(url))).id;
    };
    xWatcher = createXWatcher({ db, handle: xa.handle, source, post, intervalMs: xa.intervalSec * 1000 }).start();
    console.log(`[x] watching @${xa.handle} via ${xa.bearer ? 'the X API (X_BEARER_TOKEN)' : 'FxTwitter (no key)'} every ${xa.intervalSec}s`);
  }
  sales.flush();                                         // anything queued while offline / a failed post
  salesTimer = setInterval(() => sales.flush(), 5 * 60 * 1000);
  bugs.flush();                                          // bug posts queued while offline / failed
  const purgeBugs = () => { try { const n = purgeOldBugs(db.raw); if (n) console.log(`[bugs] deleted ${n} report(s) older than 12 months`); } catch (e) { console.error('[bugs] purge failed', e.message); } };
  purgeBugs();
  let bugTicks = 0;
  bugsTimer = setInterval(() => { bugs.flush(); if (++bugTicks % 288 === 0) purgeBugs(); }, 5 * 60 * 1000);   // purge once a day
  commandLog.event(`bot started (pid ${process.pid}) · logged in as ${c.user.tag}`);
  announceDeploy({ db, root: process.cwd(), post: staffPost })
    .then((r) => { if (r.posted) console.log('[staff-updates] deploy posted'); })
    .catch((e) => console.error('[staff-updates] deploy post failed:', e?.message || e));
});

client.login(config.discordToken).catch((e) => {
  console.error('[discord] login failed:', e.message);
  if (/disallowed intents/i.test(e.message)) console.error('Enable "Server Members Intent" in the Developer Portal, or set MEMBER_JOIN_SYNC=false.');
  process.exit(1);
});

function shutdown(sig) {
  console.log(`[main] ${sig}, shutting down`);
  clearInterval(timer);
  clearInterval(warmTimer);
  clearInterval(salesTimer);
  clearInterval(bugsTimer);
  clearTimeout(bugFlushTimer);
  try { commandLog.stop(); } catch { /* */ }
  try { antinuke.stop(); } catch { /* shutting down */ }
  try { xWatcher.stop(); } catch { /* shutting down */ }
  try { packWatch.stop(); } catch { /* */ }
  try { digest.stop(); } catch { /* */ }
  server.close();
  client.destroy();
  db.close();
  setTimeout(() => process.exit(0), 500).unref();
}
process.on('SIGINT', () => shutdown('SIGINT'));
process.on('SIGTERM', () => shutdown('SIGTERM'));
process.on('unhandledRejection', (e) => console.error('[main] unhandled rejection:', e));
