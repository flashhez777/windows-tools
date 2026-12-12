#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [ValidateSet('Apply', 'Restore')]
    [string]$Mode = 'Apply',

    [string]$RegistryFile
)

$ErrorActionPreference = 'Stop'
$Root = Join-Path $env:ProgramData 'FLASH\WindowsUpdatePolicy'
$BackupRoot = Join-Path $Root 'Backups'
$LogFile = Join-Path $Root 'WindowsUpdatePolicy.log'

function Write-Log {
    param([Parameter(Mandatory)][string]$Message)
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Write-Host $line
    try {
        New-Item -ItemType Directory -Path $Root -Force | Out-Null
        Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8
    } catch {
        Write-Warning "Could not write log: $($_.Exception.Message)"
    }
}

function Invoke-Reg {
    param(
        [Parameter(Mandatory)][string[]]$Arguments,
        [switch]$AllowFailure
    )
    & "$env:SystemRoot\System32\reg.exe" @Arguments | Out-Null
    $code = $LASTEXITCODE
    if ($code -ne 0 -and -not $AllowFailure) {
        throw "reg.exe $($Arguments -join ' ') failed with exit code $code."
    }
    return $code
}

function Get-MicrosoftUpdateRegistration {
    try {
        $manager = New-Object -ComObject 'Microsoft.Update.ServiceManager'
        $id = '7971f918-a847-4430-9279-4a52d1efe18d'
        foreach ($service in $manager.Services) {
            if ([string]$service.ServiceID -eq $id) {
                return $true
            }
        }
    } catch {
        Write-Log "Could not query Microsoft Update registration: $($_.Exception.Message)"
        return $null
    }
    return $false
}

function Save-RegistrySnapshot {
    New-Item -ItemType Directory -Path $BackupRoot -Force | Out-Null
    $stamp = Get-Date -Format 'yyyyMMdd_HHmmss_fff'
    $folder = Join-Path $BackupRoot $stamp
    New-Item -ItemType Directory -Path $folder -Force | Out-Null

    $keys = @(
        'HKLM\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate',
        'HKLM\SOFTWARE\Policies\Microsoft\WindowsStore',
        'HKLM\SOFTWARE\Policies\Microsoft\Windows\DataCollection',
        'HKLM\SOFTWARE\Microsoft\WindowsUpdate\UX\Settings',
        'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\DriverSearching',
        'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\Device Metadata',
        'HKLM\SOFTWARE\Policies\Microsoft\Windows\Device Metadata'
    )

    $snapshot = foreach ($key in $keys) {
        $file = (($key -replace '[:\\]', '_') + '.reg')
        $providerPath = $key -replace '^HKLM\\', 'HKLM:\'
        $exists = Test-Path -LiteralPath $providerPath
        if ($exists) {
            Write-Log "Backing up $key"
            $null = Invoke-Reg -Arguments @('export', $key, (Join-Path $folder $file), '/y')
        }
        [pscustomobject]@{
            Key = $key
            Existed = [bool]$exists
            File = $file
        }
    }

    $manifest = [pscustomobject]@{
        Created = (Get-Date).ToString('o')
        MicrosoftUpdateWasRegistered = (Get-MicrosoftUpdateRegistration)
        Keys = @($snapshot)
    }
    $manifest | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $folder 'manifest.json') -Encoding UTF8
    Write-Log "Registry snapshot saved to $folder"
    return $folder
}

