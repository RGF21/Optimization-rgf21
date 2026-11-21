#!/usr/bin/env node
// Idempotent Discord server setup for "RGF21".
// Usage:  node scripts/setup-discord.js            (apply)
//         node scripts/setup-discord.js --dry-run  (print plan, change nothing)
// - Finds roles/categories/channels by name (incl. aliases) and edits them; never deletes (except the retired #help chat, replaced by tickets).
// - Bot embeds are tagged in the footer ("... • key") and edited in place on re-runs.
// - Never pings anyone (allowed_mentions: none) and never DMs.
import 'dotenv/config';
import fs from 'node:fs';
import { IDS as SUPPORT_IDS, openTicketComponents, CATEGORIES as TICKET_CATEGORIES, TICKET_CATEGORY_NAME, TICKET_LOG_CHANNEL } from '../src/tickets.js';
import { REFERRAL_BUTTON_ID } from '../src/referral.js';
import { STAFF_UPDATES_CHANNEL, KV_STAFF_CHANNEL } from '../src/staff-updates.js';
import { BUGS_CHANNEL, KV_BUGS_CHANNEL, BUGS_TOPIC } from '../src/bugs.js';
import { KV_COMMAND_LOG_CHANNEL } from '../src/command-log.js';
import { KV_RESET_CHANNEL } from '../src/reset-requests.js';
import { SALES_CHANNEL, KV_SALES_CHANNEL } from '../src/sales.js';
import { SECURITY_CHANNEL, KV_SECURITY_CHANNEL } from '../src/antinuke.js';
import { openDb } from '../src/db.js';
import { baseName } from '../src/channel-names.js';
import { FRESH_LINKS as L } from '../src/fresh-install-links.js';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const TOKEN = process.env.DISCORD_TOKEN;
const GUILD = process.env.DISCORD_GUILD_ID;
const PREMIUM_ROLE_ID = process.env.PREMIUM_ROLE_ID;
const CLIENT_ID = process.env.DISCORD_CLIENT_ID;
const DRY = process.argv.includes('--dry-run');
if (!TOKEN || !GUILD || !PREMIUM_ROLE_ID) { console.error('DISCORD_TOKEN, DISCORD_GUILD_ID and PREMIUM_ROLE_ID are required in .env'); process.exit(1); }

const SITE = 'https://rgf21.com';
const LOGO = 'https://bot.rgf21.com/rgf21-icon.png?v=2';   // RGF21 logo on a dark round-safe tile (256 px PNG)
const MARK = LOGO;   // footer/author icons use the same RGF21 logo
const CRIMSON = 0xE0192B;
const API = 'https://discord.com/api/v10';

// ---- permission bits ----
const P = Object.fromEntries(Object.entries({
  CreateInvite: 0, Kick: 1, Ban: 2, Administrator: 3, ManageChannels: 4, ManageGuild: 5, AddReactions: 6,
  ViewAuditLog: 7, Stream: 9, View: 10, Send: 11, ManageMessages: 13, Embed: 14, Attach: 15, History: 16,
  MentionEveryone: 17, Connect: 20, Speak: 21, Mute: 22, Deafen: 23, Move: 24, ManageNicknames: 27,
  ManageRoles: 28, ManageWebhooks: 29, UseAppCommands: 31, ManageThreads: 34, CreatePublicThreads: 35,
  CreatePrivateThreads: 36, SendInThreads: 38, Moderate: 40, CreateEvents: 44, ManageEvents: 45, PinMessages: 51,
}).map(([k, b]) => [k, 1n << BigInt(b)]));
const bits = (...names) => names.reduce((a, n) => a | P[n], 0n);

// No Administrator. Anti-nuke needs: View Audit Log (see who did what), Manage Roles (strip roles, restore roles),
// Manage Channels (restore / remove channels), Manage Webhooks (delete webhooks), Kick (rogue bots), Timeout (members whose
// roles can't be removed), Ban (only to undo a nuker's bans), Manage Server (revert settings), Manage Messages (@everyone spam).
const BOT_NEEDS = bits('ManageRoles', 'ManageChannels', 'ManageGuild', 'View', 'Send', 'Embed', 'ManageMessages',
  'History', 'AddReactions', 'CreateInvite', 'Attach', 'UseAppCommands', 'CreateEvents', 'ManageEvents', 'PinMessages',
  'ViewAuditLog', 'Kick', 'Ban', 'Moderate', 'ManageWebhooks',
  'MentionEveryone');   // only for the X post announcements in #announcements (src/x-announce.js)
const MOD_PERMS = bits('Kick', 'Ban', 'Moderate', 'ManageMessages', 'ManageThreads', 'ManageNicknames', 'ViewAuditLog',
  'Mute', 'Deafen', 'Move');
const permUrl = () => `https://discord.com/oauth2/authorize?client_id=${CLIENT_ID}&scope=bot+applications.commands&permissions=${BOT_NEEDS}&guild_id=${GUILD}&disable_guild_select=true`;

// ---- tiny REST client with rate-limit handling ----
async function api(method, path, body, reason = 'RGF21 server setup') {
  if (DRY && method !== 'GET') { console.log(`[dry-run] ${method} ${path}`); return Array.isArray(body) ? [] : { id: `dry-${Math.random().toString(36).slice(2)}`, position: 0, permissions: '0', color: 0, hoist: false, permission_overwrites: [], ...(body || {}) }; }
  for (let attempt = 0; attempt < 5; attempt++) {
    let r;
    try { r = await fetch(API + path, {
      method,
      headers: { Authorization: `Bot ${TOKEN}`, 'Content-Type': 'application/json', 'X-Audit-Log-Reason': encodeURIComponent(reason) },
      body: body === undefined ? undefined : JSON.stringify(body),
    }); } catch (e) { if (attempt === 4) throw e; await new Promise((s) => setTimeout(s, 2000 * (attempt + 1))); continue; }
    if (r.status === 429) { const j = await r.json(); await new Promise((s) => setTimeout(s, (j.retry_after || 1) * 1000 + 100)); continue; }
    if (r.status === 204) return {};
    const j = await r.json().catch(() => ({}));
    if (!r.ok) throw new Error(`${method} ${path} -> ${r.status} ${JSON.stringify(j)} body=${JSON.stringify(body)}`);
    return j;
  }
  throw new Error(`${method} ${path} rate limited too often`);
}
const log = (...a) => console.log(...a);
const norm = (s) => s.toLowerCase().replace(/[^a-z0-9]+/g, '');

// ---- content ----
const footer = (key) => ({ text: `RGF21 • ${key}`, icon_url: MARK });
// Posts made before the RGF21 rename carry the old footer; treat them as ours so they get edited, not duplicated.
const sameTag = (text, tag) => text === tag || text === String(tag).replace(/^RGF21 • /, 'cali tweaks • ');
const linkBtn = (label, url) => ({ type: 2, style: 5, label, url });
const row = (...btns) => ({ type: 1, components: btns });

