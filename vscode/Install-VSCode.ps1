[CmdletBinding()]
param(
    [switch]$SkipBuildTools,
    [switch]$SkipExtensions,
    [switch]$NoLaunch,
    [switch]$NoFileAssociations,
    [switch]$NoContextMenu,
    [switch]$SkipLanguageToolchains
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$script:LogPath = Join-Path $env:TEMP 'Flash-VSCode-Installer.log'
[Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12

function Write-Log {
    param([string]$Message, [ValidateSet('INFO','WARN','ERROR')][string]$Level = 'INFO')
    $line = '[{0}] [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $Level, $Message
    Write-Host $line
    Add-Content -LiteralPath $script:LogPath -Value $line -Encoding UTF8
}

function Invoke-FlashDownload {
    param([string]$Uri,[string]$Destination)
    $parent=Split-Path -Parent $Destination
    if($parent){New-Item -ItemType Directory -Path $parent -Force|Out-Null}
    if(Test-Path -LiteralPath $Destination){Remove-Item -LiteralPath $Destination -Force}
    $curl=Get-Command curl.exe -ErrorAction SilentlyContinue
    if($curl){
        Write-Log ('curl.exe: {0}' -f $Uri)
        & $curl.Source --fail --location --silent --show-error --retry 3 --connect-timeout 20 --max-time 1800 --output $Destination $Uri
        if($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $Destination) -and (Get-Item -LiteralPath $Destination).Length -gt 0){return $Destination}
        Write-Log 'curl.exe failed; falling back to Invoke-WebRequest.' 'WARN'
        if(Test-Path -LiteralPath $Destination){Remove-Item -LiteralPath $Destination -Force}
    }
    Invoke-WebRequest -UseBasicParsing -Uri $Uri -OutFile $Destination -TimeoutSec 1800
    if(-not(Test-Path -LiteralPath $Destination) -or (Get-Item -LiteralPath $Destination).Length -eq 0){throw ('Empty download: {0}' -f $Uri)}
    return $Destination
}
function Add-FlashUserPath {
    param([string]$Directory)
    if(-not(Test-Path -LiteralPath $Directory -PathType Container)){throw ('Missing PATH directory: {0}' -f $Directory)}
    $userPath=[Environment]::GetEnvironmentVariable('Path',[System.EnvironmentVariableTarget]::User)
    $userItems=@($userPath -split ';'|Where-Object{$_ -and $_ -ne $Directory})
    [Environment]::SetEnvironmentVariable('Path',((@($Directory)+$userItems)-join ';'),[System.EnvironmentVariableTarget]::User)
    $processItems=@($env:Path -split ';'|Where-Object{$_ -and $_ -ne $Directory})
    $env:Path=(@($Directory)+$processItems)-join ';'
}
function Ensure-NuGetCli {
    $directory=Join-Path $env:LOCALAPPDATA 'Flash\Tools\NuGet'
    $nugetExe=Join-Path $directory 'nuget.exe'
    New-Item -ItemType Directory -Path $directory -Force|Out-Null
    if(-not(Test-Path -LiteralPath $nugetExe)){Invoke-FlashDownload 'https://dist.nuget.org/win-x86-commandline/latest/nuget.exe' $nugetExe|Out-Null}
    if((Get-Item -LiteralPath $nugetExe).Length -lt 1MB){throw 'NuGet CLI download is unexpectedly small.'}
    & $nugetExe help|Out-Null
    if($LASTEXITCODE -ne 0){throw 'NuGet CLI startup check failed.'}
    [Environment]::SetEnvironmentVariable('FLASH_NUGET_EXE',$nugetExe,[System.EnvironmentVariableTarget]::User)
    Add-FlashUserPath $directory
    Write-Log ('NuGet CLI ready: {0}' -f $nugetExe)
}
function Get-GitHubAssetUri {
    param([string]$Repository,[string]$Pattern)
    $release=Invoke-RestMethod -UseBasicParsing -Uri ('https://api.github.com/repos/{0}/releases/latest' -f $Repository) -Headers @{'User-Agent'='flashhez777-windows-tools'}
    $asset=$release.assets|Where-Object{$_.name -match $Pattern}|Select-Object -First 1
    if(-not $asset){throw ('No matching release asset found for {0}.' -f $Repository)}
    return [string]$asset.browser_download_url
}
function Install-FlashMsi {
    param([string]$Path)
    $systemDirectory=Join-Path $env:WINDIR 'System32'
    if([Environment]::Is64BitOperatingSystem -and -not [Environment]::Is64BitProcess){$systemDirectory=Join-Path $env:WINDIR 'Sysnative'}
    $quoted='"'+$Path+'"'
    $process=Start-Process -FilePath (Join-Path $systemDirectory 'msiexec.exe') -ArgumentList @('/i',$quoted,'/qn','/norestart') -Verb RunAs -Wait -PassThru
    if($process.ExitCode -notin @(0,3010)){throw ('MSI installation failed with exit code {0}.' -f $process.ExitCode)}
}
function Test-ToolchainCommand {
    param([string]$Id)

    switch ($Id) {
        'Microsoft.DotNet.SDK.10' {
            $dotnet = Get-Command dotnet.exe -ErrorAction SilentlyContinue
            if (-not $dotnet) { return $false }
            $installedSdks = & $dotnet.Source --list-sdks 2>$null
            return [bool]($installedSdks | Where-Object { $_ -match '^\s*10\.\d+\.' })
        }
        'Python.Python.3.14' {
            $python = Get-Command python.exe -ErrorAction SilentlyContinue
            if ($python) {
                $version = & $python.Source --version 2>&1 | Out-String
                if ($version -match 'Python\s+3\.14(?:\.|\s|$)') { return $true }
            }
            $py = Get-Command py.exe -ErrorAction SilentlyContinue
            if ($py) {
                $version = & $py.Source -3.14 --version 2>&1 | Out-String
                if ($LASTEXITCODE -eq 0 -and $version -match 'Python\s+3\.14(?:\.|\s|$)') { return $true }
            }
            return $false
        }
        'Microsoft.OpenJDK.21' {
            $javac = Get-Command javac.exe -ErrorAction SilentlyContinue
            if ($javac) {
                $version = & $javac.Source -version 2>&1 | Out-String
                if ($version -match 'javac\s+21(?:\.|\s|$)') { return $true }
            }
            $jdkRoot = Join-Path $env:ProgramFiles 'Microsoft'
            if (Test-Path -LiteralPath $jdkRoot) {
                $jdk21 = Get-ChildItem -LiteralPath $jdkRoot -Directory -Filter 'jdk-21*' -ErrorAction SilentlyContinue |
                    Where-Object { Test-Path -LiteralPath (Join-Path $_.FullName 'bin\javac.exe') } | Select-Object -First 1
                if ($jdk21) { return $true }
            }
            return $false
        }
        'PHP.PHP.8.4' {
            $php = Get-Command php.exe -ErrorAction SilentlyContinue
            if (-not $php) { return $false }
            $version = & $php.Source -v 2>&1 | Out-String
            return [bool]($version -match 'PHP\s+8\.4(?:\.|\s|$)')
        }
        default {
            $names = switch ($Id) {
                'Git.Git' { @('git.exe') }
                'Microsoft.PowerShell' { @('pwsh.exe') }
                'OpenJS.NodeJS.LTS' { @('node.exe') }
                'GoLang.Go' { @('go.exe') }
                'Rustlang.Rustup' { @('rustup.exe') }
                'Kitware.CMake' { @('cmake.exe') }
                'Ninja-build.Ninja' { @('ninja.exe') }
                'Hashicorp.Terraform' { @('terraform.exe') }
                'GitHub.cli' { @('gh.exe') }
                default { @() }
            }
            foreach ($name in $names) {
                if (Get-Command $name -ErrorAction SilentlyContinue) { return $true }
            }
            return $false
        }
    }
}
function Install-LanguageToolchainFallback {
    param([string]$Id)
    $downloads=Join-Path $env:TEMP 'Flash-VSCode-FallbackDownloads'
    $programs=Join-Path $env:LOCALAPPDATA 'Programs'
    New-Item -ItemType Directory -Path $downloads -Force|Out-Null
    switch($Id){
        'Git.Git' {
            $uri=Get-GitHubAssetUri 'git-for-windows/git' '^Git-.*-64-bit\.exe$'
            $file=Join-Path $downloads 'Git-For-Windows.exe'
            Invoke-FlashDownload $uri $file|Out-Null
            $p=Start-Process $file -ArgumentList @('/VERYSILENT','/NORESTART','/SP-','/NOCANCEL') -Verb RunAs -Wait -PassThru
            if($p.ExitCode -notin @(0,3010)){throw ('Git installer exit: {0}' -f $p.ExitCode)}
        }
        'Microsoft.PowerShell' {
            $uri=Get-GitHubAssetUri 'PowerShell/PowerShell' '^PowerShell-.*-win-x64\.zip$'
            $file=Join-Path $downloads 'PowerShell-win-x64.zip'
            Invoke-FlashDownload $uri $file|Out-Null
            $directory=Join-Path $programs 'PowerShell'
            New-Item -ItemType Directory -Path $directory -Force|Out-Null
            Expand-Archive $file $directory -Force
            if(-not(Test-Path -LiteralPath (Join-Path $directory 'pwsh.exe'))){throw 'pwsh.exe missing from official PowerShell release archive.'}
            Add-FlashUserPath $directory
        }
        'Microsoft.DotNet.SDK.10' {
            $scriptFile=Join-Path $downloads 'dotnet-install.ps1'
            Invoke-FlashDownload 'https://dot.net/v1/dotnet-install.ps1' $scriptFile|Out-Null
            $directory=Join-Path $programs 'dotnet'
            & $scriptFile -Channel '10.0' -InstallDir $directory -NoPath
            if(-not(Test-Path -LiteralPath (Join-Path $directory 'dotnet.exe'))){throw 'dotnet-install.ps1 completed without producing dotnet.exe.'}
            [Environment]::SetEnvironmentVariable('DOTNET_ROOT',$directory,[System.EnvironmentVariableTarget]::User)
            $env:DOTNET_ROOT=$directory
            Add-FlashUserPath $directory
        }
        'Python.Python.3.14' {
            $uri=Get-GitHubAssetUri 'astral-sh/uv' '^uv-x86_64-pc-windows-msvc\.zip$'
            $file=Join-Path $downloads 'uv-windows-x64.zip'
            Invoke-FlashDownload $uri $file|Out-Null
            $directory=Join-Path $programs 'uv'
            New-Item -ItemType Directory -Path $directory -Force|Out-Null
            Expand-Archive $file $directory -Force
            $uv=Join-Path $directory 'uv.exe'
            if(-not(Test-Path -LiteralPath $uv)){throw 'uv.exe not found in Astral release archive.'}
            & $uv python install '3.14' --default
            if($LASTEXITCODE -ne 0){throw 'uv failed to install Python 3.14.'}
            $binOutput=& $uv python dir --bin
            if($LASTEXITCODE -ne 0 -or -not $binOutput){throw 'uv could not locate its Python executable directory.'}
            Add-FlashUserPath ([string]$binOutput).Trim()
            Add-FlashUserPath $directory
        }
        'OpenJS.NodeJS.LTS' {
            $index=Join-Path $downloads 'node-index.json'
            Invoke-FlashDownload 'https://nodejs.org/dist/index.json' $index|Out-Null
            $release=@(Get-Content $index -Raw|ConvertFrom-Json)|Where-Object{$_.lts -and $_.files -contains 'win-x64-msi'}|Select-Object -First 1
            if(-not $release){throw 'Node.js LTS MSI missing from official index.'}
            $version=[string]$release.version
            $file=Join-Path $downloads ('node-'+$version+'-x64.msi')
            Invoke-FlashDownload ('https://nodejs.org/dist/{0}/node-{0}-x64.msi' -f $version) $file|Out-Null
            Install-FlashMsi $file
        }
        'Microsoft.OpenJDK.21' {
            $file=Join-Path $downloads 'microsoft-jdk-21-x64.msi'
            Invoke-FlashDownload 'https://aka.ms/download-jdk/microsoft-jdk-21-windows-x64.msi' $file|Out-Null
            Install-FlashMsi $file
        }
        'GoLang.Go' {
            $index=Join-Path $downloads 'go-index.json'
            Invoke-FlashDownload 'https://go.dev/dl/?mode=json' $index|Out-Null
            $release=@(Get-Content $index -Raw|ConvertFrom-Json)|Where-Object{$_.stable}|Select-Object -First 1
            $package=$release.files|Where-Object{$_.os -eq 'windows' -and $_.arch -eq 'amd64' -and $_.kind -eq 'installer' -and $_.filename -like '*.msi'}|Select-Object -First 1
            if(-not $package){throw 'Go Windows amd64 MSI missing from official index.'}
            $file=Join-Path $downloads $package.filename
            Invoke-FlashDownload ('https://go.dev/dl/{0}' -f $package.filename) $file|Out-Null
            if((Get-FileHash $file -Algorithm SHA256).Hash -ne $package.sha256){throw 'Go MSI SHA-256 mismatch.'}
            Install-FlashMsi $file
        }
        'Rustlang.Rustup' {
            $file=Join-Path $downloads 'rustup-init.exe'
            Invoke-FlashDownload 'https://static.rust-lang.org/rustup/dist/x86_64-pc-windows-msvc/rustup-init.exe' $file|Out-Null
            $p=Start-Process $file -ArgumentList @('-y','--default-toolchain','stable') -Wait -PassThru
            if($p.ExitCode -ne 0){throw ('rustup-init exit: {0}' -f $p.ExitCode)}
            Add-FlashUserPath (Join-Path $env:USERPROFILE '.cargo\bin')
        }
        'Kitware.CMake' {
            $uri=Get-GitHubAssetUri 'Kitware/CMake' 'windows-x86_64\.msi$'
            $file=Join-Path $downloads 'cmake-windows-x64.msi'
            Invoke-FlashDownload $uri $file|Out-Null
            Install-FlashMsi $file
        }
        'Ninja-build.Ninja' {
            $uri=Get-GitHubAssetUri 'ninja-build/ninja' '^ninja-win\.zip$'
            $file=Join-Path $downloads 'ninja-win.zip'
            Invoke-FlashDownload $uri $file|Out-Null
            $directory=Join-Path $programs 'Ninja'
            New-Item -ItemType Directory -Path $directory -Force|Out-Null
            Expand-Archive $file $directory -Force
            Add-FlashUserPath $directory
        }
        'Hashicorp.Terraform' {
            $index=Join-Path $downloads 'terraform-index.json'
            Invoke-FlashDownload 'https://releases.hashicorp.com/terraform/index.json' $index|Out-Null
            $data=Get-Content $index -Raw|ConvertFrom-Json
            $versions=@($data.versions.PSObject.Properties.Name|Where-Object{$_ -match '^\d+\.\d+\.\d+$'}|ForEach-Object{[version]$_}|Sort-Object -Descending)
            if(-not $versions.Count){throw 'Terraform stable version index was empty.'}
            $version=$versions[0].ToString()
            $file=Join-Path $downloads ('terraform_'+$version+'_windows_amd64.zip')
            Invoke-FlashDownload ('https://releases.hashicorp.com/terraform/{0}/terraform_{0}_windows_amd64.zip' -f $version) $file|Out-Null
            $directory=Join-Path $programs 'Terraform'
            New-Item -ItemType Directory -Path $directory -Force|Out-Null
            Expand-Archive $file $directory -Force
            Add-FlashUserPath $directory
        }
        'GitHub.cli' {
            $uri=Get-GitHubAssetUri 'cli/cli' 'windows_amd64\.msi$'
            $file=Join-Path $downloads 'gh-windows-amd64.msi'
            Invoke-FlashDownload $uri $file|Out-Null
            Install-FlashMsi $file
        }
        'PHP.PHP.8.4' {
            $page=Invoke-WebRequest -UseBasicParsing -Uri 'https://windows.php.net/downloads/releases/' -TimeoutSec 120
            $matches=[regex]::Matches($page.Content,'php-8\.4\.(?<patch>\d+)-nts-Win32-vs17-x64\.zip',[System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
            if(-not $matches.Count){throw 'PHP 8.4 NTS x64 ZIP missing from official download index.'}
            $list=foreach($match in $matches){[pscustomobject]@{Version=[int]$match.Groups['patch'].Value;Name=$match.Value}}
            $name=($list|Sort-Object Version -Descending|Select-Object -First 1).Name
            $file=Join-Path $downloads $name
            Invoke-FlashDownload ('https://windows.php.net/downloads/releases/{0}' -f $name) $file|Out-Null
            $directory=Join-Path $programs 'PHP'
            New-Item -ItemType Directory -Path $directory -Force|Out-Null
            Expand-Archive $file $directory -Force
            if((Test-Path (Join-Path $directory 'php.ini-development')) -and -not(Test-Path (Join-Path $directory 'php.ini'))){Copy-Item (Join-Path $directory 'php.ini-development') (Join-Path $directory 'php.ini')}
            Add-FlashUserPath $directory
        }
        default{throw ('No direct fallback defined for {0}; WinGet is required for this package.' -f $Id)}
    }
    Refresh-ProcessPath
    Write-Log ('Direct fallback completed for {0}.' -f $Id)
}



function Assert-SupportedWindows {
    $os = Get-CimInstance -ClassName Win32_OperatingSystem
    $arch = [Environment]::GetEnvironmentVariable('PROCESSOR_ARCHITEW6432')
    if ([string]::IsNullOrWhiteSpace($arch)) { $arch = $env:PROCESSOR_ARCHITECTURE }
    if ($arch -ne 'AMD64') { throw ('Unsupported architecture: {0}. This installer requires Windows x64.' -f $arch) }
    if ($os.Caption -notmatch 'Windows 10|Windows 11') { throw ('Unsupported operating system: {0}' -f $os.Caption) }
    Write-Log ('Detected {0} ({1}).' -f $os.Caption, $arch)
}

function Get-WingetPath {
    $cmd = Get-Command winget.exe -ErrorAction SilentlyContinue
    if ($cmd) { return $cmd.Source }
    $candidate = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\winget.exe'
    if (Test-Path -LiteralPath $candidate) { return $candidate }
    return $null
}

function Assert-MicrosoftSignature {
    param([Parameter(Mandatory = $true)][string]$Path)
    $signature = Get-AuthenticodeSignature -FilePath $Path
    if ($signature.Status -ne [System.Management.Automation.SignatureStatus]::Valid) {
        throw ('Downloaded executable has no valid Authenticode signature: {0}' -f $Path)
    }
    if ($signature.SignerCertificate.Subject -notmatch 'Microsoft Corporation') {
        throw ('Unexpected executable publisher: {0}' -f $signature.SignerCertificate.Subject)
    }
    Write-Log ('Authenticode publisher verified: {0}' -f $signature.SignerCertificate.Subject)
}

function Install-VSCode {
    $codeCandidates = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Microsoft VS Code\Code.exe'),
        (Join-Path $env:ProgramFiles 'Microsoft VS Code\Code.exe')
    )
    $codeExe = $codeCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1

    if (-not $codeExe) {
        $winget = Get-WingetPath
        if ($winget) {
            Write-Log 'Installing Visual Studio Code stable through winget.'
            & $winget install --id Microsoft.VisualStudioCode --exact --scope user --silent --accept-package-agreements --accept-source-agreements
            if ($LASTEXITCODE -ne 0) { Write-Log ('winget exit code {0}; trying Microsoft installer.' -f $LASTEXITCODE) 'WARN' }
            $codeExe = $codeCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        }
        if (-not $codeExe) {
            $installer = Join-Path $env:TEMP 'VSCodeUserSetup-x64.exe'
            Write-Log 'Downloading current stable VS Code user installer from Microsoft.'
            Invoke-FlashDownload 'https://update.code.visualstudio.com/latest/win32-x64-user/stable' $installer | Out-Null
            Assert-MicrosoftSignature -Path $installer
            $process = Start-Process -FilePath $installer -ArgumentList @('/VERYSILENT','/NORESTART','/MERGETASKS=addtopath,!runcode') -Wait -PassThru
            if ($process.ExitCode -notin @(0,3010)) { throw ('VS Code installer failed with exit code {0}.' -f $process.ExitCode) }
            $codeExe = $codeCandidates | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
        }
    }
    if (-not $codeExe) { throw 'VS Code was not found after installation.' }
    Write-Log ('VS Code executable: {0}' -f $codeExe)
    return $codeExe
}

function Get-VSWherePath {
    $pf86 = [Environment]::GetEnvironmentVariable('ProgramFiles(x86)')
    $candidate = Join-Path $pf86 'Microsoft Visual Studio\Installer\vswhere.exe'
    if (Test-Path -LiteralPath $candidate) { return $candidate }
    return $null
}

function Get-VisualStudioPath {
    $vswhere = Get-VSWherePath
    if (-not $vswhere) { return $null }
    $found = & $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($LASTEXITCODE -ne 0 -or -not $found) { return $null }
    return ($found | Select-Object -First 1).Trim()
}

function Get-VSBuildToolsPath {
    $vswhere = Get-VSWherePath
    if (-not $vswhere) { return $null }
    $found = & $vswhere -latest -products Microsoft.VisualStudio.Product.BuildTools -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($LASTEXITCODE -ne 0 -or -not $found) { return $null }
    return ($found | Select-Object -First 1).Trim()
}

function Test-BuildToolsReady {
    $vs = Get-VisualStudioPath
    if (-not $vs) { return $false }
    $cl = Get-ChildItem -LiteralPath (Join-Path $vs 'VC\Tools\MSVC') -Filter cl.exe -File -Recurse -ErrorAction SilentlyContinue | Select-Object -First 1
    $msbuild = Join-Path $vs 'MSBuild\Current\Bin\MSBuild.exe'
    $csc = Join-Path $vs 'MSBuild\Current\Bin\Roslyn\csc.exe'
    $refs = Join-Path ([Environment]::GetEnvironmentVariable('ProgramFiles(x86)')) 'Reference Assemblies\Microsoft\Framework\.NETFramework\v4.8'
    return ([bool]$cl -and (Test-Path -LiteralPath $msbuild) -and (Test-Path -LiteralPath $csc) -and (Test-Path -LiteralPath $refs))
}

function Install-BuildTools {
    if (Test-BuildToolsReady) {
        Write-Log 'MSVC, MSBuild, Roslyn csc.exe, and .NET Framework 4.8 references already exist.'
        return
    }

    $existing = Get-VSBuildToolsPath
    if ($existing) {
        $vswhere = Get-VSWherePath
        $setupExe = Join-Path (Split-Path -Parent $vswhere) 'setup.exe'
        if (-not (Test-Path -LiteralPath $setupExe)) { throw ('Visual Studio Installer setup.exe was not found: {0}' -f $setupExe) }
        Write-Log ('Adding missing development components to the existing Build Tools instance at {0}.' -f $existing)
        $installerPath = $setupExe
        $arguments = @(
            'modify','--installPath',('"' + $existing + '"'),
            '--quiet','--wait','--norestart',
            '--add','Microsoft.VisualStudio.Workload.VCTools',
            '--add','Microsoft.VisualStudio.Workload.ManagedDesktopBuildTools',
            '--add','Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
            '--add','Microsoft.Net.Component.4.8.SDK',
            '--add','Microsoft.Net.Component.4.8.TargetingPack',
            '--includeRecommended'
        )
    }
    else {
        $bootstrapper = Join-Path $env:TEMP 'vs_BuildTools.exe'
        Write-Log 'Downloading Visual Studio 2022 Build Tools from Microsoft.'
        Invoke-FlashDownload 'https://aka.ms/vs/17/release/vs_BuildTools.exe' $bootstrapper | Out-Null
        Assert-MicrosoftSignature -Path $bootstrapper
        $installerPath = $bootstrapper
        $arguments = @(
            '--quiet','--wait','--norestart',
            '--add','Microsoft.VisualStudio.Workload.VCTools',
            '--add','Microsoft.VisualStudio.Workload.ManagedDesktopBuildTools',
            '--add','Microsoft.VisualStudio.Component.VC.Tools.x86.x64',
            '--add','Microsoft.Net.Component.4.8.SDK',
            '--add','Microsoft.Net.Component.4.8.TargetingPack',
            '--includeRecommended'
        )
        Write-Log 'Installing Visual Studio 2022 Build Tools with C++ and .NET Framework workloads.'
    }

    Write-Log 'UAC approval is required for the machine-wide Build Tools installation.'
    $process = Start-Process -FilePath $installerPath -ArgumentList $arguments -Verb RunAs -Wait -PassThru
    if ($process.ExitCode -notin @(0,3010)) { throw ('Build Tools setup failed with exit code {0}.' -f $process.ExitCode) }
    if ($process.ExitCode -eq 3010) { Write-Log 'A restart is requested by setup; Windows will not be restarted automatically.' 'WARN' }
    if (-not (Test-BuildToolsReady)) { throw 'Build Tools returned success, but required compiler/reference components were not found.' }
    Write-Log 'MSVC, MSBuild, Roslyn csc.exe, and .NET Framework 4.8 references verified.'
}

function Refresh-ProcessPath {
    $machine = [Environment]::GetEnvironmentVariable('Path', [System.EnvironmentVariableTarget]::Machine)
    $user = [Environment]::GetEnvironmentVariable('Path', [System.EnvironmentVariableTarget]::User)
    $entries = @()
    foreach ($source in @($user, $machine, $env:Path)) {
        foreach ($entry in ($source -split ';')) {
            $value = $entry.Trim()
            if ($value -and $entries -notcontains $value) { $entries += $value }
        }
    }
    $env:Path = $entries -join ';'
}

function Install-LanguageToolchains {
    $winget=Get-WingetPath
    if($winget){Write-Log ('WinGet primary installer: {0}' -f $winget)}else{Write-Log 'WinGet unavailable; using direct vendor fallback paths.' 'WARN'}
    $packages=@(
        @{Id='Git.Git';Name='Git for Windows'},
        @{Id='Microsoft.PowerShell';Name='PowerShell 7'},
        @{Id='Microsoft.DotNet.SDK.10';Name='.NET SDK 10'},
        @{Id='Python.Python.3.14';Name='Python 3.14'},
        @{Id='OpenJS.NodeJS.LTS';Name='Node.js LTS'},
        @{Id='Microsoft.OpenJDK.21';Name='Microsoft OpenJDK 21'},
        @{Id='GoLang.Go';Name='Go'},
        @{Id='Rustlang.Rustup';Name='Rustup'},
        @{Id='PHP.PHP.8.4';Name='PHP 8.4'},
        @{Id='Kitware.CMake';Name='CMake'},
        @{Id='Ninja-build.Ninja';Name='Ninja'},
        @{Id='Hashicorp.Terraform';Name='Terraform'},
        @{Id='GitHub.cli';Name='GitHub CLI'}
    )
    $failures=@()
    foreach($package in $packages){
        Refresh-ProcessPath
        if(Test-ToolchainCommand $package.Id){Write-Log ('Already available: {0}' -f $package.Name);continue}
        $installed=$false
        if($winget){
            Write-Log ('WinGet install: {0}' -f $package.Id)
            & $winget install --id $package.Id --exact --source winget --silent --accept-package-agreements --accept-source-agreements
            $code=$LASTEXITCODE
            Refresh-ProcessPath
            if($code -eq 0 -and (Test-ToolchainCommand $package.Id)){$installed=$true;Write-Log ('WinGet verified {0}.' -f $package.Name)}
            else{Write-Log ('WinGet failed or package command unavailable (exit {0}); invoking fallback.' -f $code) 'WARN'}
        }
        if(-not $installed){
            try{
                Install-LanguageToolchainFallback $package.Id
                Refresh-ProcessPath
                if(-not(Test-ToolchainCommand $package.Id)){throw ('{0} is not available on PATH after install.' -f $package.Id)}
            }catch{
                $failures+=('{0}: {1}' -f $package.Name,$_.Exception.Message)
                Write-Log ('Fallback failed for {0}: {1}' -f $package.Name,$_.Exception.Message) 'ERROR'
            }
        }
    }
    Refresh-ProcessPath
    $javaHome=$null
    $java=Get-Command javac.exe -ErrorAction SilentlyContinue
    if($java){
        $javaVersion=& $java.Source -version 2>&1 | Out-String
        if($javaVersion -match 'javac\s+21(?:\.|\s|$)'){$javaHome=Split-Path -Parent (Split-Path -Parent $java.Source)}
    }
    if(-not $javaHome){
        $jdkRoot=Join-Path $env:ProgramFiles 'Microsoft'
        if(Test-Path -LiteralPath $jdkRoot){
            $jdk21=Get-ChildItem -LiteralPath $jdkRoot -Directory -Filter 'jdk-21*' -ErrorAction SilentlyContinue |
                Where-Object{Test-Path -LiteralPath (Join-Path $_.FullName 'bin\javac.exe')} |
                Sort-Object -Property LastWriteTime -Descending | Select-Object -First 1
            if($jdk21){$javaHome=$jdk21.FullName}
        }
    }
    if($javaHome){
        [Environment]::SetEnvironmentVariable('JAVA_HOME',$javaHome,[System.EnvironmentVariableTarget]::User)
        $env:JAVA_HOME=$javaHome
        Add-FlashUserPath (Join-Path $javaHome 'bin')
        Write-Log ('JAVA_HOME configured: {0}' -f $javaHome)
    }
    else{
        $failures+='Microsoft OpenJDK 21 installed but JAVA_HOME could not be resolved'
    }
    $rustup=Get-Command rustup.exe -ErrorAction SilentlyContinue
    if($rustup){
        & $rustup.Source toolchain install stable --profile default
        if($LASTEXITCODE -ne 0){throw 'Rust stable toolchain installation failed.'}
        & $rustup.Source default stable
        if($LASTEXITCODE -ne 0){throw 'Rust stable default selection failed.'}
        & $rustup.Source component add rust-analyzer
        if($LASTEXITCODE -ne 0){throw 'Rust rust-analyzer installation failed.'}
    }
    if($failures.Count){throw ('Some packages failed: {0}' -f ($failures -join ' | '))}
    Write-Log 'Language toolchain setup completed.'
}

function Set-VSCodeUserSettings {
    $settingsPath = Join-Path $env:APPDATA 'Code\User\settings.json'
    New-Item -ItemType Directory -Path (Split-Path -Parent $settingsPath) -Force | Out-Null
    $settings = [ordered]@{}
    if (Test-Path -LiteralPath $settingsPath) {
        try {
            $existing = Get-Content -LiteralPath $settingsPath -Raw -Encoding UTF8 | ConvertFrom-Json
            foreach ($p in $existing.PSObject.Properties) { $settings[$p.Name] = $p.Value }
        }
        catch {
            $backup = $settingsPath + '.flash-backup-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
            Copy-Item -LiteralPath $settingsPath -Destination $backup
            Write-Log ('Invalid existing settings JSON preserved at {0}.' -f $backup) 'WARN'
            $settings = [ordered]@{}
        }
    }

    $defaults = [ordered]@{
        'editor.formatOnSave' = $true
        'editor.minimap.enabled' = $false
        'editor.bracketPairColorization.enabled' = $true
        'editor.guides.bracketPairs' = $true
        'editor.renderWhitespace' = 'selection'
        'editor.tabSize' = 4
        'editor.detectIndentation' = $true
        'files.autoSave' = 'off'
        'files.insertFinalNewline' = $true
        'explorer.confirmDelete' = $true
        'terminal.integrated.defaultProfile.windows' = 'Windows PowerShell'
        'terminal.integrated.scrollback' = 10000
        'dotnet.server.useOmnisharp' = $true
        'omnisharp.useModernNet' = $true
        'omnisharp.enableRoslynAnalyzers' = $true
        'C_Cpp.default.cStandard' = 'c17'
        'C_Cpp.default.cppStandard' = 'c++20'
        'C_Cpp.default.intelliSenseMode' = 'windows-msvc-x64'
        'C_Cpp.default.includePath' = @(('$' + '{workspaceFolder}/**'))
        'python.analysis.typeCheckingMode' = 'basic'
        'python.terminal.activateEnvironment' = $true
        'git.autofetch' = $true
        'editor.unicodeHighlight.ambiguousCharacters' = $false
        'workbench.startupEditor' = 'welcomePage'
        'extensions.ignoreRecommendations' = $false
        'files.associations' = @{
            '*.cs' = 'csharp'; '*.csx' = 'csharp'
            '*.c' = 'c'; '*.h' = 'c'
            '*.cc' = 'cpp'; '*.cpp' = 'cpp'; '*.cxx' = 'cpp'
            '*.hpp' = 'cpp'; '*.hxx' = 'cpp'
            '*.vcxproj' = 'xml'; '*.props' = 'xml'; '*.targets' = 'xml'
            '*.sln' = 'solution'
            '*.ps1' = 'powershell'; '*.psm1' = 'powershell'; '*.psd1' = 'powershell'
        }
    }
    foreach ($key in $defaults.Keys) { $settings[$key] = $defaults[$key] }
    $settings | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $settingsPath -Encoding UTF8
    Write-Log ('VS Code user settings merged: {0}' -f $settingsPath)
}

function Install-VSCodeExtensions {
    param([string]$CodeExe)
    $extensions = @(
        'ms-dotnettools.csharp','ms-vscode.cpptools',
        'ms-python.python','ms-python.vscode-pylance','ms-python.debugpy','ms-python.black-formatter','ms-python.isort',
        'dbaeumer.vscode-eslint','esbenp.prettier-vscode','VisualStudioExptTeam.vscodeintellicode',
        'eamodio.gitlens','github.vscode-pull-request-github','github.vscode-github-actions','mhutchie.git-graph',
        'ms-vscode.PowerShell','redhat.java','vscjava.vscode-java-pack',
        'golang.go','rust-lang.rust-analyzer','vadimcn.vscode-lldb','hashicorp.terraform',
        'redhat.vscode-yaml','redhat.vscode-xml','tamasfe.even-better-toml',
        'ms-azuretools.vscode-docker','ms-vscode-remote.remote-containers','ms-vscode-remote.remote-ssh','ms-vscode-remote.remote-wsl',
        'ms-vscode.makefile-tools','twxs.cmake','ms-vscode.cmake-tools',
        'streetsidesoftware.code-spell-checker','yzhang.markdown-all-in-one','DavidAnson.vscode-markdownlint','bierner.markdown-mermaid',
        'ms-toolsai.jupyter','ms-toolsai.jupyter-keymap','ms-toolsai.jupyter-renderers','ms-vscode.hexeditor',
        'EditorConfig.EditorConfig','prisma.prisma','svelte.svelte-vscode','Vue.volar',
        'bmewburn.vscode-intelephense-client','xdebug.php-debug',
        'vscode-icons-team.vscode-icons'
    )
    foreach ($extension in $extensions) {
        Write-Log ('Installing extension {0}.' -f $extension)
        & $CodeExe --install-extension $extension --force
        if ($LASTEXITCODE -ne 0) { Write-Log ('Extension failed ({0}), continuing. Exit={1}' -f $extension,$LASTEXITCODE) 'WARN' }
    }
}

try {
    Write-Log 'Starting Flash VS Code development environment setup.'
    Assert-SupportedWindows
    $codeExe = Install-VSCode
    $integrationRoot = Join-Path $env:LOCALAPPDATA 'Flash\VSCode'
    New-Item -ItemType Directory -Path $integrationRoot -Force | Out-Null

    if ($SkipBuildTools) {
        Write-Log 'Build Tools installation skipped by request.' 'WARN'
    }
    else {
        Install-BuildTools
    }

    Ensure-NuGetCli | Out-Null

    if ($SkipLanguageToolchains) {
        Write-Log 'Language toolchain installation skipped by request.' 'WARN'
    }
    else {
        Install-LanguageToolchains
    }

    $templateSource = Join-Path $PSScriptRoot 'templates'
    $templateDestination = Join-Path $integrationRoot 'WorkspaceTemplate'
    if (-not (Test-Path -LiteralPath $templateSource)) { throw ('Missing workspace template: {0}' -f $templateSource) }
    if (Test-Path -LiteralPath $templateDestination) { Remove-Item -LiteralPath $templateDestination -Recurse -Force }
    Copy-Item -LiteralPath $templateSource -Destination $templateDestination -Recurse -Force
    Write-Log ('Workspace template installed to {0}.' -f $templateDestination)

    Set-VSCodeUserSettings
    if ($SkipExtensions) { Write-Log 'Extension installation skipped by request.' 'WARN' } else { Install-VSCodeExtensions -CodeExe $codeExe }

    if (-not $NoFileAssociations -or -not $NoContextMenu) {
        $integrationScript = Join-Path $PSScriptRoot 'Register-VSCodeIntegration.ps1'
        $integrationArgs = @('-NoProfile','-ExecutionPolicy','Bypass','-File',$integrationScript,'-CodeExe',$codeExe)
        if ($NoFileAssociations) { $integrationArgs += '-NoFileAssociations' }
        if ($NoContextMenu) { $integrationArgs += '-NoContextMenu' }
        & powershell.exe @integrationArgs
        $integrationExitCode = $LASTEXITCODE
        if ($integrationExitCode -ne 0) { Write-Log ('Integration returned exit code {0}.' -f $integrationExitCode) 'WARN' }
    }

    if (-not $NoLaunch) { Write-Log 'Opening VS Code.'; Start-Process -FilePath $codeExe }
    Write-Log 'VS Code setup completed. Review the log for optional extension failures.'
    Write-Log ('Log: {0}' -f $script:LogPath)
}
catch {
    Write-Log $_.Exception.Message 'ERROR'
    Write-Log ('Setup failed. See {0}' -f $script:LogPath) 'ERROR'
    exit 1
}
