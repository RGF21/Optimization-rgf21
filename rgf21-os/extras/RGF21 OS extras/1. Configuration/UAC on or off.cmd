@echo off
:: RGF21 - User Account Control. UAC doesn't change FPS. With UAC off, Microsoft Store apps
:: (Calculator, Xbox, Game Pass games) don't start and every program runs as administrator.
fltmc >nul 2>&1 || (echo Right-click this file and choose "Run as administrator". & pause & exit /b)
choice /c 12 /n /m "[1] UAC on (Windows default)  [2] UAC off"
set "K=HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System"
if %errorlevel% equ 1 (
    reg add "%K%" /v EnableLUA /t REG_DWORD /d 1 /f >nul
    reg add "%K%" /v ConsentPromptBehaviorAdmin /t REG_DWORD /d 5 /f >nul
    reg add "%K%" /v PromptOnSecureDesktop /t REG_DWORD /d 1 /f >nul
    sc config luafv start= system >nul 2>&1
) else (
    reg add "%K%" /v EnableLUA /t REG_DWORD /d 0 /f >nul
    reg add "%K%" /v ConsentPromptBehaviorAdmin /t REG_DWORD /d 0 /f >nul
    reg add "%K%" /v PromptOnSecureDesktop /t REG_DWORD /d 0 /f >nul
    sc config luafv start= disabled >nul 2>&1
)
echo Done. Restart the PC to finish.
pause
