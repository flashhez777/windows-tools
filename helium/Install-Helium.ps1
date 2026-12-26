#requires -Version 5.1
[CmdletBinding()]
param([switch]$SkipLocaleCleanup,[switch]$SkipPolicies,[switch]$NoDesktopShortcut,[switch]$AllowUnverifiedDownload)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'; $ProgressPreference='SilentlyContinue'
$script:LogPath=Join-Path $env:TEMP 'Flash-Helium-Installer.log'
function Write-Log { param([string]$Message,[ValidateSet('INFO','WARN','ERROR')][string]$Level='INFO'); $line='[{0}] [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$Level,$Message; Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8; Write-Host $line }
function Get-HeliumInstallPath {
 $paths=@((Join-Path $env:LOCALAPPDATA 'imput\Helium\Application\chrome.exe'),(Join-Path $env:ProgramFiles 'imput\Helium\Application\chrome.exe'),(Join-Path ([Environment]::GetFolderPath('ProgramFilesX86')) 'imput\Helium\Application\chrome.exe'))
 foreach($p in $paths){if($p -and (Test-Path -LiteralPath $p -PathType Leaf)){return $p}}; return $null
}
$downloadDir=$null
try {
 Set-Content -LiteralPath $script:LogPath -Value 'Flash Helium installer started.' -Encoding UTF8
 if([Environment]::OSVersion.Version.Major -lt 10){throw 'Helium requires Windows 10 or later.'}
 $arch=$env:PROCESSOR_ARCHITEW6432; if(-not $arch){$arch=$env:PROCESSOR_ARCHITECTURE}
 if($arch -match 'ARM64'){$suffix='_arm64-installer.exe'} elseif($arch -match 'AMD64'){$suffix='_x64-installer.exe'} else {throw "Unsupported Windows architecture: $arch"}
 Write-Log 'Querying official Helium Windows release metadata.'
 $release=Invoke-RestMethod -Uri 'https://api.github.com/repos/imputnet/helium-windows/releases/latest' -Headers @{'Accept'='application/vnd.github+json';'X-GitHub-Api-Version'='2022-11-28';'User-Agent'='Flash-Helium-Installer'} -TimeoutSec 45
 if(-not $release.tag_name -or -not $release.assets){throw 'GitHub returned incomplete release metadata.'}
 $asset=@($release.assets | Where-Object {$_.name.EndsWith($suffix,[StringComparison]::OrdinalIgnoreCase)} | Select-Object -First 1)
 if($asset.Count -ne 1 -or -not $asset[0].browser_download_url){throw "No official installer matching *$suffix found in release $($release.tag_name)."}
 $asset=$asset[0]; $digest=[string]$asset.digest
 if($digest -notmatch '^sha256:[a-fA-F0-9]{64}$' -and -not $AllowUnverifiedDownload){throw 'Release API did not provide a SHA-256 digest. Refusing an unverified installer.'}
 $downloadDir=Join-Path $env:TEMP ('Flash-Helium-'+[guid]::NewGuid().ToString('N')); New-Item -ItemType Directory -Path $downloadDir -Force | Out-Null
 $installer=Join-Path $downloadDir $asset.name
 Write-Log "Downloading Helium $($release.tag_name) from official GitHub release."
 Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $installer -UseBasicParsing -TimeoutSec 900
 if(-not (Test-Path -LiteralPath $installer -PathType Leaf) -or (Get-Item -LiteralPath $installer).Length -lt 10MB){throw 'Downloaded installer is missing or unexpectedly small.'}
 if($digest -match '^sha256:([a-fA-F0-9]{64})$'){
  $expected=$Matches[1].ToUpperInvariant(); $actual=(Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash
  if($actual -ne $expected){throw "SHA-256 mismatch. Expected $expected; got $actual."}; Write-Log "SHA-256 verified: $actual"
 } else {Write-Log 'WARNING: proceeding without publisher digest due to explicit override.' 'WARN'}
 $sig=Get-AuthenticodeSignature -FilePath $installer
 if($sig.Status -ne 'Valid' -and -not $AllowUnverifiedDownload){throw "Authenticode signature is $($sig.Status); refusing to install."}
 if($sig.Status -ne 'Valid'){Write-Log "Authenticode status $($sig.Status); explicit override supplied." 'WARN'}
 $existing=Get-HeliumInstallPath
 if($existing){Write-Log "Existing installation found: $existing. Running official installer in update/repair mode."}else{Write-Log 'Installing Helium for the current user.'}
 Write-Log 'Launching official NSIS installer silently (/S); browser launch is suppressed by upstream setup.'
 $p=Start-Process -FilePath $installer -ArgumentList @('/S') -Wait -PassThru -WindowStyle Hidden
 if($p.ExitCode -ne 0){throw "Helium installer exit code: $($p.ExitCode)."}
 $browserExe=Get-HeliumInstallPath
 if(-not $browserExe){Start-Sleep -Seconds 2; $browserExe=Get-HeliumInstallPath}
 if(-not $browserExe){throw 'Installer returned success, but chrome.exe was not found in known Helium install locations.'}
 Write-Log "Installed executable verified: $browserExe"
 if(-not $SkipPolicies){
  $key='HKCU:\Software\Policies\Helium'; New-Item -Path $key -Force | Out-Null
  New-ItemProperty -Path $key -Name MetricsReportingEnabled -PropertyType DWord -Value 0 -Force | Out-Null
  New-ItemProperty -Path $key -Name UserFeedbackAllowed -PropertyType DWord -Value 0 -Force | Out-Null
  New-ItemProperty -Path $key -Name BackgroundModeEnabled -PropertyType DWord -Value 0 -Force | Out-Null
  Write-Log 'Applied per-user Helium policies: metrics reporting off, feedback reporting off, background mode off.'
 }
 if(-not $SkipLocaleCleanup){
  $app=Split-Path -Parent $browserExe; $locale=Join-Path $app 'Locales'; if(-not (Test-Path $locale -PathType Container)){$locale=Join-Path $app 'locales'}
  if(Test-Path $locale -PathType Container){
   $keep=@('en-US'); $culture=[Globalization.CultureInfo]::CurrentUICulture
   while($culture -and $culture.Name){$keep+=$culture.Name;$culture=$culture.Parent}; $keep=@($keep|Where-Object {$_}|Select-Object -Unique)
   $removed=0
   Get-ChildItem -LiteralPath $locale -File -Filter '*.pak' | ForEach-Object {$name=[IO.Path]::GetFileNameWithoutExtension($_.Name);if($name -notin $keep){Remove-Item -LiteralPath $_.FullName -Force;$removed++}}
   Write-Log "Removed $removed unused locale .pak files; retained $($keep -join ', ')."
  } else {Write-Log 'Locale folder not found; cleanup skipped.' 'WARN'}
 }
 if(-not $NoDesktopShortcut){
  $desktop=[Environment]::GetFolderPath('Desktop')
  if($desktop){$shell=New-Object -ComObject WScript.Shell;$lnk=$shell.CreateShortcut((Join-Path $desktop 'Helium.lnk'));$lnk.TargetPath=$browserExe;$lnk.WorkingDirectory=Split-Path -Parent $browserExe;$lnk.Description='Helium Browser';$lnk.Save();Write-Log 'Desktop shortcut created.'}
 }
 Write-Log "SUCCESS: Helium $($release.tag_name) installed and configured. No profiles or other browsers were modified."
 exit 0
} catch {
 Write-Log $_.Exception.Message 'ERROR'; Write-Log 'Setup failed. Existing browser profiles were not deleted or modified.' 'ERROR'; exit 1
} finally {
 if($downloadDir -and (Test-Path -LiteralPath $downloadDir)){Remove-Item -LiteralPath $downloadDir -Recurse -Force -ErrorAction SilentlyContinue}
}