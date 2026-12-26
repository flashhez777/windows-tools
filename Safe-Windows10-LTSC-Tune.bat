@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Safe Windows 10 LTSC CPU and Power Policy Tuner

rem Entry point for the PowerShell tuning engine.
rem Apply:    Safe-Windows10-LTSC-Tune.bat
rem Audit:    Safe-Windows10-LTSC-Tune.bat /audit
rem Rollback: Safe-Windows10-LTSC-Tune.bat /rollback "FULL_BACKUP_FOLDER"

set "ENGINE=%~dp0Configure-Safe-Windows10-LTSC-CPU.ps1"
if not exist "%ENGINE%" (
    echo [ERROR] Tuning engine is missing:
    echo "%ENGINE%"
    echo Re-run the automated installer.
    pause
    exit /b 20
)

fltmc >nul 2>&1
if errorlevel 1 (
    echo [ADMIN REQUIRED] No changes have been made.
    echo Right-click the Desktop shortcut and select Run as administrator.
    pause
    exit /b 5
)

if /i "%~1"=="/rollback" (
    if "%~2"=="" (
        echo Usage: %~nx0 /rollback "FULL_BACKUP_FOLDER"
        pause
        exit /b 2
    )
    powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%ENGINE%" -Mode Rollback -BackupPath "%~2"
    set "RC=%ERRORLEVEL%"
    pause
    exit /b %RC%
)

if /i "%~1"=="/audit" (
    powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%ENGINE%" -Mode Audit
    set "RC=%ERRORLEVEL%"
    pause
    exit /b %RC%
)

if not "%~1"=="" (
    echo [ERROR] Unknown argument: %~1
    echo Usage: %~nx0 [/audit]
    echo        %~nx0 /rollback "FULL_BACKUP_FOLDER"
    pause
    exit /b 2
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%ENGINE%" -Mode Apply
set "RC=%ERRORLEVEL%"
pause
exit /b %RC%
