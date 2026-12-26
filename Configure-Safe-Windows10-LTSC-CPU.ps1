#requires -Version 5.1
[CmdletBinding()]
param(
    [ValidateSet('Apply','Rollback','Audit')]
    [string]$Mode = 'Apply',
    [string]$BackupPath
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$ProcessorSubgroup = '54533251-82be-4824-96c1-47b60b740d00'
$MinimumProcessorState = '893dee8e-2bef-41e0-89c6-b55d0929964c'
$MaximumProcessorState = 'bc5038f7-23e0-4960-96da-33abaf5935ec'
$BackupRoot = Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'Windows-Safe-Tune-Backups'

function Write-Status {
    param([string]$Message, [ConsoleColor]$Color = [ConsoleColor]::Gray)
    Write-Host $Message -ForegroundColor $Color
}

function Assert-Administrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Administrator rights are required. Launch through the Desktop shortcut or Run as administrator.'
    }
}

function Invoke-PowerCfg {
    param([string[]]$Arguments, [switch]$AllowFailure)
    $output = @(& "$env:WINDIR\System32\powercfg.exe" @Arguments 2>&1)
    $code = $LASTEXITCODE
    if ($code -ne 0 -and -not $AllowFailure) {
        throw "powercfg $($Arguments -join ' ') failed with exit code $code. $($output -join ' ')"
    }
    [pscustomobject]@{ ExitCode = $code; Output = ($output -join [Environment]::NewLine) }
}

function Get-GuidFromText {
    param([string]$Text)
    $match = [regex]::Match($Text, '(?i)[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}')
    if (-not $match.Success) { throw "Could not parse a power-plan GUID from: $Text" }
    return $match.Value.ToLowerInvariant()
}

function Get-IndexValue {
    param([string]$Scheme, [string]$Subgroup, [string]$Setting)
    $result = Invoke-PowerCfg -Arguments @('/getacvalueindex', $Scheme, $Subgroup, $Setting) -AllowFailure
    if ($result.ExitCode -ne 0) {
        throw "AC setting $Setting is unavailable or unsupported on this device. powercfg output: $($result.Output)"
    }
    $match = [regex]::Match($result.Output, '(?i)0x([0-9a-f]{1,8})')
    if (-not $match.Success) { throw "Could not parse AC value for setting $Setting. Output: $($result.Output)" }
    return [uint32]([convert]::ToUInt32($match.Groups[1].Value, 16))
}

function Get-SystemInventory {
    $os = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
    $cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
    $battery = @(Get-CimInstance Win32_Battery -ErrorAction SilentlyContinue)
    $active = Get-GuidFromText (Invoke-PowerCfg -Arguments @('/getactivescheme')).Output
    $plan = Invoke-PowerCfg -Arguments @('/query', $active, $ProcessorSubgroup) -AllowFailure
    $settings = @{}
    foreach ($entry in @(
        @{ Name='MinimumProcessorState'; Guid=$MinimumProcessorState },
        @{ Name='MaximumProcessorState'; Guid=$MaximumProcessorState },
        @{ Name='EnergyPerformancePreference'; Guid='36687f9e-e3a5-4dbf-b1dc-15eb381c6863' },
        @{ Name='ProcessorBoostMode'; Guid='be337238-0d82-4146-a960-4f3749d470c7' },
        @{ Name='ProcessorCoolingPolicy'; Guid='94d3a615-a899-4ac5-ae2b-e4d8f634367f' }
    )) {
        $supported = $plan.ExitCode -eq 0 -and $plan.Output -match [regex]::Escape($entry.Guid)
        $settings[$entry.Name] = [bool]$supported
    }

    [pscustomobject]@{
        CapturedAt = (Get-Date).ToString('o')
        ComputerName = $env:COMPUTERNAME
        WindowsProductName = $os.ProductName
        EditionID = $os.EditionID
        Build = [string]$os.CurrentBuild
        DisplayVersion = $os.DisplayVersion
        CPUName = $cpu.Name
        CPUManufacturer = $cpu.Manufacturer
        PhysicalCores = $cpu.NumberOfCores
        LogicalProcessors = $cpu.NumberOfLogicalProcessors
        MaxClockMHz = $cpu.MaxClockSpeed
        HasBattery = ($battery.Count -gt 0)
        ActivePowerPlanGuid = $active
        ActivePowerPlan = (Invoke-PowerCfg -Arguments @('/getactivescheme')).Output
        ACProcessorMinimum = (Get-IndexValue -Scheme $active -Subgroup $ProcessorSubgroup -Setting $MinimumProcessorState)
        ACProcessorMaximum = (Get-IndexValue -Scheme $active -Subgroup $ProcessorSubgroup -Setting $MaximumProcessorState)
        DetectedPowerSettings = $settings
        ProcessorSubgroupQuery = $plan.Output
    }
}