function embeds(ch) {
  const c = (k) => (ch[k] ? `<#${ch[k].id}>` : `#${k}`);
  const ticketHelp = ch['open-a-ticket']?.id
    ? `https://discord.com/channels/${GUILD}/${ch['open-a-ticket'].id}`
    : L.ticketHelp;
  return {
    welcome: {
      embeds: [{
        color: CRIMSON, thumbnail: { url: LOGO }, footer: footer('welcome'),
        title: 'Welcome to RGF21',
        description: '**RGF21** is a Windows tweaking app that tunes your PC for gaming and performance: **197 tweaks** for '
          + 'performance, latency, privacy and cleanup (44 of them free). A restore point is made before changes are applied, so you can always go back.\n\n'
          + '**Premium** unlocks the advanced tweak packs from **$10 / month** (or $25 / 3 months, $75 / year). They are delivered from our server to your linked PC.',
        fields: [
          { name: 'Download', value: `[RGF21.exe](${SITE}/download) - updates itself every time it opens.`, inline: false },
          { name: 'Website', value: `[rgf21.com](${SITE})`, inline: true },
          { name: 'Buy Premium', value: `[rgf21.com/#pricing](${SITE}/#pricing) or \`/premium\` in ${c('buy-premium')}`, inline: true },
          { name: 'Start here', value: `**Read ${c('rules')} and click ✅ Accept rules** to unlock the rest of the server. Then check ${c('faq')}, or open a ticket in ${c('open-a-ticket')} (including **Report a bug**).`, inline: false },
          { name: 'Where to go', value: [
            `📢 ${c('announcements')} and 🆕 ${c('updates')} - news and the daily update summary (20:00 Luxembourg time)`,
            `💎 ${c('buy-premium')} and 🤝 ${c('refer-a-friend')} - Premium plans, your referral link and stats`,
            `💬 ${c('general')}, 📸 ${c('showcase')}, 💡 ${c('suggestions')}, ⭐ ${c('vouches')} - community`,
            `🎫 ${c('open-a-ticket')}, ❓ ${c('faq')} and 🖥️ ${c('fresh-install')} - help and the beginner Windows setup guide`,
          ].join('\n'), inline: false },
        ],
      }],
      components: [row(linkBtn('Download', `${SITE}/download`), linkBtn('Website', SITE), linkBtn('Buy Premium', `${SITE}/#pricing`))],
    },
    rules: {
      embeds: [{
        color: CRIMSON, thumbnail: { url: LOGO }, footer: footer('rules'),
        title: 'Server rules',
        description: [
          '**1. Be respectful.** No harassment, hate speech, slurs or personal attacks.',
          '**2. No piracy or Premium sharing.** Don\'t share, resell or leak Premium tweaks, accounts or files.',
          '**3. No cracked or modified builds.** Only download RGF21 from rgf21.com. Posting cracks or edited builds gets you banned.',
          `**4. Support goes in a ticket in ${c('open-a-ticket')}.** For bugs, use the **Report a bug** button there — you get a private ticket only you and staff can see. Private problems (payments, your account) also go in a ticket. Don't DM staff for support.`,
          '**5. English only**, so everyone (and the staff) can follow along.',
          '**6. No spam or advertising.** No self-promo, invite links, referral links or mass pings.',
          '**7. Follow Discord\'s [Terms of Service](https://discord.com/terms) and [Community Guidelines](https://discord.com/guidelines).**',
          '**8. Staff have the final say.** If a mod asks you to stop, stop.',
        ].join('\n\n'),
        fields: [
          { name: 'Use at your own risk', value: `RGF21 changes Windows and game settings: use it at your own risk (restore point and undo built in, no warranty, it never touches anti-cheat). [Details](${SITE}/terms#risk)` },
          { name: 'Terms and policies', value: `Using RGF21 and Premium is covered by our [Terms of Service](${SITE}/terms), [Privacy Policy](${SITE}/privacy) and [Refund Policy](${SITE}/refund).` },
          { name: 'Get access', value: 'Click **✅ Accept rules** below. By clicking it you agree to these rules and you unlock the rest of the server. Breaking them can get you muted, kicked or banned.' },
        ],
      }],
      components: [row({ type: 2, style: 3, label: 'Accept rules', emoji: { name: '✅' }, custom_id: SUPPORT_IDS.accept })],
    },
    vouches: {
      embeds: [{
        color: CRIMSON, thumbnail: { url: LOGO }, footer: footer('vouches'),
        title: 'Vouches',
        description: 'Tried RGF21? Tell others how it went.',
        fields: [
          { name: 'Be honest', value: 'Good or bad, real experiences only: your PC, what you changed and what you noticed. No fake or paid vouches.' },
          { name: 'Screenshots welcome', value: 'Before/after FPS, latency or benchmark screenshots are great. No links, invites or @mentions.' },
          { name: 'Need help instead?', value: `Open a private ticket in ${c('open-a-ticket')}.` },
        ],
      }],
    },
    'open-a-ticket': {
      embeds: [{
        color: CRIMSON, thumbnail: { url: LOGO }, footer: footer('tickets'),
        title: 'Open a support ticket',
        description: 'Need private help from the staff? Pick a category below, fill in the short form, and you get a private channel that only you and the staff can see.\n\n'
          + Object.values(TICKET_CATEGORIES).map((t) => `${t.emoji} **${t.label}** - ${t.hint}`).join('\n')
          + `\n\nYou can have **1 open ticket** at a time.`,
      }],
      components: openTicketComponents().map((r) => r.toJSON()),
    },
    faq: {
      embeds: [{
        color: CRIMSON, thumbnail: { url: LOGO }, footer: footer('faq'),
        title: 'Frequently asked questions',
        fields: [
          { name: 'How do I install it?', value: `Download **RGF21.exe** from [rgf21.com/download](${SITE}/download) and run it. It checks for updates every time it opens, installs the newest version, and adds Start Menu and Desktop shortcuts.` },
          { name: 'Windows says "Windows protected your PC"', value: 'The app isn\'t code-signed yet, so SmartScreen warns about it. Click **More info**, then **Run anyway**. Only download from rgf21.com.' },
          { name: 'Can I undo tweaks?', value: 'Yes. A Windows restore point is made before changes are applied, and switches can be turned off again. Premium tweaks can be reverted with **Undo Premium changes**, even after Premium ends.' },
          { name: 'Is the benchmark free?', value: 'Yes. Since 4.3.3 the **Benchmark** page is free for everyone: run it before and after applying tweaks to see the difference (responsiveness score and in-game FPS capture).' },
          { name: 'How much is Premium?', value: `**$10 / month, $25 / 3 months or $75 / year** (3 months works out to $8.33/mo, yearly to $6.25/mo). Every plan has every feature. Each payment adds **31, 92 or 366 days** on top of any time you have left. Buy on [the website](${SITE}/#pricing) or with \`/premium\`. Check your days left with \`/status\`.` },
          { name: 'How do referrals work?', value: `Get your personal link in ${c('refer-a-friend')} or with \`/referral\`. A new customer gets **10% off** their first payment on any plan ($9, $22.50 or $67.50). You get **30 days of Premium free** when your first referred friend buys (one reward per account).` },
          { name: 'Can I use Premium on more than one PC?', value: `No. Premium is linked to the first PC you sign in on. If you get a new PC, use \`/resetpc\` to ask staff to move it (you get a DM when it's approved). Stuck? Ask in ${c('premium-support')}.` },
          { name: 'How do I cancel?', value: `Use \`/manage\` in Discord or **Manage billing** on your [account page](${SITE}). Premium stays active until your days run out.` },
          { name: 'How do I get help from staff?', value: `Open a private ticket in ${c('open-a-ticket')}. For bugs, use the **Report a bug** button there — only you and staff will see it.` },
          { name: 'Can I get a refund?', value: `Yes, within **14 days** of a payment if you haven't used Premium yet, it didn't work because of a problem we couldn't fix, or you were charged by mistake. Open a ticket in ${c('open-a-ticket')}. Details: [Refund Policy](${SITE}/refund). Also see our [Terms](${SITE}/terms) and [Privacy Policy](${SITE}/privacy).` },
          { name: 'Is it safe? Can it get me banned?', value: `RGF21 only changes Windows and game settings, never anti-cheat or game files, and makes a restore point first, but you use it at your own risk (no warranty). [Terms: use at your own risk](${SITE}/terms#risk)` },
          { name: 'Do Premium tweaks need internet?', value: 'Yes. Premium tweaks are sent from our server when you apply them, so you need to be online and signed in with Discord.' },
        ],
      }],
    },
    announcements: {
      embeds: [{
        color: CRIMSON, thumbnail: { url: LOGO }, footer: footer('launch-4.1'),
        title: 'RGF21 4.1 is out',
        description: [
          '**Premium now runs from our server.** Premium tweaks are only sent to active subscribers on their linked PC.',
          `**New website: [rgf21.com](${SITE}).** Sign in with Discord to buy Premium, see your days left, manage billing and download the app.`,
          '**New RGF21.exe.** It checks for updates every time it opens, verifies them and installs them. If you already use the exe, you get 4.1 automatically.',
          '**Premium is tied to your Discord account and one PC.** License keys no longer unlock Premium. Use `/resetpc` to ask staff to move it to a new PC.',
          '**Premium tweaks need an internet connection** to apply. **Undo Premium changes** works any time.',
        ].join('\n\n'),
      }],
      components: [row(linkBtn('Download', `${SITE}/download`), linkBtn('Buy Premium', `${SITE}/#pricing`))],
    },
    'buy-premium': {
      embeds: [{
        color: CRIMSON, thumbnail: { url: LOGO }, footer: footer('buy-premium'),
        title: 'Get RGF21 Premium',
        description: '**Monthly $10 · 3 months $25 · Yearly $75.** 3 months works out to **$8.33/mo** (save 17%), yearly to **$6.25/mo** (save 37%). Each payment adds 31, 92 or 366 days to your account, stacked on any time you have left. '
          + 'You get the Premium role, the Premium channels and all Premium tweak packs in the app.',
        fields: [
          { name: 'Buy on the website', value: `Click **Buy Premium** below, sign in with Discord and pay with Stripe.` },
          { name: 'Before you pay', value: `Premium starts right away, so you agree that your EU 14-day withdrawal right ends once Premium is unlocked. You can still get a refund in the cases in our [Refund Policy](${SITE}/refund). [Terms](${SITE}/terms) · [Privacy](${SITE}/privacy)` },
          { name: 'Or use a command here', value: [
            '`/premium` - get a checkout link',
            '`/status` - see when your Premium expires',
            '`/resetpc` - ask staff to move Premium to another PC',
            '`/manage` - cancel, update your card or get invoices',
            '`/referral` - your referral link and stats',
          ].join('\n') },
          { name: 'Refer a friend', value: `Share your link from ${c('refer-a-friend')} or with \`/referral\`. Friends get **10% off** their first payment on any plan, and you get **30 days of Premium free** for your first friend who buys.` },
        ],
      }],
      components: [row(linkBtn('Buy Premium', `${SITE}/#pricing`), linkBtn('Website', SITE))],
    },
    'refer-a-friend': {
      embeds: [{
        color: CRIMSON, thumbnail: { url: LOGO }, footer: footer('referral'),
        title: 'Refer a friend',
        description: [
          'Share your personal link. When a new customer buys Premium with it, you both benefit.',
          '',
          '**1.** Click **Get my referral link** below (or type `/referral`).',
          '**2.** Send the link to a friend who has never bought Premium.',
          '**3.** They get **10% off** their first payment on any plan ($9, $22.50 or $67.50).',
          '**4.** You get **30 days of Premium free** when your first referred friend buys — one reward per account.',
          '',
          "Later friends still get 10% off, but you don't get more free days.",
        ].join('\n'),
      }],
      components: [row(
        { type: 2, style: 1, label: 'Get my referral link', custom_id: REFERRAL_BUTTON_ID },
        linkBtn('Open your account', `${SITE}/account`),
      )],
    },
    'fresh-install': {
      embeds: [{
        color: CRIMSON, thumbnail: { url: LOGO }, footer: footer('fresh-install'),
        title: 'Fresh Windows install',
        description: [
          '⚠️ **This erases the Windows drive.** Back up your files to another drive or the cloud first.',
          '',
          'Custom or modified Windows builds are **not recommended** — they often change or remove things official Windows expects.',
          '',
          '**1. Download the official Media Creation Tool**',
          'Use **Windows 11** unless you have a reason to stay on Windows 10. You need a USB stick of **8 GB or more** (it will be erased).',
          '',
          '**2. Make the USB**',
          'Run the tool, accept the terms, and choose **Create installation media** and **USB flash drive**.',
          '',
          '**3. Boot from the USB**',
          'Shut the PC down, leave the stick plugged in, turn it on, and immediately press the boot-menu key (often **F12**, **F10**, **Esc** or **Delete**). Pick the USB.',
          '',
          '**4. Clean install**',
          'Follow Microsoft’s official steps. Delete the old partitions **only on the disk Windows was on** (usually Disk 0). Do not touch other disks.',
          '',
          '**5. Run Windows Update**',
          'When setup has finished, connect to the internet, open **Windows Update**, install everything it offers, and restart if it asks.',
          '',
          `Then [download RGF21](${SITE}/install).`,
        ].join('\n'),
      }],
      components: [
        row(linkBtn('Windows 11 USB', L.win11), linkBtn('Windows 10 USB', L.win10), linkBtn('Download RGF21', `${SITE}/install`), linkBtn('Get help', ticketHelp)),
      ],
    },
  };
}

