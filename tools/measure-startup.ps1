<#
tools/measure-startup.ps1 - how long Windows PowerShell 5.1 takes to read + parse the app, before any of
it runs. This is the cost the batch header pays on every start ([scriptblock]::Create(ReadAllText)).
Each run is a fresh powershell.exe, so PowerShell's parse cache can't make later runs look faster.
Runs nothing from the app. No admin needed.

  powershell -NoProfile -ExecutionPolicy Bypass -File tools\measure-startup.ps1 tools\asset-originals\rgf21.cmd.before-step1 app\rgf21.cmd
#>
param([Parameter(Mandatory = $true, Position = 0, ValueFromRemainingArguments = $true)][string[]]$Files, [int]$Runs = 7)
$ErrorActionPreference = 'Stop'
$template = '$sw = [Diagnostics.Stopwatch]::StartNew(); $t = [IO.File]::ReadAllText(''{0}''); [void][scriptblock]::Create($t); $sw.Elapsed.TotalMilliseconds'
foreach ($f in $Files) {
    $p = (Resolve-Path -LiteralPath $f).Path
    $inner = $template -f ($p -replace "'", "''")
    $ms = @(1..$Runs | ForEach-Object { [double](& powershell.exe -NoProfile -Command $inner) }) | Sort-Object
    $median = $ms[[int][Math]::Floor($ms.Count / 2)]
    '{0,-55} {1,8:N0} KB   read+parse median {2,6:N0} ms   (min {3:N0}, max {4:N0}, {5} runs)' -f $f, ((Get-Item -LiteralPath $p).Length / 1024), $median, $ms[0], $ms[-1], $Runs
}
