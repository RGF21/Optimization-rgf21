# RGF21 architecture

This document goes one level deeper than the README. Every statement refers to code in this repository.

![Architecture](architecture.png)

Source of the diagram: [`architecture.mmd`](architecture.mmd) (Mermaid).

## 1. Components and boundaries

| Component | Runs where | Talks to | Code |
|---|---|---|---|
| RGF21 app | User's PC, PowerShell 5.1 (admin) | `bot.rgf21.com` API, Discord OAuth (loopback redirect) | `app/rgf21.cmd` |
| RGF21.exe launcher | User's PC, .NET Framework 4.8 | `rgf21.com/api/version`, `rgf21.com/releases/*` | `app/launcher/` |
| nginx | VPS | Node on `127.0.0.1:3000` | `server/deploy/nginx-*.conf` |
| Node service | VPS, systemd, user `calibot` | Stripe API, Discord API (REST + Gateway), X/FxTwitter, SQLite | `server/src/` |
| SQLite DB | VPS, `data/premium.db` (WAL) | Node only | `server/src/db.js` |

There is **one Node.js process** (`src/index.js`). It starts, in order: config → database → Stripe client →
Discord client → webhook handler → signing key → pack stores → Express app (`listen` on `HOST:PORT`) →
Discord login. When the Discord client is ready it starts the timers (expiry sweep, digest, pack watchers,
anti-nuke, X watcher, sales queue flush) and posts a deploy notice. `SIGTERM` stops timers, closes HTTP,
Discord and the database cleanly (systemd sends it on `restart`).

Why a single process: one VPS, low traffic, and the webhook, bot and site share the same database and role
logic. SQLite with a single writer avoids any distributed-locking problem. The trade-off (no horizontal
scaling, in-memory rate limiters) is acceptable at this size and listed in the roadmap.

## 2. Network and hostnames

```
Internet ──► Cloudflare DNS (A records, DNS only) ──► VPS public IP
             ufw: allow 22/tcp (OpenSSH), 80/tcp, 443/tcp (v4 + v6)
             nginx :80  → 301 to https (certbot-managed)
             nginx :443 → rgf21.com      → proxy 127.0.0.1:3000 (+ /assets/ served from disk)
                          www.rgf21.com  → 301 https://rgf21.com
                          bot.rgf21.com  → proxy 127.0.0.1:3000 (API + Stripe webhook)
Node :3000 bound to 127.0.0.1 only (not reachable from outside)
```

- Express has `trust proxy = loopback`, so `req.ip` is the real client IP from `X-Forwarded-For` only when
  the request comes from nginx on the same host.
- The site router only answers for the site host (`rgf21.com` / `www`); other hosts fall through to the API
  routes. `GET /` on `bot.rgf21.com` redirects to the website.
- `proxy_request_buffering off` on the API host and the webhook route reading `express.raw()` keep the exact
  bytes Stripe signed.
