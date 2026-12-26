@echo off
setlocal
title FLASH POWER SETTINGS VISIBILITY ENFORCER v7.0
echo.
echo ============================================================
echo  FLASH POWER SETTINGS VISIBILITY ENFORCER v7.0
echo  Native powrprof.dll API + REG_DWORD read-back verification
echo ============================================================
echo.
fltmc >nul 2>&1
if errorlevel 1 (
    echo Requesting administrator permission...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if defined PROCESSOR_ARCHITEW6432 set "PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%~dp0Unhide-All-Power-Settings.ps1" (
    echo ERROR: Companion file not found:
    echo "%~dp0Unhide-All-Power-Settings.ps1"
    echo Download BOTH files into the same folder.
    pause
    exit /b 10
)
"%PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0Unhide-All-Power-Settings.ps1"
set "RESULT=%errorlevel%"
echo.
if not "%RESULT%"=="0" echo FAILED with exit code %RESULT%. See the log path printed above.
if "%RESULT%"=="0" echo All discovered power settings passed Win32 API and registry verification.
echo.
pause
exit /b %RESULT%
