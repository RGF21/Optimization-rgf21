<#
tools/extract-assets.ps1 - RGF21 4.5.1, optimization step 1: take the embedded images out of app/rgf21.cmd.

  $LogoB64     stays embedded, re-encoded at -LogoSize px (was ~54 KB of base64).
  $LogoIcoB64  stays embedded, rebuilt as a small 16/24/32/48/64 px .ico (was ~92 KB).
  $BgB64       is removed. The image goes to server\site\assets\app\bg-<sha12>.<ext> and the app
               keeps only $BgUrl + $BgSha256: it downloads the file once, checks the hash, caches it.

The usage sites of $LogoB64 and $LogoIcoB64 do not change (same variable, smaller picture).
Every remaining $BgB64 usage is listed at the end; change those to Set-AppBackground.

IMPORTANT: paste the background loader right after $DataDir / $logFile are created
(around line 1675 in 4.5.0), NOT after $undoCacheFile (~line 2865). The sign-in window
uses the background before $undoCacheFile exists. The sign-in call must keep
AlignmentX 'Right': Set-AppBackground $sr 'Background' 1.0 'Right'.
The icon includes a 64 px frame so the window icon stays sharp at 200% DPI.

Run on Windows, Windows PowerShell 5.1, from the repo root:
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\extract-assets.ps1          # dry run
  powershell -NoProfile -ExecutionPolicy Bypass -File tools\extract-assets.ps1 -Write   # rewrite app\rgf21.cmd

