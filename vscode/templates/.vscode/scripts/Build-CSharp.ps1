[CmdletBinding()]
param(
    [string]$SourceFile,
    [string]$ProjectPath,
    [switch]$StandaloneFile,
    [ValidateSet('Debug','Release')][string]$Configuration = 'Debug'
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-VSInstallPath {
    $pf86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
    $vswhere = Join-Path $pf86 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (-not (Test-Path -LiteralPath $vswhere)) { return $null }
    $result = & $vswhere -latest -products '*' -requires Microsoft.Component.MSBuild -property installationPath
    if ($LASTEXITCODE -ne 0 -or -not $result) { return $null }
    return ($result | Select-Object -First 1).Trim()
}

function Find-ProjectFile {
    param([string]$StartPath, [string[]]$Patterns)

    if (-not (Test-Path -LiteralPath $StartPath)) { throw ('Project/source path not found: {0}' -f $StartPath) }
    $item = Get-Item -LiteralPath $StartPath
    $directory = if ($item.PSIsContainer) { $item } else { $item.Directory }
    while ($directory) {
        foreach ($pattern in $Patterns) {
            $matches = @(Get-ChildItem -LiteralPath $directory.FullName -Filter $pattern -File -ErrorAction SilentlyContinue)
            if ($matches.Count -gt 1) {
                throw ('Multiple {0} files found in {1}. Build from a directory containing one unambiguous solution/project.' -f $pattern,$directory.FullName)
            }
            if ($matches.Count -eq 1) { return $matches[0].FullName }
        }
        $directory = $directory.Parent
    }
    return $null
}

function Invoke-NuGetRestore {
    param([string]$ProjectFile)
    $projectDirectory = Split-Path -Parent $ProjectFile
    $legacyPackages = @(Get-ChildItem -LiteralPath $projectDirectory -Filter 'packages.config' -File -Recurse -ErrorAction SilentlyContinue |
        Where-Object { $_.FullName -notmatch '[\\/](bin|obj)[\\/]' })
    if ($legacyPackages.Count -eq 0) { return }

    $nugetExe = $env:FLASH_NUGET_EXE
    if ([string]::IsNullOrWhiteSpace($nugetExe) -or -not (Test-Path -LiteralPath $nugetExe)) {
        $nugetExe = Join-Path $env:LOCALAPPDATA 'Flash\Tools\NuGet\nuget.exe'
    }
    if (-not (Test-Path -LiteralPath $nugetExe)) {
        throw 'NuGet CLI is required to restore legacy packages.config dependencies. Run Install-VSCode.bat first.'
    }

    if ([IO.Path]::GetExtension($ProjectFile) -ieq '.sln') {
        Write-Host ('Restoring legacy NuGet packages for solution: {0}' -f $ProjectFile)
        & $nugetExe restore $ProjectFile -NonInteractive -Verbosity quiet
        if ($LASTEXITCODE -ne 0) { throw ('NuGet solution restore failed with exit code {0}.' -f $LASTEXITCODE) }
    }
    else {
        foreach ($config in $legacyPackages) {
            Write-Host ('Restoring packages.config: {0}' -f $config.FullName)
            & $nugetExe restore $config.FullName -PackagesDirectory (Join-Path $projectDirectory 'packages') -NonInteractive -Verbosity quiet
            if ($LASTEXITCODE -ne 0) { throw ('NuGet restore failed for {0} with exit code {1}.' -f $config.FullName,$LASTEXITCODE) }
        }
    }
}

function Invoke-MSBuild {
    param([string]$ProjectFile, [string]$BuildConfiguration)
    $vs = Get-VSInstallPath
    if (-not $vs) { throw 'Visual Studio MSBuild was not found. Run the VS Code installer with Build Tools enabled.' }
    $msbuild = Join-Path $vs 'MSBuild\Current\Bin\MSBuild.exe'
    if (-not (Test-Path -LiteralPath $msbuild)) { throw ('MSBuild executable not found: {0}' -f $msbuild) }
    Invoke-NuGetRestore -ProjectFile $ProjectFile
    Write-Host ('Building project with MSBuild: {0}' -f $ProjectFile)
    & $msbuild $ProjectFile '/m' '/t:Build' '/restore' ('/p:Configuration={0}' -f $BuildConfiguration) '/verbosity:minimal'
    if ($LASTEXITCODE -ne 0) { throw ('MSBuild failed with exit code {0}.' -f $LASTEXITCODE) }
}

if ($StandaloneFile -and $ProjectPath) { throw 'Use -StandaloneFile with -SourceFile, or -ProjectPath for a project build; do not combine them.' }
if ([string]::IsNullOrWhiteSpace($SourceFile) -and [string]::IsNullOrWhiteSpace($ProjectPath)) {
    throw 'Pass -SourceFile for a standalone .cs file or -ProjectPath for a solution/project workspace.'
}

$searchPath = if ($ProjectPath) { $ProjectPath } else { $SourceFile }
$project = $null
if (-not $StandaloneFile) {
    $project = Find-ProjectFile -StartPath $searchPath -Patterns @('*.sln','*.csproj')
}
if ($project) {
    Invoke-MSBuild -ProjectFile $project -BuildConfiguration $Configuration
    exit 0
}
if ($ProjectPath) {
    throw ('No .sln or .csproj was found in {0} or its parent directories.' -f $ProjectPath)
}
if (-not (Test-Path -LiteralPath $SourceFile -PathType Leaf)) { throw ('Source file not found: {0}' -f $SourceFile) }
if ([IO.Path]::GetExtension($SourceFile) -ine '.cs') { throw 'The C# standalone task only accepts .cs source files. Use the C/C++ task for native source files.' }

function Get-NuGetExecutable {
    $nugetExe = $env:FLASH_NUGET_EXE
    if ([string]::IsNullOrWhiteSpace($nugetExe) -or -not (Test-Path -LiteralPath $nugetExe)) {
        $nugetExe = Join-Path $env:LOCALAPPDATA 'Flash\Tools\NuGet\nuget.exe'
    }
    if (-not (Test-Path -LiteralPath $nugetExe)) {
        $command = Get-Command nuget.exe -ErrorAction SilentlyContinue
        if ($command) { $nugetExe = $command.Source }
    }
    if (-not (Test-Path -LiteralPath $nugetExe)) {
        throw 'NuGet CLI is required for the C# compiler fallback. Run Install-VSCode.bat first.'
    }
    return $nugetExe
}

function Install-NuGetPackage {
    param([string]$PackageId,[string]$PackageRoot,[string]$NuGetExe)
    $existing = Get-ChildItem -LiteralPath $PackageRoot -Directory -Filter ($PackageId + '.*') -ErrorAction SilentlyContinue |
        Sort-Object -Property LastWriteTime -Descending | Select-Object -First 1
    if ($existing) { return $existing.FullName }
    Write-Host ('Installing NuGet fallback package: {0}' -f $PackageId)
    & $NuGetExe install $PackageId -OutputDirectory $PackageRoot -NonInteractive -Verbosity quiet -Source 'https://api.nuget.org/v3/index.json'
    if ($LASTEXITCODE -ne 0) { throw ('NuGet install failed for {0} (exit {1}).' -f $PackageId,$LASTEXITCODE) }
    $installed = Get-ChildItem -LiteralPath $PackageRoot -Directory -Filter ($PackageId + '.*') -ErrorAction SilentlyContinue |
        Sort-Object -Property LastWriteTime -Descending | Select-Object -First 1
    if (-not $installed) { throw ('NuGet package directory was not created for {0}.' -f $PackageId) }
    return $installed.FullName
}

function Resolve-CSharpCompilerAndReferences {
    $vs = Get-VSInstallPath
    $csc = $null
    if ($vs) {
        $candidate = Join-Path $vs 'MSBuild\Current\Bin\Roslyn\csc.exe'
        if (Test-Path -LiteralPath $candidate) { $csc = $candidate }
    }

    $pf86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
    $referenceRoot = Join-Path $pf86 'Reference Assemblies\Microsoft\Framework\.NETFramework\v4.8'
    if (-not (Test-Path -LiteralPath (Join-Path $referenceRoot 'mscorlib.dll'))) { $referenceRoot = $null }

    if (-not $csc -or -not $referenceRoot) {
        $nugetExe = Get-NuGetExecutable
        $packageRoot = Join-Path $env:LOCALAPPDATA 'Flash\Tools\NuGet\packages'
        New-Item -ItemType Directory -Path $packageRoot -Force | Out-Null
    }

    if (-not $csc) {
        $compilerPackage = Install-NuGetPackage -PackageId 'Microsoft.Net.Compilers.Toolset' -PackageRoot $packageRoot -NuGetExe $nugetExe
        $compiler = Get-ChildItem -LiteralPath $compilerPackage -Filter 'csc.exe' -File -Recurse |
            Where-Object { $_.FullName -match '[\\/]tasks[\\/]net472[\\/]csc\.exe$' } | Select-Object -First 1
        if (-not $compiler) {
            $compiler = Get-ChildItem -LiteralPath $compilerPackage -Filter 'csc.exe' -File -Recurse | Select-Object -First 1
        }
        if (-not $compiler) { throw 'NuGet Roslyn package was installed but no csc.exe was found.' }
        $csc = $compiler.FullName
        Write-Host ('Using NuGet Roslyn fallback: {0}' -f $csc)
    }

    if (-not $referenceRoot) {
        $referencePackage = Install-NuGetPackage -PackageId 'Microsoft.NETFramework.ReferenceAssemblies.net48' -PackageRoot $packageRoot -NuGetExe $nugetExe
        $reference = Get-ChildItem -LiteralPath $referencePackage -Filter 'mscorlib.dll' -File -Recurse |
            Where-Object { $_.FullName -match '[\\/]\.NETFramework[\\/]v4\.8[\\/]mscorlib\.dll$' } | Select-Object -First 1
        if (-not $reference) {
            $reference = Get-ChildItem -LiteralPath $referencePackage -Filter 'mscorlib.dll' -File -Recurse | Select-Object -First 1
        }
        if (-not $reference) { throw 'NuGet .NET Framework 4.8 reference package was installed but mscorlib.dll was not found.' }
        $referenceRoot = $reference.Directory.FullName
        Write-Host ('Using NuGet .NET Framework 4.8 reference fallback: {0}' -f $referenceRoot)
    }

    return [pscustomobject]@{ Csc = $csc; ReferenceRoot = $referenceRoot }
}

$compileTools = Resolve-CSharpCompilerAndReferences
$csc = $compileTools.Csc
$referenceRoot = $compileTools.ReferenceRoot

$source = (Resolve-Path -LiteralPath $SourceFile).Path
$sourceDirectory = Split-Path -Parent $source
$baseName = [IO.Path]::GetFileNameWithoutExtension($source)
$outputDirectory = Join-Path $sourceDirectory ('bin\' + $Configuration)
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
$outputExe = Join-Path $outputDirectory ($baseName + '.exe')
$outputPdb = Join-Path $outputDirectory ($baseName + '.pdb')

$referenceNames = @(
    'mscorlib.dll','System.dll','System.Core.dll','System.Data.dll',
    'System.Drawing.dll','System.Windows.Forms.dll','System.Xml.dll',
    'System.Xml.Linq.dll','System.Net.Http.dll','Microsoft.CSharp.dll',
    'System.Runtime.Serialization.dll','System.Configuration.dll'
)
$arguments = @('/nologo','/target:exe','/langversion:latest','/warn:4')
foreach ($referenceName in $referenceNames) {
    $reference = Join-Path $referenceRoot $referenceName
    if (Test-Path -LiteralPath $reference) { $arguments += ('/reference:' + $reference) }
}
$arguments += ('/out:' + $outputExe)

if ($Configuration -eq 'Debug') {
    $arguments += @('/debug:full',('/pdb:' + $outputPdb),'/optimize-','/define:DEBUG;TRACE')
}
else {
    $arguments += @('/debug-','/optimize+','/define:TRACE')
}
$arguments += $source

Write-Host ('C# compiler: {0}' -f $csc)
Write-Host ('.NET Framework references: {0}' -f $referenceRoot)
Write-Host ('Configuration: {0}' -f $Configuration)
& $csc @arguments
if ($LASTEXITCODE -ne 0) { throw ('csc.exe failed with exit code {0}.' -f $LASTEXITCODE) }
Write-Host ('Build succeeded: {0}' -f $outputExe)
