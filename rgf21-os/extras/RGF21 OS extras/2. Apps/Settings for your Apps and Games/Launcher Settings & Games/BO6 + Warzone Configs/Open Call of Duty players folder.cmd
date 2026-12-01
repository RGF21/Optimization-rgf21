@echo off
:: RGF21 - opens the folder the BO6 / Warzone config files go in.
if not exist "%USERPROFILE%\Documents\Call of Duty\players" (echo Start Call of Duty once first, then run this again. & pause & exit /b)
explorer "%USERPROFILE%\Documents\Call of Duty\players"
