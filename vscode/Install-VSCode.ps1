[CmdletBinding()]
param(
    [switch]$SkipBuildTools,
    [switch]$SkipExtensions,
    [switch]$NoLaunch,
    [switch]$NoFileAssociations,
    [switch]$NoContextMenu,
    [switch]$SkipLanguageToolchains,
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
            Invoke-WebRequest -UseBasicParsing -Uri 'https://update.code.visualstudio.com/latest/win32-x64-user/stable' -OutFile $installer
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
        Invoke-WebRequest -UseBasicParsing -Uri 'https://aka.ms/vs/17/release/vs_BuildTools.exe' -OutFile $bootstrapper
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
    $machinePath = [Environment]::GetEnvironmentVariable('Path', [System.EnvironmentVariableTarget]::Machine)
    $userPath = [Environment]::GetEnvironmentVariable('Path', [System.EnvironmentVariableTarget]::User)
    $parts = @($machinePath, $userPath, $env:Path) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
    $env:Path = ($parts -join ';')
}

function Install-LanguageToolchains {
    $winget = Get-WingetPath
    if (-not $winget) {
        throw 'WinGet is required for the automatic language toolchain setup. Install or update Microsoft App Installer, then rerun this installer.'
    }

    $packages = @(
        @{ Id = 'Git.Git'; Name = 'Git for Windows' },
        @{ Id = 'Microsoft.PowerShell'; Name = 'PowerShell 7' },
        @{ Id = 'Microsoft.DotNet.SDK.10'; Name = '.NET SDK 10' },
        @{ Id = 'Python.Python.3.14'; Name = 'Python 3.14' },
        @{ Id = 'OpenJS.NodeJS.LTS'; Name = 'Node.js LTS' },
        @{ Id = 'Microsoft.OpenJDK.21'; Name = 'Microsoft OpenJDK 21' },
        @{ Id = 'GoLang.Go'; Name = 'Go' },
        @{ Id = 'Rustlang.Rustup'; Name = 'Rustup and Rust toolchain manager' },
        @{ Id = 'PHP.PHP.8.4'; Name = 'PHP 8.4' },
        @{ Id = 'Kitware.CMake'; Name = 'CMake' },
        @{ Id = 'Ninja-build.Ninja'; Name = 'Ninja' },
        @{ Id = 'Hashicorp.Terraform'; Name = 'Terraform CLI' },
        @{ Id = 'GitHub.cli'; Name = 'GitHub CLI' }
    )

    $failures = @()
    foreach ($package in $packages) {
        Write-Log ('Installing or verifying {0} ({1}).' -f $package.Name, $package.Id)
        & $winget install --id $package.Id --exact --source winget --silent --accept-package-agreements --accept-source-agreements
        $installExit = $LASTEXITCODE

        if ($installExit -eq 0) {
            Write-Log ('Ready: {0}.' -f $package.Name)
            continue
        }

        $installedOutput = & $winget list --id $package.Id --exact --accept-source-agreements 2>&1 | Out-String
        $listExit = $LASTEXITCODE
        if ($installedOutput -match [regex]::Escape($package.Id) -and $installedOutput -notmatch 'No installed package found') {
            Write-Log ('Already installed: {0}.' -f $package.Name)
            continue
        }

        $failures += ('{0} ({1}), install exit {2}, list exit {3}' -f $package.Name, $package.Id, $installExit, $listExit)
        Write-Log ('Could not install {0} ({1}); see the installer log.' -f $package.Name, $package.Id) 'ERROR'
    }

    Refresh-ProcessPath

    $javaHome = $null
    $javaCompiler = Get-Command javac.exe -ErrorAction SilentlyContinue
    if ($javaCompiler) {
        $javaHome = Split-Path -Parent (Split-Path -Parent $javaCompiler.Source)
    }
    else {
        $jdkRoot = Join-Path $env:ProgramFiles 'Microsoft'
        if (Test-Path -LiteralPath $jdkRoot) {
            $jdkDirectories = Get-ChildItem -LiteralPath $jdkRoot -Directory -Filter 'jdk-21*' -ErrorAction SilentlyContinue |
                Sort-Object -Property LastWriteTime -Descending
            foreach ($jdkDirectory in $jdkDirectories) {
                if (Test-Path -LiteralPath (Join-Path $jdkDirectory.FullName 'bin\javac.exe')) {
                    $javaHome = $jdkDirectory.FullName
                    break
                }
            }
        }
    }

    if ($javaHome -and (Test-Path -LiteralPath (Join-Path $javaHome 'bin\javac.exe'))) {
        [Environment]::SetEnvironmentVariable('JAVA_HOME', $javaHome, [System.EnvironmentVariableTarget]::User)
        $env:JAVA_HOME = $javaHome
        $userPath = [Environment]::GetEnvironmentVariable('Path', [System.EnvironmentVariableTarget]::User)
        if ([string]::IsNullOrWhiteSpace($userPath)) { $userPath = '' }
        $javaBin = Join-Path $javaHome 'bin'
        if (($userPath -split ';') -notcontains $javaBin) {
            $userPath = ($userPath.TrimEnd(';') + ';' + $javaBin).Trim(';')
            [Environment]::SetEnvironmentVariable('Path', $userPath, [System.EnvironmentVariableTarget]::User)
        }
        if (($env:Path -split ';') -notcontains $javaBin) { $env:Path = $env:Path + ';' + $javaBin }
        Write-Log ('JAVA_HOME and Java compiler PATH configured: {0}' -f $javaHome)
    }
    else {
        $failures += 'Microsoft OpenJDK 21 installed but javac.exe was not discoverable'
    }

    $rustup = Get-Command rustup.exe -ErrorAction SilentlyContinue
    if ($rustup) {
        Write-Log 'Installing Rust stable toolchain and rust-analyzer component.'
        & $rustup.Source toolchain install stable --profile default
        if ($LASTEXITCODE -ne 0) { throw ('rustup stable toolchain installation failed with exit code {0}.' -f $LASTEXITCODE) }
        & $rustup.Source default stable
        if ($LASTEXITCODE -ne 0) { throw ('rustup default stable selection failed with exit code {0}.' -f $LASTEXITCODE) }
        & $rustup.Source component add rust-analyzer
        if ($LASTEXITCODE -ne 0) { throw ('rustup rust-analyzer component installation failed with exit code {0}.' -f $LASTEXITCODE) }
    }
    else {
        $failures += 'Rustup command was not available after WinGet installation'
    }

    Refresh-ProcessPath
    if ($failures.Count -gt 0) {
        throw ('One or more language toolchains could not be installed: {0}' -f ($failures -join '; '))
    }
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