The original images are saved to tools\asset-originals\ the first time and used as the source on
every later run, so running it twice never shrinks an already shrunk logo again.
#>
[CmdletBinding()]
param(
    [string]$App = 'app\rgf21.cmd',
    [int]$LogoSize = 192,          # longest side in px. Use 2x the biggest size the logo is shown at in the XAML.
    [int]$BgMaxWidth = 2560,
    [int]$BgQuality = 85,
    [string]$BaseUrl = 'https://rgf21.com/assets/app',
    [switch]$Write
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

$root = (Get-Location).Path
$appPath = Join-Path $root $App
if (-not (Test-Path -LiteralPath $appPath)) { throw "Not found: $appPath (run this from the repo root)" }
$text = [IO.File]::ReadAllText($appPath)
$nl = if ($text.Contains("`r`n")) { "`r`n" } else { "`n" }

function Get-LineNo([int]$Index) { ($text.Substring(0, $Index) -split "`n").Count }

function Get-ImageKind([byte[]]$b) {
    if ($b.Length -ge 8 -and $b[0] -eq 0x89 -and $b[1] -eq 0x50 -and $b[2] -eq 0x4E -and $b[3] -eq 0x47) { return 'png' }
    if ($b.Length -ge 3 -and $b[0] -eq 0xFF -and $b[1] -eq 0xD8 -and $b[2] -eq 0xFF) { return 'jpg' }
    if ($b.Length -ge 4 -and $b[0] -eq 0 -and $b[1] -eq 0 -and $b[2] -eq 1 -and $b[3] -eq 0) { return 'ico' }
    'bin'
}

function Get-Sha256Hex([byte[]]$b) {
    $h = [Security.Cryptography.SHA256]::Create()
    try { ([BitConverter]::ToString($h.ComputeHash($b))).Replace('-', '').ToLowerInvariant() } finally { $h.Dispose() }
}

function Open-Bitmap([byte[]]$b) {
    $ms = New-Object IO.MemoryStream (, $b)   # kept open: GDI+ needs the stream for the bitmap's lifetime
    [Drawing.Bitmap]([Drawing.Image]::FromStream($ms))
}

# Scales $Src to fit MaxW x MaxH (never up). With -Canvas, centres it on a transparent square of that size.
function New-Scaled([Drawing.Bitmap]$Src, [int]$MaxW, [int]$MaxH, [int]$Canvas = 0) {
    $s = [Math]::Min(1.0, [Math]::Min($MaxW / $Src.Width, $MaxH / $Src.Height))
    $w = [Math]::Max(1, [int][Math]::Round($Src.Width * $s))
    $h = [Math]::Max(1, [int][Math]::Round($Src.Height * $s))
    $cw = $w; $ch = $h; $x = 0; $y = 0
    if ($Canvas) { $cw = $Canvas; $ch = $Canvas; $x = [int][Math]::Floor(($Canvas - $w) / 2); $y = [int][Math]::Floor(($Canvas - $h) / 2) }
    $bmp = New-Object Drawing.Bitmap $cw, $ch, ([Drawing.Imaging.PixelFormat]::Format32bppArgb)
    $g = [Drawing.Graphics]::FromImage($bmp)
    try {
        $g.Clear([Drawing.Color]::Transparent)
        $g.InterpolationMode = [Drawing.Drawing2D.InterpolationMode]::HighQualityBicubic
        $g.SmoothingMode = [Drawing.Drawing2D.SmoothingMode]::HighQuality
        $g.PixelOffsetMode = [Drawing.Drawing2D.PixelOffsetMode]::HighQuality
        $g.CompositingQuality = [Drawing.Drawing2D.CompositingQuality]::HighQuality
        $attr = New-Object Drawing.Imaging.ImageAttributes
        $attr.SetWrapMode([Drawing.Drawing2D.WrapMode]::TileFlipXY)   # no grey fringe at the edges
        $dest = New-Object Drawing.Rectangle $x, $y, $w, $h
        $g.DrawImage($Src, $dest, 0, 0, $Src.Width, $Src.Height, [Drawing.GraphicsUnit]::Pixel, $attr)
    } finally { $g.Dispose() }
    $bmp
}

function Get-PngBytes([Drawing.Bitmap]$b) {
    $ms = New-Object IO.MemoryStream
    $b.Save($ms, [Drawing.Imaging.ImageFormat]::Png)
    return , $ms.ToArray()
}

function Get-JpegBytes([Drawing.Bitmap]$b, [int]$Quality) {
    $codec = [Drawing.Imaging.ImageCodecInfo]::GetImageEncoders() | Where-Object { $_.MimeType -eq 'image/jpeg' }
    $ep = New-Object Drawing.Imaging.EncoderParameters 1
    $ep.Param[0] = New-Object Drawing.Imaging.EncoderParameter -ArgumentList ([Drawing.Imaging.Encoder]::Quality), ([long]$Quality)
    $ms = New-Object IO.MemoryStream
    $b.Save($ms, $codec, $ep)
    return , $ms.ToArray()
}

function Get-Pixels([Drawing.Bitmap]$b) {
    $r = New-Object Drawing.Rectangle 0, 0, $b.Width, $b.Height
    $d = $b.LockBits($r, [Drawing.Imaging.ImageLockMode]::ReadOnly, [Drawing.Imaging.PixelFormat]::Format32bppArgb)
    try {
        $buf = New-Object byte[] ($d.Stride * $b.Height)
        [Runtime.InteropServices.Marshal]::Copy($d.Scan0, $buf, 0, $buf.Length)
    } finally { $b.UnlockBits($d) }
    return , $buf
}

# True when any (sampled) pixel is not fully opaque. Sampling keeps this fast on a 1920+ px image.
function Test-HasAlpha([Drawing.Bitmap]$b) {
    if (-not [Drawing.Image]::IsAlphaPixelFormat($b.PixelFormat)) { return $false }
    $px = Get-Pixels $b
    for ($i = 3; $i -lt $px.Length; $i += 4 * 7) { if ($px[$i] -ne 255) { return $true } }
    $false
}

# One classic (DIB, 32-bit BGRA) icon frame. Works with WPF, WinForms NotifyIcon and System.Drawing.Icon.
function Get-IcoDibFrame([Drawing.Bitmap]$b) {
    $w = $b.Width; $h = $b.Height
    $px = Get-Pixels $b
    $stride = $w * 4
    $maskStride = [int]([Math]::Ceiling($w / 32.0) * 4)
    $ms = New-Object IO.MemoryStream
    $bw = New-Object IO.BinaryWriter $ms
    $bw.Write([int]40); $bw.Write([int]$w); $bw.Write([int]($h * 2))          # BITMAPINFOHEADER, height x2 (colour + mask)
    $bw.Write([int16]1); $bw.Write([int16]32); $bw.Write([int]0)
    $bw.Write([int]($stride * $h + $maskStride * $h)); $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0); $bw.Write([int]0)
    for ($y = $h - 1; $y -ge 0; $y--) { $bw.Write($px, $y * $stride, $stride) }  # rows bottom-up
    $bw.Write((New-Object byte[] ($maskStride * $h)))                           # AND mask all 0: the alpha channel does the work
    $bw.Flush()
    return , $ms.ToArray()
}

