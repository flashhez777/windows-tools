@echo off
setlocal EnableExtensions
title Safe Windows 10 LTSC CPU and Power Tuner - Installer

echo.
echo Safe Windows 10 LTSC CPU and Power Tuner - Automated Installer
echo ==============================================================
echo.

where powershell.exe >nul 2>&1
if errorlevel 1 (
    echo [ERROR] Windows PowerShell was not found.
    pause
    exit /b 1
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $u='https://raw.githubusercontent.com/flashhez777/windows-tools/9e0e1662b0edb67de570cc64ab0b475ff1b508de/Install-Safe-Windows10-LTSC-Tune.ps1'; $p=Join-Path $env:TEMP ('Install-Safe-Windows10-LTSC-Tune-'+[guid]::NewGuid().ToString('N')+'.ps1'); try { Invoke-WebRequest -Uri $u -OutFile $p -UseBasicParsing; if ((Get-Item -LiteralPath $p).Length -lt 5000) { throw 'Installer download validation failed.' }; $c=[IO.File]::ReadAllText($p); foreach($m in @('Configure-Safe-Windows10-LTSC-CPU.ps1','/duplicatescheme','/rollback')) { if(-not $c.Contains($m)) { throw ('Installer validation failed: '+$m) } }; & powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File $p; exit $LASTEXITCODE } finally { if (Test-Path -LiteralPath $p) { Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue } }"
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
