[CmdletBinding()]
param([switch]$NoDesktopShortcut,[switch]$KeepInstaller,[string]$Locale = '')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$script:LogPath = Join-Path $env:TEMP 'Flash-CCleaner-Installer.log'
$script:DownloadUri = 'https://download.ccleaner.com/ccsetup.exe'
function Write-Log {
    param([string]$Message,[ValidateSet('INFO','WARN','ERROR')][string]$Level = 'INFO')
    $line = '[{0}] [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$Level,$Message
    Write-Host $line
    Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8
}
function Get-OfficialInstaller {
    param([string]$Destination)
    if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Force }
    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        Write-Log ('Downloading official installer: {0}' -f $script:DownloadUri)
        & $curl.Source --fail --location --silent --show-error --retry 3 --connect-timeout 20 --max-time 900 --output $Destination $script:DownloadUri
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $Destination) -or (Get-Item -LiteralPath $Destination).Length -lt 1MB) {
            Write-Log 'curl.exe failed; falling back to Invoke-WebRequest.' 'WARN'
            if (Test-Path -LiteralPath $Destination) { Remove-Item -LiteralPath $Destination -Force }
        }
    }
    if (-not (Test-Path -LiteralPath $Destination)) { Invoke-WebRequest -UseBasicParsing -Uri $script:DownloadUri -OutFile $Destination -TimeoutSec 900 }
    if (-not (Test-Path -LiteralPath $Destination) -or (Get-Item -LiteralPath $Destination).Length -lt 1MB) { throw 'Downloaded installer is missing or unexpectedly small.' }
    $signature = Get-AuthenticodeSignature -FilePath $Destination
    if ($signature.Status -ne [System.Management.Automation.SignatureStatus]::Valid) { throw ('Invalid installer Authenticode signature: {0}' -f $signature.Status) }
    $signer = [string]$signature.SignerCertificate.Subject
    if ($signer -notmatch '(?i)Piriform|Gen Digital') { throw ('Unexpected installer signer: {0}' -f $signer) }
    Write-Log ('Verified Authenticode signature: {0}' -f $signer)
}
function Find-CCleanerExecutable {
    $pf86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
    $candidates = @(
        (Join-Path $env:ProgramFiles 'CCleaner\CCleaner64.exe'),
        (Join-Path $env:ProgramFiles 'CCleaner\CCleaner.exe'),
        $(if ($pf86) { Join-Path $pf86 'CCleaner\CCleaner.exe' }),
        $(if ($pf86) { Join-Path $pf86 'CCleaner\CCleaner64.exe' })
    ) | Where-Object { $_ -and (Test-Path -LiteralPath $_ -PathType Leaf) }
    if ($candidates.Count -gt 0) { return [string]$candidates[0] }
    $roots = @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall','HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall')
    foreach ($root in $roots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        foreach ($entry in (Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue)) {
            $item = Get-ItemProperty -LiteralPath $entry.PSPath -ErrorAction SilentlyContinue
            if ($item.DisplayName -match '^CCleaner' -and $item.InstallLocation) {
                foreach ($name in @('CCleaner64.exe','CCleaner.exe')) {
                    $candidate = Join-Path ([string]$item.InstallLocation) $name
                    if (Test-Path -LiteralPath $candidate -PathType Leaf) { return $candidate }
                }
            }
        }
    }
    throw 'CCleaner installation was not detected after setup.'
}
function New-CCleanerDesktopShortcut {
    param([string]$Executable)
    $desktop = [Environment]::GetFolderPath([Environment+SpecialFolder]::DesktopDirectory)
    if (-not $desktop -or -not (Test-Path -LiteralPath $desktop -PathType Container)) { throw 'Could not resolve current user Desktop directory.' }
    $shortcutPath = Join-Path $desktop 'CCleaner.lnk'
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = $Executable
    $shortcut.WorkingDirectory = Split-Path -Parent $Executable
    $shortcut.Description = 'Open CCleaner'
    $shortcut.IconLocation = ('{0},0' -f $Executable)
    $shortcut.Save()
    if (-not (Test-Path -LiteralPath $shortcutPath -PathType Leaf)) { throw 'Desktop shortcut creation failed.' }
    Write-Log ('Desktop shortcut created: {0}' -f $shortcutPath)
}
try {
    New-Item -ItemType File -Path $script:LogPath -Force | Out-Null
    Write-Log 'Starting CCleaner Free installation.'
    if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) { throw 'Windows only.' }
    if ($Locale -and $Locale -notmatch '^\d{3,5}$') { throw 'Locale must be a numeric Windows locale ID (for example 1051 for Slovak).' }
    $directory = Join-Path $env:TEMP 'Flash-CCleaner-Setup'
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    $installer = Join-Path $directory 'ccsetup.exe'
    Get-OfficialInstaller -Destination $installer
    $arguments = @('/S')
    if ($Locale) { $arguments += ('/L={0}' -f $Locale) }
    Write-Log 'Launching vendor-supported silent setup. Windows may show a UAC consent prompt.'
    $process = Start-Process -FilePath $installer -ArgumentList $arguments -Verb RunAs -Wait -PassThru
    if ($process.ExitCode -notin @(0,3010)) { throw ('Setup failed with exit code {0}.' -f $process.ExitCode) }
    $executable = Find-CCleanerExecutable
    Write-Log ('CCleaner installed: {0}' -f $executable)
    if (-not $NoDesktopShortcut) { New-CCleanerDesktopShortcut -Executable $executable }
    $version = (Get-Item -LiteralPath $executable).VersionInfo.ProductVersion
    Write-Log ('Installation completed. Version: {0}' -f $version)
    Write-Log 'No automatic cleaning, registry cleaning, scheduled cleaning, startup entry, or background task was enabled.'
    Write-Log 'Undocumented CCleaner settings were not edited; existing/default preferences are preserved.'
    if (-not $KeepInstaller -and (Test-Path -LiteralPath $installer)) { Remove-Item -LiteralPath $installer -Force; Write-Log 'Temporary installer removed.' }
    Write-Host ''
    Write-Host 'CCleaner installation completed successfully.'
    Write-Host ('Executable: {0}' -f $executable)
    Write-Host ('Log:        {0}' -f $script:LogPath)
    exit 0
}
catch {
    Write-Log $_.Exception.Message 'ERROR'
    Write-Error ('CCleaner installation failed. See log: {0}' -f $script:LogPath)
    exit 1
}
