@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Flash Windows Dev Tools Installer

rem Installs missing tools and checks for updates on every run.
rem Uses WinGet package IDs; does not uninstall existing applications.

set "LOG=%TEMP%\Flash-DevTools-Installer.log"
set "LISTLOG=%TEMP%\Flash-DevTools-WinGet-List.log"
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
if errorlevel 1 echo [WARNING] Source refresh failed. Continuing with configured sources.

echo.
echo [2/5] Checking Node.js LTS...
call :install_or_upgrade "OpenJS.NodeJS.LTS" "Node.js LTS"
if errorlevel 1 goto :failed

echo.
echo [3/5] Checking FFmpeg...
call :install_or_upgrade "Gyan.FFmpeg" "FFmpeg"
if errorlevel 1 goto :failed

echo.
echo [4/5] Checking Python 3.13...
call :install_or_upgrade "Python.Python.3.13" "Python 3.13"
if errorlevel 1 goto :failed

echo.
echo [5/5] Discovering executable folders and updating user PATH...
powershell.exe -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $candidates=[System.Collections.Generic.List[string]]::new(); $candidates.Add((Join-Path $env:ProgramFiles 'nodejs')); $pf86=[Environment]::GetEnvironmentVariable('ProgramFiles(x86)'); if($pf86){$candidates.Add((Join-Path $pf86 'nodejs'))}; $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\nodejs')); $candidates.Add((Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links')); $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313')); $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313\Scripts')); $candidates.Add((Join-Path $env:ProgramFiles 'Python313')); $candidates.Add((Join-Path $env:ProgramFiles 'Python313\Scripts')); $candidates.Add((Join-Path $env:ProgramFiles 'FFmpeg\bin')); $candidates.Add('C:\ffmpeg\bin'); $wingetPackages=Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages'; if(Test-Path -LiteralPath $wingetPackages){Get-ChildItem -LiteralPath $wingetPackages -Directory -ErrorAction SilentlyContinue | Where-Object {$_.Name -like 'Gyan.FFmpeg*'} | ForEach-Object {Get-ChildItem -LiteralPath $_.FullName -Filter ffmpeg.exe -File -Recurse -ErrorAction SilentlyContinue | ForEach-Object {$candidates.Add($_.DirectoryName)}}}; $userPath=[Environment]::GetEnvironmentVariable('Path','User'); $entries=@($userPath -split ';' | Where-Object {$_}); $seen=[System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase); foreach($entry in $entries){[void]$seen.Add($entry.Trim().TrimEnd('\'))}; $added=0; foreach($dir in $candidates){if((Test-Path -LiteralPath $dir -PathType Container) -and $seen.Add($dir.TrimEnd('\'))){$entries+= $dir; $added++}}; [Environment]::SetEnvironmentVariable('Path',($entries -join ';'),'User'); $machinePath=[Environment]::GetEnvironmentVariable('Path','Machine'); $env:Path=(@($entries) + @($machinePath -split ';' | Where-Object {$_})) -join ';'; Write-Host ('User PATH updated. Added {0} directory/directories.' -f $added); foreach($name in @('node','npm','ffmpeg','python','py')){$cmd=Get-Command $name -ErrorAction SilentlyContinue | Select-Object -First 1; if($cmd){Write-Host ('[FOUND] {0}: {1}' -f $name,$cmd.Source)}else{Write-Warning ('[NOT FOUND] {0} in this session; check PATH or the installer log.' -f $name)}}"
if errorlevel 1 goto :path_failed

echo.
echo [OK] Install/update checks completed.
echo PATH changes apply to newly opened terminals and applications.
echo Review "%LOG%" if a tool is not detected.
echo.
pause
exit /b 0

:install_or_upgrade
echo Checking installed state for %~2...
winget list --id "%~1" --exact --source winget --accept-source-agreements --disable-interactivity >"%LISTLOG%" 2>&1
findstr.exe /i /c:"%~1" "%LISTLOG%" >nul 2>&1
if not errorlevel 1 goto :upgrade_existing

echo %~2 is not installed. Installing latest available release...
winget install --id "%~1" --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity >>"%LOG%" 2>&1
if errorlevel 1 (
    echo [ERROR] Installation failed for %~2. See "%LOG%".
    type "%LOG%"
    exit /b 1
)
echo [OK] %~2 installed.
exit /b 0

:upgrade_existing
echo %~2 is installed. Checking the latest available release...
winget upgrade --id "%~1" --exact --source winget --silent --accept-package-agreements --accept-source-agreements --disable-interactivity >>"%LOG%" 2>&1
set "RESULT=%ERRORLEVEL%"
if "%RESULT%"=="0" (
    echo [OK] %~2 update check completed.
    exit /b 0
)
if "%RESULT%"=="-1978335189" (
    echo [OK] %~2 is already at the latest available version.
    exit /b 0
)
echo [ERROR] Update check failed for %~2. Exit code: %RESULT%
echo See "%LOG%" for details.
type "%LOG%"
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