function Write-AuditReport {
    param($Inventory, [string]$Destination)
    $Inventory | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $Destination 'system-audit.json') -Encoding UTF8
    $lines = @(
        'SAFE WINDOWS 10 LTSC CPU / POWER POLICY AUDIT',
        "Captured: $($Inventory.CapturedAt)",
        "Computer: $($Inventory.ComputerName)",
        "Windows: $($Inventory.WindowsProductName) | EditionID=$($Inventory.EditionID) | Build=$($Inventory.Build)",
        "CPU: $($Inventory.CPUName)",
        "Cores: $($Inventory.PhysicalCores) physical / $($Inventory.LogicalProcessors) logical",
        "Maximum clock reported by firmware: $($Inventory.MaxClockMHz) MHz",
        "Battery detected: $($Inventory.HasBattery)",
        "Active plan: $($Inventory.ActivePowerPlan)",
        "AC processor minimum: $($Inventory.ACProcessorMinimum)%",
        "AC processor maximum: $($Inventory.ACProcessorMaximum)%",
        '',
        'Detected (not modified) settings:'
    )
    foreach ($key in $Inventory.DetectedPowerSettings.Keys) {
        $lines += "  $key : $(if ($Inventory.DetectedPowerSettings[$key]) {'available'} else {'not exposed in active plan'})"
    }
    $lines += @(
        '',
        'Safety policy: boost mode, EPP, cooling policy, core parking, DC/battery values,',
        'scheduler, registry policies, services, Defender, Firewall and Windows Update are not changed.',
        'Only AC minimum/maximum processor state are changed on a duplicated power plan.'
    )
    $lines | Set-Content -LiteralPath (Join-Path $Destination 'system-audit.txt') -Encoding UTF8
}

function Invoke-Rollback {
    param([string]$Path)
    if ([string]::IsNullOrWhiteSpace($Path)) { throw 'Rollback requires -BackupPath "FULL_BACKUP_FOLDER".' }
    $metadataPath = Join-Path $Path 'backup.json'
    if (-not (Test-Path -LiteralPath $metadataPath -PathType Leaf)) { throw "Backup metadata not found: $metadataPath" }
    $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
    $guid = [string]$metadata.OriginalPlanGuid
    if ($guid -notmatch '^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$') { throw 'Backup contains an invalid original plan GUID.' }
    Invoke-PowerCfg -Arguments @('/setactive', $guid) | Out-Null
    $active = Get-GuidFromText (Invoke-PowerCfg -Arguments @('/getactivescheme')).Output
    if ($active -ne $guid.ToLowerInvariant()) { throw 'Rollback verification failed: the original plan is not active.' }
    Write-Status "[SUCCESS] Original power plan restored: $guid" Green
    Write-Status 'The original plan was preserved; no plan import or deletion was needed.' Green
}

