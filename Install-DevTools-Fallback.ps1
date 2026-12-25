param(
    [string]$LogPath = (Join-Path $env:TEMP 'Flash-DevTools-Installer.log')
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$root = Join-Path $env:LOCALAPPDATA 'Flash\DevTools'
$downloadRoot = Join-Path $env:TEMP 'Flash-DevTools-Downloads'
New-Item -ItemType Directory -Force -Path $root, $downloadRoot | Out-Null

function Write-Log {
    param([string]$Message)
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    Write-Host $line
    Add-Content -LiteralPath $LogPath -Value $line
}

function Save-Download {
    param([string]$Uri, [string]$Destination)
    Write-Log "Downloading $Uri"
    Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $Destination
    if (-not (Test-Path -LiteralPath $Destination) -or (Get-Item -LiteralPath $Destination).Length -lt 1024) {
        throw "Download was empty or incomplete: $Uri"
    }
}

try {
    Write-Log 'WinGet fallback provider selected; resolving current vendor releases.'

    # Node.js: official nodejs.org release index, latest entry marked LTS.
    Write-Log 'Resolving latest Node.js LTS from nodejs.org.'
    $nodeIndex = Invoke-RestMethod -Uri 'https://nodejs.org/dist/index.json'
    $nodeRelease = $nodeIndex | Where-Object { $_.lts } | Select-Object -First 1
    if (-not $nodeRelease) { throw 'Could not resolve a stable Node.js LTS release.' }
    $architecture = if ([Environment]::Is64BitOperatingSystem) { 'x64' } else { 'x86' }
    $nodeVersion = [string]$nodeRelease.version
    $nodeZipName = 'node-{0}-win-{1}.zip' -f $nodeVersion, $architecture
    $nodeUrl = 'https://nodejs.org/dist/{0}/{1}' -f $nodeVersion, $nodeZipName
    $nodeZip = Join-Path $downloadRoot $nodeZipName
    Save-Download -Uri $nodeUrl -Destination $nodeZip
    $nodeVersionDir = Join-Path $root ('Node\' + $nodeVersion)
    if (-not (Test-Path (Join-Path $nodeVersionDir 'node.exe'))) {
        New-Item -ItemType Directory -Force -Path $nodeVersionDir | Out-Null
        Expand-Archive -LiteralPath $nodeZip -DestinationPath $downloadRoot -Force
        $extracted = Join-Path $downloadRoot ('node-{0}-win-{1}' -f $nodeVersion, $architecture)
        if (-not (Test-Path (Join-Path $extracted 'node.exe'))) { throw 'Node.js archive did not contain node.exe.' }
        Copy-Item -Path (Join-Path $extracted '*') -Destination $nodeVersionDir -Recurse -Force
    }
    $nodeCurrent = Join-Path $root 'Node\current'
    if (Test-Path $nodeCurrent) { & $env:ComSpec /d /c ('rmdir "' + $nodeCurrent + '"') | Out-Null; if (Test-Path $nodeCurrent) { throw 'Could not replace the managed Node.js current junction.' } }
    New-Item -ItemType Junction -Path $nodeCurrent -Target $nodeVersionDir | Out-Null
    Write-Log "Node.js $nodeVersion installed from the official portable archive."

    # Python: discover the newest Python 3.13 x64 installer from python.org.
    Write-Log 'Resolving latest Python 3.13 x64 installer from python.org.'
    $pythonPage = Invoke-WebRequest -UseBasicParsing -Uri 'https://www.python.org/downloads/windows/'
    $pythonMatches = [regex]::Matches($pythonPage.Content, '/ftp/python/(3\.13\.\d+)/python-\1-amd64\.exe')
    if ($pythonMatches.Count -eq 0) { throw 'Could not find a Python 3.13 x64 installer on python.org.' }
    $pythonVersion = $pythonMatches[0].Groups[1].Value
    $pythonUrl = 'https://www.python.org' + $pythonMatches[0].Value
    $pythonInstaller = Join-Path $downloadRoot ('python-' + $pythonVersion + '-amd64.exe')
    Save-Download -Uri $pythonUrl -Destination $pythonInstaller
    $pythonTarget = Join-Path $env:LOCALAPPDATA 'Programs\Python\Python313'
    Write-Log "Installing/upgrading Python $pythonVersion for the current user."
    $pythonArgs = '/quiet InstallAllUsers=0 PrependPath=0 Include_launcher=1 Include_test=0 TargetDir="{0}"' -f $pythonTarget
    $pythonProcess = Start-Process -FilePath $pythonInstaller -ArgumentList $pythonArgs -Wait -PassThru
    if ($pythonProcess.ExitCode -notin @(0, 3010)) { throw "Python installer failed with exit code $($pythonProcess.ExitCode)." }
    Write-Log "Python $pythonVersion installation completed."

    # FFmpeg: latest BtbN GPL release asset from GitHub Releases.
    Write-Log 'Resolving latest FFmpeg Windows GPL release from BtbN GitHub Releases.'
    $headers = @{ 'User-Agent' = 'Flash-DevTools-Installer' }
    $release = Invoke-RestMethod -Headers $headers -Uri 'https://api.github.com/repos/BtbN/FFmpeg-Builds/releases/latest'
    $asset = $release.assets | Where-Object { $_.name -match 'win64-gpl\.zip$' -and $_.name -notmatch 'shared' } | Select-Object -First 1
    if (-not $asset) { throw 'No standard Windows x64 GPL FFmpeg ZIP asset was found in the latest release.' }
    $ffmpegZip = Join-Path $downloadRoot $asset.name
    Save-Download -Uri $asset.browser_download_url -Destination $ffmpegZip
    $ffmpegRoot = Join-Path $root 'FFmpeg'
    $ffmpegStage = Join-Path $downloadRoot 'FFmpeg-Extract'
    if (Test-Path $ffmpegStage) { Remove-Item -LiteralPath $ffmpegStage -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $ffmpegStage | Out-Null
    Expand-Archive -LiteralPath $ffmpegZip -DestinationPath $ffmpegStage -Force
    $ffmpegExe = Get-ChildItem -LiteralPath $ffmpegStage -Filter ffmpeg.exe -File -Recurse | Select-Object -First 1
    if (-not $ffmpegExe) { throw 'Downloaded FFmpeg archive did not contain ffmpeg.exe.' }
    $sourceBin = $ffmpegExe.Directory.FullName
    $ffmpegBin = Join-Path $ffmpegRoot 'bin'
    New-Item -ItemType Directory -Force -Path $ffmpegBin | Out-Null
    Copy-Item -Path (Join-Path $sourceBin '*') -Destination $ffmpegBin -Recurse -Force
    Write-Log "FFmpeg release $($release.tag_name) installed."

    # Persist user PATH without duplicates; no administrator rights required.
    $pathCandidates = @(
        $nodeCurrent,
        $ffmpegBin,
        $pythonTarget,
        (Join-Path $pythonTarget 'Scripts')
    )
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    $pathEntries = @($userPath -split ';' | Where-Object { $_ })
    foreach ($directory in $pathCandidates) {
        if ((Test-Path -LiteralPath $directory -PathType Container) -and
            -not ($pathEntries | Where-Object { $_.TrimEnd('\') -ieq $directory.TrimEnd('\') })) {
            $pathEntries += $directory
        }
    }
    [Environment]::SetEnvironmentVariable('Path', ($pathEntries -join ';'), 'User')
    $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $env:Path = (@($pathEntries) + @($machinePath -split ';' | Where-Object { $_ })) -join ';'

    foreach ($command in @('node', 'npm', 'ffmpeg', 'python')) {
        $resolved = Get-Command $command -ErrorAction SilentlyContinue | Select-Object -First 1
        if ($resolved) { Write-Log "$command => $($resolved.Source)" }
        else { Write-Log "WARNING: $command was not resolved in this process PATH." }
    }

    Write-Log 'Direct-download installation/update completed successfully.'
    exit 0
}
catch {
    Write-Log ('ERROR: ' + $_.Exception.Message)
    exit 1
}
