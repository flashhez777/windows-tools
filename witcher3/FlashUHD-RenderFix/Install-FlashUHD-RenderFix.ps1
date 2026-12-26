[CmdletBinding()]
param([string]$GamePath,[switch]$SkipBuildToolsInstall,[switch]$Sign)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$Repo='flashhez777/windows-tools'
$SourceCommit='397b5f62ef689dadb46850b8782a630455d4d007'
$RawRoot="https://raw.githubusercontent.com/$Repo/$SourceCommit/witcher3/FlashUHD-RenderFix"
$WorkRoot=Join-Path $env:TEMP ("FlashUHD-RenderFix-"+[guid]::NewGuid().ToString('N'))
$ProgramFilesX86=[Environment]::GetFolderPath([Environment+SpecialFolder]::ProgramFilesX86)

function Normalize-GamePath([string]$Path) {
    if([string]::IsNullOrWhiteSpace($Path)){return $Path}
    # Accept paths pasted with surrounding single/double quotes from PowerShell or Explorer.
    $Path=[Environment]::ExpandEnvironmentVariables($Path.Trim())
    $Path=$Path.Trim([char]34).Trim([char]39).Trim()
    return $Path
}
function Resolve-Witcher3GameRoot([string]$Path) {
    $Path=Normalize-GamePath $Path
    if([string]::IsNullOrWhiteSpace($Path)){return $Path}

    # Users commonly paste the DX12 executable instead of its containing game
    # directory. Convert ...\\bin\\x64_dx12\\witcher3.exe (or x64) to ...\\.
    if(Test-Path -LiteralPath $Path -PathType Leaf) {
        if([IO.Path]::GetFileName($Path) -ine 'witcher3.exe') {
            throw "Expected the Witcher 3 game directory or witcher3.exe, but received a file path: $Path"
        }
        $architectureDir=Split-Path -Leaf (Split-Path -Parent $Path)
        if($architectureDir -notin @('x64','x64_dx12')) {
            throw "The executable must be inside bin\\x64 or bin\\x64_dx12: $Path"
        }
        $binDir=Split-Path -Parent (Split-Path -Parent $Path)
        if((Split-Path -Leaf $binDir) -ine 'bin') {
            throw "Could not resolve the Witcher 3 bin directory from: $Path"
        }
        $gameRoot=Split-Path -Parent $binDir
        if(-not (Test-Path -LiteralPath $gameRoot -PathType Container)) {
            throw "Resolved Witcher 3 game directory does not exist: $gameRoot"
        }
        Write-Host "Detected executable path; using game directory: $gameRoot"
        return (Resolve-Path -LiteralPath $gameRoot).Path
    }
    return $Path
}
function Find-VsWhere {
    @("$ProgramFilesX86\Microsoft Visual Studio\Installer\vswhere.exe","$env:ProgramFiles\Microsoft Visual Studio\Installer\vswhere.exe") |
        Where-Object { Test-Path $_ } | Select-Object -First 1
}
function Ensure-DownloadDirectory([string]$Destination) {
    $parent=Split-Path -Parent $Destination
    if([string]::IsNullOrWhiteSpace($parent)){throw "Download destination has no parent directory: $Destination"}
    if(-not (Test-Path -LiteralPath $parent -PathType Container)) {
        New-Item -ItemType Directory -Force -Path $parent | Out-Null
    }
}
function Download-File([string]$Uri,[string]$Destination) {
    # curl.exe --output cannot create missing parent directories. The Build Tools
    # bootstrapper is the first download, so WorkRoot must be created here.
    Ensure-DownloadDirectory $Destination
    $curl=Get-Command curl.exe -ErrorAction SilentlyContinue
    if($curl) {
        & $curl.Source --fail --location --retry 3 --retry-delay 2 --output $Destination $Uri
        if($LASTEXITCODE -eq 0 -and (Test-Path -LiteralPath $Destination) -and (Get-Item -LiteralPath $Destination).Length -gt 0){return}
        Remove-Item -LiteralPath $Destination -Force -ErrorAction SilentlyContinue
    }
    Invoke-WebRequest -Uri $Uri -OutFile $Destination -UseBasicParsing
    if(-not (Test-Path -LiteralPath $Destination) -or (Get-Item -LiteralPath $Destination).Length -eq 0){throw "Download failed: $Uri"}
}
function Install-VsBuildTools {
    param([string]$InstallerPath)
    Write-Host '==> Downloading official Visual Studio 2022 Build Tools bootstrapper with curl/PowerShell (no winget)'
    Download-File 'https://aka.ms/vs/17/release/vs_buildtools.exe' $InstallerPath
    Write-Host '==> Installing MSVC C++ Build Tools and Windows SDK; this is a large Microsoft download'
    $installPath=Join-Path $env:ProgramFiles 'Microsoft Visual Studio\2022\BuildTools'
    $arguments=@('--quiet','--wait','--norestart','--nocache','--installPath',('"' + $installPath + '"'),'--add','Microsoft.VisualStudio.Workload.VCTools','--includeRecommended')
    $process=Start-Process -FilePath $InstallerPath -ArgumentList $arguments -Wait -PassThru
    if($process.ExitCode -notin @(0,3010,1641)){throw "Visual Studio Build Tools installer failed with exit code $($process.ExitCode)."}
    if($process.ExitCode -in @(3010,1641)){Write-Warning 'Visual Studio installer requests a restart. Reboot if MSVC is not detected.'}
}
function Find-GameInstall {
    $paths=New-Object System.Collections.Generic.List[string]
    $roots=@("$ProgramFilesX86\Steam","$env:ProgramFiles\Steam") | Where-Object { Test-Path $_ }
    foreach($root in $roots) {
        $paths.Add((Join-Path $root 'steamapps\common\The Witcher 3'))
        $vdf=Join-Path $root 'steamapps\libraryfolders.vdf'
        if(Test-Path $vdf) {
            $raw=Get-Content $vdf -Raw
            foreach($m in [regex]::Matches($raw,'"path"\s+"([^"]+)"')) {
                $lib=$m.Groups[1].Value -replace '\\\\','\'
                $paths.Add((Join-Path $lib 'steamapps\common\The Witcher 3'))
            }
        }
    }
    foreach($key in @('HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*','HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*','HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall\*')) {
        Get-ItemProperty $key -ErrorAction SilentlyContinue | Where-Object {$_.DisplayName -match 'The Witcher 3' -and $_.InstallLocation} | ForEach-Object {$paths.Add($_.InstallLocation)}
    }
    $valid=@($paths | Select-Object -Unique | Where-Object {(Test-Path (Join-Path $_ 'bin\x64')) -or (Test-Path (Join-Path $_ 'bin\x64_dx12'))})
    if($valid.Count -eq 1){return $valid[0]}
    if($valid.Count -gt 1) {
        for($i=0;$i -lt $valid.Count;$i++){Write-Host "[$i] $($valid[$i])"}
        $n=Read-Host 'Select Witcher 3 installation number'
        if($n -notmatch '^\d+$' -or [int]$n -ge $valid.Count){throw 'Invalid installation selection.'}
        return $valid[[int]$n]
    }
    return $null
}
try {
    $id=[Security.Principal.WindowsIdentity]::GetCurrent()
    $principal=New-Object Security.Principal.WindowsPrincipal($id)
    if(-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        $relaunchArgs=@('-NoProfile','-ExecutionPolicy Bypass','-File',('"' + $PSCommandPath + '"'))
        if($GamePath){$relaunchArgs+=@('-GamePath',('"' + $GamePath + '"'))}
        if($SkipBuildToolsInstall){$relaunchArgs+='-SkipBuildToolsInstall'}
        if($Sign){$relaunchArgs+='-Sign'}
        Start-Process powershell.exe -Verb RunAs -ArgumentList ($relaunchArgs -join ' ')
        return
    }

    Write-Host '==> Detecting The Witcher 3'
    if(-not $GamePath){$GamePath=Find-GameInstall}
    if(-not $GamePath){$GamePath=Read-Host 'Enter full Witcher 3 game directory'}
    $GamePath=Resolve-Witcher3GameRoot $GamePath
    if(-not (Test-Path -LiteralPath $GamePath -PathType Container)){throw "Game directory does not exist or its drive is unavailable: $GamePath"}
    $GamePath=(Resolve-Path -LiteralPath $GamePath).Path
    if(-not ((Test-Path (Join-Path $GamePath 'bin\x64')) -or (Test-Path (Join-Path $GamePath 'bin\x64_dx12')))){throw "Not a Witcher 3 directory: $GamePath"}

    Write-Host '==> Checking Visual Studio C++ Build Tools'
    $vswhere=Find-VsWhere
    $vsPath=$null
    if($vswhere){$vsPath=& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath}
    if(-not $vsPath) {
        if($SkipBuildToolsInstall){throw 'MSVC C++ Build Tools missing; automatic installation disabled.'}
        $bootstrapper=Join-Path $WorkRoot 'vs_buildtools.exe'
        Install-VsBuildTools -InstallerPath $bootstrapper
        $until=(Get-Date).AddMinutes(12)
        do {
            Start-Sleep 10
            $vswhere=Find-VsWhere
            if($vswhere){$vsPath=& $vswhere -latest -products '*' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath}
        } while(-not $vsPath -and (Get-Date) -lt $until)
        if(-not $vsPath){throw 'MSVC was not detected after installation. Reboot if requested, then rerun.'}
    }

    Write-Host '==> Downloading four source files individually; no ZIP is used'
    $files=@('scripts/Build.ps1','src/Managed/Program.cs','src/Native/FlashUHDNative.cpp','src/Native/FlashUHDNative.vcxproj')
    foreach($rel in $files) {
        $dest=Join-Path $WorkRoot $rel
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dest) | Out-Null
        Download-File "$RawRoot/$rel" $dest
        if(-not (Test-Path $dest) -or (Get-Item $dest).Length -eq 0){throw "Download failed: $rel"}
    }

    $doSign=$false
    if($Sign -or ($env:FLASH_SIGN_PFX -and $env:FLASH_SIGN_PASSWORD)) {
        if(-not $env:FLASH_SIGN_PFX){$env:FLASH_SIGN_PFX=Read-Host 'Path to your trusted code-signing PFX'}
        if(-not (Test-Path -LiteralPath $env:FLASH_SIGN_PFX)){throw 'PFX file not found.'}
        if(-not $env:FLASH_SIGN_PASSWORD) {
            $secure=Read-Host 'PFX password (hidden)' -AsSecureString
            $ptr=[Runtime.InteropServices.Marshal]::SecureStringToBSTR($secure)
            try{$env:FLASH_SIGN_PASSWORD=[Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr)}
            finally{[Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)}
        }
        $doSign=$true
    }

    Write-Host '==> Building Release binaries with MSBuild and inbox .NET Framework csc.exe'
    $build=Join-Path $WorkRoot 'scripts\Build.ps1'
    if($doSign){& $build -Configuration Release -Sign}else{& $build -Configuration Release}
    if($LASTEXITCODE -ne 0){throw "Build failed: $LASTEXITCODE"}
    $dist=Join-Path $WorkRoot 'dist'
    $bins=@((Join-Path $dist 'FlashUHDDetector.exe'),(Join-Path $dist 'FlashUHDNative.exe'))
    foreach($bin in $bins){if(-not (Test-Path $bin)){throw "Build output missing: $bin"}}

    Write-Host '==> Copying diagnostic binaries into a dedicated game subfolder'
    $target=Join-Path $GamePath 'FlashUHD-RenderFix'
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    foreach($bin in $bins){Copy-Item -LiteralPath $bin -Destination $target -Force}
    @'
