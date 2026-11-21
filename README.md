<p align="center">
  <img src="docs/screenshots/banner.png" alt="RGF21 - Windows, tuned for games" width="100%">
</p>

<h1 align="center">RGF21</h1>

<p align="center">
  <b>A Windows gaming optimizer, sold as a subscription, with its whole cloud backend built and run by one student.</b><br>
  Desktop app · website · payments · licensing · Discord community · production VPS
</p>

<p align="center">
  <img alt="Node.js 22" src="https://img.shields.io/badge/Node.js-22-339933?logo=nodedotjs&logoColor=white">
  <img alt="Express 5" src="https://img.shields.io/badge/Express-5-000000?logo=express&logoColor=white">
  <img alt="discord.js 14" src="https://img.shields.io/badge/discord.js-14-5865F2?logo=discord&logoColor=white">
  <img alt="SQLite" src="https://img.shields.io/badge/SQLite-better--sqlite3-003B57?logo=sqlite&logoColor=white">
  <img alt="Stripe" src="https://img.shields.io/badge/Stripe-Checkout%20%2B%20Webhooks-635BFF?logo=stripe&logoColor=white">
  <img alt="PowerShell" src="https://img.shields.io/badge/PowerShell-5.1%20%2B%20WPF-5391FE?logo=powershell&logoColor=white">
  <img alt="C#" src="https://img.shields.io/badge/C%23-.NET%20Framework%204.8-512BD4?logo=dotnet&logoColor=white">
  <img alt="Ubuntu" src="https://img.shields.io/badge/Ubuntu-24.04-E95420?logo=ubuntu&logoColor=white">
  <img alt="nginx" src="https://img.shields.io/badge/nginx-reverse%20proxy-009639?logo=nginx&logoColor=white">
  <img alt="Let's Encrypt" src="https://img.shields.io/badge/Let's%20Encrypt-TLS-003A70?logo=letsencrypt&logoColor=white">
  <img alt="Cloudflare DNS" src="https://img.shields.io/badge/Cloudflare-DNS-F38020?logo=cloudflare&logoColor=white">
  <img alt="Tests" src="https://img.shields.io/badge/tests-141%20(node%3Atest)-brightgreen">
</p>

