@echo off
setlocal
set "SCRIPT=%~dp0vscode\Install-VSCode.ps1"

if not exist "%SCRIPT%" (
    echo [ERROR] Cannot find "%SCRIPT%".
    echo Extract the complete windows-tools repository before running this installer.
    exit /b 2
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" %*
set "EXITCODE=%ERRORLEVEL%"
exit /b %EXITCODE%
