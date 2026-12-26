@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Windows 10 LTSC 2021 - Safe Power Plan Tuning

rem ============================================================================
rem SAFE, WINDOWS-DEFAULTS-COMPATIBLE POWER PLAN TUNING
rem Target: Windows 10 Enterprise LTSC 2021 / build 19044
rem
rem This script changes ONLY the AC processor minimum and maximum values on a
rem duplicate of the currently active power plan. The original plan is preserved.
rem It does not change services, registry policy, Defender, Firewall, Update,
rem startup, drivers, memory/pagefile, networking, sleep, hibernation, or user files.
rem Processor boost, EPP, cooling, core parking, scheduler and DC values remain
rem Windows/device managed.
rem
rem IMPORTANT: 5% minimum and 100% maximum are conservative Windows-compatible
rem values, not a guaranteed performance increase. Many systems already use them.
rem
rem Run:
rem   Right-click this file -> Run as administrator
rem Roll back:
rem   ThisFile.bat /rollback "FULL_BACKUP_FOLDER"
rem ============================================================================

if /i "%~1"=="/rollback" goto check_admin_rollback
if not "%~1"=="" (
    echo [ERROR] Unknown argument: %~1
    echo Usage: %~nx0
    echo        %~nx0 /rollback "FULL_BACKUP_FOLDER"
    exit /b 2
)
goto check_admin_apply

:check_admin_apply
fltmc >nul 2>&1
if errorlevel 1 (
    echo.
    echo [ADMIN REQUIRED] No changes have been made.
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
    echo [ADMIN REQUIRED] No changes have been made.
    echo Right-click this file and select "Run as administrator".
    echo.
    pause
    exit /b 5
)
goto rollback

:apply
echo.
echo ============================================================
echo  Windows 10 LTSC 2021 - Safe Power Plan Tuning
echo ============================================================
echo.

set "BUILD="
set "EDITION="
for /f "tokens=3" %%V in ('reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v CurrentBuild 2^>nul ^| findstr /i "CurrentBuild"') do set "BUILD=%%V"
for /f "tokens=3" %%V in ('reg query "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion" /v EditionID 2^>nul ^| findstr /i "EditionID"') do set "EDITION=%%V"

if not "%BUILD%"=="19044" (
    echo [ERROR] Unsupported Windows build. Expected 19044; detected "%BUILD%".
    echo No changes were made.
    pause
    exit /b 2
)
if /i not "%EDITION%"=="EnterpriseS" if /i not "%EDITION%"=="IoTEnterpriseS" (
    echo [ERROR] Unsupported edition. Expected EnterpriseS or IoTEnterpriseS.
    echo Detected EditionID: "%EDITION%"
    echo No changes were made.
    pause
    exit /b 3
)

rem Capture PowerShell output through a temporary file. This avoids CMD FOR /F
rem nested-quote and pipe parsing, which caused the active-GUID read to fail.
set "OLDGUID="
set "GUID_OUT=%TEMP%\W10LTSC-active-%RANDOM%-%RANDOM%.txt"
powershell.exe -NoProfile -NonInteractive -Command "$s = (& powercfg.exe /getactivescheme 2>$null) -join ' '; if ($s -match '(?i)[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}') { [Console]::WriteLine($Matches[0]) }" > "%GUID_OUT%" 2>nul
if exist "%GUID_OUT%" set /p "OLDGUID="<"%GUID_OUT%"
if exist "%GUID_OUT%" del "%GUID_OUT%" >nul 2>&1
if not defined OLDGUID (
    echo [ERROR] Could not read the active power plan GUID.
    echo No changes were made.
    pause
    exit /b 4
)
call :validate_guid "%OLDGUID%"
if errorlevel 1 (
    echo [ERROR] Windows returned an invalid active power plan identifier.
    echo No changes were made.
    pause
    exit /b 4
)

rem Create a unique backup folder; never overwrite an earlier backup.
set "STAMP="
for /f "delims=" %%T in ('powershell.exe -NoProfile -NonInteractive -Command "Get-Date -Format yyyyMMdd-HHmmss-fff" 2^>nul') do set "STAMP=%%T"
if not defined STAMP set "STAMP=%DATE:/=-%_%TIME::=-%"
set "BACKUP_ROOT=%USERPROFILE%\Documents\Windows-Safe-Tune-Backups"
set "BACKUP=%BACKUP_ROOT%\%STAMP%-%RANDOM%"
if not exist "%BACKUP_ROOT%\" mkdir "%BACKUP_ROOT%" >nul 2>&1
if not exist "%BACKUP_ROOT%\" (
    echo [ERROR] Could not create backup root: "%BACKUP_ROOT%"
    pause
    exit /b 6
)
set "BACKUP_TRY=0"
:make_backup_folder
if exist "%BACKUP%\" goto backup_folder_collision
mkdir "%BACKUP%" >nul 2>&1
if not exist "%BACKUP%\" (
    echo [ERROR] Could not create unique backup directory: "%BACKUP%"
    pause
    exit /b 6
)
goto backup_folder_ready

