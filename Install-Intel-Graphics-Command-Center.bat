@echo off
setlocal EnableExtensions DisableDelayedExpansion
chcp 65001 >nul
title Intel Graphics Command Center - Official Microsoft Store APPX Installer
color 0B

echo.
echo  ============================================================
echo   Intel Graphics Command Center - Microsoft Store Installer
echo  ============================================================
echo.
echo  Uses Microsoft Store catalog and Microsoft delivery services.
echo  Downloads only signed APPX/MSIX packages and required packages.
echo  No third-party package resolver, EXE, MSI, or bootstrapper.
echo.

set "SELF=%~f0"
set "PS1=%TEMP%\IntelGCC-OfficialStore-%RANDOM%-%RANDOM%.ps1"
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
    echo [ERROR] The temporary PowerShell installer was not created.
    set "RESULT=90"
    goto :cleanup
)

"%POWERSHELL%" -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%PS1%"
set "RESULT=%ERRORLEVEL%"
if "%RESULT%"=="1" set "RESULT=91"

:cleanup
if defined PS1 if exist "%PS1%" del /f /q "%PS1%" >nul 2>&1
echo.
if not "%RESULT%"=="0" (
    echo [FAILED] Installer exited with code %RESULT%.
    if "%RESULT%"=="10" echo [DETAIL] Windows PowerShell or AppX deployment preflight failed.
    if "%RESULT%"=="20" echo [DETAIL] Microsoft Store catalog or package metadata lookup failed.
    if "%RESULT%"=="30" echo [DETAIL] Microsoft package URL resolution, download, hash, or package validation failed.
    if "%RESULT%"=="40" echo [DETAIL] Windows AppX deployment failed. Review the AppX activity log above.
    if "%RESULT%"=="50" echo [DETAIL] The installed Intel Graphics Command Center package could not be verified.
    if "%RESULT%"=="90" echo [DETAIL] Embedded PowerShell extraction or launcher setup failed.
    if "%RESULT%"=="91" echo [DETAIL] PowerShell failed before the installer's error handler could return a specific code.
) else (
    echo [DONE] Intel Graphics Command Center package installation completed.
)
echo.
pause
exit /b %RESULT%

#===POWERSHELL-SCRIPT===
# Microsoft Store package retrieval uses Microsoft Store catalog and FE3 delivery endpoints.
# The FE3 category-sync compatibility layout and baseline update-category identifiers
# are informed by mjishnu/StoreListings (MIT), Copyright (c) 2024 Dongle.
# Reference: https://github.com/mjishnu/StoreListings
# Permission is hereby granted, free of charge, to any person obtaining a copy of this software
# and associated documentation files, to deal in the Software without restriction, including
# without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense,
# and/or sell copies of the Software, and to permit persons to whom the Software is furnished
# to do so, subject to the following conditions: the above copyright notice and this permission
# notice shall be included in all copies or substantial portions of the Software.
# THE SOFTWARE IS PROVIDED AS IS, WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
Set-StrictMode -Version 2.0

$ProductId = '9PLFNLNT3G5G'
$ExpectedPackageName = 'AppUp.IntelGraphicsExperience'
$StoreListingUrl = "https://apps.microsoft.com/detail/$ProductId"
$StoreCatalogBase = 'https://storeedgefd.dsx.mp.microsoft.com/v9.0/products'
$Fe3ServiceUrl = 'https://fe3cr.delivery.mp.microsoft.com/ClientWebService/client.asmx'
$Fe3SecureUrl = 'https://fe3cr.delivery.mp.microsoft.com/ClientWebService/client.asmx/secured'
$DownloadDirectory = Join-Path ([Environment]::GetFolderPath('UserProfile')) 'Downloads\Intel-Graphics-Command-Center-Official-Store'
$LogPath = Join-Path $DownloadDirectory 'Install-Intel-GCC.log'
$AllowedExtensions = @('.appx', '.appxbundle', '.msix', '.msixbundle')
$script:InstallerExitCode = 10
$script:DeviceAttributes = $null

try {
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    [Net.ServicePointManager]::Expect100Continue = $false
} catch { }

function Write-Log {
    param(
        [Parameter(Mandatory = $true)][string]$Message,
        [ValidateSet('INFO', 'OK', 'WARN', 'ERROR')][string]$Level = 'INFO'
    )

    $stamp = Get-Date -Format 'yyyy-MM-dd HH:mm:ss'
    $line = "[$stamp][$Level] $Message"
    try { Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8 } catch { }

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
            if ([Environment]::OSVersion.Version.Build -ge 22000) { return @('arm64', 'x64', 'x86', 'neutral') }
            return @('arm64', 'x86', 'neutral')
        }
        'x64' { return @('x64', 'x86', 'neutral') }
        'x86' { return @('x86', 'neutral') }
        'arm' { return @('arm', 'neutral') }
        default { return @('neutral') }
    }
}

function Get-ArchitectureRank {
    param(
        [Parameter(Mandatory = $true)][string]$PackageArchitecture,
        [Parameter(Mandatory = $true)][string]$TargetArchitecture
    )
    $preference = @(Get-CompatibleArchitectures -TargetArchitecture $TargetArchitecture)
    $rank = [Array]::IndexOf($preference, $PackageArchitecture.ToLowerInvariant())
    if ($rank -lt 0) { return 999 }
    return $rank
}

function Invoke-StoreCatalogRequest {
    param([Parameter(Mandatory = $true)][string]$Uri)

    $headers = @{
        'Accept' = 'application/json'
        'User-Agent' = 'WindowsStore/22512.1401.1101.0'
        'OSIsGenuine' = 'True'
        'OSIsSMode' = 'False'
    }

    try {
        return Invoke-RestMethod -Method Get -Uri $Uri -Headers $headers -TimeoutSec 60 -UseBasicParsing -ErrorAction Stop
    }
    catch {
        $detail = $_.Exception.Message
        if ($_.ErrorDetails -and $_.ErrorDetails.Message) { $detail += ' | ' + $_.ErrorDetails.Message }
        throw "Microsoft Store catalog request failed: $detail"
    }
}