- Outbound connections prefer IPv4 (`/etc/gai.conf` precedence + `NODE_OPTIONS=--dns-result-order=ipv4first`),
  see [Problems solved](EXPLANATION-EN.md#6-problems-i-solved).

## 3. HTTP surface

| Method + path | Host | Auth | Purpose | File |
|---|---|---|---|---|
| `POST /stripe/webhook` | bot | Stripe signature | Payment events → Premium time | `server.js`, `webhook.js` |
| `POST /api/premium/verify` | bot | Discord token (checked with Discord) | Bind PC, issue signed token | `hwid.js` |
| `POST /api/premium/pack` | bot | Signed token (Bearer) | Encrypted Premium pack | `pack.js` |
| `POST /api/premium/undo` | bot | Discord token, must have had Premium | Revert-only data | `pack.js` |
| `POST /api/free/pack` | bot | Discord token | Encrypted, signed free pack | `free-pack.js` |
| `GET /health` | both | none | `{"ok":true}` | `server.js` |
| `GET /api/version`, `/releases/:name` | site | none (rate limited) | Launcher update feed + signed files | `site.js`, `release.js` |
| `GET /auth/login`, `/auth/callback`, `POST /auth/logout` | site | OAuth2 state cookie / CSRF | Discord sign-in | `site.js` |
| `POST /checkout`, `POST /billing` | site | Session + CSRF + Origin | Stripe Checkout / Billing portal | `site.js`, `checkout.js` |
| `GET /`, `/windows-tweaks`, `/install`, `/fresh-install`, `/changelog`, `/status`, `/support`, `/account`, `/success`, legal pages | site | optional session | Pages | `site-pages.js` |
| `GET /download`, `/download/cmd` | site | none (rate limited) | `RGF21.exe` / bare `.cmd` | `site.js` |

Body limits: webhook 1 MB raw; API JSON 4–8 KB; forms 2 KB; nginx `client_max_body_size` 16 KB on the site.
Malformed JSON returns `400 {"error":"bad_request"}`; other errors `500 {"error":"server_error"}` without
stack traces.

## 4. Data model (SQLite)

Created and migrated in `server/src/db.js` (`CREATE TABLE IF NOT EXISTS` + `ALTER TABLE … ADD COLUMN` when a column is missing,
so the same code upgrades an old database on start).

| Table | Key columns | Used for |
|---|---|---|
| `users` | `discord_id` PK, `expires_at` (ms), `stripe_customer_id`, `subscription_id`, `subscription_status`, `plan`, `has_role`, `hwid`, `hwid_bound_at`, `hwid_reset_at`, `ref_code` | Premium state per Discord user |
| `processed_events` | `event_id` PK | Stripe idempotency |
| `payments` | `discord_id`, `event_id`, `kind`, `amount`, `old_expires`, `new_expires`, `days` | Audit log of every time change; refunds remove exactly `days` |
| `pack_fetches` | `discord_id`, `ip`, `result`, `fetch_id`, `pack_version`, `app_version` | Who received which pack (leak tracing, abuse) |
| `tickets` | `user_id`, `channel_id`, `status`, … + partial unique index "one open ticket per user" | Support tickets |
| `referrals` | `referred_id` PK, `referrer_id`, `status`, `rewarded` | Referral program (one referral per person, ever) |
| `sales_posts` | `event_id` PK, `payload`, `posted_at`, `attempts` | Outbox for the staff `#sales` channel |
| `update_queue`, `kv`, `x_posts`, … | | Daily digest queue, snapshots, X post dedupe |

Time is stored as Unix milliseconds. Premium is active when `expires_at > now`.

**Time stacking** (`premium.js`): `extendExpiry = max(now, current) + days`. A refund uses
`shortenExpiry = max(now, current − days)`.

## 5. Payment flow (state machine)

| Stripe event | Condition | Effect |
|---|---|---|
| `checkout.session.completed` | `mode=subscription` | Link customer + subscription + plan to the Discord ID; referral bookkeeping. **No time** (the invoice adds it). |
| `checkout.session.completed` | `mode=payment`, paid | Add 31 days (one-time mode) |
| `invoice.paid` | `billing_reason` ∈ {`subscription_create`, `subscription_cycle`} | Add the plan's days (31/92/366) found from the price ID on the invoice line; queue `#sales` "new"/"renewal" |
| `invoice.paid` | other reasons (e.g. proration) | Ignored |
| `customer.subscription.updated` | | Status (`canceling` when cancel-at-period-end), plan; `#sales` only when the cancel state flips |
| `customer.subscription.deleted` | | Status `canceled`; paid time **kept** until expiry |
| `charge.refunded` | full refund | Remove the days that payment added; revoke role if expired; claw back referral reward |
| `charge.refunded` | partial | Logged, time unchanged |

The Discord user is found from (in order): Checkout `client_reference_id`/metadata, invoice/subscription
metadata, the stored Stripe customer ID, or by retrieving the subscription from Stripe. If it can't be found
the handler **throws** → HTTP 500 → Stripe retries later.

**Transaction pattern** (`webhook.js`):
1. Async lookups first (they can't run inside a synchronous SQLite transaction).
2. One `db.transaction()` that first inserts the event ID (`markEvent`; returns false on duplicate) and then
   makes every DB change and queues the sales post.
3. After commit, run the side-effects (`tx.after`): give/remove role, DM, staff log, flush `#sales`.
   Failures there only leave `has_role = 0`, which the hourly sweep repairs.

## 6. Licensing flow

See [SECURITY.md](SECURITY.md) for the cryptography. In short:

```
App start ─► Discord sign-in (loopback OAuth) ─► POST /api/free/pack ─► main window
         └─► POST /api/premium/verify {accessToken, hwid}
                 ├─ not Premium → {premium:false}
                 ├─ first PC → bind hwid → signed token
                 ├─ same PC → signed token
                 └─ other PC → 403 hwid_mismatch (use /resetpc)
         └─► POST /api/premium/pack (Bearer token, hwid, fresh RSA public key) → sealed pack → memory only
Every 3 h while open: re-verify. Offline: last signed token counts for 24 h.
```

## 7. Discord bot

- **Intents**: Guilds, GuildMembers (privileged, for "give the role when a buyer joins"), GuildMessages +
  MessageContent (vouches, @everyone spam), GuildModeration (audit log for anti-nuke).
- **Interaction latency**: Discord requires an acknowledgement within 3 s. `interactions.js` wraps the first
  ack of every interaction and logs its latency; `index.js` keeps the HTTPS connection to Discord warm with an
  unauthenticated `GET /gateway` every 40 s; `bot.js` tunes the undici connection pool (longer keep-alive,
  fast connect timeout).
- **Idempotent server setup**: `scripts/setup-discord.js` creates/edits roles, categories, channels,
  permission overwrites and the bot's info embeds by name; re-running it changes only what differs
  (`--dry-run` prints the plan). It never deletes (except one retired channel) and never pings.
- **Channel names** may carry an emoji prefix (`🎫・open-a-ticket`); `channel-names.js` matches the plain name.

## 8. Releases and auto-update

1. `scripts/publish-release.js` hashes the new `.cmd` (and optionally `RGF21.exe`), signs
   `cali-tweaks-update|v1|<kind>|<version>|<sha256>` with the update key (RSA PKCS#1 v1.5, SHA-256), copies the
   files to `downloads/releases/` and writes `downloads/version.json`. It queues the public `#updates` note for
   the daily digest and posts full details to `#staff-updates`.
2. `RGF21.exe` on every start: `GET /api/version` (6 s timeout) → if newer, download (60 s timeout, 64 MB cap) →
   check SHA-256 and signature with the public key compiled into the exe → write next to the target and swap
   with a rename (never a half-written app) → start the app. Offline or any failure: start the installed copy.
3. The launcher updates itself the same way (`kind = launcher`), so a file signed as "app" can't be installed
   as the launcher, and a signature can't be replayed under another version.

## 9. Scheduled work inside the process

| Job | Interval | File |
|---|---|---|
| Expiry sweep: remove role from expired users, re-give role to paid users missing it, reminder DMs | on start + every 60 min | `sweep.js` |
| `#sales` outbox flush | after each webhook + every 5 min | `sales.js` |
| Daily `#updates` digest | once a day at 20:00 Europe/Luxembourg, only if queued items exist | `updates.js` |
| Pack watchers (diff → digest queue / `#staff-updates`) | on file change (debounced) | `updates.js`, `staff-updates.js` |
| X watcher | every 3 min, backoff to 30 min on errors | `x-announce.js` |
| REST keep-warm | every 40 s | `index.js` |

## 10. Design decisions (short)

| Decision | Alternatives | Why this one |
|---|---|---|
| PowerShell + WPF app | Electron, C# WinForms/WPF app | Nothing to install, uses the same APIs as the tweaks (registry, services, CIM); one file |
| Server-side Premium pack | Obfuscated code in the app, licence key | A cracked client gets nothing: the content never ships in the download |
| Discord as identity | Email/password accounts | Community is on Discord; no passwords to store; role = entitlement visible to staff |
| SQLite | PostgreSQL/MySQL | One process, one VPS, synchronous transactions → simple and safe idempotency, file backups |
| VPS + systemd | PaaS (Railway/Render), Docker | Learn and control the full stack (DNS, TLS, firewall, service hardening) at low cost; Dockerfile kept for later |
| Stripe Checkout (hosted) | Custom card form | No card data on my server (PCI scope), SCA/3-D Secure handled, subscriptions + portal built in |
| Webhook as source of truth | Trust the success redirect | Redirects can be faked or lost; signed webhooks are retried by Stripe |
