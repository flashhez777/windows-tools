#requires -version 5.1
#requires -RunAsAdministrator
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$rootPath = 'SYSTEM\CurrentControlSet\Control\Power\PowerSettings'
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$documents = [Environment]::GetFolderPath('MyDocuments')
if ([string]::IsNullOrWhiteSpace($documents) -or -not (Test-Path -LiteralPath $documents)) {
    $documents = $env:TEMP
}
$backupPath = Join-Path $documents "PowerSettings-Backup-$stamp.reg"
$logPath = Join-Path $documents "PowerSettings-Unhide-$stamp.log"
$beforeAudit = Join-Path $documents "PowerSettings-Before-$stamp.txt"
$afterAudit = Join-Path $documents "PowerSettings-After-$stamp.txt"
$hideFlag = [uint32]1

function Write-Log {
    param([string]$Message)
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
    Write-Host $Message
}

function Format-NativeError {
    param([uint32]$Code)
    try {
        $message = (New-Object System.ComponentModel.Win32Exception([int]$Code)).Message
    }
    catch {
        $message = 'No system message available.'
    }
    return ('Win32 error {0} (0x{0:X8}): {1}' -f $Code, $message)
}

function Get-ApiAttributes {
    param([guid]$SubGroupGuid, [Nullable[guid]]$SettingGuid)
    if ($null -eq $SettingGuid) {
        return [FlashPowerNative]::PowerReadSettingAttributes([ref]$SubGroupGuid, [IntPtr]::Zero)
    }
    $setting = [guid]$SettingGuid
    return [FlashPowerNative]::PowerReadSettingAttributes([IntPtr]::Zero, [ref]$setting)
}

function Set-ApiAttributesVisible {
    param(
        [guid]$SubGroupGuid,
        [Nullable[guid]]$SettingGuid,
        [string]$RegistryPath
    )

    [uint32]$current = Get-ApiAttributes -SubGroupGuid $SubGroupGuid -SettingGuid $SettingGuid
    [uint32]$desired = $current -band 0xFFFFFFFE

    if (($current -band $hideFlag) -eq 0) {
        return [pscustomobject]@{ Success = $true; Changed = $false; Error = '' }
    }

    if ($null -eq $SettingGuid) {
        [uint32]$result = [FlashPowerNative]::PowerWriteSettingAttributes([ref]$SubGroupGuid, [IntPtr]::Zero, $desired)
    }
    else {
        $setting = [guid]$SettingGuid
        [uint32]$result = [FlashPowerNative]::PowerWriteSettingAttributes([ref]$SubGroupGuid, [ref]$setting, $desired)
    }

    if ($result -ne 0) {
        return [pscustomobject]@{ Success = $false; Changed = $false; Error = (Format-NativeError $result) }
    }

    Start-Sleep -Milliseconds 30
    [uint32]$after = Get-ApiAttributes -SubGroupGuid $SubGroupGuid -SettingGuid $SettingGuid
    if (($after -band $hideFlag) -ne 0) {
        return [pscustomobject]@{
            Success = $false
            Changed = $true
            Error = "PowerWriteSettingAttributes returned ERROR_SUCCESS, but PowerReadSettingAttributes still reports HIDE (attributes=$after)."
        }
    }

    return [pscustomobject]@{ Success = $true; Changed = $true; Error = '' }
}

New-Item -ItemType File -Path $logPath -Force | Out-Null
Write-Log 'FLASH POWER SETTINGS VISIBILITY ENFORCER v6.0 - POWRPROF WIN32 API'
Write-Log 'Visibility rule: clear POWER_ATTRIBUTE_HIDE (0x00000001); preserve all other attribute bits.'
Write-Log 'No registry Attributes=2 assumption is used. The documented Win32 API uses POWER_ATTRIBUTE_HIDE=1.'

$regExe = Join-Path $env:SystemRoot 'System32\reg.exe'
$backupOutput = @(& $regExe export "HKLM\$rootPath" $backupPath /y 2>&1)
$backupExit = $LASTEXITCODE
if ($backupExit -ne 0 -or -not (Test-Path -LiteralPath $backupPath)) {
    Write-Log "FATAL: registry backup failed (exit $backupExit). No power attributes were changed."
    foreach ($line in $backupOutput) { Write-Log "$line" }
    Write-Log "Log: $logPath"
    exit 2
}
Write-Log "Registry backup created: $backupPath"

