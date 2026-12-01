# RGF21 OS 1.1.2 (no C:\RGF21 folder on the PC any more)

Open-source edition: the RGF21 app is now downloaded from GitHub Releases (RGF21App.ps1) instead of rgf21.com.

## Removed from the playbook (nothing on the PC references them any more)
- custom.yml, 2 actions:
  - `!cmd robocopy "RGF21" "%systemdrive%\RGF21" ... & rd /s /q "RGF21"` (created C:\RGF21)
  - `!powerShell .\RGF21Shortcuts.ps1` (Desktop "RGF21 OS.lnk" -> C:\RGF21, and C:\RGF21\Restart into BIOS.lnk)
- Files: Executables/RGF21/ (the whole folder: 1. Configuration, 2. Apps, both readmes, desktop.ini),
  Executables/RGF21Shortcuts.ps1, Executables/Windows/System32/folder.ico (only used by that folder and its shortcut).
- Comment in custom.yml that pointed to C:\RGF21 updated.

## Moved to the download instead (RGF21-OS.zip -> "RGF21 OS extras")
- 1. Configuration (Restore Microsoft Store, Turn Windows Update back on, Turn security mitigations back on, UAC on or off,
  Memory Integrity HVCI, Change User Name), 2. Apps (links, settings screenshots, CoD configs), and a new
  Restart into BIOS.cmd that replaces the old shortcut. The readmes were already next to the playbook in the zip.

## Kept on purpose (not an "OS folder")
- %windir%\Web\Wallpaper\RGF21\img0.jpg (wallpaper + lock screen), the app's desktop/Start menu RGF21.lnk and
  %LOCALAPPDATA%\CaliTweaks (the app's own install location), %windir%\ServicesBackup\RGF21Services.reg.

## Unchanged
- Defaults, SupportedBuilds (22621, 22631, 26100, 26200, 26300), UniqueId, errorAction: Log on every action (1265 actions).
