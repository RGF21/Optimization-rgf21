# RGF21: turn off ACPI devices a gaming PC doesn't use.
# On laptops the thermal zone and WMI-ACPI stay on: the fans, battery reporting and brightness /
# keyboard hotkeys of many laptops depend on them.
$laptop = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue).Count -gt 0
$devices = @('ACPI Processor Aggregator', 'ACPI Wake Alarm', 'Intel(R) Platform Monitoring Technology Device')
if (-not $laptop) { $devices += 'ACPI Thermal Zone', 'Microsoft Windows Management Interface for ACPI' }
Get-PnpDevice -FriendlyName $devices -ErrorAction Ignore | Disable-PnpDevice -Confirm:$false -ErrorAction Ignore
if (-not $laptop) { sc.exe config WmiAcpi start= disabled | Out-Null }
