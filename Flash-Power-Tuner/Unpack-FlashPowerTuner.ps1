[CmdletBinding()]
param(
    [string]$Destination = (Join-Path $PSScriptRoot 'Extracted')
)

$ErrorActionPreference = 'Stop'

$expectedBase64Length = 34156
$expectedSha256 = '473af56e839fae29b8fd618ccbadce8a8b0c131b22b9ecb00f0d53d6d5077dfd'
$partNames = @(
    'bundle-01.b64',
    'bundle-02.b64',
    'bundle-03.b64',
    'bundle-04.b64'
)

$builder = [System.Text.StringBuilder]::new()
foreach ($partName in $partNames) {
    $partPath = Join-Path $PSScriptRoot $partName
    if (-not (Test-Path -LiteralPath $partPath -PathType Leaf)) {
        throw "Required package segment is missing: $partPath"
    }

    $partContent = [System.IO.File]::ReadAllText($partPath).Trim()
    if ([string]::IsNullOrWhiteSpace($partContent)) {
        throw "Package segment is empty: $partPath"
    }

    [void]$builder.Append($partContent)
}

$base64 = $builder.ToString()
if ($base64.Length -ne $expectedBase64Length) {
    throw "Package payload length mismatch. Expected $expectedBase64Length base64 characters, received $($base64.Length). Re-download all four bundle-*.b64 files."
}

try {
    $archiveBytes = [Convert]::FromBase64String($base64)
}
catch {
    throw "Package payload is not valid Base64: $($_.Exception.Message)"
}

$archivePath = Join-Path $PSScriptRoot 'FlashPowerTuner-UltimatePerformance.tar.xz'
[System.IO.File]::WriteAllBytes($archivePath, $archiveBytes)

$actualSha256 = (Get-FileHash -LiteralPath $archivePath -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actualSha256 -ne $expectedSha256) {
    Remove-Item -LiteralPath $archivePath -Force -ErrorAction SilentlyContinue
    throw "Archive SHA-256 mismatch. Expected $expectedSha256, received $actualSha256. The downloaded segments do not match."
}

$tarCommand = Get-Command tar.exe -ErrorAction SilentlyContinue
if (-not $tarCommand) {
    throw 'Windows tar.exe was not found. The archive is verified and remains at: ' + $archivePath
}

New-Item -ItemType Directory -Path $Destination -Force | Out-Null
& $tarCommand.Source -xf $archivePath -C $Destination
if ($LASTEXITCODE -ne 0) {
    throw "tar.exe extraction failed with exit code $LASTEXITCODE. The verified archive remains at: $archivePath"
}

$extractedFolder = Join-Path $Destination 'Flash-Power-Tuner'
$scriptPath = Join-Path $extractedFolder 'FlashPower.ps1'
if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) {
    throw "Extraction completed but FlashPower.ps1 was not found at the expected location: $scriptPath"
}

Write-Host ''
Write-Host 'Flash Power Tuner package verified and extracted.' -ForegroundColor Green
Write-Host "Archive SHA-256: $actualSha256"
Write-Host "PowerShell script: $scriptPath"
Write-Host ''
Write-Host 'Next: open PowerShell as Administrator in the extracted folder and run:'
Write-Host '.\Start-FlashPower.cmd'
