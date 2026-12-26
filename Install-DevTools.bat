@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Flash Windows Developer Tools
set "SCRIPT=%~dp0Install-DevTools.ps1"
set "LOG=%TEMP%\Flash-DevTools-Installer.log"
echo.
echo ============================================================
echo   FLASH WINDOWS DEVELOPER TOOLS
echo   Stable + development builds: Node.js, Python, FFmpeg
echo ============================================================
echo Log: "%LOG%"
echo.
if not exist "%SCRIPT%" (
  echo [ERROR] Missing companion file: "%SCRIPT%"
  echo Download both installer files from https://github.com/flashhez777/windows-tools
  pause
  exit /b 1
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%SCRIPT%" -LogPath "%LOG%"
set "RESULT=%ERRORLEVEL%"
echo.
if "%RESULT%"=="0" (echo [OK] Installation and verification completed.) else (echo [ERROR] Failed with exit code %RESULT%. See "%LOG%".)
echo Open a new terminal to load the updated PATH.
pause
exit /b %RESULT%
