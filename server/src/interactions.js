// Interaction helpers: Discord gives us 3 s to acknowledge (defer/reply/update/showModal),
// so we measure how long the first ack took and keep the REST connection to discord.com warm.
import { RESTJSONErrorCodes } from 'discord.js';

const GONE = new Set([RESTJSONErrorCodes.UnknownInteraction, RESTJSONErrorCodes.InteractionHasAlreadyBeenAcknowledged]);

/** 10062 Unknown interaction / 40060 already acknowledged: the 3 s window passed or another handler answered. */
export const isGoneInteraction = (e) => GONE.has(e?.code);

const ACK_METHODS = ['deferReply', 'deferUpdate', 'reply', 'update', 'showModal'];

export function interactionLabel(i) {
  if (i.isChatInputCommand?.()) return `/${i.commandName}${i.options?.getSubcommand?.(false) ? ` ${i.options.getSubcommand(false)}` : ''}`;
  return i.customId || i.commandName || `type${i.type}`;
}

/**
 * Wrap the ack methods of one interaction so the first ack logs its latency
 * (time since Discord created the interaction -> our ack request finished).
 * Must run before the real handlers (register this listener first).
 */
export function instrumentInteraction(i, { log = console, now = () => Date.now(), slowMs = 2000 } = {}) {
  let acked = false;
  const label = interactionLabel(i);
  const received = now();
  for (const name of ACK_METHODS) {
    const orig = i[name];
    if (typeof orig !== 'function') continue;
    i[name] = async function wrapped(...args) {
      if (acked) return orig.apply(this, args);
      acked = true;
      const start = now();
      try {
        const r = await orig.apply(this, args);
        const total = now() - i.createdTimestamp;
        const line = `[ack] ${label} ${name} total=${total}ms (gateway=${received - i.createdTimestamp}ms handler=${start - received}ms request=${now() - start}ms)`;
        (total > slowMs ? log.warn : log.log).call(log, line);
        return r;
      } catch (e) {
        log.warn(`[ack] ${label} ${name} FAILED after ${now() - i.createdTimestamp}ms: ${e?.code || ''} ${e?.message || e}`);
        throw e;
      }
    };
  }
  return i;
}

/** Log a handler error; an expired interaction is logged as one line instead of a stack trace. */
export function logHandlerError(log, prefix, err) {
  if (isGoneInteraction(err)) log.warn(`${prefix}: interaction expired before we answered (${err.code})`);
  else log.error(`${prefix}:`, err);
}
