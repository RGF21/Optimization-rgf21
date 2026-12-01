@echo off
SETLOCAL EnableDelayedExpansion
powercfg -import "%windir%\modules\RGF21.pow" 77777777-7777-7777-7777-777777777777 >nul 2>&1
powercfg -SETACTIVE "77777777-7777-7777-7777-777777777777" >nul 2>&1
powercfg -changename "77777777-7777-7777-7777-777777777777" "RGF21 OS" "Gaming power plan by RGF21" >nul 2>&1
powercfg -delete a1841308-3541-4fab-bc81-f71556f20b4a >nul 2>&1
del %systemdrive%\windows\modules\RGF21.pow >nul 2>&1
for %%a in (
	EnhancedPowerManagementEnabled
	AllowIdleIrpInD3
	EnableSelectiveSuspend
	DeviceSelectiveSuspended
	SelectiveSuspendEnabled
	SelectiveSuspendOn
	WaitWakeEnabled
	D3ColdSupported
	WdfDirectedPowerTransitionEnable
	EnableIdlePowerManagement
	IdleInWorkingState
	WakeEnabled
) do for /f "delims=" %%b in ('reg query "HKEY_LOCAL_MACHINE\SYSTEM\CurrentControlSet\Enum" /s /f "%%a" ^| findstr "HKEY"') do Reg.exe add "%%b" /v "%%a" /t REG_DWORD /d "0" /f >nul 2>&1