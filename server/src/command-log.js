// Private command log: every interaction the bot handles (slash commands, context menus, buttons, select
// menus, modals), the bot's own anti-nuke actions, the bot's start, and, when the bot has View Audit Log,
// audit log events (role / channel / ban / kick changes by anyone). Posted in batches to a channel only the
// server owner and the bot can see (scripts/create-command-log-channel.js), id in kv command_log_channel_id.
// No fallback by channel name: a look-alike channel with weaker permissions must never receive the log.
import { AsyncLocalStorage } from 'node:async_hooks';

export const COMMAND_LOG_CHANNEL = 'command-log';
export const KV_COMMAND_LOG_CHANNEL = 'command_log_channel_id';
export const COMMAND_LOG_TOPIC = 'Every command, button and modal handled by the bot, its anti-nuke actions and audit log events. Only the server owner and the bot can see this channel.';
const MAX_MSG = 1900;
const MAX_QUEUE = 500;
const VALUE_MAX = 100;

const VIEW = 1n << 10n, SEND = 1n << 11n, EMBED = 1n << 14n, HISTORY = 1n << 16n;
/** #command-log overwrites: @everyone + every role denied View; only the owner and the bot (member overwrites) allowed. */
export function commandLogOverwrites({ guildId, ownerId, botId, roleIds }) {
  return [
    { id: guildId, type: 0, allow: '0', deny: String(VIEW) },
    ...roleIds.filter((id) => id !== guildId).map((id) => ({ id, type: 0, allow: '0', deny: String(VIEW) })),
    { id: ownerId, type: 1, allow: String(VIEW | HISTORY), deny: '0' },
    { id: botId, type: 1, allow: String(VIEW | SEND | EMBED | HISTORY), deny: '0' },
  ];
}


// ---- Redaction (secrets only: user / channel ids stay, they are the point of the log) -------------
const RULES = [
  [/\b(?:mfa\.[\w-]{20,}|[\w-]{23,28}\.[\w-]{6,7}\.[\w-]{27,})\b/g, '<token>'],
  [/\b(Bearer|Bot)\s+[A-Za-z0-9._~+/=-]{10,}/gi, '$1 <token>'],
  [/\b(access_?token|refresh_?token|token|secret|password|pwd|api_?key|authorization|license|licence|key)(["'\s]*[:=]\s*["']?)[^\s"',;&]+/gi, '$1$2<redacted>'],
  [/\b(sk|rk|pk|whsec)_(?:live|test)_[A-Za-z0-9]{8,}/g, '<stripe-key>'],
  [/\bCALIP1\.[A-Za-z0-9+/=._-]+/g, '<premium-token>'],
  [/\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}(?:\.[A-Za-z0-9_-]+)?/g, '<jwt>'],
  [/[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}/g, '<email>'],
  [/\b[A-Z0-9]{4,6}(?:-[A-Z0-9]{4,6}){3,5}\b/g, '<key>'],                       // license / product keys
  [/\b(?:CALI|RGF21)[-_][A-Za-z0-9+/=_.-]{16,}/g, '<license>'],                // RGF21 license keys
  [/\b[0-9a-fA-F]{32,}\b/g, '<hex>'],
  [/(?<![\w/+=])[A-Za-z0-9+/_-]{40,}={0,2}(?![\w/+=])/g, '<redacted>'],         // any long opaque blob
];
export function redactSecrets(text) {
  let s = String(text ?? '');
  for (const [re, to] of RULES) s = s.replace(re, to);
  return s;
}
/** One value for the log: redacted, single line, no code-span breakers, short. */
export function logValue(v, max = VALUE_MAX) {
  let s = redactSecrets(String(v ?? '')).replace(/[\r\n\t]+/g, ' ').replace(/`/g, "'").trim();
  if (s.length > max) s = `${s.slice(0, max - 1)}…`;
  return s;
}

// ---- Describing an interaction ---------------------------------------------------------------------
const OPT = { SUB: 1, GROUP: 2, USER: 6, CHANNEL: 7, ROLE: 8, MENTIONABLE: 9, ATTACHMENT: 11 };
function formatOptions(list = []) {
  const parts = [];
  for (const o of list) {
    if (o.type === OPT.SUB || o.type === OPT.GROUP) { parts.push(o.name, ...formatOptions(o.options || [])); continue; }
    let v;
    if (o.type === OPT.USER) v = `<@${o.value}>`;
    else if (o.type === OPT.CHANNEL) v = `<#${o.value}>`;
    else if (o.type === OPT.ROLE) v = `<@&${o.value}>`;
    else if (o.type === OPT.MENTIONABLE) v = `<@${o.value}>`;
    else if (o.type === OPT.ATTACHMENT) v = '[attachment]';
    else v = `\`${logValue(o.value)}\``;
    parts.push(`${o.name}:${v}`);
  }
  return parts;
}

