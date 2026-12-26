@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Windows 10 LTSC 2021 - Windows Defaults Compatible Tuning

rem ============================================================================
rem WINDOWS-DEFAULTS-COMPATIBLE PERFORMANCE PROFILE
rem Target: Windows 10 Enterprise LTSC 2021 / build 19044
rem
rem Design:
rem   - No automatic UAC/elevation loop. Start once with "Run as administrator".
rem   - Duplicate the active plan; never overwrite the original.
rem   - Preserve Windows-managed processor boost, EPP, cooling and parking policy.
rem   - Set only AC processor minimum/maximum to conservative Windows-compatible
rem     values (5% / 100%). Unsupported controls are not touched.
rem   - No service, Defender, Firewall, Update, registry, startup, pagefile,
rem     networking, sleep, hibernation, or user-file changes.
rem
rem Usage:
rem   Right-click this BAT -> Run as administrator
rem   Safe-Windows10-LTSC-Tune.bat /rollback "BACKUP_FOLDER"
rem
rem Backup folder: %USERPROFILE%\Documents\Windows-Safe-Tune-Backups
rem ============================================================================

if /i "%~1"=="/rollback" goto check_admin_rollback
goto check_admin_apply

:check_admin_apply
fltmc >nul 2>&1
if errorlevel 1 (
    echo.
    echo [ADMIN REQUIRED] Windows protects power-plan changes.
    echo No elevation request was launched and no changes were made.
    echo.
    echo Right-click this file and select "Run as administrator".
    echo.
    pause
    exit /b 5
)
goto apply

:check_admin_rollback
fltmc >nul 2>&1
if errorlevel 1 (
    echo.
    echo [ADMIN REQUIRED] Activating a power plan requires elevation.
    echo No changes were made.
    echo Right-click this file and select "Run as administrator".
    echo.
    pause
    exit /b 5
)
goto rollback

:apply
echo.
echo ============================================================
echo  Windows 10 LTSC 2021 - Defaults-Compatible Tuning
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
set "BACKUP_ROOT=%USERPROFILE%\Documents\Windows-Safe-Tune-Backups"
set "BACKUP=%BACKUP_ROOT%\%STAMP%"
mkdir "%BACKUP%" >nul 2>&1
if not exist "%BACKUP%\" (
    echo [ERROR] Could not create backup directory:
    echo "%BACKUP%"
    pause
    exit /b 6
)

> "%BACKUP%\original-guid.txt" echo %OLDGUID%
powercfg /export "%BACKUP%\original.pow" %OLDGUID% >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Could not export the original plan. No changes made.
    pause
    exit /b 7
)
powercfg /getactivescheme >"%BACKUP%\active-plan-before.txt" 2>&1
powercfg /qh %OLDGUID% >"%BACKUP%\power-settings-before.txt" 2>&1
(
    echo EditionID=%EDITION%
    echo Build=%BUILD%
) >"%BACKUP%\system-version.txt"

echo [INFO] Duplicating the active Windows power plan...
set "NEWGUID="
for /f "tokens=4" %%G in ('powercfg /duplicatescheme %OLDGUID% 2^>nul') do set "NEWGUID=%%G"
if not defined NEWGUID (
    echo [ERROR] Could not duplicate the active plan. Original remains active.
    echo Backup: "%BACKUP%"
    pause
    exit /b 8
)

powercfg /changename %NEWGUID% "Windows Defaults - Safe Performance" "Windows-managed processor behavior; conservative AC limits." >nul 2>&1

set "SUB_PROCESSOR=54533251-82be-4824-96c1-47b60b740d00"
set "MINIMUM=893dee8e-2bef-41e0-89c6-b55d0929964c"
set "MAXIMUM=bc5038f7-23e0-4960-96da-33abaf5935ec"

echo.
echo [INFO] Applying only conservative AC processor limits...
call :setsetting "%MINIMUM%" 5 "AC minimum processor state (5 percent)"
call :setsetting "%MAXIMUM%" 100 "AC maximum processor state (100 percent)"

echo.
echo [INFO] Leaving Windows-managed policies unchanged:
echo  - Processor boost mode and energy preference
echo  - Core parking and scheduler policy
echo  - Active/passive cooling policy
echo  - All DC/battery values and all other power settings
echo.

powercfg /setactive %NEWGUID%
if errorlevel 1 (
    echo [ERROR] Could not activate the copied plan.
    echo Restoring the original plan as active...
    powercfg /setactive %OLDGUID% >nul 2>&1
    echo Original plan was not modified or deleted.
    echo Backup: "%BACKUP%"
    pause
    exit /b 9
)

> "%BACKUP%\tuned-guid.txt" echo %NEWGUID%
powercfg /getactivescheme >"%BACKUP%\active-plan-after.txt" 2>&1
powercfg /qh %NEWGUID% >"%BACKUP%\power-settings-after.txt" 2>&1

echo [SUCCESS] Defaults-compatible power plan activated.
echo.
echo Original plan GUID: %OLDGUID%
echo Tuned plan GUID:    %NEWGUID%
echo Backup directory:   "%BACKUP%"
echo.
echo No reboot is required. The original plan remains available.
echo To revert, run this file as administrator with:
echo "%~nx0" /rollback "%BACKUP%"
echo.
pause
exit /b 0

:setsetting
powercfg /setacvalueindex %NEWGUID% %SUB_PROCESSOR% %~1 %~2 >nul 2>&1
if errorlevel 1 (
    echo [SKIP] %~3 - not exposed by this device/plan.
) else (
    echo [OK]   %~3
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
echo [INFO] Reactivating the untouched original power plan...
powercfg /setactive %RESTOREGUID%
if errorlevel 1 (
    echo [ERROR] Could not activate the original plan.
    echo Select it manually in Control Panel ^> Power Options.
    pause
    exit /b 13
)
echo [SUCCESS] Original power plan restored as active.
echo The tuning script did not modify or delete the original plan.
pause
exit /b 0
