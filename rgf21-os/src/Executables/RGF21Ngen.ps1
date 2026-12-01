$env:PATH = "$([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory());$env:PATH"
[AppDomain]::CurrentDomain.GetAssemblies() | % {
    if ($_.Location) {
       ngen install $_.Location | Out-Null
       $(Split-Path $_.Location -Leaf)
    }
}