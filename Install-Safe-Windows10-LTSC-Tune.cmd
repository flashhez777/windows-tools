@echo off
setlocal EnableExtensions
title Safe Windows 10 LTSC Tune - Installer

echo.
echo Safe Windows 10 LTSC Tune - Automated Installer
echo =================================================
echo.

where powershell.exe >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Windows PowerShell was not found.
    pause
    exit /b 1
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $u='https://raw.githubusercontent.com/flashhez777/windows-tools/116cf06f61c0d0c63a96f1904c47366da151d529/Install-Safe-Windows10-LTSC-Tune.ps1'; $p=Join-Path $env:TEMP ('Install-Safe-Windows10-LTSC-Tune-'+[guid]::NewGuid().ToString('N')+'.ps1'); try { Invoke-WebRequest -Uri $u -OutFile $p -UseBasicParsing; if ((Get-Item -LiteralPath $p).Length -lt 2000) { throw 'Installer download validation failed.' }; & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $p; $rc=$LASTEXITCODE; exit $rc } finally { if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue } }"
set "RC=%ERRORLEVEL%"

if not "%RC%"=="0" (
    echo.
    echo [ERROR] Installer exited with code %RC%.
    pause
    exit /b %RC%
)

echo.
echo [OK] Installer finished.
pause
exit /b 0
