@echo off
setlocal EnableExtensions DisableDelayedExpansion
title Configure Windows Script File Defaults

rem ---------------------------------------------------------------------------
rem Configure machine-wide associations for Windows PowerShell and CMD files.
rem Run as administrator. Does not change PowerShell execution policy.
rem ---------------------------------------------------------------------------

fltmc >nul 2>&1
if not "%errorlevel%"=="0" (
   echo [INFO] Requesting administrator privileges...
    powershell.exe -NoLogo -NoProfile -Command "Start-Process -FilePath '%~f0' -Verb RunAs"
    exit /b
)

set "BASE=%ProgramData%\ScriptFileDefaults"
set "XML=%BASE%\DefaultAssociations.xml"
set "BACKUP=%BASE%\Backup-%RANDOM%-%RANDOM%"

if not exist "%BASE%" mkdir "%BASE%" >nul 2>&1
if not exist "%BACKUP%" mkdir "%BACKUP%" >nul 2>&1
if not exist "%BASE%" (
   echo [ERROR] Could not create "%BASE%".
    pause
    exit /b 1
)

echo [1/6] Backing up current associations and registry values...
reg export "HKLM\SOFTWARE\Classes\.ps1" "%BACKUP%\class-ps1.reg" /y >nul 2>&1
reg export "HKLM\SOFTWARE\Classes\.psm1" "%BACKUP%\class-psm1.reg" /y >nul 2>&1
reg export "HKLM\SOFTWARE\Classes\.psd1" "%BACKUP%\class-psd1.reg" /y >nul 2>&1
reg export "HKLM\SOFTWARE\Classes\.ps1xml" "%BACKUP%\class-ps1xml.reg" /y >nul 2>&1
reg export "HKLM\SOFTWARE\Classes\.ps2xml" "%BACKUP%\class-ps2xml.reg" /y >nul 2>&1
reg export "HKLM\SOFTWARE\Classes\.psc1" "%BACKUP%\class-psc1.reg" /y >nul 2>&1
reg export "HKLM\SOFTWARE\Classes\.pssc" "%BACKUP%\class-pssc.reg" /y >nul 2>&1
reg export "HKLM\SOFTWARE\Classes\.cdxml" "%BACKUP%\class-cdxml.reg" /y >nul 2>&1
reg export "HKLM\SOFTWARE\Classes\.bat" "%BACKUP%\class-bat.reg" /y >nul 2>&1
reg export "HKLM\SOFTWARE\Classes\.cmd" "%BACKUP%\class-cmd.reg" /y >nul 2>&1
reg export "HKLM\SOFTWARE\Classes\Microsoft.PowerShellScript.1" "%BACKUP%\powershell-progid.reg" /y >nul 2>&1
reg export "HKLM\SOFTWARE\Classes\batfile" "%BACKUP%\batfile-progid.reg" /y >nul 2>&1
reg export "HKLM\SOFTWARE\Classes\cmdfile" "%BACKUP%\cmdfile-progid.reg" /y >nul 2>&1
reg export "HKLM\SOFTWARE\Policies\Microsoft\Windows\System" "%BACKUP%\association-policy.reg" /y >nul 2>&1
Dism.exe /Online /Export-DefaultAppAssociations:"%BACKUP%\DefaultAppAssociations-before.xml" >nul 2>&1

echo [2/6] Creating the default-associations XML...
(
    echo ^<?xml version="1.0" encoding="UTF-8"?^>
    echo ^<DefaultAssociations Version="1"^>
   echo   ^<Association Identifier=".ps1" ProgId="Microsoft.PowerShellScript.1" ApplicationName="Windows PowerShell" /^>
   echo   ^<Association Identifier=".psm1" ProgId="Microsoft.PowerShellModule.1" ApplicationName="Windows PowerShell" /^>
   echo   ^<Association Identifier=".psd1" ProgId="Microsoft.PowerShellData.1" ApplicationName="Windows PowerShell" /^>
   echo   ^<Association Identifier=".ps1xml" ProgId="Microsoft.PowerShellXMLData.1" ApplicationName="Windows PowerShell" /^>
   echo   ^<Association Identifier=".ps2xml" ProgId="Microsoft.PowerShellXMLData.1" ApplicationName="Windows PowerShell" /^>
   echo   ^<Association Identifier=".psc1" ProgId="Microsoft.PowerShellConsole.1" ApplicationName="Windows PowerShell" /^>
   echo   ^<Association Identifier=".pssc" ProgId="Microsoft.PowerShellSessionConfiguration.1" ApplicationName="Windows PowerShell" /^>
   echo   ^<Association Identifier=".cdxml" ProgId="Microsoft.PowerShellCmdletDefinitionXML.1" ApplicationName="Windows PowerShell" /^>
   echo   ^<Association Identifier=".bat" ProgId="batfile" ApplicationName="Windows Command Processor" /^>
   echo   ^<Association Identifier=".cmd" ProgId="cmdfile" ApplicationName="Windows Command Processor" /^>
    echo ^</DefaultAssociations^>
) > "%XML%"

if not exist "%XML%" (
   echo [ERROR] Failed to create the association XML.
    pause
    exit /b 1
)

