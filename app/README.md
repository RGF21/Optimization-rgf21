# RGF21 desktop app

| File | What it is |
|---|---|
| `rgf21.cmd` | The app, version **4.4.1**, byte-identical to the signed release served by rgf21.com at the time of writing (SHA-256 `72501391…26a3`). 4.4.1 adds a Sound page (Gaming tab: audio enhancements / spatial sound / communications ducking off, USB audio never sleeps, an output-format card with a guided 48 kHz button and a Bluetooth Hands-Free warning; the audio tweaks themselves live in the server packs). 4.4.0 added an opt-in ExitLag install (unticked by default; official signed installer from exitlag.com only) and a "Set RGF21 wallpaper" / "Restore previous wallpaper" option on the Overview page (pictures in `server/site/assets/wallpaper/`, served from rgf21.com/assets/wallpaper/). A batch/PowerShell polyglot: the first lines are a tiny batch launcher that starts Windows PowerShell 5.1 with this same file; everything after `#>` is PowerShell + WPF (XAML). |
| `launcher/` | `RGF21.exe`, the installer/auto-updater (C#, .NET Framework 4.8). Build: `launcher/build.sh` (needs the .NET 8 SDK; builds on Linux). |

## What is in `rgf21.cmd`

- Discord sign-in window (OAuth2 with a loopback `HttpListener` on `127.0.0.1:53682`), `Read-DiscordSession` / `Save-DiscordSession`, `Get-DiscordUser`.
- `Get-Hwid`: SHA-256 of a fixed salt + MachineGuid + motherboard serial + system-volume serial.
- Premium check: `POST https://bot.rgf21.com/api/premium/verify`, `Test-PremiumToken` verifies the signed token with the
  embedded **public** key (`$PremiumTokenPublicKey`); 3 h live re-check, 24 h offline grace.
- Secure pack loading: in-memory RSA key pair, `Start-SecureFetch`, `Open-FreePack`, `Import-PremiumPack`
  (decrypt, verify MAC and signature, load the code in memory; the Premium pack is never saved to disk).
- Tweak engine: registry / services / scheduled tasks / power / NVIDIA profile / INI mechanisms, live state
  detection, original-value backup and restore, restore points, offline undo.
- WPF UI: sign-in window, pack loader, main window with pages, pending-changes Apply bar.

## What is *not* in this file

Since 4.3.9 the **tweak catalogues are not inside the app**: the free tweaks/tools and the Premium tweaks are
downloaded from the server after sign-in, encrypted for that request. Those packs are private and not in this
repository (see `server/examples/` for the format). Without a connection, the app opens only its offline
undo screen.

## Public values in this file

The Discord OAuth **client ID**, the support channel link, the API URLs and the RSA **public** keys are public by
design: the app is downloadable by anyone from rgf21.com. No secret is embedded in the app.