function Test-ManagedUpdateSource {
    $wuPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    $auPath = Join-Path $wuPath 'AU'

    $useWuServer = $null
    $wuServer = $null
    try { $useWuServer = (Get-ItemProperty -LiteralPath $auPath -Name UseWUServer -ErrorAction Stop).UseWUServer } catch {}
    try { $wuServer = (Get-ItemProperty -LiteralPath $wuPath -Name WUServer -ErrorAction Stop).WUServer } catch {}

    $domainJoined = $false
    try { $domainJoined = [bool](Get-CimInstance -ClassName Win32_ComputerSystem).PartOfDomain } catch {}

    $azureJoined = $false
    try {
        $dsreg = & "$env:SystemRoot\System32\dsregcmd.exe" /status 2>$null
        $azureJoined = [bool]($dsreg | Select-String -Pattern 'AzureAdJoined\s*:\s*YES')
    } catch {}

    return [pscustomobject]@{
        Managed = ($domainJoined -or $azureJoined -or ($useWuServer -eq 1) -or -not [string]::IsNullOrWhiteSpace([string]$wuServer))
        DomainJoined = $domainJoined
        AzureAdJoined = $azureJoined
        UseWUServer = $useWuServer
        WUServer = [string]$wuServer
    }
}

function Register-MicrosoftUpdate {
    $id = '7971f918-a847-4430-9279-4a52d1efe18d'
    try {
        $manager = New-Object -ComObject 'Microsoft.Update.ServiceManager'
        $registered = $false
        foreach ($service in $manager.Services) {
            if ([string]$service.ServiceID -eq $id) {
                $registered = $true
                break
            }
        }
        if (-not $registered) {
            $null = $manager.AddService2($id, 7, '')
            Write-Log 'Registered the Microsoft Update service.'
        } else {
            Write-Log 'Microsoft Update service was already registered.'
        }
        return $true
    } catch {
        Write-Log "Microsoft Update COM registration could not be completed: $($_.Exception.Message)"
        Write-Warning 'The Microsoft Update policy was still enabled. Check Windows Update settings if other Microsoft products are not offered.'
        return $false
    }
}

function Start-UpdateScan {
    foreach ($serviceName in @('wuauserv', 'bits')) {
        try {
            $service = Get-Service -Name $serviceName -ErrorAction Stop
            if ($serviceName -eq 'wuauserv' -and $service.Status -eq 'Running') {
                Restart-Service -Name $serviceName -Force -ErrorAction Stop
                Write-Log 'Restarted Windows Update service so it reloads the applied policy.'
            } elseif ($service.Status -ne 'Running') {
                Start-Service -Name $serviceName -ErrorAction Stop
                Write-Log "Started service $serviceName."
            }
        } catch {
            Write-Log "Service $serviceName was not started: $($_.Exception.Message)"
        }
    }

    try {
        $signInService = Get-Service -Name 'wlidsvc' -ErrorAction Stop
        if ($signInService.Status -ne 'Running') {
            Start-Service -Name 'wlidsvc' -ErrorAction Stop
            Write-Log 'Started Microsoft Account Sign-in Assistant for Insider sign-in support.'
        }
    } catch {
        Write-Log "Microsoft Account Sign-in Assistant could not be started: $($_.Exception.Message)"
    }

    try {
        $autoUpdate = New-Object -ComObject 'Microsoft.Update.AutoUpdate'
        $autoUpdate.DetectNow()
        Write-Log 'Requested a Windows Update detection scan through the Windows Update Agent.'
    } catch {
        Write-Log "Windows Update Agent DetectNow could not be called: $($_.Exception.Message)"
    }

    try {
        $uso = Join-Path $env:SystemRoot 'System32\UsoClient.exe'
        if (Test-Path -LiteralPath $uso) {
            Start-Process -FilePath $uso -ArgumentList 'StartScan' -WindowStyle Hidden -ErrorAction Stop
            Write-Log 'Sent a StartScan request to UsoClient.'
        }
    } catch {
        Write-Log "UsoClient scan request could not be started: $($_.Exception.Message)"
    }
}