try {
    Write-Status '' White
    Write-Status 'Safe Windows 10 LTSC CPU & Power Policy Tuner' Cyan
    Write-Status 'Read-only audit + conservative, reversible AC processor tuning' DarkGray
    Assert-Administrator

    if ($Mode -eq 'Rollback') {
        Invoke-Rollback -Path $BackupPath
        exit 0
    }

    $inventory = Get-SystemInventory
    if ($Mode -eq 'Audit') {
        $auditFolder = Join-Path $env:USERPROFILE 'Documents\Windows-Safe-Tune-Audit'
        New-Item -ItemType Directory -Path $auditFolder -Force | Out-Null
        Write-AuditReport -Inventory $inventory -Destination $auditFolder
        Write-Status "[SUCCESS] Audit saved to $auditFolder" Green
        exit 0
    }

    if ($inventory.Build -ne '19044' -or $inventory.EditionID -notin @('EnterpriseS','IoTEnterpriseS')) {
        throw "Unsupported Windows target. Expected LTSC 2021 build 19044 (EnterpriseS/IoTEnterpriseS); detected build $($inventory.Build), edition $($inventory.EditionID). No changes made."
    }

    # Validate that the exact AC settings can be read before creating or activating anything.
    $originalGuid = $inventory.ActivePowerPlanGuid
    $originalMinimum = [uint32]$inventory.ACProcessorMinimum
    $originalMaximum = [uint32]$inventory.ACProcessorMaximum

    New-Item -ItemType Directory -Path $BackupRoot -Force | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss-fff'
    $backup = Join-Path $BackupRoot "$stamp-$([guid]::NewGuid().ToString('N').Substring(0,8))"
    New-Item -ItemType Directory -Path $backup -ErrorAction Stop | Out-Null

    Invoke-PowerCfg -Arguments @('/export', (Join-Path $backup 'original.pow'), $originalGuid) | Out-Null
    $inventory | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $backup 'system-audit-before.json') -Encoding UTF8
    Invoke-PowerCfg -Arguments @('/query', $originalGuid) -AllowFailure | ForEach-Object {
        $_.Output | Set-Content -LiteralPath (Join-Path $backup 'original-power-settings.txt') -Encoding UTF8
    }
    $metadata = [pscustomobject]@{
        OriginalPlanGuid = $originalGuid
        OriginalMinimumAC = $originalMinimum
        OriginalMaximumAC = $originalMaximum
        CreatedAt = (Get-Date).ToString('o')
        WindowsBuild = $inventory.Build
        EditionID = $inventory.EditionID
        ChangePolicy = 'Duplicate active plan; change only AC processor minimum=5 and maximum=100; preserve original plan and all DC values.'
    }
    $metadata | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $backup 'backup.json') -Encoding UTF8

    Write-Status "[INFO] CPU: $($inventory.CPUName)" Gray
    Write-Status "[INFO] Cores: $($inventory.PhysicalCores) physical / $($inventory.LogicalProcessors) logical" Gray
    Write-Status "[INFO] Original AC CPU range: $originalMinimum% - $originalMaximum%" Gray
    Write-Status '[INFO] Boost, EPP, cooling, core parking and DC settings remain unchanged.' Gray

    $duplicate = Invoke-PowerCfg -Arguments @('/duplicatescheme', $originalGuid)
    $newGuid = Get-GuidFromText $duplicate.Output
    $activated = $false
    try {
        Invoke-PowerCfg -Arguments @('/setacvalueindex', $newGuid, $ProcessorSubgroup, $MinimumProcessorState, '5') | Out-Null
        Invoke-PowerCfg -Arguments @('/setacvalueindex', $newGuid, $ProcessorSubgroup, $MaximumProcessorState, '100') | Out-Null

        $minimumReadback = Get-IndexValue -Scheme $newGuid -Subgroup $ProcessorSubgroup -Setting $MinimumProcessorState
        $maximumReadback = Get-IndexValue -Scheme $newGuid -Subgroup $ProcessorSubgroup -Setting $MaximumProcessorState
        if ($minimumReadback -ne 5 -or $maximumReadback -ne 100) {
            throw "Read-back verification failed (minimum=$minimumReadback, maximum=$maximumReadback)."
        }

        Invoke-PowerCfg -Arguments @('/changename', $newGuid, 'Windows Defaults - Safe Performance', 'Windows-managed policies; conservative AC processor limits.') -AllowFailure | Out-Null
        Invoke-PowerCfg -Arguments @('/setactive', $newGuid) | Out-Null
        $activated = $true

        $activeAfter = Get-GuidFromText (Invoke-PowerCfg -Arguments @('/getactivescheme')).Output
        if ($activeAfter -ne $newGuid) { throw 'Active power plan verification failed.' }
        $after = Get-SystemInventory
        $after | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $backup 'system-audit-after.json') -Encoding UTF8
        Invoke-PowerCfg -Arguments @('/query', $newGuid) -AllowFailure | ForEach-Object {
            $_.Output | Set-Content -LiteralPath (Join-Path $backup 'tuned-power-settings.txt') -Encoding UTF8
        }
        [pscustomobject]@{
            Result = 'Success'
            OriginalPlanGuid = $originalGuid
            TunedPlanGuid = $newGuid
            BackupPath = $backup
            VerifiedACMinimum = $minimumReadback
            VerifiedACMaximum = $maximumReadback
            ChangedSettings = @('AC processor minimum state: 5%', 'AC processor maximum state: 100%')
            UnchangedSettings = @('CPU boost mode','EPP','cooling policy','core parking','all DC/battery values','Windows services','registry and Group Policy','Defender','Firewall','Windows Update')
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $backup 'result.json') -Encoding UTF8

        Write-Status '' White
        Write-Status '[SUCCESS] Tuned plan activated and verified.' Green
        Write-Status "Original plan: $originalGuid" Gray
        Write-Status "Tuned plan:    $newGuid" Gray
        Write-Status "Backup:        $backup" Gray
        Write-Status 'No reboot is required. Rollback: use the installed BAT with /rollback and this backup folder.' Yellow
    }
    catch {
        if ($activated) {
            Write-Status '[WARNING] Verification failed after activation. Restoring original plan...' Yellow
            try { Invoke-PowerCfg -Arguments @('/setactive', $originalGuid) | Out-Null } catch { Write-Status "[CRITICAL] Automatic restore failed: $_" Red }
        }
        throw
    }
}
catch {
    Write-Status "[ERROR] $($_.Exception.Message)" Red
    exit 1
}
