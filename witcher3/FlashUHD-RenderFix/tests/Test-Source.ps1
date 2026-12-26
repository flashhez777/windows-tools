$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$native = Join-Path $root 'src\Native\FlashUHDNative.cpp'
$source = Get-Content -LiteralPath $native -Raw

$required = @(
    'D3D12GetDebugInterface',
    'SetAutoBreadcrumbsEnablement',
    'SetPageFaultEnablement',
    'D3D12_FEATURE_D3D12_OPTIONS',
    'D3D12_FEATURE_SHADER_MODEL',
    'D3D12_FEATURE_FORMAT_SUPPORT',
    'QueryVideoMemoryInfo',
    'CreateCommandQueue',
    'CreateSwapChainForHwnd',
    'CreateRenderTargetView',
    'ClearRenderTargetView',
    'ExecuteCommandLists',
    '->Present(',
    'GetDeviceRemovedReason'
)
foreach ($token in $required) {
    if (-not $source.Contains($token)) {
        throw "Native diagnostic source is missing required capability: $token"
    }
}

$dred = $source.IndexOf('D3D12GetDebugInterface')
$device = $source.IndexOf('D3D12CreateDevice')
if ($dred -lt 0 -or $device -lt 0 -or $dred -gt $device) {
    throw 'DRED must be configured before D3D12 device creation.'
}

Write-Host 'PASS: D3D12 capability, memory, queue, swap-chain, clear, present and device-removal instrumentation found.'
Write-Host 'PASS: DRED configuration appears before D3D12CreateDevice.'

# Regression guard: the installer must accept a pasted witcher3.exe path and
# normalize it to the game root before validating the installation.
$installer = Get-Content -LiteralPath (Join-Path $root 'Install-FlashUHD-RenderFix.ps1') -Raw
foreach ($token in @('Resolve-Witcher3GameRoot', 'witcher3.exe', 'x64_dx12', 'x64')) {
    if (-not $installer.Contains($token)) {
        throw "Installer is missing executable-path normalization support: $token"
    }
}
if ($installer -notmatch '\$GamePath\s*=\s*Resolve-Witcher3GameRoot\s+\$GamePath') {
    throw 'Installer must normalize GamePath before checking whether the game directory exists.'
}
Write-Host 'PASS: installer accepts a quoted witcher3.exe path and resolves the game root.'

# Regression guard for the first installer download: curl.exe --output cannot
# create missing parent directories, so the destination folder must exist first.
if ($installer -notmatch 'Ensure-DownloadDirectory\s+\$Destination') {
    throw 'Download-File must create its destination directory before invoking curl.exe.'
}
$downloadHelperAst = $ast = $null
$parseTokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $root 'Install-FlashUHD-RenderFix.ps1'),
    [ref]$parseTokens,
    [ref]$parseErrors
)
if ($parseErrors.Count -gt 0) { throw 'Installer parser reported errors during download-directory tests.' }
$downloadHelperAst = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Ensure-DownloadDirectory' }, $true)
if (-not $downloadHelperAst) { throw 'Could not extract Ensure-DownloadDirectory for runtime tests.' }
. ([scriptblock]::Create($downloadHelperAst.Extent.Text))
$tempDownloads = Join-Path ([IO.Path]::GetTempPath()) ('FlashUHD-DownloadPathTest-' + [guid]::NewGuid().ToString('N'))
try {
    $bootstrapperDestination = Join-Path $tempDownloads 'nested\vs_buildtools.exe'
    Ensure-DownloadDirectory $bootstrapperDestination
    $expectedParent = Split-Path -Parent $bootstrapperDestination
    if (-not (Test-Path -LiteralPath $expectedParent -PathType Container)) {
        throw 'Download helper did not create the parent directory required by curl.exe.'
    }
}
finally {
    if (Test-Path -LiteralPath $tempDownloads) {
        Remove-Item -LiteralPath $tempDownloads -Recurse -Force
    }
}
Write-Host 'PASS: download helper creates missing parent directories before curl output.'

# Execute the actual path-normalization functions against isolated fake installs.
$parseTokens = $null
$parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
    (Join-Path $root 'Install-FlashUHD-RenderFix.ps1'),
    [ref]$parseTokens,
    [ref]$parseErrors
)
if ($parseErrors.Count -gt 0) { throw 'Installer parser reported errors during path-helper tests.' }
$normalizeAst = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Normalize-GamePath' }, $true)
$resolveAst = $ast.Find({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Resolve-Witcher3GameRoot' }, $true)
if (-not $normalizeAst -or -not $resolveAst) { throw 'Could not extract installer path helper functions for runtime tests.' }
. ([scriptblock]::Create($normalizeAst.Extent.Text + "`n" + $resolveAst.Extent.Text))

$tempGame = Join-Path ([IO.Path]::GetTempPath()) ('FlashUHD-PathTest-' + [guid]::NewGuid().ToString('N'))
try {
    foreach ($arch in @('x64_dx12', 'x64')) {
        $exeDir = Join-Path $tempGame ('bin\' + $arch)
        New-Item -ItemType Directory -Force -Path $exeDir | Out-Null
        $exe = Join-Path $exeDir 'witcher3.exe'
        Set-Content -LiteralPath $exe -Value 'test'
        $actual = Resolve-Witcher3GameRoot ('"' + $exe + '"')
        if ([IO.Path]::GetFullPath($actual).TrimEnd('\') -ine [IO.Path]::GetFullPath($tempGame).TrimEnd('\')) {
            throw "Executable path was not resolved to the game root for $arch. Got: $actual"
        }
    }

    $otherExe = Join-Path $tempGame 'bin\x64_dx12\not-witcher3.exe'
    Set-Content -LiteralPath $otherExe -Value 'test'
    $rejected = $false
    try { Resolve-Witcher3GameRoot $otherExe | Out-Null }
    catch { $rejected = $true }
    if (-not $rejected) { throw 'Installer accepted an unrelated executable path.' }
}
finally {
    if (Test-Path -LiteralPath $tempGame) {
        Remove-Item -LiteralPath $tempGame -Recurse -Force
    }
}
Write-Host 'PASS: runtime tests resolve quoted DX11/DX12 executable paths and reject unrelated executables.'
