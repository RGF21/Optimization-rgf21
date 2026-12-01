@echo off
:: RGF21 - puts the Microsoft Store back. Needs internet. Store apps also need UAC on.
fltmc >nul 2>&1 || (echo Right-click this file and choose "Run as administrator". & pause & exit /b)
:: The playbook's Windows Update block also blocks the Store, so lift that part first.
reg delete "HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate" /v DoNotConnectToWindowsUpdateInternetLocations /f >nul 2>&1
echo Reinstalling the Microsoft Store, this can take a few minutes...
wsreset.exe -i
echo.
echo Done. If the Store doesn't appear in Start within a few minutes, restart the PC.
pause
