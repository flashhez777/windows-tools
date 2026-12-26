#requires -version 5.1
#requires -RunAsAdministrator
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scriptVersion = '7.0'
$rootPath = 'SYSTEM\CurrentControlSet\Control\Power\PowerSettings'
$desiredAttributes = [uint32]2
$hideFlag = [uint32]1
$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$documents = [Environment]::GetFolderPath('MyDocuments')
if ([string]::IsNullOrWhiteSpace($documents) -or -not (Test-Path -LiteralPath $documents)) {
    $documents = $env:TEMP
}
if ([string]::IsNullOrWhiteSpace($documents) -or -not (Test-Path -LiteralPath $documents)) {
    throw 'Neither Documents nor TEMP is available for the required backup and log.'
}

$backupPath = Join-Path $documents "PowerSettings-Backup-$stamp.reg"
$logPath = Join-Path $documents "PowerSettings-Unhide-$stamp.log"
$beforeAudit = Join-Path $documents "PowerSettings-Before-$stamp.txt"
$afterAudit = Join-Path $documents "PowerSettings-After-$stamp.txt"

function Write-Log {
    param([Parameter(Mandatory=$true)][string]$Message)
    $line = '{0}  {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss.fff'), $Message
    Add-Content -LiteralPath $logPath -Value $line -Encoding UTF8
    Write-Host $Message
}

function Format-Win32Error {
    param([uint32]$Code)
    try {
        $message = ([System.ComponentModel.Win32Exception]::new([int]$Code)).Message
    }
    catch {
        $message = 'Windows did not provide a message for this error code.'
    }
    return ('Win32 error {0} (0x{0:X8}): {1}' -f $Code, $message)
}