function Get-StoreWuCategoryId {
    param([Parameter(Mandatory = $true)][string]$Id)

    $uri = "$script:StoreCatalogBase/$Id`?market=US&locale=en-us&deviceFamily=Windows.Desktop"
    Write-Log "Requesting product metadata from official Microsoft Store catalog: $uri"
    $catalog = Invoke-StoreCatalogRequest -Uri $uri

    if (-not $catalog -or -not $catalog.Payload -or -not $catalog.Payload.Skus) {
        throw 'Microsoft Store returned HTTP success but no usable Payload.Skus product data.'
    }

    foreach ($sku in @($catalog.Payload.Skus)) {
        if (-not $sku.FulfillmentData) { continue }
        try {
            $fulfillment = $sku.FulfillmentData
            if ($fulfillment -is [string]) { $fulfillment = $fulfillment | ConvertFrom-Json -ErrorAction Stop }
            $categoryText = [string]$fulfillment.WuCategoryId
            $categoryGuid = [Guid]::Empty
            if ([Guid]::TryParse($categoryText, [ref]$categoryGuid)) {
                Write-Log "Store product metadata returned Windows Update category $categoryGuid." 'OK'
                return $categoryGuid.ToString()
            }
        }
        catch {
            Write-Log "Ignoring a SKU with invalid fulfillment data: $($_.Exception.Message)" 'WARN'
        }
    }

    throw 'The Microsoft Store product has no valid FulfillmentData.WuCategoryId. It may not be a directly downloadable APPX/MSIX application.'
}

function Invoke-Fe3SoapRequest {
    param(
        [Parameter(Mandatory = $true)][string]$Uri,
        [Parameter(Mandatory = $true)][string]$Body,
        [Parameter(Mandatory = $true)][string]$Operation
    )

    $headers = @{
        'User-Agent' = 'Windows-Update-Agent/10.0.10011.16384 Client-Protocol/2.1'
        'Accept' = 'application/soap+xml, application/xml, text/xml, */*'
        'Connection' = 'keep-alive'
    }

    try {
        $response = Invoke-WebRequest -Method Post -Uri $Uri -Headers $headers `
            -ContentType 'application/soap+xml; charset=utf-8' -Body $Body `
            -TimeoutSec 90 -UseBasicParsing -ErrorAction Stop

        if ([int]$response.StatusCode -ne 200) {
            throw "HTTP $([int]$response.StatusCode) $($response.StatusDescription)"
        }

        $document = New-Object System.Xml.XmlDocument
        $document.XmlResolver = $null
        $document.LoadXml([string]$response.Content)

        $fault = $document.SelectSingleNode("//*[local-name()='Fault']")
        if ($fault) {
            $faultText = $fault.InnerText
            if ([string]::IsNullOrWhiteSpace($faultText)) { $faultText = $fault.OuterXml }
            throw "Microsoft FE3 SOAP fault during $Operation`: $faultText"
        }

        return $document
    }
    catch {
        throw "Microsoft FE3 $Operation request failed: $($_.Exception.Message)"
    }
}

