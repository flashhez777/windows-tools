@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FLASH - Restore Windows Update Policy Backup
color 1F

echo.
echo  ============================================================
echo   FLASH - Restore Windows Update Policy Backup
echo  ============================================================
echo.
echo  This restores the registry snapshot created by the enable tool.
echo  You can choose a restore point; ENTER selects the newest one.
echo.

fltmc >nul 2>&1
if errorlevel 1 (
    echo [INFO] Administrator permission is required. Requesting UAC...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

set "ENGINE=%~dp0WindowsUpdatePolicyEngine.ps1"
if not exist "%ENGINE%" (
    echo [ERROR] Missing helper: WindowsUpdatePolicyEngine.ps1
    pause
    exit /b 2
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%ENGINE%" -Mode Restore
set "RESULT=%ERRORLEVEL%"

echo.
if not "%RESULT%"=="0" echo [ERROR] Restore did not complete successfully.
pause
exit /b %RESULT%
