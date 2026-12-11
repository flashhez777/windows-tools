@echo off
setlocal EnableExtensions DisableDelayedExpansion
title FLASH - Node.js and FFmpeg Installer 1.2.2
set "FLASH_INSTALLER=%~f0"
set "FLASH_PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if exist "%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe" set "FLASH_PS=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
set "FLASH_SCRIPT=%TEMP%\Flash-Node-FFmpeg-%RANDOM%-%RANDOM%.ps1"

rem Elevate this batch file through its registered Windows file association.
"%FLASH_PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$id=[Security.Principal.WindowsIdentity]::GetCurrent(); $p=New-Object Security.Principal.WindowsPrincipal($id); if($p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){exit 0}else{exit 1}"
if errorlevel 1 (
    echo [FLASH] Requesting administrator permissions...
    "%FLASH_PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath $env:FLASH_INSTALLER -Verb RunAs"
    if errorlevel 1 (
        echo [FLASH ERROR] Administrator elevation was cancelled or failed.
        pause
        exit /b 1
    )
    exit /b 0
)

rem Extract the embedded PowerShell payload into a uniquely named temporary file.
"%FLASH_PS%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $f=$env:FLASH_INSTALLER; $o=$env:FLASH_SCRIPT; $a=[IO.File]::ReadAllLines($f); $i=[Array]::IndexOf($a,'#<FLASH_POWERSHELL>'); if($i -lt 0 -or $i -ge ($a.Length-1)){throw 'Embedded installer payload is missing.'}; [IO.File]::WriteAllLines($o,$a[($i+1)..($a.Length-1)],([System.Text.UTF8Encoding]::new($false))); & (Join-Path $PSHOME 'powershell.exe') -NoLogo -NoProfile -ExecutionPolicy Bypass -File $o; $r=$LASTEXITCODE; Remove-Item -LiteralPath $o -Force -ErrorAction SilentlyContinue; exit $r"
set "INSTALL_EXIT=%ERRORLEVEL%"
echo.
if "%INSTALL_EXIT%"=="0" (
    echo [FLASH] Node.js and FFmpeg installation completed successfully.
) else (
    echo [FLASH ERROR] Installation failed. Read the diagnostic log printed above.
)
echo.
pause
exit /b %INSTALL_EXIT%

#<FLASH_POWERSHELL>
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

$scriptVersion = '1.2.2'
$logRoot = Join-Path $env:ProgramData 'FLASH\Logs'
$logFile = Join-Path $logRoot 'Node-FFmpeg-Installer.log'
$transcriptFile = Join-Path $logRoot 'Node-FFmpeg-Installer-Transcript.txt'
$transcriptStarted = $false
$workDir = $null
$stageRoot = $null
$backupRoot = $null
$oldFfmpegMoved = $false
$newFfmpegMoved = $false
$exitCode = 0

function Write-Step {
    param([Parameter(Mandatory = $true)][string]$Message)
    Write-Host "`n[FLASH] $Message" -ForegroundColor Cyan
}

function Write-FlashLog {
    param([Parameter(Mandatory = $true)][string]$Message)
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Message
    try { Add-Content -LiteralPath $logFile -Value $line -Encoding UTF8 } catch { }
}

