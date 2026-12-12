@echo off
setlocal EnableExtensions
chcp 65001 >nul
title FLASH - Enable Windows Update and Insider Experimental Policies
color 1F

echo.
echo  ============================================================
echo   FLASH - Windows Update, Drivers, Microsoft Update, Store and Insider
echo  ============================================================
echo.
echo  Enables Windows Update, Microsoft Update, Store updates and all four
echo  public Windows Update scan sources. Also enables Insider Experimental
echo  (legacy Canary policy) preview builds and optional diagnostic data.
echo  Preview builds can be unstable and may require a clean reinstall to leave.
echo.

:: Request elevation.
fltmc >nul 2>&1
if errorlevel 1 (
    echo [INFO] Administrator permission is required. Requesting UAC...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

set "ENGINE=%~dp0WindowsUpdatePolicyEngine.ps1"
set "REGFILE=%~dp0Enable-Windows-Update-Policies.reg"

if not exist "%ENGINE%" (
    echo [ERROR] Missing helper: WindowsUpdatePolicyEngine.ps1
    pause
    exit /b 2
)

if not exist "%REGFILE%" (
    echo [ERROR] Missing registry file: Enable-Windows-Update-Policies.reg
    pause
    exit /b 2
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%ENGINE%" -Mode Apply -RegistryFile "%REGFILE%"
set "RESULT=%ERRORLEVEL%"

echo.
if "%RESULT%"=="0" (
    echo [SUCCESS] Windows Update and Insider preview policies are configured.
    echo [INFO] Complete Windows Insider account/channel enrollment in Settings.
    start "" "ms-settings:windowsinsiderprogram"
    start "" "ms-settings:windowsupdate"
) else if "%RESULT%"=="3" (
    echo [SKIPPED] Organization or WSUS management was detected. No changes were made.
) else (
    echo [ERROR] The operation reported an error. Review the PowerShell output above.
)
echo.
pause
exit /b %RESULT%
