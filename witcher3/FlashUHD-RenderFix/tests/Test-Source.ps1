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