function Normalize-PathEntry {
    param([AllowNull()][string]$Value)
    if ([string]::IsNullOrWhiteSpace($Value)) { return '' }
    $valueTrimmed = $Value.Trim().Trim('"')
    $expandedValue = [Environment]::ExpandEnvironmentVariables($valueTrimmed)
    try { return [IO.Path]::GetFullPath($expandedValue).TrimEnd('\') }
    catch { return $valueTrimmed.TrimEnd('\') }
}

function Set-RegistryPath {
    param(
        [Parameter(Mandatory = $true)][ValidateSet('Machine','User')][string]$Scope,
        [Parameter(Mandatory = $true)][string[]]$Entries
    )

    if ($Scope -eq 'Machine') {
        $hive = [Microsoft.Win32.RegistryHive]::LocalMachine
        $subKeyName = 'SYSTEM\CurrentControlSet\Control\Session Manager\Environment'
    } else {
        $hive = [Microsoft.Win32.RegistryHive]::CurrentUser
        $subKeyName = 'Environment'
    }

    $baseKey = [Microsoft.Win32.RegistryKey]::OpenBaseKey($hive, [Microsoft.Win32.RegistryView]::Registry64)
    try {
        $key = $baseKey.OpenSubKey($subKeyName, $true)
        if ($null -eq $key) { $key = $baseKey.CreateSubKey($subKeyName, $true) }
        if ($null -eq $key) { throw "Could not open the $Scope environment registry key." }
        try {
            $currentPath = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
            $kind = [Microsoft.Win32.RegistryValueKind]::String
            try { $kind = $key.GetValueKind('Path') } catch { }
            $wanted = @($Entries | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            $wantedNormalized = @($wanted | ForEach-Object { Normalize-PathEntry $_ })
            $remaining = @()
            foreach ($entry in ($currentPath -split ';')) {
                if ([string]::IsNullOrWhiteSpace($entry)) { continue }
                if ($wantedNormalized -contains (Normalize-PathEntry $entry)) { continue }
                $remaining += $entry.Trim()
            }
            $newPath = (@($wanted) + @($remaining)) -join ';'
            if ($newPath.Length -gt 30000) { throw "The $Scope PATH would exceed the safe Windows environment-variable length." }
            $key.SetValue('Path', $newPath, $kind)
        }
        finally { $key.Dispose() }
    }
    finally { $baseKey.Dispose() }
}

function Add-ProcessPathEntries {
    param([Parameter(Mandatory = $true)][string[]]$Entries)
    $wanted = @($Entries | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    $wantedNormalized = @($wanted | ForEach-Object { Normalize-PathEntry $_ })
    $remaining = @()
    foreach ($entry in ($env:Path -split ';')) {
        if ([string]::IsNullOrWhiteSpace($entry)) { continue }
        if ($wantedNormalized -contains (Normalize-PathEntry $entry)) { continue }
        $remaining += $entry.Trim()
    }
    $env:Path = (@($wanted) + @($remaining)) -join ';'
}

function Download-File {
    param(
        [Parameter(Mandatory = $true)][string]$Uri,
        [Parameter(Mandatory = $true)][string]$Destination,
        [int]$Attempts = 3
    )
    for ($attempt = 1; $attempt -le $Attempts; $attempt++) {
        try {
            Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
            Write-Host ("Downloading: {0} (attempt {1}/{2})" -f $Uri, $attempt, $Attempts) -ForegroundColor DarkGray
            Invoke-WebRequest -Uri $Uri -OutFile $Destination -UseBasicParsing -TimeoutSec 1800
            if (-not (Test-Path -LiteralPath $Destination -PathType Leaf)) { throw 'The download did not create its destination file.' }
            if ((Get-Item -LiteralPath $Destination).Length -le 0) { throw 'The downloaded file is empty.' }
            return
        }
        catch {
            $downloadError = $_.Exception.Message
            if ($attempt -ge $Attempts) { throw "Download failed after $Attempts attempts: $Uri. $downloadError" }
            Start-Sleep -Seconds (2 * $attempt)
        }
    }
}

function Get-Sha256FromText {
    param(
        [Parameter(Mandatory = $true)][string]$Text,
        [Parameter(Mandatory = $true)][string]$Label,
        [string]$ExpectedFileName = ''
    )

    # Node's manifest and Gyan's sidecar both publish a 64-character SHA-256
    # value followed optionally by the filename. Accept common sha256sum formats.
    $match = [regex]::Match($Text, '(?im)^\s*([0-9a-f]{64})(?:\s+[* ]?(.+?))?\s*$')
    if (-not $match.Success) {
        $match = [regex]::Match($Text, '(?i)\b([0-9a-f]{64})\b')
    }
    if (-not $match.Success) { throw "Could not read the SHA-256 checksum for $Label. The checksum response may be invalid or an HTML error page." }

    if (-not [string]::IsNullOrWhiteSpace($ExpectedFileName) -and $match.Groups.Count -gt 2 -and -not [string]::IsNullOrWhiteSpace($match.Groups[2].Value)) {
        $reportedName = $match.Groups[2].Value.Trim().Trim('"').TrimStart('*').Trim()
        $reportedLeaf = [IO.Path]::GetFileName($reportedName)
        if (-not [string]::Equals($reportedLeaf, $ExpectedFileName, [StringComparison]::OrdinalIgnoreCase)) {
            throw "The SHA-256 manifest for $Label refers to '$reportedLeaf', not '$ExpectedFileName'."
        }
    }

    return $match.Groups[1].Value.ToUpperInvariant()
}

function Invoke-CapturedProcess {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [string]$WorkingDirectory = '',
        [int]$TimeoutSeconds = 45
    )

    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $extension = [IO.Path]::GetExtension($FilePath)
    if ($extension -ieq '.cmd' -or $extension -ieq '.bat') {
        # Batch scripts must be started through cmd.exe when shell execution is disabled.
        $startInfo.FileName = $env:ComSpec
        $joinedArguments = [string]::Join(' ', $Arguments)
        $startInfo.Arguments = '/d /s /c ""' + $FilePath + '" ' + $joinedArguments + '"'
    } else {
        $startInfo.FileName = $FilePath
        $startInfo.Arguments = [string]::Join(' ', $Arguments)
    }

    if ([string]::IsNullOrWhiteSpace($WorkingDirectory)) { $WorkingDirectory = Split-Path -Parent $FilePath }
    $startInfo.WorkingDirectory = $WorkingDirectory
    $startInfo.UseShellExecute = $false
    $startInfo.CreateNoWindow = $true
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $true

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $startInfo
    try {
        if (-not $process.Start()) { throw "Windows could not start: $FilePath" }
        $stdoutTask = $process.StandardOutput.ReadToEndAsync()
        $stderrTask = $process.StandardError.ReadToEndAsync()
        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            try { $process.Kill() } catch { }
            throw "Process timed out after $TimeoutSeconds seconds: $FilePath"
        }
        $process.WaitForExit()
        $stdout = $stdoutTask.GetAwaiter().GetResult()
        $stderr = $stderrTask.GetAwaiter().GetResult()
        return [pscustomobject]@{
            ExitCode = $process.ExitCode
            StdOut = $stdout
            StdErr = $stderr
            Output = ($stdout + [Environment]::NewLine + $stderr).Trim()
        }
    }
    finally { $process.Dispose() }
}

function Test-ExecutableVersion {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [Parameter(Mandatory = $true)][string]$Label,
        [string]$WorkingDirectory = '',
        [int]$TimeoutSeconds = 120
    )
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) { throw "$Label was not found: $FilePath" }
    try {
        $result = Invoke-CapturedProcess -FilePath $FilePath -Arguments $Arguments -WorkingDirectory $WorkingDirectory -TimeoutSeconds $TimeoutSeconds
    }
    catch {
        $signature = 'unavailable'
        try { $signature = (Get-AuthenticodeSignature -FilePath $FilePath).Status.ToString() } catch { }
        throw "$Label could not be started. Path: $FilePath. Signature status: $signature. Details: $($_.Exception.Message)"
    }
    if ($result.ExitCode -ne 0) { throw "$Label returned exit code $($result.ExitCode). Path: $FilePath. Output: $($result.Output)" }
    if ([string]::IsNullOrWhiteSpace($result.Output)) { throw "$Label returned no version output. Path: $FilePath" }
    $firstLine = ($result.Output -split '\r?\n' | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -First 1)
    return $firstLine.Trim()
}

function Get-FFmpegArchiveLayout {
    param([Parameter(Mandatory = $true)][string]$ArchivePath)

    Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
    $archive = [System.IO.Compression.ZipFile]::OpenRead($ArchivePath)
    try {
        if ($archive.Entries.Count -lt 3) { throw 'The FFmpeg ZIP archive contains too few entries.' }
        if ($archive.Entries.Count -gt 20000) { throw 'The FFmpeg ZIP archive contains an unreasonable number of entries.' }

        [long]$expandedBytes = 0
        foreach ($entry in $archive.Entries) {
            $entryName = $entry.FullName.Replace('\', '/')
            if ([string]::IsNullOrWhiteSpace($entryName)) { continue }
            if ($entryName.StartsWith('/') -or $entryName -match '(^|/)\.\.(/|$)' -or $entryName -match '^[A-Za-z]:') {
                throw "The FFmpeg ZIP archive contains an unsafe entry path: $($entry.FullName)"
            }
            $expandedBytes += [long]$entry.Length
            if ($expandedBytes -gt [long]2147483648) { throw 'The FFmpeg ZIP archive expands beyond the 2 GiB safety limit.' }
        }

        $ffmpegEntries = @($archive.Entries | Where-Object { $_.FullName.Replace('\', '/') -match '(?i)(?:^|/)bin/ffmpeg\.exe$' })
        if ($ffmpegEntries.Count -ne 1) { throw "Expected exactly one bin/ffmpeg.exe in the FFmpeg archive; found $($ffmpegEntries.Count)." }

        $ffmpegEntryName = $ffmpegEntries[0].FullName.Replace('\', '/')
        $lastSlash = $ffmpegEntryName.LastIndexOf('/')
        if ($lastSlash -lt 1) { throw 'The FFmpeg archive has an invalid binary directory layout.' }
        $binaryDirectory = $ffmpegEntryName.Substring(0, $lastSlash)

        foreach ($binary in @('ffmpeg.exe', 'ffprobe.exe', 'ffplay.exe')) {
            $wantedName = ($binaryDirectory + '/' + $binary).ToLowerInvariant()
            $matchingEntries = @($archive.Entries | Where-Object { $_.FullName.Replace('\', '/').ToLowerInvariant() -eq $wantedName })
            if ($matchingEntries.Count -ne 1) { throw "The FFmpeg archive is missing a unique $binary beside ffmpeg.exe." }
            if ([long]$matchingEntries[0].Length -lt 100000) { throw "$binary in the FFmpeg archive is unexpectedly small." }
        }

        return $binaryDirectory
    }
    finally { $archive.Dispose() }
}

function Test-FFmpegFunctional {
    param(
        [Parameter(Mandatory = $true)][string]$FFmpegPath,
        [Parameter(Mandatory = $true)][string]$FFprobePath,
        [Parameter(Mandatory = $true)][string]$WorkingDirectory,
        [string]$Label = 'FFmpeg'
    )

    $testFileName = 'flash-ffmpeg-smoke-test.nut'
    $testFilePath = Join-Path $WorkingDirectory $testFileName
    Remove-Item -LiteralPath $testFilePath -Force -ErrorAction SilentlyContinue

    try {
        # Exercise the filter graph, video encoder, muxer, output file creation,
        # and FFprobe demuxing rather than relying only on -version returning 0.
        $encode = Invoke-CapturedProcess -FilePath $FFmpegPath -WorkingDirectory $WorkingDirectory -TimeoutSeconds 120 -Arguments @(
            '-hide_banner', '-loglevel', 'error', '-f', 'lavfi', '-i',
            'color=c=black:s=32x32:d=0.1', '-frames:v', '1', '-an',
            '-threads', '1', '-c:v', 'mpeg4', '-pix_fmt', 'yuv420p',
            '-f', 'nut', '-y', $testFileName
        )
        if ($encode.ExitCode -ne 0) {
            throw "$Label encode smoke test failed with exit code $($encode.ExitCode). Output: $($encode.Output)"
        }
        if (-not (Test-Path -LiteralPath $testFilePath -PathType Leaf)) { throw "$Label did not create its smoke-test output file." }
        if ((Get-Item -LiteralPath $testFilePath).Length -lt 128) { throw "$Label created an unexpectedly small smoke-test output file." }

        $probe = Invoke-CapturedProcess -FilePath $FFprobePath -WorkingDirectory $WorkingDirectory -TimeoutSeconds 60 -Arguments @(
            '-v', 'error', '-show_entries', 'format=format_name',
            '-of', 'default=noprint_wrappers=1:nokey=1', $testFileName
        )
        if ($probe.ExitCode -ne 0 -or [string]::IsNullOrWhiteSpace($probe.Output)) {
            throw "$Label FFprobe smoke test failed with exit code $($probe.ExitCode). Output: $($probe.Output)"
        }
        if ($probe.Output -notmatch '(?i)\bnut\b') { throw "$Label FFprobe did not identify the generated NUT test container. Output: $($probe.Output)" }
    }
    finally { Remove-Item -LiteralPath $testFilePath -Force -ErrorAction SilentlyContinue }
}

function Broadcast-EnvironmentChange {
    if (-not ('FlashEnvironmentBroadcast122' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class FlashEnvironmentBroadcast122 {
    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Auto)]
    public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out IntPtr lpdwResult);
}
'@
    }
    $result = [IntPtr]::Zero
    [void][FlashEnvironmentBroadcast122]::SendMessageTimeout([IntPtr]0xffff, 0x001A, [UIntPtr]::Zero, 'Environment', 0x0002, 5000, [ref]$result)
}

try {
    New-Item -ItemType Directory -Path $logRoot -Force | Out-Null
    try { Start-Transcript -Path $transcriptFile -Append -Force | Out-Null; $transcriptStarted = $true } catch { }
    "`r`n===== FLASH Node.js + FFmpeg Installer $scriptVersion : $(Get-Date -Format o) =====" | Add-Content -LiteralPath $logFile -Encoding UTF8
    Write-Host "[FLASH] Installer build: $scriptVersion" -ForegroundColor DarkCyan
    Write-FlashLog "Installer build $scriptVersion started."

    Write-Step 'Checking Windows, architecture, and administrator permissions...'
    if (-not [Environment]::Is64BitOperatingSystem) { throw 'This installer requires 64-bit Windows.' }
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Administrator permissions are required. Run the BAT file and approve the UAC prompt.' }
    $osInfo = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    if ([version]$osInfo.Version -lt [version]'10.0') { throw 'The selected FFmpeg Windows build requires Windows 10 or later.' }
    $processorArchitecture = [int](Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop | Select-Object -First 1 -ExpandProperty Architecture)
    switch ($processorArchitecture) {
        9  { $nodeMsiArchitecture = 'x64';   $nodeAssetArchitecture = 'win-x64' }
        12 { $nodeMsiArchitecture = 'arm64'; $nodeAssetArchitecture = 'win-arm64' }
        default { throw "Unsupported Windows processor architecture code: $processorArchitecture" }
    }
    Write-Host "Windows architecture: $nodeMsiArchitecture"

    $programFiles = [Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFiles)
    if ([string]::IsNullOrWhiteSpace($programFiles)) { $programFiles = $env:ProgramFiles }
    $nodeInstallDir = Join-Path $programFiles 'nodejs'
    $ffmpegRoot = Join-Path $programFiles 'FFmpeg'
    $ffmpegBin = Join-Path $ffmpegRoot 'bin'
    $npmGlobalBin = Join-Path $env:APPDATA 'npm'
    New-Item -ItemType Directory -Path $npmGlobalBin -Force | Out-Null

    $workDir = Join-Path $env:TEMP ('Flash-Node-FFmpeg-' + [Guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $workDir -Force | Out-Null

    Write-Step 'Discovering the latest stable Node.js LTS MSI...'
    $nodeIndex = Invoke-RestMethod -Uri 'https://nodejs.org/dist/index.json' -UseBasicParsing -TimeoutSec 120
    $nodeAsset = $nodeAssetArchitecture + '-msi'
    $nodeRelease = $nodeIndex | Where-Object { $_.lts -and ($_.files -contains $nodeAsset) } | Select-Object -First 1
    if ($null -eq $nodeRelease) { throw "No current Node.js LTS MSI was found for $nodeMsiArchitecture." }

    $nodeVersion = [string]$nodeRelease.version
    $nodeMsiName = "node-$nodeVersion-$nodeMsiArchitecture.msi"
    $nodeBaseUrl = "https://nodejs.org/dist/$nodeVersion"
    $nodeMsiPath = Join-Path $workDir $nodeMsiName
    $nodeSumsPath = Join-Path $workDir 'Node-SHASUMS256.txt'
    Write-Host "Latest Node.js LTS: $nodeVersion ($nodeMsiArchitecture)"
    Download-File -Uri "$nodeBaseUrl/$nodeMsiName" -Destination $nodeMsiPath
    Download-File -Uri "$nodeBaseUrl/SHASUMS256.txt" -Destination $nodeSumsPath
    if ((Get-Item -LiteralPath $nodeMsiPath).Length -lt 1000000) { throw 'The Node.js MSI download is unexpectedly small.' }

    $nodeSumLine = [IO.File]::ReadAllLines($nodeSumsPath) | Where-Object { $_ -match ([regex]::Escape($nodeMsiName) + '$') } | Select-Object -First 1
    if ([string]::IsNullOrWhiteSpace($nodeSumLine)) { throw "The official Node.js SHA-256 manifest does not contain $nodeMsiName." }
    $nodeHash = Get-Sha256FromText -Text $nodeSumLine -Label 'Node.js MSI' -ExpectedFileName $nodeMsiName
    $nodeActualHash = (Get-FileHash -LiteralPath $nodeMsiPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($nodeActualHash -ne $nodeHash) { throw 'Node.js MSI SHA-256 verification failed. Installation stopped.' }
    Write-Host 'Node.js MSI SHA-256: verified.' -ForegroundColor Green

    $msiLog = Join-Path $logRoot 'Node.js-MSI.log'
    $msiExitCode = 0
    $nodeAlreadyCurrent = $false
    $installedNodeExe = Join-Path $nodeInstallDir 'node.exe'
    $installedNpmCmd = Join-Path $nodeInstallDir 'npm.cmd'
    if ((Test-Path -LiteralPath $installedNodeExe -PathType Leaf) -and (Test-Path -LiteralPath $installedNpmCmd -PathType Leaf)) {
        try {
            $installedNodeVersion = Test-ExecutableVersion -FilePath $installedNodeExe -Arguments @('--version') -Label 'Existing Node.js'
            $installedNpmVersion = Test-ExecutableVersion -FilePath $installedNpmCmd -Arguments @('--version') -Label 'Existing npm' -WorkingDirectory $nodeInstallDir
            if ($installedNodeVersion -eq $nodeVersion) {
                $nodeAlreadyCurrent = $true
                Write-Host "Node.js $installedNodeVersion and npm $installedNpmVersion are already installed; skipping MSI repair." -ForegroundColor Green
            }
        }
        catch { Write-Warning "Existing Node.js installation needs repair/update: $($_.Exception.Message)" }
    }

    if (-not $nodeAlreadyCurrent) {
        Write-Step "Installing Node.js $nodeVersion silently..."
        $msiArgs = '/i "' + $nodeMsiPath + '" /qn /norestart ALLUSERS=1 ADDLOCAL=ALL /L*v "' + $msiLog + '"'
        $msi = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') -ArgumentList $msiArgs -Wait -PassThru
        $msiExitCode = $msi.ExitCode
        if ($msiExitCode -notin @(0,3010)) { throw "Node.js MSI installation failed with exit code $msiExitCode. See $msiLog" }
        if (-not (Test-Path -LiteralPath $installedNodeExe -PathType Leaf)) { throw "Node.js MSI completed but node.exe was not found in $nodeInstallDir. See $msiLog" }
        if ($msiExitCode -eq 3010) { Write-Warning 'Windows Installer requested a restart to complete the Node.js update.' }
    }

    Write-Step 'Checking the latest stable FFmpeg release...'
    $ffmpegReleaseVersion = ''
    try {
        $ffmpegReleaseVersion = ([string](Invoke-RestMethod -Uri 'https://www.gyan.dev/ffmpeg/builds/release-version' -UseBasicParsing -TimeoutSec 120)).Trim()
        if ($ffmpegReleaseVersion -notmatch '^\d+(?:\.\d+){1,2}$') {
            throw "The FFmpeg release metadata returned an invalid version string: '$ffmpegReleaseVersion'"
        }
    }
    catch {
        Write-Warning "Could not validate FFmpeg release metadata; the official latest-release archive URL will be used. $($_.Exception.Message)"
        $ffmpegReleaseVersion = ''
    }
    if (-not [string]::IsNullOrWhiteSpace($ffmpegReleaseVersion)) { Write-Host "Latest FFmpeg stable release: $ffmpegReleaseVersion" }

    # Gyan's Windows packages are 64-bit x86 builds. Windows 11 on ARM can run
    # them through x64 emulation; Windows 10 on ARM cannot provide that guarantee.
    if ($processorArchitecture -eq 12 -and [int]$osInfo.BuildNumber -lt 22000) {
        throw 'The selected Gyan FFmpeg package is x64. On ARM64, this installer requires Windows 11 (build 22000 or newer) for x64 emulation.'
    }

    Write-Step 'Downloading the latest stable FFmpeg Essentials build...'
    $ffmpegZipName = 'ffmpeg-release-essentials.zip'
    $ffmpegUrl = 'https://www.gyan.dev/ffmpeg/builds/' + $ffmpegZipName
    $ffmpegZipPath = Join-Path $workDir $ffmpegZipName
    $ffmpegHashPath = Join-Path $workDir 'FFmpeg-SHA256.txt'
    Download-File -Uri $ffmpegUrl -Destination $ffmpegZipPath
    Download-File -Uri ($ffmpegUrl + '.sha256') -Destination $ffmpegHashPath

    $ffmpegArchiveInfo = Get-Item -LiteralPath $ffmpegZipPath
    if ($ffmpegArchiveInfo.Length -lt 20000000) {
        throw "The FFmpeg ZIP archive is unexpectedly small ($($ffmpegArchiveInfo.Length) bytes). The download may be an HTML error page or an incomplete transfer."
    }
    $ffmpegHash = Get-Sha256FromText -Text ([IO.File]::ReadAllText($ffmpegHashPath)) -Label 'FFmpeg archive' -ExpectedFileName $ffmpegZipName
    $ffmpegActualHash = (Get-FileHash -LiteralPath $ffmpegZipPath -Algorithm SHA256).Hash.ToUpperInvariant()
    if ($ffmpegActualHash -ne $ffmpegHash) {
        throw "FFmpeg archive SHA-256 verification failed. Expected $ffmpegHash; received $ffmpegActualHash. Installation stopped."
    }
    Write-Host 'FFmpeg archive SHA-256: verified.' -ForegroundColor Green

    Write-Step 'Inspecting and extracting the FFmpeg archive...'
    $ffmpegBinaryDirectory = Get-FFmpegArchiveLayout -ArchivePath $ffmpegZipPath
    $extractDir = Join-Path $workDir 'FFmpeg-Extracted'
    New-Item -ItemType Directory -Path $extractDir -Force | Out-Null
    try {
        Expand-Archive -LiteralPath $ffmpegZipPath -DestinationPath $extractDir -Force -ErrorAction Stop
    }
    catch {
        throw "FFmpeg ZIP extraction failed. Check the archive and temporary disk space. Details: $($_.Exception.Message)"
    }

    $sourceBin = Join-Path $extractDir ($ffmpegBinaryDirectory -replace '/', '\')
    if (-not (Test-Path -LiteralPath $sourceBin -PathType Container)) { throw "The FFmpeg archive extracted without the expected bin directory: $sourceBin" }
    foreach ($binary in @('ffmpeg.exe','ffprobe.exe','ffplay.exe')) {
        $sourceBinary = Join-Path $sourceBin $binary
        if (-not (Test-Path -LiteralPath $sourceBinary -PathType Leaf)) { throw "The extracted FFmpeg archive is missing $binary at $sourceBinary." }
        if ((Get-Item -LiteralPath $sourceBinary).Length -lt 100000) { throw "$binary is unexpectedly small; refusing to install it." }
    }

    Write-Step 'Running FFmpeg, FFprobe, and FFplay executable checks...'
    $sourceFfmpegVersion = Test-ExecutableVersion -FilePath (Join-Path $sourceBin 'ffmpeg.exe') -Arguments @('-hide_banner','-version') -Label 'Downloaded FFmpeg' -WorkingDirectory $sourceBin
    $sourceFfprobeVersion = Test-ExecutableVersion -FilePath (Join-Path $sourceBin 'ffprobe.exe') -Arguments @('-hide_banner','-version') -Label 'Downloaded FFprobe' -WorkingDirectory $sourceBin
    $sourceFfplayVersion = Test-ExecutableVersion -FilePath (Join-Path $sourceBin 'ffplay.exe') -Arguments @('-hide_banner','-version') -Label 'Downloaded FFplay' -WorkingDirectory $sourceBin

    if (-not [string]::IsNullOrWhiteSpace($ffmpegReleaseVersion)) {
        $versionMatch = [regex]::Match($sourceFfmpegVersion, '^ffmpeg version\s+(\d+(?:\.\d+){1,2})', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
        if (-not $versionMatch.Success -or $versionMatch.Groups[1].Value -ne $ffmpegReleaseVersion) {
            throw "Downloaded FFmpeg version does not match the official release metadata. Expected $ffmpegReleaseVersion; got: $sourceFfmpegVersion"
        }
    }
    Write-Host "Downloaded FFmpeg: $sourceFfmpegVersion" -ForegroundColor DarkGray
    Write-Host "Downloaded FFprobe: $sourceFfprobeVersion" -ForegroundColor DarkGray
    Write-Host "Downloaded FFplay: $sourceFfplayVersion" -ForegroundColor DarkGray

    Write-Step 'Staging FFmpeg without overwriting the existing installation...'
    $stageRoot = Join-Path $programFiles ('FFmpeg.__FlashStage.' + [Guid]::NewGuid().ToString('N'))
    $stageBin = Join-Path $stageRoot 'bin'
    New-Item -ItemType Directory -Path $stageBin -Force | Out-Null
    Get-ChildItem -LiteralPath $sourceBin -Force | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination $stageBin -Recurse -Force
    }
    foreach ($binary in @('ffmpeg.exe','ffprobe.exe','ffplay.exe')) {
        if (-not (Test-Path -LiteralPath (Join-Path $stageBin $binary) -PathType Leaf)) { throw "Staged FFmpeg is missing $binary." }
    }
    [void](Test-ExecutableVersion -FilePath (Join-Path $stageBin 'ffmpeg.exe') -Arguments @('-hide_banner','-version') -Label 'Staged FFmpeg' -WorkingDirectory $stageBin)
    [void](Test-ExecutableVersion -FilePath (Join-Path $stageBin 'ffprobe.exe') -Arguments @('-hide_banner','-version') -Label 'Staged FFprobe' -WorkingDirectory $stageBin)
    [void](Test-ExecutableVersion -FilePath (Join-Path $stageBin 'ffplay.exe') -Arguments @('-hide_banner','-version') -Label 'Staged FFplay' -WorkingDirectory $stageBin)
    Test-FFmpegFunctional -FFmpegPath (Join-Path $stageBin 'ffmpeg.exe') -FFprobePath (Join-Path $stageBin 'ffprobe.exe') -WorkingDirectory $workDir -Label 'Staged FFmpeg'
    Write-Host 'FFmpeg encode/decode smoke test: passed.' -ForegroundColor Green

    Write-Step 'Installing the tested FFmpeg folder...'
    if (Test-Path -LiteralPath $ffmpegRoot) {
        $backupRoot = Join-Path $programFiles ('FFmpeg.__FlashBackup.' + [Guid]::NewGuid().ToString('N'))
        Move-Item -LiteralPath $ffmpegRoot -Destination $backupRoot -ErrorAction Stop
        $oldFfmpegMoved = $true
    }
    try {
        Move-Item -LiteralPath $stageRoot -Destination $ffmpegRoot -ErrorAction Stop
        $newFfmpegMoved = $true
        $stageRoot = $null
    }
    catch {
        if ($oldFfmpegMoved -and (Test-Path -LiteralPath $backupRoot) -and -not (Test-Path -LiteralPath $ffmpegRoot)) {
            Move-Item -LiteralPath $backupRoot -Destination $ffmpegRoot -ErrorAction SilentlyContinue
            $oldFfmpegMoved = $false
        }
        throw
    }

    Write-Step 'Persisting System PATH and User PATH entries...'
    Set-RegistryPath -Scope Machine -Entries @($nodeInstallDir,$ffmpegBin)
    Set-RegistryPath -Scope User -Entries @($npmGlobalBin)
    Add-ProcessPathEntries -Entries @($nodeInstallDir,$ffmpegBin,$npmGlobalBin)
    try { Broadcast-EnvironmentChange }
    catch { Write-Warning "PATH was saved, but Windows notification failed: $($_.Exception.Message)" }

    Write-Step 'Verifying Node.js, npm, FFmpeg, FFprobe, and FFplay...'
    $nodeVersionOutput = Test-ExecutableVersion -FilePath (Join-Path $nodeInstallDir 'node.exe') -Arguments @('--version') -Label 'Node.js'
    if ($nodeVersionOutput -ne $nodeVersion) { throw "Node.js version verification mismatch. Expected $nodeVersion; got $nodeVersionOutput" }
    $npmVersionOutput = Test-ExecutableVersion -FilePath (Join-Path $nodeInstallDir 'npm.cmd') -Arguments @('--version') -Label 'npm' -WorkingDirectory $nodeInstallDir
    $ffmpegVersionOutput = Test-ExecutableVersion -FilePath (Join-Path $ffmpegBin 'ffmpeg.exe') -Arguments @('-hide_banner','-version') -Label 'FFmpeg' -WorkingDirectory $ffmpegBin
    $ffprobeVersionOutput = Test-ExecutableVersion -FilePath (Join-Path $ffmpegBin 'ffprobe.exe') -Arguments @('-hide_banner','-version') -Label 'FFprobe' -WorkingDirectory $ffmpegBin
    $ffplayVersionOutput = Test-ExecutableVersion -FilePath (Join-Path $ffmpegBin 'ffplay.exe') -Arguments @('-hide_banner','-version') -Label 'FFplay' -WorkingDirectory $ffmpegBin
    Test-FFmpegFunctional -FFmpegPath (Join-Path $ffmpegBin 'ffmpeg.exe') -FFprobePath (Join-Path $ffmpegBin 'ffprobe.exe') -WorkingDirectory $workDir -Label 'Installed FFmpeg'
    Write-Host 'Installed FFmpeg encode/probe smoke test: passed.' -ForegroundColor Green

    foreach ($commandName in @('node.exe','npm.cmd','ffmpeg.exe','ffprobe.exe','ffplay.exe')) {
        $command = Get-Command $commandName -ErrorAction Stop | Select-Object -First 1
        Write-Host ("{0} -> {1}" -f $commandName, $command.Source) -ForegroundColor DarkGray
    }

    if ($oldFfmpegMoved -and (Test-Path -LiteralPath $backupRoot)) { Write-Host "Previous FFmpeg backup: $backupRoot" -ForegroundColor Yellow }
    Write-Host ''
    Write-Host 'INSTALLATION AND VERIFICATION COMPLETED' -ForegroundColor Green
    Write-Host "Node.js : $nodeVersionOutput"
    Write-Host "npm     : $npmVersionOutput"
    Write-Host "FFmpeg  : $ffmpegVersionOutput"
    Write-Host "FFprobe : $ffprobeVersionOutput"
    Write-Host "FFplay  : $ffplayVersionOutput"
    Write-Host "System PATH: $nodeInstallDir; $ffmpegBin"
    Write-Host "User PATH  : $npmGlobalBin"
    Write-Host "Log        : $logFile"
    if ($msiExitCode -eq 3010) { Write-Host 'Restart Windows to finish the Node.js MSI update.' -ForegroundColor Yellow }
    Write-Host 'Open a NEW terminal to use the updated PATH.' -ForegroundColor Yellow
    Write-FlashLog 'Installation, all five command verifications, and FFmpeg encode/probe smoke tests completed successfully.'
}
catch {
    $exitCode = 1
    $errorText = $_ | Out-String
    Write-Host "`n[FLASH ERROR] $($_.Exception.Message)" -ForegroundColor Red
    Write-FlashLog "ERROR: $errorText"
    Write-Host "Diagnostic log: $logFile" -ForegroundColor Yellow
    if ($null -ne $workDir -and (Test-Path -LiteralPath $workDir)) { Write-Host "Temporary diagnostic files: $workDir" -ForegroundColor Yellow }
    if ($newFfmpegMoved -and $oldFfmpegMoved -and (Test-Path -LiteralPath $ffmpegRoot)) {
        try { Remove-Item -LiteralPath $ffmpegRoot -Recurse -Force -ErrorAction Stop }
        catch { Write-Warning "Could not remove failed FFmpeg folder: $($_.Exception.Message)" }
    }
    elseif ($newFfmpegMoved -and -not $oldFfmpegMoved) {
        Write-Warning 'The new FFmpeg folder passed staging tests and has been left in place; no previous FFmpeg folder existed to restore.'
    }
    if ($oldFfmpegMoved -and $null -ne $backupRoot -and (Test-Path -LiteralPath $backupRoot) -and -not (Test-Path -LiteralPath $ffmpegRoot)) {
        try { Move-Item -LiteralPath $backupRoot -Destination $ffmpegRoot -ErrorAction Stop; Write-Warning 'Previous FFmpeg installation was restored.' }
        catch { Write-Warning "Automatic FFmpeg rollback failed. Previous installation remains at: $backupRoot" }
    }
}
finally {
    if ($transcriptStarted) { try { Stop-Transcript | Out-Null } catch { } }
    if ($null -ne $stageRoot -and (Test-Path -LiteralPath $stageRoot)) {
        Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
    if ($null -ne $workDir -and $exitCode -eq 0) {
        Remove-Item -LiteralPath $workDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

exit $exitCode
