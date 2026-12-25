[CmdletBinding()]
param(
    [Parameter(Mandatory = $false)][string]$CodeExe,
    [switch]$NoFileAssociations,
    [switch]$NoContextMenu,
    [switch]$Unregister
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$classes = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey('Software\Classes')
$integrationRoot = Join-Path $env:LOCALAPPDATA 'Flash\VSCode'
$backupPath = Join-Path $integrationRoot 'registry-backup.json'

$extensions = @(
    '.cs','.csx','.csproj','.sln','.c','.h','.cc','.cpp','.cxx','.hpp','.hxx','.vcxproj','.props','.targets',
    '.py','.pyi','.js','.jsx','.mjs','.cjs','.ts','.tsx','.html','.htm','.css','.scss','.less',
    '.json','.jsonc','.md','.mdx','.go','.rs','.java','.kt','.kts','.php','.phtml','.rb',
    '.sh','.bash','.ps1','.psm1','.psd1','.bat','.cmd','.yml','.yaml','.toml','.xml','.xaml',
    '.sql','.vue','.svelte','.dart','.swift','.lua','.r','.ipynb','.tf','.hcl','.cmake','.gradle'
)

function Get-ExtensionProgId {
    param([string]$Extension)
    return 'Flash.VSCode.' + $Extension.TrimStart('.')
}

function Remove-ShellVerb {
    param([string]$RelativePath)
    $fullPath = $RelativePath
    $classes.DeleteSubKeyTree($fullPath, $false)
}

function Restore-Associations {
    if (Test-Path -LiteralPath $backupPath) {
        $saved = @(Get-Content -LiteralPath $backupPath -Raw -Encoding UTF8 | ConvertFrom-Json)
        foreach ($item in $saved) {
            $extension = [string]$item.Extension
            $progId = Get-ExtensionProgId -Extension $extension
            $extensionKey = $classes.OpenSubKey($extension, $true)
            if ($extensionKey) {
                try {
                    $current = $extensionKey.GetValue('')
                    if ($current -eq $progId) {
                        if ([bool]$item.HadDefault) {
                            $kind = [Microsoft.Win32.RegistryValueKind]([Enum]::Parse([Microsoft.Win32.RegistryValueKind],[string]$item.Kind))
                            $extensionKey.SetValue('', $item.DefaultValue, $kind)
                        }
                        else {
                            $extensionKey.DeleteValue('', $false)
                        }
                    }
                }
                finally { $extensionKey.Dispose() }
            }
            $openWith = $classes.OpenSubKey(($extension + '\OpenWithProgids'), $true)
            if ($openWith) {
                try { $openWith.DeleteValue($progId, $false) } finally { $openWith.Dispose() }
            }
            $classes.DeleteSubKeyTree($progId, $false)
        }
        Remove-Item -LiteralPath $backupPath -Force
    }
    else {
        foreach ($extension in $extensions) {
            $progId = Get-ExtensionProgId -Extension $extension
            $extensionKey = $classes.OpenSubKey($extension, $true)
            if ($extensionKey) {
                try {
                    if ($extensionKey.GetValue('') -eq $progId) { $extensionKey.DeleteValue('', $false) }
                }
                finally { $extensionKey.Dispose() }
            }
            $openWith = $classes.OpenSubKey(($extension + '\OpenWithProgids'), $true)
            if ($openWith) {
                try { $openWith.DeleteValue($progId, $false) } finally { $openWith.Dispose() }
            }
            $classes.DeleteSubKeyTree($progId, $false)
        }
    }

    Remove-ShellVerb '*\shell\Flash.EditWithVSCode'
    Remove-ShellVerb 'Directory\shell\Flash.OpenFolderWithVSCode'
    Remove-ShellVerb 'Directory\Background\shell\Flash.OpenFolderBackgroundWithVSCode'
    Write-Host 'VS Code file associations and Explorer context-menu entries removed. Previous extension ProgIDs were restored where backed up.'
}

if ($Unregister) {
    try { Restore-Associations }
    finally { $classes.Dispose() }
    exit 0
}

if ([string]::IsNullOrWhiteSpace($CodeExe)) {
    $CodeExe = Join-Path $env:LOCALAPPDATA 'Programs\Microsoft VS Code\Code.exe'
}
if (-not (Test-Path -LiteralPath $CodeExe)) {
    $classes.Dispose()
    throw ('Code.exe was not found: {0}' -f $CodeExe)
}

New-Item -ItemType Directory -Path $integrationRoot -Force | Out-Null

try {
    if (-not $NoFileAssociations) {
        if (-not (Test-Path -LiteralPath $backupPath)) {
            $saved = @()
            foreach ($extension in $extensions) {
                $extensionKey = $classes.OpenSubKey($extension, $false)
                $hadDefault = $false
                $defaultValue = $null
                $kind = [Microsoft.Win32.RegistryValueKind]::String.ToString()
                if ($extensionKey) {
                    try {
                        $hadDefault = $extensionKey.GetValueNames() -contains ''
                        if ($hadDefault) {
                            $defaultValue = $extensionKey.GetValue('', $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                            $kind = $extensionKey.GetValueKind('').ToString()
                        }
                    }
                    finally { $extensionKey.Dispose() }
                }
                $saved += [pscustomobject]@{
                    Extension = $extension
                    HadDefault = $hadDefault
                    DefaultValue = $defaultValue
                    Kind = $kind
                }
            }
            $saved | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath $backupPath -Encoding UTF8
        }

        foreach ($extension in $extensions) {
            $progId = Get-ExtensionProgId -Extension $extension
            $extKey = $classes.CreateSubKey($extension)
            try { $extKey.SetValue('', $progId, [Microsoft.Win32.RegistryValueKind]::String) }
            finally { $extKey.Dispose() }

            $openWith = $classes.CreateSubKey($extension + '\OpenWithProgids')
            try { $openWith.SetValue($progId, '', [Microsoft.Win32.RegistryValueKind]::String) }
            finally { $openWith.Dispose() }

            $progKey = $classes.CreateSubKey($progId)
            try { $progKey.SetValue('', 'Edit with Visual Studio Code', [Microsoft.Win32.RegistryValueKind]::String) }
            finally { $progKey.Dispose() }

            $iconKey = $classes.CreateSubKey($progId + '\DefaultIcon')
            try { $iconKey.SetValue('', '"' + $CodeExe + '",0', [Microsoft.Win32.RegistryValueKind]::String) }
            finally { $iconKey.Dispose() }

            $commandKey = $classes.CreateSubKey($progId + '\shell\open\command')
            try { $commandKey.SetValue('', '"' + $CodeExe + '" --reuse-window "%1"', [Microsoft.Win32.RegistryValueKind]::String) }
            finally { $commandKey.Dispose() }
        }
        Write-Host ('Registered {0} source/configuration file extensions for the current Windows user.' -f $extensions.Count)
        Write-Warning 'Windows 10/11 may retain a protected UserChoice default. This script deliberately does not modify or remove that protected setting.'
    }

    if (-not $NoContextMenu) {
        $verbs = @(
            @{
                Path = '*\shell\Flash.EditWithVSCode'
                Label = 'Edit with VS Code'
                Command = '"' + $CodeExe + '" --reuse-window "%1"'
            },
            @{
                Path = 'Directory\shell\Flash.OpenFolderWithVSCode'
                Label = 'Open folder with VS Code'
                Command = '"' + $CodeExe + '" --new-window "%1"'
            },
            @{
                Path = 'Directory\Background\shell\Flash.OpenFolderBackgroundWithVSCode'
                Label = 'Open folder with VS Code'
                Command = '"' + $CodeExe + '" --reuse-window "%V"'
            }
        )
        foreach ($verb in $verbs) {
            $key = $classes.CreateSubKey($verb.Path)
            try {
                $key.SetValue('', $verb.Label, [Microsoft.Win32.RegistryValueKind]::String)
                $key.SetValue('Icon', $CodeExe, [Microsoft.Win32.RegistryValueKind]::String)
                $key.SetValue('MultiSelectModel', 'Single', [Microsoft.Win32.RegistryValueKind]::String)
            }
            finally { $key.Dispose() }
            $command = $classes.CreateSubKey($verb.Path + '\command')
            try { $command.SetValue('', $verb.Command, [Microsoft.Win32.RegistryValueKind]::String) }
            finally { $command.Dispose() }
        }
        Write-Host 'Registered Edit with VS Code and folder context-menu commands.'
        Write-Host 'On Windows 11, classic shell commands can be listed under Show more options.'
    }
}
finally {
    $classes.Dispose()
}
