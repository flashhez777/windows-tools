[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$Path,
    [switch]$Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$targetRoot = [System.IO.Path]::GetFullPath($Path)
if (-not (Test-Path -LiteralPath $targetRoot)) {
    New-Item -ItemType Directory -Path $targetRoot -Force | Out-Null
}
if (-not (Test-Path -LiteralPath $targetRoot -PathType Container)) {
    throw ('Target path is not a directory: {0}' -f $targetRoot)
}

$sourceRoot = Join-Path $PSScriptRoot '.vscode'
if (-not (Test-Path -LiteralPath $sourceRoot -PathType Container)) {
    throw ('Template .vscode folder not found beside {0}.' -f $PSCommandPath)
}

$script:copied = 0
$script:skipped = 0
Get-ChildItem -LiteralPath $sourceRoot -File -Recurse | ForEach-Object {
    $relative = $_.FullName.Substring($sourceRoot.Length).TrimStart('\','/')
    $destination = Join-Path (Join-Path $targetRoot '.vscode') $relative
    $destinationDirectory = Split-Path -Parent $destination
    New-Item -ItemType Directory -Path $destinationDirectory -Force | Out-Null

    if ((Test-Path -LiteralPath $destination) -and -not $Force) {
        Write-Host ('Preserved existing file: {0}' -f $destination)
        $script:skipped++
        return
    }

    Copy-Item -LiteralPath $_.FullName -Destination $destination -Force
    Write-Host ('Installed: {0}' -f $destination)
    $script:copied++
}

Write-Host ('Workspace template ready. Copied: {0}; preserved: {1}.' -f $copied,$skipped)
Write-Host 'Open the target folder in VS Code. Use Terminal > Run Build Task, or press F5 for debugging.'
