[CmdletBinding()]
param([string]$LogPath = (Join-Path $env:TEMP 'Flash-DevTools-Installer.log'))

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
$Root = Join-Path $env:LOCALAPPDATA 'Flash\DevTools'
$Cache = Join-Path $env:TEMP 'Flash-DevTools-Downloads'
$Bin = Join-Path $Root 'bin'
$script:PathEntries = New-Object System.Collections.Generic.List[string]
New-Item -ItemType Directory -Force -Path $Root,$Cache,$Bin | Out-Null
New-Item -ItemType File -Force -Path $LogPath | Out-Null

function Log([string]$Message,[string]$Level='INFO') {
    $line = '[{0}] [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$Level,$Message
    Write-Host $line
    Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
}
function RemoteText([string]$Url) {
    $headers = @{ 'User-Agent'='Flash-DevTools-Installer/2.1' }
    $lastError = $null
    Log "Requesting metadata: $Url"
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -Headers $headers -TimeoutSec 60
            if ($null -eq $response -or $null -eq $response.Content) { throw 'The server returned an empty response.' }
            return [string]$response.Content
        } catch {
            $lastError = $_.Exception.Message
            Log "Metadata request attempt $attempt/3 failed for $Url : $lastError" 'WARNING'
            if ($attempt -lt 3) { Start-Sleep -Seconds (2 * $attempt) }
        }
    }

    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        $temp = Join-Path $Cache ([guid]::NewGuid().ToString('N') + '.response')
        try {
            Log "Retrying metadata request with curl.exe: $Url" 'WARNING'
            & $curl.Source --fail --location --silent --show-error --retry 2 --retry-delay 2 --connect-timeout 20 --max-time 120 --user-agent 'Flash-DevTools-Installer/2.1' --output $temp $Url 2>&1 | ForEach-Object { Log ([string]$_) 'WARNING' }
            $curlExit = $LASTEXITCODE
            if ($curlExit -eq 0 -and (Test-Path -LiteralPath $temp -PathType Leaf)) {
                return [IO.File]::ReadAllText($temp)
            }
            Log "curl.exe metadata request failed with exit code $curlExit for $Url" 'WARNING'
        } finally {
            Remove-Item -LiteralPath $temp -Force -ErrorAction SilentlyContinue
        }
    }

    throw "Unable to retrieve metadata URL '$Url'. Invoke-WebRequest error: $lastError. Check DNS, proxy, firewall, TLS inspection, and internet access."
}
function DownloadRemoteFile([string]$Url,[string]$Destination) {
    $headers = @{ 'User-Agent'='Flash-DevTools-Installer/2.1' }
    $lastError = $null
    Log "Downloading: $Url"
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        try {
            Invoke-WebRequest -Uri $Url -OutFile $Destination -UseBasicParsing -Headers $headers -TimeoutSec 900
            if (Test-Path -LiteralPath $Destination -PathType Leaf) { return }
            throw 'Download completed without creating the destination file.'
        } catch {
            $lastError = $_.Exception.Message
            Log "Download attempt $attempt/3 failed for $Url : $lastError" 'WARNING'
            Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
            if ($attempt -lt 3) { Start-Sleep -Seconds (2 * $attempt) }
        }
    }

    $curl = Get-Command curl.exe -ErrorAction SilentlyContinue
    if ($curl) {
        Log "Retrying file download with curl.exe: $Url" 'WARNING'
        & $curl.Source --fail --location --silent --show-error --retry 3 --retry-delay 2 --connect-timeout 20 --max-time 1800 --user-agent 'Flash-DevTools-Installer/2.1' --output $Destination $Url 2>&1 | ForEach-Object { Log ([string]$_) 'WARNING' }
        $curlExit = $LASTEXITCODE
        if ($curlExit -eq 0 -and (Test-Path -LiteralPath $Destination -PathType Leaf)) { return }
        Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
        throw "curl.exe could not download '$Url' (exit $curlExit). Invoke-WebRequest error: $lastError"
    }
    throw "Unable to download '$Url'. Invoke-WebRequest error: $lastError. curl.exe is not available as a fallback."
}
function VerifyDownload([string]$Url,[string]$HashUrl,[string]$File) {
    $text = RemoteText $HashUrl
    $leaf = [IO.Path]::GetFileName($Url)
    if ($HashUrl -like '*SHASUMS256.txt') {
        $line = $text -split '\r?\n' | Where-Object { $_ -match [regex]::Escape($leaf) } | Select-Object -First 1
        if (-not $line) { throw "Checksum entry for $leaf not found in $HashUrl" }
        $m = [regex]::Match($line,'(?i)\b[0-9a-f]{64}\b')
    } else { $m = [regex]::Match($text,'(?i)\b[0-9a-f]{64}\b') }
    if (-not $m.Success) { throw "SHA-256 checksum unavailable for $leaf" }
    $expected = $m.Value.ToLowerInvariant()
    if ((Test-Path -LiteralPath $File) -and ((Get-FileHash $File -Algorithm SHA256).Hash.ToLowerInvariant() -eq $expected)) {
        Log "Using cached verified archive: $leaf"
        return
    }
    Remove-Item -LiteralPath $File -Force -ErrorAction SilentlyContinue
    DownloadRemoteFile $Url $File
    $actual = (Get-FileHash $File -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -ne $expected) {
        Remove-Item -LiteralPath $File -Force -ErrorAction SilentlyContinue
        throw "SHA-256 mismatch for $leaf. Expected $expected, got $actual"
    }
    Log "SHA-256 verified: $leaf"
}
function AddPath([string]$Path) {
    if ($Path -and (Test-Path -LiteralPath $Path -PathType Container) -and
        -not ($script:PathEntries | Where-Object { $_.TrimEnd('\') -ieq $Path.TrimEnd('\') })) {
        $script:PathEntries.Add($Path)
    }
}
function InstallNodeBuild([string]$Version,[string]$Channel,[string]$Base,[string]$Arch) {
    $name = "node-$Version-win-$Arch.zip"
    $url = "$Base/$Version/$name"
    $archive = Join-Path $Cache $name
    $dest = Join-Path (Join-Path $Root 'Node') (Join-Path $Channel $Version)
    if (-not (Test-Path (Join-Path $dest 'node.exe'))) {
        VerifyDownload $url "$Base/$Version/SHASUMS256.txt" $archive
        $stage = Join-Path $Cache ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force -Path $stage | Out-Null
        try {
            Expand-Archive -LiteralPath $archive -DestinationPath $stage -Force
            $source = Get-ChildItem $stage -Directory | Select-Object -First 1
            if (-not $source) { throw "Invalid Node.js archive: $name" }
            New-Item -ItemType Directory -Force -Path (Split-Path $dest -Parent) | Out-Null
            if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
            Move-Item $source.FullName $dest
        } finally { Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue }
    }
    $exe = Join-Path $dest 'node.exe'
    if (-not (Test-Path $exe)) { throw "node.exe missing after extraction: $exe" }
    $v = (& $exe --version 2>&1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or -not $v) { throw "Node.js verification failed: $exe" }
    Log "Node.js $Channel verified: $v"
    AddPath $dest
    return $dest
}
function InstallNode {
    Log 'STEP 1/3: Resolving official Node.js LTS and development releases.'
    if (-not [Environment]::Is64BitOperatingSystem) { throw '64-bit Windows is required.' }
    $arch = if ($env:PROCESSOR_ARCHITECTURE -match 'ARM64' -or $env:PROCESSOR_ARCHITEW6432 -match 'ARM64') { 'arm64' } else { 'x64' }
    $releases = ConvertFrom-Json (RemoteText 'https://nodejs.org/dist/index.json')
    $lts = $releases | Where-Object { $_.lts -and $_.files -contains "win-$arch-zip" } | Select-Object -First 1
    if (-not $lts) { throw "Latest Node.js LTS archive not found for $arch." }
    $dev = $releases | Where-Object { $_.version -match '-(alpha|beta|rc)\.' -and $_.files -contains "win-$arch-zip" } | Select-Object -First 1
    $devBase = 'https://nodejs.org/dist'
    if (-not $dev) {
        $nightlies = ConvertFrom-Json (RemoteText 'https://nodejs.org/download/nightly/index.json')
        $dev = $nightlies | Where-Object { $_.files -contains "win-$arch-zip" } | Select-Object -First 1
        $devBase = 'https://nodejs.org/download/nightly'
    }
    if (-not $dev) { throw "Node.js pre-release/nightly archive not found for $arch." }
    $script:NodeStable = InstallNodeBuild $lts.version 'LTS' 'https://nodejs.org/dist' $arch
    $script:NodeDev = InstallNodeBuild $dev.version 'Development' $devBase $arch
}
function InstallFFmpeg([string]$Channel,[string]$Name,[bool]$Zip,[string]$VersionUrl) {
    $base = 'https://www.gyan.dev/ffmpeg/builds'
    $url = "$base/$Name"
    $archive = Join-Path $Cache $Name
    $version = (RemoteText $VersionUrl).Trim()
    if (-not $version) { throw "Could not resolve FFmpeg $Channel version from $VersionUrl" }
    $version = $version -replace '[^a-zA-Z0-9._-]','_'
    $dest = Join-Path (Join-Path (Join-Path $Root 'FFmpeg') $Channel) $version
    VerifyDownload $url "$url.sha256" $archive
    if (-not (Test-Path (Join-Path $dest 'ffmpeg.exe'))) {
        $stage = Join-Path $Cache ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force -Path $stage | Out-Null
        try {
            if ($Zip) { Expand-Archive -LiteralPath $archive -DestinationPath $stage -Force }
            else {
                $tar = Join-Path $env:SystemRoot 'System32\tar.exe'
                if (-not (Test-Path $tar)) { throw 'Windows tar.exe is required for the FFmpeg Git build.' }
                & $tar -xf $archive -C $stage
                if ($LASTEXITCODE -ne 0) { throw "tar.exe failed to extract $Name." }
            }
            $exe = Get-ChildItem $stage -Filter 'ffmpeg.exe' -File -Recurse | Select-Object -First 1
            if (-not $exe) { throw "ffmpeg.exe missing from $Name" }
            New-Item -ItemType Directory -Force -Path (Split-Path $dest -Parent) | Out-Null
            if (Test-Path $dest) { Remove-Item $dest -Recurse -Force }
            Move-Item $exe.Directory.FullName $dest
        } finally { Remove-Item $stage -Recurse -Force -ErrorAction SilentlyContinue }
    }
    $ff = Join-Path $dest 'ffmpeg.exe'
    if (-not (Test-Path $ff)) { throw "FFmpeg binary missing: $ff" }
    $v = (& $ff -version 2>&1 | Select-Object -First 1 | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or -not $v) { throw "FFmpeg verification failed: $ff" }
    Log "FFmpeg $Channel ($version) verified: $v"
    AddPath $dest
    return $dest
}
function InstallPython {
    Log 'STEP 3/3: Installing/updating Python stable and pre-release runtimes.'
    $manager = Get-Command pymanager.exe -ErrorAction SilentlyContinue
    if (-not $manager) {
        $winget = Get-Command winget.exe -ErrorAction SilentlyContinue
        if (-not $winget) { throw 'Install the official Python install manager from https://www.python.org/downloads/ and rerun; WinGet is unavailable.' }
        & $winget.Source install --id 9NQ7512CXL7T --exact --source msstore --silent --accept-package-agreements --accept-source-agreements --disable-interactivity
        if ($LASTEXITCODE -ne 0) { throw "WinGet failed to install Python install manager (exit $LASTEXITCODE)." }
        $manager = Get-Command pymanager.exe -ErrorAction SilentlyContinue
    }
    if (-not $manager) {
        $candidate = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\pymanager.exe'
        if (Test-Path $candidate) { $managerPath = $candidate }
        else { throw 'Python install manager installed, but pymanager.exe is not available. Open a new terminal and rerun.' }
    } else { $managerPath = $manager.Source }
    if (-not $managerPath) { $managerPath = $manager.Definition }

    & $managerPath install --update 3
    if ($LASTEXITCODE -ne 0) { throw "Python stable runtime install failed (exit $LASTEXITCODE)." }
    Log 'Python stable runtime installed/updated.'

    $devPage = RemoteText 'https://docs.python.org/dev/'
    $m = [regex]::Match($devPage,'(?i)Python\s+(\d+\.\d+)\.\d+(?:a|b|rc)\d*')
    if ($m.Success) {
        $tag = $m.Groups[1].Value
        & $managerPath install --update $tag
        if ($LASTEXITCODE -ne 0) { throw "Python development runtime $tag install failed (exit $LASTEXITCODE)." }
        $script:PythonDevTag = $tag
        Log "Python development runtime $tag installed/updated."
    } else { Log 'Could not identify the current CPython pre-release from docs.python.org/dev; stable Python is installed.' 'WARNING' }

    AddPath (Join-Path $env:LOCALAPPDATA 'Python\bin')
    $pyRoot = Join-Path $env:LOCALAPPDATA 'Python'
    if (Test-Path $pyRoot) {
        Get-ChildItem $pyRoot -Directory | Where-Object { $_.Name -match '^PythonCore' } | ForEach-Object {
            AddPath $_.FullName
            AddPath (Join-Path $_.FullName 'Scripts')
        }
    }
    $script:PythonManager = $managerPath
}
function WriteShim([string]$Name,[string[]]$Lines) {
    Set-Content -LiteralPath (Join-Path $Bin $Name) -Value $Lines -Encoding ASCII
}
function UpdateUserPath {
    $old = [Environment]::GetEnvironmentVariable('Path','User')
    $items = @($old -split ';' | Where-Object { $_ -and $_.Trim() })
    $prefix = $Root.TrimEnd('\') + '\'
    $items = @($items | Where-Object { -not $_.Trim().StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) })
    $ordered = New-Object System.Collections.Generic.List[string]
    foreach ($entry in @($Bin) + @($script:PathEntries) + @($items)) {
        if ($entry -and -not ($ordered | Where-Object { $_.TrimEnd('\') -ieq $entry.TrimEnd('\') })) { $ordered.Add($entry) }
    }
    [Environment]::SetEnvironmentVariable('Path',($ordered -join ';'),'User')
    $env:Path = ($ordered -join ';') + ';' + [Environment]::GetEnvironmentVariable('Path','Machine')
    Log 'User PATH updated. Stable tool directories are ordered before development directories.'
}

try {
    Log 'Starting Flash DevTools setup: stable + development. Network requests retry three times and fall back to curl.exe.'
    InstallNode
    Log 'STEP 2/3: Installing FFmpeg release and Git builds.'
    $script:FFmpegStable = InstallFFmpeg 'Release' 'ffmpeg-release-essentials.zip' $true 'https://www.gyan.dev/ffmpeg/builds/release-version'
    $script:FFmpegDev = InstallFFmpeg 'Git-Master' 'ffmpeg-git-essentials.7z' $false 'https://www.gyan.dev/ffmpeg/builds/git-version'
    InstallPython

    WriteShim 'node-dev.cmd' @('@echo off',('"' + $script:NodeDev + '\node.exe" %*'))
    WriteShim 'npm-dev.cmd' @('@echo off',('call "' + $script:NodeDev + '\npm.cmd" %*'))
    WriteShim 'ffmpeg-dev.cmd' @('@echo off',('"' + $script:FFmpegDev + '\ffmpeg.exe" %*'))
    WriteShim 'ffprobe-dev.cmd' @('@echo off',('"' + $script:FFmpegDev + '\ffprobe.exe" %*'))
    WriteShim 'python-stable.cmd' @('@echo off',('"' + $script:PythonManager + '" exec -V:3 %*'))
    if ($script:PythonDevTag) { WriteShim 'python-dev.cmd' @('@echo off',('"' + $script:PythonManager + '" exec -V:' + $script:PythonDevTag + ' %*')) }

    UpdateUserPath
    Log 'Completed. Stable: node, npm, ffmpeg, ffprobe, python. Development: node-dev, npm-dev, ffmpeg-dev, ffprobe-dev, python-dev.'
    exit 0
}
catch {
    Log $_.Exception.Message 'ERROR'
    Log 'Setup stopped. No existing global installations were uninstalled.' 'ERROR'
    exit 1
}
