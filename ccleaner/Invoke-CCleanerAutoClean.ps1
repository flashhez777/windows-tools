[CmdletBinding()]
param([Parameter(Mandatory=$true)][ValidateScript({Test-Path -LiteralPath $_ -PathType Leaf})][string]$CCleanerPath)
$ErrorActionPreference='Stop'
$logDirectory=Join-Path $env:LOCALAPPDATA 'Flash\CCleanerAutomation'
$logPath=Join-Path $logDirectory 'clean.log'
New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
function Write-Log { param([string]$Message) Add-Content -LiteralPath $logPath -Value ('[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$Message) -Encoding UTF8 }
try {
 if (-not (Test-Path -LiteralPath $CCleanerPath -PathType Leaf)) { throw "CCleaner executable not found: $CCleanerPath" }
 if (Get-Process -Name 'CCleaner' -ErrorAction SilentlyContinue) { Write-Log 'Skipped: CCleaner is already running.'; exit 2 }
 Write-Log 'Starting CCleaner /AUTO with saved Custom Clean selections.'
 $process=Start-Process -FilePath $CCleanerPath -ArgumentList '/AUTO' -PassThru -Wait
 Write-Log ("CCleaner process ended. ExitCode={0}" -f $process.ExitCode)
 exit $process.ExitCode
} catch { Write-Log ("ERROR: {0}" -f $_.Exception.Message); exit 1 }