<p align="center"><img src="../assets/logo-512.png" width="128" alt="RGF21"></p>

# RGF21 - free and open-source Windows tuning for games

RGF21 is a Windows 10/11 app that tunes a gaming PC: privacy, background apps, NVIDIA/AMD settings,
Fortnite and other game profiles, power, network, input, interrupts, services and startup, plus health
checks, one-click installs, a connection test, a benchmark and restore points.

**Since version 5.0.0 RGF21 is completely free and open source (GPL-3.0).** Every page and tweak that
used to be Premium is included. There is no account, no sign-in, no payment, no hardware lock and no
server: the app works offline and sends nothing about you or your PC anywhere.

> **Use at your own risk.** RGF21 changes Windows settings, services, drivers and the registry. It makes a
> restore point before applying and every switch can be turned back off, but it comes with **no warranty**
> (GPL-3.0, sections 15-16). Read what a tweak does before you apply it.

## Install

1. Open the [latest release](https://github.com/RGF21/rgf21/releases/latest).
2. Download **RGF21.exe** (launcher: installs RGF21 for your Windows user, adds Start menu and desktop
   shortcuts) **or** **rgf21.cmd** (the whole app in one file, nothing installed).
3. Double-click it and allow the administrator prompt (Windows settings need admin rights).
   Windows SmartScreen may warn because the files are not code-signed: choose *More info > Run anyway*,
   or check the SHA-256 printed on the release page first.

Updating: download the new release and run it. The launcher installs its built-in app when it is newer
than the installed copy. There is no automatic update (no server).

## RGF21 OS (optional AME Wizard playbook)

`rgf21-os/` is the source of the RGF21 OS playbook 1.1.2 for [AME Wizard](https://ameliorated.io/)
(Windows 11 23H2 - 26H2). It strips and tunes a **fresh** Windows install. **Back up first**: it removes
parts of Windows that are hard to get back. The ready-made `RGF21-OS.zip` is attached to the releases;
read `rgf21-os/extras/Read Me - RGF21 OS.txt` before running it.

## Repository layout

| Path | What |
|---|---|
| `app/rgf21.cmd` | the app: a `.cmd` header that starts PowerShell/WPF; everything after it is PowerShell |
| `packs/free/`, `packs/premium/` | the tweak packs (formerly served by a server; "premium" is just the old name) |
| `build/build.py` | embeds the packs into `release/rgf21.cmd` (single file, works offline) |
| `app/launcher/` | `RGF21.exe` launcher (C#, .NET Framework 4.8) that embeds the built app |
| `assets/` | window background and wallpapers (downloaded by the app from this repo, optional) |
| `rgf21-os/` | RGF21 OS playbook source and checks |

## Build

```sh
python3 build/build.py                      # -> release/rgf21.cmd (+ .sha256)
app/launcher/build.sh                        # -> app/launcher/out/RGF21.exe (needs the .NET SDK 8+)
cd app/launcher/tests && dotnet run          # launcher tests
pwsh build/check-syntax.ps1 app/rgf21.cmd packs/free/*.ps1 packs/premium/*.ps1
python3 rgf21-os/tools/check.py rgf21-os/src # playbook checks
```

You can also run `app\rgf21.cmd` straight from a checkout: it reads `packs\` next to the `app` folder.

## Bugs and contributions

Open an [issue](https://github.com/RGF21/rgf21/issues) with your Windows version, the RGF21 version and
what happened (the support report button in the app's bottom bar removes your user name, PC name and IP).
Pull requests are welcome; contributions are accepted under GPL-3.0.

## Licence

Copyright (C) 2026 RGF21. RGF21 is free software: you can redistribute it and/or modify it under the terms
of the GNU General Public License as published by the Free Software Foundation, version 3. It is distributed
WITHOUT ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or FITNESS FOR A PARTICULAR
PURPOSE. See [LICENSE](../LICENSE) and [THIRD-PARTY.md](../THIRD-PARTY.md).
