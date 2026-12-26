@echo off
setlocal
set "ENGINE=%~dp0Install-Flash-Hosts.ps1"
if not exist "%ENGINE%" (echo [ERROR] Engine missing.& exit /b 2)
fltmc >nul 2>&1
if errorlevel 1 (powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"& exit /b)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%ENGINE%" -Mode Install
set "RC=%ERRORLEVEL%"
echo.
if "%RC%"=="0" (echo Flash Hosts installed and verified.) else (echo [ERROR] See %%ProgramData%%FlashHostsFlash-Hosts.log)
pause
exit /b %RC%