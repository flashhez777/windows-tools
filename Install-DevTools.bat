@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Flash Windows Dev Tools Installer

rem Installs or upgrades Node.js LTS, FFmpeg and Python using WinGet.
rem WinGet/package installers request elevation only when required.

set "LOG=%TEMP%\Flash-DevTools-Installer.log"
echo.
echo ============================================================
echo   Flash Windows Developer Tools
echo   Install missing tools and check for available updates
echo ============================================================
echo.
echo Log: "%LOG%"
echo.

where.exe winget.exe >nul 2>&1
if errorlevel 1 (
    echo [ERROR] WinGet is not installed or is not available in PATH.
    echo Install or update Microsoft App Installer, then run this script again.
    pause
    exit /b 1
)

echo [1/5] Refreshing WinGet package sources...
winget source update --disable-interactivity
if errorlevel 1 (
    echo [WARNING] Source refresh failed. Continuing with configured sources.
)

echo.
echo [2/5] Checking for and installing/upgrading Node.js LTS...
call :install_or_upgrade "OpenJS.NodeJS.LTS" "Node.js LTS"
if errorlevel 1 goto :failed

echo.
echo [3/5] Checking for and installing/upgrading FFmpeg...
call :install_or_upgrade "Gyan.FFmpeg" "FFmpeg"
if errorlevel 1 goto :failed

echo.
echo [4/5] Checking for and installing/upgrading Python 3.13...
call :install_or_upgrade "Python.Python.3.13" "Python 3.13"
if errorlevel 1 goto :failed

echo.
echo [5/5] Discovering installed executable folders and updating user PATH...
powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $candidates=[System.Collections.Generic.List[string]]::new(); $candidates.Add((Join-Path $env:ProgramFiles 'nodejs')); if($env:ProgramFilesx86){$candidates.Add((Join-Path $env:ProgramFilesx86 'nodejs'))}; $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\nodejs')); $candidates.Add((Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links')); $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313')); $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313\Scripts')); $candidates.Add((Join-Path $env:ProgramFiles 'Python313')); $candidates.Add((Join-Path $env:ProgramFiles 'Python313\Scripts')); $candidates.Add((Join-Path $env:ProgramFiles 'FFmpeg\bin')); $candidates.Add('C:\ffmpeg\bin'); $wingetPackages=Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'; if(Test-Path -LiteralPath $wingetPackages){Get-ChildItem -LiteralPath $wingetPackages -Directory -ErrorAction SilentlyContinue | Where-Object {$_.Name -like 'Gyan.FFmpeg*'} | ForEach-Object {Get-ChildItem -LiteralPath $_.FullName -Filter ffmpeg.exe -File -Recurse -ErrorAction SilentlyContinue | ForEach-Object {$candidates.Add($_.DirectoryName)}}}; $userPath=[Environment]::GetEnvironmentVariable('Path','User'); $entries=@($userPath -split ';' | Where-Object {$_}); $seen=[System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase); foreach($entry in $entries){[void]$seen.Add($entry.Trim().TrimEnd('\'))}; $added=0; foreach($dir in $candidates){if((Test-Path -LiteralPath $dir -PathType Container) -and $seen.Add($dir.TrimEnd('\'))){$entries+= $dir; $added++}}; [Environment]::SetEnvironmentVariable('Path',($entries -join ';'),'User'); $machinePath=[Environment]::GetEnvironmentVariable('Path','Machine'); $env:Path=(@($entries) + @($machinePath -split ';' | Where-Object {$_}) -join ';'); Write-Host ('User PATH updated. Added {0} directory/directories.' -f $added); foreach($name in @('node','npm','ffmpeg','python','py')){$cmd=Get-Command $name -ErrorAction SilentlyContinue | Select-Object -First 1; if($cmd){Write-Host ('[FOUND] {0}: {1}' -f $name,$cmd.Source)}else{Write-Warning ('[NOT FOUND] {0} in this session; check PATH or the installer log.' -f $name)}}"
if errorlevel 1 goto :path_failed

echo.
echo [OK] Install/update steps completed.
echo PATH changes apply to newly opened terminals and applications.
echo Review "%LOG%" if a tool is not detected.
echo.
pause
exit /b 0

:install_or_upgrade
echo Updating package source and checking %~2...
winget install --id "%~1" --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity --upgrade >>"%LOG%" 2>&1
set "RESULT=%ERRORLEVEL%"
if "%RESULT%"=="0" (
    echo [OK] %~2 is installed and up to date, or was updated successfully.
    exit /b 0
)
echo [ERROR] WinGet could not install/update %~2. Exit code: %RESULT%
echo See "%LOG%" for details.
exit /b 1

:failed
echo.
echo [ERROR] An installation or update failed. Remaining steps were stopped.
echo Log: "%LOG%"
pause
exit /b 1

:path_failed
echo.
echo [ERROR] PATH discovery/update failed. See the PowerShell error above.
echo Packages may already have been installed or updated.
echo Log: "%LOG%"
pause
exit /b 1
