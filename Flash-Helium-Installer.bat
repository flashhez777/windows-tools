@echo off
setlocal
chcp 65001 >nul
title FLASH - Helium Browser Installer

echo.
echo ============================================================
echo   FLASH - HELIUM BROWSER INSTALLER
echo ============================================================
echo.

if not exist "%~dp0Flash-Helium-Installer.ps1" (
    echo [FLASH ERROR] Flash-Helium-Installer.ps1 was not found.
    echo Keep the BAT and PS1 files together in the same folder.
    echo.
    pause
    exit /b 2
)

where powershell.exe >nul 2>nul
if errorlevel 1 (
    echo [FLASH ERROR] Windows PowerShell 5.1 was not found.
    echo.
    pause
    exit /b 3
)

if defined PROCESSOR_ARCHITEW6432 (
    set "FLASH_POWERSHELL=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
) else (
    set "FLASH_POWERSHELL=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
)

"%FLASH_POWERSHELL%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Flash-Helium-Installer.ps1"
set "FLASH_EXIT_CODE=%ERRORLEVEL%"

echo.
if not "%FLASH_EXIT_CODE%"=="0" (
    echo [FLASH] Installer finished with errors. Exit code: %FLASH_EXIT_CODE%
) else (
    echo [FLASH] Finished.
)
echo.
pause
exit /b %FLASH_EXIT_CODE%