/** -> { kind, what } or null (autocomplete and other noise are not logged). */
export function describeInteraction(i) {
  if (i.isAutocomplete?.()) return null;
  if (i.isChatInputCommand?.()) return { kind: i.command?.defaultMemberPermissions?.bitfield ? 'staff slash' : 'slash', what: [`/${i.commandName}`, ...formatOptions(i.options?.data)].join(' ') };
  if (i.isContextMenuCommand?.()) {
    const target = i.targetId ? (i.isUserContextMenuCommand?.() ? `<@${i.targetId}>` : `message ${i.targetId}`) : '';
    return { kind: 'context menu', what: `${logValue(i.commandName)}${target ? ` on ${target}` : ''}` };
  }
  if (i.isButton?.()) return { kind: 'button', what: `\`${logValue(i.customId)}\`` };
  if (i.isAnySelectMenu?.() || i.isStringSelectMenu?.()) return { kind: 'select', what: `\`${logValue(i.customId)}\` = ${(i.values || []).map((v) => `\`${logValue(v, 60)}\``).join(', ')}` };
  if (i.isModalSubmit?.()) {
    const fields = [];
    try { for (const [id, f] of i.fields?.fields || []) fields.push(`${logValue(id, 40)}:\`${logValue(f?.value, 80)}\``); } catch { /* old discord.js shape */ }
    return { kind: 'modal', what: `\`${logValue(i.customId)}\`${fields.length ? ` ${fields.join(' ')}` : ''}` };
  }
  return { kind: `type ${i.type}`, what: logValue(i.customId || i.commandName || '') };
}

const ts = (ms) => `<t:${Math.floor(ms / 1000)}:T>`;
const ICON = { ok: '✅', error: '❌', 'no response': '⚠️' };
export function interactionLine({ at, userId, kind, what, channelId, result }) {
  return `${ICON[result] || '•'} ${ts(at)} <@${userId}> (\`${userId}\`) ${kind} ${what}${channelId ? ` · <#${channelId}>` : ''} · **${result}**`;
}

// ---- Audit log (only arrives when the bot has View Audit Log) --------------------------------------
const AUDIT_NAMES = {
  1: 'server settings changed', 10: 'channel created', 11: 'channel changed', 12: 'channel deleted',
  13: 'channel permission added', 14: 'channel permission changed', 15: 'channel permission removed',
  20: 'member kicked', 21: 'members pruned', 22: 'member banned', 23: 'member unbanned', 24: 'member changed',
  25: 'member roles changed', 26: 'member moved', 27: 'member disconnected', 28: 'bot added',
  30: 'role created', 31: 'role changed', 32: 'role deleted', 40: 'invite created', 42: 'invite deleted',
  50: 'webhook created', 51: 'webhook changed', 52: 'webhook deleted', 72: 'message deleted', 73: 'messages bulk deleted',
  80: 'integration created', 82: 'integration deleted', 121: 'command permissions changed', 140: 'automod rule created',
  141: 'automod rule changed', 142: 'automod rule deleted', 143: 'automod blocked a message',
};
const MEMBER_TARGET = new Set([20, 22, 23, 24, 25, 26, 27, 28]);
export function auditLine(e, at = Date.now()) {
  const name = AUDIT_NAMES[e.action];
  if (!name) return null;
  const target = e.targetId ? (MEMBER_TARGET.has(e.action) ? `<@${e.targetId}>` : (e.action >= 10 && e.action <= 15 ? `<#${e.targetId}>` : (e.action >= 30 && e.action <= 32 ? `<@&${e.targetId}>` : `\`${e.targetId}\``))) : '';
  const changes = (e.changes || []).slice(0, 4).map((c) => {
    if (c.key === '$add' || c.key === '$remove') return `${c.key === '$add' ? '+' : '-'}${(c.new || []).map((r) => `<@&${r.id}>`).join(' ')}`;
    const show = (v) => (v == null ? '-' : `\`${logValue(typeof v === 'object' ? JSON.stringify(v) : v, 40)}\``);
    return `${logValue(c.key, 30)} ${show(c.old)}→${show(c.new)}`;
  });
  const reason = e.reason ? ` · reason: \`${logValue(e.reason, 80)}\`` : '';
  return `📋 ${ts(at)} audit: <@${e.executorId}> ${name}${target ? ` ${target}` : ''}${changes.length ? ` (${changes.join('; ')})` : ''}${reason}`;
}

export function antinukeLine(r, at = Date.now()) {
  const who = r.isWebhook ? `webhook \`${r.executor}\`` : `<@${r.executor}> (\`${r.executor}\`)`;
  const done = (r.undone || []).slice(0, 5).map((x) => logValue(x, 80)).join('; ');
  return `🛡️ ${ts(at)} anti-nuke: ${who} tripped **${logValue(r.label, 60)}** (${r.count}/${r.max} in ${r.windowSec}s)${r.first ? ' · punished' : ''}${done ? ` · undone: ${done}` : ''}`;
}

