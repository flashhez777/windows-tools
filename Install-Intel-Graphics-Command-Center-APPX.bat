@echo off
setlocal EnableExtensions
chcp 65001 >nul
title Intel Graphics Command Center - Automatic APPX Installer
color 0B

echo.
echo  ============================================================
echo   Intel Graphics Command Center - Automatic APPX/MSIX Installer
echo  ============================================================
echo.
echo  Automatically resolves and downloads Store APPX/MSIX packages.
echo  Then detects and installs required framework dependencies.
echo  WinGet and Microsoft App Installer are NOT required.
echo.

set "SELF=%~f0"
set "PS1=%TEMP%\IntelGCC-WebsiteInstaller-%RANDOM%-%RANDOM%.ps1"

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -Command "$ErrorActionPreference='Stop'; $f=[IO.File]::ReadAllText($env:SELF); $m=([char]35)+'===POWERSHELL-SCRIPT==='; $i=$f.IndexOf($m); if($i -lt 0){exit 90}; $s=$f.Substring($i+$m.Length).TrimStart([char[]]@(13,10)); Set-Content -LiteralPath $env:PS1 -Value $s -Encoding UTF8"
if errorlevel 1 (
    echo.
    echo [ERROR] Could not extract the embedded PowerShell installer.
    set "RESULT=90"
    goto cleanup
)

powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%PS1%"
set "RESULT=%ERRORLEVEL%"

:cleanup
if exist "%PS1%" del /f /q "%PS1%" >nul 2>&1
set "PS1="
set "SELF="
echo.
if not "%RESULT%"=="0" (
    echo [FAILED] Installer exited with code %RESULT%.
) else (
    echo [DONE] Installation workflow finished.
)
echo.
pause
exit /b %RESULT%

#===POWERSHELL-SCRIPT===
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch { }
[Net.ServicePointManager]::Expect100Continue = $false

$AppId = '9PLFNLNT3G5G'
$StoreUrl = "https://apps.microsoft.com/detail/$AppId"
$ResolverSite = 'https://store.rg-adguard.net/'
$DownloadDir = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads\Intel-Graphics-Command-Center-Package'
$LogPath = Join-Path $DownloadDir 'Install-Intel-GCC.log'

function Write-Log {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [ValidateSet('INFO','OK','WARN','ERROR')][string]$Level = 'INFO'
    )
    $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $line = "[$stamp][$Level] $Message"
    Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8
    $color = switch ($Level) {
        'OK'    { 'Green' }
        'WARN'  { 'Yellow' }
        'ERROR' { 'Red' }
        default { 'Gray' }
    }
    Write-Host $line -ForegroundColor $color
}

function Read-ZipEntryText {
    param(
        [Parameter(Mandatory = $true)]$Archive,
        [Parameter(Mandatory = $true)][string]$EntryName
    )
    $entry = $Archive.Entries | Where-Object {
        [IO.Path]::GetFileName($_.FullName) -ieq $EntryName
    } | Select-Object -First 1
    if (-not $entry) { return $null }
    $stream = $entry.Open()
    try {
        $reader = New-Object IO.StreamReader($stream)
        try { return $reader.ReadToEnd() }
        finally { $reader.Dispose() }
    }
    finally { $stream.Dispose() }
}

function Convert-ManifestXmlToInfo {
    param([Parameter(Mandatory = $true)][string]$XmlText)
    try { [xml]$xml = $XmlText } catch { return $null }
    $identity = $xml.SelectSingleNode("//*[local-name()='Identity']")
    if (-not $identity) { return $null }

    $name = $identity.GetAttribute('Name')
    $versionText = $identity.GetAttribute('Version')
    $architecture = $identity.GetAttribute('ProcessorArchitecture')
    if ([string]::IsNullOrWhiteSpace($architecture)) {
        $architecture = $identity.GetAttribute('Architecture')
    }
    $version = [version]'0.0'
    if (-not [string]::IsNullOrWhiteSpace($versionText)) {
        try { $version = [version]$versionText } catch { }
    }

    $frameworkNode = $xml.SelectSingleNode("//*[local-name()='Properties']/*[local-name()='Framework']")
    $isFramework = $false
    if ($frameworkNode -and $frameworkNode.InnerText.Trim() -match '^(?i:true)$') {
        $isFramework = $true
    }

    $deps = @()
    foreach ($node in $xml.SelectNodes("//*[local-name()='PackageDependency']")) {
        $depName = $node.GetAttribute('Name')
        if ([string]::IsNullOrWhiteSpace($depName)) { continue }
        $minText = $node.GetAttribute('MinVersion')
        $minVersion = [version]'0.0'
        if (-not [string]::IsNullOrWhiteSpace($minText)) {
            try { $minVersion = [version]$minText } catch { }
        }
        $deps += [pscustomobject]@{ Name = $depName; MinVersion = $minVersion }
    }

    return [pscustomobject]@{
        Name = $name
        Version = $version
        Architecture = $architecture.ToLowerInvariant()
        Framework = $isFramework
        Dependencies = @($deps)
    }
}

