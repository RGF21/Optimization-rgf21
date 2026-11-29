# RGF21 bug reports - triage

Live since 21 Nov 2026 (server deploy + app 4.4.0).

## How reports flow
1. **App (4.4.0+)** - `Send-BugReport` in `rgf21.cmd` sends a background POST (5 s timeout, never blocks the UI,
   max 5 per session, each problem once per session) when:
   - an unhandled UI error happens (`Dispatcher.UnhandledException`)       -> component `App`
   - a tweak fails to apply (each `Name: error` of the result)              -> `Apply`
   - an install fails (incl. ExitLag download / Authenticode signature)     -> `Install`
   - a Tools action ends with FAILED/Error                                  -> `Action`
   - the free pack fails its security check or the server errors            -> `Free pack`
   - the Premium pack can't be loaded                                       -> `Premium pack`
   - a background job crashes (EndInvoke error)                             -> `Job`
   - the wallpaper set/restore fails                                        -> `Wallpaper`
   Off switch: Settings page (More tab) > "Send automatic bug reports" (default ON), saved in
   `%LOCALAPPDATA%\cali tweaks\settings.json` as `{"BugReports":false}`.
   The app removes the Windows user name, PC name, user folders and Discord display name first. It adds
   `discordId` only when signed in.
   App *updates* themselves are done by the launcher (RGF21.exe 1.1.2), which has no reporter yet.
2. **Server** - `POST https://bot.rgf21.com/api/bug-report` (src/bugs.js):
   - JSON body, max 32 KB.
   - Fields: appVersion (required, `4.4.0` style), windowsBuild, component, action, errorMessage (required),
     stack, logTail, discordId (optional, shown as *unverified*).
   - Caps: error 1000 chars, stack 4000, log tail at most 40 lines of 300 chars and 6000 chars in total.
   - Redaction again on the server: user folders, e-mails, IPv4/IPv6, MACs, SIDs, Discord and Bearer tokens,
     Stripe keys, CALIP1 tokens, license keys, GUIDs, long hex, 17-20 digit ids, `key=value` secrets.
   - Rate limits: 10 per 10 min per IP, 300 per hour in total. Answers 202 `{ok,id}`, 400 `{error}` or 429.
     The IP is never stored.
   - Dedupe in SQLite table `bug_reports` (data/premium.db):
     - fingerprint = sha256(version | component | normalised error | top stack frame), first 16 hex.
     - Numbers, paths and GUIDs are normalised so the same bug groups together.
     - Each row keeps count, first_seen and last_seen.
     - `sig` = the same fingerprint without the version, to link one bug across versions.
3. **Discord #bugs** (`🐞・bugs`, id 1573729555980750871, STAFF category, same permissions as #staff-updates).
   The bot posts a compact embed:
   - **New bug**: the first report of a fingerprint.
   - **Repeat**: every 10th report, or the first report more than 24 h after the last post.
   - **Regression**: a bug marked fixed in X shows up again from version X or newer, either as the same
     fingerprint or the same `sig` in a newer version.

   The bot posts at most 30 per hour. Failed posts are retried every 5 min. Posts are queued while the bot
   is offline.
4. **Retention**: rows are deleted 12 months after `last_seen` (daily purge; stated on rgf21.com/privacy).

## Triage commands (on the VPS)
```sh
ssh -i ~/.ssh/rgf21_vps root@45.140.201.153
cd /opt/cali-premium-bot
sudo -u calibot node scripts/bugs.js --open --json          # open bugs, newest first (read-only)
sudo -u calibot node scripts/bugs.js --open                 # same, one line each
sudo -u calibot node scripts/bugs.js --show <fp>            # full row: stack, log tail, counts
sudo -u calibot node scripts/bugs.js --mark-fixed <fp> --in 4.4.1 --note "what was fixed"
sudo -u calibot node scripts/bugs.js --reopen <fp>
sudo -u calibot node scripts/bugs.js --ignore <fp>          # not a bug / won't fix
sudo -u calibot node scripts/bugs.js --fixed | --ignored | --all  [--limit N] [--json]
```
`<fp>` is the 16-hex fingerprint shown in the #bugs embed footer. A unique prefix of at least 6 characters
also works.

## Loop to "always fix them"
1. Run `--open --json`. Sort by count / last_seen. Use `--show <fp>` for the stack and log tail.
2. Reproduce and fix:
   - App bugs: in app/rgf21.cmd.
   - Free tweaks: in free/engine.ps1, which hot-reloads with no release.
   - Premium: in premium/.
3. Ship the fix:
   - App: publish the release (`scripts/publish-release.js`).
   - Pack: update the pack (`npm run validate-pack`).
