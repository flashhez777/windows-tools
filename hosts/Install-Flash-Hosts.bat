@echo off
setlocal
title Flash Hosts Installer
set "ENGINE=%~dp0Install-Flash-Hosts.ps1"
set "RAW=https://raw.githubusercontent.com/flashhez777/windows-tools/main/hosts/Install-Flash-Hosts.ps1"
set "STAGE=%TEMP%\Flash-Hosts-Installer-%RANDOM%-%RANDOM%.ps1"

echo [INFO] Downloading the latest standalone Flash Hosts engine...
where curl.exe >nul 2>&1
if not errorlevel 1 (
  curl.exe --fail --location --silent --show-error "%RAW%" --output "%STAGE%"
) else (
  powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12; Invoke-WebRequest -UseBasicParsing -Uri '%RAW%' -OutFile '%STAGE%' -TimeoutSec 45 } catch { exit 1 }"
)
if errorlevel 1 (
  if exist "%STAGE%" del /q "%STAGE%" >nul 2>&1
  echo [ERROR] Could not download the latest installer engine.
  exit /b 3
)
if not exist "%STAGE%" (
  echo [ERROR] Download did not create the installer file.
  exit /b 3
)
for %%F in ("%STAGE%") do if %%~zF LSS 5000 (
  del /q "%STAGE%" >nul 2>&1
  echo [ERROR] Downloaded installer is unexpectedly small; refusing to run it.
  exit /b 3
)
copy /y "%STAGE%" "%ENGINE%" >nul
set "COPYRC=%ERRORLEVEL%"
del /q "%STAGE%" >nul 2>&1
if not "%COPYRC%"=="0" (
  echo [ERROR] Could not replace the local installer engine.
  exit /b 4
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
