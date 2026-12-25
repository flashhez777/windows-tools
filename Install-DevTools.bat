@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Flash Windows Dev Tools Installer

rem Install Node.js LTS, FFmpeg and Python silently using Windows Package Manager.
rem Run as administrator so package installers can install machine-wide when required.

fltmc >nul 2>&1
if not "%errorlevel%"=="0" (
    echo Requesting administrator privileges...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

where.exe winget >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Windows Package Manager (winget) is not available.
    echo Install or update App Installer from Microsoft Store, then run this script again.
    pause
    exit /b 1
)

echo.
echo [1/4] Installing Node.js LTS...
winget install --id OpenJS.NodeJS.LTS --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
if errorlevel 1 goto :install_failed

echo.
echo [2/4] Installing FFmpeg...
winget install --id Gyan.FFmpeg --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
if errorlevel 1 goto :install_failed

echo.
echo [3/4] Installing Python 3.13...
winget install --id Python.Python.3.13 --exact --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
if errorlevel 1 goto :install_failed

echo.
echo [4/4] Updating the current user's PATH...
powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $dirs=@((Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'),(Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313'),(Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313\Scripts'),(Join-Path $env:ProgramFiles 'Python313'),(Join-Path $env:ProgramFiles 'Python313\Scripts'),(Join-Path $env:ProgramFiles 'FFmpeg\bin'),'C:\ffmpeg\bin'); $path=[Environment]::GetEnvironmentVariable('Path','User'); if($null -eq $path){$path=''}; foreach($dir in $dirs){if((Test-Path -LiteralPath $dir -PathType Container) -and (($path -split ';') -notcontains $dir)){$path=($path.TrimEnd(';')+';'+$dir).TrimStart(';')}}; [Environment]::SetEnvironmentVariable('Path',$path,'User'); Write-Host 'User PATH updated.'"
if errorlevel 1 goto :path_failed

echo.
echo [OK] Installation commands completed.
echo.
echo Installed command checks (open a NEW terminal if a command is not found here):
call :check node --version
call :check npm --version
call :check ffmpeg -version
call :check python --version
call :check py --version
echo.
echo PATH changes apply to newly opened terminals and applications.
echo If any tool is missing, check its installation in "winget list".
echo.
pause
exit /b 0

:check
where.exe %1 >nul 2>&1
if errorlevel 1 (
    echo [NOT FOUND] %1
) else (
    echo [FOUND] %1
    %* 2>nul
)
exit /b 0

:install_failed
echo.
echo [ERROR] A package installation failed. Review the winget output above.
echo No existing software was uninstalled or removed.
pause
exit /b 1

:path_failed
echo.
echo [ERROR] The user PATH could not be updated.
echo The packages may already be installed; add their executable directories to PATH manually if needed.
pause
exit /b 1