function New-IcoBytes([Drawing.Bitmap]$Src, [int[]]$Sizes) {
    $frames = New-Object 'System.Collections.Generic.List[byte[]]'
    foreach ($s in $Sizes) { $f = New-Scaled $Src $s $s $s; $frames.Add((Get-IcoDibFrame $f)); $f.Dispose() }
    $ms = New-Object IO.MemoryStream
    $bw = New-Object IO.BinaryWriter $ms
    $bw.Write([int16]0); $bw.Write([int16]1); $bw.Write([int16]$Sizes.Count)
    $offset = 6 + 16 * $Sizes.Count
    for ($i = 0; $i -lt $Sizes.Count; $i++) {
        $s = $Sizes[$i]; $len = $frames[$i].Length
        $bw.Write([byte]($s % 256)); $bw.Write([byte]($s % 256)); $bw.Write([byte]0); $bw.Write([byte]0)
        $bw.Write([int16]1); $bw.Write([int16]32); $bw.Write([int]$len); $bw.Write([int]$offset)
        $offset += $len
    }
    foreach ($f in $frames) { $bw.Write($f) }
    $bw.Flush()
    return , $ms.ToArray()
}

# --- 1. Find the three assignments -----------------------------------------------------------------
$pattern = @'
(?m)^(?<indent>[ \t]*)\$(?<scope>script:)?(?<name>LogoB64|LogoIcoB64|BgB64)[ \t]*=[ \t]*(?<val>@'\r?\n[\s\S]*?\r?\n'@|@"\r?\n[\s\S]*?\r?\n"@|'[^']*'|"[^"]*")
'@
$found = @{}
foreach ($m in [regex]::Matches($text, $pattern.Trim())) {
    $n = $m.Groups['name'].Value
    if ($found.ContainsKey($n)) { throw "`$$n is assigned more than once (lines $(Get-LineNo $found[$n].Match.Index) and $(Get-LineNo $m.Index)). Fix by hand first." }
    $rest = ($text.Substring($m.Index + $m.Length) -split "`n", 2)[0]
    if ($rest -notmatch '^[ \t]*(#.*)?\r?$') { throw "`$$n (line $(Get-LineNo $m.Index)) is not one plain string literal: '...$($rest.Trim())'. Join it into one string first." }
    $b64 = (($m.Groups['val'].Value -replace '^@?[''"]', '') -replace '[''"]@?$', '') -replace '\s', ''
    $found[$n] = @{ Match = $m; Bytes = [Convert]::FromBase64String($b64); Chars = $b64.Length }
}
foreach ($n in 'LogoB64', 'LogoIcoB64', 'BgB64') {
    if (-not $found.ContainsKey($n)) { Write-Warning "`$$n not found as a literal assignment in $App - skipped." }
}

# --- 2. Keep the originals (and use them as the source from now on) -----------------------------------
$origDir = Join-Path $root 'tools\asset-originals'
[void](New-Item -ItemType Directory -Force -Path $origDir)
$src = @{}
foreach ($n in @($found.Keys)) {
    $existing = @(Get-ChildItem -LiteralPath $origDir -Filter "$n.*" -ErrorAction SilentlyContinue)
    if ($existing.Count) { $src[$n] = [IO.File]::ReadAllBytes($existing[0].FullName); Write-Host "Source for `$$n : $($existing[0].Name) (saved original)" }
    else {
        $p = Join-Path $origDir "$n.$(Get-ImageKind $found[$n].Bytes)"
        [IO.File]::WriteAllBytes($p, $found[$n].Bytes); $src[$n] = $found[$n].Bytes
        Write-Host "Saved original `$$n -> $p"
    }
}

$repl = @()   # @{ Index; Length; Text }
$report = @()

# --- 3. Logo: smaller PNG, same variable ----------------------------------------------------------------
$logoBmp = $null
if ($found.ContainsKey('LogoB64')) {
    $logoBmp = Open-Bitmap $src['LogoB64']
    $small = New-Scaled $logoBmp $LogoSize $LogoSize
    $png = Get-PngBytes $small
    if ($png.Length -ge $src['LogoB64'].Length) { $png = $src['LogoB64']; Write-Host 'Logo: re-encoding did not help, keeping the original bytes.' }
    $b64 = [Convert]::ToBase64String($png)
    $m = $found['LogoB64'].Match
    $repl += @{ Index = $m.Index; Length = $m.Length; Text = "$($m.Groups['indent'].Value)`$$($m.Groups['scope'].Value)LogoB64 = '$b64'" }
    $report += "Logo     : $($logoBmp.Width)x$($logoBmp.Height) -> $($small.Width)x$($small.Height), base64 $($found['LogoB64'].Chars) -> $($b64.Length) chars"
}

