# Parses every PowerShell file of RGF21 and fails on a syntax error. Usage: pwsh build/check-syntax.ps1 app/rgf21.cmd packs/free/engine.ps1 ...
$Files = $args
$bad = 0
foreach ($f in $Files) {
    $tok = $null; $err = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Resolve-Path $f), [ref]$tok, [ref]$err)
    if ($err.Count) { $bad++; Write-Output "FAIL $f"; $err | Select-Object -First 10 | ForEach-Object { Write-Output ("  line {0}: {1}" -f $_.Extent.StartLineNumber, $_.Message) } }
    else { Write-Output ("OK   $f ({0} functions)" -f @($ast.FindAll({ $args[0] -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true)).Count) }
}
exit $bad