// ---- layout ----
// access: public | readonly | buy | premium | premiumReadonly | staff | keep (leave Rafael's overwrites untouched)
// Channels show an emoji prefix ("👋・welcome"); the code finds them by the plain name (src/channel-names.js).
// topic: always set, but a topic Rafael typed by hand is kept (only empty topics or ones this script wrote before are replaced).
// slowmode: seconds; 0 = off (support channels), undefined = leave as is.
const SEP = '・';
const LAYOUT = [
  { name: 'INFO', aliases: ['information', 'start here'], access: 'readonly', channels: [
    { name: 'welcome', emoji: '👋', access: 'readonly', slowmode: 0, topic: 'Start here: what RGF21 is, where to download it and how to unlock the server (accept the rules in #rules).' },
    { name: 'rules', emoji: '📜', access: 'readonly', slowmode: 0, topic: 'Server rules. Read them and click "Accept rules" to unlock the rest of the server.' },
    { name: 'announcements', emoji: '📢', aliases: ['announcement', 'news'], access: 'memberReadonly', slowmode: 0, topic: 'Official RGF21 news: big releases, events and offers. Read-only.' },
    { name: 'updates', emoji: '🆕', aliases: ['changelog', 'change-log', 'releases'], access: 'memberReadonly', slowmode: 0, topic: 'Daily summary of RGF21 updates (new app versions and Premium tweak changes), posted at 20:00 (Luxembourg time). Read-only.' },
  ] },
  { name: 'GET PREMIUM', aliases: ['bot', 'bots', 'store', 'shop'], access: 'memberReadonly', channels: [
    { name: 'buy-premium', emoji: '💎', aliases: ['premium', 'buy'], access: 'memberBuy', slowmode: 0, topic: 'Get Premium: $10/month, $25/3 months or $75/year at rgf21.com or with /premium. Also /status, /resetpc, /manage and /referral.' },
    { name: 'refer-a-friend', emoji: '🤝', aliases: ['referral', 'refer', 'referrals', 'refer-friend'], access: 'memberReadonly', slowmode: 0, topic: 'Your referral link and stats (/referral): friends get 10% off their first payment, you get 30 days of Premium free (once).' },
  ] },
  { name: 'COMMUNITY', aliases: ['text channels'], access: 'member', channels: [
    { name: 'general', emoji: '💬', access: 'member', slowmode: 3, topic: 'General chat about RGF21, PC performance and gaming. English only. For help, open a ticket in #open-a-ticket.' },
    { name: 'showcase', emoji: '📸', aliases: ['benchmarks', 'benchmark', 'results'], access: 'memberReadonly', slowmode: 0, topic: 'RGF21 screenshots and what each page of the app does. Read-only.' },
    { name: 'suggestions', emoji: '💡', aliases: ['suggestion', 'ideas'], access: 'member', slowmode: 30, topic: 'Ideas for new tweaks and features. One idea per message; react to vote.' },
    // One vouch per member per 24 h: slowmode covers 6 h, src/vouches.js enforces the full day (deletes extras, DMs the time left).
    { name: 'vouches', emoji: '⭐', aliases: ['vouch', 'reviews', 'feedback'], access: 'vouches', slowmode: 21600, topic: 'One vouch per day: honest feedback about RGF21. Screenshots welcome, no links or @mentions.' },
  ] },
  { name: 'SUPPORT', aliases: [], access: 'member', channels: [
    { name: 'open-a-ticket', emoji: '🎫', aliases: ['tickets', 'create-ticket'], access: 'memberReadonly', slowmode: 0, topic: 'Private help from staff: pick Support, Premium / Billing, Report a bug or Other to open a private ticket.' },
    { name: 'faq', emoji: '❓', access: 'memberReadonly', slowmode: 0, topic: 'Answers to the most common questions: install, undo, Premium plans, referrals, PC changes, refunds.' },
  ] },
  // Ticket channels (ticket-<user>-<n>) are created here by the bot with their own overwrites; setup never touches them.
  { name: TICKET_CATEGORY_NAME, aliases: [], access: 'tickets', channels: [] },
  { name: 'PREMIUM LOUNGE', aliases: ['premium'], access: 'premium', channels: [
    // Read-only guide in this category, but guideReadonly lets every Member (free and Premium) view it.
    // Re-runs keep parent_id and these overwrites, so it is not locked to Premium-only.
    { name: 'fresh-install', emoji: '🖥️', aliases: ['clean-install', 'setup-guide', 'windows-guide', 'fresh-windows'], access: 'guideReadonly', slowmode: 0, topic: 'Official Windows reinstall: Media Creation Tool, USB, clean install, then Windows Update. Custom Windows builds are not recommended.' },
    { name: 'premium-chat', emoji: '🔥', access: 'premium', slowmode: 3, topic: 'Chat for Premium members: settings, results and early feedback.' },
    { name: 'premium-support', emoji: '🛟', access: 'premium', slowmode: 0, topic: 'Priority help for Premium members. Account or payment problems: open a ticket in #open-a-ticket.' },
    { name: 'premium-announcements', emoji: '📣', access: 'premiumReadonly', slowmode: 0, topic: 'News for Premium members: new Premium tweaks and changes. Read-only.' },
  ] },
  // Rafael's voice channels stay here; untouched (non-customised) ones get the Member gate too, see below.
  { name: 'VOICE', aliases: ['voice channels'], access: 'member', gateVoiceChildren: true, channels: [] },
  { name: 'STAFF', aliases: ['staff logs', 'logs'], access: 'staff', channels: [
    // Rafael's webhook log channels: moved here so only staff can read them (webhooks keep posting).
    { name: 'login-user', emoji: '🔑', access: 'staff', existingOnly: true, topic: 'App sign-in log (webhook). Staff only.' },
    { name: 'pc-information', emoji: '🖥️', access: 'staff', existingOnly: true, topic: 'PC information log (webhook). Staff only.' },
    { name: STAFF_UPDATES_CHANNEL, emoji: '🛠️', access: 'staffReadonly', slowmode: 0, topic: 'Every change, right away and in full: app releases (notes, hashes, launcher), exact Premium pack changes and server deploys. Read-only; posted by the bot.' },
    { name: SALES_CHANNEL, emoji: '💰', access: 'staffReadonly', slowmode: 0, topic: 'Every Premium purchase, renewal, refund and cancellation, right away (one post per Stripe event). No card or email details. Read-only; posted by the bot.' },
    { name: BUGS_CHANNEL, emoji: '🐞', access: 'staffReadonly', slowmode: 0, topic: BUGS_TOPIC },
    { name: SECURITY_CHANNEL, emoji: '🛡️', access: 'staffReadonly', slowmode: 0, topic: 'Anti-nuke alerts: who hit a limit, what the bot removed and what it restored. Read-only; posted by the bot.' },
    { name: TICKET_LOG_CHANNEL, emoji: '🧾', access: 'staff', slowmode: 0, topic: 'Closed ticket transcripts and ticket notes (posted by the bot). Staff only.' },
  ] },
];
// Topics this script set in earlier versions: replaced by the new ones (anything else is Rafael's and kept).
const OLD_TOPICS = new Set([
  'Welcome to RGF21 - start here.', 'Server rules. Read them before chatting.', 'Official RGF21 announcements.', 'Changelog for every RGF21 release.',
  'Show your FPS, latency and benchmark results before/after RGF21.', 'RGF21 screenshots and what each page does. Read-only.',
  'Ideas for new tweaks and features.', 'Private help from staff: pick a category to open a ticket.',
  'Private help from staff: pick a category, or Report a bug, to open a private ticket.', 'Frequently asked questions.',
  'Chat for Premium members.', 'Priority support for Premium members.', 'News for Premium members.',
  'Buy Premium with /premium or at rgf21.com. Also /status, /resetpc, /manage.',
  'Buy Premium with /premium or at rgf21.com. Also /status, /resetpc, /manage, /referral.',
  'Share your link: friends get 10% off their first month, you get 30 days of Premium free (once). Use the button or /referral.',
  'Share your link: friends get 10% off their first payment, you get 30 days of Premium free (once). Use the button or /referral.',
  'Closed ticket transcripts (posted by the bot).',
  'Beginner guide: official clean install of Windows, official drivers, then RGF21. Custom OS ISOs are not recommended. A short explanation and an official link button for every step.',
  'Beginner guide: clean install Windows, official drivers, then RGF21. A short explanation and an official link button for every step.',
]);
const label = (spec) => (spec.emoji ? `${spec.emoji}${SEP}${spec.name}` : spec.name);
const POSTS = ['welcome', 'rules', 'faq', 'announcements', 'buy-premium', 'refer-a-friend', 'open-a-ticket', 'vouches', 'fresh-install'];

