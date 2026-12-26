@echo off
setlocal
set "ENGINE=%~dp0Install-Flash-Hosts.ps1"
fltmc >nul 2>&1
if errorlevel 1 (powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"& exit /b)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%ENGINE%" -Mode Update -NoSchedule
exit /b %ERRORLEVEL%