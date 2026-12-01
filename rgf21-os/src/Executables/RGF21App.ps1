# RGF21 OS: installs the RGF21 app the same way RGF21.exe installs itself (per user, %LOCALAPPDATA%\CaliTweaks\RGF21.exe),
# plus a desktop and Start menu shortcut. The launcher (RGF21.exe, from GitHub Releases) has the app built in and installs it
# on first start. Offline or any failure: a "Download RGF21 app.url" shortcut on the desktop instead. Never fails the playbook.
$ErrorActionPreference = 'Stop'
$url     = 'https://github.com/RGF21/rgf21/releases/latest/download/RGF21.exe'   # open source: GitHub Releases
$baseDir = Join-Path $env:LOCALAPPDATA 'CaliTweaks'
$exe     = Join-Path $baseDir 'RGF21.exe'
$desktop = [Environment]::GetFolderPath('DesktopDirectory')
$programs = [Environment]::GetFolderPath('Programs')
$log     = Join-Path $env:LOCALAPPDATA 'CaliTweaks\rgf21-os-install.log'

function Write-Log([string]$m) { try { Add-Content -LiteralPath $log -Value ("{0:u}  {1}" -f (Get-Date), $m) } catch { } }

function New-Shortcut([string]$lnk) {
    $sh = New-Object -ComObject WScript.Shell
    $s = $sh.CreateShortcut($lnk)
    $s.TargetPath = $exe
    $s.WorkingDirectory = $baseDir
    $s.IconLocation = "$exe,0"
    $s.Description = 'RGF21 - Windows, tuned for games'
    $s.Save()
}

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    New-Item -ItemType Directory -Force -Path $baseDir | Out-Null
    $tmp = Join-Path $env:TEMP ('RGF21-' + [guid]::NewGuid().ToString('N') + '.exe')
    $ok = $false
    for ($i = 1; $i -le 3 -and -not $ok; $i++) {
        try {
            $wc = New-Object Net.WebClient
            $wc.Headers.Add('User-Agent', 'RGF21-OS-Playbook/1.1.2')
            $wc.DownloadFile($url, $tmp)
            $ok = $true
        } catch {
            Write-Log "download attempt $i failed: $($_.Exception.Message)"
            Start-Sleep -Seconds (5 * $i)
        }
    }
    if (-not $ok) { throw 'download failed (offline?)' }

    $bytes = [IO.File]::ReadAllBytes($tmp)
    if ($bytes.Length -lt 64KB -or $bytes.Length -gt 50MB -or $bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A) {
        Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue
        throw "the download is not a Windows program ($($bytes.Length) bytes)"
    }
    $hash = (Get-FileHash -LiteralPath $tmp -Algorithm SHA256).Hash
    Move-Item -LiteralPath $tmp -Destination $exe -Force
    Unblock-File -LiteralPath $exe -ErrorAction SilentlyContinue

    New-Shortcut (Join-Path $desktop 'RGF21.lnk')
    New-Shortcut (Join-Path $programs 'RGF21.lnk')
    # Same markers the launcher writes after making its own shortcuts, so it does not add duplicates on first start.
    $stamp = [DateTime]::UtcNow.ToString('o')
    foreach ($m in 'shortcuts.done', 'shortcuts-rgf21.done') { Set-Content -LiteralPath (Join-Path $baseDir $m) -Value $stamp -Encoding ASCII }
    Write-Log "installed $exe (SHA-256 $hash) with desktop and Start menu shortcuts"
} catch {
    Write-Log "RGF21 app not installed: $($_.Exception.Message). Leaving a download shortcut instead."
    try {
        [IO.File]::WriteAllText((Join-Path $desktop 'Download RGF21 app.url'), "[InternetShortcut]`r`nURL=https://github.com/RGF21/rgf21/releases`r`n", [Text.Encoding]::ASCII)
    } catch { Write-Log "could not write the download shortcut: $($_.Exception.Message)" }
}
exit 0