# --- 4. Icon: 16/24/32/48/64 from the logo, same variable ----------------------------------------------------
if ($found.ContainsKey('LogoIcoB64')) {
    if (-not $logoBmp) { Write-Warning 'Icon skipped: it is rebuilt from the logo, and $LogoB64 was not found.' }
    else {
        $ico = New-IcoBytes $logoBmp @(16, 24, 32, 48, 64)
        $b64 = [Convert]::ToBase64String($ico)
        [IO.File]::WriteAllBytes((Join-Path $origDir 'preview-icon.ico'), $ico)
        $m = $found['LogoIcoB64'].Match
        $repl += @{ Index = $m.Index; Length = $m.Length; Text = "$($m.Groups['indent'].Value)`$$($m.Groups['scope'].Value)LogoIcoB64 = '$b64'" }
        $report += "Icon     : base64 $($found['LogoIcoB64'].Chars) -> $($b64.Length) chars (16/24/32/48/64 px; preview: tools\asset-originals\preview-icon.ico)"
    }
}

# --- 5. Background: out of the file, pinned by SHA-256 ----------------------------------------------------
$bgName = $null
if ($found.ContainsKey('BgB64')) {
    $bgSrc = $src['BgB64']
    $kind = Get-ImageKind $bgSrc
    $bg = Open-Bitmap $bgSrc
    $out = $bgSrc; $ext = $kind
    $alpha = Test-HasAlpha $bg
    if ($bg.Width -gt $BgMaxWidth -or ($kind -eq 'png' -and -not $alpha)) {
        $scaled = New-Scaled $bg $BgMaxWidth ([int]::MaxValue)
        if ($alpha) { $try = Get-PngBytes $scaled; $tryExt = 'png' } else { $try = Get-JpegBytes $scaled $BgQuality; $tryExt = 'jpg' }
        if ($try.Length -lt $out.Length) { $out = $try; $ext = $tryExt }
    }
    $sha = Get-Sha256Hex $out
    $bgName = "bg-$($sha.Substring(0, 12)).$ext"
    $assetDir = Join-Path $root 'server\site\assets\app'
    [void](New-Item -ItemType Directory -Force -Path $assetDir)
    [IO.File]::WriteAllBytes((Join-Path $assetDir $bgName), $out)
    $url = "$($BaseUrl.TrimEnd('/'))/$bgName"
    $m = $found['BgB64'].Match
    $ind = $m.Groups['indent'].Value; $sc = $m.Groups['scope'].Value
    $repl += @{ Index = $m.Index; Length = $m.Length; Text = "$ind`$$($sc)BgUrl    = '$url'   # 4.5.1: was ~$([int]($found['BgB64'].Chars / 1024)) KB of embedded base64. Downloaded once, hash-checked, cached.$nl$ind`$$($sc)BgSha256 = '$sha'" }
    $report += "Backgrnd : $($bg.Width)x$($bg.Height) $kind, alpha=$alpha -> server\site\assets\app\$bgName ($([int]($out.Length / 1024)) KB), base64 $($found['BgB64'].Chars) chars removed"
    $report += "           URL  $url"
    $report += "           SHA  $sha"
}

# --- 6. Apply to the text (from the end, so indexes stay right) ---------------------------------------------
$new = $text
foreach ($r in ($repl | Sort-Object { $_.Index } -Descending)) { $new = $new.Remove($r.Index, $r.Length).Insert($r.Index, $r.Text) }

$errs = $null; $tok = $null
[void][Management.Automation.Language.Parser]::ParseInput($new, [ref]$tok, [ref]$errs)
if ($errs.Count) { $errs | Select-Object -First 5 | ForEach-Object { Write-Warning "Parse: line $($_.Extent.StartLineNumber): $($_.Message)" }; throw 'The rewritten app does not parse. Nothing written.' }

Write-Host ''
$report | ForEach-Object { Write-Host $_ }
Write-Host ("File     : {0:N0} -> {1:N0} bytes ({2:N0} KB less)" -f $text.Length, $new.Length, (($text.Length - $new.Length) / 1024))

$left = @()
$i = 0
foreach ($line in ($new -split "`r?`n")) {
    $i++
    if ($line -match '\$(script:)?BgB64\b') { $left += ('  line {0,5}: {1}' -f $i, $line.Trim()) }
}
if ($left.Count) {
    Write-Host ''
    Write-Host 'Still using $BgB64 - change each one to Set-AppBackground (STEP1.md, part 4):' -ForegroundColor Yellow
    $left | ForEach-Object { Write-Host $_ }
}

if ($Write) {
    Copy-Item -LiteralPath $appPath -Destination (Join-Path $origDir 'rgf21.cmd.before-step1') -Force
    [IO.File]::WriteAllText($appPath, $new, (New-Object Text.UTF8Encoding $false))   # no BOM: the batch header must stay first
    Write-Host ''
    Write-Host "Written: $appPath (copy of the old file: tools\asset-originals\rgf21.cmd.before-step1)" -ForegroundColor Green
} else {
    Write-Host ''
    Write-Host 'Dry run: app\rgf21.cmd not changed. Run again with -Write to apply.' -ForegroundColor Cyan
}
