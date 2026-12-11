@echo off
setlocal EnableExtensions

title CMD and PowerShell - Color 1F and Segoe UI

rem ============================================================================
rem CMD + Windows PowerShell + PowerShell 7 console appearance
rem
rem Registry scope : HKCU\Console (per-user; no elevation required)
rem Color          : 1F = bright white foreground on dark blue background
rem Font           : Segoe UI, 16 px, light (300) - BSOD-style
rem
rem The script configures:
rem   1. Global console defaults (HKCU\Console)
rem   2. Known CMD and Windows PowerShell executable-specific keys
rem   3. Existing CMD / PowerShell / pwsh console keys and title keys found
rem      below HKCU\Console
rem
rem It writes every color-table DWORD (ColorTable00 through ColorTable15),
rem ScreenColors, PopupColors, FontFamily, FontSize and FontWeight, plus FaceName.
rem Other console behavior settings are deliberately left unchanged.
rem ============================================================================

set "FAILED=0"
set "KEYCOUNT=0"
set "PCT=%%"
set "BACKUP=%~dp0Console-Backup-%RANDOM%.reg"

echo.
echo ================================================================
echo  CMD / PowerShell console appearance configuration
echo ================================================================
echo  Color : 1F - bright white on dark blue
echo  Font  : Segoe UI Light - 16 px - weight 300 (BSOD-style)
echo.

rem Back up all current per-user console settings before changing anything.
reg export "HKCU\Console" "%BACKUP%" /y >nul 2>&1
if errorlevel 1 (
    echo [WARNING] Could not export HKCU\Console. The key may not exist yet.
) else (
    echo [OK] Backup created: "%BACKUP%"
)

rem ---------------------------------------------------------------------------
rem 1. Global defaults. These apply to console applications without overrides.
rem ---------------------------------------------------------------------------
set "KEY=HKCU\Console"
call :ApplyConsoleSettings

rem ---------------------------------------------------------------------------
rem 2. Explicit Windows system paths, including 32-bit compatibility paths.
rem    PCT keeps %SystemRoot% and %ProgramFiles% literal in the registry key name.
rem ---------------------------------------------------------------------------
set "KEY=HKCU\Console\%PCT%SystemRoot%PCT%_System32_cmd.exe"
call :ApplyConsoleSettings

set "KEY=HKCU\Console\%PCT%SystemRoot%PCT%_SysWOW64_cmd.exe"
call :ApplyConsoleSettings

set "KEY=HKCU\Console\%PCT%SystemRoot%PCT%_Sysnative_cmd.exe"
call :ApplyConsoleSettings

set "KEY=HKCU\Console\%PCT%SystemRoot%PCT%_System32_WindowsPowerShell_v1.0_powershell.exe"
call :ApplyConsoleSettings

set "KEY=HKCU\Console\%PCT%SystemRoot%PCT%_SysWOW64_WindowsPowerShell_v1.0_powershell.exe"
call :ApplyConsoleSettings

set "KEY=HKCU\Console\%PCT%SystemRoot%PCT%_Sysnative_WindowsPowerShell_v1.0_powershell.exe"
call :ApplyConsoleSettings

rem Common PowerShell 7 install locations. Existing custom-version paths are
rem picked up by the discovery pass below.
set "KEY=HKCU\Console\%PCT%ProgramFiles%PCT%_PowerShell_7_pwsh.exe"
call :ApplyConsoleSettings

set "KEY=HKCU\Console\%PCT%ProgramFiles(x86)%PCT%_PowerShell_7_pwsh.exe"
call :ApplyConsoleSettings

rem ---------------------------------------------------------------------------
rem 3. Discover existing per-application and console-title keys.
rem    This also covers custom PowerShell 7 locations and versioned installs.
rem ---------------------------------------------------------------------------
for /f "delims=" %%K in ('reg query "HKCU\Console" 2^>nul ^| findstr /i /b /c:"HKEY_CURRENT_USER\Console" ^| findstr /i /c:"cmd.exe" /c:"powershell.exe" /c:"pwsh.exe" /c:"Command Prompt" /c:"Windows PowerShell" /c:"PowerShell"') do (
    set "KEY=%%K"
    call :ApplyConsoleSettings
)

echo.
echo ================================================================
if "%FAILED%"=="0" (
    echo [SUCCESS] Registry appearance settings were written.
) else (
    echo [WARNING] At least one registry write failed. Check permissions
    echo           and the console registry keys, then run this BAT again.
)
echo Configured registry keys: %KEYCOUNT%
echo Color: 1F - bright white foreground / dark blue background.
echo Font : Segoe UI - 16 px / 300 weight (Light / BSOD-style).
echo ================================================================
echo.
echo Close and reopen CMD and PowerShell windows to see the defaults.
echo.
echo NOTE: Classic Console Host may reject Segoe UI because it is a
echo       proportional font; Windows may substitute a fixed-width font.
echo       Windows Terminal uses settings.json rather than HKCU\Console.
echo.
pause
endlocal
exit /b

:ApplyConsoleSettings
set /a KEYCOUNT+=1 >nul
echo [CONFIG] %KEY%

rem Foreground/background attributes and font-related DWORD values.
for %%V in (
    ScreenColors=0000001F
    PopupColors=0000001F
    FontFamily=00000026
    FontSize=00100000
    FontWeight=0000012C
) do (
    for /f "tokens=1,2 delims==" %%A in ("%%V") do (
        reg add "%KEY%" /v "%%A" /t REG_DWORD /d "0x%%B" /f >nul 2>&1
        if errorlevel 1 set "FAILED=1"
    )
)

rem Complete standard 16-color Windows console palette. Registry COLORREF
rem values are stored in the Windows BGR DWORD representation.
for %%V in (
    00=00000000
    01=00800000
    02=00008000
    03=00808000
    04=00000080
    05=00800080
    06=00008080
    07=00C0C0C0
    08=00808080
    09=00FF0000
    10=0000FF00
    11=00FFFF00
    12=000000FF
    13=00FF00FF
    14=0000FFFF
    15=00FFFFFF
) do (
    for /f "tokens=1,2 delims==" %%A in ("%%V") do (
        reg add "%KEY%" /v "ColorTable%%A" /t REG_DWORD /d "0x%%B" /f >nul 2>&1
        if errorlevel 1 set "FAILED=1"
    )
)

rem Segoe UI is stored as a string value, not a DWORD.
reg add "%KEY%" /v "FaceName" /t REG_SZ /d "Segoe UI" /f >nul 2>&1
if errorlevel 1 set "FAILED=1"

exit /b