> **Portfolio / school project** by **Rafael Gonçalves Fernandes** (BTS Cloud Computing, Luxembourg).
> Live at [rgf21.com](https://rgf21.com). This repository is a cleaned copy of the production code:
> every secret, the database, user data and the paid content were removed (see [What is not in this repo](#what-is-not-in-this-repo)).
>
> 🇫🇷 Explication complète pour le jury : [docs/EXPLICATION-FR.md](docs/EXPLICATION-FR.md) ·
> 🇬🇧 Full explanation: [docs/EXPLANATION-EN.md](docs/EXPLANATION-EN.md)

---

## Contents

- [What RGF21 is](#what-rgf21-is)
- [Screenshots](#screenshots)
- [Features](#features)
- [Tech stack](#tech-stack)
- [Architecture](#architecture)
- [How a purchase works (end to end)](#how-a-purchase-works-end-to-end)
- [How licensing and the hardware lock work](#how-licensing-and-the-hardware-lock-work)
- [Deployment](#deployment)
- [Testing](#testing)
- [Project structure](#project-structure)
- [What is not in this repo](#what-is-not-in-this-repo)
- [Roadmap](#roadmap)
- [License](#license)

---

## What RGF21 is

RGF21 (formerly *Cali Tweaks*) is a Windows 10/11 app that applies gaming and responsiveness tweaks
(GPU, game priority, input, power, network, privacy, debloat, startup…) with one click, and makes every
change reversible: each switch shows the **real current state** of the PC, nothing changes until you
press **Apply**, a **restore point** is made first, and turning a switch off puts the Windows default back.

The product has four parts that work together:

| Part | What it is | Where |
|---|---|---|
| **Desktop app** | One-file PowerShell + WPF app (`.cmd` polyglot), plus a small C# launcher `RGF21.exe` that installs it and keeps it updated with signed releases | [`app/`](app) |
| **Website** | [rgf21.com](https://rgf21.com): product pages, pricing, Discord sign-in, account page, Stripe Checkout, changelog, status, fresh-install guide, legal pages | [`server/src/site*.js`](server/src) |
| **API + payments** | Licensing API for the app (hardware-locked signed tokens, encrypted content packs), Stripe webhook that turns payments into Premium time | [`server/src`](server/src) |
| **Discord bot + server** | Premium role, slash commands, support tickets, referrals, vouches, staff sales feed, daily changelog, X → #announcements feed, anti-nuke protection | [`server/src`](server/src) |

Everything server-side is **one Node.js process** on a **Contabo VPS (Ubuntu 24.04)**, behind **nginx** with
**Let's Encrypt** certificates, managed by **systemd**, with DNS on **Cloudflare**.

**Free vs Premium.** The free version has 44 tweaks plus the benchmark, health checks, connection test and
installers. Premium ($10/month, $25/3 months or $75/year) unlocks every page: 197 tweaks in total at the time of
writing (44 free + 153 Premium), GPU tuning, Game Profiles, presets and more.

## Screenshots

| App: Game essentials | App: GPU performance |
|---|---|
| ![Game essentials page](docs/screenshots/app-game-essentials.png) | ![GPU page](docs/screenshots/app-gpu.png) |
| **App: Game Profiles** | **App: Premium page** |
| ![Game profiles](docs/screenshots/app-game-profiles.png) | ![Premium](docs/screenshots/app-premium.png) |

| Website: pricing | Website: free vs Premium | Website: fresh-install guide |
|---|---|---|
| ![Pricing](docs/screenshots/site-pricing.png) | ![Compare](docs/screenshots/site-free-vs-premium.png) | ![Guide](docs/screenshots/site-fresh-install-guide.png) |

*(The user shown in the app screenshots is a demo account.)*

## Features

**Desktop app (Windows)**
- Discord sign-in (OAuth2 on a loopback port), then the app loads its tweaks from the server.
- Tweaks by page: Game essentials, GPU (NVIDIA/AMD), Game Profiles (installed games only), mouse & keyboard,
  power, network, privacy, ads & Start, services, startup apps, debloat, Discord, tools.
- Safe by design: live state detection, pending changes + Apply bar, automatic restore point, per-tweak undo,
  "Windows defaults" button, and an offline undo screen if the server can't be reached.
- Free benchmark (before/after score, FPS capture), connection test, health checks, runtime/driver installers.
- `RGF21.exe` launcher: installs the app to `%LOCALAPPDATA%`, auto-updates the app **and itself**, and only
  accepts files whose SHA-256 **and** RSA signature are valid.

**Website ([rgf21.com](https://rgf21.com))**
- Server-rendered pages (no front-end framework), strict Content-Security-Policy, SEO (sitemap, JSON-LD, canonical URLs).
- "Sign in with Discord" (OAuth2 authorization-code flow), signed HttpOnly session cookie with CSRF token.
- Plan picker (monthly / 3 months / yearly), EU 14-day withdrawal waiver checkbox, Stripe Checkout, Stripe billing portal.
- Account page: Premium status and expiry, payment history, linked PC, personal referral link.
- Changelog and version from the real release files, live status page, step-by-step **fresh Windows install** guide.

**Payments & licensing**
- Stripe Checkout subscriptions; the webhook adds **31 / 92 / 366 days** per paid invoice; time stacks.
- Webhook signature verification, **idempotent** event processing in a single SQLite transaction.
- Refunds take back exactly the days that payment added; cancellations keep the paid time until it runs out.
- **Hardware lock**: one Premium account = one PC; `/resetpc` once every 30 days.
- Premium content is **never shipped in the app**: it is sent per request, encrypted for that request,
  watermarked with the buyer's Discord ID and logged.

**Discord bot**
- Slash commands: `/premium`, `/status`, `/manage`, `/resetpc`, `/referral`, staff `/premiumadmin`, `/ticket`, `/referralinfo`.
- Premium role kept in sync with the database (on payment, on join, hourly sweep; expiry reminder DM).
- Rules gate, ticket system (button → form → private channel → transcript on close), #vouches (1 per 24 h).
- Staff feeds: `#sales` (every purchase/renewal/refund/cancellation), `#staff-updates` (exact pack changes, deploys).
- Public `#updates`: one combined digest per day at 20:00 (Europe/Luxembourg), only if something changed.
- New posts from the RGF21 X account → `#announcements`.
- **Anti-nuke**: watches the audit log; if one member mass-deletes channels/roles, bans, adds bots, etc., the bot
  strips their roles, undoes what it can and alerts staff.
- Referral program: friend gets 10 % off the first payment, referrer gets 30 days once (taken back on refund).

## Tech stack

| Layer | Technology | Why |
|---|---|---|
| App | PowerShell 5.1 + WPF in a `.cmd` polyglot | Ships with every Windows 10/11 PC: nothing to install, one file |
| Launcher | C# on .NET Framework 4.8 | Preinstalled on Windows, tiny `.exe`, built and tested on Linux with the .NET 8 SDK |
| Backend | Node.js 22 (ES modules), Express 5 | One language for site, API, webhook and bot |
| Bot | discord.js 14 | Official-quality Discord library (gateway + REST) |
| Database | SQLite via better-sqlite3 (WAL) | Zero-admin, synchronous transactions → simple idempotency; fits one VPS |
| Payments | Stripe Checkout, Billing portal, webhooks | PCI handled by Stripe, subscriptions and refunds built in |
| Auth | Discord OAuth2 | The community already lives on Discord; Premium role = Discord account |
| Crypto | Node `crypto` / .NET `RSACryptoServiceProvider` | RSA-SHA256 tokens, RSA-OAEP + AES-256-CBC + HMAC-SHA256 packs, signed updates |
| Hosting | Contabo VPS, Ubuntu 24.04, systemd, nginx, certbot, ufw, fail2ban | Full control, low cost, real sysadmin practice |
| DNS | Cloudflare (DNS only) | Fast DNS, easy records; no proxy so TLS ends on my own nginx |
| Tests | `node:test` (141 tests), C# console tests for the launcher | No extra test framework needed |

## Architecture

```mermaid
flowchart TB
  subgraph PC["User's Windows PC"]
    EXE["RGF21.exe<br/>launcher + auto-updater<br/>(C#, .NET Framework 4.8)"]
    APP["RGF21 app<br/>PowerShell 5.1 + WPF (.cmd)"]
    EXE -- "checks SHA-256 + RSA signature,<br/>then starts" --> APP
  end

  DNS["Cloudflare DNS (DNS only, no proxy)<br/>rgf21.com, www, bot.rgf21.com → A records → VPS"]

  subgraph VPS["Contabo VPS · Ubuntu 24.04 · ufw allows 22 / 80 / 443"]
    NGX["nginx<br/>HTTPS (Let's Encrypt, certbot)<br/>HSTS · rate limit · static assets"]
    subgraph NODE["Node.js 22 · one systemd service (user calibot, sandboxed)"]
      SITE["Website<br/>Express 5 · Discord OAuth2 · account page"]
      API["App API<br/>/api/premium/verify · /pack · /undo<br/>/api/free/pack · /api/version"]
      WH["Stripe webhook<br/>signature check · idempotent"]
      BOT["Discord bot (discord.js 14)<br/>roles · tickets · vouches · referrals<br/>anti-nuke · X feed"]
      JOBS["Background jobs<br/>hourly expiry sweep · daily #updates digest<br/>#sales queue"]
    end
    DB[("SQLite (better-sqlite3, WAL)<br/>users · payments · events · tickets<br/>referrals · pack_fetches")]
    SEC["Private, never in git<br/>.env · signing keys · content packs"]
  end

  STRIPE["Stripe<br/>Checkout · Billing portal"]
  DISCORD["Discord API<br/>OAuth2 · Gateway · REST"]
  X["X API / FxTwitter"]

  APP -. "DNS lookup" .-> DNS
  APP -- "HTTPS (JSON)" --> NGX
  EXE -- "HTTPS: version + signed releases" --> NGX
  NGX -- "reverse proxy → 127.0.0.1:3000" --> NODE
  SITE -- "create Checkout session" --> STRIPE
  STRIPE -- "signed webhook events" --> NGX
  SITE -- "OAuth2 code → token" --> DISCORD
  API -- "users/@me (who owns this token?)" --> DISCORD
  BOT <--> DISCORD
  BOT -- "poll every 3 min" --> X
  NODE --> DB
  NODE --> SEC
```

Rendered version: [docs/architecture.png](docs/architecture.png) · Deeper detail: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)

Two hostnames point at the same VPS: **`rgf21.com`** (website, served through the site router) and
**`bot.rgf21.com`** (app API + Stripe webhook). nginx terminates TLS and proxies both to the Node process,
which only listens on `127.0.0.1:3000`.

## How a purchase works (end to end)

```mermaid
sequenceDiagram
  autonumber
  actor U as Buyer
  participant S as rgf21.com (Express)
  participant D as Discord
  participant ST as Stripe
  participant DB as SQLite
  participant B as Discord bot
  participant A as RGF21 app

  U->>S: Buy Premium (plan)
  S->>D: OAuth2 authorize (identify + guilds.join, state cookie)
  D-->>S: /auth/callback?code&state
  S->>D: exchange code → token, GET users/@me, add to server, revoke token
  S-->>U: signed session cookie → account page
  U->>S: POST /checkout (CSRF token + EU waiver ticked)
  S->>ST: create Checkout Session (allow-listed price, client_reference_id = Discord ID)
  ST-->>U: Stripe-hosted payment page
  U->>ST: pays
  ST->>S: webhook checkout.session.completed / invoice.paid (signed)
  S->>DB: ONE transaction: mark event id + add 31/92/366 days + log payment + queue #sales post
  S->>B: after commit: give Premium role, DM "payment received"
  U->>S: /success page refreshes until Premium is active
  A->>S: POST /api/premium/verify (Discord token + hashed PC id)
  S-->>A: signed token (Premium until …) → app unlocks Premium pages
```

1. **Sign-in.** The buyer signs in with Discord (authorization-code flow). The `state` value lives in a signed,
   10-minute cookie. The server exchanges the code with the client secret, reads the user, optionally adds
   them to the Discord server, then **revokes the Discord token** (it is never stored) and sets a 7-day
   signed `HttpOnly; SameSite=Lax` session cookie that also carries a CSRF token.
2. **Checkout.** On the account page the buyer picks a plan and must tick the EU withdrawal-waiver box.
   `POST /checkout` checks the CSRF token and `Origin`, rate-limits, then `createCheckout()` only accepts
   price IDs from the server config (plan allow-list), refuses a second running subscription, applies a
   referral coupon if eligible and puts the Discord ID in `client_reference_id` and in the metadata.
3. **Payment.** Stripe hosts the card form (the server never sees card data).
4. **Webhook.** Stripe calls `POST /stripe/webhook`. The route reads the **raw body** (registered before any
   JSON parser) and checks the `Stripe-Signature` header. The handler then, inside **one SQLite transaction**,
   records the event ID (a duplicate delivery is ignored), adds the plan's days on top of any time left,
   logs the payment and queues the `#sales` post. Discord calls happen **after** the commit; if Discord is
   down, the hourly sweep gives the role later, so a payment is never lost. An error returns 500 so Stripe retries.
5. **Renewals, cancellations, refunds.** `invoice.paid` (`subscription_cycle`) adds a new period;
   proration invoices add nothing. Cancelling keeps paid time until it expires. A full refund removes
   exactly the days that payment added (and a referral reward if it was the referred friend's first purchase).
6. **In the app.** The app calls `/api/premium/verify` and receives a signed token; Premium pages unlock.

## How licensing and the hardware lock work

Full detail and threat model: [docs/SECURITY.md](docs/SECURITY.md).

- **Identity** comes from Discord: the app sends the user's own Discord access token, and the server asks
  Discord who it belongs to (`GET /users/@me`), so nobody can claim someone else's account.
- **PC identity**: the app computes `SHA-256(app salt | MachineGuid | motherboard serial | system-drive volume serial)`.
  Only the hash is sent; the server never sees the raw values.
- **Entitlement** comes only from the server database (`expires_at`), never from the client.
- **Binding**: the first successful verify with active Premium binds the PC hash (race-safe conditional update);
  any other PC gets `403 hwid_mismatch` until the user runs `/resetpc` (once every 30 days; staff can override).
- **Signed token**: the server returns `CALIP1.<claims>.<RSA-SHA256 signature>` with the Discord ID, PC hash and
  expiry (max 7 days and never past the Premium end). The app holds only the **public key**: it can check a
  token but cannot make one. It allows a 24 h offline grace.
- **Premium content is server-side.** The app creates a fresh RSA key pair in memory and calls
  `/api/premium/pack` with its token. The server re-checks everything (signature, age, PC, active Premium,
  token issued after the latest PC binding), then returns the pack **sealed for that one request**
  (RSA-OAEP → AES-256-CBC + HMAC-SHA256 bound to a nonce and the PC hash), **watermarked** with the buyer's
  Discord ID and a fetch ID, and logs the fetch. The app keeps it in memory only.
- **Updates are signed** with a separate key: the launcher installs a file only if its SHA-256 matches
  `version.json` **and** the RSA signature over `cali-tweaks-update|v1|<kind>|<version>|<sha256>` verifies.

## Deployment

Production runs directly on the VPS (no container), as a hardened **systemd** service.
Step-by-step operator guide: [server/OPERATIONS.md](server/OPERATIONS.md).

| Piece | Setup |
|---|---|
| **VPS** | Contabo, Ubuntu 24.04 LTS. SSH key-only (no passwords), fail2ban, unattended security upgrades, `ufw` allowing only 22/80/443 |
| **Runtime** | Node.js 22, code in `/opt/cali-premium-bot`, dedicated system user `calibot` |
| **systemd** | [`deploy/cali-premium-bot.service`](server/deploy/cali-premium-bot.service): `Restart=always`, `NoNewPrivileges`, `ProtectSystem=strict`, `ProtectHome`, `PrivateTmp`, write access only to `data/`, `NODE_OPTIONS=--dns-result-order=ipv4first` |
| **nginx** | [`nginx-site.conf`](server/deploy/nginx-site.conf) (rgf21.com: HSTS, gzip, static `/assets/` from disk, `limit_req` 10 r/s burst 40, `www` → apex 301) and [`nginx-bot.conf`](server/deploy/nginx-bot.conf) (bot.rgf21.com: API + webhook, request buffering off) |
| **TLS** | Let's Encrypt via certbot (nginx plugin), auto-renewed by `certbot.timer`; HTTP → HTTPS redirects managed by certbot |
| **DNS** | Cloudflare, *DNS only*: `A` records for `rgf21.com`, `www.rgf21.com`, `bot.rgf21.com` → VPS |
| **Secrets** | `.env` (mode 600, owner `calibot`) + private keys in `data/` (mode 600). See [`.env.example`](server/.env.example) |
| **Stripe** | Webhook endpoint `https://bot.rgf21.com/stripe/webhook` |
| **Releases** | `node scripts/publish-release.js rgf21.cmd --exe RGF21.exe --notes "…"` signs and publishes; every launcher picks it up on next start |

Deploying a server change:

```bash
# on the VPS, after copying the new code
cd /opt/cali-premium-bot
sudo -u calibot npm ci --omit=dev
sudo -u calibot npm run check && sudo -u calibot npm test
sudo systemctl restart cali-premium-bot
journalctl -u cali-premium-bot -n 50 --no-pager      # look for "[discord] logged in" and "[http] listening"
curl -s https://bot.rgf21.com/health                  # {"ok":true}
```

On every start the bot posts to the staff-only `#staff-updates` channel which server files changed since the
previous start, so a deploy that was copied but never restarted is visible right away.

A `Dockerfile` is included (non-root `node` user, data volume) for local runs or a future move to containers.

## Testing

```bash
cd server
npm ci
npm run check     # node --check on every module (syntax)
npm test          # node --test test/*.test.js
```

- **141 tests** across 16 files: webhook idempotency and plan days, refunds, referrals, HWID binding and
  rate limits, token forgery, pack encryption/tamper detection, free pack, website (OAuth, CSRF, checkout,
  security headers, SEO pages), tickets, vouches, sales feed, daily digest, signed releases, anti-nuke, X feed.
- External services are **injected** (fake Stripe, fake `fetch` for Discord, in-memory SQLite, fake clock),
  so the tests run offline in about 2 seconds.
- On a fresh clone, the 2 tests that check the size of the *private* content packs are skipped automatically and the
  others use the small example packs in [`server/examples/`](server/examples). With the private packs present
  (production), all 141 pass.
- Launcher: `app/launcher/tests` (C# console tests for version compare, SHA-256 and signature checks, signed by
  the server's own `release.js` via `make-fixtures.mjs`).

## Project structure

```text
.
├── README.md
├── LICENSE
├── app/
│   ├── rgf21.cmd                 # the Windows app (v4.4.1): batch header + PowerShell/WPF, one file
│   ├── README.md
│   └── launcher/                 # RGF21.exe (C#, .NET Framework 4.8)
│       ├── src/Program.cs        # splash UI, install/update flow, start the app
│       ├── src/UpdateCore.cs     # version compare, SHA-256 + RSA signature checks, atomic install
│       ├── src/Keys.cs           # PUBLIC update key only
│       └── tests/                # C# tests + fixtures signed by server/src/release.js
├── server/
│   ├── src/
│   │   ├── index.js              # entry: DB + Stripe + bot + HTTP + timers
│   │   ├── config.js             # .env → config (validated)
│   │   ├── db.js                 # SQLite schema + migrations + queries
│   │   ├── server.js             # Express app: webhook (raw body), API routes, errors
│   │   ├── webhook.js            # Stripe events → Premium time (idempotent)
│   │   ├── checkout.js plans.js premium.js referral.js
│   │   ├── hwid.js               # /api/premium/verify, signed tokens, rate limiter
│   │   ├── pack.js free-pack.js  # encrypted per-request content packs + validators
│   │   ├── release.js            # signed app/launcher releases
│   │   ├── site.js site-pages.js site-data.js session.js   # rgf21.com
│   │   ├── bot.js commands.js interactions.js sweep.js
│   │   ├── tickets.js vouches.js sales.js updates.js staff-updates.js referral-admin.js
│   │   ├── antinuke.js x-announce.js channel-names.js fresh-install-links.js
│   ├── test/                     # 16 test files, node:test
│   ├── scripts/                  # setup-discord.js, publish-release.js, key generators, validators
│   ├── site/assets/              # CSS, JS, fonts (OFL), images
│   ├── deploy/                   # systemd unit, nginx configs, gai.conf snippet, backup script
│   ├── examples/                 # example Premium/free packs (the real ones are private)
│   ├── .env.example              # every setting, placeholder values only
│   ├── Dockerfile
│   ├── OPERATIONS.md             # operator guide (setup, deploy, release, Discord, Stripe)
│   └── package.json
└── docs/
    ├── ARCHITECTURE.md  SECURITY.md
    ├── EXPLANATION-EN.md  EXPLICATION-FR.md
    ├── architecture.mmd  architecture.png
    └── screenshots/
```

## What is not in this repo

Removed on purpose, because they are secrets, personal data or the paid product:

| Not included | Why |
|---|---|
| `.env` | Discord bot token, OAuth client secret, Stripe secret key and webhook secret |
| `data/*.pem` | HWID token signing key and update-signing key (anyone with them could forge licences or push malware updates) |
| `data/premium.db*`, `data/backups/` | Customer data (Discord IDs, Stripe customer IDs, payments, PC hashes, tickets) |
| `data/discord-layout-*.json` | Snapshots of the live Discord server |
| `premium/` | The Premium pack (153 tweaks + code): the paid product, served only encrypted per request |
| `free/` | The free pack: since v4.3.9 served only to signed-in users, watermarked per user |
| `downloads/` | Built and signed release binaries (published on rgf21.com) |
| Logs, `node_modules/`, `.npm/` | Runtime artefacts |

The public keys in `app/rgf21.cmd` and `app/launcher/src/Keys.cs` are **public by design**: they can only
*verify* signatures.

## Roadmap

- [ ] **Docker**: run the service as a container (the `Dockerfile` exists), compose file with nginx.
- [ ] **GitHub Actions CI/CD**: `npm ci` → `npm run check` → `npm test` → secret scan on every push;
      deploy over SSH (or pull-based) with automatic restart and health check.
- [ ] **Monitoring**: external uptime check on `/health`, alert on service restarts/errors (journald), Stripe webhook failure alerts.
- [ ] **Backups**: schedule `deploy/backup-db.sh` (SQLite online backup) and copy encrypted backups off-site to **Cloudflare R2**; test restores.
- [ ] **Code signing**: Authenticode-sign `RGF21.exe` to remove the Windows SmartScreen warning.
- [ ] App translations; move rate-limit state out of process if the service ever scales beyond one instance.

## License

Copyright © 2026 Rafael Gonçalves Fernandes. **All rights reserved.** Source published for portfolio and
educational review only; see [LICENSE](LICENSE). Bundled fonts in `server/site/assets` are under the SIL Open Font License
([fonts-LICENSE-OFL.txt](server/site/assets/fonts-LICENSE-OFL.txt)).