@echo off
setlocal
cd /d "%~dp0"
FlashUHDDetector.exe
if errorlevel 1 echo Hardware detector reported an error.
FlashUHDNative.exe --report "%~dp0FlashUHD-report.txt"
echo Report saved to "%~dp0FlashUHD-report.txt"
pause
'@ | Set-Content -LiteralPath (Join-Path $target 'Run-Diagnostics.cmd') -Encoding ASCII

    if($doSign) {
        Write-Host '==> Verifying installed Authenticode signatures'
        foreach($bin in $bins) {
            $installed=Join-Path $target (Split-Path $bin -Leaf)
            $sig=Get-AuthenticodeSignature -FilePath $installed
            if($sig.Status -ne 'Valid'){throw "Signature verification failed: $installed ($($sig.Status))"}
            Write-Host "$($sig.Status): $($sig.SignerCertificate.Subject)"
        }
    } else {Write-Warning 'No trusted PFX supplied. Output is unsigned; no untrusted certificate was generated or installed.'}

    Write-Host ''
    Write-Host 'INSTALLATION VERIFIED' -ForegroundColor Green
    Write-Host "Game: $GamePath"
    Write-Host "Files: $target"
    Write-Host "Run: $target\Run-Diagnostics.cmd"
    Write-Host 'No game executable, graphics DLL, registry setting, or driver setting was changed.'
    Write-Host 'This package is diagnostic-only, not a graphics compatibility shim.'
}
catch {Write-Error $_;exit 1}
finally {
    if($env:FLASH_SIGN_PASSWORD){Remove-Item Env:\FLASH_SIGN_PASSWORD -ErrorAction SilentlyContinue}
    if(Test-Path $WorkRoot){Remove-Item -LiteralPath $WorkRoot -Recurse -Force -ErrorAction SilentlyContinue}
}