:backup_folder_collision
set /a BACKUP_TRY+=1
set "BACKUP=%BACKUP_ROOT%\%STAMP%-%RANDOM%-%RANDOM%-%BACKUP_TRY%"
goto make_backup_folder

:backup_folder_ready
> "%BACKUP%\original-guid.txt" echo %OLDGUID%
if errorlevel 1 (
    echo [ERROR] Could not write backup metadata. No changes were made.
    pause
    exit /b 6
)
powercfg.exe /export "%BACKUP%\original.pow" %OLDGUID% >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Could not export the original plan. No changes were made.
    echo Backup folder: "%BACKUP%"
    pause
    exit /b 7
)
powercfg.exe /getactivescheme >"%BACKUP%\active-plan-before.txt" 2>&1
powercfg.exe /qh %OLDGUID% >"%BACKUP%\power-settings-before.txt" 2>&1
(
    echo EditionID=%EDITION%
    echo Build=%BUILD%
    echo OriginalPlanGUID=%OLDGUID%
    echo Created=%DATE% %TIME%
) >"%BACKUP%\system-version.txt"

echo [INFO] Original plan exported successfully.
echo [INFO] Creating a separate copy of the active plan...

set "NEWGUID="
set "GUID_OUT=%TEMP%\W10LTSC-duplicate-%RANDOM%-%RANDOM%.txt"
powershell.exe -NoProfile -NonInteractive -Command "$s = (& powercfg.exe /duplicatescheme '%OLDGUID%' 2>$null) -join ' '; if ($s -match '(?i)[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}') { [Console]::WriteLine($Matches[0]) }" > "%GUID_OUT%" 2>nul
if exist "%GUID_OUT%" set /p "NEWGUID="<"%GUID_OUT%"
if exist "%GUID_OUT%" del "%GUID_OUT%" >nul 2>&1
if not defined NEWGUID (
    echo [ERROR] Could not duplicate the active plan.
    echo The original plan remains active and unchanged.
    echo Backup: "%BACKUP%"
    pause
    exit /b 8
)
call :validate_guid "%NEWGUID%"
if errorlevel 1 (
    echo [ERROR] The duplicated plan returned an invalid identifier.
    echo The original plan remains active and unchanged.
    echo Backup: "%BACKUP%"
    pause
    exit /b 8
)

set "SUB_PROCESSOR=54533251-82be-4824-96c1-47b60b740d00"
set "MINIMUM=893dee8e-2bef-41e0-89c6-b55d0929964c"
set "MAXIMUM=bc5038f7-23e0-4960-96da-33abaf5935ec"

powercfg.exe /changename %NEWGUID% "Windows Defaults - Safe Performance" "Windows-managed policies; conservative AC processor limits." >nul 2>&1

echo.
echo [INFO] Setting AC minimum processor state to 5 percent...
powercfg.exe /setacvalueindex %NEWGUID% %SUB_PROCESSOR% %MINIMUM% 5 >nul 2>&1
if errorlevel 1 goto tuning_failed
echo [OK] AC minimum processor state command succeeded.
call :verify_setting "%NEWGUID%" "%SUB_PROCESSOR%" "%MINIMUM%" 5
if errorlevel 1 (
    echo [ERROR] AC minimum processor state read-back verification failed.
    goto tuning_failed
)

echo [INFO] Setting AC maximum processor state to 100 percent...
powercfg.exe /setacvalueindex %NEWGUID% %SUB_PROCESSOR% %MAXIMUM% 100 >nul 2>&1
if errorlevel 1 goto tuning_failed
echo [OK] AC maximum processor state command succeeded.
call :verify_setting "%NEWGUID%" "%SUB_PROCESSOR%" "%MAXIMUM%" 100
if errorlevel 1 (
    echo [ERROR] AC maximum processor state read-back verification failed.
    goto tuning_failed
)

echo [OK] Both processor settings passed read-back verification.
echo.
echo [INFO] Activating the copied power plan...
powercfg.exe /setactive %NEWGUID% >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Could not activate the copied plan.
    goto restore_original
)

