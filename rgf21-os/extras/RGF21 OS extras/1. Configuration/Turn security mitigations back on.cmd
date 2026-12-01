@echo off
:: RGF21 OS - undoes the playbook's "mitigations off" choice and returns these protections to the Windows defaults:
:: Spectre/Meltdown fixes, Control Flow Guard, system and per-process exploit mitigations, ELAM, boot integrity checks,
:: LSA protection, Kernel DMA protection and kernel shadow stacks. Memory Integrity (HVCI) has its own script here.
:: Not restored: per-driver DmaRemappingCompatible values (the original values are not known).
fltmc >nul 2>&1 || (echo Right-click this file and choose "Run as administrator". & pause & exit /b)
set "K=HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\kernel"
for %%v in (MitigationOptions MitigationAuditOptions DisableExceptionChainValidation DisableControlFlowGuardXfg DisableControlFlowGuardExportSuppression DriveRemappingMitigation) do reg delete "%K%" /v %%v /f >nul 2>&1
for %%a in (fontdrvhost.exe dwm.exe lsass.exe svchost.exe WmiPrvSE.exe winlogon.exe csrss.exe audiodg.exe ntoskrnl.exe services.exe) do (
	reg delete "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\%%a" /v MitigationOptions /f >nul 2>&1
	reg delete "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\%%a" /v MitigationAuditOptions /f >nul 2>&1
)
set "MM=HKLM\SYSTEM\CurrentControlSet\Control\Session Manager\Memory Management"
for %%v in (FeatureSettingsOverride FeatureSettingsOverrideMask FeatureSettings) do reg delete "%MM%" /v %%v /f >nul 2>&1
reg delete "HKLM\SYSTEM\CurrentControlSet\Control\SCMConfig" /v EnableSvchostMitigationsPolicy /f >nul 2>&1
reg delete "HKLM\SYSTEM\CurrentControlSet\Control\Lsa" /v RunAsPPL /f >nul 2>&1
reg delete "HKLM\SYSTEM\CurrentControlSet\Control\DeviceGuard\Scenarios\KernelShadowStacks" /v Enabled /f >nul 2>&1
reg delete "HKLM\SOFTWARE\Policies\Microsoft\Windows\Kernel DMA Protection" /v DeviceEnumerationPolicy /f >nul 2>&1
bcdedit /deletevalue {current} disableelamdrivers >nul 2>&1
bcdedit /deletevalue {current} integrityservices >nul 2>&1
echo Protections are back to the Windows defaults. Restart your PC to finish.
pause
