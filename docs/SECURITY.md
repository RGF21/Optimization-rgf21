# RGF21 security design

What is protected, against whom, how, and where the limits are. Every mechanism below is in the code of this
repository (file names given).

## 1. Assets and threats

| Asset | Threat | Main defence |
|---|---|---|
| Payments / Premium time | Fake "I paid" requests, replayed or duplicated webhooks | Stripe signature check, idempotent event table, entitlement only from the DB |
| Premium content (the paid tweaks) | Cracking the app, sharing the content | Content never ships in the app; per-request encryption; watermark + fetch log |
| One licence = one PC | Account sharing | Hashed hardware ID bound server-side; `/resetpc` limited to once per 30 days |
| App updates | Malicious update (compromised download, MITM) | SHA-256 + RSA signature with a key that never leaves the server |
| User accounts on the site | Session theft, CSRF, XSS, clickjacking | Signed HttpOnly cookies, CSRF token + Origin check, strict CSP, frame-ancestors none |
| Server | Brute force, privilege escalation, exposure of internal ports | Key-only SSH, fail2ban, ufw, Node on 127.0.0.1, sandboxed systemd unit, non-root user |
| Secrets | Leak through git or logs | `.env` + keys outside git, mode 600, `.gitignore`, secret scanning before publishing |
| Discord server | "Nuke" by a compromised staff account or bot | Anti-nuke module (audit-log thresholds → strip roles, undo, alert) |

## 2. Keys and secrets

| Secret | Where | Used for | If it leaked |
|---|---|---|---|
| `DISCORD_TOKEN` | `.env` | Bot login | Attacker controls the bot → reset in Developer Portal |
| `DISCORD_CLIENT_SECRET` | `.env` | OAuth code exchange | Fake sign-ins for the app id → rotate |
| `STRIPE_SECRET_KEY` | `.env` | Create Checkout sessions, read subscriptions | Access to Stripe account → roll key (a restricted key is enough) |
| `STRIPE_WEBHOOK_SECRET` | `.env` | Verify webhook signatures | Forged payment events → roll endpoint secret |
| HWID signing key (RSA-2048) | `data/hwid-signing-key.pem` (0600) | Sign licence tokens; sign the free pack; derive the site session key | Forged licences → generate new key, ship app with new public key |
| Update signing key (RSA) | `data/update-signing-key.pem` (0600) | Sign releases | Malware updates → the most sensitive key; kept separate on purpose |

Only the **public** halves are in the app (`$PremiumTokenPublicKey` in `app/rgf21.cmd`) and in the launcher
(`app/launcher/src/Keys.cs`). Public keys can verify, not sign.

The site session key is `SITE_SESSION_SECRET` if set, otherwise `HMAC-SHA256(hwid private key PEM, "cali-site-session-v1")`
(`site.js → deriveSessionKey`): stable across restarts, never stored separately, never leaves the server.

## 3. Stripe webhook

`server/src/server.js`, `server/src/webhook.js`

