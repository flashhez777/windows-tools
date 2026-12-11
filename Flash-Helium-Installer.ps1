#requires -Version 5.1
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$workDirectory = $null
$exitCode = 0

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host '  FLASH - HELIUM BROWSER INSTALLER' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host ''
    Write-Host '[FLASH] Checking Windows version and processor architecture...'

    $operatingSystem = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
    if ([version]$operatingSystem.Version -lt [version]'10.0') {
        throw 'Helium requires Windows 10 or later.'
    }

    $processor = Get-CimInstance -ClassName Win32_Processor -ErrorAction Stop | Select-Object -First 1
    if ($null -eq $processor) {
        throw 'Could not identify the processor architecture.'
    }

    switch ([int]$processor.Architecture) {
        9  { $architecture = 'x64' }
        12 { $architecture = 'arm64' }
        default { throw "Unsupported processor architecture (WMI value: $($processor.Architecture)). Helium provides Windows x64 and ARM64 builds." }
    }

    Write-Host "[FLASH] Detected architecture: $architecture" -ForegroundColor Green
    Write-Host '[FLASH] Checking the latest stable Helium release on the official GitHub repository...'

    $releaseApi = 'https://api.github.com/repos/imputnet/helium-windows/releases/latest'
    $headers = @{
        'Accept' = 'application/vnd.github+json'
        'User-Agent' = 'FLASH-Helium-Windows-Installer'
        'X-GitHub-Api-Version' = '2022-11-28'
    }

    $release = Invoke-RestMethod -Uri $releaseApi -Headers $headers -Method Get -UseBasicParsing -TimeoutSec 60
    if ($null -eq $release -or [string]::IsNullOrWhiteSpace([string]$release.tag_name)) {
        throw 'GitHub did not return valid release metadata.'
    }
    if ($release.draft -or $release.prerelease) {
        throw 'The latest GitHub release is not a stable published release. Installation was stopped.'
    }

    $version = [string]$release.tag_name
    if ($version -notmatch '^[0-9A-Za-z._-]+$') {
        throw "The release tag contains unexpected characters: $version"
    }

    $assetName = "helium_${version}_${architecture}-installer.exe"
    $asset = $release.assets | Where-Object { $_.name -ceq $assetName } | Select-Object -First 1
    if ($null -eq $asset) {
        throw "The official release does not contain the required installer: $assetName"
    }

    $downloadUri = [uri]$asset.browser_download_url
    if ($downloadUri.Scheme -ne 'https' -or $downloadUri.Host -ne 'github.com') {
        throw 'The release asset URL is not an HTTPS link hosted by github.com. Installation was stopped.'
    }

    $expectedHash = ([string]$asset.digest) -replace '^sha256:', ''
    if ($expectedHash -notmatch '^[A-Fa-f0-9]{64}$') {
        throw 'GitHub did not provide a valid SHA-256 digest for this installer. Installation was stopped.'
    }

    $expectedSize = [long]$asset.size
    if ($expectedSize -le 0) {
        throw 'GitHub returned an invalid installer file size.'
    }

    Write-Host "[FLASH] Latest stable version: $version" -ForegroundColor Green
    Write-Host "[FLASH] Official package: $assetName"
    Write-Host ('[FLASH] Package size: {0:N1} MB' -f ($expectedSize / 1MB))

    $workDirectory = Join-Path $env:TEMP ('Flash-Helium-' + [guid]::NewGuid().ToString('N'))
    New-Item -Path $workDirectory -ItemType Directory -Force | Out-Null
    $installerPath = Join-Path $workDirectory $assetName

    Write-Host ''
    Write-Host '[FLASH] Downloading the official Helium installer...'
    $webClient = New-Object System.Net.WebClient
    try {
        $webClient.Headers['User-Agent'] = 'FLASH-Helium-Windows-Installer'
        $webClient.DownloadFile($downloadUri.AbsoluteUri, $installerPath)
    }
    finally {
        $webClient.Dispose()
    }

    if (-not (Test-Path -LiteralPath $installerPath -PathType Leaf)) {
        throw 'The installer download did not produce a file.'
    }

    $actualSize = (Get-Item -LiteralPath $installerPath).Length
    if ($actualSize -ne $expectedSize) {
        throw "Installer size verification failed. Expected $expectedSize bytes, received $actualSize bytes."
    }

    Write-Host '[FLASH] Verifying SHA-256 integrity...' -ForegroundColor Cyan
    $actualHash = (Get-FileHash -LiteralPath $installerPath -Algorithm SHA256).Hash
    if ($actualHash -ine $expectedHash) {
        throw "SHA-256 verification failed. Expected: $expectedHash  Actual: $actualHash"
    }
    Write-Host '[FLASH] SHA-256 verification successful.' -ForegroundColor Green

    $signature = Get-AuthenticodeSignature -FilePath $installerPath
    if ($signature.Status -eq [System.Management.Automation.SignatureStatus]::Valid) {
        Write-Host "[FLASH] Authenticode signature: valid ($($signature.SignerCertificate.Subject))" -ForegroundColor Green
    }
    elseif ($signature.Status -eq [System.Management.Automation.SignatureStatus]::NotSigned) {
        Write-Host '[FLASH] Authenticode signature: not present; the official GitHub SHA-256 digest has been verified.' -ForegroundColor Yellow
    }
    else {
        Write-Host "[FLASH] Authenticode status: $($signature.Status). The official GitHub SHA-256 digest has been verified." -ForegroundColor Yellow
    }

    Write-Host ''
    Write-Host '[FLASH] Starting the official Helium setup wizard...'
    Write-Host '[FLASH] Choose current-user or all-users installation in the Helium setup window.' -ForegroundColor Cyan
    Write-Host '[FLASH] Administrator approval is only needed if you choose all users.'
    Write-Host ''

    $process = Start-Process -FilePath $installerPath -Wait -PassThru
    if ($process.ExitCode -ne 0) {
        throw "Helium setup returned exit code $($process.ExitCode)."
    }

    $candidatePaths = @()
    foreach ($root in @($env:LOCALAPPDATA, $env:ProgramW6432, $env:ProgramFiles)) {
        if (-not [string]::IsNullOrWhiteSpace([string]$root)) {
            $candidatePaths += (Join-Path $root 'imput\Helium\Application\chrome.exe')
        }
    }
    $installedExecutable = $candidatePaths | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
    if (-not $installedExecutable) {
        throw 'Setup closed without an error, but the Helium executable was not found in its standard installation locations.'
    }

    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Green
    Write-Host "  HELIUM $version INSTALLED SUCCESSFULLY" -ForegroundColor Green
    Write-Host '============================================================' -ForegroundColor Green
    Write-Host "[FLASH] Installed executable: $installedExecutable"
    Write-Host '[FLASH] Helium is ready to use.'
}
catch {
    $exitCode = 1
    Write-Host ''
    Write-Host '[FLASH ERROR] Helium installation did not complete.' -ForegroundColor Red
    Write-Host $_.Exception.Message -ForegroundColor Red
}
finally {
    if ($workDirectory -and (Test-Path -LiteralPath $workDirectory)) {
        Remove-Item -LiteralPath $workDirectory -Recurse -Force -ErrorAction SilentlyContinue
    }
}

exit $exitCode
