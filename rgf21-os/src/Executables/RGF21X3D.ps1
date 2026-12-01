# RGF21: AMD dual-CCD Ryzen X3D CPUs (7900X3D, 7950X3D, 9900X3D, 9950X3D).
# AMD's 3D V-Cache driver parks the second chiplet while a game runs so the game stays on the V-Cache
# cores. It finds the game through Game Mode / the Game Bar and needs the Balanced plan's core parking.
# On those CPUs this puts Game Mode, Game Bar game detection and the Balanced plan back. Other CPUs: no change.
param([ValidateSet('User', 'Machine')][string]$Part = 'User')
$cpu = @(Get-CimInstance Win32_Processor -ErrorAction SilentlyContinue)[0]
$dualX3D = [bool]($cpu -and [string]$cpu.Name -match 'X3D' -and [int]$cpu.NumberOfCores -gt 8)
if (-not $dualX3D) { exit 0 }
if ($Part -eq 'User') {
    $gb = 'HKCU:\SOFTWARE\Microsoft\GameBar'
    if (-not (Test-Path $gb)) { New-Item -Path $gb -Force | Out-Null }
    Set-ItemProperty -Path $gb -Name AutoGameModeEnabled -Value 1 -Type DWord
    Set-ItemProperty -Path $gb -Name AllowAutoGameMode -Value 1 -Type DWord
    powercfg /setactive 381b4222-f694-41f0-9685-ff5bb260df2e
} else {
    Set-ItemProperty -Path 'HKLM:\SOFTWARE\Microsoft\WindowsRuntime\ActivatableClassId\Windows.Gaming.GameBar.PresenceServer.Internal.PresenceWriter' -Name ActivationType -Value 1 -Type DWord
}
