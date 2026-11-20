# RGF21: full project explanation

*Rafael Gonçalves Fernandes, BTS Cloud Computing (Luxembourg)*

This document explains the whole project for a jury or a reviewer: what each part does, **what I built**, **why I
made each technical choice**, which BTS skills it shows, the real problems I hit in production and what I learned.
The French version is [EXPLICATION-FR.md](EXPLICATION-FR.md). Technical reference: [ARCHITECTURE.md](ARCHITECTURE.md),
[SECURITY.md](SECURITY.md).

---

## Contents

1. [The project in one minute](#1-the-project-in-one-minute)
2. [The four parts](#2-the-four-parts)
3. [How it all connects](#3-how-it-all-connects)
4. [Choices and why](#4-choices-and-why)
5. [BTS skills shown](#5-bts-skills-shown)
6. [Problems I solved](#6-problems-i-solved)
7. [What I learned](#7-what-i-learned)
8. [Limits and next steps](#8-limits-and-next-steps)
9. [2-minute oral pitch](#9-2-minute-oral-pitch)
10. [Likely jury questions with answers](#10-likely-jury-questions-with-answers)
11. [Glossary](#11-glossary)

---

## 1. The project in one minute

**RGF21** is a Windows app for gamers that applies performance and responsiveness settings (GPU, game priority,
input, power, network, privacy…) with one click, and can undo every change. It is a real product with a real
public website, [rgf21.com](https://rgf21.com): a free version (44 tweaks) and a paid **Premium** subscription
($10 a month, $25 for 3 months or $75 a year) that unlocks 197 tweaks in total.

Around the app I designed, deployed and run a full **cloud backend** on my own Linux server:

- a **website** with "Sign in with Discord" and **Stripe** payments,
- an **API** that checks licences and sends the paid content encrypted,
- a **Discord bot** that manages the community (Premium role, tickets, sales feed, announcements, protection),
- the **infrastructure**: VPS, DNS, firewall, reverse proxy, TLS certificates, systemd service, deployments.

The project started as "Cali Tweaks" and was rebranded **RGF21** to match the domain name.

## 2. The four parts

### 2.1 The Windows app (`app/rgf21.cmd`)

- One single file. The first lines are a batch script that starts **PowerShell**; the rest is PowerShell code with a
  **WPF** interface (the Windows UI framework). A user double-clicks it, accepts the admin prompt, and that's it.
- Each switch reads the **real state** of the PC (registry values, services, scheduled tasks, power settings, NVIDIA
  profile…). Changes are only *pending* until you press **Apply**. A **restore point** is created first, the original
  values are saved, and turning a switch off restores the Windows default.
- At start, the user signs in with **Discord**. The app then downloads its tweak catalogue from the server (free pack)
  and, if the user is Premium, the Premium pack. If the server can't be reached, an offline screen still lets the user
  undo everything or open System Restore.
- **What I did**: the interface, the tweak engine (apply/detect/revert), the undo system, the Discord sign-in on a local
  port, the hardware-ID function, the token check and the secure download of the packs.

### 2.2 The launcher `RGF21.exe` (`app/launcher/`)

- A small **C#** program for .NET Framework 4.8 (already installed on every Windows 10/11).
- On every start it asks `rgf21.com/api/version` whether a new version exists. It downloads it, checks the **SHA-256
  hash** and the **RSA signature**, installs it with an atomic rename, then starts the app. It can update **itself** the
  same way. Offline: it simply starts the installed copy.
- **Why**: users get updates automatically without trusting the network: even if someone replaced the file on the way,
  the signature would not match and it would be refused.
- I compile and test it on **Linux** with the .NET 8 SDK; its tests use fixtures **signed by the server's own code**,
  so both sides are proven to agree.

### 2.3 The server (`server/`): website + API + payments

One **Node.js 22** process with **Express 5**:

- **Website** rgf21.com: pages generated on the server (no React needed), pricing, account page, changelog read from the
  real release files, status page, legal pages and a step-by-step **fresh Windows install** guide.
- **Sign in with Discord** (OAuth2): the user proves who they are with their Discord account; I never handle a password.
- **Stripe Checkout**: the payment page is hosted by Stripe, so card data never touches my server.
- **Stripe webhook**: Stripe calls my server after each payment, renewal, cancellation or refund. This is the **only**
  thing that gives Premium time: +31 days (monthly), +92 (3 months), +366 (yearly), stacked on top of the time left.
- **Licence API** for the app: `/api/premium/verify` (hardware lock + signed token), `/api/premium/pack` (encrypted
  Premium content), `/api/premium/undo`, `/api/free/pack`.
- **Database**: **SQLite** (one file) with users, payments, processed Stripe events, tickets, referrals and an audit log
  of every pack download.

### 2.4 The Discord bot and server

The same Node process runs a **discord.js** bot:

- Gives and removes the **Premium role** automatically (payment, refund, expiry) with an hourly safety "sweep".
- Slash commands: `/premium` (buy from Discord), `/status`, `/manage` (Stripe billing portal), `/resetpc`,
  `/referral`, and staff tools.
- **Support tickets** (button → form → private channel → transcript when closed), **rules gate**, **#vouches**
  (1 review per member per 24 h).
- **Staff feeds**: `#sales` (each purchase/renewal/refund/cancellation), `#staff-updates` (exact changes and deploys).
- Public `#updates`: one summary per day at 20:00 (Luxembourg time), only if something changed.
- New posts from the RGF21 **X (Twitter)** account are announced in `#announcements`.
- **Anti-nuke**: if an account suddenly deletes channels/roles, mass-bans or adds bots, the bot removes its roles,
  undoes the damage it can and alerts the owner.
- **Referral program**: a friend gets 10 % off their first payment; the referrer gets 30 free days once (taken
  back if the friend is refunded).

### 2.5 The infrastructure

| Element | What I set up |
|---|---|
| Server | Contabo VPS, **Ubuntu 24.04 LTS** |
| Access | SSH with keys only (passwords disabled), **fail2ban**, automatic security updates |
| Firewall | **ufw**: deny everything incoming except SSH, HTTP (80) and HTTPS (443) |
| DNS | **Cloudflare** (DNS only): `rgf21.com`, `www.rgf21.com`, `bot.rgf21.com` → the VPS |
| Reverse proxy | **nginx**: HTTPS termination, HSTS, gzip, static files, request rate limiting, `www` → apex redirect |
| Certificates | **Let's Encrypt** with **certbot**, automatic renewal (systemd timer) |
| Service | **systemd** unit: automatic restart, dedicated user, sandbox options (read-only system, no new privileges, private /tmp) |
| Secrets | `.env` and private keys only on the server, permissions 600, never in git |

## 3. How it all connects

![Architecture](architecture.png)

**A purchase, step by step**

1. On rgf21.com the visitor clicks *Buy Premium* → the site sends them to Discord to sign in.
2. Discord sends them back with a one-time **code**; my server exchanges it (with its secret) for a token, reads the
   user's ID, adds them to the Discord server, then **revokes the token** (I don't keep it) and opens a signed session.
3. On the account page they choose a plan, tick the **EU withdrawal waiver** box and press Buy. My server checks the
   anti-CSRF token, only accepts the price IDs it knows, and creates a **Stripe Checkout** session that carries the
   Discord ID.
4. They pay on Stripe's page.
5. Stripe sends a **signed webhook** to `bot.rgf21.com/stripe/webhook`. My server verifies the signature, and in **one
   database transaction** records the event ID (so a duplicate is ignored), adds the days, logs the payment and queues
   a message for `#sales`.
6. After the transaction, the bot gives the **Premium role** and sends a DM. If Discord is down, the hourly sweep will
   give the role later: no payment is ever lost.
7. In the app, the user presses *Re-check*: the app calls `/api/premium/verify`, gets a **signed token**, downloads the
   **encrypted Premium pack**, and the Premium pages unlock.

**The hardware lock**

- The app computes a **fingerprint of the PC**: a SHA-256 hash of the Windows MachineGuid, the motherboard serial and
  the system drive serial (plus a fixed salt). Only the hash is sent.
- The server asks Discord who owns the token (so nobody can pretend to be someone else), checks Premium **in its own
  database**, and links the account to the first PC. Another PC is refused until the user runs `/resetpc` (once every
  30 days).
- The server answers with a token signed with its **private RSA key**. The app only contains the **public key**: it can
  check the token but cannot create one.
- The paid content never ships with the app. It is sent **per request**, encrypted for a one-time key the app generates,
  bound to this PC, **watermarked** with the buyer's Discord ID, and every download is logged.

## 4. Choices and why

| Need | My choice | Why (and what I rejected) |
|---|---|---|
| App with no install | PowerShell + WPF in one `.cmd` | Present on every Windows PC, same APIs as the tweaks themselves. Electron would weigh ~100 MB. |
| Auto-update | Small C# launcher + signed releases | .NET 4.8 is preinstalled; signature checking prevents malicious updates. |
| Backend language | Node.js (JavaScript) | One language for site, API, webhook and bot; the official Stripe and Discord libraries are excellent. |
| Web framework | Express 5, server-rendered HTML | Simple, fast pages, strict CSP possible because there is no inline script. |
| Database | SQLite (better-sqlite3) | One process on one server: no DB server to administer, **synchronous transactions** make webhook idempotency simple and reliable. |
| Identity | Discord OAuth2 | My users are already on Discord; no passwords to store or leak; the Premium role is visible to staff. |
| Payments | Stripe Checkout + webhooks | No card data on my server (PCI), 3-D Secure handled, subscriptions, refunds and customer portal included. |
| Source of truth for payments | The **webhook**, not the success page | A redirect can be faked or lost; a signed webhook is authentic and retried by Stripe. |
| Paid content protection | Server-side encrypted packs | Obfuscation can always be reversed; content that never ships can't be cracked out of the download. |
| Hosting | VPS + systemd + nginx | Low cost and I control and learn the whole chain (DNS, TLS, firewall, service). A Dockerfile exists for later. |
| DNS | Cloudflare, DNS only | Reliable DNS and simple records; TLS stays on my nginx (certbot can validate directly). |
| Two hostnames | `rgf21.com` (site) and `bot.rgf21.com` (API + webhook) | Separates the public site from the machine-to-machine API (different nginx rules: site rate limits, raw webhook body). |
| Tests | Built-in `node:test`, injected fakes | 141 tests that run offline in ~2 s; fake Stripe/Discord/clock make payments and expiry testable. |

## 5. BTS skills shown

| Area | What in this project |
|---|---|
| **Systems administration (Linux)** | Ubuntu server installed and administered; users and permissions (dedicated `calibot` user, 600 permissions on secrets); **systemd** unit with sandboxing; logs with `journalctl`; timers (certbot); package management; Node runtime |
| **Networking** | **DNS** records (A for apex, www and subdomain) at Cloudflare; ports and **firewall** (ufw); **reverse proxy** (nginx → 127.0.0.1:3000); HTTP→HTTPS redirect; IPv4/IPv6 behaviour (`gai.conf`, Node DNS order); loopback OAuth redirect on the client |
| **Security** | TLS (Let's Encrypt), HSTS, SSH key-only + fail2ban; secrets management; **RSA signatures**, **hybrid encryption** (RSA-OAEP + AES-256 + HMAC), hashing (SHA-256); OAuth2; CSRF, CSP, signed cookies; rate limiting; least privilege; webhook signature verification; threat model and limits |
| **Cloud and APIs** | Integration of SaaS APIs (**Stripe**, **Discord** REST + Gateway + OAuth2, X); designing my own **REST API**; webhooks and **idempotency**; DNS provider; VPS provider; outbox pattern for reliable side effects |
| **Development** | JavaScript (ES modules), PowerShell, C#; SQL schema and migrations; automated tests (141); code organisation by module |
| **Operations** | Deployment procedure (install → check → test → restart → verify), release pipeline (signing + publishing), health endpoint, staff notification on every deploy, troubleshooting from logs, backups script |
| **Project / business** | Real product with users and payments; pricing; EU consumer-law waiver; Terms, Privacy and Refund pages; community support (tickets) |

## 6. Problems I solved

### 6.1 Discord buttons failing: an IPv6/DNS problem in production

**Symptom.** Sometimes clicking a bot button or a slash command showed *"This interaction failed"*. The logs showed
`DiscordAPIError[10062]: Unknown interaction`.

**Analysis.** Discord gives a bot **3 seconds** to acknowledge an interaction. My code answered quickly, so the time was
lost in the **network**: the outgoing connection from the VPS to Discord sometimes took too long to establish.
Discord's API answers on both IPv6 and IPv4, and by default the server tried **IPv6 first**; on that route new
connections were sometimes slow, so the answer could arrive after the 3-second window.

**Fix (several layers).**
- System-wide: `/etc/gai.conf` → `precedence ::ffff:0:0/96 100` (prefer IPv4 when resolving).
- In Node: `NODE_OPTIONS=--dns-result-order=ipv4first` in the systemd unit.
- Keep the connection to Discord **warm**: a tiny `GET /gateway` every 40 s and a connection pool with a longer
  keep-alive, so a click never pays for DNS + TCP + TLS.
- **Measure**: every interaction now logs how long its acknowledgement took (`[ack] … total=…ms`) and a slow
  keep-alive is logged as a warning.

**Result.** The production logs show four `Unknown interaction` errors on 17 November 2026, all before the
`gai.conf` change that afternoon, and none since.

**Lesson.** A "bug" can be in the network, not in the code. Logs + timing measurements found it; the fix is
documented in the repo (`deploy/gai.conf.snippet`, `deploy/cali-premium-bot.service`).

### 6.2 Stale deploys: the fix was on the server but not running

**Symptom.** After copying new code, the behaviour did not change (or a new website style did not appear).

**Cause.** Node loads the code once at start, so new files do nothing until the **service restarts**. For the website,
browsers also kept the old CSS/JS in cache.

**Fix.**
- A fixed deploy procedure: `npm ci` → `npm run check` → `npm test` → `systemctl restart` → read the logs → `curl /health`.
- On each start the bot posts to `#staff-updates` **which server files changed since the last start** (it keeps file
  hashes in the database), so a deploy that was never restarted is noticed immediately.
- Asset URLs carry a version (`?v=…`), bumped on every style change, so browsers fetch the new files.

### 6.3 Stripe webhooks: reliability and correctness

- **Raw body**: Stripe signs the exact bytes. A JSON parser running first would change them and every signature would
  fail. The webhook route is registered **before** any parser and reads the raw body; nginx does not buffer/alter it.
- **Duplicates**: Stripe can send the same event more than once. The event ID is stored in the **same transaction** as
  the change, so time is never added twice.
- **Ordering and which event adds time**: for subscriptions, `checkout.session.completed` only links the customer;
  the **paid invoice** adds the days (first period and each renewal). Proration invoices add nothing.
- **API versions**: newer Stripe API versions moved the subscription info on invoices (`parent.subscription_details`);
  the code reads both the new and the old shape.
- **Refunds**: each payment stores how many days it added, so a refund removes exactly that (31, 92 or 366).
- **Discord down during a payment**: role changes happen after the commit; failures are repaired by the hourly sweep.
  `#sales` posts use an **outbox** table so they are retried and never duplicated.

### 6.4 The hardware lock

- **Privacy**: I needed a stable PC identifier without collecting personal hardware data → hash of three identifiers
  with a salt; the server only sees the hash.
- **Race condition**: two PCs verifying at the same moment could both "bind". The binding is a **conditional update**
  ("only if no PC yet"); the loser gets `hwid_mismatch`.
- **Old tokens after a PC reset**: a token issued before `/resetpc` must stop working → the pack endpoint refuses tokens
  issued before the latest binding time.
- **Offline users**: signed tokens with an expiry let the app work for 24 h without the server, without trusting the client.
- **Cracking**: instead of hiding code in the app (always reversible), the Premium content stays on the server and is
  sent encrypted per request; that is why a patched app gets nothing.

### 6.5 PowerShell 5.1 has no AES-GCM

Windows PowerShell 5.1 runs on .NET Framework, which has no AES-GCM. I used a standard **encrypt-then-MAC** construction
instead: AES-256-CBC + HMAC-SHA256, keys wrapped with RSA-OAEP, MAC bound to a nonce and the PC hash. Tests check that a
modified byte, a wrong PC or a wrong key are rejected.

## 7. What I learned

- Building a **complete chain** from a domain name to a paying customer: DNS → firewall → nginx → TLS → app → database
  → third-party APIs.
- **Never trust the client**: identity is checked with Discord, entitlement only comes from my database, payments only
  from signed webhooks.
- **Idempotency and transactions** are what make payments reliable.
- Applied **cryptography**: when to sign (tokens, updates) versus encrypt (packs), public vs private keys, why a MAC.
- **Operations**: logs and measurements first, a repeatable deploy procedure, making failures visible (staff
  notifications), least privilege for services.
- **Automated tests** let me change payment code with confidence.
- Real-world constraints: EU consumer law (withdrawal waiver), legal pages, user support.

## 8. Limits and next steps

| Today | Next step |
|---|---|
| Deployed by hand on the VPS | **GitHub Actions**: run `check` + `test` + secret scan on each push, deploy over SSH with a health check |
| systemd directly | **Docker** image (Dockerfile already in the repo) + compose with nginx |
| No external monitoring | Uptime check on `/health`, alerts on errors/restarts and failed webhooks |
| Backup script exists but is not scheduled | Schedule it (cron/systemd timer) and send encrypted copies to **Cloudflare R2**; test a restore |
| `RGF21.exe` not code-signed | **Authenticode** certificate to remove the SmartScreen warning |
| In-memory rate limits, single process | Shared store (e.g. Redis) if it ever runs on several instances |

## 9. 2-minute oral pitch

> Good morning. My project is **RGF21**, a Windows optimisation app for gamers that I sell online, and above all the
> **cloud infrastructure** I built to run it.
>
> The app applies gaming settings in one click and can undo every change. There is a free version and a Premium
> subscription at ten dollars a month.
>
> To sell it, I deployed my own **Ubuntu server** at Contabo. **Cloudflare** manages the DNS of rgf21.com, a **ufw**
> firewall only opens SSH, HTTP and HTTPS, and **nginx** is the reverse proxy with **Let's Encrypt** certificates. Behind
> it, one **Node.js** service managed by **systemd** runs the website, the API and a Discord bot, with a **SQLite** database.
>
> A customer signs in with **Discord OAuth2**, pays on **Stripe Checkout**, and Stripe notifies my server with a **signed
> webhook**. In one database transaction I add the Premium days and record the event, so a payment can never be counted
> twice. Then the bot gives the Premium role automatically.
>
> For security, Premium is **locked to one PC** with a hashed hardware fingerprint, the server returns **RSA-signed
> tokens**, and the paid content never ships in the app: it is sent **encrypted for each request** and watermarked with
> the buyer's ID. Updates are also signed, so nobody can push a fake version.
>
> In production I solved real problems, for example Discord interactions failing because of an **IPv6 route**, which I
> found through the logs and fixed at system and application level.
>
> The project has **141 automated tests**. Next steps are CI/CD with GitHub Actions, Docker, monitoring and off-site
> backups. Thank you, I'm happy to answer your questions.

## 10. Likely jury questions with answers

**1. Why a VPS and not a cloud platform like AWS, Azure or Railway?**
Cost and learning. A VPS is a few euros a month and makes me handle everything myself: OS, firewall, DNS, TLS, reverse
proxy, service management. That is exactly the BTS scope. The code is portable: there is a Dockerfile, so moving to a
container platform later is easy.

**2. Why SQLite instead of MySQL or PostgreSQL?**
One process on one server, modest traffic. SQLite needs no database server, is a single file to back up, and its
synchronous transactions make the webhook logic simple: "record the event + add the time" happens atomically. If I ever
needed several servers I would move to PostgreSQL.

**3. How do you make sure a payment is not counted twice?**
Each Stripe event has a unique ID. I insert it into `processed_events` (primary key) **in the same transaction** as the
change. If Stripe sends the event again, the insert fails, nothing is changed and I answer 200.

**4. How do you know a webhook really comes from Stripe?**
Stripe signs each request with a shared secret (`Stripe-Signature` header with a timestamp). I verify it on the raw body
with the official library; an invalid or old signature gets 400 and nothing happens.

**5. What happens if your server is down when someone pays?**
Stripe keeps retrying the webhook for up to 3 days. When the server is back, the event is processed. And if only Discord
is down, the time is saved anyway and the hourly sweep gives the role later.

**6. Where are your secrets stored? What if one leaks?**
Only on the server, in `.env` and `data/*.pem`, with 600 permissions, owned by the service user, never in git (this
repository was scanned with gitleaks). Each secret can be rotated: Discord token, Stripe keys, webhook secret. The update
signing key is kept separate because it is the most sensitive.

**7. Can't someone just crack the app since it is a PowerShell script?**
They can modify the script, yes. That's why the protection is not in the app: the Premium content is on the server and
only sent, encrypted, after the server checks payment, the PC and a signed token. A cracked app has nothing to unlock.

**8. Explain the hardware lock. Is it legal/privacy-friendly?**
The app hashes three hardware identifiers with SHA-256 and a salt; the server only stores the hash, which can't be
reversed into the serial numbers. It is explained in the privacy policy. The user can move to another PC with `/resetpc`
once every 30 days.

**9. What is the difference between signing and encrypting in your project?**
Signing proves **who** made something and that it wasn't changed (licence tokens, updates): private key signs, public
key in the app verifies. Encrypting hides the **content** (Premium pack): only the app holding the one-time private key
can read it.

**10. Why do you use both an RSA key and AES?**
RSA is slow and can only encrypt a small amount of data, so I use it to protect a random AES key (hybrid encryption).
AES-256 encrypts the pack, and HMAC-SHA256 detects any modification.

**11. How does HTTPS work on your server?**
Let's Encrypt gives a free certificate after certbot proves I control the domain. nginx uses it to terminate TLS; HSTS
tells browsers to always use HTTPS; certbot renews automatically with a systemd timer. Node itself only listens on
127.0.0.1.

**12. What does Cloudflare do here?**
It is my DNS provider: A records for `rgf21.com`, `www` and `bot` point to the VPS. I left the proxy off ("DNS only"),
so TLS is handled by my nginx and Let's Encrypt validation goes straight to my server.

**13. How do you deploy a new version?**
Server: copy the code, `npm ci`, `npm run check`, `npm test`, `systemctl restart`, check `journalctl` and `/health`.
The bot then posts which files changed. App: `publish-release.js` signs the new version and writes `version.json`; every
launcher installs it on its next start after checking the signature.

**14. How do you secure the server itself?**
SSH by key only with fail2ban, automatic security updates, ufw allowing only 22/80/443, Node bound to localhost, a
dedicated non-root user, and systemd sandboxing (`ProtectSystem=strict`, `NoNewPrivileges`, `PrivateTmp`, write access
only to the data folder).

**15. What was the hardest problem?**
The Discord "interaction failed" errors. The code was fine; the delay was in the network because outgoing connections
tried IPv6 first. I found it with logs and timing measurements and fixed it at the OS level (`gai.conf`) and in Node
(`--dns-result-order=ipv4first`), plus a warm connection.

**16. How do you test code that depends on Stripe and Discord?**
Dependency injection: functions receive the Stripe client, `fetch` and the clock as parameters. In tests I pass fakes
and an in-memory SQLite database, so 141 tests run offline in about 2 seconds, including payments, refunds and expiry.

**17. What would you improve first?**
Scheduled off-site backups (to Cloudflare R2), then CI/CD with GitHub Actions and external monitoring with alerts.

**18. Why do you use Discord for login?**
My community and support are on Discord, the Premium role is given there, and it means I never store passwords. OAuth2
gives me a verified user ID; I revoke the Discord token right after sign-in.

## 11. Glossary

| Term | Meaning |
|---|---|
| VPS | Virtual Private Server: a virtual machine rented from a host (Contabo) |
| Reverse proxy | Server (nginx) that receives public requests and forwards them to an internal application |
| TLS / HTTPS | Encryption of web traffic; certificate from Let's Encrypt |
| HSTS | Header telling browsers to always use HTTPS for this site |
| systemd | Linux service manager: starts, restarts and isolates the application |
| DNS A record | Maps a name (rgf21.com) to an IPv4 address |
| OAuth2 | Standard to sign in with another account (Discord) without sharing a password |
| Webhook | HTTP call that a service (Stripe) makes to my server when something happens |
| Idempotency | Processing the same request twice has the same effect as once |
| HWID | Hardware ID: here a hash identifying one PC |
| RSA | Public-key cryptography, used here for signatures and key wrapping |
| AES / HMAC | Symmetric encryption / message authentication code |
| CSRF / CSP | Cross-site request forgery protection / Content Security Policy against injected scripts |