function Get-PackageMetadata {
    param([Parameter(Mandatory = $true)][string]$Path)
    $result = [pscustomobject]@{
        Path = $Path
        FileName = [IO.Path]::GetFileName($Path)
        Name = ''
        Version = [version]'0.0'
        Architecture = ''
        Framework = $false
        Dependencies = @()
        ParseOK = $false
    }

    $archive = $null
    try {
        $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
        $manifestText = Read-ZipEntryText -Archive $archive -EntryName 'AppxManifest.xml'
        if ($manifestText) {
            $info = Convert-ManifestXmlToInfo -XmlText $manifestText
            if ($info) {
                $result.Name = $info.Name
                $result.Version = $info.Version
                $result.Architecture = $info.Architecture
                $result.Framework = $info.Framework
                $result.Dependencies = @($info.Dependencies)
                $result.ParseOK = $true
            }
        }

        # Bundles contain an AppxBundleManifest.xml and nested APPX/MSIX payloads.
        $bundleText = Read-ZipEntryText -Archive $archive -EntryName 'AppxBundleManifest.xml'
        if ($bundleText) {
            $bundleInfo = Convert-ManifestXmlToInfo -XmlText $bundleText
            if ($bundleInfo) {
                if (-not $result.Name) { $result.Name = $bundleInfo.Name }
                if ($result.Version -eq [version]'0.0') { $result.Version = $bundleInfo.Version }
                if (-not $result.Architecture) { $result.Architecture = $bundleInfo.Architecture }
            }

            [xml]$bundleXml = $bundleText
            foreach ($packageNode in $bundleXml.SelectNodes("//*[local-name()='Package']")) {
                $payloadName = $packageNode.GetAttribute('FileName')
                if ([string]::IsNullOrWhiteSpace($payloadName)) { continue }
                $payloadEntry = $archive.GetEntry($payloadName)
                if (-not $payloadEntry) {
                    $payloadLeaf = [IO.Path]::GetFileName($payloadName)
                    $payloadEntry = $archive.Entries | Where-Object { [IO.Path]::GetFileName($_.FullName) -ieq $payloadLeaf } | Select-Object -First 1
                }
                if (-not $payloadEntry) { continue }

                $payloadStream = $payloadEntry.Open()
                $memory = New-Object IO.MemoryStream
                try {
                    $payloadStream.CopyTo($memory)
                    $memory.Position = 0
                    $innerArchive = New-Object System.IO.Compression.ZipArchive($memory, [System.IO.Compression.ZipArchiveMode]::Read, $true)
                    try {
                        $innerManifest = Read-ZipEntryText -Archive $innerArchive -EntryName 'AppxManifest.xml'
                        if ($innerManifest) {
                            $innerInfo = Convert-ManifestXmlToInfo -XmlText $innerManifest
                            if ($innerInfo) {
                                $result.ParseOK = $true
                                if ($innerInfo.Framework) { $result.Framework = $true }
                                if ($innerInfo.Dependencies.Count -gt 0) {
                                    $result.Dependencies += @($innerInfo.Dependencies)
                                }
                                if (-not $result.Name) { $result.Name = $innerInfo.Name }
                                if ($result.Version -eq [version]'0.0') { $result.Version = $innerInfo.Version }
                                if (-not $result.Architecture) { $result.Architecture = $innerInfo.Architecture }
                            }
                        }
                    }
                    finally { $innerArchive.Dispose() }
                }
                finally {
                    $payloadStream.Dispose()
                    $memory.Dispose()
                }
            }
        }
    }
    catch {
        # A non-ZIP, encrypted, or damaged file is ignored and reported by caller.
    }
    finally {
        if ($archive) { $archive.Dispose() }
    }

    if (-not $result.Name) {
        if ($result.FileName -match '(?i)^(?<n>[^_]+(?:\.[^_]+)?)_\d') {
            $result.Name = $Matches.n
        }
    }
    $result.Dependencies = @($result.Dependencies | Group-Object Name | ForEach-Object {
        $_.Group | Sort-Object MinVersion -Descending | Select-Object -First 1
    })
    return $result
}