// ---- main ----
const [guild, roles0, channels0, me] = await Promise.all([
  api('GET', `/guilds/${GUILD}`), api('GET', `/guilds/${GUILD}/roles`), api('GET', `/guilds/${GUILD}/channels`), api('GET', '/users/@me'),
]);
const botMember = await api('GET', `/guilds/${GUILD}/members/${me.id}`);
let roles = roles0;
const roleById = (id) => roles.find((r) => r.id === id);
const everyone = roleById(GUILD);

function botPerms() {
  let p = BigInt(everyone.permissions);
  for (const id of botMember.roles) { const r = roleById(id); if (r) p |= BigInt(r.permissions); }
  return p;
}
{
  const p = botPerms();
  const isAdmin = (p & P.Administrator) !== 0n;
  if (!isAdmin && (p & bits('ManageChannels', 'ManageRoles')) !== bits('ManageChannels', 'ManageRoles')) {
    console.error('The bot is missing Manage Channels and/or Manage Roles.');
    console.error('Ask the server owner to open this link and authorize:\n' + permUrl());
    process.exit(2);
  }
}

// Report rights the bot is missing (anti-nuke, pins, events...). The fix is the authorize link at the end.
{
  const p = botPerms();
  const missing = (p & P.Administrator) ? [] : Object.keys(P).filter((k) => (BOT_NEEDS & P[k]) && !(p & P[k]));
  log(missing.length ? `MISSING bot permissions: ${missing.join(', ')} - re-authorize with the link at the end` : 'bot permissions: all present');
}
// Backup (first run keeps /root/discord-layout-before.json; later runs write a timestamped copy)
{
  const backup = { takenAt: new Date().toISOString(), guild: { id: guild.id, name: guild.name, verification_level: guild.verification_level, features: guild.features }, roles: roles0, channels: channels0 };
  const dir = process.env.SETUP_BACKUP_DIR || (fs.existsSync('/root') && process.getuid?.() === 0 ? '/root' : './data');
  const first = `${dir}/discord-layout-before.json`;
  const file = fs.existsSync(first) ? `${dir}/discord-layout-${Date.now()}.json` : first;
  if (!DRY) fs.writeFileSync(file, JSON.stringify(backup, null, 2));
  log('backup ->', file);
}

// Roles
const botTop = Math.max(...botMember.roles.map((id) => roleById(id)?.position ?? 0));
async function ensureRole(name, want, aliases = []) {
  const names = [name, ...aliases].map(norm);
  let r = roles.find((x) => !x.managed && names.includes(norm(x.name)));
  if (!r) {
    r = await api('POST', `/guilds/${GUILD}/roles`, { name, ...want, permissions: String(want.permissions ?? 0n) });
    roles.push(r); log('role created:', name);
    return r;
  }
  return patchRole(r, want);
}
async function patchRole(r, want) {
  const diff = {};
  if (want.permissions !== undefined && BigInt(r.permissions) !== want.permissions) diff.permissions = String(want.permissions);
  if (want.color !== undefined && r.color !== want.color) diff.color = want.color;
  if (want.hoist !== undefined && r.hoist !== want.hoist) diff.hoist = want.hoist;
  if (want.mentionable !== undefined && r.mentionable !== want.mentionable) diff.mentionable = want.mentionable;
  if (!Object.keys(diff).length) return r;
  if (r.position >= botTop) { log(`role "${r.name}" is above the bot - skipped`, diff); return r; }
  try {
    const n = { ...r, ...(await api('PATCH', `/guilds/${GUILD}/roles/${r.id}`, diff)), id: r.id };
    roles = roles.map((x) => (x.id === r.id ? n : x)); log('role updated:', r.name, Object.keys(diff).join(','));
    return n;
  } catch (e) { log(`role "${r.name}" not updated: ${e.message}`); return r; }
}

// Role style: Admin gold, Moderator blurple (mentionable: the ticket bot pings it), Premium crimson and hoisted (the highlight),
// Member plain and not hoisted (so the list reads Admin / Moderator / Premium / Online). Nobody else is mentionable.
const adminRole = await ensureRole('Admin', { permissions: P.Administrator, color: 0xF1C40F, hoist: true, mentionable: false }, ['Administrator', 'Owner']);
// mentionable: the ticket bot pings @Moderator in new tickets (the bot has no "Mention all roles" right)
const modRole = await ensureRole('Moderator', { permissions: MOD_PERMS, color: 0x5865F2, hoist: true, mentionable: true }, ['Mod', 'Staff']);
const botRole = await ensureRole('Bot Access', { permissions: BOT_NEEDS }, []);
// Give the bot its "Bot Access" role (so it keeps channel rights without Administrator)
if (!botMember.roles.includes(botRole.id)) { await api('PUT', `/guilds/${GUILD}/members/${me.id}/roles/${botRole.id}`); botMember.roles.push(botRole.id); log('bot given Bot Access'); }
// Premium: crimson + hoisted, and NO elevated permissions (it previously had Administrator, which every buyer would get).
const premiumRole = await patchRole(roleById(PREMIUM_ROLE_ID), { color: CRIMSON, hoist: true, mentionable: false, permissions: 0n });
const memberRole = await ensureRole('Member', { permissions: 0n, color: 0, hoist: false, mentionable: false }, ['Members']);
// @everyone: keep Rafael's defaults but don't let anyone ping @everyone/@here
if ((BigInt(everyone.permissions) & P.MentionEveryone) !== 0n) await patchRole(everyone, { permissions: BigInt(everyone.permissions) & ~P.MentionEveryone });


// Order (bottom -> top), all below the bot's managed role: Member, Premium, Bot Access, Moderator, Admin
{
  if (!DRY) roles = await api('GET', `/guilds/${GUILD}/roles`);
  const order = [memberRole, premiumRole, botRole, modRole, adminRole].map((r) => roleById(r.id)).filter(Boolean);
  // Must hold: Member < Premium < Moderator < Admin, and Bot Access above Premium (it may also sit above Admin).
  const pos = (r) => roleById(r.id)?.position ?? -1;
  const okNow = pos(memberRole) < pos(premiumRole) && pos(premiumRole) < pos(modRole) && pos(modRole) < pos(adminRole) && pos(botRole) > pos(premiumRole);
  if (!okNow) {
    // A non-admin bot can't move a role that has permissions it lacks (Admin), so only move the rest.
    const botIsAdmin = (botPerms() & P.Administrator) !== 0n;
    const movable = order.filter((r) => r.position < botTop && (botIsAdmin || (BigInt(r.permissions) & ~botPerms()) === 0n));
    // Discord only lets the bot place roles strictly below its own top role, so with no free slots the owner has to drag them.
    if (movable.length === order.length && movable.length < botTop) {
      await api('PATCH', `/guilds/${GUILD}/roles`, movable.map((r, i) => ({ id: r.id, position: i + 1 }))).catch((e) => log('role order not changed:', e.message));
      log('role order set (bottom->top):', movable.map((r) => r.name).join(' < '));
    } else {
      log('NOTE: role order needs the owner. In Server Settings > Roles drag them to (top->bottom): RGF21 (bot), Admin, Moderator, Bot Access, Premium, Member.');
    }
  }
}

