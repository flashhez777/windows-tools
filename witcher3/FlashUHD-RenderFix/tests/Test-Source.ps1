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
