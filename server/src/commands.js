// Slash command definitions and handlers. Handlers get their dependencies injected for testability.
import {
  SlashCommandBuilder, PermissionFlagsBits, MessageFlags,
  ActionRowBuilder, ButtonBuilder, ButtonStyle,
} from 'discord.js';
import { isActive, unix, extendExpiry, DAY_MS } from './premium.js';
import { resetPc } from './hwid.js';
import { createCheckout, createPortal } from './checkout.js';
import { referralMessage } from './referral.js';
import { plansOf, planByKey, planView } from './plans.js';
import { ticketCommandDefinition } from './tickets.js';
import { referralInfoDefinition } from './referral-admin.js';
import { logHandlerError, isGoneInteraction } from './interactions.js';

export function commandDefinitions(config) {
  const defs = [
    (() => {
      const plans = plansOf(config);
      const b = new SlashCommandBuilder().setName('premium').setDescription(
        config.paymentMode !== 'subscription' ? 'Buy 31 days of RGF21 Premium'
          : plans.length > 1 ? `Get RGF21 Premium: ${plans.map((p) => `${planView(config, p).price} ${p.months === 1 ? 'monthly' : p.months === 12 ? 'yearly' : `/ ${p.months} months`}`).join(', ')}`.slice(0, 100)
            : 'Get RGF21 Premium (monthly subscription, +31 days per payment)');
      if (config.paymentMode === 'subscription' && plans.length > 1) {
        b.addStringOption((o) => o.setName('plan').setDescription('Which plan (leave empty to see all)').setRequired(false)
          .addChoices(...plans.map((p) => { const v = planView(config, p); return { name: `${p.name} - ${v.price}${p.months > 1 ? ` (${v.perMonth}/mo)` : '/month'}`, value: p.key }; })));
      }
      return b;
    })(),
    new SlashCommandBuilder().setName('status').setDescription('Show when your RGF21 Premium expires'),
    new SlashCommandBuilder().setName('resetpc').setDescription('Ask staff to move your RGF21 Premium to another PC')
      .addStringOption((o) => o.setName('reason').setDescription('Optional: why (new PC, reinstalled Windows, ...)').setRequired(false).setMaxLength(200)),
    new SlashCommandBuilder().setName('premiumadmin').setDescription('Premium admin tools')
      .setDefaultMemberPermissions(PermissionFlagsBits.Administrator)
      .addSubcommand((s) => s.setName('add').setDescription('Add Premium days to a member (gift/support)')
        .addUserOption((o) => o.setName('user').setDescription('Member').setRequired(true))
        .addIntegerOption((o) => o.setName('days').setDescription('Days to add (negative removes)').setRequired(true)))
      .addSubcommand((s) => s.setName('check').setDescription("Show a member's Premium record")
        .addUserOption((o) => o.setName('user').setDescription('Member').setRequired(true)))
      .addSubcommand((s) => s.setName('resetpc').setDescription("Unlink a member's PC right away (no request needed)")
        .addUserOption((o) => o.setName('user').setDescription('Member').setRequired(true))),
    ticketCommandDefinition(),
  ];
  if (config.referralEnabled !== false) {
    defs.push(new SlashCommandBuilder().setName('referral').setDescription(
      `Your referral link and stats: friends get ${config.referralDiscountPct ?? 10}% off, you get ${config.referralRewardDays ?? 30} days free (once)`));
    defs.push(referralInfoDefinition());
  }
  if (config.enablePortal) {
    defs.push(new SlashCommandBuilder().setName('manage').setDescription('Manage or cancel your subscription, update your card, get invoices'));
  }
  return defs.map((d) => d.toJSON());
}

const fmt = (ms) => `<t:${unix(ms)}:F> (<t:${unix(ms)}:R>)`;
const linkRow = (label, url) => new ActionRowBuilder().addComponents(
  new ButtonBuilder().setStyle(ButtonStyle.Link).setLabel(label).setURL(url));