// Member role for existing humans
{
  let after = '0';
  for (;;) {
    const page = await api('GET', `/guilds/${GUILD}/members?limit=1000&after=${after}`).catch(() => []);
    if (!Array.isArray(page) || !page.length) break;
    for (const m of page) if (!m.user.bot && !m.roles.includes(memberRole.id)) { await api('PUT', `/guilds/${GUILD}/members/${m.user.id}/roles/${memberRole.id}`); log('Member ->', m.user.username); }
    if (page.length < 1000) break; after = page[page.length - 1].user.id;
  }
}

// Permission overwrites
const ow = (id, type, allow = 0n, deny = 0n) => ({ id, type, allow: String(allow), deny: String(deny) });
const STAFF_SEND = bits('View', 'Send', 'Embed', 'Attach', 'History', 'SendInThreads');
// The bot keeps every right it denies to others (threads, app commands), otherwise Discord
// refuses to let a non-admin bot write those overwrites.
const BOT_OW = ow(me.id, 1, bits('View', 'Send', 'Embed', 'Attach', 'History', 'ManageMessages', 'AddReactions',
  'SendInThreads', 'CreatePublicThreads', 'CreatePrivateThreads', 'UseAppCommands', 'ManageChannels'));
const BOT_ROLE_OW = ow(botRole.id, 0, bits('View', 'Send', 'Embed', 'Attach', 'History', 'ManageMessages', 'AddReactions',
  'SendInThreads', 'CreatePublicThreads', 'CreatePrivateThreads', 'UseAppCommands', 'ManageChannels'));
const NO_WRITE = bits('Send', 'SendInThreads', 'CreatePublicThreads', 'CreatePrivateThreads');
function overwrites(access) {
  const mod = ow(modRole.id, 0, STAFF_SEND), admin = ow(adminRole.id, 0, STAFF_SEND);
  const mem = memberRole.id;
  switch (access) {
    case 'public': return [];
    // Rules gate: @everyone only sees #welcome and #rules (read-only). "Member" (Accept rules button) sees the rest.
    case 'readonly': return [ow(GUILD, 0, 0n, NO_WRITE), mod, admin, BOT_ROLE_OW, BOT_OW];
    case 'member': return [ow(GUILD, 0, 0n, P.View), ow(mem, 0, P.View), mod, admin, BOT_ROLE_OW, BOT_OW];
    case 'memberReadonly': return [ow(GUILD, 0, 0n, P.View | NO_WRITE), ow(mem, 0, bits('View', 'History', 'AddReactions'), NO_WRITE), mod, admin, BOT_ROLE_OW, BOT_OW];
    case 'memberBuy': return [ow(GUILD, 0, 0n, P.View | NO_WRITE), ow(mem, 0, bits('View', 'UseAppCommands', 'History'), NO_WRITE), mod, admin, BOT_ROLE_OW, BOT_OW];
    case 'premium': return [ow(GUILD, 0, 0n, P.View), ow(premiumRole.id, 0, bits('View', 'Send', 'Embed', 'Attach', 'History', 'AddReactions')), mod, admin, BOT_ROLE_OW, BOT_OW];
    case 'premiumReadonly': return [ow(GUILD, 0, 0n, P.View | NO_WRITE), ow(premiumRole.id, 0, bits('View', 'History', 'AddReactions'), NO_WRITE), mod, admin, BOT_ROLE_OW, BOT_OW];
    // #fresh-install lives in PREMIUM LOUNGE (Premium-only category) but every Member can still read it,
    // including free users. @everyone is denied View so the rules gate still applies; nobody can send.
    case 'guideReadonly': return [ow(GUILD, 0, 0n, P.View | NO_WRITE), ow(mem, 0, bits('View', 'History', 'AddReactions'), NO_WRITE), ow(premiumRole.id, 0, bits('View', 'History', 'AddReactions'), NO_WRITE), mod, admin, BOT_ROLE_OW, BOT_OW];
    case 'staff': return [ow(GUILD, 0, 0n, P.View), mod, admin, BOT_ROLE_OW, BOT_OW];
    // Staff can read (and react), only the bot posts.
    case 'staffReadonly': return [ow(GUILD, 0, 0n, P.View | NO_WRITE), ow(modRole.id, 0, bits('View', 'History', 'AddReactions'), NO_WRITE),
      ow(adminRole.id, 0, bits('View', 'History', 'AddReactions'), NO_WRITE), BOT_ROLE_OW, BOT_OW];
    // #vouches: members post text + images (no threads, links/embeds or @everyone). The bot role gets Manage Messages
    // here (its managed role lacks it server-wide) so src/vouches.js can delete extra vouches, and Pin Messages for the info post.
    case 'vouches': return [ow(GUILD, 0, 0n, P.View | NO_WRITE),
      ow(mem, 0, bits('View', 'Send', 'Attach', 'History', 'AddReactions'), bits('Embed', 'SendInThreads', 'CreatePublicThreads', 'CreatePrivateThreads')),
      ow(modRole.id, 0, STAFF_SEND | P.ManageMessages), ow(adminRole.id, 0, STAFF_SEND | P.ManageMessages),
      ow(botRole.id, 0, bits('View', 'Send', 'Embed', 'Attach', 'History', 'ManageMessages', 'AddReactions', 'SendInThreads', 'CreatePublicThreads', 'CreatePrivateThreads', 'UseAppCommands', 'ManageChannels')),
      ow(me.id, 1, bits('View', 'Send', 'Embed', 'Attach', 'History', 'ManageMessages', 'AddReactions', 'SendInThreads', 'CreatePublicThreads', 'CreatePrivateThreads', 'UseAppCommands', 'ManageChannels'))];
    // Hidden category; each ticket channel adds the ticket owner. Bot Access gets Manage Channels here to create/delete them.
    case 'tickets': return [ow(GUILD, 0, 0n, P.View), ow(modRole.id, 0, STAFF_SEND | P.ManageMessages), ow(adminRole.id, 0, STAFF_SEND | P.ManageMessages),
      ow(botRole.id, 0, bits('View', 'Send', 'Embed', 'Attach', 'History', 'ManageMessages', 'ManageChannels')), BOT_OW];
    default: return null;
  }
}
const sameOw = (a, b) => {
  const k = (l) => JSON.stringify([...l].map((o) => [o.id, String(o.type), String(o.allow), String(o.deny)]).sort());
  return k(a) === k(b);
};

let channels = channels0;
const findCh = (name, aliases, type) => {
  const names = [name, ...(aliases || [])].map(norm);
  const exact = channels.find((c) => c.type === type && norm(c.name) === norm(name));
  return exact || channels.find((c) => c.type === type && names.includes(norm(c.name)));
};
async function ensureChannel(spec, type, parent_id) {
  let c = findCh(spec.name, spec.aliases, type === 0 ? 0 : 4) || (type === 0 ? findCh(spec.name, spec.aliases, 5) : null);
  const perms = overwrites(spec.access);
  if (!c) {
    if (spec.existingOnly) return null;
    const body = { name: type === 4 ? spec.name : label(spec), type, parent_id: parent_id || undefined, topic: spec.topic, permission_overwrites: perms || [], ...(spec.slowmode ? { rate_limit_per_user: spec.slowmode } : {}) };
    c = await api('POST', `/guilds/${GUILD}/channels`, body);
    channels.push(c); log('created', type === 4 ? 'category' : 'channel', spec.name);
    return c;
  }
  const diff = {};
  if (type === 4 && c.name !== spec.name) diff.name = spec.name; // rename default categories ("Text Channels" -> COMMUNITY)
  if (parent_id !== undefined && c.parent_id !== parent_id) diff.parent_id = parent_id;
  if (type !== 4 && c.name !== label(spec)) diff.name = label(spec); // emoji prefix; also renames an alias ("changelog" -> "🆕・updates")
  if (spec.topic && c.topic !== spec.topic && (!c.topic || OLD_TOPICS.has(c.topic))) diff.topic = spec.topic; // never overwrite a topic Rafael wrote
  else if (spec.topic && c.topic && c.topic !== spec.topic) log(`kept the custom topic of #${c.name}`);
  if (perms && !sameOw(c.permission_overwrites || [], perms)) diff.permission_overwrites = perms;
  if (spec.slowmode !== undefined && (c.rate_limit_per_user || 0) !== spec.slowmode) diff.rate_limit_per_user = spec.slowmode;
  if (Object.keys(diff).length) {
    c = { ...c, ...(await api('PATCH', `/channels/${c.id}`, diff)), id: c.id };
    channels = channels.map((x) => (x.id === c.id ? c : x)); log('updated', c.name, Object.keys(diff).map((k) => (k === 'name' || k === 'rate_limit_per_user' ? `${k}=${diff[k]}` : k)).join(','));
  }
  return c;
}

