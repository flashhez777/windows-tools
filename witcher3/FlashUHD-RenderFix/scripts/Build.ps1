[CmdletBinding()]
param(
    [ValidateSet('Debug','Release')][string]$Configuration = 'Release',
    [switch]$Sign
)
$ErrorActionPreference = 'Stop'
$Root = Split-Path -Parent $PSScriptRoot
$Dist = Join-Path $Root 'dist'
New-Item -ItemType Directory -Force -Path $Dist | Out-Null

$VsWhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
if (-not (Test-Path $VsWhere)) { throw 'Install Visual Studio 2022 Build Tools with Desktop development with C++.' }
$Vs = & $VsWhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
if (-not $Vs) { throw 'MSVC x64 toolchain not found.' }
$MSBuild = Join-Path $Vs 'MSBuild\Current\Bin\MSBuild.exe'
if (-not (Test-Path $MSBuild)) { throw 'MSBuild.exe not found.' }

$Csc = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$SystemManagement = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\System.Management.dll'
if (-not (Test-Path $Csc)) { throw '.NET Framework csc.exe not found.' }
if (-not (Test-Path $SystemManagement)) { throw 'System.Management reference assembly not found.' }

$Project = Join-Path $Root 'src\Native\FlashUHDNative.vcxproj'
& $MSBuild $Project /m /p:Configuration=$Configuration /p:Platform=x64 /verbosity:minimal
if ($LASTEXITCODE -ne 0) { throw "Native build failed: $LASTEXITCODE" }

$ManagedOut = Join-Path $Dist 'FlashUHDDetector.exe'
$Source = Join-Path $Root 'src\Managed\Program.cs'
& $Csc /nologo /target:exe /platform:anycpu /optimize+ /r:$SystemManagement /out:$ManagedOut $Source
if ($LASTEXITCODE -ne 0) { throw "Managed build failed: $LASTEXITCODE" }

if ($Sign) {
    if (-not $env:FLASH_SIGN_PFX -or -not $env:FLASH_SIGN_PASSWORD) {
        throw 'Set FLASH_SIGN_PFX and FLASH_SIGN_PASSWORD before using -Sign.'
    }
    $SignTool = Get-ChildItem (Join-Path $Vs 'Windows Kits\10\bin') -Filter signtool.exe -Recurse |
        Where-Object { $_.FullName -match '\\x64\\signtool.exe$' } |
        Sort-Object FullName -Descending | Select-Object -First 1
    if (-not $SignTool) { throw 'Windows SDK SignTool not found.' }
    foreach ($Binary in @($ManagedOut, (Join-Path $Dist 'FlashUHDNative.exe'))) {
        & $SignTool.FullName sign /fd SHA256 /f $env:FLASH_SIGN_PFX /p $env:FLASH_SIGN_PASSWORD /tr http://timestamp.digicert.com /td SHA256 $Binary
        if ($LASTEXITCODE -ne 0) { throw "Signing failed: $Binary" }
    }
}
Write-Host "Build completed: $Dist"
