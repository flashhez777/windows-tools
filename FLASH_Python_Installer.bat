@echo off
setlocal EnableExtensions
set "FLASH_PS=%TEMP%\Flash-Python-Installer-%RANDOM%-%RANDOM%.ps1"
more +16 "%~f0" > "%FLASH_PS%"
if not exist "%FLASH_PS%" (
    echo [FLASH ERROR] Could not create the temporary installer worker.
    pause
    exit /b 1
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%FLASH_PS%"
set "FLASH_EXIT=%ERRORLEVEL%"
del /q "%FLASH_PS%" >nul 2>&1
echo.
if not "%FLASH_EXIT%"=="0" echo [FLASH ERROR] Python installation failed. Exit code: %FLASH_EXIT%
pause
endlocal & exit /b %FLASH_EXIT%
# PowerShell worker starts here
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Write-FlashLine {
    param([string]$Message)
    Write-Host "[FLASH] $Message"
}

try {
    Write-FlashLine 'Checking Windows environment and download connectivity...'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    if (-not $env:LOCALAPPDATA) {
        throw 'LOCALAPPDATA is unavailable. A normal interactive Windows user session is required.'
    }

    $nativeArchitecture = $env:PROCESSOR_ARCHITEW6432
    if ([string]::IsNullOrWhiteSpace($nativeArchitecture)) {
        $nativeArchitecture = $env:PROCESSOR_ARCHITECTURE
    }

    switch -Regex ($nativeArchitecture) {
        '^ARM64$' {
            $architectureLabel = 'ARM64'
            $architectureFile = 'arm64'
            break
        }
        '^(AMD64|x64)$' {
            $architectureLabel = '64-bit'
            $architectureFile = 'amd64'
            break
        }
        '^(x86|i386)$' {
            $architectureLabel = '32-bit'
            $architectureFile = 'x86'
            break
        }
        default {
            throw "Unsupported Windows architecture: $nativeArchitecture"
        }
    }

    Write-FlashLine "Detected Windows architecture: $architectureLabel"
    Write-FlashLine 'Checking the official Python.org Windows release page...'

    $windowsPage = Invoke-WebRequest -Uri 'https://www.python.org/downloads/windows/' -UseBasicParsing -TimeoutSec 60
    $windowsHtml = [string]$windowsPage.Content
    if ([string]::IsNullOrWhiteSpace($windowsHtml)) {
        throw 'Python.org returned an empty Windows downloads page.'
    }

    $windowsText = [regex]::Replace($windowsHtml, '(?is)<script\b.*?</script>|<style\b.*?</style>', ' ')
    $windowsText = [regex]::Replace($windowsText, '<[^>]+>', ' ')
    $windowsText = [System.Net.WebUtility]::HtmlDecode($windowsText)
    $latestMatch = [regex]::Match(
        $windowsText,
        'Latest\s+Python\s+3\s+Release\s*[-:]\s*Python\s+(?<version>\d+\.\d+\.\d+)',
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    )

    if (-not $latestMatch.Success) {
        throw 'Could not identify the latest stable Python 3 release on python.org. No version was guessed or hard-coded.'
    }

    $pythonVersion = $latestMatch.Groups['version'].Value
    $releaseSlug = 'python-' + ($pythonVersion -replace '\.', '')
    $releaseUrl = "https://www.python.org/downloads/release/$releaseSlug/"

    Write-FlashLine "Latest stable Python release: $pythonVersion"
    Write-FlashLine 'Retrieving the official release installer and SHA-256 checksum...'

    $releasePage = Invoke-WebRequest -Uri $releaseUrl -UseBasicParsing -TimeoutSec 60
    $releaseHtml = [string]$releasePage.Content
    if ([string]::IsNullOrWhiteSpace($releaseHtml)) {
        throw "Python.org returned an empty release page: $releaseUrl"
    }

    $installerLabel = "Windows installer ($architectureLabel)"
    $escapedLabel = [regex]::Escape($installerLabel)
    $anchorPattern = '(?is)<a\b[^>]*href\s*=\s*["''](?<url>[^"'']+)["''][^>]*>\s*' + $escapedLabel + '\s*</a>'
    $installerMatch = [regex]::Match($releaseHtml, $anchorPattern)

    if (-not $installerMatch.Success) {
        throw "The latest stable release does not publish a matching $installerLabel. Installation was stopped."
    }

    $installerUrl = ([uri]::new([uri]'https://www.python.org', $installerMatch.Groups['url'].Value)).AbsoluteUri

    $rowStart = $releaseHtml.LastIndexOf('<tr', $installerMatch.Index, [System.StringComparison]::OrdinalIgnoreCase)
    $rowEnd = $releaseHtml.IndexOf('</tr>', $installerMatch.Index, [System.StringComparison]::OrdinalIgnoreCase)
    if ($rowStart -lt 0 -or $rowEnd -lt $rowStart) {
        throw 'Could not isolate the official installer checksum row on python.org.'
    }

    $checksumRow = $releaseHtml.Substring($rowStart, ($rowEnd + 5) - $rowStart)
    $checksumCells = [regex]::Matches($checksumRow, '(?is)<td\b[^>]*>(?<cell>.*?)</td>')
    if ($checksumCells.Count -lt 1) {
        throw 'Could not locate the checksum cell in the official installer row.'
    }

    # python.org may visually split SHA-256 into two 32-character groups.
    # Read only the final table cell, remove markup/spacing, then validate its exact length.
    $checksumCellHtml = $checksumCells[$checksumCells.Count - 1].Groups['cell'].Value
    $checksumCellText = [regex]::Replace($checksumCellHtml, '<[^>]+>', ' ')
    $checksumCellText = [System.Net.WebUtility]::HtmlDecode($checksumCellText)
    $expectedHash = [regex]::Replace($checksumCellText, '[^0-9a-fA-F]', '').ToUpperInvariant()

    if ($expectedHash.Length -ne 64) {
        throw "Could not extract a valid 64-character SHA-256 checksum from the official release page. Extracted $($expectedHash.Length) hexadecimal characters."
    }

    $workDirectory = Join-Path $env:TEMP ('Flash-Python-' + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Path $workDirectory -Force | Out-Null
    $installerPath = Join-Path $workDirectory "python-$pythonVersion-$architectureFile.exe"

    try {
        Write-FlashLine "Downloading Python $pythonVersion from python.org..."
        Invoke-WebRequest -Uri $installerUrl -OutFile $installerPath -UseBasicParsing -TimeoutSec 300

        if (-not (Test-Path -LiteralPath $installerPath -PathType Leaf)) {
            throw 'The Python installer download did not create a file.'
        }

        Write-FlashLine 'Verifying the installer SHA-256 checksum...'
        $actualHash = (Get-FileHash -LiteralPath $installerPath -Algorithm SHA256).Hash.ToUpperInvariant()
        if ($actualHash -ne $expectedHash) {
            throw "SHA-256 verification failed. Expected $expectedHash but received $actualHash. The installer will not run."
        }
        Write-FlashLine 'SHA-256 verification passed.'

        $signature = Get-AuthenticodeSignature -FilePath $installerPath
        if ($signature.Status -eq 'Valid') {
            Write-FlashLine "Authenticode signature is valid: $($signature.SignerCertificate.Subject)"
        }
        else {
            Write-FlashLine "Authenticode status: $($signature.Status). The official python.org SHA-256 checksum matched; continuing."
        }

        $versionParts = $pythonVersion.Split('.')
        $targetDirectory = Join-Path $env:LOCALAPPDATA ("Programs\Python\Python{0}{1}" -f $versionParts[0], $versionParts[1])
        Write-FlashLine "Installing Python $pythonVersion for the current Windows user..."

        $installerArguments = @(
            '/quiet',
            'InstallAllUsers=0',
            'PrependPath=1',
            'Include_pip=1',
            'Include_launcher=1',
            'InstallLauncherAllUsers=0',
            'Include_test=0',
            "TargetDir=`"$targetDirectory`""
        )

        $installProcess = Start-Process -FilePath $installerPath -ArgumentList $installerArguments -Wait -PassThru
        if ($installProcess.ExitCode -notin @(0, 3010)) {
            throw "The Python installer returned exit code $($installProcess.ExitCode)."
        }

        $pythonExecutable = Join-Path $targetDirectory 'python.exe'
        if (-not (Test-Path -LiteralPath $pythonExecutable -PathType Leaf)) {
            throw "The installer finished, but python.exe was not found at: $pythonExecutable"
        }

        Write-FlashLine 'Verifying Python and pip...'
        & $pythonExecutable --version
        if ($LASTEXITCODE -ne 0) {
            throw 'The newly installed Python executable failed its version check.'
        }

        & $pythonExecutable -m ensurepip --upgrade
        if ($LASTEXITCODE -ne 0) {
            throw 'Python installed, but ensurepip could not initialize pip.'
        }

        & $pythonExecutable -m pip --version
        if ($LASTEXITCODE -ne 0) {
            throw 'Python installed, but pip verification failed.'
        }

        Write-FlashLine 'Updating pip to its latest compatible release...'
        & $pythonExecutable -m pip install --upgrade pip --disable-pip-version-check
        if ($LASTEXITCODE -ne 0) {
            Write-FlashLine 'WARNING: pip could not be updated. The bundled pip remains installed.'
        }

        Write-Host ''
        Write-Host '[FLASH SUCCESS] Latest stable Python is installed.' -ForegroundColor Green
        Write-Host "Python: $pythonVersion"
        Write-Host "Install directory: $targetDirectory"
        Write-Host 'PATH: Python and Scripts directories were added by the installer for the current user.'
        if ($installProcess.ExitCode -eq 3010) {
            Write-Host 'A Windows restart is recommended to complete installation.'
        }
        Write-Host 'Open a new terminal and run: python --version'
        Write-Host 'Run pip with: python -m pip --version'
    }
    finally {
        if (Test-Path -LiteralPath $workDirectory) {
            Remove-Item -LiteralPath $workDirectory -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
}
catch {
    Write-Host ''
    Write-Host "[FLASH ERROR] $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

exit 0
