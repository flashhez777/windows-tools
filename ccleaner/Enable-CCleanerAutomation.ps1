[CmdletBinding()]
param(
 [ValidatePattern('^(?:[01]\d|2[0-3]):[0-5]\d$')][string]$Time='03:00',
 [switch]$Disable
)
$ErrorActionPreference='Stop'
$taskName='Flash-CCleaner-Daily-Clean'
$automationDirectory=Join-Path $env:LOCALAPPDATA 'Flash\CCleanerAutomation'
$runnerSource=Join-Path $PSScriptRoot 'Invoke-CCleanerAutoClean.ps1'
$runnerDestination=Join-Path $automationDirectory 'Invoke-CCleanerAutoClean.ps1'
if ($Disable) {
 $existing=Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
 if ($existing) { Unregister-ScheduledTask -TaskName $taskName -Confirm:$false; Write-Host "Removed scheduled task: $taskName" }
 else { Write-Host 'No CCleaner automation task was registered.' }
 exit 0
}
function Find-CCleaner {
 $pf86=[Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
 $candidates=@((Join-Path $env:ProgramFiles 'CCleaner\CCleaner.exe'),(Join-Path $pf86 'CCleaner\CCleaner.exe'),(Join-Path $env:LOCALAPPDATA 'Programs\CCleaner\CCleaner.exe')) | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) }
 if ($candidates) { return $candidates[0] }
 $roots=@('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*','HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*')
 foreach ($root in $roots) {
  $entry=Get-ItemProperty -Path $root -ErrorAction SilentlyContinue | Where-Object { $_.DisplayName -match '^CCleaner' -and $_.InstallLocation } | Select-Object -First 1
  if ($entry) { $candidate=Join-Path $entry.InstallLocation 'CCleaner.exe'; if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate } }
 }
 return $null
}
$ccleaner=Find-CCleaner
if (-not $ccleaner) { throw 'CCleaner.exe was not found. Install CCleaner first.' }
if (-not (Test-Path -LiteralPath $runnerSource -PathType Leaf)) { throw "Required runner script is missing: $runnerSource" }
Write-Host ''
Write-Host 'CCleaner daily automation setup'
Write-Host "Executable: $ccleaner"
Write-Host "Schedule: Daily at $Time (local Windows time)"
Write-Host ''
Write-Host 'CCleaner /AUTO uses the selections already saved in Custom Clean.'
Write-Host 'The vendor provides no supported CLI to set those checkboxes or every preference.'
Write-Host 'This setup will not edit undocumented registry or configuration values.'
Write-Host ''
Write-Host 'Recommended conservative Custom Clean profile:'
Write-Host ' ENABLE: Windows Temporary Files (retain default 48-hour age rule)'
Write-Host ' ENABLE: Windows thumbnail cache'
Write-Host ' OPTIONAL: browser cache only, if you accept rebuilding cached web content'
Write-Host ' DISABLE: cookies, saved passwords, autofill, browsing/download history'
Write-Host ' DISABLE: Recycle Bin, Downloads, recent documents, memory dumps, Windows logs'
Write-Host ' DISABLE: Registry Cleaner, startup tasks, and secure deletion'
Write-Host ''
Write-Host 'CCleaner will open. Save and review Custom Clean selections, then return here.'
Start-Process -FilePath $ccleaner -ArgumentList '/CLEANER'
$confirmation=Read-Host 'After saving and reviewing Custom Clean, type ENABLE to schedule daily cleaning'
if ($confirmation -cne 'ENABLE') { Write-Host 'Cancelled. No scheduled task was created.'; exit 0 }
New-Item -ItemType Directory -Path $automationDirectory -Force | Out-Null
Copy-Item -LiteralPath $runnerSource -Destination $runnerDestination -Force
$powerShell=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$actionArgs='-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "{0}" -CCleanerPath "{1}"' -f $runnerDestination,$ccleaner
$action=New-ScheduledTaskAction -Execute $powerShell -Argument $actionArgs
$trigger=New-ScheduledTaskTrigger -Daily -At ([datetime]::Today.Add([timespan]::Parse($Time)))
$principal=New-ScheduledTaskPrincipal -UserId ([System.Security.Principal.WindowsIdentity]::GetCurrent().Name) -LogonType Interactive -RunLevel Limited
$settings=New-ScheduledTaskSettingsSet -StartWhenAvailable -MultipleInstances IgnoreNew -ExecutionTimeLimit (New-TimeSpan -Minutes 30)
Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'Runs CCleaner Custom Clean daily at the configured local time, using saved selections.' -Force | Out-Null
Write-Host ''
Write-Host "Scheduled task registered: $taskName"
Write-Host "Daily run time: $Time (local Windows time)"
Write-Host 'Runs only while this Windows user is logged in; it does not wake the PC.'
Write-Host "Log: $automationDirectory\clean.log"
Write-Host 'To remove the schedule, rerun this script with -Disable.'