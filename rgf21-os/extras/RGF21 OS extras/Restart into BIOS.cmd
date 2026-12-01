@echo off
:: RGF21 OS - restarts the PC straight into the BIOS/UEFI setup (UEFI PCs only).
fltmc >nul 2>&1 || (echo Right-click this file and choose "Run as administrator". & pause & exit /b)
shutdown /r /fw /t 0