- The route is registered **before** any JSON body parser and uses `express.raw({ type: 'application/json', limit: '1mb' })`,
  because Stripe signs the exact bytes; `stripe.webhooks.constructEvent(body, signature, secret)` rejects anything
  unsigned, tampered or too old (Stripe's timestamp tolerance) with HTTP 400.
- **Idempotency**: `processed_events(event_id PRIMARY KEY)`. The insert happens in the same SQLite transaction as
  every change the event causes, so a retried or duplicated delivery can never add time twice, and a crash
  mid-way leaves nothing half-applied.
- **Errors → 500** so Stripe retries (with backoff, for up to 3 days). Unknown event types return 200 and are ignored.
- **Plan allow-list** (`plans.js`): only the price IDs configured on the server can be put in a Checkout session,
  and the number of days is derived from the price on the paid invoice, not from anything the client sent.
- The Checkout success page is **never** trusted to grant Premium; it only displays the state the webhook wrote.

## 4. Licensing: identity, hardware lock, tokens

`server/src/hwid.js`, app functions `Get-Hwid`, `Test-PremiumToken`

**Identity.** The app signs the user in with Discord on a loopback redirect (`http://127.0.0.1:53682/callback`)
and gets the user's own access token (scope `identify`). The server never trusts a Discord ID sent by the
client: it calls `GET https://discord.com/api/v10/users/@me` with the token (8 s timeout). Invalid → 401;
Discord down → 502 (the app then uses its offline grace).

**Hardware ID.** `SHA-256("cali-tweaks|hwid|v1" | MachineGuid | baseboard serial | system-volume serial)`, lower-cased,
64 hex characters. Raw identifiers never leave the PC. Format checked server-side (`/^[a-f0-9]{64}$/`).

**Binding.** If the user is Premium and has no PC yet, `bindHwid` sets it with a conditional update; if two PCs race,
only one wins and the other gets `403 hwid_mismatch`. `/resetpc` clears the binding at most once per
`RESETPC_COOLDOWN_DAYS` (30); staff can reset without the cooldown.

**Token.** `CALIP1.<base64 JSON>.<base64 RSA-SHA256 signature>` with claims
`{ d: discordId, h: hwid, iat, exp, pe }`. `exp = min(now + 168 h, Premium end)`. The app verifies it with the public
key and accepts it offline for `$PremiumGraceHours` (24 h) for the same PC and account.

**Rate limits** (fixed window, in memory): 20 verify calls per IP per 10 min, 30 per Discord account per hour
(configurable). Answers include `Retry-After`.

## 5. Content packs: encryption, watermark, logging

`server/src/pack.js`, `server/src/free-pack.js`

**Premium pack request** `POST /api/premium/pack`, `Authorization: Bearer <token>`, body `{ hwid, pub: {n, e} }`.
The server checks, in order: IP rate limit → token signature → `exp` in the future, `iat` no older than
`PACK_TOKEN_MAX_AGE_HOURS` (24) and not in the future → `hwid` format → client key is RSA 2048–4096 →
token `h` equals body `hwid` → per-user rate limit → **database** says Premium active → DB `hwid` equals
this PC → token was issued **after** the latest PC binding (so a `/resetpc` revokes old tokens).

**Sealing** (`sealForClient`), chosen to work with .NET Framework / Windows PowerShell 5.1 (no AES-GCM there):

```
keys = 64 random bytes            # 32 = AES-256 key, 32 = HMAC-SHA256 key
iv   = 16 random bytes, nonce = 16 random bytes (hex)
ct   = AES-256-CBC(PKCS7)( gzip(plaintext) )
mac  = HMAC-SHA256(macKey, "CALIPACK1|" + nonce + "|" + hwid || iv || ct)
ek   = RSA-OAEP(SHA-1)(client public key, keys)
→ { v, alg, ek, iv, nonce, ct, mac }   (keys buffer zeroed after use)
```

Encrypt-then-MAC; the MAC binds the ciphertext to this PC's hash and this request's nonce, so a captured
response can't be opened with another key, used on another PC, or modified (tests check bad MAC, tampered byte,
wrong key). The app's key pair exists only in memory for that request.

**Watermark and audit.** The decrypted engine and UI code start with
`# RGF21 Premium pack <version> - licensed to Discord <id> - fetch <random id> - do not share`, and every fetch
(success or refusal reason) is written to `pack_fetches` with IP, versions and fetch ID. A leaked copy points
to the account that fetched it.

**Undo** `POST /api/premium/undo`: for people whose Premium ended, the server returns only what is needed to
turn Premium tweaks *off* (detection + off values + the helper functions they need, computed by dependency
analysis in `undoHelpers`), never the "on" values or apply code.

**Free pack** `POST /api/free/pack`: any signed-in Discord user. The inner JSON is **signed** with the HWID
key (the app verifies it with the public key it ships) and then sealed like the Premium pack. The Discord
token check is cached for 10 minutes by the **SHA-256 of the token** (the token itself is never stored).

**Validation before serving.** Both packs are validated on every load (`validatePack`, `validateFreePack`):
schema, allowed fields and categories, ASCII-only, here-string safety, no redefinition of the app's own
undo/loader core functions. An invalid pack is **never** served (503) and a fixed pack is picked up without a restart.

## 6. Signed updates

`server/src/release.js`, `server/scripts/publish-release.js`, `app/launcher/src/UpdateCore.cs`

- Message signed: `cali-tweaks-update|v1|<kind>|<version>|<sha256 hex>`, RSA PKCS#1 v1.5 with SHA-256.
  `kind` (`app` / `launcher`) and `version` are inside the signature → no cross-kind or version replay.
- The launcher checks size cap (64 MB), SHA-256 against `version.json`, then the signature with the public key
  compiled into the exe; writes to a temp file and renames (atomic swap). On the next start it re-checks the
  installed file's hash, so a modified local copy is detected.
