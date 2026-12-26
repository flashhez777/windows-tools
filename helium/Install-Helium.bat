@echo off
setlocal
title Flash Helium Installer
set "SCRIPT=%~dp0Install-Helium.ps1"
if not exist "%SCRIPT%" (echo [ERROR] Install-Helium.ps1 missing beside launcher.& exit /b 2)
powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%SCRIPT%" %*
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" echo [ERROR] Helium setup failed. Log: "%TEMP%\Flash-Helium-Installer.log"
exit /b %RC%
