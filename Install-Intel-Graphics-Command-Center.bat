@echo off
setlocal EnableExtensions DisableDelayedExpansion
chcp 65001 >nul
title Intel Graphics Command Center - Automatic Installer
color 0B

echo.
echo  ============================================================
echo   Intel Graphics Command Center - Automatic APPX/MSIX Installer
echo  ============================================================
echo.
echo  Resolves, downloads, validates, and installs the Store packages.
echo  Detects manifest dependencies and creates a desktop shortcut.
echo  WinGet and Microsoft App Installer are not required.
echo.

set "SELF=%~f0"
set "PS1=%TEMP%\IntelGCC-Installer-%RANDOM%-%RANDOM%.ps1"
set "POWERSHELL=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if defined PROCESSOR_ARCHITEW6432 set "POWERSHELL=%SystemRoot%\Sysnative\WindowsPowerShell\v1.0\powershell.exe"
set "RESULT=90"

if not exist "%POWERSHELL%" (
    echo [ERROR] Windows PowerShell 5.1 was not found.
    goto :cleanup
)

"%POWERSHELL%" -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $raw=[IO.File]::ReadAllText($env:SELF); $marker=([char]35)+'===POWERSHELL-SCRIPT==='; $at=$raw.IndexOf($marker,[StringComparison]::Ordinal); if($at -lt 0){exit 90}; $code=$raw.Substring($at+$marker.Length).TrimStart([char[]]@(13,10)); [IO.File]::WriteAllText($env:PS1,$code,(New-Object System.Text.UTF8Encoding($false)))"
if errorlevel 1 (
    echo.
    echo [ERROR] Could not extract the embedded PowerShell installer.
    set "RESULT=90"
    goto :cleanup
)

if not exist "%PS1%" (
    echo.
    echo [ERROR] The temporary PowerShell installer was not created.
    set "RESULT=90"
    goto :cleanup
)

"%POWERSHELL%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%PS1%"
set "RESULT=%ERRORLEVEL%"
if "%RESULT%"=="1" set "RESULT=91"

goto :cleanup

:cleanup
if defined PS1 if exist "%PS1%" del /f /q "%PS1%" >nul 2>&1
set "PS1="
set "SELF="
set "POWERSHELL="
echo.
if not "%RESULT%"=="0" (
    echo [FAILED] Installer exited with code %RESULT%.
    if "%RESULT%"=="10" echo [DETAIL] Windows PowerShell or AppX environment preflight failed.
    if "%RESULT%"=="20" echo [DETAIL] Microsoft Store package-link resolution failed. See the request diagnostics above and installer log.
    if "%RESULT%"=="30" echo [DETAIL] Store package download or package validation failed.
    if "%RESULT%"=="40" echo [DETAIL] AppX dependency resolution or package deployment failed.
    if "%RESULT%"=="50" echo [DETAIL] Installed package or IGCC.exe verification / shortcut creation failed.
    if "%RESULT%"=="90" echo [DETAIL] Embedded PowerShell extraction or launcher setup failed.
    if "%RESULT%"=="91" echo [DETAIL] PowerShell failed before the installer error handler assigned a code; inspect parser or startup diagnostics above.
) else (
    echo [DONE] Installation and shortcut workflow completed.
)
echo.
pause
exit /b %RESULT%

#===POWERSHELL-SCRIPT===
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-StrictMode -Version 2.0

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    [Net.ServicePointManager]::Expect100Continue = $false
} catch { }

$ProductId = '9PLFNLNT3G5G'
$StoreUrl = "https://apps.microsoft.com/detail/$ProductId"
$ResolverBaseUri = 'https://store.rg-adguard.net/'
$ResolverApiUri = 'https://store.rg-adguard.net/api/GetFiles'
$DownloadDir = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads\Intel-Graphics-Command-Center-Package'
$LogPath = Join-Path $DownloadDir 'Install-Intel-GCC.log'
$ExpectedPackageName = 'AppUp.IntelGraphicsExperience'
$UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/159.0.0.0 Safari/537.36'
$script:InstallerExitCode = 10

function Write-Log {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [ValidateSet('INFO', 'OK', 'WARN', 'ERROR')][string]$Level = 'INFO'
    )

    $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $line = "[$stamp][$Level] $Message"
    Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8

    $color = switch ($Level) {
        'OK'    { 'Green' }
        'WARN'  { 'Yellow' }
        'ERROR' { 'Red' }
        default { 'Gray' }
    }
    Write-Host $line -ForegroundColor $color
}

function Get-NativeArchitecture {
    $architecture = $env:PROCESSOR_ARCHITEW6432
    if ([string]::IsNullOrWhiteSpace($architecture)) {
        $architecture = $env:PROCESSOR_ARCHITECTURE
    }

    switch -Regex ($architecture) {
        '(?i)^ARM64$' { return 'arm64' }
        '(?i)^AMD64$' { return 'x64' }
        '(?i)^x86$'   { return 'x86' }
        '(?i)^ARM$'   { return 'arm' }
        default {
            if ([Environment]::Is64BitOperatingSystem) { return 'x64' }
            return 'x86'
        }
    }
}

function Get-CompatibleArchitectures {
    param([Parameter(Mandatory = $true)][string]$TargetArchitecture)

    switch ($TargetArchitecture.ToLowerInvariant()) {
        'arm64' {
            # Windows 11 on Arm supports x64 emulation; older Arm builds do not.
            if ([Environment]::OSVersion.Version.Build -ge 22000) {
                return @('arm64', 'x64', 'x86', 'neutral')
            }
            return @('arm64', 'x86', 'neutral')
        }
        'x64'   { return @('x64', 'x86', 'neutral') }
        'x86'   { return @('x86', 'neutral') }
        'arm'   { return @('arm', 'neutral') }
        default { return @('neutral') }
    }
}

