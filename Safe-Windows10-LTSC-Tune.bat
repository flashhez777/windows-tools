@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Windows 10 LTSC 2021 - Safe Performance Tuning

rem ============================================================================
rem SAFE PERFORMANCE PROFILE
rem Target: Windows 10 Enterprise LTSC 2021 / build 19044
rem
rem Creates a COPY of the active power plan and adjusts selected AC processor
rem settings on that copy. The original plan is preserved and never modified.
rem Does not disable services, Defender, Firewall, Windows Update, or alter the
rem registry, startup applications, pagefile, networking, sleep, or user files.
rem
rem Usage:
rem   Safe-Windows10-LTSC-Tune.bat
rem   Safe-Windows10-LTSC-Tune.bat /rollback "BACKUP_FOLDER"
rem
rem Backup folder: %USERPROFILE%\Documents\Windows-Safe-Tune-Backups
rem ============================================================================

set "SCRIPT=%~f0"
set "BACKUP_ROOT=%USERPROFILE%\Documents\Windows-Safe-Tune-Backups"

net session >nul 2>&1
if errorlevel 1 (
    echo [INFO] Requesting administrator privileges...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%SCRIPT%' -ArgumentList '%*' -Verb RunAs"
    exit /b
)

if /i "%~1"=="/rollback" goto rollback

echo.
echo ============================================================
echo  Windows 10 LTSC 2021 - Conservative Performance Tuning
echo ============================================================
echo.

set "BUILD="
set "EDITION="
for /f "tokens=3" %%V in ('reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v CurrentBuild 2^>nul ^| findstr /i "CurrentBuild"') do set "BUILD=%%V"
for /f "tokens=3" %%V in ('reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v EditionID 2^>nul ^| findstr /i "EditionID"') do set "EDITION=%%V"

if not "%BUILD%"=="19044" (
    echo [ERROR] This script targets Windows build 19044.
    echo Detected build: %BUILD%
    echo No changes were made.
    pause
    exit /b 2
)

if /i not "%EDITION%"=="EnterpriseS" if /i not "%EDITION%"=="IoTEnterpriseS" (
    echo [ERROR] Expected Enterprise LTSC 2021 or IoT Enterprise LTSC 2021.
    echo Detected EditionID: %EDITION%
    echo No changes were made.
    pause
    exit /b 3
)

set "OLDGUID="
for /f "tokens=4" %%G in ('powercfg /getactivescheme 2^>nul') do set "OLDGUID=%%G"
if not defined OLDGUID (
    echo [ERROR] Could not identify the active power plan. No changes made.
    pause
    exit /b 4
)

for /f %%T in ('powershell.exe -NoProfile -Command "Get-Date -Format yyyyMMdd-HHmmss"') do set "STAMP=%%T"
set "BACKUP=%BACKUP_ROOT%\%STAMP%"
mkdir "%BACKUP%" >nul 2>&1
if not exist "%BACKUP%\" (
    echo [ERROR] Could not create backup directory:
    echo "%BACKUP%"
    pause
    exit /b 5
)

> "%BACKUP%\original-guid.txt" echo %OLDGUID%
powercfg /export "%BACKUP%\original.pow" %OLDGUID% >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Could not export the original power plan. No changes made.
    pause
    exit /b 6
)
powercfg /getactivescheme >"%BACKUP%\active-plan-before.txt" 2>&1
powercfg /qh %OLDGUID% >"%BACKUP%\power-settings-before.txt" 2>&1
(
    echo EditionID=%EDITION%
    echo Build=%BUILD%
) >"%BACKUP%\system-version.txt"

echo [INFO] Duplicating the current power plan...
set "NEWGUID="
for /f "tokens=4" %%G in ('powercfg /duplicatescheme %OLDGUID% 2^>nul') do set "NEWGUID=%%G"
if not defined NEWGUID (
    echo [ERROR] Could not duplicate the active plan. Original plan remains active.
    echo Backup: "%BACKUP%"
    pause
    exit /b 7
)

