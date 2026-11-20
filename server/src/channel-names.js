// Channel names carry an emoji prefix for looks ("🧾・ticket-logs"); code finds channels by the plain name.
/** "🧾・Ticket-Logs" -> "ticket-logs" (lowercase, leading emoji / separators removed). */
export const baseName = (name) => String(name || '').toLowerCase().replace(/^[^\p{L}\p{N}]+/u, '').trim();
/** Is this channel the one called `name` (with or without an emoji prefix)? */
export const isNamed = (channel, name) => !!channel && baseName(channel.name) === String(name || '').toLowerCase();
