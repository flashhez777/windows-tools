#requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$Repository = 'flashhez777/windows-tools'
$BatCommit = 'fbfbff25395da2144d8b1ea7867c4aae3c85f97e'
$EngineCommit = 'a867bba10b6dbadb4863a54d2243c1b243dfd7c1'
$InstallRoot = Join-Path $env:LOCALAPPDATA 'Programs\Safe-Windows10-LTSC-Tune'
$TunerPath = Join-Path $InstallRoot 'Safe-Windows10-LTSC-Tune.bat'
$EnginePath = Join-Path $InstallRoot 'Configure-Safe-Windows10-LTSC-CPU.ps1'
$LauncherPath = Join-Path $InstallRoot 'Launch-Safe-Windows10-LTSC-Tune.ps1'
$ShortcutPath = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Safe Windows 10 LTSC Tune.lnk'

function Install-VerifiedFile {
    param(
        [Parameter(Mandatory=$true)][string]$Uri,
        [Parameter(Mandatory=$true)][string]$Destination,
        [Parameter(Mandatory=$true)][int]$MinimumLength,
        [Parameter(Mandatory=$true)][string[]]$RequiredMarkers
    )
    $temporary = Join-Path $env:TEMP ("SafeTune-" + [guid]::NewGuid().ToString('N') + '.download')
    try {
        Invoke-WebRequest -Uri $Uri -OutFile $temporary -UseBasicParsing
        if (-not (Test-Path -LiteralPath $temporary -PathType Leaf)) {
            throw "Download did not create a file: $Uri"
        }
        $file = Get-Item -LiteralPath $temporary
        if ($file.Length -lt $MinimumLength) {
            throw "Downloaded file is unexpectedly small ($($file.Length) bytes): $Uri"
        }
        $text = [System.IO.File]::ReadAllText($temporary)
        foreach ($marker in $RequiredMarkers) {
            if (-not $text.Contains($marker)) {
                throw "Downloaded file failed validation; missing marker '$marker'."
            }
        }
        Move-Item -LiteralPath $temporary -Destination $Destination -Force
    }
    finally {
        if (Test-Path -LiteralPath $temporary) {
            Remove-Item -LiteralPath $temporary -Force -ErrorAction SilentlyContinue
        }
    }
}

try {
    Write-Host ''
    Write-Host 'Safe Windows 10 LTSC CPU & Power Tuner - Installer' -ForegroundColor Cyan
    Write-Host '---------------------------------------------------'

    if ([string]::IsNullOrWhiteSpace($env:LOCALAPPDATA)) {
        throw 'LOCALAPPDATA is unavailable. Cannot determine a per-user install location.'
    }
    New-Item -ItemType Directory -Path $InstallRoot -Force | Out-Null

    Write-Host '[1/4] Downloading the pinned tuning engine...'
    $engineUri = "https://raw.githubusercontent.com/$Repository/$EngineCommit/Configure-Safe-Windows10-LTSC-CPU.ps1"
    Install-VerifiedFile -Uri $engineUri -Destination $EnginePath -MinimumLength 8000 -RequiredMarkers @(
        'Assert-Administrator',
        'Get-SystemInventory',
        '/duplicatescheme',
        '/setacvalueindex',
        'Invoke-Rollback',
        'OriginalPlanGuid'
    )

    Write-Host '[2/4] Downloading the pinned BAT entry point...'
    $batUri = "https://raw.githubusercontent.com/$Repository/$BatCommit/Safe-Windows10-LTSC-Tune.bat"
    Install-VerifiedFile -Uri $batUri -Destination $TunerPath -MinimumLength 1000 -RequiredMarkers @(
        'Configure-Safe-Windows10-LTSC-CPU.ps1',
        '/rollback',
        '/audit',
        'fltmc'
    )

    Write-Host '[3/4] Creating the elevated launcher and Desktop shortcut...'
    $launcher = @'
$ErrorActionPreference = 'Stop'
$TunerPath = Join-Path $PSScriptRoot 'Safe-Windows10-LTSC-Tune.bat'
if (-not (Test-Path -LiteralPath $TunerPath -PathType Leaf)) {
    throw "Tuning entry point not found: $TunerPath"
}
Start-Process -FilePath $TunerPath -Verb RunAs
'@
    Set-Content -LiteralPath $LauncherPath -Value $launcher -Encoding UTF8

    $powerShellExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($ShortcutPath)
    $shortcut.TargetPath = $powerShellExe
    $shortcut.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $LauncherPath + '"'
    $shortcut.WorkingDirectory = $InstallRoot
    $shortcut.Description = 'Launch the reversible Windows 10 LTSC CPU and power policy tuner.'
    $shortcut.Save()

    if (-not (Test-Path -LiteralPath $EnginePath -PathType Leaf) -or
        -not (Test-Path -LiteralPath $TunerPath -PathType Leaf) -or
        -not (Test-Path -LiteralPath $ShortcutPath -PathType Leaf)) {
        throw 'Post-install verification failed: one or more installed files are missing.'
    }

    Write-Host '[4/4] Installation verified. Starting the tuner; approve UAC...' -ForegroundColor Yellow
    Start-Process -FilePath $TunerPath -Verb RunAs

    Write-Host ''
    Write-Host '[SUCCESS] Installation completed.' -ForegroundColor Green
    Write-Host "Install folder: $InstallRoot"
    Write-Host "Desktop shortcut: $ShortcutPath"
    Write-Host 'The installer does not create boot startup entries or scheduled tasks.'
    Write-Host 'Only AC processor minimum/maximum values are changed, on a duplicate power plan.'
    Write-Host 'CPU boost, EPP, cooling, core parking, DC/battery values and OS security policies remain unchanged.'
}
catch {
    Write-Host ''
    Write-Host "[INSTALL ERROR] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
