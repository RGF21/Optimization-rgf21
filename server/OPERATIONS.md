> **Note (portfolio repository):** this is the operator guide used on the production server, where the
> code lives in `/opt/cali-premium-bot` (the folder kept its pre-rebrand name). In this repository the server is in
> `server/` and the launcher in `app/launcher/`. Server IPs, real IDs and secrets were replaced with placeholders.

# cali-premium-bot

Sells **RGF21 Premium** for **$10/month** through Stripe and turns each payment into
**+31 days on the buyer's Discord account**. While a user has time left, the bot gives them the
**Premium role** in your server, and RGF21 unlocks Premium when it sees that role. When the time runs out,
the bot removes the role.

```
/premium in Discord ──► Stripe Checkout ($10/mo) ──► webhook ──► expires_at = max(now, expires_at) + 31 days
                                                                 └► add Premium role ──► app sees role ──► Premium
hourly sweep: expires_at passed ──► remove role        3 days before (not renewing) ──► reminder DM
```

* Monthly subscription (default) **or** one-time 31-day passes (`PAYMENT_MODE=payment`).
* Time **stacks**: paying early adds 31 days on top of the time left.
* Cancelling keeps the time already paid. The role is only removed at the expiry date.
* Webhooks are signature-checked, and each Stripe event ID is processed once (`processed_events`).
* If Discord is down, or the buyer isn't in the server yet, the payment is still saved. The role is given by the next sweep, or when they join.
* A full refund takes the 31 days back (`REVOKE_ON_REFUND`).

## Commands

| Command | Who | What |
|---|---|---|
| `/premium` | everyone | Private Stripe Checkout link (subscription or one-time) |
| `/status` | everyone | Expiry date and whether it auto-renews |
| `/manage` | everyone | Stripe customer portal: cancel, change card, invoices (`ENABLE_PORTAL=true`) |
| `/premiumadmin add user days` | admins | Gift/support: add (or remove with a negative number) days |
| `/resetpc` | everyone | Unlink Premium from their PC so another PC can use it (once every 30 days) |
| `/premiumadmin check user` | admins | Show someone's record (incl. linked PC) |
| `/premiumadmin resetpc user` | admins | Unlink someone's PC (no 30-day limit) |
| `/ticket close [reason]` | staff (Manage Messages) | Close the ticket you're in: transcript to #ticket-logs, channel deleted |
| `/ticket add user` | staff (Manage Messages) | Let another member see and write in the ticket you're in |

## Discord server layout, rules gate and tickets

`node scripts/setup-discord.js` (add `--dry-run` to only print the plan) builds and repairs the whole server. It's idempotent: it finds
roles/channels by name, edits instead of duplicating, never deletes, never pings and never DMs. It writes a JSON backup of the
roles + channels first (`/root/discord-layout-*.json` when run as root). Run it again any time after changing it.

