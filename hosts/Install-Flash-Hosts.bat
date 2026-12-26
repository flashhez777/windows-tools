@echo off
setlocal
title Flash Hosts Installer
set "ENGINE=%~dp0Install-Flash-Hosts.ps1"
set "RAW=https://raw.githubusercontent.com/flashhez777/windows-tools/main/hosts/Install-Flash-Hosts.ps1"
if not exist "%ENGINE%" (
  echo [INFO] Downloading only the Flash Hosts installer script...
  where curl.exe >nul 2>&1
  if not errorlevel 1 (
    curl.exe --fail --location --silent --show-error "%RAW%" --output "%ENGINE%"
  ) else (
    powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "Invoke-WebRequest -UseBasicParsing -Uri '%RAW%' -OutFile '%ENGINE%'"
  )
  if errorlevel 1 (echo [ERROR] Could not download the installer script.& exit /b 3)
)
fltmc >nul 2>&1
if errorlevel 1 (
  powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
  exit /b
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%ENGINE%" -Mode Install
set "RC=%ERRORLEVEL%"
echo.
if "%RC%"=="0" (echo Flash Hosts installed and verified.) else (echo [ERROR] See "%ProgramData%\Flash\Hosts\Flash-Hosts.log")
exit /b %RC%
