[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$BalancedGuid = '381b4222-f694-41f0-9685-ff5bb260df2e'

function Write-Status {
    param([string]$Message, [ConsoleColor]$Color = [ConsoleColor]::Gray)
    Write-Host $Message -ForegroundColor $Color
}

try {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    if ([int]$os.BuildNumber -lt 10240) {
        throw 'This script supports Windows 10 and Windows 11 only.'
    }

    $powercfg = Join-Path $env:SystemRoot 'System32\powercfg.exe'
    if (-not (Test-Path -LiteralPath $powercfg -PathType Leaf)) {
        throw "powercfg.exe was not found at: $powercfg"
    }

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        Write-Status 'Requesting administrator permission...' Cyan
        $arguments = '-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f $PSCommandPath
        Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList $arguments -Verb RunAs
        exit 0
    }

    Write-Host ''
    Write-Status 'Windows Default Power Scheme Restore' Cyan
    Write-Status ('Detected OS: {0} (build {1})' -f $os.Caption, $os.BuildNumber)
    Write-Host ''
    Write-Status 'IMPORTANT: -restoredefaultschemes resets built-in power schemes and removes custom power schemes.' Yellow
    Write-Status 'The script will export every currently listed scheme before making changes.' Yellow
    Write-Host ''

    $listOutput = & $powercfg /list 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to enumerate power schemes. powercfg exit code: $LASTEXITCODE. $($listOutput -join ' ')"
    }

    $schemeGuids = @(
        foreach ($line in $listOutput) {
            if ("$line" -match '(?i)\b[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}\b') {
                $Matches[0].ToLowerInvariant()
            }
        }
    ) | Sort-Object -Unique

    if ($schemeGuids.Count -eq 0) {
        throw 'No power schemes were found. Nothing was changed.'
    }

    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backupRoot = Join-Path ([Environment]::GetFolderPath('MyDocuments')) "PowerScheme-Backup-$timestamp"
    New-Item -ItemType Directory -Path $backupRoot -Force | Out-Null

    Write-Status "Backing up $($schemeGuids.Count) power scheme(s) to:" Green
    Write-Host "  $backupRoot"

    foreach ($guid in $schemeGuids) {
        $backupFile = Join-Path $backupRoot "$guid.pow"
        $exportOutput = & $powercfg /export $backupFile $guid 2>&1
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $backupFile -PathType Leaf)) {
            throw "Backup failed for scheme $guid. No reset was performed. Output: $($exportOutput -join ' ')"
        }
    }

    $manifest = Join-Path $backupRoot 'backup-manifest.txt'
    @(
        "Created: $(Get-Date -Format o)"
        "Operating system: $($os.Caption)"
        "Build: $($os.BuildNumber)"
        'Exported power scheme GUIDs:'
        $schemeGuids
    ) | Set-Content -LiteralPath $manifest -Encoding UTF8

    Write-Host ''
    Write-Status 'Backup completed. Custom schemes can be imported later with:' Green
    Write-Host '  powercfg /import "FULL_PATH_TO_BACKUP.pow"'
    Write-Host ''
    Write-Status 'This operation cannot be automatically undone. To continue, type RESTORE exactly.' Yellow
    $confirmation = Read-Host 'Confirmation'
    if ($confirmation -cne 'RESTORE') {
        Write-Status 'Cancelled. No power schemes were reset.' Yellow
        exit 0
    }

    Write-Host ''
    Write-Status 'Restoring Windows default power schemes...' Cyan
    $restoreOutput = & $powercfg -restoredefaultschemes 2>&1
    $restoreExitCode = $LASTEXITCODE
    if ($restoreOutput) {
        $restoreOutput | ForEach-Object { Write-Host $_ }
    }
    if ($restoreExitCode -ne 0) {
        throw "powercfg -restoredefaultschemes failed with exit code $restoreExitCode. Your exports remain in: $backupRoot"
    }

    $verifyOutput = & $powercfg /list 2>&1
    if ($LASTEXITCODE -ne 0) {
        throw "The reset command completed, but powercfg /list verification failed. Backup: $backupRoot"
    }
    $verified = $false
    foreach ($line in $verifyOutput) {
        if ("$line" -match "(?i)\b$([regex]::Escape($BalancedGuid))\b") {
            $verified = $true
            break
        }
    }
    if (-not $verified) {
        throw "The reset command returned success, but the default Balanced scheme was not found. Backup: $backupRoot"
    }

    $activeOutput = & $powercfg /getactivescheme 2>&1
    Write-Host ''
    Write-Status 'Default power schemes restored and Balanced scheme verified.' Green
    Write-Host ($activeOutput -join [Environment]::NewLine)
    Write-Status "Power scheme backups: $backupRoot" Green
    Write-Status 'A restart is recommended if Windows or an OEM power-management utility still displays stale power settings.' Gray
    exit 0
}
catch {
    Write-Host ''
    Write-Status ("ERROR: {0}" -f $_.Exception.Message) Red
    Write-Status 'No further changes were attempted.' Yellow
    exit 1
}