$powercfg = Join-Path $env:SystemRoot 'System32\powercfg.exe'
try {
    $before = @(& $powercfg /qh 2>&1)
    $beforeExit = $LASTEXITCODE
    $before | Set-Content -LiteralPath $beforeAudit -Encoding UTF8
    Write-Log "Before audit: $beforeAudit (powercfg /qh exit: $beforeExit)"
}
catch {
    Write-Log "WARNING: pre-change powercfg audit failed: $($_.Exception.Message)"
}

$source = @'
using System;
using System.Runtime.InteropServices;

public static class FlashPowerNative
{
    [DllImport("powrprof.dll", EntryPoint = "PowerWriteSettingAttributes", ExactSpelling = true)]
    public static extern UInt32 PowerWriteSettingAttributes(ref Guid SubGroupGuid, IntPtr PowerSettingGuid, UInt32 Attributes);

    [DllImport("powrprof.dll", EntryPoint = "PowerWriteSettingAttributes", ExactSpelling = true)]
    public static extern UInt32 PowerWriteSettingAttributes(ref Guid SubGroupGuid, ref Guid PowerSettingGuid, UInt32 Attributes);

    [DllImport("powrprof.dll", EntryPoint = "PowerReadSettingAttributes", ExactSpelling = true)]
    public static extern UInt32 PowerReadSettingAttributes(ref Guid SubGroupGuid, IntPtr PowerSettingGuid);

    [DllImport("powrprof.dll", EntryPoint = "PowerReadSettingAttributes", ExactSpelling = true)]
    public static extern UInt32 PowerReadSettingAttributes(IntPtr SubGroupGuid, ref Guid PowerSettingGuid);
}
'@

try {
    Add-Type -TypeDefinition $source -Language CSharp -ErrorAction Stop
}
catch {
    Write-Log "FATAL: could not bind powrprof.dll Win32 APIs: $($_.Exception.Message)"
    Write-Log "Backup retained: $backupPath"
    Write-Log "Log: $logPath"
    exit 3
}