const byName = {};
const catPositions = [], chPositions = [];
for (const [ci, cat] of LAYOUT.entries()) {
  const catCh = await ensureChannel(cat, 4);
  catPositions.push({ id: catCh.id, position: ci });
  for (const [i, spec] of cat.channels.entries()) {
    const c = await ensureChannel(spec, 0, catCh.id);
    if (!c) continue;
    byName[spec.name] = c;
    chPositions.push({ id: c.id, position: i, parent_id: catCh.id });
  }
  cat.id = catCh.id;
}
// Remember #staff-updates' id for the bot and publish-release.js (STAFF_UPDATES_CHANNEL in .env still wins).
if (byName[STAFF_UPDATES_CHANNEL]) {
  const sdb = openDb((process.env.DATABASE_PATH || './data/premium.db').trim());
  try { if (sdb.getKv(KV_STAFF_CHANNEL) !== byName[STAFF_UPDATES_CHANNEL].id) { sdb.setKv(KV_STAFF_CHANNEL, byName[STAFF_UPDATES_CHANNEL].id); log('stored', STAFF_UPDATES_CHANNEL, 'channel id'); } } finally { sdb.close(); }
}
// Same for #bugs (BUGS_CHANNEL in .env still wins).
if (byName[BUGS_CHANNEL] && !String(byName[BUGS_CHANNEL].id).startsWith('dry-')) {
  const sdb = openDb((process.env.DATABASE_PATH || './data/premium.db').trim());
  try { if (sdb.getKv(KV_BUGS_CHANNEL) !== byName[BUGS_CHANNEL].id) { sdb.setKv(KV_BUGS_CHANNEL, byName[BUGS_CHANNEL].id); log('stored', BUGS_CHANNEL, 'channel id'); } } finally { sdb.close(); }
}
// Same for #sales (SALES_CHANNEL in .env still wins).
if (byName[SALES_CHANNEL] && !String(byName[SALES_CHANNEL].id).startsWith('dry-')) {
  const sdb = openDb((process.env.DATABASE_PATH || './data/premium.db').trim());
  try { if (sdb.getKv(KV_SALES_CHANNEL) !== byName[SALES_CHANNEL].id) { sdb.setKv(KV_SALES_CHANNEL, byName[SALES_CHANNEL].id); log('stored', SALES_CHANNEL, 'channel id'); } } finally { sdb.close(); }
}
// Same for #security-logs (anti-nuke alerts).
if (byName[SECURITY_CHANNEL] && !String(byName[SECURITY_CHANNEL].id).startsWith('dry-')) {
  const sdb = openDb((process.env.DATABASE_PATH || './data/premium.db').trim());
  try { if (sdb.getKv(KV_SECURITY_CHANNEL) !== byName[SECURITY_CHANNEL].id) { sdb.setKv(KV_SECURITY_CHANNEL, byName[SECURITY_CHANNEL].id); log('stored', SECURITY_CHANNEL, 'channel id'); } } finally { sdb.close(); }
}
// Keep any other channels Rafael already put in a category after ours, in their current order.
for (const cat of LAYOUT) {
  const ours = new Set(cat.channels.map((s) => byName[s.name]?.id));
  channels.filter((c) => c.parent_id === cat.id && !ours.has(c.id)).sort((a, b) => a.position - b.position)
    .forEach((c, j) => chPositions.push({ id: c.id, position: cat.channels.length + j }));
}
// VOICE: gate Rafael's voice channels behind Member too, but only ones he hasn't customised
// (no overwrites of their own, or already exactly ours).
for (const cat of LAYOUT.filter((c) => c.gateVoiceChildren)) {
  const want = overwrites(cat.access);
  for (const vc of channels.filter((c) => c.parent_id === cat.id && (c.type === 2 || c.type === 13))) {
    const cur = vc.permission_overwrites || [];
    if (sameOw(cur, want)) continue;
    if (cur.length) { log(`voice channel ${vc.name} has its own permissions - left as is`); continue; }
    await api('PATCH', `/channels/${vc.id}`, { permission_overwrites: want }); log('updated', vc.name, 'permission_overwrites');
  }
}
// Uncategorised leftovers go to the end, untouched
await api('PATCH', `/guilds/${GUILD}/channels`, [...catPositions, ...chPositions.map(({ id, position }) => ({ id, position }))]).catch((e) => log('reorder skipped:', e.message));

// Retire the public #help chat (tickets replace it). Never touch #open-a-ticket, #ticket-logs or TICKETS children.
{
  // #bugs (automatic bug reports), #command-log and #reset-requests are live channels now, never leftovers.
  const kdb = openDb((process.env.DATABASE_PATH || './data/premium.db').trim());
  let kept = [];
  try { kept = [kdb.getKv(KV_BUGS_CHANNEL), kdb.getKv(KV_COMMAND_LOG_CHANNEL), kdb.getKv(KV_RESET_CHANNEL), (process.env.RESETPC_REQUESTS_CHANNEL || '').trim()]; } finally { kdb.close(); }
  const protectedIds = new Set([byName['open-a-ticket']?.id, byName[TICKET_LOG_CHANNEL]?.id, byName[BUGS_CHANNEL]?.id, ...kept].filter(Boolean));
  const ticketsCat = channels.find((c) => c.type === 4 && baseName(c.name) === TICKET_CATEGORY_NAME.toLowerCase());
  const leftoverNames = new Set(['help', 'support', 'bug-reports', 'bug-report', 'bug-inbox', 'staff-bug-reports', 'incoming-bugs']);
  const leftovers = channels.filter((c) => c.type === 0 && leftoverNames.has(baseName(c.name)) && !protectedIds.has(c.id) && c.parent_id !== ticketsCat?.id);
  for (const c of leftovers) {
    if (DRY) { log('[dry-run] would delete leftover #' + c.name); continue; }
    await api('DELETE', `/channels/${c.id}`).then(() => log('deleted leftover channel', c.name)).catch((e) => log('could not delete', c.name, e.message));
    channels = channels.filter((x) => x.id !== c.id);
  }
}

// Server settings: Medium verification (verified email + 5 min on Discord), scan media from all members,
// default notifications = only @mentions, description, AFK voice channel (15 min).
{
  const GUILD_DESCRIPTION = 'Official RGF21 server: the Windows tweaking app for gaming performance. Support tickets, updates, Premium and community.';
  const want = { verification_level: 2, explicit_content_filter: 2, default_message_notifications: 1, description: GUILD_DESCRIPTION };
  const voiceCat = LAYOUT.find((c) => c.gateVoiceChildren);
  let afk = channels.find((c) => c.type === 2 && baseName(c.name) === 'afk');
  if (!afk && voiceCat?.id) {
    afk = await api('POST', `/guilds/${GUILD}/channels`, { name: '💤 AFK', type: 2, parent_id: voiceCat.id, permission_overwrites: overwrites(voiceCat.access) || [] });
    channels.push(afk); log('created voice channel 💤 AFK');
  }
  if (afk) { want.afk_channel_id = afk.id; want.afk_timeout = 900; }
  // Rename Rafael's untouched default voice channel "General" -> "🔊 General" (custom names are left alone).
  for (const vc of channels.filter((c) => c.parent_id === voiceCat?.id && c.type === 2 && c.name === 'General')) {
    await api('PATCH', `/channels/${vc.id}`, { name: '🔊 General' }).then(() => log('renamed voice General -> 🔊 General')).catch((e) => log('voice rename skipped:', e.message));
  }
  const diff = Object.fromEntries(Object.entries(want).filter(([k, v]) => (guild[k] ?? null) !== v));
  if (Object.keys(diff).length) {
    // description is only shown/accepted on Community servers: retry without it if Discord refuses.
    await api('PATCH', `/guilds/${GUILD}`, diff).then(() => log('server settings:', Object.keys(diff).join(',')))
      .catch(async (e) => {
        log('server settings with description refused, retrying without it:', e.message.slice(0, 160));
        const { description, ...rest } = diff;
        if (Object.keys(rest).length) await api('PATCH', `/guilds/${GUILD}`, rest).then(() => log('server settings:', Object.keys(rest).join(','))).catch((e2) => log('server settings not changed:', e2.message));
      });
  } else log('server settings: already set');
  const community = (guild.features || []).includes('COMMUNITY');
  if (!community) log('NOTE: Community is not enabled - rules channel, onboarding, welcome screen and server guide need it (Server Settings > Enable Community). Skipped.');
  else {
    // Rules / updates channels + onboarding default channels (only on Community servers).
    const ids = (...k) => k.map((n) => byName[n]?.id).filter(Boolean);
    await api('PATCH', `/guilds/${GUILD}`, { rules_channel_id: byName.rules?.id, public_updates_channel_id: byName['staff-updates']?.id }).catch((e) => log('community channels not set:', e.message));
    await api('PUT', `/guilds/${GUILD}/onboarding`, { prompts: [], default_channel_ids: ids('welcome', 'rules', 'announcements', 'updates', 'fresh-install', 'general', 'faq', 'open-a-ticket', 'buy-premium'), enabled: true, mode: 0 })
      .then(() => log('onboarding set')).catch((e) => log('onboarding not set:', e.message));
    await api('PATCH', `/guilds/${GUILD}/welcome-screen`, { enabled: true, description: 'Tune your PC for gaming with RGF21.', welcome_channels: [
      { channel_id: byName.rules?.id, description: 'Read the rules and unlock the server', emoji_name: '📜' },
      { channel_id: byName['open-a-ticket']?.id, description: 'Get private help from staff', emoji_name: '🎫' },
      { channel_id: byName['buy-premium']?.id, description: 'Get Premium', emoji_name: '💎' },
      { channel_id: byName.general?.id, description: 'Chat with the community', emoji_name: '💬' },
    ].filter((w) => w.channel_id) }).then(() => log('welcome screen set')).catch((e) => log('welcome screen not set:', e.message));
  }
}

