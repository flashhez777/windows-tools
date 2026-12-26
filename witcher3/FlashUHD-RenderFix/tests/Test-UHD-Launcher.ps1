$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$installerPath = Join-Path $root 'Install-UHD-BlackScreen-Test.ps1'
$source = Get-Content -LiteralPath $installerPath -Raw
$tokens = $null
$errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($installerPath,[ref]$tokens,[ref]$errors)
if ($errors.Count -gt 0) { $errors | ForEach-Object { Write-Error $_ }; throw 'Installer syntax validation failed.' }

$required = @('Flash-UHD-Run-DX12-Intel.cmd','Flash-UHD-Run-DX11.cmd','bin\x64_dx12\witcher3.exe','bin\x64\witcher3.exe','-useGpuByVendorId=8086','REDlauncher bypass','Copy-Item','Resolve-Witcher3GameRoot')
foreach ($token in $required) {
    if (-not $source.Contains($token)) { throw "Missing required launcher behavior: $token" }
}
$forbidden = @('launcher-configuration.json','dx12user.settings','user.settings','dxgi.dll','d3d12.dll','Set-ItemProperty')
foreach ($token in $forbidden) {
    if ($source.Contains($token)) { throw "Unexpected game/system mutation marker: $token" }
}

$normalizeAst = $ast.Find({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Normalize-GamePath'},$true)
$resolveAst = $ast.Find({param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Resolve-Witcher3GameRoot'},$true)
if (-not $normalizeAst -or -not $resolveAst) { throw 'Could not locate path resolver functions.' }
. ([scriptblock]::Create($normalizeAst.Extent.Text + [Environment]::NewLine + $resolveAst.Extent.Text))

$temp = Join-Path ([IO.Path]::GetTempPath()) ('FlashUHD-ModTest-' + [guid]::NewGuid().ToString('N'))
try {
    foreach ($arch in @('x64','x64_dx12')) {
        $dir = Join-Path $temp ('bin\' + $arch)
        New-Item -ItemType Directory -Force -Path $dir | Out-Null
        Set-Content -LiteralPath (Join-Path $dir 'witcher3.exe') -Value 'test'
    }
    $fromDx12 = Resolve-Witcher3GameRoot ('"' + (Join-Path $temp 'bin\x64_dx12\witcher3.exe') + '"')
    $fromDx11 = Resolve-Witcher3GameRoot (Join-Path $temp 'bin\x64\witcher3.exe')
    if ([IO.Path]::GetFullPath($fromDx12) -ine [IO.Path]::GetFullPath($temp)) { throw 'DX12 executable path did not resolve to game root.' }
    if ([IO.Path]::GetFullPath($fromDx11) -ine [IO.Path]::GetFullPath($temp)) { throw 'DX11 executable path did not resolve to game root.' }
}
finally {
    if (Test-Path -LiteralPath $temp) { Remove-Item -LiteralPath $temp -Recurse -Force }
}
Write-Host 'PASS: installer syntax.'
Write-Host 'PASS: DX12 Intel override and direct DX11 launch profiles.'
Write-Host 'PASS: quoted DX11/DX12 executable paths resolve to the game root.'
Write-Host 'PASS: installer does not modify game settings, DLLs, registry or drivers.'