**Rules gate.** New members only see INFO > `#welcome` and `#rules` (read-only). The rules message has a green **Accept rules**
button (`custom_id: rules:accept`); clicking it gives the **Member** role, which unlocks COMMUNITY, SUPPORT, BOT, VOICE,
`#announcements`, `#updates` and `#faq`. PREMIUM still needs the Premium role, STAFF/TICKETS stay staff-only.
Nobody gets locked out: setup gives Member to every human already in the server, and the bot adds Member whenever it gives
Premium (payment, `/premiumadmin add`, the sweep, or a buyer joining through the website). Share the permanent invite to
`#welcome` (setup prints it; it's `DISCORD_INVITE_URL`). Older invites to `#general` still work - Discord just shows `#welcome`.

**Tickets.** `#open-a-ticket` (SUPPORT) has buttons for Support, Premium / Billing, Bug report and Other. A button opens a form
(subject + description), then the bot creates `ticket-<username>-<n>` in the TICKETS category, visible only to that user,
Moderator, Admin and the bot, and pings the user + @Moderator there (Moderator is set to mentionable for this).
One open ticket per user (enforced in SQLite, table `tickets`). **Claim** (staff) marks who handles it; **Close** (owner or
staff) asks for confirmation, posts a plain-text transcript file to STAFF > `#ticket-logs`, then deletes the channel.
If the transcript can't be posted, the channel is kept and the user can no longer write in it. A ticket channel deleted by hand
is marked closed automatically. All buttons use fixed custom_ids, so they keep working after restarts. Transcripts need the
bot's **Message Content** intent (limited flag, setup turns it on; or Developer Portal > Bot > Message Content Intent).
## Referrals
Every user gets a link `https://rgf21.com/?ref=CODE` on /account (copy button) and via `/referral`. A new customer who opens it (30-day cookie, survives the Discord login) gets 10% off their first payment (Stripe coupon `cali-referral-10-once`, duration once). The referrer gets +30 days of Premium **once per account**, for the first referred friend whose checkout is paid (webhook `checkout.session.completed` / `async_payment_succeeded`). A full refund within 31 days takes the reward back. Data: table `referrals`, `users.ref_code`, `users.referral_reward_at`. The server key needs no coupon permission because `REFERRAL_COUPON_ID` is set.

Optional `.env`: `MEMBER_ROLE_ID`, `MOD_ROLE_ID`, `ADMIN_ROLE_ID` (default: found by the names Member/Moderator/Admin).

## Hardware lock (one PC per Premium account)

The app calls `POST /api/premium/verify` with `{ accessToken, hwid }` (the user's Discord OAuth token and a
salted SHA-256 of MachineGuid + motherboard serial + system-drive serial). The bot asks Discord who the
token belongs to, checks Premium in **its own database**, binds the first PC that checks, and answers
`403 {"error":"hwid_mismatch"}` for any other PC. On success it returns a token signed with
`data/hwid-signing-key.pem` (RSA-SHA256; the app embeds only the public key) that the app caches for
offline grace. Answers: 400 bad body, 401 bad Discord token, 403 other PC, 429 rate limited, 502 Discord down.
Make the key once with `npm run gen-signing-key` (prints the public key for `$PremiumTokenPublicKey`).
Keep a backup of the key: if it is lost, every copy of the app must be updated with the new public key.

## Premium pack (server-side Premium tweaks)

Since app 4.1 the Premium tweaks, actions and pages are **not in the app**. They live in `premium/`
(`PREMIUM_PACK_DIR`) and are never served as a file:

- `POST /api/premium/pack` - `Authorization: Bearer <token from /api/premium/verify>`, body `{ hwid, pub }`.
  Each call checks the signed token (not expired, issued in the last `PACK_TOKEN_MAX_AGE_HOURS`, same hwid),
  then the database again (Premium active, locked to this PC). Rate limited (`PACK_RATE_PER_IP` per 10 min,
  `PACK_RATE_PER_USER` per hour). The answer is encrypted for that one request (RSA-OAEP key wrap to a key
  the app made in memory, AES-256-CBC + HMAC-SHA256), watermarked with the Discord id and logged in `pack_fetches`.
- `POST /api/premium/undo` - `{ accessToken, hwid, pub }`, for anyone who ever had Premium: revert-only data so
  Premium tweaks can be turned off after Premium ends.
- Errors: `401 no_token / invalid_token / token_expired / token_revoked`, `403 hwid_mismatch / not_premium /
  never_premium`, `400 bad_request / bad_key`, `429 rate_limited`, `503 pack_unavailable` (pack invalid).

Add or change Premium tweaks: edit `premium/tweaks.json` (see `premium/edit-premium-pack.md`), then run
`npm run validate-pack`. No restart and no new app release needed. Trace a leaked copy:
`sqlite3 data/premium.db "SELECT * FROM pack_fetches WHERE fetch_id='...'"`.

## Website (https://rgf21.com)

The same Express app serves the website when the request is for `rgf21.com` (www redirects to the apex;
`bot.rgf21.com` keeps the webhook and the app API, and its `/` redirects to the site).

| URL | What |
|---|---|
| `/` | landing page: hero, features, Free vs Premium, pricing, FAQ |
| `/auth/login?next=buy` | Discord sign-in (scopes `identify guilds.join`) -> straight to Stripe Checkout |
| `/auth/callback` | OAuth redirect (register it in the Developer Portal) |
| `/account` | signed-in status: days left, subscription, PC linked, Manage billing, sign out |
| `POST /checkout`, `POST /billing` | Stripe Checkout / customer portal (CSRF token + same-origin check) |
| `/success` | after paying: "Premium is active - open the app and connect Discord" |
| `/download` | **RGF21.exe** - the Windows launcher + auto-updater (`downloads/RGF21.exe`) |
| `/download/cmd` | the bare app `.cmd` (no installer, no auto-update) |
| `/api/version` | release info read by RGF21.exe (`downloads/version.json`) |
| `/releases/<file>` | signed, immutable release files (`downloads/releases/`) |
| `/terms`, `/privacy`, `/refund` | generic drafts - **review and fill in the [brackets]** |

Checkout uses `src/checkout.js`, the same code as `/premium`, so `client_reference_id` and
`metadata.discord_id` are set and the existing webhook adds 31 days and gives the role.
Signing in also adds the buyer to the server (`SITE_JOIN_GUILD`, needs the bot's Create Invite permission).

Setup: in the Discord Developer Portal open the **bot's** application > OAuth2, add the redirect
`https://rgf21.com/auth/callback`, copy the **Client Secret** into `.env` as `DISCORD_CLIENT_SECRET=...`
and restart. Without it the site still works, and Buy Premium shows "login not configured yet".
nginx: `deploy/nginx-site.conf` (uses the existing certificate for bot.rgf21.com, rgf21.com, www.rgf21.com).
To publish a new app version: see **Shipping an update** below.

## Shipping an update (RGF21.exe auto-update)

`RGF21.exe` (source: `launcher/` in the delivery, C# for .NET Framework 4.8, which every Windows 10/11 has)
is what people download. Every time it starts it shows a small splash, asks `https://rgf21.com/api/version`
for the latest version (6 s timeout), and if it's newer than the copy in `%LOCALAPPDATA%\CaliTweaks\app`
it downloads it, checks the **SHA-256** and the **RSA signature**, swaps it in, then opens the app exactly
like double-clicking the `.cmd` does. Offline, or if a check fails, it opens the copy it already has.
It updates itself the same way (`launcherVersion` in `version.json`).

**To ship a new app version - upload the new .cmd, run one command:**

1. In the `.cmd`, bump `$AppVersion` (e.g. `'4.0'` -> `'4.1'`). The launcher only installs a higher version.
2. Upload it: `scp cali-tweaks.cmd root@<your-vps-ip>:/tmp/`
3. On the VPS:
   ```bash
   cd /opt/cali-premium-bot
   sudo -u calibot node scripts/publish-release.js /tmp/cali-tweaks.cmd --notes "3-5 short plain lines for gamers"
   ```
   That signs it, copies it to `downloads/releases/cali-tweaks-4.1.cmd` and `downloads/cali-tweaks.cmd`,
   and writes `downloads/version.json`. It's live at once (no restart). Everyone gets it the next time
   they open RGF21. `--notes` should be 3-5 short, plain lines (what #updates shows). Full technical
   detail stays in #staff-updates, which is posted right away. The public digest goes out at 20:00
   Europe/Luxembourg and is shortened automatically if the notes are long.

New launcher too? Bump `LauncherVersion` in `launcher/src/Program.cs`, build it (`dotnet build -c Release`),
and add `--exe /tmp/RGF21.exe` to the same command (or run it with only `--exe`). Options:
`--version X` (override `$AppVersion`), `--launcher-version X`, `--force` (re-publish the same version).

**The update key.** `data/update-signing-key.pem` (RSA-3072, mode 600, backup in `/root/update-signing-key.backup.pem`)
signs every release; its public half is built into RGF21.exe. It is separate from the HWID key.
Keep both copies safe and private: anyone with it could push code to every user, and if it's lost,
already-installed launchers can't accept updates until people download a new exe.
The signed message is `cali-tweaks-update|v1|<app|launcher>|<version>|<sha256>`, so a signature can't be
reused for another file, kind or version. `npm run gen-update-key` creates it (never overwrites) and prints the public key.

## Files

```
src/index.js        entry: wires everything, startup + hourly sweep
src/webhook.js      Stripe event -> Premium time (idempotent, unit-tested)
src/server.js       Express: POST /stripe/webhook (raw body + signature), /health, success/cancel pages
src/commands.js     /premium /status /manage /resetpc /premiumadmin
src/hwid.js         hardware lock: /api/premium/verify, signed tokens, /resetpc logic
src/checkout.js     Stripe Checkout + billing portal (shared by /premium, /manage and the website)
src/site.js         the website at https://rgf21.com: Discord login, checkout, account, download
src/site-pages.js   website HTML (landing page, account, success, Terms/Privacy/Refund drafts)
src/session.js      signed httpOnly cookies for the website
site/assets/        website CSS, logo, screenshot (nginx serves these directly)
downloads/          RGF21.exe (/download), cali-tweaks.cmd (/download/cmd), version.json + releases/ (auto-update)
src/release.js      signing + publishing releases for the launcher (unit-tested)
scripts/publish-release.js     ship an update: sign the .cmd (and exe), write downloads/version.json
scripts/gen-update-key.js      makes the update signing key, prints the launcher's public key
src/bot.js          discord.js client + role grant/revoke/DM
src/sweep.js        expiry sweep, role reconcile, reminder DMs
src/db.js           SQLite (better-sqlite3): users, processed_events, payments
scripts/register-commands.js   registers the slash commands in your server
scripts/gen-signing-key.js     makes the HWID token signing key, prints the app's public key
deploy/             systemd unit, nginx site, DB backup script
test/               node:test unit + HTTP signature tests (npm test)
```

---

## 1. Discord setup

1. Go to <https://discord.com/developers/applications> and click **New Application** (or reuse the app whose Client ID is in RGF21).
2. **General Information**: copy the **Application ID**. This is `DISCORD_CLIENT_ID`.
3. **Bot**: click **Reset Token** and copy it. This is `DISCORD_TOKEN`. Keep it secret.
   Under **Privileged Gateway Intents**, turn on **Server Members Intent**. It lets the bot give the role
   when a paid user joins later. If you don't want this, set `MEMBER_JOIN_SYNC=false`.
4. **Invite the bot**: under **OAuth2 > URL Generator**, pick the scopes `bot` and `applications.commands`, and the bot permission
   **Manage Roles**. Open the URL and add the bot to your server. The URL looks like this:
   `https://discord.com/oauth2/authorize?client_id=YOUR_APP_ID&scope=bot+applications.commands&permissions=268435456`
5. **Create the role**: under Server Settings > Roles, create **Premium**.
6. **Role hierarchy (important)**: drag the bot's own role **above** the Premium role. A bot can only
   give or remove roles that are below its highest role.
7. **Copy the IDs**: turn on Discord Settings > Advanced > Developer Mode. Right-click the server and choose **Copy Server ID**
   for `DISCORD_GUILD_ID`. In Server Settings > Roles, right-click Premium and choose **Copy Role ID** for `PREMIUM_ROLE_ID`.
   The same two IDs go into RGF21 (`$PremiumGuildId` / `$PremiumRoleId`, see `app-patch.md`).

## 2. Stripe setup ($10/month)

Do everything in **Test mode** first (toggle in the Dashboard). Test keys start with `sk_test_`.

1. **API key**: under Developers > API keys, copy the **Secret key**. This is `STRIPE_SECRET_KEY`.
   For production you can also create a **restricted key** with write access to Checkout Sessions,
   Customer portal and Customers, and read access to Subscriptions.
2. **Product + price**: under Product catalog > **Add product**, set the name to `RGF21 Premium`, the price to **$10.00 USD**,
   **Recurring**, and the billing period to **Monthly**. Save it, then copy the price ID (`price_...`). This is `STRIPE_PRICE_ID`.
   With the Stripe CLI it looks like this:
   ```bash
   stripe products create --name="RGF21 Premium"
   stripe prices create --product=prod_XXXX --unit-amount=1000 --currency=usd -d "recurring[interval]=month"
   ```
   For one-time 31-day passes, create a price **without** `recurring` and set `PAYMENT_MODE=payment`.
   Use a price that matches the mode: a recurring price for subscriptions, a one-time price for payment mode.
3. **Customer portal** (for `/manage`): under Settings > Billing > **Customer portal**, allow "Cancel subscriptions"
   (choose *at end of billing period*), "Update payment methods", and invoice history, then save.
4. **Webhook endpoint** (after the server is online, see section 4): under Developers > Webhooks > **Add endpoint**:
   * URL: `https://premium.yourdomain.com/stripe/webhook`
   * Events: `invoice.paid`, `checkout.session.completed`, `checkout.session.async_payment_succeeded`,
     `customer.subscription.updated`, `customer.subscription.deleted`, `charge.refunded`
   * Copy the **Signing secret** (`whsec_...`). This is `STRIPE_WEBHOOK_SECRET`.

How the time is counted: in subscription mode, **`invoice.paid`** adds the 31 days. This covers the first month
(`billing_reason=subscription_create`) and every renewal (`subscription_cycle`). Proration invoices add nothing.
`checkout.session.completed` only links the Stripe customer to the Discord user. In payment mode,
`checkout.session.completed` (or `async_payment_succeeded` for delayed payment methods) adds the 31 days.

## 3. Run and test locally (Stripe CLI)

```bash
npm install
cp .env.example .env              # fill in the Discord values, sk_test_ key and price_ ID
npm test                          # 13 tests: stacking, duplicates, refunds, sweep, signature check
npm run register                  # registers /premium /status /manage /premiumadmin in your server

# terminal 2: forward Stripe test webhooks to your PC
stripe login
stripe listen --forward-to localhost:3000/stripe/webhook
#   -> prints "Your webhook signing secret is whsec_..." : put it in .env as STRIPE_WEBHOOK_SECRET

npm start
```

In Discord, run `/premium`, open the link, and pay with the test card `4242 4242 4242 4242` (any future date and CVC).
You should see `invoice:subscription_create: +31d for <id>` in the log, the role appears, and `/status` shows the date.

Testing tips:
* `stripe trigger ...` fixtures don't contain a `discord_id`, so the bot answers 500 to them. Use the real `/premium` flow.
* To see **renewals** quickly, create a test price with `recurring[interval]=day`. Each daily renewal adds 31 days.
* To test **expiry**, run `/premiumadmin add user:@you days:-40`. The role is removed immediately.
* Cancel in `/manage`: `/status` then says "won't renew", the time stays, and you get a DM 3 days before it ends.

## 4. Deploy on a Linux VPS (Ubuntu 22.04/24.04)

You need a VPS (1 vCPU / 512 MB is plenty) and a domain or subdomain, e.g. `premium.yourdomain.com`,
with a DNS **A record** pointing to the VPS IP.

### 4.1 Node.js, user, code

```bash
sudo apt update && sudo apt upgrade -y
curl -fsSL https://deb.nodesource.com/setup_22.x | sudo -E bash -
sudo apt install -y nodejs nginx sqlite3 build-essential python3
node -v                                            # v22.x

sudo useradd --system --create-home --home-dir /opt/cali-premium-bot --shell /usr/sbin/nologin calibot
# upload the project (from your PC):  scp cali-premium-bot.zip you@VPS:/tmp/
sudo apt install -y unzip
sudo unzip /tmp/cali-premium-bot.zip -d /opt/            # -> /opt/cali-premium-bot/...
cd /opt/cali-premium-bot
sudo npm ci --omit=dev
sudo mkdir -p data
sudo cp .env.example .env && sudo nano .env              # live values, see below
sudo chown -R calibot:calibot /opt/cali-premium-bot
sudo chmod 600 .env
```

Production `.env`: `PUBLIC_URL=https://premium.yourdomain.com`, `HOST=127.0.0.1`, `PORT=3000`, and the
Stripe **live** keys/price/webhook secret when you go live. Then register the commands once:

```bash
sudo -u calibot npm run register
```

### 4.2 systemd service (included: `deploy/cali-premium-bot.service`)

```bash
sudo cp deploy/cali-premium-bot.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now cali-premium-bot
sudo systemctl status cali-premium-bot
journalctl -u cali-premium-bot -f                  # live logs
```

The service runs as `calibot`, restarts automatically, and can only write to `data/`.

<details><summary>Alternative: pm2 instead of systemd</summary>

```bash
sudo npm i -g pm2
sudo -u calibot pm2 start src/index.js --name cali-premium-bot --cwd /opt/cali-premium-bot
sudo -u calibot pm2 save
sudo env PATH=$PATH pm2 startup systemd -u calibot --hp /opt/cali-premium-bot
```
</details>

### 4.3 nginx + HTTPS (certbot)

Stripe only sends live webhooks to **HTTPS** URLs.

```bash
sudo cp deploy/nginx.conf /etc/nginx/sites-available/cali-premium-bot
sudo sed -i 's/premium.example.com/premium.yourdomain.com/' /etc/nginx/sites-available/cali-premium-bot
sudo ln -s /etc/nginx/sites-available/cali-premium-bot /etc/nginx/sites-enabled/
sudo nginx -t && sudo systemctl reload nginx

sudo apt install -y certbot python3-certbot-nginx
sudo certbot --nginx -d premium.yourdomain.com --redirect -m you@example.com --agree-tos
curl https://premium.yourdomain.com/health          # {"ok":true}
```

Certbot renews the certificate automatically (`systemctl list-timers | grep certbot`).

### 4.4 Firewall

```bash
sudo ufw allow OpenSSH
sudo ufw allow 'Nginx Full'          # 80 + 443
sudo ufw enable
sudo ufw status                      # port 3000 is NOT open: the bot only listens on 127.0.0.1
```

### 4.5 Point Stripe at it

Add the webhook endpoint `https://premium.yourdomain.com/stripe/webhook` (section 2.4). Put its signing secret in `.env`
and run `sudo systemctl restart cali-premium-bot`. Then make a test-mode purchase through `/premium` and check that the
endpoint's page in the Dashboard shows `200` responses (failed deliveries show the error and are retried automatically).

### 4.6 Backups and updates

```bash
# daily DB backup (keeps 30 days)
sudo crontab -u calibot -e   ->   15 4 * * * /opt/cali-premium-bot/deploy/backup-db.sh

# update the code
cd /opt/cali-premium-bot && sudo unzip -o /tmp/cali-premium-bot.zip -d /opt/ \
  && sudo npm ci --omit=dev && sudo chown -R calibot:calibot . \
  && sudo -u calibot npm run register && sudo systemctl restart cali-premium-bot
```

`data/premium.db` is the source of truth for everyone's time, so back it up.

## 5. Docker / Railway (alternative)

```bash
docker build -t cali-premium-bot .
docker run -d --name cali-premium-bot --restart unless-stopped \
  -v $PWD/.env:/app/.env:ro -v cali-data:/app/data -p 127.0.0.1:3000:3000 cali-premium-bot
```

Mount the `.env` file, as shown, instead of using `--env-file`, because `--env-file` doesn't strip the `# comments`.
On **Railway**, deploy the repo (it uses the Dockerfile), add the variables in the Variables tab, and add a
**Volume** mounted at `/app/data`. Set `HOST=0.0.0.0`, then use the generated `https://...up.railway.app/stripe/webhook`
URL as the Stripe endpoint.

## 6. Going live checklist

- [ ] Stripe account activated, Product + $10/month price created in **live** mode, live `sk_live_` key, and live webhook secret in `.env`
- [ ] Customer portal configured in live mode
- [ ] Bot role above the Premium role, and nobody else can assign Premium by hand (the bot only removes roles it tracks)
- [ ] `/premium` → pay → role appears → RGF21 shows PREMIUM after **Re-check**
- [ ] DB backup cron set
- [ ] Terms/refund policy link on your Stripe Checkout (Settings > Public details)

## Security notes

* Secrets live only in `.env` on the server, never in the RGF21 `.cmd`. The app only needs the
  public guild and role IDs.
* The webhook route uses the raw body, and the Stripe signature is checked before anything else. Invalid requests get 400.
* Each event is stored with its ID in the same SQLite transaction as the time change, so retries and
  duplicates can never add time twice. If processing fails, nothing is stored and Stripe retries.
* The app itself can be patched to fake Premium (it is plain PowerShell). This bot makes the *payment → role* side
  solid. See the earlier review for options to harden the client.

## Automatic bug reports (#bugs)

App 4.4.0+ sends failures to `POST /api/bug-report` (src/bugs.js). Reports are redacted, deduplicated by
fingerprint in the `bug_reports` table and posted to the staff-only `🐞・bugs` channel:

- **New**: the first report of a fingerprint.
- **Repeat**: every 10th report, or once a day.
- **Regression**: a fixed bug coming back.

The channel is created by `node scripts/create-bugs-channel.js [--dry-run]`, which copies #staff-updates'
permissions and stores kv `bugs_channel_id`. setup-discord.js also knows the channel.

Triage: `node scripts/bugs.js --open --json`, `--show <fp>`, `--mark-fixed <fp> --in <version>`. See
BUG-TRIAGE.md. Off switch: `BUG_REPORTS=off`.

## Private command log (#command-log)

`src/command-log.js` posts a line for every slash command, context-menu command, button, select menu
and modal handled by the bot (autocomplete is skipped), plus anti-nuke actions and a "bot started"
line. Each line shows who (mention + id), the command and its options, the channel, ok/error and a
timestamp. Values that look like secrets are redacted by pattern: Discord/Bearer tokens, `key=`/`token=`
style pairs, Stripe keys, Premium tokens, JWTs, emails, license/product keys, long hex/base64 blobs.
(Redaction is by value, not by option name - if you add an option or modal field that takes a secret,
log it as `<redacted>` in `formatOptions`.) Lines are batched
(one flush every ~4 s, max 4 messages per flush, each <= 1900 characters, queue capped at 500) and sent
with mentions disabled.

- Create the channel: `sudo -u calibot node scripts/create-command-log-channel.js [--dry-run]`.
  It creates `🔒・command-log` with @everyone and **every role (including Admin) denied View Channel**,
  and only the server owner (view + history) and the bot itself (view, send, embed, history) allowed.
  It prints who currently holds Administrator (it never changes that) and stores the id in kv
  `command_log_channel_id` (`COMMAND_LOG_CHANNEL=` in .env overrides it).
  `--fix-permissions` re-applies the overwrites (e.g. after creating a new role).
- Turn it off: `COMMAND_LOG=off` in .env + restart.
- Audit-log events (channel/role/ban changes made outside the bot) are logged too, but only if the bot
  has **View Audit Log** (give it to the bot's role in Server Settings -> Roles). Without it they are
  silently skipped; the anti-nuke audit rules need the same permission.
- Note: Discord server owners and members with Administrator can still technically see every channel;
  the overwrites hide it from everyone else, including the Admin role, but not from Administrator holders.
- `scripts/setup-discord.js` never deletes #bugs or #command-log (their kv ids are protected).