function Restore-RegistrySnapshot {
    if (-not (Test-Path -LiteralPath $BackupRoot)) {
        throw "No backup directory exists: $BackupRoot"
    }

    $folders = @(Get-ChildItem -LiteralPath $BackupRoot -Directory | Sort-Object Name -Descending)
    if ($folders.Count -eq 0) {
        throw 'No saved registry snapshots were found.'
    }

    Write-Host ''
    Write-Host 'Available restore points (newest first):'
    for ($i = 0; $i -lt $folders.Count; $i++) {
        Write-Host ('  {0}. {1}' -f ($i + 1), $folders[$i].Name)
    }
    $selection = Read-Host 'Enter restore point number, or press ENTER for the newest'
    $index = 0
    if (-not [string]::IsNullOrWhiteSpace($selection)) {
        if (-not [int]::TryParse($selection, [ref]$index) -or $index -lt 1 -or $index -gt $folders.Count) {
            throw 'Invalid restore point selection.'
        }
        $index--
    }
    $folder = $folders[$index]
    $manifestPath = Join-Path $folder.FullName 'manifest.json'
    if (-not (Test-Path -LiteralPath $manifestPath)) {
        throw "Backup manifest is missing: $manifestPath"
    }

    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    $entries = @($manifest.Keys)
    if ($entries.Count -eq 0) {
        throw 'The selected backup has no registry key entries.'
    }

    foreach ($entry in $entries) {
        Write-Log "Restoring $($entry.Key)"
        $providerPath = $entry.Key -replace '^HKLM\\', 'HKLM:\'
        if (Test-Path -LiteralPath $providerPath) {
            $null = Invoke-Reg -Arguments @('delete', $entry.Key, '/f')
        }
        if ($entry.Existed) {
            $backupFile = Join-Path $folder.FullName $entry.File
            if (-not (Test-Path -LiteralPath $backupFile)) {
                throw "Backup file is missing: $backupFile"
            }
            $null = Invoke-Reg -Arguments @('import', $backupFile)
        }
    }

    if ($manifest.MicrosoftUpdateWasRegistered -eq $false) {
        try {
            $manager = New-Object -ComObject 'Microsoft.Update.ServiceManager'
            foreach ($service in @($manager.Services)) {
                if ([string]$service.ServiceID -eq '7971f918-a847-4430-9279-4a52d1efe18d') {
                    $null = $manager.RemoveService('7971f918-a847-4430-9279-4a52d1efe18d')
                    Write-Log 'Removed the Microsoft Update service because it was not registered before this tool ran.'
                    break
                }
            }
        } catch {
            Write-Log "Microsoft Update service rollback could not be completed: $($_.Exception.Message)"
        }
    }

    Start-UpdateScan
    Write-Log "Registry settings restored from $($folder.FullName)"
    Write-Host ''
    Write-Host '[SUCCESS] The saved registry state has been restored.'
}