powercfg /changename %NEWGUID% "Safe Performance - Windows LTSC" "Conservative AC processor tuning; original plan preserved." >nul 2>&1

set "SUB_PROCESSOR=54533251-82be-4824-96c1-47b60b740d00"
set "MINIMUM=893dee8e-2bef-41e0-89c6-b55d0929964c"
set "MAXIMUM=bc5038f7-23e0-4960-96da-33abaf5935ec"
set "EPP=36687f9e-e3a5-4dbf-b1dc-15eb381c6863"
set "COOLING=94d3a615-a899-4ac5-ae2b-e4d8f634367f"
set "BOOST=be337238-0d82-4146-a960-4f3749d470c7"

echo.
echo [INFO] Configuring AC processor policy...
call :setsetting "%SUB_PROCESSOR%" "%MINIMUM%" 5 "Minimum processor state (5 percent)"
call :setsetting "%SUB_PROCESSOR%" "%MAXIMUM%" 100 "Maximum processor state (100 percent)"
call :setsetting "%SUB_PROCESSOR%" "%EPP%" 20 "Energy performance preference (20)"
call :setsetting "%SUB_PROCESSOR%" "%COOLING%" 1 "Active cooling policy"
call :setsetting "%SUB_PROCESSOR%" "%BOOST%" 2 "Efficient processor boost policy"

echo.
echo [INFO] Activating the tuned plan...
powercfg /setactive %NEWGUID%
if errorlevel 1 (
    echo [ERROR] Could not activate the tuned plan.
    echo Restoring the original plan as active...
    powercfg /setactive %OLDGUID% >nul 2>&1
    echo The original plan was not modified or deleted.
    echo Backup: "%BACKUP%"
    pause
    exit /b 8
)

> "%BACKUP%\tuned-guid.txt" echo %NEWGUID%
powercfg /getactivescheme >"%BACKUP%\active-plan-after.txt" 2>&1
powercfg /qh %NEWGUID% >"%BACKUP%\power-settings-after.txt" 2>&1

echo.
echo [SUCCESS] Safe performance power plan applied.
echo.
echo Original plan GUID: %OLDGUID%
echo Tuned plan GUID:    %NEWGUID%
echo Backup directory:   "%BACKUP%"
echo.
echo Only the duplicated plan's AC processor settings were adjusted.
echo Unsupported settings are skipped automatically.
echo No reboot is required.
echo.
echo To revert, run:
echo "%~nx0" /rollback "%BACKUP%"
echo.
pause
exit /b 0

:setsetting
powercfg /setacvalueindex %NEWGUID% %~1 %~2 %~3 >nul 2>&1
if errorlevel 1 (
    echo [SKIP] %~4 - not supported by this device or plan.
) else (
    echo [OK]   %~4
)
exit /b 0

:rollback
set "RB=%~2"
if not defined RB (
    echo Usage:
    echo   %~nx0 /rollback "FULL_BACKUP_FOLDER_PATH"
    pause
    exit /b 10
)
if not exist "%RB%\original-guid.txt" (
    echo [ERROR] original-guid.txt not found in:
    echo "%RB%"
    pause
    exit /b 11
)
set "RESTOREGUID="
set /p "RESTOREGUID="<"%RB%\original-guid.txt"
if not defined RESTOREGUID (
    echo [ERROR] Original power plan GUID is empty.
    pause
    exit /b 12
)
echo [INFO] Activating the preserved original power plan...
powercfg /setactive %RESTOREGUID%
if errorlevel 1 (
    echo [ERROR] Could not activate the original plan.
    echo The original plan was not deleted. Select it manually in Power Options.
    pause
    exit /b 13
)
echo [SUCCESS] Original power plan restored as the active plan.
echo The tuning script did not modify or delete the original plan.
pause
exit /b 0
