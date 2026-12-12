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

goto :cleanup

:cleanup
if defined PS1 if exist "%PS1%" del /f /q "%PS1%" >nul 2>&1
set "PS1="
set "SELF="
set "POWERSHELL="
echo.
if not "%RESULT%"=="0" (
    echo [FAILED] Installer exited with code %RESULT%.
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
$UserAgent = 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 Chrome/131.0.0.0 Safari/537.36'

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
    $a=$env:PROCESSOR_ARCHITEW6432;if(-not $a){$a=$env:PROCESSOR_ARCHITECTURE}
    switch -Regex ($a) {'(?i)^ARM64$'{return 'arm64'}'(?i)^AMD64$'{return 'x64'}'(?i)^x86$'{return 'x86'}'(?i)^ARM$'{return 'arm'}default{if([Environment]::Is64BitOperatingSystem){return 'x64'};return 'x86'}}
}
function Get-CompatibleArchitectures {
    param([Parameter(Mandatory=$true)][string]$TargetArchitecture)
    switch($TargetArchitecture.ToLowerInvariant()){'arm64'{if([Environment]::OSVersion.Version.Build -ge 22000){return @('arm64','x64','x86','neutral')};return @('arm64','x86','neutral')}'x64'{return @('x64','x86','neutral')}'x86'{return @('x86','neutral')}'arm'{return @('arm','neutral')}default{return @('neutral')}}
}
function Get-ArchitectureRank {
    param([Parameter(Mandatory=$true)][string]$PackageArchitecture,[Parameter(Mandatory=$true)][string]$TargetArchitecture)
    $a=@(Get-CompatibleArchitectures -TargetArchitecture $TargetArchitecture);$i=[Array]::IndexOf($a,$PackageArchitecture.ToLowerInvariant());if($i -lt 0){return 999};return $i
}
function Read-ZipEntryText {
    param([Parameter(Mandatory=$true)]$Archive,[Parameter(Mandatory=$true)][string]$EntryName)
    $entry=$Archive.Entries | Where-Object {$_.FullName -ieq $EntryName} | Select-Object -First 1
    if(-not $entry){return $null};$stream=$entry.Open()
    try{$reader=New-Object IO.StreamReader($stream);try{return $reader.ReadToEnd()}finally{$reader.Dispose()}}finally{$stream.Dispose()}
}
function Convert-ManifestXmlToInfo {
    param([Parameter(Mandatory=$true)][string]$XmlText)
    try{$xml=New-Object System.Xml.XmlDocument;$xml.XmlResolver=$null;$xml.LoadXml($XmlText)}catch{return $null}
    $id=$xml.SelectSingleNode("//*[local-name()='Identity']");if(-not $id){return $null}
    $name=$id.GetAttribute('Name');$publisher=$id.GetAttribute('Publisher');$vt=$id.GetAttribute('Version')
    if(-not $name -or -not $vt){return $null};$v=$null;if(-not [version]::TryParse($vt,[ref]$v)){return $null}
    $a=$id.GetAttribute('ProcessorArchitecture');if(-not $a){$a=$id.GetAttribute('Architecture')};if(-not $a){$a='neutral'};$a=$a.ToLowerInvariant()
    if($a -notin @('x86','x64','arm','arm64','neutral')){return $null}
    $fw=$xml.SelectSingleNode("//*[local-name()='Properties']/*[local-name()='Framework']");$isFw=$false;if($fw -and $fw.InnerText.Trim() -ieq 'true'){$isFw=$true}
    $deps=New-Object System.Collections.Generic.List[object]
    foreach($d in $xml.SelectNodes("//*[local-name()='Dependencies']/*[local-name()='PackageDependency']")){
        $n=$d.GetAttribute('Name');if(-not $n){continue}
        $opt=$d.Attributes | Where-Object {$_.LocalName -ieq 'Optional'} | Select-Object -First 1;if($opt -and $opt.Value -ieq 'true'){continue}
        $min=[version]'0.0.0.0';$mt=$d.GetAttribute('MinVersion');if($mt){$pv=$null;if(-not [version]::TryParse($mt,[ref]$pv)){return $null};$min=$pv}
        $deps.Add([pscustomobject]@{Name=$n;Publisher=$d.GetAttribute('Publisher');MinVersion=$min})
    }
    $deps=@($deps | Group-Object { "$($_.Name)|$($_.Publisher)" } | ForEach-Object {$_.Group | Sort-Object MinVersion -Descending | Select-Object -First 1})
    return [pscustomobject]@{Name=$name;Publisher=$publisher;Version=$v;Architecture=$a;Framework=$isFw;Dependencies=$deps}
}
function Get-PackageMetadata {
    param([Parameter(Mandatory=$true)][string]$Path,[Parameter(Mandatory=$true)][string]$TargetArchitecture)
    $r=[pscustomobject]@{Path=$Path;FileName=[IO.Path]::GetFileName($Path);Name='';Publisher='';Version=[version]'0.0.0.0';Architecture='neutral';Framework=$false;Dependencies=@();ParseOK=$false;ParseError=''}
    $z=$null
    try{
        $z=[System.IO.Compression.ZipFile]::OpenRead($Path);$mt=Read-ZipEntryText -Archive $z -EntryName 'AppxManifest.xml'
        if($mt){$i=Convert-ManifestXmlToInfo -XmlText $mt;if(-not $i){throw 'Invalid APPX/MSIX manifest.'};$r.Name=$i.Name;$r.Publisher=$i.Publisher;$r.Version=$i.Version;$r.Architecture=$i.Architecture;$r.Framework=$i.Framework;$r.Dependencies=@($i.Dependencies);$r.ParseOK=$true}
        else{
            $bt=Read-ZipEntryText -Archive $z -EntryName 'AppxBundleManifest.xml';if(-not $bt){throw 'No package or bundle manifest.'}
            $bi=Convert-ManifestXmlToInfo -XmlText $bt;if(-not $bi){throw 'Invalid bundle identity.'}
            $r.Name=$bi.Name;$r.Publisher=$bi.Publisher;$r.Version=$bi.Version;$valid=0
            $bx=New-Object System.Xml.XmlDocument;$bx.XmlResolver=$null;$bx.LoadXml($bt)
            foreach($pn in $bx.SelectNodes("//*[local-name()='Packages']/*[local-name()='Package']")){
                if($pn.GetAttribute('Type') -notin @('app','application')){continue}
                if($pn.GetAttribute('ResourceId')){continue}
                $pa=$pn.GetAttribute('Architecture');if(-not $pa){$pa='neutral'};$pa=$pa.ToLowerInvariant()
                if($pa -notin @('x86','x64','arm','arm64','neutral') -or $pa -notin @(Get-CompatibleArchitectures -TargetArchitecture $TargetArchitecture)){continue}
                $file=$pn.GetAttribute('FileName');if(-not $file){continue}
                $e=$z.Entries | Where-Object {$_.FullName -ieq $file} | Select-Object -First 1;if(-not $e){continue}
                $s=$null;$m=$null;$iz=$null;$ii=$null
                try{$s=$e.Open();$m=New-Object IO.MemoryStream;$s.CopyTo($m);$m.Position=0;$iz=[System.IO.Compression.ZipArchive]::new($m,[System.IO.Compression.ZipArchiveMode]::Read,$true);$it=Read-ZipEntryText -Archive $iz -EntryName 'AppxManifest.xml';if($it){$ii=Convert-ManifestXmlToInfo -XmlText $it}}
                catch{continue}finally{if($iz){$iz.Dispose()};if($s){$s.Dispose()};if($m){$m.Dispose()}}
                if(-not $ii -or $ii.Name -ine $bi.Name){continue}
                if($bi.Publisher -and $ii.Publisher -and $bi.Publisher -ine $ii.Publisher){continue}
                if($pa -ne 'neutral' -and $ii.Architecture -ne 'neutral' -and $pa -ine $ii.Architecture){continue}
                if($ii.Architecture -notin @(Get-CompatibleArchitectures -TargetArchitecture $TargetArchitecture)){continue}
                $valid++;if(-not $r.Publisher){$r.Publisher=$ii.Publisher};if($ii.Framework){$r.Framework=$true};$r.Dependencies+=@($ii.Dependencies)
            }
            if($valid -gt 0){$r.ParseOK=$true}else{throw "Bundle has no compatible app payload for $TargetArchitecture."}
        }
    }catch{$r.ParseError=$_.Exception.Message;$r.ParseOK=$false}finally{if($z){$z.Dispose()}}
    if($r.Dependencies.Count -gt 0){$r.Dependencies=@($r.Dependencies | Group-Object { "$($_.Name)|$($_.Publisher)" } | ForEach-Object {$_.Group | Sort-Object MinVersion -Descending | Select-Object -First 1})}
    return $r
}
function Test-ArchitectureCompatible {
    param($Package,[string]$TargetArchitecture)
    $a=[string]$Package.Architecture;if(-not $a){$a='neutral'};return ($a.ToLowerInvariant() -in @(Get-CompatibleArchitectures -TargetArchitecture $TargetArchitecture))
}
function Resolve-RequiredDependencies {
    param([Parameter(Mandatory=$true)]$MainPackage,[Parameter(Mandatory=$true)][object[]]$PackageCatalog,[Parameter(Mandatory=$true)][string]$TargetArchitecture)
    $q=New-Object System.Collections.Generic.List[object];foreach($d in @($MainPackage.Dependencies)){$q.Add($d)}
    $visited=@{};$selected=@{};$missing=@{}
    while($q.Count -gt 0){
        $d=$q[0];$q.RemoveAt(0);$n=[string]$d.Name;$pub=([string]$d.Publisher).Trim();$min=[version]$d.MinVersion;$key=$n.ToLowerInvariant()+'|'+$pub.ToLowerInvariant()
        if($visited.ContainsKey($key) -and [version]$visited[$key] -ge $min){continue};$visited[$key]=$min
        $installed=@(Get-AppxPackage -Name $n -ErrorAction SilentlyContinue | Where-Object {
            $ok=$false;try{$ok=([version]$_.Version -ge $min)}catch{}
            if(-not $ok){return $false};if($pub -and ([string]$_.Publisher -ine $pub)){return $false}
            $ia=[string]$_.Architecture;if($ia -and -not (Test-ArchitectureCompatible -Package ([pscustomobject]@{Architecture=$ia}) -TargetArchitecture $TargetArchitecture)){return $false};return $true
        })
        if($installed.Count){Write-Log "Dependency already installed: $n $($installed[0].Version)" 'OK';if($selected.ContainsKey($key)){$selected.Remove($key)};if($missing.ContainsKey($key)){$missing.Remove($key)};continue}
        $options=@($PackageCatalog | Where-Object {$_.Framework -and $_.Name -ieq $n -and $_.Version -ge $min -and (-not $pub -or $_.Publisher -ieq $pub) -and (Test-ArchitectureCompatible -Package $_ -TargetArchitecture $TargetArchitecture)} | Sort-Object Version -Descending)
        if(-not $options.Count){$missing[$key]="$n (publisher '$pub', minimum $min)";continue}
        $choice=$options[0];$selected[$key]=$choice;if($missing.ContainsKey($key)){$missing.Remove($key)}
        Write-Log "Selected framework dependency: $($choice.Name) $($choice.Version)" 'OK'
        foreach($child in @($choice.Dependencies)){$q.Add($child)}
    }
    $paths=New-Object System.Collections.Generic.List[string];foreach($item in $selected.Values){if(-not $paths.Contains($item.Path)){$paths.Add($item.Path)}}
    return [pscustomobject]@{Paths=@($paths.ToArray());Missing=@($missing.Values)}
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
        'Upgrade-Insecure-Requests' = '1'
    }

    for ($attempt = 1; $attempt -le 3; $attempt++) {
        $session = New-Object Microsoft.PowerShell.Commands.WebRequestSession
        try {
            Write-Log "Requesting Store package links (attempt $attempt/3)..."
            $homeRequest = @{
                Uri             = $script:ResolverBaseUri
                Method          = 'Get'
                Headers         = $headers
                UserAgent       = $script:UserAgent
                WebSession      = $session
                UseBasicParsing = $true
                TimeoutSec      = 45
            }
            $null = Invoke-WebRequest @homeRequest

            if ($attempt -eq 2) {
                $lookupType = 'url'
                $lookupValue = "https://www.microsoft.com/store/productId/$ProductId"
            }
            else {
                $lookupType = 'ProductId'
                $lookupValue = $ProductId
            }

            $body = @{
                type = $lookupType
                url  = $lookupValue
                ring = 'Retail'
                lang = 'en-US'
            }

            $apiRequest = @{
                Uri             = $script:ResolverApiUri
                Method          = 'Post'
                Headers         = $headers
                UserAgent       = $script:UserAgent
                WebSession      = $session
                ContentType     = 'application/x-www-form-urlencoded'
                Body            = $body
                UseBasicParsing = $true
                TimeoutSec      = 75
            }
            $response = Invoke-WebRequest @apiRequest

            $html = [string]$response.Content
            if ([string]::IsNullOrWhiteSpace($html)) {
                throw 'The Store package resolver returned an empty response.'
            }
            if ($html -match '(?is)Just a moment|cf-chl-|Attention Required!|Cloudflare Ray ID') {
                throw 'The resolver returned a Cloudflare challenge instead of package results.'
            }

            $found = New-Object System.Collections.Generic.List[object]
            $anchorPattern = '(?is)<a\b[^>]*href\s*=\s*["''](?<url>[^"'']+)["''][^>]*>(?<text>.*?)</a>'

            foreach ($match in [regex]::Matches($html, $anchorPattern)) {
                $href = [System.Net.WebUtility]::HtmlDecode($match.Groups['url'].Value.Trim())
                if ([string]::IsNullOrWhiteSpace($href)) { continue }

                try { $absoluteUri = [uri]::new([uri]$script:ResolverBaseUri, $href) }
                catch { continue }

                # The resolver must return Microsoft's package CDN, not arbitrary download hosts.
                if (-not $absoluteUri.DnsSafeHost.EndsWith('.delivery.mp.microsoft.com', [StringComparison]::OrdinalIgnoreCase)) {
                    continue
                }

                $label = [System.Net.WebUtility]::HtmlDecode(
                    ($match.Groups['text'].Value -replace '<[^>]+>', '').Trim()
                )
                $candidateName = $label
                if ([string]::IsNullOrWhiteSpace($candidateName) -or
                    $candidateName -notmatch '(?i)\.(appx|appxbundle|msix|msixbundle)$') {
                    $candidateName = [uri]::UnescapeDataString([IO.Path]::GetFileName($absoluteUri.AbsolutePath))
                }

                $candidateName = [IO.Path]::GetFileName($candidateName)
                if ($candidateName -match '(?i)\.(eappx|eappxbundle|emsix|emsixbundle)$') { continue }
                if ($candidateName -notmatch '(?i)\.(appx|appxbundle|msix|msixbundle)$') { continue }

                $architectureMatch = [regex]::Match($candidateName, '(?i)_(x64|x86|arm64|arm|neutral)_')
                if ($architectureMatch.Success) {
                    $fileArchitecture = $architectureMatch.Groups[1].Value.ToLowerInvariant()
                    if ($fileArchitecture -notin @($Architecture, 'neutral')) { continue }
                }

                $found.Add([pscustomobject]@{
                    Url      = $absoluteUri.AbsoluteUri
                    FileName = $candidateName
                })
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
            if ($preview.Length -gt 600) { $preview = $preview.Substring(0, 600) }
            Write-Log "No compatible package links were parsed. Response preview: $preview" 'WARN'
            throw 'The resolver response contained no recognizable compatible APPX/MSIX links.'
        }
        catch {
            Write-Log "Package link lookup attempt $attempt failed: $($_.Exception.Message)" 'WARN'
            if ($attempt -lt 3) { Start-Sleep -Seconds (2 * $attempt) }
        }
    }

    throw 'Unable to retrieve package links after three attempts. The resolver may be unavailable, rate-limiting requests, or changing its response.'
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
        if ([string]::IsNullOrWhiteSpace($safeName)) { continue }

        $destination = Join-Path $Directory $safeName
        if (Test-Path -LiteralPath $destination -PathType Leaf) {
            try {
                $existingMetadata = Get-PackageMetadata -Path $destination -TargetArchitecture $Architecture
                if ($existingMetadata.ParseOK) {
                    Write-Log "Already downloaded and manifest-validated: $safeName" 'OK'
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
                    throw 'The download did not contain a readable APPX/MSIX package manifest.'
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
    param([Parameter(Mandatory=$true)]$Package)
    if(-not $Package.InstallLocation -or -not (Test-Path -LiteralPath $Package.InstallLocation -PathType Container)){return $null}
    $m=Get-AppxPackageManifest -Package $Package.PackageFullName -ErrorAction Stop;$apps=$m.SelectNodes("//*[local-name()='Applications']/*[local-name()='Application']")
    if(-not $apps){return $null};$root=[IO.Path]::GetFullPath($Package.InstallLocation);$prefix=$root.TrimEnd([char[]]@([IO.Path]::DirectorySeparatorChar,[IO.Path]::AltDirectorySeparatorChar))+[IO.Path]::DirectorySeparatorChar
    foreach($a in $apps){if(-not $a.GetAttribute('Id') -or $a.GetAttribute('AppListEntry') -ieq 'none'){continue};$ex=$a.GetAttribute('Executable');if($ex){try{$candidate=[IO.Path]::GetFullPath((Join-Path $root $ex));if($candidate.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($candidate) -ieq 'IGCC.exe' -and (Test-Path -LiteralPath $candidate -PathType Leaf)){return $candidate}}catch{}}}
    $candidate=Join-Path $root 'IGCC.exe';if(Test-Path -LiteralPath $candidate -PathType Leaf){return $candidate}
    $found=Get-ChildItem -LiteralPath $root -Filter 'IGCC.exe' -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1;if($found){return $found.FullName};return $null
}
function New-IntelDesktopShortcut {
    param([Parameter(Mandatory=$true)]$Package)
    $m=Get-AppxPackageManifest -Package $Package.PackageFullName -ErrorAction Stop;$apps=$m.SelectNodes("//*[local-name()='Applications']/*[local-name()='Application']")
    if(-not $apps){throw 'Installed app manifest contains no Application entry.'}
    $visible=$false;foreach($a in $apps){if($a.GetAttribute('Id') -and $a.GetAttribute('AppListEntry') -ine 'none'){$visible=$true;break}}
    if(-not $visible){throw 'No Start-menu-visible application entry found.'}
    $exe=Get-IntelExecutablePath -Package $Package;if(-not $exe -or -not (Test-Path -LiteralPath $exe -PathType Leaf)){throw "IGCC.exe not found in package $($Package.InstallLocation)"}
    $desktop=[Environment]::GetFolderPath('DesktopDirectory');if(-not $desktop){$desktop=[Environment]::GetFolderPath('Desktop')}
    if(-not $desktop -or -not (Test-Path -LiteralPath $desktop -PathType Container)){throw 'Desktop folder could not be resolved.'}
    $link=Join-Path $desktop 'Intel Graphics Command Center.lnk';$shell=New-Object -ComObject WScript.Shell;$s=$shell.CreateShortcut($link)
    $s.TargetPath=$exe;$s.Arguments='';$s.WorkingDirectory=Split-Path -LiteralPath $exe -Parent;$s.Description='Intel Graphics Command Center (IGCC.exe)';$s.IconLocation="$exe,0";$s.Save()
    if(-not (Test-Path -LiteralPath $link -PathType Leaf)){throw 'Desktop shortcut was not created.'}
    $saved=$shell.CreateShortcut($link);if([IO.Path]::GetFullPath($saved.TargetPath) -ine [IO.Path]::GetFullPath($exe)){throw 'Saved shortcut target is not IGCC.exe.'}
    return $link
}

try {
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

    Write-Log "Target architecture: $targetArchitecture"
    Write-Log "Download folder: $DownloadDir"
    Write-Log "Microsoft Store product: $StoreUrl"
    Write-Log 'WinGet and Microsoft App Installer are not used.'

    $currentlyInstalled = @(Get-AppxPackage -Name $ExpectedPackageName -ErrorAction SilentlyContinue)
    if ($currentlyInstalled.Count -gt 0) {
        Write-Log "Intel Graphics Command Center is already installed (version $($currentlyInstalled[0].Version)); checking for the current Store package." 'INFO'
    }

    Write-Log "Resolving Microsoft Store product $ProductId..."
    $storeLinks = @(Get-StorePackageLinks -ProductId $ProductId -Architecture $targetArchitecture)
    if ($storeLinks.Count -eq 0) {
        throw 'The package resolver did not return any compatible package links.'
    }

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
            Write-Log "Skipping unreadable package manifest: $([IO.Path]::GetFileName($packagePath))" 'WARN'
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
        @{ Expression = { if ($_.FileName -match '(?i)\.(appxbundle|msixbundle)$') { 1 } else { 0 } }; Descending = $true }
        @{ Expression = { $_.Version }; Descending = $true }
    )
    $main = $mainCandidates | Sort-Object -Property $mainSortProperties | Select-Object -First 1

    Write-Host ''
    Write-Log "Main application package: $($main.Name) $($main.Version)"

    $installedPackage=$currentlyInstalled | Sort-Object Version -Descending | Select-Object -First 1
    $skipInstall=$false
    if($installedPackage -and ([version]$installedPackage.Version -ge [version]$main.Version)){
        $existingExe=$null;try{$existingExe=Get-IntelExecutablePath -Package $installedPackage}catch{Write-Log "Installed package check failed: $($_.Exception.Message)" 'WARN'}
        if($existingExe -and (Test-Path -LiteralPath $existingExe -PathType Leaf)){$skipInstall=$true;Write-Log 'Installed IGCC version is current; skipping reinstall/downgrade.' 'OK'}
        else{
            $manifestPath=Join-Path $installedPackage.InstallLocation 'AppxManifest.xml'
            if(Test-Path -LiteralPath $manifestPath -PathType Leaf){try{Add-AppxPackage -Path $manifestPath -Register -DisableDevelopmentMode -ErrorAction Stop;Start-Sleep -Seconds 2;$installedPackage=Get-AppxPackage -Name $ExpectedPackageName -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1;if($installedPackage){$existingExe=Get-IntelExecutablePath -Package $installedPackage;if($existingExe -and (Test-Path -LiteralPath $existingExe -PathType Leaf)){$skipInstall=$true;Write-Log 'Existing package re-registered successfully.' 'OK'}}}catch{Write-Log "Package re-registration failed: $($_.Exception.Message)" 'WARN'}}
            if(-not $skipInstall -and $installedPackage -and ([version]$installedPackage.Version -gt [version]$main.Version)){throw 'A newer damaged IGCC version is installed. The downloaded package is older; refusing to downgrade. Repair the app in Windows Settings first.'}
        }
    }
    if(-not $skipInstall){
        $resolution=Resolve-RequiredDependencies -MainPackage $main -PackageCatalog $packageInfo -TargetArchitecture $targetArch
        if($resolution.Missing.Count){Write-Log ('Missing dependencies: '+($resolution.Missing -join '; ')) 'ERROR';throw 'Required or transitive framework dependencies are missing; deployment was not started.'}
        $dependencyPaths=@($resolution.Paths);$parameters=@{Path=$main.Path;ErrorAction='Stop'}
        if($dependencyPaths.Count){$parameters.DependencyPath=[string[]]$dependencyPaths}
        Add-AppxPackage @parameters
        for($attempt=0;$attempt -lt 20;$attempt++){$installedPackage=Get-AppxPackage -Name $ExpectedPackageName -ErrorAction SilentlyContinue | Sort-Object Version -Descending | Select-Object -First 1;if($installedPackage -and ([version]$installedPackage.Version -ge [version]$main.Version)){break};Start-Sleep -Seconds 1}
    }
    if (-not $installedPackage) {
        throw 'Windows did not report the Intel Graphics Command Center package as installed after the install workflow.'
    }
    if (-not $skipInstall -and ([version]$installedPackage.Version -lt [version]$main.Version)) {
        throw "Windows reports version $($installedPackage.Version), which is older than the requested package version $($main.Version)."
    }

    $installedExecutable=Get-IntelExecutablePath -Package $installedPackage
    if(-not $installedExecutable -or -not (Test-Path -LiteralPath $installedExecutable -PathType Leaf)){throw 'Windows reports the app installed, but IGCC.exe could not be verified.'}
    Write-Log "Installation state verified. Installed version: $($installedPackage.Version)" 'OK'
    Write-Log "Verified Intel executable: $installedExecutable" 'OK'
    $desktopShortcut=New-IntelDesktopShortcut -Package $installedPackage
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
    try { Write-Log $failureMessage 'ERROR' }
    catch { Write-Host "[ERROR] $failureMessage" -ForegroundColor Red }

    Write-Host ''
    Write-Host 'Downloaded package files have been retained for inspection.' -ForegroundColor Yellow
    Write-Host "Package folder: $DownloadDir" -ForegroundColor Gray
    Write-Host "Log: $LogPath" -ForegroundColor Gray
    Write-Host 'Intel installation guidance:' -ForegroundColor Gray
    Write-Host 'https://www.intel.com/content/www/us/en/support/articles/000055840/graphics/processor-graphics.html' -ForegroundColor Gray
    Write-Host "Microsoft Store listing: $StoreUrl" -ForegroundColor Gray
    exit 1
}