function Get-RegistryAttributeState {
    param([Parameter(Mandatory=$true)][string]$SubKeyPath)

    $key = $null
    try {
        $key = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($SubKeyPath, $false)
        if ($null -eq $key) {
            return [pscustomobject]@{ Exists=$false; Kind='MissingKey'; Value=$null; Error='Registry key could not be opened.' }
        }

        $valueNames = @($key.GetValueNames())
        if ($valueNames -notcontains 'Attributes') {
            return [pscustomobject]@{ Exists=$true; Kind='MissingValue'; Value=$null; Error='' }
        }

        $kind = $key.GetValueKind('Attributes').ToString()
        $value = $key.GetValue('Attributes', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        return [pscustomobject]@{ Exists=$true; Kind=$kind; Value=$value; Error='' }
    }
    catch {
        return [pscustomobject]@{ Exists=$false; Kind='ReadError'; Value=$null; Error=$_.Exception.Message }
    }
    finally {
        if ($null -ne $key) { $key.Dispose() }
    }
}

function Test-ExactVisibleState {
    param(
        [Parameter(Mandatory=$true)][string]$Path,
        [Parameter(Mandatory=$true)][uint32]$ApiAttributes
    )

    $registry = Get-RegistryAttributeState -SubKeyPath $Path
    $apiExact = ($ApiAttributes -eq $desiredAttributes)
    $apiVisible = (($ApiAttributes -band $hideFlag) -eq 0)
    $registryExact = ($registry.Exists -and $registry.Kind -eq 'DWord' -and $null -ne $registry.Value -and [uint32]$registry.Value -eq $desiredAttributes)

    return [pscustomobject]@{
        Success = ($apiExact -and $apiVisible -and $registryExact)
        ApiAttributes = $ApiAttributes
        ApiExact = $apiExact
        ApiVisible = $apiVisible
        Registry = $registry
        RegistryExact = $registryExact
    }
}

New-Item -ItemType File -Path $logPath -Force | Out-Null
Write-Log "FLASH POWER SETTINGS VISIBILITY ENFORCER v$scriptVersion - POWRPROF WIN32 API"
Write-Log 'Target: exact Attributes REG_DWORD=2 on every discovered subgroup and setting.'
Write-Log 'Visibility invariant: POWER_ATTRIBUTE_HIDE (0x1) must be clear.'
Write-Log 'All writes are performed through PowerWriteSettingAttributes; registry is read-only for independent verification.'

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

$nativeSource = @'
using System;
using System.Runtime.InteropServices;

public static class FlashPowerNative
{
    [DllImport("powrprof.dll", EntryPoint="PowerWriteSettingAttributes", ExactSpelling=true)]
    private static extern UInt32 NativeWriteSubgroup(ref Guid subgroup, IntPtr setting, UInt32 attributes);

    [DllImport("powrprof.dll", EntryPoint="PowerWriteSettingAttributes", ExactSpelling=true)]
    private static extern UInt32 NativeWriteSetting(ref Guid subgroup, ref Guid setting, UInt32 attributes);

    [DllImport("powrprof.dll", EntryPoint="PowerReadSettingAttributes", ExactSpelling=true)]
    private static extern UInt32 NativeReadSubgroup(ref Guid subgroup, IntPtr setting);

    [DllImport("powrprof.dll", EntryPoint="PowerReadSettingAttributes", ExactSpelling=true)]
    private static extern UInt32 NativeReadSetting(IntPtr subgroup, ref Guid setting);

    [DllImport("powrprof.dll", EntryPoint="PowerReadSettingAttributes", ExactSpelling=true)]
    private static extern UInt32 NativeReadEffective(ref Guid subgroup, ref Guid setting);

    public static UInt32 SetSubgroup(Guid subgroup, UInt32 attributes)
    {
        return NativeWriteSubgroup(ref subgroup, IntPtr.Zero, attributes);
    }

    public static UInt32 SetSetting(Guid subgroup, Guid setting, UInt32 attributes)
    {
        return NativeWriteSetting(ref subgroup, ref setting, attributes);
    }

    public static UInt32 ReadSubgroup(Guid subgroup)
    {
        return NativeReadSubgroup(ref subgroup, IntPtr.Zero);
    }

    public static UInt32 ReadSetting(Guid setting)
    {
        return NativeReadSetting(IntPtr.Zero, ref setting);
    }

    public static UInt32 ReadEffective(Guid subgroup, Guid setting)
    {
        return NativeReadEffective(ref subgroup, ref setting);
    }
}
'@

try {
    Add-Type -TypeDefinition $nativeSource -Language CSharp -ErrorAction Stop
}
catch {
    Write-Log "FATAL: powrprof.dll interop initialization failed: $($_.Exception.Message)"
    Write-Log "Backup retained: $backupPath"
    Write-Log "Log: $logPath"
    exit 3
}

$targets = New-Object 'System.Collections.Generic.List[object]'
$enumerationFailures = New-Object 'System.Collections.Generic.List[string]'
$root = $null

try {
    $root = [Microsoft.Win32.Registry]::LocalMachine.OpenSubKey($rootPath, $false)
    if ($null -eq $root) { throw "Cannot open HKLM\$rootPath." }

    foreach ($groupName in $root.GetSubKeyNames()) {
        $groupGuid = [guid]::Empty
        if (-not [guid]::TryParse($groupName, [ref]$groupGuid)) { continue }

        $groupPath = "$rootPath\$groupName"
        $groupKey = $null
        try {
            $groupKey = $root.OpenSubKey($groupName, $false)
            if ($null -eq $groupKey) {
                [void]$enumerationFailures.Add("HKLM\$groupPath :: unable to open subgroup")
                continue
            }

            $settingNames = @($groupKey.GetSubKeyNames())
            $parsedSettings = New-Object 'System.Collections.Generic.List[object]'
            foreach ($settingName in $settingNames) {
                $settingGuid = [guid]::Empty
                if ([guid]::TryParse($settingName, [ref]$settingGuid)) {
                    [void]$parsedSettings.Add([pscustomobject]@{ Name=$settingName; Guid=$settingGuid })
                }
            }

            [void]$targets.Add([pscustomobject]@{
                Kind='Subgroup'; SubGroupGuid=$groupGuid; SettingGuid=$null; Path=$groupPath
            })

            foreach ($setting in $parsedSettings) {
                [void]$targets.Add([pscustomobject]@{
                    Kind='Setting'; SubGroupGuid=$groupGuid; SettingGuid=$setting.Guid
                    Path="$groupPath\$($setting.Name)"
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
    Write-Log 'FATAL: enumeration incomplete; refusing to modify a partial target set.'
    foreach ($failure in $enumerationFailures) { Write-Log "ENUMERATION FAILURE: $failure" }
    Write-Log "Backup retained: $backupPath"
    Write-Log "Log: $logPath"
    exit 4
}

$subgroups = @($targets | Where-Object { $_.Kind -eq 'Subgroup' })
$settings = @($targets | Where-Object { $_.Kind -eq 'Setting' })
Write-Log "GUID subgroups discovered: $($subgroups.Count)"
Write-Log "GUID settings discovered: $($settings.Count)"
if ($targets.Count -eq 0) {
    Write-Log 'FATAL: no GUID power-setting keys found.'
    exit 5
}

# Preflight every API read before the first write. This catches binding/loader problems
# without leaving a partially modified system.
try {
    foreach ($target in $subgroups) {
        [void][FlashPowerNative]::ReadSubgroup([guid]$target.SubGroupGuid)
    }
    foreach ($target in $settings) {
        [void][FlashPowerNative]::ReadSetting([guid]$target.SettingGuid)
    }
}
catch {
    Write-Log "FATAL: Win32 API read preflight failed before any writes: $($_.Exception.Message)"
    Write-Log "Backup retained: $backupPath"
    Write-Log "Log: $logPath"
    exit 5
}
Write-Log 'Win32 API read preflight passed.'

$writeFailures = New-Object 'System.Collections.Generic.List[string]'
$changedSubgroups = 0
$changedSettings = 0
$alreadyCorrectSubgroups = 0
$alreadyCorrectSettings = 0
$retryCount = 0

# Subgroups first: a subgroup HIDE bit contributes to every child setting's effective visibility.
foreach ($target in $targets) {
    $isSubgroup = ($target.Kind -eq 'Subgroup')
    $lastDiagnostic = ''
    $initialApi = [uint32]0
    $initialRegistry = Get-RegistryAttributeState -SubKeyPath $target.Path

    try {
        if ($isSubgroup) {
            $initialApi = [uint32][FlashPowerNative]::ReadSubgroup([guid]$target.SubGroupGuid)
        }
        else {
            $initialApi = [uint32][FlashPowerNative]::ReadSetting([guid]$target.SettingGuid)
        }

        $initialState = Test-ExactVisibleState -Path $target.Path -ApiAttributes $initialApi
        if ($initialState.Success) {
            if ($isSubgroup) { $alreadyCorrectSubgroups++ } else { $alreadyCorrectSettings++ }
            continue
        }

        $writeResult = [uint32]0
        $verified = $false
        for ($attempt = 1; $attempt -le 3; $attempt++) {
            if ($isSubgroup) {
                $writeResult = [uint32][FlashPowerNative]::SetSubgroup([guid]$target.SubGroupGuid, $desiredAttributes)
            }
            else {
                $writeResult = [uint32][FlashPowerNative]::SetSetting([guid]$target.SubGroupGuid, [guid]$target.SettingGuid, $desiredAttributes)
            }

            if ($writeResult -ne 0) {
                $lastDiagnostic = "PowerWriteSettingAttributes failed: $(Format-Win32Error $writeResult)"
            }
            else {
                Start-Sleep -Milliseconds (100 * $attempt)
                if ($isSubgroup) {
                    $readback = [uint32][FlashPowerNative]::ReadSubgroup([guid]$target.SubGroupGuid)
                }
                else {
                    $readback = [uint32][FlashPowerNative]::ReadSetting([guid]$target.SettingGuid)
                }

                $state = Test-ExactVisibleState -Path $target.Path -ApiAttributes $readback
                if ($state.Success) {
                    $verified = $true
                    break
                }

                $reg = $state.Registry
                $regDescription = "Registry exists=$($reg.Exists), kind=$($reg.Kind), value=$($reg.Value)"
                if (-not [string]::IsNullOrEmpty($reg.Error)) { $regDescription += ", error=$($reg.Error)" }
                $lastDiagnostic = "API readback=$readback (exact2=$($state.ApiExact), hideClear=$($state.ApiVisible)); $regDescription"
            }

            if ($attempt -lt 3) { $retryCount++ }
        }

        if ($verified) {
            if ($isSubgroup) { $changedSubgroups++ } else { $changedSettings++ }
        }
        else {
            [void]$writeFailures.Add("HKLM\$($target.Path) :: $lastDiagnostic")
        }
    }
    catch {
        [void]$writeFailures.Add("HKLM\$($target.Path) :: exception: $($_.Exception.Message)")
    }
}

# Final independent audit: API own-attribute value, effective setting visibility, and
# registry value kind/value must all agree with the requested exact state.
$verifySubgroups = 0
$verifySettings = 0
$verifyFailures = New-Object 'System.Collections.Generic.List[string]'

foreach ($target in $targets) {
    try {
        if ($target.Kind -eq 'Subgroup') {
            $apiValue = [uint32][FlashPowerNative]::ReadSubgroup([guid]$target.SubGroupGuid)
            $effectiveOk = (($apiValue -band $hideFlag) -eq 0)
        }
        else {
            $apiValue = [uint32][FlashPowerNative]::ReadSetting([guid]$target.SettingGuid)
            $effective = [uint32][FlashPowerNative]::ReadEffective([guid]$target.SubGroupGuid, [guid]$target.SettingGuid)
            $effectiveOk = (($effective -band $hideFlag) -eq 0)
        }

        $state = Test-ExactVisibleState -Path $target.Path -ApiAttributes $apiValue
        if ($state.Success -and $effectiveOk) {
            if ($target.Kind -eq 'Subgroup') { $verifySubgroups++ } else { $verifySettings++ }
        }
        else {
            $effectiveText = if ($target.Kind -eq 'Setting') { "effective=$effective" } else { 'effective=n/a' }
            $reg = $state.Registry
            [void]$verifyFailures.Add("HKLM\$($target.Path) :: API=$apiValue; $effectiveText; API exact2=$($state.ApiExact); hide clear=$($state.ApiVisible); registry kind=$($reg.Kind), value=$($reg.Value), error=$($reg.Error)")
        }
    }
    catch {
        [void]$verifyFailures.Add("HKLM\$($target.Path) :: final readback exception: $($_.Exception.Message)")
    }
}

Write-Log '---------------- FINAL VERIFICATION ----------------'
Write-Log "Target attribute value: REG_DWORD $desiredAttributes"
Write-Log "Subgroups written and verified: $changedSubgroups"
Write-Log "Settings written and verified: $changedSettings"
Write-Log "Subgroups already correct: $alreadyCorrectSubgroups"
Write-Log "Settings already correct: $alreadyCorrectSettings"
Write-Log "Subgroups verified: $verifySubgroups / $($subgroups.Count)"
Write-Log "Settings verified: $verifySettings / $($settings.Count)"
Write-Log "Retry attempts used: $retryCount"
Write-Log "Write failures: $($writeFailures.Count)"
Write-Log "Verification failures: $($verifyFailures.Count)"

if ($writeFailures.Count -gt 0) {
    Write-Log 'WRITE/API DIAGNOSTICS:'
    foreach ($failure in $writeFailures) { Write-Log "  $failure" }
}
if ($verifyFailures.Count -gt 0) {
    Write-Log 'FINAL READBACK DIAGNOSTICS:'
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

if ($writeFailures.Count -gt 0 -or $verifyFailures.Count -gt 0) {
    Write-Log 'FAILED: one or more entries did not pass API and registry read-back verification.'
    Write-Log "Backup: $backupPath"
    Write-Log "Log: $logPath"
    exit 6
}

Write-Log 'SUCCESS: every discovered GUID subgroup and setting is REG_DWORD Attributes=2 and has the HIDE bit clear.'
Write-Log 'The script changed visibility attributes only; it did not alter AC/DC plan values or CSEnabled.'
Write-Log 'Close and reopen Advanced Power Options to refresh its displayed setting list.'
Write-Log "Backup: $backupPath"
Write-Log "Log: $logPath"
exit 0