function Test-ArchitectureCompatible {
    param($Package, [string]$TargetArch)
    $pkgArch = [string]$Package.Architecture
    if ([string]::IsNullOrWhiteSpace($pkgArch) -or $pkgArch -eq 'neutral') { return $true }
    if ($pkgArch -eq $TargetArch) { return $true }
    return $false
}


function Get-StorePackageLinks {
    param(
        [Parameter(Mandatory = $true)][string]$ProductId,
        [Parameter(Mandatory = $true)][string]$Architecture
    )

    $baseUri = 'https://store.rg-adguard.net/'
    $apiUri = 'https://store.rg-adguard.net/api/GetFiles'
    $userAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/158.0.0.0 Safari/537.36 Edg/158.0.0.0'
    $headers = @{
        Accept = 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8'
        'Accept-Language' = 'en-US,en;q=0.9'
        Referer = $baseUri
        Origin = 'https://store.rg-adguard.net'
        'Upgrade-Insecure-Requests' = '1'
        'Cache-Control' = 'no-cache'
    }

    # Cloudflare-protected deployments require a first-party session cookie.
    # Use a fresh session per retry and the same session for the POST request.
    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
        try {
            Write-Log "Requesting Store package links (attempt $attempt/3)..."
            $null = Invoke-WebRequest -Uri $baseUri -Method Get -Headers $headers -UserAgent $userAgent -WebSession $session -UseBasicParsing -TimeoutSec 40

            if ($attempt -eq 2) {
                # Some versions of the website accept the full Store URL more reliably than a bare Product ID.
                $storeProductUrl = 'https://www.microsoft.com/store/productId/' + $ProductId
                $form = 'type=url&url=' + [uri]::EscapeDataString($storeProductUrl) + '&ring=Retail&lang=en-US'
                Write-Log 'Retrying lookup with the full Microsoft Store product URL...'
            }
            else {
                $form = 'type=ProductId&url=' + [uri]::EscapeDataString($ProductId) + '&ring=Retail&lang=en-US'
            }
            $response = Invoke-WebRequest -Uri $apiUri -Method Post -Headers $headers -UserAgent $userAgent -WebSession $session -ContentType 'application/x-www-form-urlencoded' -Body $form -UseBasicParsing -TimeoutSec 60
            $html = [string]$response.Content

            if ([string]::IsNullOrWhiteSpace($html)) {
                throw 'Store link service returned an empty response.'
            }
            if ($html -match '(?is)Just a moment|cf-chl-|Attention Required!|Cloudflare Ray ID') {
                throw 'The Store link website returned a Cloudflare challenge instead of package results.'
            }

            $found = New-Object System.Collections.Generic.List[object]
            $anchorPattern = '(?is)<a\b[^>]*href\s*=\s*["''](?<url>[^"'']+)["''][^>]*>(?<text>.*?)</a>'
            foreach ($match in [regex]::Matches($html, $anchorPattern)) {
                $href = [System.Net.WebUtility]::HtmlDecode($match.Groups['url'].Value.Trim())
                $label = [System.Net.WebUtility]::HtmlDecode(($match.Groups['text'].Value -replace '<[^>]+>', '').Trim())
                if ([string]::IsNullOrWhiteSpace($href)) { continue }

                try {
                    $absoluteUri = [uri]::new([uri]$baseUri, $href)
                }
                catch { continue }

                $candidateName = $label
                if ([string]::IsNullOrWhiteSpace($candidateName) -or $candidateName -notmatch '(?i)\.(appx|appxbundle|msix|msixbundle)$') {
                    $candidateName = [uri]::UnescapeDataString([IO.Path]::GetFileName($absoluteUri.AbsolutePath))
                }
                $candidateName = [IO.Path]::GetFileName($candidateName)
                if ($candidateName -match '(?i)\.(eappx|eappxbundle|emsix|emsixbundle)$') { continue }
                if ($candidateName -notmatch '(?i)\.(appx|appxbundle|msix|msixbundle)$') { continue }

                # Keep packages matching this computer and neutral/resource packages.
                $archMatch = [regex]::Match($candidateName, '(?i)_(x64|x86|arm64|arm|neutral)_')
                if ($archMatch.Success) {
                    $fileArch = $archMatch.Groups[1].Value.ToLowerInvariant()
                    if ($fileArch -notin @($Architecture, 'neutral')) { continue }
                }

                $found.Add([pscustomobject]@{
                    Url = $absoluteUri.AbsoluteUri
                    FileName = $candidateName
                })
            }

            $unique = @($found | Sort-Object FileName, Url -Unique)
            if ($unique.Count -gt 0) {
                Write-Log "Store website returned $($unique.Count) compatible APPX/MSIX package link(s)." 'OK'
                return $unique
            }

            $preview = ($html -replace '\s+', ' ').Trim()
            if ($preview.Length -gt 700) { $preview = $preview.Substring(0, 700) }
            Write-Log "The website responded, but no package anchors were parsed. Response preview: $preview" 'WARN'
            throw 'The Store website did not return recognizable APPX/MSIX package links.'
        }
        catch {
            $message = $_.Exception.Message
            Write-Log "Store link lookup attempt $attempt failed: $message" 'WARN'
            if ($attempt -lt 3) {
                Start-Sleep -Seconds ([Math]::Min(8, 2 * $attempt))
            }
        }
    }

    throw 'Unable to retrieve package links from the Store package website after three attempts. The service may be blocking the current network or may have changed its response.'
}

