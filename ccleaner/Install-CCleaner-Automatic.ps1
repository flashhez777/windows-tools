[CmdletBinding()]
param(
    [ValidatePattern('^(?:[01]\d|2[0-3]):[0-5]\d$')]
    [string]$Time = '03:00',
    [string]$Locale = '',
    [switch]$KeepInstaller,
    [switch]$NoDesktopShortcut
)
$ErrorActionPreference = 'Stop'
$installerScript = Join-Path $PSScriptRoot 'Install-CCleaner.ps1'
$automationScript = Join-Path $PSScriptRoot 'Enable-CCleanerAutomation.ps1'
if (-not (Test-Path -LiteralPath $installerScript -PathType Leaf)) { throw "Missing installer script: $installerScript" }
if (-not (Test-Path -LiteralPath $automationScript -PathType Leaf)) { throw "Missing automation script: $automationScript" }
$argumentLine = '-NoLogo -NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $installerScript
if ($Locale) { $argumentLine += ' -Locale {0}' -f $Locale }
if ($KeepInstaller) { $argumentLine += ' -KeepInstaller' }
if ($NoDesktopShortcut) { $argumentLine += ' -NoDesktopShortcut' }
Write-Host '=== Phase 1/2: download, verify, and silently install CCleaner ==='
$process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -ArgumentList $argumentLine -Wait -PassThru
if ($process.ExitCode -ne 0) { throw "CCleaner installation failed with exit code $($process.ExitCode). See %TEMP%\Flash-CCleaner-Installer.log." }
Write-Host ''
Write-Host '=== Phase 2/2: configure daily automatic cleaning ==='
Write-Host 'CCleaner requires Custom Clean selections to be saved in the application.'
Write-Host 'The setup opens CCleaner for that one-time review, then asks for ENABLE before scheduling.'
& $automationScript -Time $Time
Write-Host ''
Write-Host 'Installation and automation setup workflow finished.'
Write-Host 'Check Task Scheduler and the cleaning log to verify activation.'
