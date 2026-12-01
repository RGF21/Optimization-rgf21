# RGF21: remove the Xbox apps and their background services (only when "Remove Xbox apps" was picked).
# The Xbox controller accessory service (XboxGipSvc) stays, so Xbox wireless controllers still work.
# On dual-CCD Ryzen X3D CPUs the Game Bar stays: AMD's 3D V-Cache driver uses it to see that a game runs.
$cpu = @(Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue)[0]
$dualX3D = [bool]($cpu -and [string]$cpu.Name -match 'X3D' -and [int]$cpu.NumberOfCores -gt 8)
$apps = @('Microsoft.GamingApp', 'Microsoft.XboxApp', 'Microsoft.XboxGameOverlay', 'Microsoft.XboxSpeechToTextOverlay',
          'Microsoft.Xbox.TCUI', 'Microsoft.XboxIdentityProvider', 'Microsoft.GamingServices')
if (-not $dualX3D) { $apps += 'Microsoft.XboxGamingOverlay' }
foreach ($a in $apps) {
    Get-AppxPackage -AllUsers -Name $a -ErrorAction SilentlyContinue | Remove-AppxPackage -AllUsers -ErrorAction SilentlyContinue
    Get-AppxProvisionedPackage -Online | Where-Object DisplayName -eq $a | Remove-AppxProvisionedPackage -Online -ErrorAction SilentlyContinue | Out-Null
}
foreach ($s in 'XblAuthManager', 'XblGameSave', 'XboxNetApiSvc', 'GamingServices', 'GamingServicesNet') {
    if (Get-Service -Name $s -ErrorAction SilentlyContinue) { sc.exe config $s start= disabled | Out-Null }
}