/** Splits lines into messages under Discord's 2000-char limit (one long line is cut, never split mid-message). */
export function packLines(lines, max = MAX_MSG) {
  const out = []; let cur = '';
  for (let l of lines) {
    if (l.length > max) l = `${l.slice(0, max - 1)}…`;
    if (cur && cur.length + 1 + l.length > max) { out.push(cur); cur = ''; }
    cur = cur ? `${cur}\n${l}` : l;
  }
  if (cur) out.push(cur);
  return out;
}

// ---- The logger ------------------------------------------------------------------------------------
/**
 * send(channelId, content) posts one message (tests pass a fake). getChannelId() reads config/kv at call time.
 * settleMs: how long after an interaction arrives its result is decided (ack seen, no error logged).
 */
export function createCommandLog({ send, getChannelId, now = () => Date.now(), flushMs = 4000, settleMs = 8000, maxMessagesPerFlush = 4, log = console } = {}) {
  const queue = [];
  let dropped = 0;
  let timer = null;
  let flushing = false;
  const als = new AsyncLocalStorage();

  function push(line) {
    if (!line) return;
    queue.push(line);
    if (queue.length > MAX_QUEUE) { queue.shift(); dropped++; }
    if (!timer) timer = setTimeout(() => { timer = null; flush().catch(() => {}); }, flushMs);
    timer.unref?.();
  }

  async function flush() {
    if (flushing || !queue.length) return 0;
    const id = getChannelId();
    if (!id) return 0;                             // not set up yet: keep queuing (capped)
    flushing = true;
    let sent = 0;
    try {
      const lines = queue.splice(0, queue.length);
      if (dropped) { lines.unshift(`⚠️ ${dropped} older log line(s) dropped (queue full)`); dropped = 0; }
      const msgs = packLines(lines);
      let i = 0;
      for (; i < msgs.length && i < maxMessagesPerFlush; i++) {
        try { await send(id, msgs[i]); sent++; }
        catch (e) { log.warn?.('[command-log] post failed:', e?.code || e?.message || e); break; }
      }
      if (i < msgs.length) {                       // rest (or failed) goes back to the front, retried next flush
        queue.unshift(...msgs.slice(i).join('\n').split('\n'));
        if (!timer) { timer = setTimeout(() => { timer = null; flush().catch(() => {}); }, flushMs * 2); timer.unref?.(); }
      }
    } finally { flushing = false; }
    return sent;
  }

  /** Track one interaction: first ack, errors logged while handling it, result decided after settleMs. */
  function track(i) {
    const d = describeInteraction(i);
    if (!d) return null;
    const ctx = { acked: false, errors: 0 };
    for (const name of ['deferReply', 'deferUpdate', 'reply', 'update', 'showModal']) {
      const orig = i[name];
      if (typeof orig !== 'function') continue;
      i[name] = function tracked(...args) {
        const p = orig.apply(this, args);
        Promise.resolve(p).then(() => { ctx.acked = true; }, () => { ctx.errors++; });
        return p;
      };
    }
    const entry = { at: i.createdTimestamp || now(), userId: i.user?.id || i.member?.user?.id || '?', kind: d.kind, what: d.what, channelId: i.channelId };
    const t = setTimeout(() => {
      const result = ctx.errors ? 'error' : (ctx.acked || i.replied || i.deferred) ? 'ok' : 'no response';
      push(interactionLine({ ...entry, result }));
    }, settleMs);
    t.unref?.();
    return ctx;
  }

  /**
   * Runs every InteractionCreate listener inside a context, so an error any handler logs (console.error /
   * console.warn from logHandlerError and friends) while handling it marks that interaction as "error".
   */
  function attach(client, Events) {
    const origEmit = client.emit;
    client.emit = function emit(event, ...args) {
      if (event === Events.InteractionCreate && args[0]) {
        let ctx = null;
        try { ctx = track(args[0]); } catch (e) { log.error?.('[command-log] track failed:', e?.message || e); }
        if (ctx) return als.run(ctx, () => origEmit.call(this, event, ...args));
      }
      return origEmit.call(this, event, ...args);
    };
    for (const level of ['error', 'warn']) {
      const orig = console[level];
      console[level] = function marked(...a) {
        const ctx = als.getStore();
        if (ctx && !(level === 'warn' && String(a[0]).startsWith('[ack]') && !/FAILED/.test(String(a[0])))) ctx.errors++;
        return orig.apply(console, a);
      };
    }
    const onAudit = (entry, guild) => {
      try { push(auditLine({ action: entry.action, executorId: entry.executorId, targetId: entry.targetId, changes: entry.changes, reason: entry.reason }, entry.createdTimestamp || now())); }
      catch (e) { log.warn?.('[command-log] audit line failed:', e?.message || e); }
    };
    client.on(Events.GuildAuditLogEntryCreate, onAudit);
    return () => { client.emit = origEmit; client.off(Events.GuildAuditLogEntryCreate, onAudit); };
  }

  return {
    attach, track, flush, push,
    event: (text) => push(`🤖 ${ts(now())} ${text}`),
    antinuke: (r) => push(antinukeLine(r, r?.at || now())),
    get pending() { return queue.length; },
    stop() { if (timer) clearTimeout(timer); timer = null; },
  };
}