// Suppress Discord's automatic "Welcome X. Say hi!" / "Wave to say hi!" join messages. Keep any flags already set.
{
  const SUPPRESS_JOIN_NOTIFICATIONS = 1 << 0;
  const SUPPRESS_JOIN_NOTIFICATION_REPLIES = 1 << 3;
  const want = (guild.system_channel_flags ?? 0) | SUPPRESS_JOIN_NOTIFICATIONS | SUPPRESS_JOIN_NOTIFICATION_REPLIES;
  if ((guild.system_channel_flags ?? 0) !== want) {
    await api('PATCH', `/guilds/${GUILD}`, { system_channel_flags: want })
      .then((g) => { if (g && typeof g.system_channel_flags === 'number') guild.system_channel_flags = g.system_channel_flags; else guild.system_channel_flags = want; log('system channel: join notifications suppressed'); })
      .catch((e) => log('system channel flags not changed:', e.message));
  } else {
    log('system channel: join notifications already suppressed');
  }
}

// Embeds: edit our tagged message if present, else post.
const content = embeds(byName);
for (const key of POSTS) {
  const ch = byName[key]; if (!ch) continue;
  const msg = { ...content[key], allowed_mentions: { parse: [] } };
  const tag = msg.embeds[0].footer.text;
  const recent = String(ch.id).startsWith('dry-') ? [] : await api('GET', `/channels/${ch.id}/messages?limit=50`);
  const mine = Array.isArray(recent) && recent.find((m) => m.author?.id === me.id && sameTag(m.embeds?.[0]?.footer?.text, tag));
  const saved = mine
    ? (await api('PATCH', `/channels/${ch.id}/messages/${mine.id}`, msg), log('edited embed in', key), mine)
    : (log('posted embed in', key), await api('POST', `/channels/${ch.id}/messages`, msg));
  if ((key === 'refer-a-friend' || key === 'vouches' || key === 'fresh-install') && saved?.id && !String(ch.id).startsWith('dry-')) {
    const pins = await api('GET', `/channels/${ch.id}/pins`).catch(() => []);
    if (!(Array.isArray(pins) && pins.some((p) => p.id === saved.id))) {
      await api('PUT', `/channels/${ch.id}/pins/${saved.id}`).then(() => log('pinned embed in', key)).catch((e) => log('pin failed in', key, e.message));
    }
  }
}

// Message Content (limited intent, no review needed under 100 servers): needed so ticket transcripts contain the messages.
{
  const app = await api('GET', '/applications/@me');
  const LIMITED_CONTENT = 1 << 19, FULL_CONTENT = 1 << 18;
  if (!((app.flags ?? 0) & (LIMITED_CONTENT | FULL_CONTENT))) {
    await api('PATCH', '/applications/@me', { flags: (app.flags ?? 0) | LIMITED_CONTENT })
      .then(() => log('Message Content intent enabled (for ticket transcripts)'))
      .catch((e) => log('NOTE: turn on "Message Content Intent" in the Developer Portal (Bot tab) so ticket transcripts include messages:', e.message));
  }
}

// Permanent invite on #welcome (the one channel a new member can see before accepting the rules).
let invite = null;
if (byName.welcome && !String(byName.welcome.id).startsWith('dry-')) {
  const existing = await api('GET', `/channels/${byName.welcome.id}/invites`).catch(() => []);
  invite = (Array.isArray(existing) ? existing : []).find((v) => v.max_age === 0 && v.max_uses === 0 && !v.temporary && v.inviter?.id === me.id);
  if (!invite) { invite = await api('POST', `/channels/${byName.welcome.id}/invites`, { max_age: 0, max_uses: 0, temporary: false, unique: true }); log('created permanent invite on #welcome'); }
  log(`invite to share: https://discord.gg/${invite.code}  (put it in DISCORD_INVITE_URL)`);
}

// Scheduled Event (external, location = website). Idempotent: update a live event with the same name; don't duplicate.
const EVENT_NAME = 'Refer a Friend Launch: 10% off + 30 days free';
// 18:00 Europe/Luxembourg on 18 Nov 2026, through 23:59 on 18 Dec 2026 (CET = UTC+1).
const EVENT_START = '2026-11-18T17:00:00.000Z';
const EVENT_END = '2026-12-18T22:59:00.000Z';
const EVENT_DESCRIPTION = [
  'Refer a friend to RGF21 and you both win.',
  '',
  '• Your friend gets 10% off their first payment on any plan ($9, $22.50 or $67.50).',
  '• You get 30 days of Premium free when your first referred friend buys — one reward per account.',
  '• Later friends still get 10% off, but no extra free days.',
  '',
  'Get your personal link in #refer-a-friend or with /referral, or open your account at https://rgf21.com/account',
  '',
  'Download and buy Premium at https://rgf21.com',
].join('\n');

function bannerDataUri() {
  const candidates = [
    path.join(path.dirname(fileURLToPath(import.meta.url)), 'assets/referral-event-banner.png'),
    '/var/www/cali-assets/referral-event-banner.png',
  ];
  for (const f of candidates) {
    if (fs.existsSync(f)) return `data:image/png;base64,${fs.readFileSync(f).toString('base64')}`;
  }
  return null;
}

let eventId = null;
{
  const image = bannerDataUri();
  if (!image) log('NOTE: referral event banner not found (scripts/assets/referral-event-banner.png) - event will have no cover image');
  const body = {
    name: EVENT_NAME,
    privacy_level: 2,
    scheduled_start_time: EVENT_START,
    scheduled_end_time: EVENT_END,
    description: EVENT_DESCRIPTION,
    entity_type: 3,
    entity_metadata: { location: SITE },
    ...(image ? { image } : {}),
  };
  try {
    const existing = DRY ? [] : await api('GET', `/guilds/${GUILD}/scheduled-events`);
    const live = (Array.isArray(existing) ? existing : []).find((e) => e.name === EVENT_NAME && (e.status === 1 || e.status === 2));
    if (live) {
      const patch = { name: EVENT_NAME, description: EVENT_DESCRIPTION, entity_metadata: { location: SITE }, privacy_level: 2 };
      if (image) patch.image = image;
      // Start time can only be changed while the event is still scheduled (status 1).
      if (live.status === 1) { patch.scheduled_start_time = EVENT_START; patch.scheduled_end_time = EVENT_END; }
      else { patch.scheduled_end_time = EVENT_END; }
      const ev = await api('PATCH', `/guilds/${GUILD}/scheduled-events/${live.id}`, patch);
      eventId = ev.id || live.id;
      log('updated scheduled event:', EVENT_NAME, `https://discord.com/events/${GUILD}/${eventId}`);
    } else {
      const ev = await api('POST', `/guilds/${GUILD}/scheduled-events`, body);
      eventId = ev.id;
      log('created scheduled event:', EVENT_NAME, eventId ? `https://discord.com/events/${GUILD}/${eventId}` : '');
    }
  } catch (e) {
    const msg = String(e.message || e);
    const missing = /403|50013|Missing Permissions|missing access/i.test(msg);
    log('scheduled event not created/updated:', msg);
    if (missing) {
      log('NOTE: the bot is missing Create Events / Manage Events.');
      log('In Server Settings > Roles, enable Create Events and Manage Events on the Bot Access role.');
      log('Or re-authorize the bot with this link (Create Events + Manage Events are included):\n' + permUrl());
    }
  }
}

