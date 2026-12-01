# RGF21 gaming extras that need a check first. Runs after the network cards are reinstalled.

# 1. Keep the DirectX shader cache: Storage Sense and Disk Cleanup stop deleting it on their own,
#    so games don't rebuild their shaders (stutter in the first matches) after Windows clears it.
$k = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Explorer\VolumeCaches\D3D Shader Cache'
if (Test-Path -LiteralPath $k) { Set-ItemProperty -LiteralPath $k -Name Autorun -Value 0 -Type DWord }

# 2. MSI interrupts for the graphics card, network cards and USB controllers - only for devices
#    whose hardware reports MSI support (DEVPKEY_PciDevice_InterruptSupport: 2 = MSI, 4 = MSI-X).
#    Storage controllers are left alone (forcing MSI on some of them stops Windows booting).
$devs = Get-PnpDevice -PresentOnly -ErrorAction SilentlyContinue |
    Where-Object { $_.InstanceId -like 'PCI\*' -and $_.Status -eq 'OK' -and @('Display', 'Net', 'USB') -contains $_.Class }
foreach ($d in $devs) {
    $p = Get-PnpDeviceProperty -InstanceId $d.InstanceId -KeyName 'DEVPKEY_PciDevice_InterruptSupport' -ErrorAction SilentlyContinue
    if (-not $p -or $null -eq $p.Data -or -not (([int]$p.Data) -band 6)) { continue }
    $sub = "SYSTEM\CurrentControlSet\Enum\$($d.InstanceId)\Device Parameters\Interrupt Management\MessageSignaledInterruptProperties"
    $key = [Microsoft.Win32.Registry]::LocalMachine.CreateSubKey($sub)
    if ($key) { $key.SetValue('MSISupported', 1, [Microsoft.Win32.RegistryValueKind]::DWord); $key.Close() }
}