function Get-Fe3Cookie {
    $now = [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'")
    $body = @"
<Envelope xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:xsd="http://www.w3.org/2001/XMLSchema" xmlns="http://www.w3.org/2003/05/soap-envelope">
  <Header>
    <Action d3p1:mustUnderstand="1" xmlns:d3p1="http://www.w3.org/2003/05/soap-envelope" xmlns="http://www.w3.org/2005/08/addressing">http://www.microsoft.com/SoftwareDistribution/Server/ClientWebService/GetCookie</Action>
    <MessageID xmlns="http://www.w3.org/2005/08/addressing">urn:uuid:$([Guid]::NewGuid())</MessageID>
    <To d3p1:mustUnderstand="1" xmlns:d3p1="http://www.w3.org/2003/05/soap-envelope" xmlns="http://www.w3.org/2005/08/addressing">$script:Fe3ServiceUrl</To>
    <Security d3p1:mustUnderstand="1" xmlns:d3p1="http://www.w3.org/2003/05/soap-envelope" xmlns="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd">
      <Timestamp xmlns="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">
        <Created>$now</Created>
        <Expires>2044-08-02T20:09:03Z</Expires>
      </Timestamp>
      <WindowsUpdateTicketsToken d4p1:id="ClientMSA" xmlns:d4p1="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd" xmlns="http://schemas.microsoft.com/msus/2014/10/WindowsUpdateAuthorization"></WindowsUpdateTicketsToken>
    </Security>
  </Header>
  <Body>
    <GetCookie xmlns="http://www.microsoft.com/SoftwareDistribution/Server/ClientWebService">
      <oldCookie><Expiration>2016-07-27T07:18:09Z</Expiration></oldCookie>
      <lastChange>2015-10-21T17:01:07.1472913Z</lastChange>
      <currentTime>$now</currentTime>
      <protocolVersion>2.50</protocolVersion>
    </GetCookie>
  </Body>
</Envelope>
"@

    $document = Invoke-Fe3SoapRequest -Uri $script:Fe3ServiceUrl -Body $body -Operation 'GetCookie'
    $result = $document.SelectSingleNode("//*[local-name()='GetCookieResult']")
    if (-not $result) { throw 'FE3 GetCookie response did not contain GetCookieResult.' }

    $cookieData = $result.SelectSingleNode("./*[local-name()='EncryptedData']")
    $expiration = $result.SelectSingleNode("./*[local-name()='Expiration']")
    if (-not $cookieData -or [string]::IsNullOrWhiteSpace($cookieData.InnerText)) {
        throw 'FE3 GetCookie response did not contain EncryptedData.'
    }
    if (-not $expiration -or [string]::IsNullOrWhiteSpace($expiration.InnerText)) {
        throw 'FE3 GetCookie response did not contain its cookie expiration.'
    }

    return [pscustomobject]@{
        CookieData = $cookieData.InnerText.Trim()
        Expiration = $expiration.InnerText.Trim()
    }
}

function Get-DeviceAttributes {
    param([Parameter(Mandatory = $true)][string]$Architecture)

    $osVersion = [Environment]::OSVersion.Version.ToString()
    $osArch = switch ($Architecture) {
        'x64' { 'AMD64' }
        'x86' { 'X86' }
        'arm64' { 'ARM64' }
        'arm' { 'ARM' }
        default { 'AMD64' }
    }

    $skuId = 48
    try {
        $os = Get-CimInstance -ClassName Win32_OperatingSystem -ErrorAction Stop
        if ($os.OperatingSystemSKU -gt 0) { $skuId = [int]$os.OperatingSystemSKU }
    }
    catch { }

    return [pscustomobject]@{
        OSVersion = $osVersion
        OSSkuId = $skuId
        OSArchitecture = $osArch
        Attributes = "BranchReadinessLevel=CB;CurrentBranch=rs_prerelease;OEMModel=Windows PC;FlightRing=Retail;AttrDataVer=21;SystemManufacturer=Microsoft Corporation;InstallLanguage=en-US;OSUILocale=en-US;InstallationType=Client;FlightingBranchName=external;FirmwareVersion=Unknown;SystemProductName=Windows PC;OSSkuId=$skuId;FlightContent=Mainline;App=WU_STORE;OEMName_Uncleaned=Microsoft Corporation;AppVer=0.0.0.0;OSArchitecture=$osArch;SystemSKU=None;UpdateManagementGroup=2;IsFlightingEnabled=0;IsDeviceRetailDemo=0;TelemetryLevel=3;OSVersion=$osVersion;DeviceFamily=Windows.Desktop;"
    }
}

function New-SyncUpdatesRequest {
    param(
        [Parameter(Mandatory = $true)]$Cookie,
        [Parameter(Mandatory = $true)][string]$CategoryId,
        [Parameter(Mandatory = $true)][string[]]$FoundIds,
        [Parameter(Mandatory = $true)]$Device
    )

    $baselineIds = @(
        1, 2, 3, 10, 11, 17, 19, 2359974, 2359977, 5143990, 5169043, 5169044,
        5169047, 8788830, 8806526, 9125350, 9154769, 10809856, 23110993, 23110994,
        23110995, 23110996, 23110999, 23111000, 23111001, 23111002, 23111003,
        23111004, 24513870, 28880263, 30077688, 30486944, 59830006, 59830007,
        59830008, 60484010, 62450018, 62450019, 62450020, 98959022, 98959023,
        98959024, 98959025, 98959026, 105939029, 105995585, 106017178, 107825194,
        117765322, 129905029, 130040030, 130040031, 130040032, 130040033, 133399034,
        138372035, 138372036, 139536037, 139536038, 139536039, 139536040, 142045136,
        158941041, 158941042, 158941043, 158941044, 159776047, 160733048, 160733049,
        160733050, 160733051, 160733055, 160733056, 161870057, 161870058, 161870059
    )

    $allIds = @($baselineIds + $FoundIds | Sort-Object -Unique)
    $nonLeafXml = ($allIds | ForEach-Object { "<int>$_</int>" }) -join ''
    $cachedXml = ($FoundIds | ForEach-Object { "<int>$_</int>" }) -join ''
    $now = [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'")

    return @"
<s:Envelope xmlns:a="http://www.w3.org/2005/08/addressing" xmlns:s="http://www.w3.org/2003/05/soap-envelope">
  <s:Header>
    <a:Action s:mustUnderstand="1">http://www.microsoft.com/SoftwareDistribution/Server/ClientWebService/SyncUpdates</a:Action>
    <a:MessageID>urn:uuid:$([Guid]::NewGuid())</a:MessageID>
    <a:To s:mustUnderstand="1">$script:Fe3ServiceUrl</a:To>
    <o:Security s:mustUnderstand="1" xmlns:o="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd">
      <Timestamp xmlns="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">
        <Created>$now</Created><Expires>2044-08-02T20:09:03Z</Expires>
      </Timestamp>
      <wuws:WindowsUpdateTicketsToken wsu:id="ClientMSA" xmlns:wsu="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd" xmlns:wuws="http://schemas.microsoft.com/msus/2014/10/WindowsUpdateAuthorization"></wuws:WindowsUpdateTicketsToken>
    </o:Security>
  </s:Header>
  <s:Body>
    <SyncUpdates xmlns="http://www.microsoft.com/SoftwareDistribution/Server/ClientWebService">
      <cookie><Expiration>$($Cookie.Expiration)</Expiration><EncryptedData>$($Cookie.CookieData)</EncryptedData></cookie>
      <parameters>
        <ExpressQuery>false</ExpressQuery>
        <InstalledNonLeafUpdateIDs>$nonLeafXml</InstalledNonLeafUpdateIDs>
        <OtherCachedUpdateIDs>$cachedXml</OtherCachedUpdateIDs>
        <SkipSoftwareSync>false</SkipSoftwareSync>
        <NeedTwoGroupOutOfScopeUpdates>true</NeedTwoGroupOutOfScopeUpdates>
        <FilterAppCategoryIds><CategoryIdentifier><Id>$CategoryId</Id></CategoryIdentifier></FilterAppCategoryIds>
        <TreatAppCategoryIdsAsInstalled>true</TreatAppCategoryIdsAsInstalled>
        <AlsoPerformRegularSync>false</AlsoPerformRegularSync>
        <ComputerSpec />
        <ExtendedUpdateInfoParameters>
          <XmlUpdateFragmentTypes>
            <XmlUpdateFragmentType>Extended</XmlUpdateFragmentType>
            <XmlUpdateFragmentType>Published</XmlUpdateFragmentType>
            <XmlUpdateFragmentType>Core</XmlUpdateFragmentType>
          </XmlUpdateFragmentTypes>
          <Locales><string>en-US</string><string>en</string></Locales>
        </ExtendedUpdateInfoParameters>
        <ClientPreferredLanguages><string>en-US</string></ClientPreferredLanguages>
        <ProductsParameters>
          <SyncCurrentVersionOnly>false</SyncCurrentVersionOnly>
          <DeviceAttributes>$($Device.Attributes)</DeviceAttributes>
          <CallerAttributes>Interactive=1;IsSeeker=0;</CallerAttributes>
          <Products />
        </ProductsParameters>
      </parameters>
    </SyncUpdates>
  </s:Body>
</s:Envelope>
"@
}

function Get-StoreUpdateFragments {
    param(
        [Parameter(Mandatory = $true)][string]$CategoryId,
        [Parameter(Mandatory = $true)]$Device
    )

    Write-Log 'Requesting an anonymous Microsoft FE3 delivery session...'
    $cookie = Get-Fe3Cookie
    $newUpdateXml = @{}
    $extendedUpdateXml = @{}
    $foundIds = @{}

    for ($page = 1; $page -le 15; $page++) {
        $foundList = @($foundIds.Keys | ForEach-Object { [string]$_ })
        $body = New-SyncUpdatesRequest -Cookie $cookie -CategoryId $CategoryId -FoundIds $foundList -Device $Device
        Write-Log "Synchronizing Microsoft Store package metadata (page $page)..."
        $doc = Invoke-Fe3SoapRequest -Uri $script:Fe3ServiceUrl -Body $body -Operation "SyncUpdates page $page"
        $result = $doc.SelectSingleNode("//*[local-name()='SyncUpdatesResult']")
        if (-not $result) { throw 'FE3 SyncUpdates response did not contain SyncUpdatesResult.' }

        $newCookie = $result.SelectSingleNode("./*[local-name()='NewCookie']")
        if ($newCookie) {
            $cookieData = $newCookie.SelectSingleNode("./*[local-name()='EncryptedData']")
            $expiration = $newCookie.SelectSingleNode("./*[local-name()='Expiration']")
            if ($cookieData -and $expiration) {
                $cookie = [pscustomobject]@{ CookieData = $cookieData.InnerText.Trim(); Expiration = $expiration.InnerText.Trim() }
            }
        }

        $extendedNodes = $result.SelectNodes("./*[local-name()='ExtendedUpdateInfo']/*[local-name()='Updates']/*[local-name()='Update']")
        $newNodes = $result.SelectNodes("./*[local-name()='NewUpdates']/*[local-name()='UpdateInfo']")
        $newCount = 0

        foreach ($node in $extendedNodes) {
            $idNode = $node.SelectSingleNode("./*[local-name()='ID']")
            $xmlNode = $node.SelectSingleNode("./*[local-name()='Xml']")
            if (-not $idNode -or -not $xmlNode) { continue }
            $id = $idNode.InnerText.Trim()
            if (-not [string]::IsNullOrWhiteSpace($id)) {
                $extendedUpdateXml[$id] = $xmlNode.InnerText
                if (-not $foundIds.ContainsKey($id)) { $foundIds[$id] = $true; $newCount++ }
            }
        }

        foreach ($node in $newNodes) {
            $idNode = $node.SelectSingleNode("./*[local-name()='ID']")
            $xmlNode = $node.SelectSingleNode("./*[local-name()='Xml']")
            if (-not $idNode -or -not $xmlNode) { continue }
            $id = $idNode.InnerText.Trim()
            if (-not [string]::IsNullOrWhiteSpace($id)) { $newUpdateXml[$id] = $xmlNode.InnerText }
        }

        Write-Log "FE3 returned $($extendedNodes.Count) extended update fragment(s), $($newNodes.Count) published update fragment(s), and $newCount new update ID(s)."
        if ($extendedNodes.Count -eq 0 -or $newCount -eq 0) { break }
        if ($page -eq 15) { Write-Log 'FE3 metadata pagination reached its safety limit.' 'WARN' }
    }

    if ($newUpdateXml.Count -eq 0 -or $extendedUpdateXml.Count -eq 0) {
        throw 'Microsoft FE3 returned no usable package update metadata for the Store product category.'
    }

    return [pscustomobject]@{
        Published = $newUpdateXml
        Extended = $extendedUpdateXml
    }
}

function Get-PackageCandidates {
    param([Parameter(Mandatory = $true)]$Fragments)

    $candidates = New-Object System.Collections.Generic.List[object]
    $seen = @{}

    foreach ($id in $Fragments.Published.Keys) {
        if (-not $Fragments.Extended.ContainsKey($id)) { continue }
        $coreFragment = [string]$Fragments.Published[$id]
        $extendedFragment = [string]$Fragments.Extended[$id]
        if ($coreFragment -notmatch '(?i)SecuredFragment' -or $extendedFragment -notmatch '(?i)<Files') { continue }

        try {
            [xml]$combined = "<Xml>$extendedFragment$coreFragment</Xml>"
            $identity = $combined.SelectSingleNode("//*[local-name()='UpdateIdentity']")
            $properties = $combined.SelectSingleNode("//*[local-name()='ExtendedProperties']")
            if (-not $identity -or -not $properties) { continue }

            $updateId = $identity.GetAttribute('UpdateID')
            $revision = $identity.GetAttribute('RevisionNumber')
            $packageName = $properties.GetAttribute('PackageIdentityName')
            if ([string]::IsNullOrWhiteSpace($updateId) -or [string]::IsNullOrWhiteSpace($revision) -or [string]::IsNullOrWhiteSpace($packageName)) { continue }

            $files = $combined.SelectNodes("//*[local-name()='Files']/*[local-name()='File']")
            foreach ($file in $files) {
                $originalName = $file.GetAttribute('FileName')
                $installerId = $file.GetAttribute('InstallerSpecificIdentifier')
                $digest = $file.GetAttribute('Digest')
                if ([string]::IsNullOrWhiteSpace($originalName) -or [string]::IsNullOrWhiteSpace($installerId) -or [string]::IsNullOrWhiteSpace($digest)) { continue }

                $extension = [IO.Path]::GetExtension($originalName).ToLowerInvariant()
                if ($extension -notin $script:AllowedExtensions) { continue }
                if ($installerId -match '[\\/:*?"<>|]' -or $installerId -match '\.\.') { continue }

                $versionMatch = [regex]::Match($installerId, '_(\d+\.\d+\.\d+\.\d+)_')
                if (-not $versionMatch.Success) { continue }
                $version = [version]$versionMatch.Groups[1].Value

                $architectureMatch = [regex]::Match($installerId, '_(arm64|x64|x86|arm|neutral)_', [Text.RegularExpressions.RegexOptions]::IgnoreCase)
                if (-not $architectureMatch.Success) { continue }
                $packageArchitecture = $architectureMatch.Groups[1].Value.ToLowerInvariant()

                $fileName = $installerId + $extension
                $key = "$updateId|$fileName|$digest"
                if ($seen.ContainsKey($key)) { continue }
                $seen[$key] = $true

                $candidates.Add([pscustomobject]@{
                    UpdateId = $updateId
                    Revision = $revision
                    PackageName = $packageName
                    FileName = $fileName
                    Extension = $extension
                    Digest = $digest
                    Version = $version
                    Architecture = $packageArchitecture
                    IsFramework = ($properties.GetAttribute('IsAppxFramework') -ieq 'true')
                })
            }
        }
        catch {
            Write-Log "Skipping an unparseable FE3 package fragment $id: $($_.Exception.Message)" 'WARN'
        }
    }

    return $candidates.ToArray()
}

function Get-Fe3PackageDownloadUrl {
    param(
        [Parameter(Mandatory = $true)]$Candidate,
        [Parameter(Mandatory = $true)]$Device
    )

    $now = [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss.fff'Z'")
    $body = @"
<s:Envelope xmlns:a="http://www.w3.org/2005/08/addressing" xmlns:s="http://www.w3.org/2003/05/soap-envelope">
  <s:Header>
    <a:Action s:mustUnderstand="1">http://www.microsoft.com/SoftwareDistribution/Server/ClientWebService/GetExtendedUpdateInfo2</a:Action>
    <a:MessageID>urn:uuid:$([Guid]::NewGuid())</a:MessageID>
    <a:To s:mustUnderstand="1">$script:Fe3SecureUrl</a:To>
    <o:Security s:mustUnderstand="1" xmlns:o="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-secext-1.0.xsd">
      <Timestamp xmlns="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd">
        <Created>$now</Created><Expires>2044-08-02T20:09:03Z</Expires>
      </Timestamp>
      <wuws:WindowsUpdateTicketsToken wsu:id="ClientMSA" xmlns:wsu="http://docs.oasis-open.org/wss/2004/01/oasis-200401-wss-wssecurity-utility-1.0.xsd" xmlns:wuws="http://schemas.microsoft.com/msus/2014/10/WindowsUpdateAuthorization"></wuws:WindowsUpdateTicketsToken>
    </o:Security>
  </s:Header>
  <s:Body>
    <GetExtendedUpdateInfo2 xmlns="http://www.microsoft.com/SoftwareDistribution/Server/ClientWebService">
      <updateIDs><UpdateIdentity><UpdateID>$($Candidate.UpdateId)</UpdateID><RevisionNumber>$($Candidate.Revision)</RevisionNumber></UpdateIdentity></updateIDs>
      <infoTypes><XmlUpdateFragmentType>FileUrl</XmlUpdateFragmentType><XmlUpdateFragmentType>FileDecryption</XmlUpdateFragmentType></infoTypes>
      <deviceAttributes>$($Device.Attributes)</deviceAttributes>
    </GetExtendedUpdateInfo2>
  </s:Body>
</s:Envelope>
"@

    $document = Invoke-Fe3SoapRequest -Uri $script:Fe3SecureUrl -Body $body -Operation "GetExtendedUpdateInfo2 for $($Candidate.FileName)"
    $locations = $document.SelectNodes("//*[local-name()='FileLocation']")
    foreach ($location in $locations) {
        $digestNode = $location.SelectSingleNode("./*[local-name()='FileDigest']")
        $urlNode = $location.SelectSingleNode("./*[local-name()='Url']")
        if (-not $digestNode -or -not $urlNode) { continue }
        if ($digestNode.InnerText.Trim() -ceq [string]$Candidate.Digest) {
            return $urlNode.InnerText.Trim()
        }
    }

    throw "FE3 did not return a FileLocation whose SHA-1 digest matches $($Candidate.FileName)."
}

function Test-OfficialMicrosoftDeliveryHost {
    param([Parameter(Mandatory = $true)][Uri]$Uri)

    if ($Uri.Scheme -notin @('https', 'http')) { return $false }
    $hostName = $Uri.DnsSafeHost.ToLowerInvariant()
    return ($hostName -eq 'delivery.mp.microsoft.com' -or $hostName.EndsWith('.delivery.mp.microsoft.com'))
}

function Convert-Fe3DigestToSha1Hex {
    param([Parameter(Mandatory = $true)][string]$Digest)

    if ($Digest -match '^[0-9a-fA-F]{40}$') { return $Digest.ToUpperInvariant() }
    try {
        $bytes = [Convert]::FromBase64String($Digest)
        if ($bytes.Length -ne 20) { throw "Expected a 20-byte SHA-1 digest, received $($bytes.Length) bytes." }
        return ([BitConverter]::ToString($bytes)).Replace('-', '')
    }
    catch {
        throw "FE3 supplied an invalid SHA-1 digest: $($_.Exception.Message)"
    }
}

function Read-ZipEntryText {
    param(
        [Parameter(Mandatory = $true)]$Archive,
        [Parameter(Mandatory = $true)][string]$EntryName
    )

    $entry = $Archive.Entries | Where-Object { $_.FullName -ieq $EntryName } | Select-Object -First 1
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

    $xml = New-Object System.Xml.XmlDocument
    $xml.XmlResolver = $null
    $xml.LoadXml($XmlText)
    $identity = $xml.SelectSingleNode("//*[local-name()='Identity']")
    if (-not $identity) { throw 'AppxManifest.xml does not contain an Identity element.' }

    $name = $identity.GetAttribute('Name')
    $publisher = $identity.GetAttribute('Publisher')
    $versionText = $identity.GetAttribute('Version')
    $version = $null
    if ([string]::IsNullOrWhiteSpace($name) -or -not [version]::TryParse($versionText, [ref]$version)) {
        throw 'The package Identity name or version is invalid.'
    }

    $architecture = $identity.GetAttribute('ProcessorArchitecture')
    if ([string]::IsNullOrWhiteSpace($architecture)) { $architecture = 'neutral' }
    $architecture = $architecture.ToLowerInvariant()

    $dependencies = New-Object System.Collections.Generic.List[object]
    foreach ($node in $xml.SelectNodes("//*[local-name()='Dependencies']/*[local-name()='PackageDependency']")) {
        $dependencyName = $node.GetAttribute('Name')
        if ([string]::IsNullOrWhiteSpace($dependencyName)) { continue }

        $optionalAttribute = $node.Attributes | Where-Object { $_.LocalName -ieq 'Optional' } | Select-Object -First 1
        if ($optionalAttribute -and $optionalAttribute.Value -ieq 'true') { continue }

        $minimumVersion = [version]'0.0.0.0'
        $minimumText = $node.GetAttribute('MinVersion')
        if (-not [string]::IsNullOrWhiteSpace($minimumText)) {
            $parsedMinimum = $null
            if (-not [version]::TryParse($minimumText, [ref]$parsedMinimum)) {
                throw "Invalid MinVersion '$minimumText' for dependency '$dependencyName'."
            }
            $minimumVersion = $parsedMinimum
        }

        $dependencies.Add([pscustomobject]@{
            Name = $dependencyName
            Publisher = $node.GetAttribute('Publisher')
            MinVersion = $minimumVersion
        })
    }

    return [pscustomobject]@{
        Name = $name
        Publisher = $publisher
        Version = $version
        Architecture = $architecture
        Dependencies = @($dependencies.ToArray())
    }
}

function Get-InstalledPackageManifestInfo {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$TargetArchitecture
    )

    $archive = $null
    try {
        $archive = [System.IO.Compression.ZipFile]::OpenRead($Path)
        $manifestText = Read-ZipEntryText -Archive $archive -EntryName 'AppxManifest.xml'
        if ($manifestText) { return (Convert-ManifestXmlToInfo -XmlText $manifestText) }

        $bundleText = Read-ZipEntryText -Archive $archive -EntryName 'AppxMetadata/AppxBundleManifest.xml'
        if (-not $bundleText) { throw 'The archive contains neither AppxManifest.xml nor AppxMetadata/AppxBundleManifest.xml.' }

        $bundleXml = New-Object System.Xml.XmlDocument
        $bundleXml.XmlResolver = $null
        $bundleXml.LoadXml($bundleText)
        $payloads = New-Object System.Collections.Generic.List[object]

        foreach ($node in $bundleXml.SelectNodes("//*[local-name()='Packages']/*[local-name()='Package']")) {
            $type = $node.GetAttribute('Type')
            if ($type -notin @('app', 'application')) { continue }
            if (-not [string]::IsNullOrWhiteSpace($node.GetAttribute('ResourceId'))) { continue }

            $architecture = $node.GetAttribute('Architecture').ToLowerInvariant()
            if ([string]::IsNullOrWhiteSpace($architecture)) { $architecture = 'neutral' }
            $rank = Get-ArchitectureRank -PackageArchitecture $architecture -TargetArchitecture $TargetArchitecture
            if ($rank -ge 999) { continue }
            $fileName = $node.GetAttribute('FileName').Replace('\', '/')
            if ([string]::IsNullOrWhiteSpace($fileName)) { continue }

            $entry = $archive.Entries | Where-Object { $_.FullName.Replace('\', '/') -ieq $fileName } | Select-Object -First 1
            if (-not $entry -and $fileName -notmatch '/') {
                $matches = @($archive.Entries | Where-Object { [IO.Path]::GetFileName($_.FullName) -ieq $fileName })
                if ($matches.Count -eq 1) { $entry = $matches[0] }
            }
            if ($entry) { $payloads.Add([pscustomobject]@{ Entry = $entry; Rank = $rank; Architecture = $architecture }) }
        }

        $selectedPayload = $payloads | Sort-Object Rank | Select-Object -First 1
        if (-not $selectedPayload) { throw "The bundle has no compatible application payload for '$TargetArchitecture'." }

        $payloadStream = $null
        $memory = $null
        $innerArchive = $null
        try {
            $payloadStream = $selectedPayload.Entry.Open()
            $memory = New-Object IO.MemoryStream
            $payloadStream.CopyTo($memory)
            $memory.Position = 0
            $innerArchive = [System.IO.Compression.ZipArchive]::new($memory, [System.IO.Compression.ZipArchiveMode]::Read, $true)
            $innerManifestText = Read-ZipEntryText -Archive $innerArchive -EntryName 'AppxManifest.xml'
            if (-not $innerManifestText) { throw 'The selected bundle payload has no AppxManifest.xml.' }
            return (Convert-ManifestXmlToInfo -XmlText $innerManifestText)
        }
        finally {
            if ($innerArchive) { $innerArchive.Dispose() }
            if ($payloadStream) { $payloadStream.Dispose() }
            if ($memory) { $memory.Dispose() }
        }
    }
    finally {
        if ($archive) { $archive.Dispose() }
    }
}

function Download-AndValidateStorePackage {
    param(
        [Parameter(Mandatory = $true)]$Candidate,
        [Parameter(Mandatory = $true)]$Device,
        [Parameter(Mandatory = $true)][string]$ExpectedIdentityName,
        [Parameter(Mandatory = $true)][string]$TargetArchitecture
    )

    if ($Candidate.Extension -notin $script:AllowedExtensions) {
        throw "Refusing to download unsupported package type: $($Candidate.Extension)"
    }

    Write-Log "Resolving the official Microsoft download URL for $($Candidate.FileName)..."
    $downloadUrl = Get-Fe3PackageDownloadUrl -Candidate $Candidate -Device $Device
    $uri = $null
    if (-not [Uri]::TryCreate($downloadUrl, [UriKind]::Absolute, [ref]$uri) -or -not (Test-OfficialMicrosoftDeliveryHost -Uri $uri)) {
        throw "FE3 returned a non-Microsoft or invalid package URL: $downloadUrl"
    }

    $safeName = [IO.Path]::GetFileName($Candidate.FileName)
    if ($safeName -match '[<>:"/\\|?*]' -or $safeName -match '[\. ]$') {
        throw "FE3 returned an unsafe Windows package filename: $safeName"
    }

    $destination = Join-Path $script:DownloadDirectory $safeName
    $partial = $destination + '.partial'
    Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue

    $request = [System.Net.HttpWebRequest]::Create($uri)
    $request.Method = 'GET'
    $request.UserAgent = 'Microsoft-Delivery-Optimization/10.0'
    $request.Accept = '*/*'
    $request.Timeout = 120000
    $request.ReadWriteTimeout = 300000
    $request.AllowAutoRedirect = $true

    $response = $null
    $inputStream = $null
    $outputStream = $null
    try {
        $response = [System.Net.HttpWebResponse]$request.GetResponse()
        if ($response.StatusCode -ne [Net.HttpStatusCode]::OK) {
            throw "Microsoft CDN returned HTTP $([int]$response.StatusCode) $($response.StatusDescription)."
        }
        if (-not (Test-OfficialMicrosoftDeliveryHost -Uri $response.ResponseUri)) {
            throw "The Microsoft download redirected to a non-Microsoft host: $($response.ResponseUri.Host)"
        }

        Write-Log "Downloading $safeName from $($response.ResponseUri.Host) ($([Math]::Round($response.ContentLength / 1MB, 2)) MB expected)..."
        $inputStream = $response.GetResponseStream()
        $outputStream = [IO.File]::Open($partial, [IO.FileMode]::Create, [IO.FileAccess]::Write, [IO.FileShare]::None)
        $inputStream.CopyTo($outputStream)
        $outputStream.Flush()
        $outputStream.Dispose(); $outputStream = $null
        $inputStream.Dispose(); $inputStream = $null

        $file = Get-Item -LiteralPath $partial
        if ($file.Length -lt 4096) { throw "The server returned only $($file.Length) bytes, not a valid Store package." }

        $expectedSha1 = Convert-Fe3DigestToSha1Hex -Digest $Candidate.Digest
        $actualSha1 = (Get-FileHash -LiteralPath $partial -Algorithm SHA1 -ErrorAction Stop).Hash.ToUpperInvariant()
        if ($actualSha1 -ne $expectedSha1) {
            throw "SHA-1 validation failed for $safeName. Expected $expectedSha1; received $actualSha1."
        }
        Write-Log "Microsoft FE3 SHA-1 digest verified: $actualSha1" 'OK'

        $archive = [System.IO.Compression.ZipFile]::OpenRead($partial)
        try {
            $signatureEntry = $archive.Entries | Where-Object { $_.FullName -ieq 'AppxSignature.p7x' } | Select-Object -First 1
            if (-not $signatureEntry) { throw "The downloaded file has no AppxSignature.p7x package signature: $safeName" }
            $hasManifest = ($archive.Entries | Where-Object { $_.FullName -ieq 'AppxManifest.xml' -or $_.FullName -ieq 'AppxMetadata/AppxBundleManifest.xml' } | Select-Object -First 1)
            if (-not $hasManifest) { throw "The downloaded file is not an APPX/MSIX package archive: $safeName" }
        }
        finally { $archive.Dispose() }

        $manifestInfo = Get-InstalledPackageManifestInfo -Path $partial -TargetArchitecture $TargetArchitecture
        if ($manifestInfo.Name -ine $ExpectedIdentityName) {
            throw "Package identity mismatch. Expected '$ExpectedIdentityName'; downloaded '$($manifestInfo.Name)'."
        }
        if ($manifestInfo.Version -lt [version]'1.0.0.0') { throw "Invalid package version in $safeName." }

        Move-Item -LiteralPath $partial -Destination $destination -Force
        Write-Log "Validated official Store package: $safeName ($($manifestInfo.Version), $($manifestInfo.Architecture))." 'OK'
        return [pscustomobject]@{ Path = $destination; Manifest = $manifestInfo }
    }
    catch {
        Remove-Item -LiteralPath $partial -Force -ErrorAction SilentlyContinue
        throw
    }
    finally {
        if ($outputStream) { $outputStream.Dispose() }
        if ($inputStream) { $inputStream.Dispose() }
        if ($response) { $response.Dispose() }
    }
}

function Select-StorePackageCandidate {
    param(
        [Parameter(Mandatory = $true)]$Candidates,
        [Parameter(Mandatory = $true)][string]$IdentityName,
        [Parameter(Mandatory = $true)][string]$TargetArchitecture,
        [string]$RequiredArchitecture = ''
    )

    $packageMatches = @($Candidates | Where-Object { $_.PackageName -ieq $IdentityName })
    if (-not [string]::IsNullOrWhiteSpace($RequiredArchitecture)) {
        $packageMatches = @($packageMatches | Where-Object { $_.Architecture -ieq $RequiredArchitecture -or $_.Architecture -ieq 'neutral' })
    }
    else {
        $packageMatches = @($packageMatches | Where-Object { (Get-ArchitectureRank -PackageArchitecture $_.Architecture -TargetArchitecture $TargetArchitecture) -lt 999 })
    }

    if ($packageMatches.Count -eq 0) { return $null }

    if ([string]::IsNullOrWhiteSpace($RequiredArchitecture)) {
        return ($packageMatches | Sort-Object -Property `
            @{ Expression = { $_.Version }; Descending = $true },
            @{ Expression = { Get-ArchitectureRank -PackageArchitecture $_.Architecture -TargetArchitecture $TargetArchitecture }; Descending = $false } |
            Select-Object -First 1)
    }

    return ($packageMatches | Sort-Object -Property `
        @{ Expression = { $_.Version }; Descending = $true },
        @{ Expression = { if ($_.Architecture -ieq $RequiredArchitecture) { 0 } else { 1 } }; Descending = $false } |
        Select-Object -First 1)
}

function Resolve-StoreDependencies {
    param(
        [Parameter(Mandatory = $true)]$MainManifest,
        [Parameter(Mandatory = $true)]$Candidates,
        [Parameter(Mandatory = $true)]$Device,
        [Parameter(Mandatory = $true)][string]$MainArchitecture
    )

    $queue = New-Object System.Collections.Queue
    foreach ($dependency in @($MainManifest.Dependencies)) { $queue.Enqueue($dependency) }
    $resolved = @{}
    $paths = New-Object System.Collections.Generic.List[string]

    while ($queue.Count -gt 0) {
        $dependency = $queue.Dequeue()
        $key = $dependency.Name.ToLowerInvariant()
        if ($resolved.ContainsKey($key)) {
            if ($resolved[$key].Manifest.Version -ge $dependency.MinVersion) { continue }
            throw "Conflicting minimum-version requirements for dependency '$($dependency.Name)'."
        }

        $candidate = Select-StorePackageCandidate -Candidates $Candidates -IdentityName $dependency.Name `
            -TargetArchitecture $Device.Architecture -RequiredArchitecture $MainArchitecture
        if (-not $candidate) {
            throw "Required Microsoft Store framework '$($dependency.Name)' (minimum $($dependency.MinVersion)) was not returned by Microsoft's package catalog for architecture '$MainArchitecture'."
        }
        if ($candidate.Version -lt $dependency.MinVersion) {
            throw "Microsoft returned '$($dependency.Name)' version $($candidate.Version), below the required $($dependency.MinVersion)."
        }

        Write-Log "Resolving framework dependency: $($dependency.Name) $($candidate.Version) [$($candidate.Architecture)]"
        $downloaded = Download-AndValidateStorePackage -Candidate $candidate -Device $Device `
            -ExpectedIdentityName $dependency.Name -TargetArchitecture $Device.Architecture
        if ($dependency.Publisher -and $downloaded.Manifest.Publisher -and
            $downloaded.Manifest.Publisher -ine $dependency.Publisher) {
            throw "Publisher mismatch for framework '$($dependency.Name)'."
        }

        $resolved[$key] = $downloaded
        $paths.Add($downloaded.Path)
        foreach ($nestedDependency in @($downloaded.Manifest.Dependencies)) { $queue.Enqueue($nestedDependency) }
    }

    return $paths.ToArray()
}

try {
    if ($PSVersionTable.PSVersion -lt [version]'5.1') { throw 'This installer requires Windows PowerShell 5.1 or later.' }
    Import-Module Appx -ErrorAction Stop
    foreach ($commandName in @('Add-AppxPackage', 'Get-AppxPackage')) {
        if (-not (Get-Command -Name $commandName -ErrorAction SilentlyContinue)) {
            throw "Required AppX deployment command is missing: $commandName"
        }
    }

    New-Item -ItemType Directory -Path $DownloadDirectory -Force | Out-Null
    $script:LogPath = Join-Path $DownloadDirectory 'Install-Intel-GCC.log'
    Add-Type -AssemblyName System.IO.Compression
    Add-Type -AssemblyName System.IO.Compression.FileSystem

    $architecture = Get-NativeArchitecture
    $device = Get-DeviceAttributes -Architecture $architecture
    $device | Add-Member -NotePropertyName Architecture -NotePropertyValue $architecture
    $script:DeviceAttributes = $device

    Write-Host ''
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Host ' Intel Graphics Command Center - Official Store Package' -ForegroundColor Cyan
    Write-Host '============================================================' -ForegroundColor Cyan
    Write-Log "Microsoft Store listing: $StoreListingUrl"
    Write-Log "Windows version: $($device.OSVersion); architecture: $architecture"
    Write-Log 'Package source: Microsoft Store catalog + Microsoft FE3 + Microsoft delivery CDN only.'
    Write-Log 'Allowed package files: .appx, .appxbundle, .msix, .msixbundle.'

    $script:InstallerExitCode = 20
    $categoryId = Get-StoreWuCategoryId -Id $ProductId

    $script:InstallerExitCode = 30
    $fragments = Get-StoreUpdateFragments -CategoryId $categoryId -Device $device
    $candidates = @(Get-PackageCandidates -Fragments $fragments)
    Write-Log "Parsed $($candidates.Count) signed package metadata candidate(s) from Microsoft FE3."

    $mainCandidates = @($candidates | Where-Object { $_.PackageName -ieq $ExpectedPackageName })
    if ($mainCandidates.Count -eq 0) {
        $identities = @($candidates | Select-Object -ExpandProperty PackageName -Unique)
        throw "Microsoft did not return the expected package identity '$ExpectedPackageName'. Package identities observed: $($identities -join ', ')"
    }

    $mainCandidate = Select-StorePackageCandidate -Candidates $mainCandidates -IdentityName $ExpectedPackageName -TargetArchitecture $architecture
    if (-not $mainCandidate) { throw "No compatible '$ExpectedPackageName' APPX/MSIX package was returned for '$architecture'." }

    Write-Log "Selected Intel Graphics Command Center package: $($mainCandidate.FileName) ($($mainCandidate.Version), $($mainCandidate.Architecture))."
    $mainPackage = Download-AndValidateStorePackage -Candidate $mainCandidate -Device $device `
        -ExpectedIdentityName $ExpectedPackageName -TargetArchitecture $architecture

    $dependencyPaths = @(Resolve-StoreDependencies -MainManifest $mainPackage.Manifest -Candidates $candidates `
        -Device $device -MainArchitecture $(if ($mainPackage.Manifest.Architecture -ieq 'neutral') { $architecture } else { $mainPackage.Manifest.Architecture }))

    Write-Log "Downloaded and validated $($dependencyPaths.Count + 1) official Store package(s)." 'OK'
    Write-Log 'Installing the signed APPX/MSIX package(s) with Windows AppX deployment...'
    $script:InstallerExitCode = 40

    $installParameters = @{
        Path = $mainPackage.Path
        ErrorAction = 'Stop'
    }
    if ($dependencyPaths.Count -gt 0) { $installParameters.DependencyPath = [string[]]$dependencyPaths }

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
            $activityMatch = [regex]::Match([string]$deploymentError.Exception.Message,
                '(?i)([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})')
            if ($activityMatch.Success) { $activityText = $activityMatch.Groups[1].Value }
        }

        $activityGuid = [Guid]::Empty
        if ([Guid]::TryParse($activityText, [ref]$activityGuid)) {
            try {
                Write-Log "Collecting Windows AppX deployment log for activity $activityGuid..." 'WARN'
                foreach ($entry in @(Get-AppxLog -ActivityID $activityGuid -ErrorAction Stop | Select-Object -Last 60)) {
                    if ($entry.Message) { Write-Log "AppX: $($entry.Message)" 'WARN' }
                }
            }
            catch { Write-Log "Could not query AppX deployment log: $($_.Exception.Message)" 'WARN' }
        }
        throw $deploymentError
    }

    $script:InstallerExitCode = 50
    $installed = $null
    for ($attempt = 0; $attempt -lt 20; $attempt++) {
        $installed = Get-AppxPackage -Name $ExpectedPackageName -ErrorAction SilentlyContinue |
            Sort-Object Version -Descending | Select-Object -First 1
        if ($installed -and ([version]$installed.Version -ge [version]$mainPackage.Manifest.Version)) { break }
        Start-Sleep -Seconds 1
    }
    if (-not $installed) { throw 'Add-AppxPackage returned successfully, but Windows does not report Intel Graphics Command Center as installed.' }
    if ([version]$installed.Version -lt [version]$mainPackage.Manifest.Version) {
        throw "Windows reports version $($installed.Version), older than downloaded package $($mainPackage.Manifest.Version)."
    }

    Write-Log "Installed package verified: $($installed.Name) $($installed.Version)." 'OK'
    Write-Host ''
    Write-Host '[SUCCESS] Intel Graphics Command Center was installed from Microsoft Store package delivery.' -ForegroundColor Green
    Write-Host "Package folder: $DownloadDirectory" -ForegroundColor Cyan
    Write-Host "Log: $LogPath" -ForegroundColor Gray
    exit 0
}
catch {
    $failureMessage = $_.Exception.Message
    $failureHResult = '0x{0:X8}' -f $_.Exception.HResult
    $exitCode = [int]$script:InstallerExitCode
    try { Write-Log "$failureMessage (HRESULT $failureHResult; installer exit code $exitCode)" 'ERROR' }
    catch { Write-Host "[ERROR] $failureMessage" -ForegroundColor Red }

    Write-Host ''
    Write-Host "Package folder: $DownloadDirectory" -ForegroundColor Gray
    if ($script:LogPath) { Write-Host "Log: $script:LogPath" -ForegroundColor Gray }
    Write-Host "Microsoft Store listing: $StoreListingUrl" -ForegroundColor Gray
    Write-Host "Installer exit code: $exitCode" -ForegroundColor Yellow
    exit $exitCode
}