rem Confirm the active plan actually changed to the new GUID.
set "VERIFYGUID="
set "GUID_OUT=%TEMP%\W10LTSC-verify-%RANDOM%-%RANDOM%.txt"
powershell.exe -NoProfile -NonInteractive -Command "$s = (& powercfg.exe /getactivescheme 2>$null) -join ' '; if ($s -match '(?i)[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}') { [Console]::WriteLine($Matches[0]) }" > "%GUID_OUT%" 2>nul
if exist "%GUID_OUT%" set /p "VERIFYGUID="<"%GUID_OUT%"
if exist "%GUID_OUT%" del "%GUID_OUT%" >nul 2>&1
if /i not "%VERIFYGUID%"=="%NEWGUID%" (
    echo [ERROR] Active-plan verification failed.
    goto restore_original
)

> "%BACKUP%\tuned-guid.txt" echo %NEWGUID%
powercfg.exe /getactivescheme >"%BACKUP%\active-plan-after.txt" 2>&1
powercfg.exe /qh %NEWGUID% >"%BACKUP%\power-settings-after.txt" 2>&1
(
    echo OriginalPlanGUID=%OLDGUID%
    echo TunedPlanGUID=%NEWGUID%
    echo BackupFolder=%BACKUP%
    echo Result=Success
) >"%BACKUP%\result.txt"

echo.
echo [SUCCESS] The copied power plan is active and verified.
echo Original plan: %OLDGUID%
echo Tuned plan:    %NEWGUID%
echo Backup folder: "%BACKUP%"
echo.
echo Unchanged: boost, EPP, cooling, core parking, scheduler,
echo all DC/battery values, services, security and Windows policies.
echo No reboot is required.
echo.
echo Roll back with:
echo "%~f0" /rollback "%BACKUP%"
echo.
pause
exit /b 0

:tuning_failed
echo.
echo [ERROR] A required processor setting could not be applied.
echo The copied plan will NOT be activated. The original remains active.
echo Backup folder: "%BACKUP%"
echo.
echo This can indicate that the setting is unavailable on this device.
(
    echo Result=FailedBeforeActivation
    echo OriginalPlanGUID=%OLDGUID%
    echo CopiedPlanGUID=%NEWGUID%
) >"%BACKUP%\result.txt"
pause
exit /b 9

:restore_original
echo [INFO] Attempting to reactivate the original plan...
powercfg.exe /setactive %OLDGUID% >nul 2>&1
if errorlevel 1 (
    echo [CRITICAL] Automatic reactivation failed.
    echo Open Control Panel ^> Power Options and select the original plan:
    echo %OLDGUID%
) else (
    echo [OK] Original plan is active again.
)
echo The original plan was never modified or deleted.
echo Backup folder: "%BACKUP%"
pause
exit /b 10

:verify_setting
set "ACTUAL_VALUE="
for /f "delims=" %%V in ('powershell.exe -NoProfile -NonInteractive -Command "$s = powercfg.exe /getacvalueindex %~1 %~2 %~3 2^>$null | Out-String; if ($s -match '0x([0-9a-fA-F]{8})') { [Convert]::ToUInt32($Matches[1],16) }" 2^>nul') do set "ACTUAL_VALUE=%%V"
if not "%ACTUAL_VALUE%"=="%~4" exit /b 1
exit /b 0

:validate_guid
powershell.exe -NoProfile -NonInteractive -Command "if ('%~1' -match '^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$') { exit 0 } else { exit 1 }" >nul 2>&1
exit /b %errorlevel%

:rollback
set "RB=%~2"
if not defined RB (
    echo Usage: %~nx0 /rollback "FULL_BACKUP_FOLDER_PATH"
    pause
    exit /b 11
)
if not exist "%RB%\original-guid.txt" (
    echo [ERROR] original-guid.txt was not found in:
    echo "%RB%"
    pause
    exit /b 12
)
set "RESTOREGUID="
set /p "RESTOREGUID="<"%RB%\original-guid.txt"
if not defined RESTOREGUID (
    echo [ERROR] The saved original GUID is empty.
    pause
    exit /b 13
)
call :validate_guid "%RESTOREGUID%"
if errorlevel 1 (
    echo [ERROR] The saved original GUID is malformed. Refusing rollback.
    pause
    exit /b 13
)
echo [INFO] Reactivating the original power plan...
powercfg.exe /setactive %RESTOREGUID% >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Could not activate the saved original plan.
    echo It may have been removed outside this script.
    echo Select an available plan in Control Panel ^> Power Options.
    pause
    exit /b 14
)
echo [SUCCESS] Original power plan is active again.
echo No original plan settings were overwritten or deleted.
pause
exit /b 0