function Save-StorePackages {
    param(
        [Parameter(Mandatory = $true)][object[]]$Links,
        [Parameter(Mandatory = $true)][string]$Directory
    )

    $saved = New-Object System.Collections.Generic.List[string]
    $index = 0
    foreach ($link in $Links) {
        $index++
        $safeName = [IO.Path]::GetFileName([string]$link.FileName)
        if ([string]::IsNullOrWhiteSpace($safeName)) { continue }
        $destination = Join-Path $Directory $safeName

        if ((Test-Path -LiteralPath $destination) -and (Get-Item -LiteralPath $destination).Length -gt 4096) {
            try {
                $existingMeta = Get-PackageMetadata -Path $destination
                if ($existingMeta.ParseOK) {
                    Write-Log "Already downloaded; keeping $safeName" 'OK'
                    if (-not $saved.Contains($destination)) { $saved.Add($destination) }
                    continue
                }
            }
            catch { }
        }

        $partial = $destination + '.download'
        if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue }
        Write-Log "Downloading package $index/$($Links.Count): $safeName"
        $downloaded = $false

        for ($retry = 1; $retry -le 3 -and -not $downloaded; $retry++) {
            try {
                Invoke-WebRequest -Uri $link.Url -OutFile $partial -UseBasicParsing -TimeoutSec 300 -UserAgent 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36' -Headers @{ Accept = '*/*' }
                if ((Test-Path -LiteralPath $partial) -and (Get-Item -LiteralPath $partial).Length -gt 4096) {
                    $meta = Get-PackageMetadata -Path $partial
                    if ($meta.ParseOK) {
                        Move-Item -LiteralPath $partial -Destination $destination -Force
                        $downloaded = $true
                    }
                    else {
                        throw 'Downloaded file did not contain a readable APPX/MSIX manifest.'
                    }
                }
                else {
                    throw 'Downloaded file was empty or unexpectedly small.'
                }
            }
            catch {
                Write-Log "Download attempt $retry failed for $safeName`: $($_.Exception.Message)" 'WARN'
                if (Test-Path -LiteralPath $partial) { Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue }
                if ($retry -lt 3) { Start-Sleep -Seconds (2 * $retry) }
            }
        }

        if ($downloaded) {
            $length = (Get-Item -LiteralPath $destination).Length
            Write-Log "Downloaded and validated $safeName ($([Math]::Round($length / 1MB, 2)) MB)." 'OK'
            if (-not $saved.Contains($destination)) { $saved.Add($destination) }
        }
        else {
            Write-Log "Could not download a valid package: $safeName" 'WARN'
        }
    }

    return @($saved.ToArray())
}

try {
    New-Item -ItemType Directory -Path $DownloadDir -Force | Out-Null
    if (Test-Path -LiteralPath $LogPath) { Remove-Item -LiteralPath $LogPath -Force }

    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $nativeArch = $env:PROCESSOR_ARCHITEW6432
    if ([string]::IsNullOrWhiteSpace($nativeArch)) { $nativeArch = $env:PROCESSOR_ARCHITECTURE }
    if ($nativeArch -match '(?i)ARM64') { $targetArch = 'arm64' }
    elseif ([Environment]::Is64BitOperatingSystem) { $targetArch = 'x64' }
    else { $targetArch = 'x86' }

    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host ' Intel Graphics Command Center - Automatic APPX/MSIX Installer' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host ''
    Write-Log "Target architecture: $targetArch"
    Write-Log "Package folder: $DownloadDir"
    Write-Log 'No WinGet or manual browser download is required.'

    $existing = Get-AppxPackage -Name 'AppUp.IntelGraphicsExperience' -ErrorAction SilentlyContinue
    if ($existing) {
        Write-Log "An Intel Graphics Command Center package is already installed (version $($existing.Version)); continuing with package update/reinstall." 'INFO'
    }

    # Resolve the official Store product ID through the package website automatically,
    # then download every compatible app/framework package before installing anything.
    Write-Log "Resolving Microsoft Store product $AppId through the package website..."
    $storeLinks = @(Get-StorePackageLinks -ProductId $AppId -Architecture $targetArch)
    if ($storeLinks.Count -eq 0) {
        throw 'No compatible APPX/MSIX package links were returned by the Store package website.'
    }

    Write-Host ''
    Write-Log "Automatically downloading $($storeLinks.Count) compatible APPX/MSIX package(s)..."
    $savedFiles = @(Save-StorePackages -Links $storeLinks -Directory $DownloadDir)
    if ($savedFiles.Count -eq 0) {
        throw 'The Store website returned package links, but none of the APPX/MSIX downloads could be validated.'
    }

    Write-Log "Validated $($savedFiles.Count) package file(s). Beginning manifest and dependency analysis..." 'OK'

    $packageFiles = @(Get-ChildItem -LiteralPath $DownloadDir -File -Recurse | Where-Object {
        $_.Extension.ToLowerInvariant() -in @('.appx','.appxbundle','.msix','.msixbundle') -and
        $_.Name -notmatch '(?i)^e.*\.(appx|appxbundle|msix|msixbundle)$' -and
        $_.Name -notmatch '(?i)\.partial$'
    })

    if ($packageFiles.Count -eq 0) {
        throw "No APPX/MSIX files were found in '$DownloadDir'. Download the app bundle and its dependencies from the website, then rerun this BAT."
    }

    Write-Host ''
    Write-Log "Found $($packageFiles.Count) APPX/MSIX package file(s). Inspecting package manifests..."
    $packageInfo = @()
    foreach ($file in $packageFiles) {
        $info = Get-PackageMetadata -Path $file.FullName
        if (-not $info.ParseOK) {
            Write-Log "Could not read a package manifest from $($file.Name); it will not be selected automatically." 'WARN'
            continue
        }
        if (-not (Test-ArchitectureCompatible -Package $info -TargetArch $targetArch)) {
            Write-Log "Skipping incompatible architecture package: $($file.Name) [$($info.Architecture)]" 'WARN'
            continue
        }
        $packageInfo += $info
        $kind = if ($info.Framework) { 'framework' } else { 'application/package' }
        Write-Log "Detected $kind package: $($info.Name) $($info.Version) [$($info.Architecture)]"
    }

    $mainCandidates = @($packageInfo | Where-Object {
        $_.Name -ieq 'AppUp.IntelGraphicsExperience' -or $_.FileName -match '(?i)IntelGraphicsExperience'
    })
    if ($mainCandidates.Count -eq 0) {
        throw 'The Intel Graphics Command Center package was not found. Make sure its .appxbundle/.msixbundle was downloaded, not just its dependencies.'
    }
    $main = $mainCandidates | Sort-Object Version -Descending | Select-Object -First 1

    $requiredDeps = @($main.Dependencies)
    if ($requiredDeps.Count -eq 0) {
        Write-Log 'No PackageDependency entries were readable in the main manifest. Using detected framework packages as a fallback.' 'WARN'
        $requiredDeps = @($packageInfo | Where-Object { $_.Framework } | ForEach-Object {
            [pscustomobject]@{ Name = $_.Name; MinVersion = [version]'0.0' }
        } | Group-Object Name | ForEach-Object { $_.Group | Select-Object -First 1 })
    }

    $dependencyPaths = @()
    $missingDependencies = @()
    foreach ($dependency in $requiredDeps) {
        $alreadyInstalled = @(Get-AppxPackage -Name $dependency.Name -ErrorAction SilentlyContinue | Where-Object {
            try { [version]$_.Version -ge [version]$dependency.MinVersion } catch { $false }
        })
        if ($alreadyInstalled.Count -gt 0) {
            Write-Log "Dependency already installed: $($dependency.Name) $($alreadyInstalled[0].Version)" 'OK'
            continue
        }

        $matching = @($packageInfo | Where-Object {
            $_.Framework -and $_.Name -ieq $dependency.Name -and $_.Version -ge [version]$dependency.MinVersion
        } | Sort-Object Version -Descending)
        if ($matching.Count -eq 0) {
            $missingDependencies += "$($dependency.Name) (minimum $($dependency.MinVersion))"
            continue
        }
        $selectedDependency = $matching[0]
        if ($dependencyPaths -notcontains $selectedDependency.Path) {
            $dependencyPaths += $selectedDependency.Path
        }
        Write-Log "Selected dependency: $($selectedDependency.Name) $($selectedDependency.Version)" 'OK'
    }

    if ($missingDependencies.Count -gt 0) {
        Write-Host ''
        Write-Log ('Missing required dependencies: ' + ($missingDependencies -join '; ')) 'ERROR'
        Write-Host 'The website response did not contain every framework required by the app. Check the log for the missing package names.' -ForegroundColor Yellow
        throw 'One or more required framework dependencies are missing; the main app was not installed.'
    }

    Write-Host ''
    Write-Log "Main application: $($main.Name) $($main.Version)"
    Write-Log "Required dependency package files selected: $($dependencyPaths.Count)"
    Write-Log 'Installing the application and its manifest-matched dependencies...' 

    if ($dependencyPaths.Count -gt 0) {
        Add-AppxPackage -Path $main.Path -DependencyPath $dependencyPaths -ErrorAction Stop
    }
    else {
        Add-AppxPackage -Path $main.Path -ErrorAction Stop
    }

    Start-Sleep -Seconds 2
    $installed = Get-AppxPackage -Name 'AppUp.IntelGraphicsExperience' -ErrorAction SilentlyContinue
    if (-not $installed) {
        $installed = Get-AppxPackage -ErrorAction SilentlyContinue | Where-Object { $_.Name -match 'IntelGraphicsExperience' } | Select-Object -First 1
    }
    if ($installed) {
        Write-Log "Intel Graphics Command Center installed successfully. Version: $($installed.Version)" 'OK'
    }
    else {
        Write-Log 'Add-AppxPackage completed, but the expected package name was not returned by Get-AppxPackage. Check Start > All apps.' 'WARN'
    }

    Write-Host ''
    Write-Host '[SUCCESS] Installation command completed.' -ForegroundColor Green
    Write-Host "Downloaded files retained in: $DownloadDir" -ForegroundColor Cyan
    Write-Host "Log: $LogPath" -ForegroundColor Gray
    exit 0
}
catch {
    Write-Host ''
    Write-Log $_.Exception.Message 'ERROR'
    Write-Host ''
    Write-Host 'No downloaded package files were deleted.' -ForegroundColor Yellow
    Write-Host "Package folder: $DownloadDir" -ForegroundColor Gray
    Write-Host "Log: $LogPath" -ForegroundColor Gray
    Write-Host 'Official Intel compatibility and installation guidance:' -ForegroundColor Gray
    Write-Host 'https://www.intel.com/content/www/us/en/support/articles/000055840/graphics/processor-graphics.html' -ForegroundColor Gray
    Write-Host 'Microsoft Store listing: https://apps.microsoft.com/detail/9PLFNLNT3G5G' -ForegroundColor Gray
    exit 1
}
