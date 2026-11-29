# App image assets (4.5.1)

`extract-assets.ps1` shrinks the embedded logo and icon in `app/rgf21.cmd` and
moves the window background out to `server/site/assets/app/bg-<sha12>.jpg`.
Run it on Windows PowerShell 5.1 from the repo root (it uses System.Drawing):

```bat
powershell -NoProfile -ExecutionPolicy Bypass -File tools\extract-assets.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools\extract-assets.ps1 -Write
```

The loader functions must be defined right after `$DataDir` is created, because
the sign-in window paints the background before `$undoCacheFile` exists. Keep
`AlignmentX = Right` on the sign-in root. The icon is 16/24/32/48/64 px so it
stays sharp at 200% DPI.

`asset-originals/` holds the 4.5.0 source images so a later run does not shrink
an already-shrunk logo. Do not commit `rgf21.cmd.before-step1`.

`measure-startup.ps1` times how long Windows PowerShell 5.1 takes to read and
parse the app (it does not run it).

Do not publish a signed 4.5.1 release until `https://rgf21.com/assets/app/bg-<sha12>.jpg`
is live and its SHA-256 matches `$BgSha256` in the app.
