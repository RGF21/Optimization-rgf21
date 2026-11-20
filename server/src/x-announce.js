// New posts from the RGF21 X account (@rgf2104) -> one "@everyone <post URL>" message in #announcements
// (Discord turns the URL into the post embed). Original posts only: replies and reposts are skipped.
//
// Source: with X_BEARER_TOKEN in .env the official X API v2 (user timeline, exclude=replies,retweets).
// Without it, the public FxTwitter API (api.fxtwitter.com, no login, no key). X's own keyless timeline
// endpoint (syndication) answers 429 from servers, so it is not used.
// Dedupe: every post id is stored in x_posts; the first successful poll only records what is there (no spam
// of old posts), and posts older than 48 h are never announced. Polls every 3 min, backing off to 30 min on errors.

export const X_HANDLE = 'rgf2104';
export const KV_X_SEEDED = 'x_seeded_at';
const KV_X_USER_ID = 'x_user_id';
const UA = 'RGF21-bot/1.0 (+https://rgf21.com)';

// Never announced (the old launch post Rafael deleted on 18 Nov 2026).
export const SKIP_POST_IDS = new Set(['2123005649055355355']);
// On the very first run, posts made after this time are still announced (18 Nov 2026 11:50 Luxembourg time).
export const ANNOUNCE_AFTER = Date.UTC(2026, 10, 18, 10, 50, 0);

/** Retry a flaky source a few times inside one poll (FxTwitter answers 404 now and then). */
export async function withRetry(fn, { tries = 3, waitMs = 4000 } = {}) {
  let last;
  for (let i = 0; i < tries; i++) {
    try { return await fn(); } catch (e) { last = e; if (i < tries - 1) await new Promise((r) => setTimeout(r, waitMs)); }
  }
  throw last;
}

export const postUrl = (handle, id) => `https://x.com/${handle}/status/${id}`;
const byId = (a, b) => (BigInt(a.id) < BigInt(b.id) ? -1 : BigInt(a.id) > BigInt(b.id) ? 1 : 0);

/** FxTwitter profile statuses -> [{ id, createdAt }] (original posts only). Throws on any failure. */
export async function fetchFx(handle, { fetchImpl = fetch, timeoutMs = 15_000 } = {}) {
  const r = await fetchImpl(`https://api.fxtwitter.com/2/profile/${encodeURIComponent(handle)}/statuses?count=20`, { headers: { 'User-Agent': UA, Accept: 'application/json' }, signal: AbortSignal.timeout(timeoutMs) });
  if (!r.ok) throw Object.assign(new Error(`fxtwitter ${r.status}`), { status: r.status });
  const j = await r.json();
  if (j?.code !== 200 || !Array.isArray(j.results)) throw new Error(`fxtwitter bad response (code ${j?.code})`);
  return j.results
    .filter((p) => p && p.type === 'status' && /^\d+$/.test(String(p.id)) && !p.replying_to && !p.replying_to_status && !p.reposted_by && !p.retweet
      && String(p.author?.screen_name || '').toLowerCase() === handle.toLowerCase())
    .map((p) => ({ id: String(p.id), createdAt: p.created_timestamp ? p.created_timestamp * 1000 : Date.parse(p.created_at) || null }));
}

/** Official X API v2 -> [{ id, createdAt }] (exclude replies and reposts). Throws on any failure. */
export async function fetchXApi(handle, { bearer, db, fetchImpl = fetch, timeoutMs = 15_000 } = {}) {
  const h = { Authorization: `Bearer ${bearer}`, 'User-Agent': UA };
  let uid = db?.getKv?.(KV_X_USER_ID);
  if (!uid) {
    const r = await fetchImpl(`https://api.x.com/2/users/by/username/${encodeURIComponent(handle)}`, { headers: h, signal: AbortSignal.timeout(timeoutMs) });
    if (!r.ok) throw Object.assign(new Error(`x api user ${r.status}`), { status: r.status });
    uid = (await r.json())?.data?.id;
    if (!uid) throw new Error('x api: user not found');
    db?.setKv?.(KV_X_USER_ID, uid);
  }
  const r = await fetchImpl(`https://api.x.com/2/users/${uid}/tweets?max_results=5&exclude=replies,retweets&tweet.fields=created_at`, { headers: h, signal: AbortSignal.timeout(timeoutMs) });
  if (!r.ok) throw Object.assign(new Error(`x api tweets ${r.status}`), { status: r.status });
  const j = await r.json();
  return (j?.data || []).map((t) => ({ id: String(t.id), createdAt: Date.parse(t.created_at) || null }));
}

/**
 * The watcher. `post(url)` sends the Discord message and returns its id. `source()` returns [{ id, createdAt }].
 */
export function createXWatcher({ db, handle = X_HANDLE, source, post, now = () => Date.now(), log = console,
  intervalMs = 3 * 60_000, maxBackoffMs = 30 * 60_000, maxAgeMs = 48 * 3600_000 }) {
  let timer = null;
  let delay = intervalMs;
  let failures = 0;
  let stopped = false;

  async function flush() {
    let posted = 0;
    for (const row of db.pendingXPosts()) {
      try {
        const id = await post(postUrl(handle, row.post_id));
        db.markXPosted(row.post_id, id || null, now());
        posted++;
      } catch (e) {
        db.markXFailed(row.post_id, e?.message || e);
        log.error?.(`[x] posting ${row.post_id} failed:`, e?.message || e);
      }
    }
    return posted;
  }

  async function poll() {
    const posts = (await source()).sort(byId);
    if (!db.getKv(KV_X_SEEDED)) {
      for (const p of posts) db.addXPost(p.id, !SKIP_POST_IDS.has(p.id) && p.createdAt >= ANNOUNCE_AFTER ? 'queued' : 'seen', p.createdAt, now());
      db.setKv(KV_X_SEEDED, String(now()));
      log.log?.(`[x] first run: recorded ${posts.length} existing post(s) of @${handle}, nothing announced`);
      const posted = await flush();
      return { seeded: posts.length, queued: posted, posted };
    }
    let queued = 0;
    for (const p of posts) {
      const old = SKIP_POST_IDS.has(p.id) || (p.createdAt && now() - p.createdAt > maxAgeMs);
      if (db.addXPost(p.id, old ? 'seen' : 'queued', p.createdAt, now()) && !old) queued++;
    }
    const posted = await flush();
    if (queued) log.log?.(`[x] ${queued} new post(s) of @${handle}, announced ${posted}`);
    return { seeded: 0, queued, posted };
  }

  async function tick() {
    if (stopped) return;
    try {
      await poll();
      failures = 0;
      delay = intervalMs;
    } catch (e) {
      failures++;
      delay = Math.min(maxBackoffMs, intervalMs * 2 ** Math.min(failures, 5));
      // One line per failure streak step; a single 404/5xx from the source is normal now and then.
      if (failures === 1 || failures % 5 === 0) log.warn?.(`[x] poll failed (${failures}x, next try in ${Math.round(delay / 1000)}s): ${e?.message || e}`);
    }
    if (!stopped) { timer = setTimeout(tick, delay); timer.unref?.(); }
  }

  return {
    poll, flush,
    get delay() { return delay; },
    start(firstDelayMs = 15_000) { stopped = false; timer = setTimeout(tick, firstDelayMs); timer.unref?.(); return this; },
    stop() { stopped = true; clearTimeout(timer); },
  };
}

/** Message body: @everyone + the URL; only this message may ping everyone. */
export const announceMessage = (url) => ({ content: `@everyone ${url}`, allowedMentions: { parse: ['everyone'] } });