// One-time announcement (no @everyone). Edited in place on re-runs via the footer tag.
if (byName.announcements && eventId && !String(byName.announcements.id).startsWith('dry-')) {
  const eventUrl = `https://discord.com/events/${GUILD}/${eventId}`;
  const chRef = byName['refer-a-friend'] ? `<#${byName['refer-a-friend'].id}>` : '#refer-a-friend';
  const msg = {
    allowed_mentions: { parse: [] },
    embeds: [{
      color: CRIMSON, thumbnail: { url: LOGO }, footer: footer('referral-launch'),
      title: 'Refer a Friend is live',
      description: [
        `Share your personal link from ${chRef} or with \`/referral\`.`,
        'A new customer gets **10% off** their first payment on any plan ($9, $22.50 or $67.50). You get **30 days of Premium free** when your first referred friend buys — one reward per account.',
        `Get the app and buy Premium at [rgf21.com](${SITE}).`,
      ].join('\n\n'),
    }],
    components: [row(linkBtn('Open the event', eventUrl), linkBtn('Website', SITE), linkBtn('Your account', `${SITE}/account`))],
  };
  const recent = await api('GET', `/channels/${byName.announcements.id}/messages?limit=50`);
  const mine = Array.isArray(recent) && recent.find((m) => m.author?.id === me.id && sameTag(m.embeds?.[0]?.footer?.text, msg.embeds[0].footer.text));
  if (mine) { await api('PATCH', `/channels/${byName.announcements.id}/messages/${mine.id}`, msg); log('edited referral announcement'); }
  else { await api('POST', `/channels/${byName.announcements.id}/messages`, msg); log('posted referral announcement (no ping)'); }
}

// One-time #updates post for the current app version (idempotent via footer tag). No pack post here.
if (byName.updates && !String(byName.updates.id).startsWith('dry-')) {
  const tag = 'RGF21 • release-4.2.2';
  const recent = await api('GET', `/channels/${byName.updates.id}/messages?limit=50`).catch(() => []);
  const mine = Array.isArray(recent) && recent.find((m) => m.author?.id === me.id && sameTag(m.embeds?.[0]?.footer?.text, tag));
  const post422 = {
    allowed_mentions: { parse: [] },
    embeds: [{
      color: CRIMSON, thumbnail: { url: LOGO }, footer: footer('release-4.2.2'),
      title: 'RGF21 4.2.2 – UI fixes',
      description: 'UI fixes: cleaner locked tabs, restore point moved. The app updates itself the next time it opens.',
    }],
  };
  if (mine) {
    // Re-brand the existing post in place (title/footer/thumbnail), keep its text.
    const old = mine.embeds?.[0] || {};
    const e = { ...post422.embeds[0], description: old.description || post422.embeds[0].description };
    if (Array.isArray(old.fields) && old.fields.length) e.fields = old.fields;
    await api('PATCH', `/channels/${byName.updates.id}/messages/${mine.id}`, { allowed_mentions: { parse: [] }, embeds: [e] }).catch((err) => log('updates: 4.2.2 not edited:', err.message));
    log('updates: 4.2.2 post re-branded');
  } else {
    await api('POST', `/channels/${byName.updates.id}/messages`, post422);
    log('posted RGF21 4.2.2 – UI fixes in #updates');
  }
}

// #showcase: one bot post with branded app screenshots (scripts/assets/showcase/*.webp, sorted by name).
// Idempotent: the header embed's URL carries a hash of images + captions; same hash = leave it, else replace our old post.
const SHOWCASE = [
  ['1-game-essentials.webp', 'Game essentials', 'The core switches in one place. Every card says exactly what it changes, and red marks what will change on Apply.'],
  ['2-gpu-nvidia.webp', 'GPU performance (NVIDIA)', 'A low-latency NVIDIA driver profile and a stripped-down driver. AMD gets its own page. Premium.'],
  ['3-fortnite.webp', 'Game Profiles', 'One-click best-performance profiles for the games installed on your PC (Fortnite, ROB RUN) with a Play button, plus every Fortnite setting (V-Sync, dynamic resolution, mouse acceleration and more). Premium.'],
  ['4-premium.webp', 'Premium', 'Days left, linked PC and a one-click re-check. $10/month, $25/3 months or $75/year, 1 PC at a time.'],
  ['5-apply-bar.webp', 'Apply bar + restore point', 'Flip switches, then Apply once. A restore point is made first, and every switch can be turned back off.'],
];
if (byName.showcase && !String(byName.showcase.id).startsWith('dry-')) {
  const dir = path.join(path.dirname(fileURLToPath(import.meta.url)), 'assets/showcase');
  const items = SHOWCASE.filter(([file]) => fs.existsSync(path.join(dir, file)));
  if (items.length) {
    const crypto = await import('node:crypto');
    const h = crypto.createHash('sha256');
    h.update(LOGO + MARK); for (const [file, title, text] of items) h.update(file + title + text).update(fs.readFileSync(path.join(dir, file)));
    const hash = h.digest('hex').slice(0, 12);
    const tag = 'RGF21 • showcase';
    const recent = await api('GET', `/channels/${byName.showcase.id}/messages?limit=50`).catch(() => []);
    const mine = (Array.isArray(recent) ? recent : []).filter((m) => m.author?.id === me.id && m.embeds?.some((e) => sameTag(e.footer?.text, tag)));
    const buildEmbeds = () => {
      const embedsOut = [{
        color: CRIMSON, title: 'RGF21 – Windows, tuned for games', url: `${SITE}/?showcase=${hash}`, thumbnail: { url: LOGO },
        description: `197 one-click tweaks (44 free, 153 Premium), a restore point before every change, and auto-updates.\n**Download free:** [rgf21.com](${SITE}) · Premium from $10/month or $75/year`,
      }, ...items.map(([file, title, text], i) => ({
        color: CRIMSON, title: `${i + 1}. ${title}`, description: text, image: { url: `attachment://${file}` },
        ...(i === items.length - 1 ? { footer: footer('showcase') } : {}),
      }))];
      embedsOut[0].footer = footer('showcase');
      return embedsOut;
    };
    const showcaseButtons = () => [row(linkBtn('Download free', `${SITE}/download`), linkBtn('Get Premium', `${SITE}/#pricing`), linkBtn('rgf21.com', SITE))];
    // Same screenshots already in the post (each embed image is that file, and no file changed since it was
    // posted): only the text changed, so edit the post in place and keep its images (no re-post, no ping).
    const postedAt = mine.length === 1 ? Date.parse(mine[0].edited_timestamp || mine[0].timestamp) || 0 : 0;
    const oldImgs = mine.length === 1 ? (mine[0].embeds || []).slice(1).map((e) => e.image?.url || '') : [];
    const sameImages = mine.length === 1 && oldImgs.length === items.length
      && items.every(([file], i) => new URL(oldImgs[i] || 'x:/').pathname.endsWith(`/${file}`) && fs.statSync(path.join(dir, file)).mtimeMs < Date.parse(mine[0].timestamp));
    if (mine.length === 1 && mine[0].embeds?.[0]?.url === `${SITE}/?showcase=${hash}`) log('showcase: up to date');
    else if (sameImages) {
      const embedsOut = buildEmbeds().map((e, i) => (i === 0 ? e : { ...e, image: { url: oldImgs[i - 1] } }));
      await api('PATCH', `/channels/${byName.showcase.id}/messages/${mine[0].id}`, { embeds: embedsOut, components: showcaseButtons(), allowed_mentions: { parse: [] } });
      log(DRY ? '[dry-run] would edit the showcase post in place' : `showcase: edited in place (text only; post from ${new Date(postedAt).toISOString()})`);
    } else if (DRY) log('[dry-run] would re-post the showcase (5 screenshots) and remove', mine.length, 'old post(s)');
    else {
      const embedsOut = buildEmbeds();
      const form = new FormData();
      form.append('payload_json', JSON.stringify({
        allowed_mentions: { parse: [] }, embeds: embedsOut,
        attachments: items.map(([file], i) => ({ id: i, filename: file })),
        components: showcaseButtons(),
      }));
      items.forEach(([file], i) => form.append(`files[${i}]`, new Blob([fs.readFileSync(path.join(dir, file))], { type: 'image/webp' }), file));
      const r = await fetch(`${API}/channels/${byName.showcase.id}/messages`, { method: 'POST', headers: { Authorization: `Bot ${TOKEN}` }, body: form });
      if (!r.ok) log('showcase: post failed', r.status, (await r.text()).slice(0, 300));
      else {
        log('showcase: posted', items.length, 'screenshots');
        for (const m of mine) await api('DELETE', `/channels/${byName.showcase.id}/messages/${m.id}`).then(() => log('showcase: removed old post')).catch((e) => log('showcase: old post not removed:', e.message));
      }
    }
  }
}

// Summary
const finalCh = DRY ? channels : await api('GET', `/guilds/${GUILD}/channels`);
const cats = finalCh.filter((c) => c.type === 4).sort((a, b) => a.position - b.position);
for (const cat of cats) {
  log(`\n[${cat.name}]`);
  finalCh.filter((c) => c.parent_id === cat.id).sort((a, b) => a.position - b.position).forEach((c) => log(`  ${c.type === 2 ? '🔊' : '#'}${c.name}`));
}
finalCh.filter((c) => c.type !== 4 && !c.parent_id).forEach((c) => log(`  (no category) #${c.name}`));
log('\nIf the bot ever loses its rights, re-authorize with:\n' + permUrl());