function Get-ArchitectureRank {
    param(
        [Parameter(Mandatory = $true)][string]$PackageArchitecture,
        [Parameter(Mandatory = $true)][string]$TargetArchitecture
    )

    $preference = @(Get-CompatibleArchitectures -TargetArchitecture $TargetArchitecture)
    $index = [Array]::IndexOf($preference, $PackageArchitecture.ToLowerInvariant())
    if ($index -lt 0) { return 999 }
    return $index
}
function Read-ZipEntryText {
    param(
        [Parameter(Mandatory = $true)]$Archive,
        [Parameter(Mandatory = $true)][string]$EntryName
    )

    # Manifest names are rooted archive entries. Match the complete path so a
    # nested resource manifest can never be mistaken for the package manifest.
    $entry = $Archive.Entries |
        Where-Object { $_.FullName -ieq $EntryName } |
        Select-Object -First 1
    if (-not $entry) { return $null }

    $stream = $entry.Open()
    try {
        $reader = New-Object IO.StreamReader($stream)
        try { return $reader.ReadToEnd() }
        finally { $reader.Dispose() }
    }
    finally {
        $stream.Dispose()
    }
}
function Convert-ManifestXmlToInfo {
    param([Parameter(Mandatory = $true)][string]$XmlText)

    try {
        $xml = New-Object System.Xml.XmlDocument
        $xml.XmlResolver = $null
        $xml.LoadXml($XmlText)
    }
    catch { return $null }

    $identity = $xml.SelectSingleNode("//*[local-name()='Identity']")
    if (-not $identity) { return $null }

    $name = $identity.GetAttribute('Name')
    $publisher = $identity.GetAttribute('Publisher')
    $versionText = $identity.GetAttribute('Version')
    if ([string]::IsNullOrWhiteSpace($name) -or [string]::IsNullOrWhiteSpace($versionText)) {
        return $null
    }

    $version = $null
    if (-not [version]::TryParse($versionText, [ref]$version)) { return $null }

    $architecture = $identity.GetAttribute('ProcessorArchitecture')
    if ([string]::IsNullOrWhiteSpace($architecture)) {
        $architecture = $identity.GetAttribute('Architecture')
    }
    if ([string]::IsNullOrWhiteSpace($architecture)) { $architecture = 'neutral' }
    $architecture = $architecture.ToLowerInvariant()
    if ($architecture -notin @('x86', 'x64', 'arm', 'arm64', 'neutral')) { return $null }

    $frameworkNode = $xml.SelectSingleNode("//*[local-name()='Properties']/*[local-name()='Framework']")
    $isFramework = $false
    if ($frameworkNode -and $frameworkNode.InnerText.Trim() -ieq 'true') {
        $isFramework = $true
    }

    $dependencies = New-Object System.Collections.Generic.List[object]
    foreach ($node in $xml.SelectNodes("//*[local-name()='Dependencies']/*[local-name()='PackageDependency']")) {
        $dependencyName = $node.GetAttribute('Name')
        if ([string]::IsNullOrWhiteSpace($dependencyName)) { continue }

        # uap6:Optional is namespace-qualified; inspect LocalName instead of
        # using GetAttribute('Optional'), which misses prefixed attributes.
        $optionalAttribute = $node.Attributes |
            Where-Object { $_.LocalName -ieq 'Optional' } |
            Select-Object -First 1
        if ($optionalAttribute -and $optionalAttribute.Value -ieq 'true') { continue }

        $minimumText = $node.GetAttribute('MinVersion')
        $minimumVersion = [version]'0.0.0.0'
        if (-not [string]::IsNullOrWhiteSpace($minimumText)) {
            $parsedMinimum = $null
            if (-not [version]::TryParse($minimumText, [ref]$parsedMinimum)) { return $null }
            $minimumVersion = $parsedMinimum
        }

        $dependencies.Add([pscustomobject]@{
            Name       = $dependencyName
            Publisher  = $node.GetAttribute('Publisher')
            MinVersion = $minimumVersion
        })
    }

    $dependencies = @(
        $dependencies |
            Group-Object { "$($_.Name)|$($_.Publisher)" } |
            ForEach-Object {
                $_.Group | Sort-Object MinVersion -Descending | Select-Object -First 1
            }
    )

    return [pscustomobject]@{
        Name         = $name
        Publisher    = $publisher
        Version      = $version
        Architecture = $architecture
        Framework    = $isFramework
        Dependencies = $dependencies
    }
}
function Get-PackageMetadata {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$TargetArchitecture
    )

    $result = [pscustomobject]@{
        Path         = $Path
        FileName     = [IO.Path]::GetFileName($Path)
        Name         = ''
        Publisher    = ''
        Version      = [version]'0.0.0.0'
        Architecture = 'neutral'
        Framework    = $false
        Dependencies = @()
        ParseOK      = $false
        ParseError   = ''
    }

    $archive = $null
    try {
        $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)

        # Regular APPX/MSIX package.
        $manifestText = Read-ZipEntryText -Archive $archive -EntryName 'AppxManifest.xml'
        if ($manifestText) {
            $info = Convert-ManifestXmlToInfo -XmlText $manifestText
            if (-not $info) { throw 'The AppxManifest.xml identity or version is invalid.' }

            $result.Name = $info.Name
            $result.Publisher = $info.Publisher
            $result.Version = $info.Version
            $result.Architecture = $info.Architecture
            $result.Framework = $info.Framework
            $result.Dependencies = @($info.Dependencies)
            $result.ParseOK = $true
        }
        else {
            # APPX/MSIX bundle manifests are stored under AppxMetadata.
            # Keep the root-level fallback for non-standard/legacy bundle writers.
            $bundleText = Read-ZipEntryText -Archive $archive -EntryName 'AppxMetadata/AppxBundleManifest.xml'
            if (-not $bundleText) {
                $bundleText = Read-ZipEntryText -Archive $archive -EntryName 'AppxBundleManifest.xml'
            }
            if (-not $bundleText) {
                throw 'Neither AppxManifest.xml nor AppxMetadata/AppxBundleManifest.xml was found.'
            }

            $bundleInfo = Convert-ManifestXmlToInfo -XmlText $bundleText
            if (-not $bundleInfo) { throw 'The AppxBundleManifest.xml identity or version is invalid.' }

            $result.Name = $bundleInfo.Name
            $result.Publisher = $bundleInfo.Publisher
            $result.Version = $bundleInfo.Version
            $result.Architecture = 'neutral'

            $compatibleApplicationPayloadCount = 0
            $bestPayloadArchitectureRank = 999
            $bestPayloadArchitecture = 'neutral'
            $bundleXml = New-Object System.Xml.XmlDocument
            $bundleXml.XmlResolver = $null
            $bundleXml.LoadXml($bundleText)
            $packageNodes = $bundleXml.SelectNodes("//*[local-name()='Packages']/*[local-name()='Package']")

            foreach ($packageNode in $packageNodes) {
                $packageType = $packageNode.GetAttribute('Type')
                # Bundle producers use 'app' or 'application' for executable
                # payloads; resource-only packages are not install roots.
                if ($packageType -notin @('app', 'application')) { continue }

                $resourceId = $packageNode.GetAttribute('ResourceId')
                if (-not [string]::IsNullOrWhiteSpace($resourceId)) { continue }

                $payloadArchitecture = $packageNode.GetAttribute('Architecture')
                if ([string]::IsNullOrWhiteSpace($payloadArchitecture)) { $payloadArchitecture = 'neutral' }
                $payloadArchitecture = $payloadArchitecture.ToLowerInvariant()
                if ($payloadArchitecture -notin @('x86', 'x64', 'arm', 'arm64', 'neutral')) { continue }
                if ($payloadArchitecture -notin @(Get-CompatibleArchitectures -TargetArchitecture $TargetArchitecture)) {
                    continue
                }

                $payloadName = $packageNode.GetAttribute('FileName')
                if ([string]::IsNullOrWhiteSpace($payloadName)) { continue }

                # Bundle FileName values may contain subdirectories. ZIP entry
                # paths use forward slashes even when a manifest uses backslashes.
                $normalizedPayloadName = $payloadName.Replace('\', '/')
                $payloadEntry = $archive.Entries |
                    Where-Object { $_.FullName.Replace('\', '/') -ieq $normalizedPayloadName } |
                    Select-Object -First 1

                # Some bundle writers store a leaf-only FileName while placing
                # the package in a subdirectory. Accept that only when unique.
                if (-not $payloadEntry -and $normalizedPayloadName -notmatch '/') {
                    $leafMatches = @(
                        $archive.Entries |
                            Where-Object { [IO.Path]::GetFileName($_.FullName) -ieq $normalizedPayloadName }
                    )
                    if ($leafMatches.Count -eq 1) { $payloadEntry = $leafMatches[0] }
                }
                if (-not $payloadEntry) { continue }

                $payloadStream = $null
                $memory = $null
                $innerArchive = $null
                $innerInfo = $null
                try {
                    $payloadStream = $payloadEntry.Open()
                    $memory = New-Object IO.MemoryStream
                    $payloadStream.CopyTo($memory)
                    $memory.Position = 0
                    $innerArchive = [System.IO.Compression.ZipArchive]::new(
                        $memory,
                        [System.IO.Compression.ZipArchiveMode]::Read,
                        $true
                    )

                    $innerManifestText = Read-ZipEntryText -Archive $innerArchive -EntryName 'AppxManifest.xml'
                    if ($innerManifestText) {
                        $innerInfo = Convert-ManifestXmlToInfo -XmlText $innerManifestText
                    }
                }
                catch {
                    # A broken payload must not invalidate other valid bundle entries.
                    continue
                }
                finally {
                    if ($innerArchive) { $innerArchive.Dispose() }
                    if ($payloadStream) { $payloadStream.Dispose() }
                    if ($memory) { $memory.Dispose() }
                }

                if (-not $innerInfo) { continue }
                if ($innerInfo.Name -ine $bundleInfo.Name) { continue }
                if ($bundleInfo.Publisher -and $innerInfo.Publisher -and
                    $innerInfo.Publisher -ine $bundleInfo.Publisher) { continue }
                if ($payloadArchitecture -ne 'neutral' -and
                    $innerInfo.Architecture -ne 'neutral' -and
                    $innerInfo.Architecture -ine $payloadArchitecture) { continue }
                if ($innerInfo.Architecture -notin @(Get-CompatibleArchitectures -TargetArchitecture $TargetArchitecture)) {
                    continue
                }

                $compatibleApplicationPayloadCount++
                $rankArchitecture = $innerInfo.Architecture
                if ($rankArchitecture -eq 'neutral') { $rankArchitecture = $payloadArchitecture }
                $payloadArchitectureRank = Get-ArchitectureRank -PackageArchitecture $rankArchitecture -TargetArchitecture $TargetArchitecture

                if ($payloadArchitectureRank -lt $bestPayloadArchitectureRank) {
                    $bestPayloadArchitectureRank = $payloadArchitectureRank
                    $bestPayloadArchitecture = $rankArchitecture
                    $result.Architecture = $rankArchitecture
                    $result.Framework = $innerInfo.Framework
                    $result.Dependencies = @($innerInfo.Dependencies)
                    if ($innerInfo.Publisher) { $result.Publisher = $innerInfo.Publisher }
                }
                elseif ($payloadArchitectureRank -eq $bestPayloadArchitectureRank) {
                    if ($innerInfo.Framework) { $result.Framework = $true }
                    if ($innerInfo.Dependencies.Count -gt 0) {
                        $result.Dependencies += @($innerInfo.Dependencies)
                    }
                }
            }

            if ($compatibleApplicationPayloadCount -gt 0) {
                $result.ParseOK = $true
            }
            else {
                throw "The bundle has no valid application payload compatible with '$TargetArchitecture'."
            }
        }
    }
    catch {
        $result.ParseError = $_.Exception.Message
        $result.ParseOK = $false
    }
    finally {
        if ($archive) { $archive.Dispose() }
    }

    if ($result.Dependencies.Count -gt 0) {
        $result.Dependencies = @(
            $result.Dependencies |
                Group-Object { "$($_.Name)|$($_.Publisher)" } |
                ForEach-Object {
                    $_.Group | Sort-Object MinVersion -Descending | Select-Object -First 1
                }
        )
    }

    return $result
}
function Test-ArchitectureCompatible {
    param($Package, [string]$TargetArchitecture)

    $packageArchitecture = [string]$Package.Architecture
    if ([string]::IsNullOrWhiteSpace($packageArchitecture)) { $packageArchitecture = 'neutral' }
    return ($packageArchitecture.ToLowerInvariant() -in @(Get-CompatibleArchitectures -TargetArchitecture $TargetArchitecture))
}
function Test-DependencyArchitectureCompatible {
    param($Package, [string]$TargetArchitecture)

    $packageArchitecture = [string]$Package.Architecture
    if ([string]::IsNullOrWhiteSpace($packageArchitecture)) { $packageArchitecture = 'neutral' }
    $packageArchitecture = $packageArchitecture.ToLowerInvariant()
    return ($packageArchitecture -eq $TargetArchitecture.ToLowerInvariant() -or $packageArchitecture -eq 'neutral')
}

function Resolve-RequiredDependencies {
    param(
        [Parameter(Mandatory = $true)]$MainPackage,
        [Parameter(Mandatory = $true)][object[]]$PackageCatalog,
        [Parameter(Mandatory = $true)][string]$TargetArchitecture
    )

    $dependencyQueue = New-Object System.Collections.Generic.List[object]
    foreach ($dependency in @($MainPackage.Dependencies)) {
        $dependencyQueue.Add($dependency)
    }

    $processedMinimums = @{}
    $selectedByIdentity = @{}
    $missingByIdentity = @{}

    while ($dependencyQueue.Count -gt 0) {
        $dependency = $dependencyQueue[0]
        $dependencyQueue.RemoveAt(0)

        $dependencyName = [string]$dependency.Name
        $dependencyPublisher = ([string]$dependency.Publisher).Trim()
        $minimumVersion = [version]$dependency.MinVersion
        $identityKey = ($dependencyName.ToLowerInvariant() + '|' + $dependencyPublisher.ToLowerInvariant())

        if ($processedMinimums.ContainsKey($identityKey) -and
            [version]$processedMinimums[$identityKey] -ge $minimumVersion) {
            continue
        }
        $processedMinimums[$identityKey] = $minimumVersion

        $installedMatches = @(
            Get-AppxPackage -Name $dependencyName -ErrorAction SilentlyContinue |
                Where-Object {
                    $versionMatches = $false
                    try { $versionMatches = ([version]$_.Version -ge $minimumVersion) } catch { }
                    if (-not $versionMatches) { return $false }

                    if ($dependencyPublisher -and ([string]$_.Publisher -ine $dependencyPublisher)) {
                        return $false
                    }

                    $installedArchitecture = [string]$_.Architecture
                    if ($installedArchitecture -and
                        -not (Test-DependencyArchitectureCompatible -Package ([pscustomobject]@{ Architecture = $installedArchitecture }) -TargetArchitecture $TargetArchitecture)) {
                        return $false
                    }
                    return $true
                }
        )

        if ($installedMatches.Count -gt 0) {
            Write-Log "Dependency already installed: $dependencyName $($installedMatches[0].Version)" 'OK'
            if ($selectedByIdentity.ContainsKey($identityKey)) { $selectedByIdentity.Remove($identityKey) }
            if ($missingByIdentity.ContainsKey($identityKey)) { $missingByIdentity.Remove($identityKey) }
            continue
        }

        $matchingPackages = @(
            $PackageCatalog |
                Where-Object {
                    $_.Framework -and
                    $_.Name -ieq $dependencyName -and
                    $_.Version -ge $minimumVersion -and
                    (-not $dependencyPublisher -or $_.Publisher -ieq $dependencyPublisher) -and
                    (Test-DependencyArchitectureCompatible -Package $_ -TargetArchitecture $TargetArchitecture)
                } |
                Sort-Object -Property @(
                    @{ Expression = { Get-ArchitectureRank -PackageArchitecture $_.Architecture -TargetArchitecture $TargetArchitecture }; Descending = $false }
                    @{ Expression = { $_.Version }; Descending = $true }
                    @{ Expression = { if ($_.FileName -match '(?i)\.(appxbundle|msixbundle)$') { 1 } else { 0 } }; Descending = $true }
                )
        )

        if ($matchingPackages.Count -eq 0) {
            $missingByIdentity[$identityKey] = "$dependencyName (publisher '$dependencyPublisher', minimum $minimumVersion)"
            continue
        }

        $selectedDependency = $matchingPackages[0]
        $selectedByIdentity[$identityKey] = $selectedDependency
        if ($missingByIdentity.ContainsKey($identityKey)) { $missingByIdentity.Remove($identityKey) }
        Write-Log "Selected framework dependency: $($selectedDependency.Name) $($selectedDependency.Version) [$($selectedDependency.Architecture)]" 'OK'

        # Resolve transitive framework dependencies too; Add-AppxPackage receives
        # the complete dependency set in a single deployment operation.
        foreach ($childDependency in @($selectedDependency.Dependencies)) {
            $dependencyQueue.Add($childDependency)
        }
    }

    $dependencyPaths = New-Object System.Collections.Generic.List[string]
    foreach ($selected in $selectedByIdentity.Values) {
        if (-not $dependencyPaths.Contains($selected.Path)) {
            $dependencyPaths.Add($selected.Path)
        }
    }

    return [pscustomobject]@{
        Paths   = @($dependencyPaths.ToArray())
        Missing = @($missingByIdentity.Values)
    }
}

function Get-WebRequestFailureDetails {
    param([Parameter(Mandatory = $true)]$ErrorRecord)

    $details = New-Object System.Collections.Generic.List[string]
    $exception = $ErrorRecord.Exception
    while ($null -ne $exception) {
        if (-not [string]::IsNullOrWhiteSpace([string]$exception.Message)) {
            $details.Add($exception.Message.Trim())
        }

        if ($exception -is [System.Net.WebException] -and $null -ne $exception.Response) {
            $webResponse = $exception.Response
            try {
                if ($webResponse -is [System.Net.HttpWebResponse]) {
                    $details.Add(('HTTP {0} {1}' -f [int]$webResponse.StatusCode, $webResponse.StatusDescription))
                }
                $responseStream = $webResponse.GetResponseStream()
                if ($null -ne $responseStream) {
                    $reader = New-Object System.IO.StreamReader($responseStream)
                    try { $responseText = $reader.ReadToEnd() } finally { $reader.Dispose() }
                    if (-not [string]::IsNullOrWhiteSpace($responseText)) {
                        $responseText = ($responseText -replace '\s+', ' ').Trim()
                        if ($responseText.Length -gt 300) { $responseText = $responseText.Substring(0, 300) }
                        $details.Add("Response: $responseText")
                    }
                }
            }
            catch { }
        }

        $exception = $exception.InnerException
    }

    if ($details.Count -eq 0) { return [string]$ErrorRecord }
    return ($details -join ' | ')
}

function Get-StorePackageLinks {
    param(
        [Parameter(Mandatory = $true)][string]$ProductId,
        [Parameter(Mandatory = $true)][string]$Architecture
    )

    $headers = @{
        Accept                      = 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'
        'Accept-Language'           = 'en-US,en;q=0.9'
        Referer                     = $script:ResolverBaseUri
        Origin                      = 'https://store.rg-adguard.net'
        'Cache-Control'             = 'no-cache'
        Pragma                      = 'no-cache'
        'Upgrade-Insecure-Requests' = '1'
    }

    # Try the direct product identifier first, then both common Store URL forms.
    $lookupRequests = @(
        [pscustomobject]@{ Type = 'ProductId'; Value = $ProductId; Label = 'Product ID' }
        [pscustomobject]@{ Type = 'url'; Value = "https://www.microsoft.com/store/productId/$ProductId"; Label = 'Microsoft Store product URL' }
        [pscustomobject]@{ Type = 'url'; Value = "https://apps.microsoft.com/detail/$ProductId"; Label = 'apps.microsoft.com URL' }
    )
    $attemptErrors = New-Object System.Collections.Generic.List[string]

    for ($attempt = 1; $attempt -le $lookupRequests.Count; $attempt++) {
        $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
        $lookup = $lookupRequests[$attempt - 1]
        try {
            Write-Log "Requesting Store package links (attempt $attempt/$($lookupRequests.Count), $($lookup.Label))..."

            # Seed the resolver session first. Its anti-bot layer may require the
            # initial page cookie before accepting the form POST.
            $homeRequest = @{
                Uri             = $script:ResolverBaseUri
                Method          = 'Get'
                Headers         = $headers
                UserAgent       = $script:UserAgent
                WebSession      = $session
                UseBasicParsing = $true
                TimeoutSec      = 45
                MaximumRedirection = 5
                ErrorAction     = 'Stop'
            }
            $homeResponse = Invoke-WebRequest @homeRequest
            $homeHtml = [string]$homeResponse.Content
            if ($homeHtml -match '(?is)Just a moment|cf-chl-|Attention Required!|Cloudflare Ray ID') {
                throw 'The resolver home page returned a Cloudflare challenge; no session cookie could be established.'
            }

            # Encode the form explicitly. This avoids Windows PowerShell 5.1
            # differences when it serializes a hashtable passed to -Body.
            $formBody = 'type=' + [uri]::EscapeDataString($lookup.Type) +
                '&url=' + [uri]::EscapeDataString($lookup.Value) +
                '&ring=Retail&lang=en-US'
            $apiRequest = @{
                Uri                = $script:ResolverApiUri
                Method             = 'Post'
                Headers            = $headers
                UserAgent          = $script:UserAgent
                WebSession         = $session
                ContentType        = 'application/x-www-form-urlencoded'
                Body               = $formBody
                UseBasicParsing    = $true
                TimeoutSec         = 75
                MaximumRedirection = 5
                ErrorAction        = 'Stop'
            }
            $response = Invoke-WebRequest @apiRequest

            $html = [string]$response.Content
            if ([string]::IsNullOrWhiteSpace($html) -and $response.RawContent -match '(?s)\r?\n\r?\n(?<body>.*)$') {
                $html = [string]$Matches['body']
            }
            if ([string]::IsNullOrWhiteSpace($html)) {
                throw 'The Store package resolver returned an empty response body.'
            }
            if ($html -match '(?is)Just a moment|cf-chl-|Attention Required!|Cloudflare Ray ID') {
                throw 'The resolver returned a Cloudflare challenge instead of package results.'
            }

            $found = New-Object System.Collections.Generic.List[object]
            $anchorPattern = '(?is)<a\b(?<attributes>[^>]*)>(?<text>.*?)</a>'
            $hrefPattern = '(?is)\bhref\s*=\s*(?:"(?<double>[^"]+)"|''(?<single>[^'']+)''|(?<bare>[^\s>]+))'
            $packageNamePattern = '(?i)[A-Za-z0-9][A-Za-z0-9._+-]*\.(?:appxbundle|msixbundle|appx|msix)\b'
            $rowPattern = '(?is)<tr\b[^>]*>.*?</tr>'
            $rowMatches = [regex]::Matches($html, $rowPattern)
            $containingRows = New-Object System.Collections.Generic.List[string]
            if ($rowMatches.Count -gt 0) {
                foreach ($rowMatch in $rowMatches) { $containingRows.Add($rowMatch.Value) }
            }
            else {
                # Some resolver layouts omit <tr> wrappers. Keep the fallback
                # confined to one HTML document rather than joining unrelated rows.
                $containingRows.Add($html)
            }

            $anchorCount = 0
            $deliveryLinkCount = 0
            $rowPackageNameCount = 0
            foreach ($containingRow in $containingRows) {
                $rowAnchorMatches = [regex]::Matches($containingRow, $anchorPattern)
                $anchorCount += $rowAnchorMatches.Count
                $rowText = [System.Net.WebUtility]::HtmlDecode(
                    ($containingRow -replace '(?is)<[^>]+>', ' ')
                )
                $rowText = ($rowText -replace '\s+', ' ').Trim()
                $rowPackageMatches = [regex]::Matches($rowText, $packageNamePattern)
                $rowPackageNameCount += $rowPackageMatches.Count

                for ($anchorIndex = 0; $anchorIndex -lt $rowAnchorMatches.Count; $anchorIndex++) {
                    $anchorMatch = $rowAnchorMatches[$anchorIndex]
                    $hrefMatch = [regex]::Match($anchorMatch.Groups['attributes'].Value, $hrefPattern)
                    if (-not $hrefMatch.Success) { continue }
                    $href = $hrefMatch.Groups['double'].Value
                    if ([string]::IsNullOrWhiteSpace($href)) { $href = $hrefMatch.Groups['single'].Value }
                    if ([string]::IsNullOrWhiteSpace($href)) { $href = $hrefMatch.Groups['bare'].Value }
                    $href = [System.Net.WebUtility]::HtmlDecode($href.Trim())
                    if ([string]::IsNullOrWhiteSpace($href)) { continue }

                    $absoluteUri = $null
                    if (-not [uri]::TryCreate([uri]$script:ResolverBaseUri, $href, [ref]$absoluteUri)) { continue }

                    # Only allow Microsoft's delivery CDN. Resolver HTML must never
                    # be able to redirect this installer to an arbitrary host.
                    if ($absoluteUri.Scheme -ine 'https' -or
                        ($absoluteUri.DnsSafeHost -ine 'delivery.mp.microsoft.com' -and
                         -not $absoluteUri.DnsSafeHost.EndsWith('.delivery.mp.microsoft.com', [StringComparison]::OrdinalIgnoreCase))) {
                        continue
                    }
                    $deliveryLinkCount++

                    $label = [System.Net.WebUtility]::HtmlDecode(
                        ($anchorMatch.Groups['text'].Value -replace '(?is)<[^>]+>', ' ')
                    ).Trim()
                    $candidateName = ''
                    $labelPackageMatch = [regex]::Match($label, $packageNamePattern)
                    if ($labelPackageMatch.Success) {
                        $candidateName = $labelPackageMatch.Value
                    }
                    elseif ($rowPackageMatches.Count -eq 1) {
                        # HTTP 200 fix: the link text may be just "Download" while
                        # the real package filename is in another cell of this row.
                        $candidateName = $rowPackageMatches[0].Value
                    }
                    elseif ($rowPackageMatches.Count -eq $rowAnchorMatches.Count -and
                        $anchorIndex -lt $rowPackageMatches.Count) {
                        $candidateName = $rowPackageMatches[$anchorIndex].Value
                    }

                    # Some resolver versions put the filename in a query parameter
                    # or in the URL path instead of visible row text.
                    if ([string]::IsNullOrWhiteSpace($candidateName)) {
                        $decodedPath = [uri]::UnescapeDataString($absoluteUri.AbsolutePath)
                        $pathPackageMatch = [regex]::Match($decodedPath, $packageNamePattern)
                        if ($pathPackageMatch.Success) { $candidateName = $pathPackageMatch.Value }
                    }
                    if ([string]::IsNullOrWhiteSpace($candidateName)) {
                        $queryNameMatch = [regex]::Match(
                            $absoluteUri.Query,
                            '(?i)[?&](?:fileName|filename|name)=([^&]+)'
                        )
                        if ($queryNameMatch.Success) {
                            $decodedQueryName = [uri]::UnescapeDataString($queryNameMatch.Groups[1].Value.Replace('+', ' '))
                            $queryPackageMatch = [regex]::Match($decodedQueryName, $packageNamePattern)
                            if ($queryPackageMatch.Success) { $candidateName = $queryPackageMatch.Value }
                        }
                    }

                    $candidateName = [IO.Path]::GetFileName($candidateName)
                    if ([string]::IsNullOrWhiteSpace($candidateName)) { continue }
                    if ($candidateName -match '(?i)\.(eappx|eappxbundle|emsix|emsixbundle)$') { continue }
                    if ($candidateName -notmatch '(?i)\.(appx|appxbundle|msix|msixbundle)$') { continue }

                    $architectureMatch = [regex]::Match($candidateName, '(?i)_(x64|x86|arm64|arm|neutral)(?:_|\.|-)')
                    if ($architectureMatch.Success) {
                        $fileArchitecture = $architectureMatch.Groups[1].Value.ToLowerInvariant()
                        if ($fileArchitecture -notin @(Get-CompatibleArchitectures -TargetArchitecture $Architecture)) {
                            continue
                        }
                    }

                    $found.Add([pscustomobject]@{
                        Url      = $absoluteUri.AbsoluteUri
                        FileName = $candidateName
                    })
                }
            }

            $unique = @(
                $found |
                    Group-Object FileName |
                    ForEach-Object { $_.Group | Select-Object -First 1 }
            )

            if ($unique.Count -gt 0) {
                Write-Log "Resolver returned $($unique.Count) compatible APPX/MSIX package link(s)." 'OK'
                return $unique
            }

            $preview = ($html -replace '\s+', ' ').Trim()
            if ($preview.Length -gt 450) { $preview = $preview.Substring(0, 450) }
            $contentType = [string]$response.Headers['Content-Type']
            $successMarkerFound = [regex]::IsMatch(
                $html,
                '(?is)The links were successfully received from the Microsoft Store server'
            )
            $successMarkerText = if ($successMarkerFound) { 'present' } else { 'missing' }
            $titleMatch = [regex]::Match($html, '(?is)<title[^>]*>(?<title>.*?)</title>')
            $pageTitle = ''
            if ($titleMatch.Success) {
                $pageTitle = [System.Net.WebUtility]::HtmlDecode(
                    ($titleMatch.Groups['title'].Value -replace '<[^>]+>', '').Trim()
                )
            }
            $noLinksMessage = "Resolver HTTP $([int]$response.StatusCode) is not a package success: Content-Type='$contentType'; result marker=$successMarkerText; rows=$($containingRows.Count); anchors=$anchorCount; Microsoft CDN links=$deliveryLinkCount; package filenames=$rowPackageNameCount; page title='$pageTitle'. No compatible APPX/MSIX link was parsed. Response preview: $preview"
            $attemptErrors.Add("Attempt $attempt ($($lookup.Label)): $noLinksMessage")
            Write-Log $noLinksMessage 'WARN'
        }
        catch {
            $detail = Get-WebRequestFailureDetails -ErrorRecord $_
            $attemptMessage = "Attempt $attempt ($($lookup.Label)) failed: $detail"
            $attemptErrors.Add($attemptMessage)
            Write-Log $attemptMessage 'WARN'
        }

        if ($attempt -lt $lookupRequests.Count) { Start-Sleep -Seconds (2 * $attempt) }
    }

    $combinedDetails = $attemptErrors -join ' || '
    throw "Unable to retrieve Microsoft Store package links for product $ProductId. The resolver may be temporarily unavailable, blocked by the network, or returning a changed response. Details: $combinedDetails"
}

function Save-StorePackages {
    param(
        [Parameter(Mandatory = $true)][object[]]$Links,
        [Parameter(Mandatory = $true)][string]$Directory,
        [Parameter(Mandatory = $true)][string]$Architecture
    )

    $saved = New-Object System.Collections.Generic.List[string]
    $index = 0

    foreach ($link in $Links) {
        $index++
        $safeName = [IO.Path]::GetFileName([string]$link.FileName)
        $invalidFileNameChars = [IO.Path]::GetInvalidFileNameChars()
        if ([string]::IsNullOrWhiteSpace($safeName) -or
            $safeName.IndexOfAny($invalidFileNameChars) -ge 0 -or
            $safeName -match '^(\.{1,2})$|[\. ]$') {
            Write-Log "Skipping an unsafe package filename returned by the resolver: '$($link.FileName)'" 'WARN'
            continue
        }

        $destination = Join-Path $Directory $safeName
        if (Test-Path -LiteralPath $destination -PathType Leaf) {
            try {
                $existingMetadata = Get-PackageMetadata -Path $destination -TargetArchitecture $Architecture
                if ($existingMetadata.ParseOK -and (Test-ArchitectureCompatible -Package $existingMetadata -TargetArchitecture $Architecture)) {
                    Write-Log "Already downloaded, manifest-validated, and architecture-compatible: $safeName" 'OK'
                    if (-not $saved.Contains($destination)) { $saved.Add($destination) }
                    continue
                }
            }
            catch { }
        }

        $partial = $destination + '.download'
        if (Test-Path -LiteralPath $partial) {
            Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
        }

        Write-Log "Downloading package $index/$($Links.Count): $safeName"
        $downloaded = $false

        for ($retry = 1; $retry -le 3 -and -not $downloaded; $retry++) {
            try {
                $downloadRequest = @{
                    Uri             = $link.Url
                    OutFile         = $partial
                    UseBasicParsing = $true
                    TimeoutSec      = 300
                    UserAgent       = $script:UserAgent
                    Headers         = @{ Accept = '*/*' }
                }
                Invoke-WebRequest @downloadRequest

                if (-not (Test-Path -LiteralPath $partial -PathType Leaf) -or
                    (Get-Item -LiteralPath $partial).Length -le 4096) {
                    throw 'The downloaded file was empty or unexpectedly small.'
                }

                $metadata = Get-PackageMetadata -Path $partial -TargetArchitecture $Architecture
                if (-not $metadata.ParseOK) {
                    throw "The download did not contain a valid compatible APPX/MSIX manifest: $($metadata.ParseError)"
                }
                if (-not (Test-ArchitectureCompatible -Package $metadata -TargetArchitecture $Architecture)) {
                    throw "The downloaded package architecture '$($metadata.Architecture)' is not compatible with '$Architecture'."
                }

                Move-Item -LiteralPath $partial -Destination $destination -Force
                $downloaded = $true
            }
            catch {
                Write-Log "Download attempt $retry failed for $($safeName): $($_.Exception.Message)" 'WARN'
                if (Test-Path -LiteralPath $partial) {
                    Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
                }
                if ($retry -lt 3) { Start-Sleep -Seconds (2 * $retry) }
            }
        }

        if ($downloaded) {
            $length = (Get-Item -LiteralPath $destination).Length
            Write-Log "Downloaded and manifest-validated $safeName ($([Math]::Round($length / 1MB, 2)) MB)." 'OK'
            if (-not $saved.Contains($destination)) { $saved.Add($destination) }
        }
        else {
            Write-Log "Could not obtain a valid package: $safeName" 'WARN'
        }
    }

    return $saved.ToArray()
}

function Get-IntelExecutablePath {
    param([Parameter(Mandatory = $true)]$Package)

    if ([string]::IsNullOrWhiteSpace([string]$Package.InstallLocation) -or
        -not (Test-Path -LiteralPath $Package.InstallLocation -PathType Container)) {
        return $null
    }

    $manifest = Get-AppxPackageManifest -Package $Package.PackageFullName -ErrorAction Stop
    $applicationNodes = $manifest.SelectNodes("//*[local-name()='Applications']/*[local-name()='Application']")
    if (-not $applicationNodes -or $applicationNodes.Count -eq 0) { return $null }

    $installRoot = [IO.Path]::GetFullPath($Package.InstallLocation)
    $installPrefix = $installRoot.TrimEnd([char[]]@([IO.Path]::DirectorySeparatorChar, [IO.Path]::AltDirectorySeparatorChar)) + [IO.Path]::DirectorySeparatorChar

    foreach ($applicationNode in $applicationNodes) {
        $applicationId = $applicationNode.GetAttribute('Id')
        $appListEntry = $applicationNode.GetAttribute('AppListEntry')
        if ([string]::IsNullOrWhiteSpace($applicationId) -or $appListEntry -ieq 'none') { continue }

        $manifestExecutable = $applicationNode.GetAttribute('Executable')
        if (-not [string]::IsNullOrWhiteSpace($manifestExecutable)) {
            try {
                $candidatePath = [IO.Path]::GetFullPath((Join-Path $installRoot $manifestExecutable))
                $isInsidePackage = $candidatePath.StartsWith($installPrefix, [StringComparison]::OrdinalIgnoreCase)
                if ($isInsidePackage -and [IO.Path]::GetFileName($candidatePath) -ieq 'IGCC.exe' -and
                    (Test-Path -LiteralPath $candidatePath -PathType Leaf)) {
                    return $candidatePath
                }
            }
            catch { }
        }
    }

    $rootExecutable = Join-Path $installRoot 'IGCC.exe'
    if (Test-Path -LiteralPath $rootExecutable -PathType Leaf) { return $rootExecutable }

    $discoveredExecutable = Get-ChildItem -LiteralPath $installRoot -Filter 'IGCC.exe' -File -Recurse -ErrorAction SilentlyContinue |
        Select-Object -First 1
    if ($discoveredExecutable) { return $discoveredExecutable.FullName }
    return $null
}

function New-IntelDesktopShortcut {
    param([Parameter(Mandatory = $true)]$Package)

    $manifest = Get-AppxPackageManifest -Package $Package.PackageFullName -ErrorAction Stop
    $applicationNodes = $manifest.SelectNodes("//*[local-name()='Applications']/*[local-name()='Application']")
    if (-not $applicationNodes -or $applicationNodes.Count -eq 0) {
        throw 'The installed package manifest does not declare a launchable application.'
    }

    $selectedApplication = $null
    foreach ($applicationNode in $applicationNodes) {
        $applicationId = $applicationNode.GetAttribute('Id')
        $appListEntry = $applicationNode.GetAttribute('AppListEntry')
        if ([string]::IsNullOrWhiteSpace($applicationId) -or $appListEntry -ieq 'none') { continue }
        $selectedApplication = $applicationNode
        break
    }
    if (-not $selectedApplication) {
        throw 'No Start-menu-visible application entry was found in the installed package.'
    }

    $executablePath = Get-IntelExecutablePath -Package $Package
    if ([string]::IsNullOrWhiteSpace($executablePath) -or
        -not (Test-Path -LiteralPath $executablePath -PathType Leaf)) {
        throw "Could not locate IGCC.exe inside the installed package: $($Package.InstallLocation)"
    }

    $desktopDirectory = [Environment]::GetFolderPath('DesktopDirectory')
    if ([string]::IsNullOrWhiteSpace($desktopDirectory)) {
        $desktopDirectory = [Environment]::GetFolderPath('Desktop')
    }
    if ([string]::IsNullOrWhiteSpace($desktopDirectory) -or
        -not (Test-Path -LiteralPath $desktopDirectory -PathType Container)) {
        throw 'The current user desktop folder could not be resolved.'
    }

    $shortcutPath = Join-Path $desktopDirectory 'Intel Graphics Command Center.lnk'
    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($shortcutPath)
    $shortcut.TargetPath = $executablePath
    $shortcut.Arguments = ''
    $shortcut.WorkingDirectory = Split-Path -LiteralPath $executablePath -Parent
    $shortcut.Description = 'Open Intel Graphics Command Center (IGCC.exe)'

    # Shell links accept .ico, EXE, and DLL icon resources. Store logo assets
    # are commonly PNG files, so do not incorrectly assign a PNG as an icon.
    $iconAssigned = $false
    $visualElements = $selectedApplication.SelectSingleNode("*[local-name()='VisualElements']")
    if ($visualElements) {
        $logoName = $visualElements.GetAttribute('Square44x44Logo')
        if (-not [string]::IsNullOrWhiteSpace($logoName)) {
            $logoPath = Join-Path $Package.InstallLocation $logoName
            if ([IO.Path]::GetExtension($logoPath) -ieq '.ico' -and
                (Test-Path -LiteralPath $logoPath -PathType Leaf)) {
                $shortcut.IconLocation = "$logoPath,0"
                $iconAssigned = $true
            }
        }
    }
    if (-not $iconAssigned) { $shortcut.IconLocation = "$executablePath,0" }

    $shortcut.Save()
    if (-not (Test-Path -LiteralPath $shortcutPath -PathType Leaf)) {
        throw 'The desktop shortcut could not be created.'
    }

    # Read the saved .lnk back to prove the target is IGCC.exe itself.
    $savedShortcut = $shell.CreateShortcut($shortcutPath)
    if ([IO.Path]::GetFullPath($savedShortcut.TargetPath) -ine [IO.Path]::GetFullPath($executablePath)) {
        throw 'The desktop shortcut was saved with an unexpected target path.'
    }

    return $shortcutPath
}
try {
    if ($PSVersionTable.PSVersion -lt [version]'5.1') {
        throw 'This installer requires Windows PowerShell 5.1 or later. Launch it with the Windows PowerShell 5.1 executable.'
    }

    Import-Module Appx -ErrorAction Stop
    foreach ($requiredCommand in @('Get-AppxPackage', 'Get-AppxPackageManifest', 'Add-AppxPackage')) {
        if (-not (Get-Command -Name $requiredCommand -ErrorAction SilentlyContinue)) {
            throw "Required Windows AppX command is unavailable: $requiredCommand. This Windows installation may not support MSIX/AppX deployment."
        }
    }

    New-Item -ItemType Directory -Path $DownloadDir -Force | Out-Null
    if (Test-Path -LiteralPath $LogPath) {
        Remove-Item -LiteralPath $LogPath -Force
    }

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $targetArchitecture = Get-NativeArchitecture

    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host ' Intel Graphics Command Center - Automatic Installer' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host ''

    Write-Log "Windows version: $([Environment]::OSVersion.Version)"
    Write-Log "PowerShell version: $($PSVersionTable.PSVersion)"
    Write-Log "Target architecture: $targetArchitecture"
    Write-Log "Download folder: $DownloadDir"
    Write-Log "Microsoft Store product: $StoreUrl"
    Write-Log 'WinGet and Microsoft App Installer are not used.'

    $currentlyInstalled = @(Get-AppxPackage -Name $ExpectedPackageName -ErrorAction SilentlyContinue)
    if ($currentlyInstalled.Count -gt 0) {
        Write-Log "Intel Graphics Command Center is already installed (version $($currentlyInstalled[0].Version)); checking for the current Store package." 'INFO'
    }

    $script:InstallerExitCode = 20
    Write-Log "Resolving Microsoft Store product $ProductId..."
    $storeLinks = @(Get-StorePackageLinks -ProductId $ProductId -Architecture $targetArchitecture)
    if ($storeLinks.Count -eq 0) {
        throw 'The package resolver did not return any compatible package links.'
    }

    $script:InstallerExitCode = 30
    Write-Host ''
    Write-Log "Downloading and validating $($storeLinks.Count) compatible package(s)..."
    $savedFiles = @(Save-StorePackages -Links $storeLinks -Directory $DownloadDir -Architecture $targetArchitecture)
    if ($savedFiles.Count -eq 0) {
        throw 'No package downloads passed manifest validation.'
    }

    Write-Log "Analyzing $($savedFiles.Count) validated package file(s)..." 'OK'
    $packageInfo = @()

    foreach ($packagePath in $savedFiles) {
        $info = Get-PackageMetadata -Path $packagePath -TargetArchitecture $targetArchitecture
        if (-not $info.ParseOK) {
            Write-Log "Skipping unreadable package manifest: $([IO.Path]::GetFileName($packagePath)) ($($info.ParseError))" 'WARN'
            continue
        }
        if (-not (Test-ArchitectureCompatible -Package $info -TargetArchitecture $targetArchitecture)) {
            Write-Log "Skipping incompatible package: $($info.FileName) [$($info.Architecture)]" 'WARN'
            continue
        }

        $packageInfo += $info
        $kind = if ($info.Framework) { 'framework' } else { 'application/package' }
        Write-Log "Detected $kind package: $($info.Name) $($info.Version) [$($info.Architecture)]"
    }

    $mainCandidates = @($packageInfo | Where-Object {
        $_.Name -ieq $ExpectedPackageName
    })
    if ($mainCandidates.Count -eq 0) {
        throw 'The Intel Graphics Command Center application bundle was not found among the validated downloads.'
    }

    $mainSortProperties = @(
        @{ Expression = { $_.Version }; Descending = $true }
        @{ Expression = { if ($_.FileName -match '(?i)\.(appxbundle|msixbundle)$') { 1 } else { 0 } }; Descending = $true }
        @{ Expression = { Get-ArchitectureRank -PackageArchitecture $_.Architecture -TargetArchitecture $targetArchitecture }; Descending = $false }
    )
    $main = $mainCandidates | Sort-Object -Property $mainSortProperties | Select-Object -First 1

    Write-Host ''
    Write-Log "Main application package: $($main.Name) $($main.Version)"

    $installedPackage = $currentlyInstalled |
        Sort-Object Version -Descending |
        Select-Object -First 1
    $skipInstall = $false

    if ($installedPackage -and ([version]$installedPackage.Version -ge [version]$main.Version)) {
        $existingExecutable = $null
        try { $existingExecutable = Get-IntelExecutablePath -Package $installedPackage }
        catch { Write-Log "Could not inspect the installed app manifest: $($_.Exception.Message)" 'WARN' }

        if ($existingExecutable -and (Test-Path -LiteralPath $existingExecutable -PathType Leaf)) {
            $skipInstall = $true
            Write-Log "Installed version $($installedPackage.Version) is equal to or newer than downloaded version $($main.Version); IGCC.exe exists. Skipping reinstall/downgrade." 'OK'
        }
        else {
            Write-Log 'The installed package is missing IGCC.exe or its package registration is damaged. Attempting to re-register the existing package without downgrading it.' 'WARN'
            $existingManifestPath = Join-Path $installedPackage.InstallLocation 'AppxManifest.xml'
            if (Test-Path -LiteralPath $existingManifestPath -PathType Leaf) {
                try {
                    Add-AppxPackage -Path $existingManifestPath -Register -DisableDevelopmentMode -ErrorAction Stop
                    Start-Sleep -Seconds 2
                    $installedPackage = Get-AppxPackage -Name $ExpectedPackageName -ErrorAction SilentlyContinue |
                        Sort-Object Version -Descending |
                        Select-Object -First 1
                    if ($installedPackage) {
                        $existingExecutable = Get-IntelExecutablePath -Package $installedPackage
                        if ($existingExecutable -and (Test-Path -LiteralPath $existingExecutable -PathType Leaf)) {
                            $skipInstall = $true
                            Write-Log 'Existing package registration was repaired successfully.' 'OK'
                        }
                    }
                }
                catch {
                    Write-Log "Re-registration attempt failed: $($_.Exception.Message)" 'WARN'
                }
            }

            if (-not $skipInstall -and $installedPackage -and
                ([version]$installedPackage.Version -gt [version]$main.Version)) {
                throw 'A newer Intel Graphics Command Center version is installed, but IGCC.exe is missing. The downloaded Store package is older, so the installer will not downgrade it. Use Settings > Apps > Intel Graphics Command Center > Advanced options > Repair, then rerun this installer.'
            }
        }
    }

    if (-not $skipInstall) {
        $script:InstallerExitCode = 40
        $requiredDependencies = @($main.Dependencies)
        if ($requiredDependencies.Count -eq 0) {
            Write-Log 'The main manifest declares no required PackageDependency entries.' 'INFO'
        }

        $dependencyTargetArchitecture = [string]$main.Architecture
        if ([string]::IsNullOrWhiteSpace($dependencyTargetArchitecture) -or $dependencyTargetArchitecture -eq 'neutral') {
            $dependencyTargetArchitecture = $targetArchitecture
        }
        Write-Log "Framework dependency architecture: $dependencyTargetArchitecture"
        $dependencyResolution = Resolve-RequiredDependencies -MainPackage $main -PackageCatalog $packageInfo -TargetArchitecture $dependencyTargetArchitecture
        if ($dependencyResolution.Missing.Count -gt 0) {
            Write-Log ('Missing required dependencies: ' + ($dependencyResolution.Missing -join '; ')) 'ERROR'
            throw 'One or more required framework dependencies (including transitive dependencies) could not be resolved. The main app was not installed.'
        }

        $dependencyPaths = @($dependencyResolution.Paths)
        Write-Log "Required dependency package files selected (including transitive dependencies): $($dependencyPaths.Count)"
        Write-Log 'Installing the application with its manifest-matched dependencies...'

        $installParameters = @{
            Path        = $main.Path
            ErrorAction = 'Stop'
        }
        if ($dependencyPaths.Count -gt 0) {
            $installParameters.DependencyPath = [string[]]$dependencyPaths
        }
        try {
            Add-AppxPackage @installParameters
        }
        catch {
            $deploymentError = $_
            $activityText = ''
            if ($deploymentError.Exception -and $deploymentError.Exception.PSObject.Properties['ActivityId']) {
                $activityText = [string]$deploymentError.Exception.ActivityId
            }
            if ([string]::IsNullOrWhiteSpace($activityText)) {
                $activityMatch = [regex]::Match(
                    [string]$deploymentError.Exception.Message,
                    '(?i)([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})'
                )
                if ($activityMatch.Success) { $activityText = $activityMatch.Groups[1].Value }
            }
            $activityGuid = [Guid]::Empty
            if ([Guid]::TryParse($activityText, [ref]$activityGuid)) {
                try {
                    Write-Log "Collecting AppX deployment diagnostics for activity $activityGuid..." 'WARN'
                    $deploymentLog = @(Get-AppxLog -ActivityID $activityGuid -ErrorAction Stop | Select-Object -Last 60)
                    foreach ($deploymentEntry in $deploymentLog) {
                        if (-not [string]::IsNullOrWhiteSpace([string]$deploymentEntry.Message)) {
                            Write-Log "AppX deployment: $($deploymentEntry.Message)" 'WARN'
                        }
                    }
                }
                catch {
                    Write-Log "Could not retrieve AppX deployment log: $($_.Exception.Message)" 'WARN'
                }
            }
            throw
        }

        for ($verifyAttempt = 0; $verifyAttempt -lt 20; $verifyAttempt++) {
            $installedPackage = Get-AppxPackage -Name $ExpectedPackageName -ErrorAction SilentlyContinue |
                Sort-Object Version -Descending |
                Select-Object -First 1
            if ($installedPackage -and ([version]$installedPackage.Version -ge [version]$main.Version)) { break }
            Start-Sleep -Seconds 1
        }
    }
    $script:InstallerExitCode = 50
    if (-not $installedPackage) {
        throw 'Windows did not report the Intel Graphics Command Center package as installed after the install workflow.'
    }
    if (-not $skipInstall -and ([version]$installedPackage.Version -lt [version]$main.Version)) {
        throw "Windows reports version $($installedPackage.Version), which is older than the requested package version $($main.Version)."
    }

    $installedExecutable = Get-IntelExecutablePath -Package $installedPackage
    if ([string]::IsNullOrWhiteSpace($installedExecutable) -or
        -not (Test-Path -LiteralPath $installedExecutable -PathType Leaf)) {
        throw 'Windows reports the app package installed, but IGCC.exe could not be verified inside its package directory.'
    }

    Write-Log "Installation state verified. Installed version: $($installedPackage.Version)" 'OK'
    Write-Log "Verified Intel executable: $installedExecutable" 'OK'

    # Shortcut creation intentionally occurs only after Windows confirms installation.
    $desktopShortcut = New-IntelDesktopShortcut -Package $installedPackage
    Write-Log "Desktop shortcut created: $desktopShortcut" 'OK'

    Write-Host ''
    Write-Host '[SUCCESS] Intel Graphics Command Center is installed.' -ForegroundColor Green
    Write-Host "Desktop shortcut: $desktopShortcut" -ForegroundColor Cyan
    Write-Host "Downloaded packages: $DownloadDir" -ForegroundColor Cyan
    Write-Host "Installation log: $LogPath" -ForegroundColor Gray
    exit 0
}
catch {
    $failureMessage = $_.Exception.Message
    $failureHResult = ('0x{0:X8}' -f $_.Exception.HResult)
    $exitCode = [int]$script:InstallerExitCode
    try { Write-Log "$failureMessage (HRESULT $failureHResult; installer exit code $exitCode)" 'ERROR' }
    catch { Write-Host "[ERROR] $failureMessage" -ForegroundColor Red }

    Write-Host ''
    Write-Host 'Downloaded package files have been retained for inspection.' -ForegroundColor Yellow
    Write-Host "Package folder: $DownloadDir" -ForegroundColor Gray
    Write-Host "Log: $LogPath" -ForegroundColor Gray
    Write-Host 'Intel installation guidance:' -ForegroundColor Gray
    Write-Host 'https://www.intel.com/content/www/us/en/support/articles/000055840/graphics/processor-graphics.html' -ForegroundColor Gray
    Write-Host "Microsoft Store listing: $StoreUrl" -ForegroundColor Gray
    Write-Host "Installer exit code: $exitCode" -ForegroundColor Yellow
    exit $exitCode
}