- Release filenames served by `/releases/:name` must match a strict regex (no path traversal); downloads are
  rate limited per IP.

## 7. Website

`server/src/site.js`, `server/src/session.js`

- **OAuth2 authorization-code flow** with a random `state` stored in a signed, 10-minute cookie and compared in
  constant time. Discord access tokens are **revoked right after use** and never stored.
- **Session**: `HMAC-SHA256`-signed cookie value with an expiry inside (`x`), `HttpOnly; SameSite=Lax; Secure` (in
  production), 7 days. Verification uses `timingSafeEqual`.
- **CSRF**: every POST needs the per-session CSRF token from the form **and** (when the browser sends it) an
  `Origin` equal to the site origin.
- **Headers** on every page: `Content-Security-Policy` (`default-src 'none'`, scripts/styles/fonts from self only,
  images from self + Discord CDN, `form-action` self + Stripe, `frame-ancestors 'none'`, `base-uri 'none'`),
  `X-Frame-Options: DENY`, `X-Content-Type-Options: nosniff`, `Referrer-Policy`, `Permissions-Policy`,
  `Cross-Origin-Opener-Policy`; HSTS from nginx. A test asserts pages contain no inline `<script>` or `style=`.
- **Rate limits**: nginx `limit_req` (10 r/s, burst 40) plus per-route limits in the app (login, payments, downloads).
- **EU consumer law**: buying requires ticking the 14-day withdrawal waiver; the consent is stored in the
  Checkout metadata (`withdrawal_waiver`, `consent_at`).

## 8. Server hardening

| Layer | Setting |
|---|---|
| SSH | Key-only authentication (`PasswordAuthentication no`; root can only log in with a key), fail2ban |
| Firewall | `ufw` default deny incoming; allow OpenSSH, 80, 443 |
| Updates | `unattended-upgrades` for security patches |
| Service user | dedicated unprivileged user `calibot` (the service never runs as root) |
| systemd sandbox | `NoNewPrivileges`, `ProtectSystem=strict`, `ProtectHome`, `PrivateTmp`, `ProtectKernelTunables`, `ProtectControlGroups`, `RestrictSUIDSGID`, writable path only `data/` |
| Network exposure | Node listens on `127.0.0.1:3000`; only nginx is public |
| TLS | Let's Encrypt, auto-renew (`certbot.timer`), HSTS |

## 9. Discord anti-nuke

`server/src/antinuke.js`. Watches audit-log events per executor in rolling windows (for example 3 channel
deletes, 2 role deletes, 4 bans or 1 bot added within 60 s; one dangerous permission added to a role). When a
threshold is hit, the bot strips the executor's roles (timeout if it can't; kicks a rogue bot), undoes what it
can (deletes webhooks/channels/roles they created, restores deleted channels/roles from its snapshot, reverts
permission changes and settings, unbans, removes timeouts) and alerts staff + DMs the owner. The owner and the
bot itself are always exempt. It runs with a minimal permission set (no Administrator).

## 10. Honest limits

- **The client can be modified.** Anyone can edit a PowerShell script. The design accepts this: a patched app
  that "thinks" it is Premium still gets **no Premium content**, because the content only comes from the server
  after the server-side checks.
- **Hardware IDs can be spoofed** by a determined user (registry `MachineGuid`, serials). The lock raises the cost
  of casual sharing; it is not DRM-grade.
- **Decrypted content exists in memory** on the paying user's PC; the watermark and fetch log are the deterrent.
- **Rate limits are in-memory** and reset on restart; fine for one process, would need Redis or similar to scale out.
- **RSA-OAEP uses SHA-1** as the OAEP hash because that is what .NET Framework's `RSACryptoServiceProvider`
  supports; OAEP-SHA1 is still considered secure for key wrapping, but SHA-256 would be preferred on newer runtimes.
- **Backups**: `deploy/backup-db.sh` (SQLite online backup, 30-day retention) exists but must be scheduled with
  cron and copied off the server; see the roadmap.

## 11. Publishing this repository safely

Before publishing, the tree was built from an allow-list of folders (no `.env`, `data/`, `premium/`, `free/`,
`downloads/`, logs) and scanned with **gitleaks** plus pattern searches (`sk_live`, `rk_live`, `whsec_`, bot-token
shapes, `BEGIN … PRIVATE KEY`, the server IP). Test files contain only obviously fake values.