export function createCommandHandlers({ db, stripe, roles, config, referralCoupon = null, resetRequests = null }) {
  const successUrl = config.successUrl || `${config.publicUrl}/premium/success`;
  const cancelUrl = config.cancelUrl || `${config.publicUrl}/premium/cancel`;

  async function premium(i) {
    await i.deferReply({ flags: MessageFlags.Ephemeral });
    const plans = config.paymentMode === 'subscription' ? plansOf(config) : plansOf(config).slice(0, 1);
    const asked = i.options?.getString?.('plan') || null;
    const chosen = asked ? planByKey(config, asked) : null;
    const list = chosen ? [chosen] : plans;
    // One Checkout link per plan (sequential: the first call also handles "already subscribed").
    const links = [];
    for (const p of list) {
      const r = await createCheckout({
        db, stripe, config, discordId: i.user.id, username: i.user.username,
        successUrl, cancelUrl, source: 'discord', referralCoupon, consent: 'discord-notice', plan: p.key,
      });
      if (r.already) {
        const user = r.already;
        return i.editReply({
          content: (user.subscription_status === 'canceling'
            ? "Your subscription is cancelled but still running until the end of its billing period - resume it in `/manage` instead of buying a second one. "
            : 'You already have a subscription - it adds Premium time automatically with every payment. ') +
            (isActive(user) ? `Premium is active until ${fmt(user.expires_at)}. ` : '') +
            (config.enablePortal ? 'Use `/manage` to change your card or cancel.' : ''),
        });
      }
      links.push({ plan: p, view: planView(config, p), url: r.session.url, ref: r.referral });
    }
    const pct = links[0]?.ref?.pct || 0;
    const line = (l) => `• **${l.plan.name}: ${l.view.price}**${l.plan.months > 1 ? ` (${l.view.perMonth}/mo, save ${l.view.savePct}%)` : '/month'} - adds **${l.plan.days} days** per payment, renews ${l.plan.every}`;
    const what = config.paymentMode === 'subscription'
      ? `${links.length > 1 ? 'Pick a plan - every plan has every Premium feature:' : 'Your plan:'}\n${links.map(line).join('\n')}\n` +
        `Time is added on top of any Premium you still have. Cancel any time with \`/manage\` - you keep the time you paid for.` +
        (pct ? `\n🎁 Your **${pct}% referral discount** comes off the first payment.` : '')
      : 'This adds **31 days** of Premium to your Discord account (on top of any time you still have).';
    const site = config.siteUrl || 'https://rgf21.com';
    const row = new ActionRowBuilder().addComponents(...links.map((l) => new ButtonBuilder().setStyle(ButtonStyle.Link)
      .setLabel(links.length > 1 ? `${l.plan.name} - ${l.view.price}` : 'Pay with Stripe').setURL(l.url)));
    return i.editReply({
      content: `${what}\nThe links are only for you and expire in 24 hours. After paying, open RGF21 > Premium > **Re-check**.\n-# By paying you ask for Premium to start right away and lose the EU 14-day withdrawal right once it is unlocked. [Terms](<${site}/terms>) · [Refund Policy](<${site}/refund>)`,
      components: [row],
    });
  }

  async function referral(i) {
    return i.reply({ flags: MessageFlags.Ephemeral, ...referralMessage(db, config, i.user.id) });
  }

  async function status(i) {
    const user = db.getUser(i.user.id);
    if (!user || !user.expires_at) {
      return i.reply({ flags: MessageFlags.Ephemeral, content: "You don't have Premium yet. Run `/premium` to get it." });
    }
    const renew = {
      active: `Your ${planByKey(config, user.plan)?.name.toLowerCase() || ''} subscription renews automatically (+${planByKey(config, user.plan)?.days || 31} days each payment).`.replace('Your  sub', 'Your sub'),
      trialing: `Your ${planByKey(config, user.plan)?.name.toLowerCase() || ''} subscription renews automatically (+${planByKey(config, user.plan)?.days || 31} days each payment).`.replace('Your  sub', 'Your sub'),
      canceling: "Your subscription is cancelled and won't renew.",
      canceled: 'No active subscription - run `/premium` to add more time.',
      past_due: 'Your last renewal payment failed - update your card with `/manage`.',
    }[user.subscription_status] || '';
    const pc = user.hwid ? '\nPremium is linked to one PC. New PC? Run `/resetpc` to ask staff to move it.' : '';
    const content = isActive(user)
      ? `✅ Premium is active until ${fmt(user.expires_at)}.\n${renew}${pc}`
      : `Your Premium expired ${fmt(user.expires_at)}. Run \`/premium\` to renew.`;
    return i.reply({ flags: MessageFlags.Ephemeral, content });
  }

  async function manage(i) {
    await i.deferReply({ flags: MessageFlags.Ephemeral });
    const portal = await createPortal({ db, stripe, discordId: i.user.id, returnUrl: `${config.publicUrl}/premium/portal-return` });
    if (!portal) return i.editReply({ content: 'No purchase found for your account yet. Run `/premium` first.' });
    return i.editReply({ content: 'Manage your subscription, card and invoices here (link is only for you):', components: [linkRow('Open billing portal', portal.url)] });
  }

  // Members ask, staff approve (src/reset-requests.js): one pending request at a time, no monthly limit.
  async function resetpc(i) {
    await i.deferReply({ flags: MessageFlags.Ephemeral });  // ack first: posting to staff is a REST call
    if (!resetRequests) return i.editReply({ content: 'PC resets are handled by staff right now - please open a ticket.' });
    const content = await resetRequests.request({ userId: i.user.id, username: i.user.username, reason: i.options?.getString?.('reason') || null });
    return i.editReply({ content });
  }

  async function premiumAdmin(i) {
    const sub = i.options.getSubcommand();
    const target = i.options.getUser('user', true);
    if (sub === 'resetpc') {
      const r = resetPc(db, target.id, { now: Date.now() });
      return i.reply({ flags: MessageFlags.Ephemeral, content: r.ok
        ? `${target.username}'s PC is unlinked. The next PC that opens RGF21 with their account gets linked.`
        : `${target.username} has no PC linked.` });
    }
    if (sub === 'check') {
      const u = db.getUser(target.id);
      return i.reply({ flags: MessageFlags.Ephemeral, content: u
        ? `**${target.username}**: expires ${u.expires_at ? fmt(u.expires_at) : 'never had Premium'}; subscription: ${u.subscription_status || '-'}${u.plan ? ` (${u.plan})` : ''}; customer: ${u.stripe_customer_id || '-'}; role: ${u.has_role ? 'yes' : 'no'}; PC: ${u.hwid ? `linked ${u.hwid_bound_at ? fmt(u.hwid_bound_at) : ''} (id ${u.hwid.slice(0, 8)}...)` : 'none'}${u.hwid_reset_at ? `; last PC reset ${fmt(u.hwid_reset_at)}` : ''}`
        : `${target.username} has no record.` });
    }
    await i.deferReply({ flags: MessageFlags.Ephemeral }); // ack first: role changes below can take seconds
    const days = i.options.getInteger('days', true);
    const now = Date.now();
    const u = db.ensureUser(target.id, now);
    const next = days >= 0 ? extendExpiry(u.expires_at, now, days) : Math.max(now, u.expires_at + days * DAY_MS);
    db.setExpiry(target.id, next, now);
    db.logPayment({ discord_id: target.id, event_id: `admin:${i.user.id}:${now}`, kind: 'admin', old_expires: u.expires_at, new_expires: next, created_at: now });
    let roleNote = '';
    try {
      if (next > now) { if (await roles.grant(target.id)) db.setHasRole(target.id, true); }
      else if (await roles.revoke(target.id)) db.setHasRole(target.id, false);
    } catch (err) {
      console.error('[command] role update failed:', err);
      roleNote = '\nCould not update the Discord role (make sure the bot role is above Premium). The hourly sync will retry.';
    }
    return i.editReply({ content: (next > now ? `${target.username} now has Premium until ${fmt(next)}.` : `${target.username} no longer has Premium.`) + roleNote });
  }

  const map = { premium, status, manage, resetpc, premiumadmin: premiumAdmin, referral };
  return async function onInteraction(i) {
    if (!i.isChatInputCommand()) return;
    const fn = map[i.commandName];
    if (!fn) return;
    try {
      await fn(i);
    } catch (err) {
      logHandlerError(console, `[command] /${i.commandName} failed`, err);
      if (isGoneInteraction(err)) return;
      const msg = { content: 'Something went wrong. Please try again in a minute.', components: [] };
      try {
        if (i.deferred || i.replied) await i.editReply(msg);
        else await i.reply({ ...msg, flags: MessageFlags.Ephemeral });
      } catch { /* interaction expired */ }
    }
  };
}