echo [3/6] Registering machine-wide file extensions...
reg add "HKLM\SOFTWARE\Classes\.ps1" /ve /t REG_SZ /d "Microsoft.PowerShellScript.1" /f >nul
if errorlevel 1 goto :reg_error
reg add "HKLM\SOFTWARE\Classes\.psm1" /ve /t REG_SZ /d "Microsoft.PowerShellModule.1" /f >nul
if errorlevel 1 goto :reg_error
reg add "HKLM\SOFTWARE\Classes\.psd1" /ve /t REG_SZ /d "Microsoft.PowerShellData.1" /f >nul
if errorlevel 1 goto :reg_error
reg add "HKLM\SOFTWARE\Classes\.ps1xml" /ve /t REG_SZ /d "Microsoft.PowerShellXMLData.1" /f >nul
if errorlevel 1 goto :reg_error
reg add "HKLM\SOFTWARE\Classes\.ps2xml" /ve /t REG_SZ /d "Microsoft.PowerShellXMLData.1" /f >nul
if errorlevel 1 goto :reg_error
reg add "HKLM\SOFTWARE\Classes\.psc1" /ve /t REG_SZ /d "Microsoft.PowerShellConsole.1" /f >nul
if errorlevel 1 goto :reg_error
reg add "HKLM\SOFTWARE\Classes\.pssc" /ve /t REG_SZ /d "Microsoft.PowerShellSessionConfiguration.1" /f >nul
if errorlevel 1 goto :reg_error
reg add "HKLM\SOFTWARE\Classes\.cdxml" /ve /t REG_SZ /d "Microsoft.PowerShellCmdletDefinitionXML.1" /f >nul
if errorlevel 1 goto :reg_error
reg add "HKLM\SOFTWARE\Classes\.bat" /ve /t REG_SZ /d "batfile" /f >nul
if errorlevel 1 goto :reg_error
reg add "HKLM\SOFTWARE\Classes\.cmd" /ve /t REG_SZ /d "cmdfile" /f >nul
if errorlevel 1 goto :reg_error

echo [4/6] Setting the PowerShell and Command Prompt open commands...
rem %%1 and %%* are intentionally doubled so the registry receives literal %1 and %*.
set "PSOPEN=\"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe\" -NoLogo -NoProfile -File \"%%1\" %%*"
set "CMDOPEN=\"%ComSpec%\" /d /s /c \"\"%%1\" %%*\""

reg add "HKLM\SOFTWARE\Classes\Microsoft.PowerShellScript.1\Shell\Open\Command" /ve /t REG_SZ /d "%PSOPEN%" /f >nul
if errorlevel 1 goto :reg_error
reg add "HKLM\SOFTWARE\Classes\Microsoft.PowerShellConsole.1\Shell\Open\Command" /ve /t REG_SZ /d "\"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe\" -NoLogo -NoProfile -PSConsoleFile \"%%1\"" /f >nul
if errorlevel 1 goto :reg_error
reg add "HKLM\SOFTWARE\Classes\batfile\Shell\Open\Command" /ve /t REG_SZ /d "%CMDOPEN%" /f >nul
if errorlevel 1 goto :reg_error
reg add "HKLM\SOFTWARE\Classes\cmdfile\Shell\Open\Command" /ve /t REG_SZ /d "%CMDOPEN%" /f >nul
if errorlevel 1 goto :reg_error

echo [5/6] Configuring default associations for Windows sign-in...
reg add "HKLM\SOFTWARE\Policies\Microsoft\Windows\System" /v "DefaultAssociationsConfiguration" /t REG_SZ /d "%XML%" /f >nul
if errorlevel 1 goto :reg_error

echo [6/6] Importing and verifying the default associations...
Dism.exe /Online /Import-DefaultAppAssociations:"%XML%"
if errorlevel 1 (
   echo [WARNING] DISM import reported an error. The registry registrations were still written.
) else (
   echo [OK] DISM imported the default association XML.
)
Dism.exe /Online /Get-DefaultAppAssociations > "%BACKUP%\DefaultAppAssociations-after.txt" 2>&1

gpupdate.exe /target:computer /force >nul 2>&1
ie4uinit.exe -show >nul 2>&1

echo.
echo ============================================================
echo  COMPLETED
echo ============================================================
echo PowerShell: .ps1 .psm1 .psd1 .ps1xml .ps2xml .psc1 .pssc .cdxml
echo CMD:        .bat .cmd
echo.
echo Policy XML: %XML%
echo Backup:     %BACKUP%
echo.
echo IMPORTANT:
echo - Sign out and sign back in (or restart) for the sign-in
echo   default-association policy to be processed.
echo - Existing per-user UserChoice selections can take precedence
echo   until Windows applies the policy at sign-in. Windows does not
echo   support forcing those selections by simply editing Classes keys.
echo - PowerShell execution policy was not changed. A .ps1 file may
echo   still be blocked by your current execution-policy settings.
echo - .psm1, .psd1, .ps1xml, .pssc and .cdxml are native PowerShell
echo   module, data or configuration formats, not standalone .ps1 scripts.
echo ============================================================
pause
exit /b 0

:reg_error
echo.
echo [ERROR] A registry operation failed. Check administrator rights.
echo A backup of the previous values is stored at:
echo %BACKUP%
pause
exit /b 1