$targets = New-Object 'System.Collections.Generic.List[object]'
$enumerationFailures = New-Object 'System.Collections.Generic.List[string]'
$root = $null
try {
    $root = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($rootPath, $false)
    if ($null -eq $root) { throw "Cannot open HKLM\$rootPath for enumeration." }

    foreach ($groupName in $root.GetSubKeyNames()) {
        $groupGuid = [guid]::Empty
        if (-not [guid]::TryParse($groupName, [ref]$groupGuid)) { continue }

        $groupPath = "$rootPath\$groupName"
        $groupKey = $null
        try {
            $groupKey = $root.OpenSubKey($groupName, $false)
            if ($null -eq $groupKey) {
                [void]$enumerationFailures.Add("HKLM\$groupPath")
                continue
            }

            $settingGuids = New-Object 'System.Collections.Generic.List[guid]'
            foreach ($settingName in $groupKey.GetSubKeyNames()) {
                $settingGuid = [guid]::Empty
                if ([guid]::TryParse($settingName, [ref]$settingGuid)) {
                    [void]$settingGuids.Add($settingGuid)
                }
            }

            [void]$targets.Add([pscustomobject]@{
                Kind = 'Subgroup'
                SubGroupGuid = $groupGuid
                SettingGuid = $null
                Path = "HKLM\$groupPath"
            })

            foreach ($settingGuid in $settingGuids) {
                [void]$targets.Add([pscustomobject]@{
                    Kind = 'Setting'
                    SubGroupGuid = $groupGuid
                    SettingGuid = $settingGuid
                    Path = "HKLM\$groupPath\$($settingGuid.ToString())"
                })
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
    exit 4
}
finally {
    if ($null -ne $root) { $root.Dispose() }
}

if ($enumerationFailures.Count -gt 0) {
    Write-Log 'FATAL: enumeration was incomplete; no power attributes were changed.'
    foreach ($failure in $enumerationFailures) { Write-Log "ENUMERATION FAILURE: $failure" }
    Write-Log "Backup retained: $backupPath"
    Write-Log "Log: $logPath"
    exit 4
}

$subgroups = @($targets | Where-Object { $_.Kind -eq 'Subgroup' })
$settings = @($targets | Where-Object { $_.Kind -eq 'Setting' })
Write-Log "GUID subgroups scanned: $($subgroups.Count)"
Write-Log "GUID settings scanned: $($settings.Count)"
if ($targets.Count -eq 0) {
    Write-Log 'FATAL: no GUID power-setting keys were discovered.'
    exit 5
}

$changedSubgroups = 0
$changedSettings = 0
$alreadyVisibleSubgroups = 0
$alreadyVisibleSettings = 0
$failures = New-Object 'System.Collections.Generic.List[string]'

foreach ($target in $targets) {
    try {
        $result = Set-ApiAttributesVisible -SubGroupGuid $target.SubGroupGuid -SettingGuid $target.SettingGuid -RegistryPath $target.Path
        if (-not $result.Success) {
            [void]$failures.Add("$($target.Path) :: $($result.Error)")
            continue
        }

        if ($target.Kind -eq 'Subgroup') {
            if ($result.Changed) { $changedSubgroups++ } else { $alreadyVisibleSubgroups++ }
        }
        else {
            if ($result.Changed) { $changedSettings++ } else { $alreadyVisibleSettings++ }
        }
    }
    catch {
        [void]$failures.Add("$($target.Path) :: $($_.Exception.Message)")
    }
}

$verifySubgroups = 0
$verifySettings = 0
$verifyFailures = New-Object 'System.Collections.Generic.List[string]'
foreach ($target in $targets) {
    try {
        [uint32]$attributes = Get-ApiAttributes -SubGroupGuid $target.SubGroupGuid -SettingGuid $target.SettingGuid
        if (($attributes -band $hideFlag) -eq 0) {
            if ($target.Kind -eq 'Subgroup') { $verifySubgroups++ } else { $verifySettings++ }
        }
        else {
            [void]$verifyFailures.Add("$($target.Path) :: POWER_ATTRIBUTE_HIDE remains set (attributes=$attributes)")
        }
    }
    catch {
        [void]$verifyFailures.Add("$($target.Path) :: read-back exception: $($_.Exception.Message)")
    }
}

Write-Log '---------------- WIN32 API VERIFICATION ----------------'
Write-Log "Subgroup attributes changed: $changedSubgroups"
Write-Log "Setting attributes changed: $changedSettings"
Write-Log "Subgroups already visible: $alreadyVisibleSubgroups"
Write-Log "Settings already visible: $alreadyVisibleSettings"
Write-Log "Subgroups verified visible: $verifySubgroups / $($subgroups.Count)"
Write-Log "Settings verified visible: $verifySettings / $($settings.Count)"
Write-Log "Write/API failures: $($failures.Count)"
Write-Log "Verification failures: $($verifyFailures.Count)"

if ($failures.Count -gt 0) {
    Write-Log 'WIN32 API FAILURES:'
    foreach ($failure in $failures) { Write-Log "  $failure" }
}
if ($verifyFailures.Count -gt 0) {
    Write-Log 'WIN32 API VERIFICATION FAILURES:'
    foreach ($failure in $verifyFailures) { Write-Log "  $failure" }
}

try {
    $after = @(& $powercfg /qh 2>&1)
    $afterExit = $LASTEXITCODE
    $after | Set-Content -LiteralPath $afterAudit -Encoding UTF8
    Write-Log "After audit: $afterAudit (powercfg /qh exit: $afterExit)"
}
catch {
    Write-Log "WARNING: post-change powercfg audit failed: $($_.Exception.Message)"
}

if ($failures.Count -gt 0 -or $verifyFailures.Count -gt 0) {
    Write-Log 'FAILED: one or more attributes could not be made visibly unhidden through powrprof.dll.'
    Write-Log "Backup: $backupPath"
    Write-Log "Log: $logPath"
    exit 6
}

Write-Log 'SUCCESS: every discovered subgroup and setting has POWER_ATTRIBUTE_HIDE cleared according to PowerReadSettingAttributes.'
Write-Log 'The API verification checks the documented visibility flag, not an undocumented requirement that Attributes equal 2.'
Write-Log 'Only power-setting visibility attributes were changed; AC/DC plan values and CSEnabled were not changed.'
Write-Log 'Close and reopen Advanced Power Options to refresh the UI. A reboot is not normally required.'
Write-Log "Backup: $backupPath"
Write-Log "Log: $logPath"
exit 0
