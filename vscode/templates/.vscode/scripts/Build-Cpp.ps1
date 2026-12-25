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
    $result = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($LASTEXITCODE -ne 0 -or -not $result) { return $null }
    return ($result | Select-Object -First 1).Trim()
}

function Find-ProjectFile {
    param([string]$StartPath)
    if (-not (Test-Path -LiteralPath $StartPath)) { throw ('Project/source path not found: {0}' -f $StartPath) }
    $item = Get-Item -LiteralPath $StartPath
    $directory = if ($item.PSIsContainer) { $item } else { $item.Directory }
    while ($directory) {
        foreach ($pattern in @('*.sln','*.vcxproj')) {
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

function Invoke-MSBuild {
    param([string]$ProjectFile, [string]$BuildConfiguration)
    $vs = Get-VSInstallPath
    if (-not $vs) { throw 'Visual Studio MSBuild was not found. Run the VS Code installer with Build Tools enabled.' }
    $msbuild = Join-Path $vs 'MSBuild\Current\Bin\MSBuild.exe'
    if (-not (Test-Path -LiteralPath $msbuild)) { throw ('MSBuild executable not found: {0}' -f $msbuild) }
    Write-Host ('Building C++ project with MSBuild: {0}' -f $ProjectFile)
    & $msbuild $ProjectFile '/m' '/t:Build' ('/p:Configuration={0}' -f $BuildConfiguration) '/p:Platform=x64' '/verbosity:minimal'
    if ($LASTEXITCODE -ne 0) { throw ('MSBuild failed with exit code {0}.' -f $LASTEXITCODE) }
}

function Import-VsDevEnvironment {
    param([string]$VisualStudioPath)
    $vsDevCmd = Join-Path $VisualStudioPath 'Common7\Tools\VsDevCmd.bat'
    if (-not (Test-Path -LiteralPath $vsDevCmd)) { throw ('VsDevCmd.bat not found: {0}' -f $vsDevCmd) }

    $command = 'call "{0}" -no_logo -arch=x64 -host_arch=x64 && set' -f $vsDevCmd
    $lines = & $env:ComSpec /d /s /c $command
    if ($LASTEXITCODE -ne 0) { throw ('VsDevCmd.bat failed with exit code {0}.' -f $LASTEXITCODE) }

    foreach ($line in $lines) {
        $separator = $line.IndexOf('=')
        if ($separator -le 0) { continue }
        $name = $line.Substring(0,$separator)
        $value = $line.Substring($separator + 1)
        if ($name -match '^[A-Za-z_][A-Za-z0-9_]*$') {
            [Environment]::SetEnvironmentVariable($name,$value,[EnvironmentVariableTarget]::Process)
        }
    }
}

if ($StandaloneFile -and $ProjectPath) { throw 'Use -StandaloneFile with -SourceFile, or -ProjectPath for a project build; do not combine them.' }
if ([string]::IsNullOrWhiteSpace($SourceFile) -and [string]::IsNullOrWhiteSpace($ProjectPath)) {
    throw 'Pass -SourceFile for a standalone C/C++ file or -ProjectPath for a solution/project workspace.'
}

$searchPath = if ($ProjectPath) { $ProjectPath } else { $SourceFile }
$project = $null
if (-not $StandaloneFile) {
    $project = Find-ProjectFile -StartPath $searchPath
}
if ($project) {
    Invoke-MSBuild -ProjectFile $project -BuildConfiguration $Configuration
    exit 0
}
if ($ProjectPath) {
    throw ('No .sln or .vcxproj was found in {0} or its parent directories.' -f $ProjectPath)
}
if (-not (Test-Path -LiteralPath $SourceFile -PathType Leaf)) { throw ('Source file not found: {0}' -f $SourceFile) }

$source = (Resolve-Path -LiteralPath $SourceFile).Path
$extension = [IO.Path]::GetExtension($source).ToLowerInvariant()
if ($extension -notin @('.c','.cc','.cpp','.cxx')) {
    throw 'The C/C++ standalone task accepts .c, .cc, .cpp, or .cxx source files.'
}

$vs = Get-VSInstallPath
if (-not $vs) { throw 'Visual Studio MSVC Build Tools were not found. Run the VS Code installer with Build Tools enabled.' }
Import-VsDevEnvironment -VisualStudioPath $vs
$clCommand = Get-Command cl.exe -ErrorAction SilentlyContinue
if (-not $clCommand) { throw 'cl.exe was not found after importing the Visual Studio x64 environment.' }

$sourceDirectory = Split-Path -Parent $source
$baseName = [IO.Path]::GetFileNameWithoutExtension($source)
$outputDirectory = Join-Path $sourceDirectory ('bin\' + $Configuration)
$objectDirectory = Join-Path $sourceDirectory ('obj\' + $Configuration)
New-Item -ItemType Directory -Path $outputDirectory -Force | Out-Null
New-Item -ItemType Directory -Path $objectDirectory -Force | Out-Null
$outputExe = Join-Path $outputDirectory ($baseName + '.exe')
$outputPdb = Join-Path $objectDirectory ($baseName + '.pdb')
$objectPrefix = $objectDirectory + [string][char]92

$arguments = @('/nologo','/W4','/DWIN32','/D_WINDOWS')
if ($extension -eq '.c') {
    $arguments += @('/TC','/std:c17')
}
else {
    $arguments += @('/TP','/EHsc','/std:c++20')
}
if ($Configuration -eq 'Debug') {
    $arguments += @('/Zi','/Od','/DDEBUG','/D_DEBUG','/MDd',('/Fd' + $outputPdb))
}
else {
    $arguments += @('/O2','/DNDEBUG','/MD')
}
$arguments += @(('/Fe:' + $outputExe),('/Fo' + $objectPrefix),$source)
if ($Configuration -eq 'Debug') { $arguments += @('/link','/DEBUG') }

Write-Host ('C/C++ compiler: {0}' -f $clCommand.Source)
Write-Host ('Configuration: {0}' -f $Configuration)
Write-Host 'Target architecture: x64'
& $clCommand.Source @arguments
if ($LASTEXITCODE -ne 0) { throw ('cl.exe failed with exit code {0}.' -f $LASTEXITCODE) }
Write-Host ('Build succeeded: {0}' -f $outputExe)
