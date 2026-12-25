@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Flash Windows Dev Tools Installer

rem Primary provider: WinGet. Fallback provider: official/vendor release feeds.
rem Every run checks for current releases and updates or installs the tools.

set "LOG=%TEMP%\Flash-DevTools-Installer.log"
set "FALLBACK=%~dp0Install-DevTools-Fallback.ps1"
echo.
echo ============================================================
echo   Flash Windows Developer Tools
echo   Node.js LTS, FFmpeg and Python 3.13
echo ============================================================
echo.
echo Log: "%LOG%"
echo.

where.exe winget.exe >nul 2>&1
if errorlevel 1 goto :fallback

echo [1/4] Refreshing WinGet package sources...
winget source update --disable-interactivity >>"%LOG%" 2>&1
if errorlevel 1 echo [WARNING] WinGet source refresh failed; package operations will still be attempted.

echo.
echo [2/4] Checking Node.js LTS...
call :install_or_upgrade "OpenJS.NodeJS.LTS" "Node.js LTS"
if errorlevel 1 goto :fallback

echo.
echo [3/4] Checking FFmpeg...
call :install_or_upgrade "Gyan.FFmpeg" "FFmpeg"
if errorlevel 1 goto :fallback

echo.
echo [4/4] Checking Python 3.13...
call :install_or_upgrade "Python.Python.3.13" "Python 3.13"
if errorlevel 1 goto :fallback

echo.
echo [OK] WinGet install/update checks completed.
echo Refreshing PATH discovery...
call :refresh_path
if errorlevel 1 goto :path_failed
goto :success

:fallback
echo.
echo [INFO] WinGet is unavailable or a WinGet package operation failed.
echo [INFO] Switching to direct vendor-release installation.
if not exist "%FALLBACK%" (
    echo [ERROR] Fallback script not found: "%FALLBACK%"
    echo Download both installer files from the windows-tools repository.
    pause
    exit /b 1
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%FALLBACK%" -LogPath "%LOG%"
if errorlevel 1 (
    echo.
    echo [ERROR] Direct-download fallback failed. See "%LOG%".
    pause
    exit /b 1
)
goto :success

:install_or_upgrade
echo Checking %~2...
winget list --id "%~1" --exact --source winget --accept-source-agreements --disable-interactivity >"%TEMP%\Flash-DevTools-WinGet-List.log" 2>&1
findstr.exe /i /c:"%~1" "%TEMP%\Flash-DevTools-WinGet-List.log" >nul 2>&1
if errorlevel 1 (
    echo %~2 is missing. Installing...
    winget install --id "%~1" --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity >>"%LOG%" 2>&1
) else (
    echo %~2 is installed. Checking for updates...
    winget upgrade --id "%~1" --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity >>"%LOG%" 2>&1
)
set "RESULT=%ERRORLEVEL%"
if "%RESULT%"=="0" exit /b 0
if "%RESULT%"=="-1978335189" exit /b 0
echo [WARNING] WinGet operation failed for %~2. Exit code: %RESULT%
echo [INFO] The direct-download fallback will reconcile all three tools.
exit /b 1

:refresh_path
powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $dirs=@((Join-Path $env:LOCALAPPDATA 'Flash\DevTools\Node\current'),(Join-Path $env:LOCALAPPDATA 'Flash\DevTools\FFmpeg\bin'),(Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313'),(Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313\Scripts')); $old=[Environment]::GetEnvironmentVariable('Path','User'); $items=@($old -split ';' | Where-Object {$_}); foreach($d in $dirs){if((Test-Path -LiteralPath $d -PathType Container) -and -not ($items | Where-Object { $_.TrimEnd('\') -ieq $d.TrimEnd('\') })){$items+= $d}}; [Environment]::SetEnvironmentVariable('Path',($items -join ';'),'User'); Write-Host 'User PATH updated.'"
exit /b %ERRORLEVEL%

:path_failed
echo [ERROR] Could not update PATH. See the error above.
pause
exit /b 1

:success
echo.
echo [OK] Developer tools installation/update completed.
echo New terminals will receive the updated PATH.
echo Log: "%LOG%"
echo.
pause
exit /b 0