try {
    New-Item -ItemType Directory -Path $Root -Force | Out-Null

    if ($Mode -eq 'Restore') {
        Restore-RegistrySnapshot
        exit 0
    }

    if ([string]::IsNullOrWhiteSpace($RegistryFile)) {
        throw 'RegistryFile must be specified when Mode=Apply.'
    }
    if (-not (Test-Path -LiteralPath $RegistryFile)) {
        throw "Registry file not found: $RegistryFile"
    }

    Write-Log 'Starting Windows Update enablement.'
    $managed = Test-ManagedUpdateSource
    if ($managed.Managed) {
        $reason = "Managed update configuration detected (DomainJoined={0}; AzureAdJoined={1}; UseWUServer={2}; WUServer={3})." -f $managed.DomainJoined, $managed.AzureAdJoined, $managed.UseWUServer, $managed.WUServer
        Write-Log $reason
        Write-Warning 'No registry changes were made. This PC appears to be managed by an organization or configured to use WSUS. Change update policies through the organization management system.'
        exit 3
    }

    $backupFolder = Save-RegistrySnapshot
    Write-Log "Importing policy file $RegistryFile"
    $null = Invoke-Reg -Arguments @('import', $RegistryFile)

    $wuPolicy = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\WindowsUpdate'
    $auPolicy = Join-Path $wuPolicy 'AU'
    New-Item -Path $wuPolicy -Force | Out-Null
    New-Item -Path $auPolicy -Force | Out-Null

    # On an unmanaged device, explicitly use public Windows Update for every update class.
    New-ItemProperty -LiteralPath $wuPolicy -Name 'DoNotConnectToWindowsUpdateInternetLocations' -Value 0 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -LiteralPath $auPolicy -Name 'UseUpdateClassPolicySource' -Value 1 -PropertyType DWord -Force | Out-Null
    foreach ($name in @(
        'SetPolicyDrivenUpdateSourceForQualityUpdates',
        'SetPolicyDrivenUpdateSourceForFeatureUpdates',
        'SetPolicyDrivenUpdateSourceForDriverUpdates',
        'SetPolicyDrivenUpdateSourceForOtherUpdates'
    )) {
        New-ItemProperty -LiteralPath $wuPolicy -Name $name -Value 0 -PropertyType DWord -Force | Out-Null
    }
    # Windows Update's Group Policy source selector requires the gate under AU.
    # Route all four update classes from the public Windows Update service (0 = WU, 1 = WSUS).
    Remove-ItemProperty -LiteralPath $wuPolicy -Name 'UseUpdateClassPolicySource' -ErrorAction SilentlyContinue
    New-ItemProperty -LiteralPath $auPolicy -Name 'UseUpdateClassPolicySource' -Value 1 -PropertyType DWord -Force | Out-Null
    foreach ($name in @(
        'SetPolicyDrivenUpdateSourceForQualityUpdates',
        'SetPolicyDrivenUpdateSourceForFeatureUpdates',
        'SetPolicyDrivenUpdateSourceForDriverUpdates',
        'SetPolicyDrivenUpdateSourceForOtherUpdates'
    )) {
        New-ItemProperty -LiteralPath $wuPolicy -Name $name -Value 0 -PropertyType DWord -Force | Out-Null
    }
    Write-Log 'Configured all four update classes (Quality, Feature, Driver and Other) to use the public Windows Update endpoint.'

    # Legacy numeric Canary value. Microsoft transitioned Canary into the
    # Experimental channel; the current Future Platforms track is the successor path.
    New-ItemProperty -LiteralPath $wuPolicy -Name 'ManagePreviewBuildsPolicyValue' -Value 2 -PropertyType DWord -Force | Out-Null
    New-ItemProperty -LiteralPath $wuPolicy -Name 'BranchReadinessLevel' -Value 128 -PropertyType DWord -Force | Out-Null
    Write-Log 'Enabled Insider preview policy and selected the documented legacy Canary readiness value (128; successor track is Experimental).'

    # Insider Preview builds require optional diagnostic data.
    $dataCollection = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DataCollection'
    New-Item -Path $dataCollection -Force | Out-Null
    New-ItemProperty -LiteralPath $dataCollection -Name 'AllowTelemetry' -Value 3 -PropertyType DWord -Force | Out-Null
    Write-Log 'Enabled optional diagnostic data (AllowTelemetry=3), required for Insider Preview builds.'

    $null = Register-MicrosoftUpdate
    Start-UpdateScan

    Write-Log "Apply completed. Pre-change backup: $backupFolder"
    Write-Host ''
    Write-Host '[SUCCESS] Windows Update and Insider preview policies have been configured.'
    Write-Host 'A scan was requested; available updates may take time to appear.'
    Write-Host 'Complete Windows Insider enrollment, link your Microsoft account, and choose Experimental / Future Platforms in Settings.'
    Write-Host 'Optional diagnostic data is enabled for Insider eligibility. Canary was transitioned into Experimental by Microsoft.'
    Write-Host 'No deadline-based forced-restart policy was configured.'
    Write-Host "Backup: $backupFolder"
    exit 0
}
catch {
    Write-Log "ERROR: $($_.Exception.Message)"
    Write-Error $_
    exit 1
}
