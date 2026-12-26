[CmdletBinding()]
param([string]$GamePath,[switch]$Force)
$ErrorActionPreference = 'Stop'

function Normalize-GamePath([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path)) { return $Path }
    $Path = [Environment]::ExpandEnvironmentVariables($Path.Trim())
    return $Path.Trim([char]34).Trim([char]39).Trim()
}
function Resolve-Witcher3GameRoot([string]$Path) {
    $Path = Normalize-GamePath $Path
    if ([string]::IsNullOrWhiteSpace($Path)) { throw 'A Witcher 3 path is required.' }
    if (Test-Path -LiteralPath $Path -PathType Leaf) {
        if ([IO.Path]::GetFileName($Path) -ine 'witcher3.exe') { throw "Expected witcher3.exe: $Path" }
        $arch = Split-Path -Leaf (Split-Path -Parent $Path)
        if ($arch -notin @('x64','x64_dx12')) { throw "Expected bin\x64 or bin\x64_dx12: $Path" }
        $bin = Split-Path -Parent (Split-Path -Parent $Path)
        if ((Split-Path -Leaf $bin) -ine 'bin') { throw "Could not resolve game root: $Path" }
        $Path = Split-Path -Parent $bin
    }
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) { throw "Game directory not found: $Path" }
    $root = (Resolve-Path -LiteralPath $Path).Path
    if (-not (Test-Path -LiteralPath (Join-Path $root 'bin\x64_dx12\witcher3.exe') -PathType Leaf)) {
        throw "DX12 executable not found under: $root"
    }
    return $root
}

try {
    if ([string]::IsNullOrWhiteSpace($GamePath)) {
        $GamePath = Read-Host 'Enter Witcher 3 game folder or full witcher3.exe path'
    }
    $GameRoot = Resolve-Witcher3GameRoot $GamePath
    $Target = Join-Path $GameRoot 'FlashUHD-RenderFix'
    New-Item -ItemType Directory -Force -Path $Target | Out-Null
    $dx12Path = Join-Path $Target 'Flash-UHD-Run-DX12-Intel.cmd'
    $dx11Path = Join-Path $Target 'Flash-UHD-Run-DX11.cmd'
    $stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    foreach ($path in @($dx12Path,$dx11Path)) {
        if (Test-Path -LiteralPath $path) {
            if (-not $Force) { throw "Launcher already exists: $path. Use -Force to back it up and replace it." }
            Copy-Item -LiteralPath $path -Destination ($path + '.backup-' + $stamp)
        }
    }

    $dx12Launcher = @'
@echo off
setlocal
for %%I in ("%~dp0..") do set "GAME_ROOT=%%~fI"
set "EXE=%GAME_ROOT%\bin\x64_dx12\witcher3.exe"
set "LOG=%~dp0Flash-UHD-DX12-Intel.log"
if not exist "%EXE%" (echo DX12 executable not found: "%EXE%" & pause & exit /b 2)
>>"%LOG%" echo.
>>"%LOG%" echo ============================================================
>>"%LOG%" echo [%date% %time%] Launching DX12 with Intel vendor override.
>>"%LOG%" echo Executable: "%EXE%"
>>"%LOG%" echo Argument: -useGpuByVendorId=8086
pushd "%GAME_ROOT%"
"%EXE%" -useGpuByVendorId=8086
set "RC=%ERRORLEVEL%"
popd
>>"%LOG%" echo [%date% %time%] ExitCode=%RC%
echo DX12 process exited with code %RC%.
echo Log: "%LOG%"
pause
exit /b %RC%
'@
    $dx11Launcher = @'
@echo off
setlocal
for %%I in ("%~dp0..") do set "GAME_ROOT=%%~fI"
set "EXE=%GAME_ROOT%\bin\x64\witcher3.exe"
set "LOG=%~dp0Flash-UHD-DX11.log"
if not exist "%EXE%" (echo DX11 executable not found: "%EXE%" & pause & exit /b 2)
>>"%LOG%" echo.
>>"%LOG%" echo ============================================================
>>"%LOG%" echo [%date% %time%] Launching DX11 directly (REDlauncher bypass).
>>"%LOG%" echo Executable: "%EXE%"
pushd "%GAME_ROOT%"
"%EXE%"
set "RC=%ERRORLEVEL%"
popd
>>"%LOG%" echo [%date% %time%] ExitCode=%RC%
echo DX11 process exited with code %RC%.
echo Log: "%LOG%"
pause
exit /b %RC%
'@
    Set-Content -LiteralPath $dx12Path -Value $dx12Launcher -Encoding ASCII
    Set-Content -LiteralPath $dx11Path -Value $dx11Launcher -Encoding ASCII
    Write-Host 'FLASH UHD BLACK-SCREEN TEST MOD INSTALLED' -ForegroundColor Green
    Write-Host "Game: $GameRoot"
    Write-Host "DX12 Intel test: $dx12Path"
    Write-Host "DX11 comparison: $dx11Path"
    Write-Host 'No game executable, graphics DLL, driver, registry value, or user.settings file was modified.'
    Write-Host 'DX12 vendor override is experimental, not a confirmed Intel-specific fix.'
}
catch { Write-Error $_; exit 1 }
