@echo off
:: RGF21 OS - undoes the playbook's "Windows Update off" choice: policies, disabled services and disabled update tasks.
:: Driver updates through Windows Update stay off, so your GPU driver is not replaced.
:: Best: right-click this file and choose "Run as TrustedInstaller" (needed to re-enable the Windows Update Medic service).
:: "Run as administrator" also works for everything else.
fltmc >nul 2>&1 || (echo Right-click this file and choose "Run as TrustedInstaller" or "Run as administrator". & pause & exit /b)
set "WU=HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate"
for %%v in (DoNotConnectToWindowsUpdateInternetLocations SetDisableUXWUAccess DisableDualScan TargetReleaseVersion TargetReleaseVersionInfo ProductVersion DeferFeatureUpdates DeferFeatureUpdatesPeriodInDays) do reg delete "%WU%" /v %%v /f >nul 2>&1
reg delete "%WU%\AU" /v NoAutoUpdate /f >nul 2>&1
reg delete "%WU%\AU" /v AUOptions /f >nul 2>&1
reg delete "HKLM\SOFTWARE\Policies\Microsoft\WindowsStore" /v DisableOSUpgrade /f >nul 2>&1
for %%t in ("Schedule Scan" "Schedule Scan Static Task" "Schedule Work" "Schedule Wake To Work" "Report Policies" "Start Oobe Expedite Work" "UUS Failover Task" "USO_UxBroker" "StartOobeAppsScanAfterUpdate" "StartOobeAppsScan_LicenseAccepted") do schtasks /change /tn "\Microsoft\Windows\UpdateOrchestrator\%%~t" /enable >nul 2>&1
schtasks /change /tn "\Microsoft\Windows\WaaSMedic\PerformRemediation" /enable >nul 2>&1
schtasks /change /tn "\Microsoft\Windows\WindowsUpdate\Scheduled Start" /enable >nul 2>&1
schtasks /change /tn "\Microsoft\Windows\WindowsUpdate\Refresh Group Policy Cache" /enable >nul 2>&1
sc config wuauserv start= demand >nul 2>&1
sc config UsoSvc start= delayed-auto >nul 2>&1
sc start UsoSvc >nul 2>&1
set "MEDIC=ok"
reg add "HKLM\SYSTEM\CurrentControlSet\Services\WaaSMedicSvc" /v Start /t REG_DWORD /d 3 /f >nul 2>&1 || set "MEDIC=fail"
gpupdate /target:computer /force >nul 2>&1
echo Windows Update is back on. Open Settings ^> Windows Update and check for updates.
if "%MEDIC%"=="fail" echo Note: the Windows Update Medic service could not be re-enabled as administrator. Updates still work; to re-enable it too, right-click this file and choose "Run as TrustedInstaller".
pause
