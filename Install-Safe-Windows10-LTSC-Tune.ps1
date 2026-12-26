#requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$RepoCommit = '6eafdc758efdce6c0e6751fa6bdc4cee0700da58'
$DownloadUri = "https://raw.githubusercontent.com/flashhez777/windows-tools/$RepoCommit/Safe-Windows10-LTSC-Tune.bat"
$InstallRoot = Join-Path $env:LOCALAPPDATA 'Programs\Safe-Windows10-LTSC-Tune'
$TunerPath = Join-Path $InstallRoot 'Safe-Windows10-LTSC-Tune.bat'
$LauncherPath = Join-Path $InstallRoot 'Launch-Safe-Windows10-LTSC-Tune.ps1'
$ShortcutPath = Join-Path ([Environment]::GetFolderPath('Desktop')) 'Safe Windows 10 LTSC Tune.lnk'

try {
    Write-Host ''
    Write-Host 'Safe Windows 10 LTSC Tune - Installer' -ForegroundColor Cyan
    Write-Host '--------------------------------------'

    if (-not $env:LOCALAPPDATA) {
        throw 'LOCALAPPDATA is unavailable. Cannot determine a per-user install location.'
    }

    New-Item -ItemType Directory -Path $InstallRoot -Force | Out-Null

    $TempDownload = Join-Path $env:TEMP ("Safe-Windows10-LTSC-Tune-" + [guid]::NewGuid().ToString('N') + '.bat')
    try {
        Write-Host '[1/4] Downloading the verified repository revision...'
        Invoke-WebRequest -Uri $DownloadUri -OutFile $TempDownload -UseBasicParsing

        if (-not (Test-Path -LiteralPath $TempDownload -PathType Leaf)) {
            throw 'Download did not create the expected file.'
        }

        $Downloaded = Get-Item -LiteralPath $TempDownload
        if ($Downloaded.Length -lt 5000) {
            throw "Downloaded file is unexpectedly small ($($Downloaded.Length) bytes)."
        }

        $Content = [System.IO.File]::ReadAllText($TempDownload)
        $RequiredMarkers = @(
            'Windows 10 LTSC 2021',
            ':validate_guid',
            '/setacvalueindex',
            '/rollback',
            'fltmc'
        )
        foreach ($Marker in $RequiredMarkers) {
            if (-not $Content.Contains($Marker)) {
                throw "Downloaded file failed validation: missing marker '$Marker'."
            }
        }

        Move-Item -LiteralPath $TempDownload -Destination $TunerPath -Force
    }
    finally {
        if (Test-Path -LiteralPath $TempDownload) {
            Remove-Item -LiteralPath $TempDownload -Force -ErrorAction SilentlyContinue
        }
    }

    Write-Host '[2/4] Creating the elevated launcher...'
    $Launcher = @'
$ErrorActionPreference = 'Stop'
$TunerPath = Join-Path $PSScriptRoot 'Safe-Windows10-LTSC-Tune.bat'
if (-not (Test-Path -LiteralPath $TunerPath -PathType Leaf)) {
    throw "Tuning script not found: $TunerPath"
}
Start-Process -FilePath $TunerPath -Verb RunAs
'@
    Set-Content -LiteralPath $LauncherPath -Value $Launcher -Encoding UTF8

    Write-Host '[3/4] Creating a Desktop shortcut...'
    $PowerShellExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $Shell = New-Object -ComObject WScript.Shell
    $Shortcut = $Shell.CreateShortcut($ShortcutPath)
    $Shortcut.TargetPath = $PowerShellExe
    $Shortcut.Arguments = '-NoProfile -ExecutionPolicy Bypass -File "' + $LauncherPath + '"'
    $Shortcut.WorkingDirectory = $InstallRoot
    $Shortcut.Description = 'Launch the safe Windows 10 LTSC power-plan tuner with UAC elevation.'
    $Shortcut.Save()

    Write-Host '[4/4] Starting the tuner. Approve the Windows UAC prompt to continue...' -ForegroundColor Yellow
    Start-Process -FilePath $TunerPath -Verb RunAs

    Write-Host ''
    Write-Host 'Installation completed.' -ForegroundColor Green
    Write-Host "Installed files: $InstallRoot"
    Write-Host "Desktop shortcut: $ShortcutPath"
    Write-Host 'The tuner changes only the AC processor minimum/maximum values on a duplicated power plan.'
    Write-Host 'No automatic boot startup or scheduled task was created.'
}
catch {
    Write-Host ''
    Write-Host "[INSTALL ERROR] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
