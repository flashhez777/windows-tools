#requires -version 5.1
#requires -RunAsAdministrator
[CmdletBinding()]
param()

$ErrorActionPreference = 'Continue'
$rootPath = 'SYSTEM\CurrentControlSet\Control\Power\PowerSettings'
$registryRoot = 'HKLM:\SYSTEM\CurrentControlSet\Control\Power\PowerSettings'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$documents = [Environment]::GetFolderPath('MyDocuments')
if ([string]::IsNullOrWhiteSpace($documents) -or -not (Test-Path -LiteralPath $documents)) {
    $documents = $env:TEMP
}
$backupPath = Join-Path $documents "PowerSettings-Backup-$stamp.reg"
$logPath = Join-Path $documents "PowerSettings-Unhide-$stamp.log"

function Write-Log {
    param([string]$Message)
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
    Write-Host $Message
}

function Test-AttributesTwo {
    param([string]$SubKeyPath)
    $key = $null
    try {
        $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($SubKeyPath, $false)
        if ($null -eq $key) { return $false }
        if ($key.GetValueKind('Attributes') -ne [Microsoft.Win32.RegistryValueKind]::DWord) { return $false }
        return ([int]$key.GetValue('Attributes', -1) -eq 2)
    }
    catch { return $false }
    finally { if ($null -ne $key) { $key.Dispose() } }
}

function Set-AttributesTwo {
    param([string]$SubKeyPath)
    $fullKey = "HKLM\$SubKeyPath"
    $lastError = ''
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $nativeOutput = @(& "$env:SystemRoot\System32\reg.exe" add $fullKey /v Attributes /t REG_DWORD /d 2 /f 2>&1)
        $nativeExit = $LASTEXITCODE
        if (Test-AttributesTwo -SubKeyPath $SubKeyPath) {
            return $true
        }
        $lastError = (($nativeOutput | ForEach-Object { "$_" }) -join ' ').Trim()
        if ([string]::IsNullOrWhiteSpace($lastError)) {
            $lastError = "reg.exe exit code $nativeExit; read-back did not equal REG_DWORD 2"
        }
        Start-Sleep -Milliseconds 250
    }
    Write-Log "FAILED: $fullKey :: $lastError"
    return $false
}

New-Item -ItemType File -Path $logPath -Force | Out-Null
Write-Log 'FLASH POWER SETTINGS VISIBILITY ENFORCER v5.0'
Write-Log 'Target: explicit REG_DWORD Attributes = 2 on every GUID subgroup and direct GUID setting key.'
Write-Log "Backup destination: $backupPath"

$regExe = Join-Path $env:SystemRoot 'System32\reg.exe'
$backupOutput = @(& $regExe export "HKLM\$rootPath" $backupPath /y 2>&1)
$backupExit = $LASTEXITCODE
if ($backupExit -ne 0 -or -not (Test-Path -LiteralPath $backupPath)) {
    Write-Log "FATAL: registry backup failed (exit $backupExit). No registry values were changed."
    $backupOutput | ForEach-Object { Write-Log "$_" }
    Write-Log "Log: $logPath"
    exit 2
}
Write-Log "Backup created: $backupPath"

$root = $null
$targets = New-Object 'System.Collections.Generic.List[string]'
try {
    $root = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($rootPath, $false)
    if ($null -eq $root) { throw "Cannot enumerate HKLM\$rootPath." }

    $enumerationFailures = New-Object 'System.Collections.Generic.List[string]'
    foreach ($groupName in $root.GetSubKeyNames()) {
        $groupGuid = [guid]::Empty
        if (-not [guid]::TryParse($groupName, [ref]$groupGuid)) { continue }

        $groupPath = "$rootPath\$groupName"
        [void]$targets.Add($groupPath)

        $groupKey = $null
        try {
            $groupKey = $root.OpenSubKey($groupName, $false)
            if ($null -eq $groupKey) {
                [void]$enumerationFailures.Add("HKLM\$groupPath")
                continue
            }
            foreach ($settingName in $groupKey.GetSubKeyNames()) {
                $settingGuid = [guid]::Empty
                if (-not [guid]::TryParse($settingName, [ref]$settingGuid)) { continue }
                [void]$targets.Add("$groupPath\$settingName")
            }
        }
        catch {
            [void]$enumerationFailures.Add("HKLM\$groupPath :: $($_.Exception.Message)")
        }
        finally {
            if ($null -ne $groupKey) { $groupKey.Dispose() }
        }
    }
}
catch {
    Write-Log "FATAL: enumeration failed: $($_.Exception.Message)"
    if ($null -ne $root) { $root.Dispose() }
    Write-Log "Backup retained: $backupPath"
    Write-Log "Log: $logPath"
    exit 3
}
finally {
    if ($null -ne $root) { $root.Dispose() }
}

if ($enumerationFailures.Count -gt 0) {
    Write-Log 'FATAL: enumeration was incomplete; refusing to claim full coverage or modify a partial set.'
    foreach ($item in $enumerationFailures) { Write-Log "ENUMERATION FAILURE: $item" }
    Write-Log "Backup retained: $backupPath"
    Write-Log "Log: $logPath"
    exit 3
}

$targets = @($targets | Sort-Object -Unique)
Write-Log "GUID registry keys discovered: $($targets.Count)"
if ($targets.Count -eq 0) {
    Write-Log 'FATAL: no GUID subgroup or setting keys were discovered. Nothing was changed.'
    exit 4
}

$writeFailures = 0
$alreadyCorrect = 0
$writeAttempts = 0
foreach ($target in $targets) {
    if (Test-AttributesTwo -SubKeyPath $target) {
        $alreadyCorrect++
        continue
    }
    $writeAttempts++
    if (-not (Set-AttributesTwo -SubKeyPath $target)) {
        $writeFailures++
    }
}

$verified = 0
$verificationFailures = New-Object 'System.Collections.Generic.List[string]'
foreach ($target in $targets) {
    if (Test-AttributesTwo -SubKeyPath $target) {
        $verified++
    }
    else {
        [void]$verificationFailures.Add("HKLM\$target")
    }
}

Write-Log '---------------- FINAL READ-BACK ----------------'
Write-Log "GUID keys discovered: $($targets.Count)"
Write-Log "Already correct before writes: $alreadyCorrect"
Write-Log "Keys requiring write: $writeAttempts"
Write-Log "Write failures: $writeFailures"
Write-Log "Verified REG_DWORD 2: $verified / $($targets.Count)"
Write-Log "Verification failures: $($verificationFailures.Count)"

if ($verificationFailures.Count -gt 0) {
    Write-Log 'FAILED KEYS (exact registry paths):'
    foreach ($failedPath in $verificationFailures) { Write-Log "  $failedPath" }
    Write-Log 'No registry permissions or ownership were forcibly changed.'
    Write-Log "Backup: $backupPath"
    Write-Log "Log: $logPath"
    exit 5
}

Write-Log 'SUCCESS: every discovered GUID subgroup and direct GUID setting key passed REG_DWORD Attributes=2 read-back verification.'
Write-Log 'Only visibility attributes were changed. AC/DC power-plan values and CSEnabled were not changed.'
Write-Log 'Close and reopen the Advanced Power Options dialog to refresh its displayed settings.'
Write-Log "Backup: $backupPath"
Write-Log "Log: $logPath"
exit 0