4. `--mark-fixed <fp> --in <version that contains the fix>`. If it comes back on that version or newer,
   #bugs shows **Regression** and the bug is open again.
5. For pack-only fixes (no new app version), mark fixed in the *current* app version. If the bug happens
   again on that version, #bugs shows a regression.

## Off switches
- Server: `BUG_REPORTS=off` in .env, then restart. The endpoint answers 404 and no posts are made.
- Tuning: `BUG_RATE_PER_IP`, `BUG_RATE_GLOBAL`, `BUG_POSTS_PER_HOUR`, `BUGS_CHANNEL` (channel id override).

## Fixed bugs log

| Fingerprint | Reported | Bug | Root cause | Fix | Fixed in |
| --- | --- | --- | --- | --- | --- |
| `032b4609` | 2026-11-21, app 4.4.0, Windows 26300 | Premium "Ansel off" failed: `Couldn't change the setting (NVAPI_NOT_SUPPORTED)` | NVIDIA drivers since ~457 lock "Enable Ansel" (`0x1075D972`) in the global driver profile; the tweak wrote it there | Premium pack only (no app release): the tweak now sets Ansel in each installed game's own NVIDIA profile; `Set-NvSetting` writes game by game, skips and remembers profiles the driver locks (`%LOCALAPPDATA%\cali tweaks\nv-locked.json`, retried on every apply); if every profile is locked the switch shows as unavailable with a plain message instead of failing | Premium pack, 2026-11-21 17:44 CET (marked `--in 4.4.1`) |
| `90d1824d` | 2026-11-21, app 4.4.1, Windows 22631 (23H2) | Premium "Embedded mode" (Services) failed: `embeddedmode: [SC] ChangeServiceConfig FAILED 5: Access is denied.` | Windows 11 locks the start type of `embeddedmode`: even an elevated admin gets error 5 from ChangeServiceConfig (OpenService succeeds, so the service permissions don't show it). The service is manual/trigger-start and idle, so leaving it is harmless | Premium pack only (no app release): `svc-embedded` is now a custom tweak using new engine helpers `Set-SvcLockable` / `Test-SvcUsable`; on error 5 it logs a plain line, does not fail, remembers the service in `%LOCALAPPDATA%\cali tweaks\svc-locked.json` for that Windows build (a Windows update clears it) and the switch then shows as unavailable ("Windows locks this service on this PC…"). Other errors still fail and report. Other Svc tweaks can switch to the same helpers if a locked service shows up | Premium pack, 2026-11-21 21:05 CET (marked `--in 4.4.1`) |
| `82a9d148` | 2026-11-29, app 4.5.1, Windows 26300 (26H2) | Premium "Game traffic priority (QoS)" failed: `No installed games found.` | The tweak only took game .exe names from Epic manifests and Steam libraries (`Get-GameExes`) and threw when that list was empty, e.g. games from Riot, Battle.net, EA, Ubisoft or a Steam install outside the default folder | Premium pack only (no app release): when Epic/Steam give nothing it also scans the other launcher folders (`Get-GameFolders`, if the app has it), and it always adds a fixed list of popular competitive game .exe names (Fortnite, VALORANT, CS2, Apex, Siege, Rocket League, Overwatch, CoD, LoL, PUBG, Dota 2, Roblox). QoS policies match by .exe name, so this never fails and covers games installed later; the log says when only the popular list was used. Checked with a PowerShell parse + mocked run | Premium pack, 2026-11-29 18:15 CET (marked `--in 4.5.1`) |

Pack-only fixes have no app version: mark them fixed in the current app version so a repeat from an
up-to-date app is flagged as a regression, while old sessions that still hold the previous pack are not.

## ✅ on #bugs reports (only when fixed)
- The bot puts its own ✅ reaction on **every** #bugs message of a bug (first post, repeats, regressions)
  only while the bug's status is `fixed` and no open regression points back at it.
- `--mark-fixed` adds it right away; `--reopen`, `--ignore`, an automatic regression or a deleted fix
  removes the bot's own ✅ again. Other people's reactions are never touched.
- Message ids per bug: `bug_reports.message_ids` (JSON); the ones carrying the bot's ✅: `check_ids`.
- If Discord can't be reached from the script, the bot syncs on its next 5-minute flush (and at start).
- `node scripts/bugs.js --sync-checks [--backfill-messages]` re-syncs by hand; `--backfill-messages`
  links older #bugs posts by the fingerprint in the embed footer and reads the bot's existing ✅.
- Needs Add Reactions + Read Message History in #bugs (the bot's member overwrite there has both).
