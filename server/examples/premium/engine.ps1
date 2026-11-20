# EXAMPLE Premium engine. The real file is private (server-side only, never in this repository).
# The app dot-sources this code after it decrypts the pack it received from /api/premium/pack.
$ExampleStateFile = Join-Path $env:TEMP 'rgf21-example-state.txt'

function Test-ExampleState { Test-Path $ExampleStateFile }

function Set-ExampleState([bool]$On) {
    if ($On) { Set-Content -Path $ExampleStateFile -Value 'on' } else { Remove-Item $ExampleStateFile -ErrorAction SilentlyContinue }
}

function Invoke-PremiumAction([string]$Id) { $false }
