@echo off
setlocal EnableExtensions

goto :BAT_MAIN

#<POWERSHELL>
param([switch]$Restore)
$ErrorActionPreference = 'Stop'
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$StateRoot = Join-Path $env:ProgramData 'NotepadPlusPlusSetup'
$StateFile = Join-Path $StateRoot 'state.json'
$BackupRoot = Join-Path $StateRoot 'Backups'
New-Item -ItemType Directory -Path $BackupRoot -Force | Out-Null

function Get-RegParts([string]$Path) {
    if ($Path.StartsWith('HKCU:\', [StringComparison]::OrdinalIgnoreCase)) {
        return @{ Hive = [Microsoft.Win32.Registry]::CurrentUser; SubPath = $Path.Substring(6) }
    }
    if ($Path.StartsWith('HKLM:\', [StringComparison]::OrdinalIgnoreCase)) {
        return @{ Hive = [Microsoft.Win32.Registry]::LocalMachine; SubPath = $Path.Substring(6) }
    }
    throw "Unsupported registry path: $Path"
}

function Get-RegSnapshot([string]$Path, [string]$Name) {
    $parts = Get-RegParts $Path
    $key = $parts.Hive.OpenSubKey($parts.SubPath)
    $keyExisted = $null -ne $key
    $valueExisted = $false
    $value = $null
    $kind = 'String'
    if ($key) {
        try {
            if ($key.GetValueNames() -contains $Name) {
                $valueExisted = $true
                $value = $key.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
                $kind = $key.GetValueKind($Name).ToString()
            }
        } finally { $key.Close() }
    }
    return [pscustomobject]@{ Path = $Path; Name = $Name; KeyExisted = $keyExisted; ValueExisted = $valueExisted; Value = $value; Kind = $kind }
}

$script:State = $null
$script:Snapshots = New-Object System.Collections.ArrayList
$script:ContextBackups = New-Object System.Collections.ArrayList
if (Test-Path -LiteralPath $StateFile) {
    $script:State = Get-Content -LiteralPath $StateFile -Raw | ConvertFrom-Json
    foreach ($item in @($script:State.RegistrySnapshots)) { if ($null -ne $item) { [void]$script:Snapshots.Add($item) } }
    foreach ($item in @($script:State.ContextBackups)) { if ($null -ne $item) { [void]$script:ContextBackups.Add([string]$item) } }
} else {
    $script:State = [pscustomobject]@{
        Version = 1
        RegistrySnapshots = @()
        ContextBackups = @()
        ConfigExisted = $false
        ConfigBackup = $null
        ConfigBackupInitialized = $false
        ThemeExisted = $false
        ThemeBackup = $null
        ThemeBackupInitialized = $false
        AppxNotepadRemoved = $false
        SystemStubCreated = $false
    }
}

function Save-State {
    $script:State.RegistrySnapshots = @($script:Snapshots.ToArray())
    $script:State.ContextBackups = @($script:ContextBackups.ToArray())
    $script:State | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $StateFile -Encoding UTF8
}

function Save-RegSnapshot([string]$Path, [string]$Name) {
    $found = $false
    foreach ($item in $script:Snapshots) {
        if ($item.Path -eq $Path -and $item.Name -eq $Name) { $found = $true; break }
    }
    if (-not $found) {
        [void]$script:Snapshots.Add((Get-RegSnapshot -Path $Path -Name $Name))
        Save-State
    }
}

function Set-RegValue([string]$Path, [string]$Name, $Value, [string]$Kind = 'String') {
    Save-RegSnapshot -Path $Path -Name $Name
    $parts = Get-RegParts $Path
    $key = $parts.Hive.CreateSubKey($parts.SubPath)
    try {
        $regKind = [System.Enum]::Parse([Microsoft.Win32.RegistryValueKind], $Kind)
        $key.SetValue($Name, $Value, $regKind)
    } finally { $key.Close() }
}

function Remove-RegValue([string]$Path, [string]$Name) {
    $parts = Get-RegParts $Path
    $key = $parts.Hive.OpenSubKey($parts.SubPath, $true)
    if ($key) {
        try {
            # Snapshot only a value that actually exists; this keeps the rollback file compact.
            if ($key.GetValueNames() -contains $Name) {
                Save-RegSnapshot -Path $Path -Name $Name
                $key.DeleteValue($Name, $false)
            }
        } finally { $key.Close() }
    }
}

function Restore-RegSnapshot($Snapshot) {
    $parts = Get-RegParts ([string]$Snapshot.Path)
    if ($Snapshot.ValueExisted) {
        $key = $parts.Hive.CreateSubKey($parts.SubPath)
        try {
            $kind = [System.Enum]::Parse([Microsoft.Win32.RegistryValueKind], [string]$Snapshot.Kind)
            $key.SetValue([string]$Snapshot.Name, $Snapshot.Value, $kind)
        } finally { $key.Close() }
    } else {
        $key = $parts.Hive.OpenSubKey($parts.SubPath, $true)
        if ($key) {
            try {
                $key.DeleteValue([string]$Snapshot.Name, $false)
                $empty = ($key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0)
            } finally { $key.Close() }
            if (-not $Snapshot.KeyExisted -and $empty) {
                try { $parts.Hive.DeleteSubKey($parts.SubPath, $false) } catch { }
            }
        }
    }
}

function Export-RegKey([string]$Path, [string]$Label) {
    $regPath = $Path -replace '^HKCU:\\', 'HKEY_CURRENT_USER\' -replace '^HKLM:\\', 'HKEY_LOCAL_MACHINE\'
    $file = Join-Path $BackupRoot ($Label + '.reg')
    & reg.exe export $regPath $file /y | Out-Null
    if ($LASTEXITCODE -eq 0) {
        if (-not ($script:ContextBackups -contains $file)) { [void]$script:ContextBackups.Add($file); Save-State }
        return $true
    }
    return $false
}

if ($Restore) {
    if (-not (Test-Path -LiteralPath $StateFile)) {
        Write-Host 'No Notepad++ setup backup was found. Nothing to restore.' -ForegroundColor Yellow
        exit 0
    }
    Write-Host 'Restoring the previous registry and Notepad++ configuration...' -ForegroundColor Cyan
    foreach ($item in @($script:State.RegistrySnapshots)) { if ($null -ne $item) { Restore-RegSnapshot $item } }
    foreach ($file in @($script:State.ContextBackups)) {
        if (Test-Path -LiteralPath $file) { & reg.exe import $file | Out-Null }
    }
    $configDir = Join-Path $env:APPDATA 'Notepad++'
    $configPath = Join-Path $configDir 'config.xml'
    $themePath = Join-Path $configDir 'themes\DarkModeDefault.xml'
    if ($script:State.ConfigExisted -and $script:State.ConfigBackup -and (Test-Path -LiteralPath $script:State.ConfigBackup)) {
        Copy-Item -LiteralPath $script:State.ConfigBackup -Destination $configPath -Force
    } elseif (-not $script:State.ConfigExisted -and (Test-Path -LiteralPath $configPath)) {
        Remove-Item -LiteralPath $configPath -Force
    }
    if ($script:State.ThemeExisted -and $script:State.ThemeBackup -and (Test-Path -LiteralPath $script:State.ThemeBackup)) {
        New-Item -ItemType Directory -Path (Split-Path $themePath) -Force | Out-Null
        Copy-Item -LiteralPath $script:State.ThemeBackup -Destination $themePath -Force
    } elseif (-not $script:State.ThemeExisted -and (Test-Path -LiteralPath $themePath)) {
        Remove-Item -LiteralPath $themePath -Force
    }
    $stub = Join-Path $env:windir 'System32\notepad.exe'
    if ($script:State.SystemStubCreated -and (Test-Path -LiteralPath $stub)) {
        $f = Get-Item -LiteralPath $stub
        if ($f.Length -eq 0) { Remove-Item -LiteralPath $stub -Force }
    }
    if ($script:State.AppxNotepadRemoved) {
        Write-Host 'The Windows Notepad Store app was removed for the current user. Reinstall Windows Notepad from Microsoft Store if you want it back.' -ForegroundColor Yellow
        Start-Process 'ms-windows-store://search/?query=Windows+Notepad'
    }
    Remove-Item -LiteralPath $StateRoot -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host 'Registry redirection, file-type registrations, context-menu entries and saved Notepad++ settings have been restored.' -ForegroundColor Green
    exit 0
}

$admin = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $admin.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { throw 'Administrator rights are required.' }
if (Get-Process -Name notepad++ -ErrorAction SilentlyContinue) { throw 'Close every Notepad++ window and run this batch file again. The installer will not force-close the editor or risk losing unsaved work.' }
if (Get-Process -Name notepad -ErrorAction SilentlyContinue) { throw 'Close Windows Notepad and run this batch file again before replacing it.' }

Write-Host 'Getting the latest stable Notepad++ release from the official GitHub project...' -ForegroundColor Cyan
$release = Invoke-RestMethod -Uri 'https://api.github.com/repos/notepad-plus-plus/notepad-plus-plus/releases/latest' -Headers @{ 'User-Agent' = 'NotepadPlusPlus-Batch-Setup' }
$machineArch = $env:PROCESSOR_ARCHITEW6432
if (-not $machineArch) { $machineArch = $env:PROCESSOR_ARCHITECTURE }
if ($machineArch -eq 'ARM64') { $assetPattern = '(?i)\.Installer\.arm64\.exe$' }
elseif ([Environment]::Is64BitOperatingSystem) { $assetPattern = '(?i)\.Installer\.x64\.exe$' }
else { $assetPattern = '(?i)\.Installer\.exe$' }
$asset = $release.assets | Where-Object { $_.name -match $assetPattern } | Select-Object -First 1
if (-not $asset) { throw "No matching Notepad++ installer was found in release $($release.tag_name)." }
$installer = Join-Path $env:TEMP $asset.name
Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $installer -UseBasicParsing
if ($asset.digest -match '^sha256:([a-fA-F0-9]{64})$') {
    $expectedHash = $Matches[1].ToLowerInvariant()
    $actualHash = (Get-FileHash -LiteralPath $installer -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actualHash -ne $expectedHash) { throw 'The downloaded installer SHA-256 does not match the official GitHub release digest.' }
} else {
    $signature = Get-AuthenticodeSignature -FilePath $installer
    if ($signature.Status -ne 'Valid') { throw "Installer signature validation failed: $($signature.Status)." }
}
Write-Host "Installing Notepad++ $($release.tag_name) silently..." -ForegroundColor Cyan
$install = Start-Process -FilePath $installer -ArgumentList '/S' -Wait -PassThru
Remove-Item -LiteralPath $installer -Force -ErrorAction SilentlyContinue
if ($install.ExitCode -ne 0) { throw "Notepad++ installer returned exit code $($install.ExitCode)." }

$installDir = Join-Path $env:ProgramFiles 'Notepad++'
$exe = Join-Path $installDir 'notepad++.exe'
if (-not (Test-Path -LiteralPath $exe)) {
    $x86Root = ${env:ProgramFiles(x86)}
    if ($x86Root) {
        $installDir = Join-Path $x86Root 'Notepad++'
        $exe = Join-Path $installDir 'notepad++.exe'
    }
}
if (-not (Test-Path -LiteralPath $exe)) { throw 'Notepad++ installation completed, but notepad++.exe was not found in the standard installation folders.' }

$configDir = Join-Path $env:APPDATA 'Notepad++'
$themeDir = Join-Path $configDir 'themes'
$configPath = Join-Path $configDir 'config.xml'
$themePath = Join-Path $themeDir 'DarkModeDefault.xml'
New-Item -ItemType Directory -Path $themeDir -Force | Out-Null
$stamp = Get-Date -Format 'yyyyMMdd_HHmmss'
if (-not $script:State.ConfigBackupInitialized) {
    $script:State.ConfigExisted = Test-Path -LiteralPath $configPath
    if ($script:State.ConfigExisted) {
        $script:State.ConfigBackup = Join-Path $BackupRoot ("config_{0}.xml" -f $stamp)
        Copy-Item -LiteralPath $configPath -Destination $script:State.ConfigBackup -Force
    }
    $script:State.ConfigBackupInitialized = $true
    Save-State
}
if (-not $script:State.ThemeBackupInitialized) {
    $script:State.ThemeExisted = Test-Path -LiteralPath $themePath
    if ($script:State.ThemeExisted) {
        $script:State.ThemeBackup = Join-Path $BackupRoot ("DarkModeDefault_{0}.xml" -f $stamp)
        Copy-Item -LiteralPath $themePath -Destination $script:State.ThemeBackup -Force
    }
    $script:State.ThemeBackupInitialized = $true
    Save-State
}
$themeSource = Join-Path $installDir 'themes\DarkModeDefault.xml'
if (-not (Test-Path -LiteralPath $themeSource)) { throw 'The installed Notepad++ DarkModeDefault theme was not found.' }
Copy-Item -LiteralPath $themeSource -Destination $themePath -Force

$themeDoc = New-Object System.Xml.XmlDocument
$themeDoc.PreserveWhitespace = $true
$themeDoc.Load($themePath)
$styleNodes = $themeDoc.SelectNodes('/NotepadPlus/GlobalStyles/WidgetStyle | /NotepadPlus/LexerStyles/LexerType/WordsStyle')
if (-not $styleNodes -or $styleNodes.Count -eq 0) { throw 'The Notepad++ dark theme did not contain the expected syntax-style entries.' }
foreach ($style in $styleNodes) {
    $style.SetAttribute('fontName', 'Consolas')
    $style.SetAttribute('fontSize', '10')
}
$themeDoc.Save($themePath)

if (Test-Path -LiteralPath $configPath) {
    $configDoc = New-Object System.Xml.XmlDocument
    $configDoc.PreserveWhitespace = $true
    $configDoc.Load($configPath)
} else {
    $configDoc = New-Object System.Xml.XmlDocument
    $declaration = $configDoc.CreateXmlDeclaration('1.0', 'UTF-8', $null)
    [void]$configDoc.AppendChild($declaration)
    [void]$configDoc.AppendChild($configDoc.CreateElement('NotepadPlus'))
}
if ($configDoc.DocumentElement.Name -ne 'NotepadPlus') { throw 'The existing Notepad++ config.xml has an unexpected root element; it was left unchanged.' }
$guiConfigs = $configDoc.SelectSingleNode('/NotepadPlus/GUIConfigs')
if (-not $guiConfigs) { $guiConfigs = $configDoc.CreateElement('GUIConfigs'); [void]$configDoc.DocumentElement.AppendChild($guiConfigs) }
$themeNode = $guiConfigs.SelectSingleNode("GUIConfig[@name='stylerTheme']")
if (-not $themeNode) { $themeNode = $configDoc.CreateElement('GUIConfig'); $themeNode.SetAttribute('name', 'stylerTheme'); [void]$guiConfigs.AppendChild($themeNode) }
$themeNode.SetAttribute('path', $themePath)
$darkNode = $guiConfigs.SelectSingleNode("GUIConfig[@name='DarkMode']")
if (-not $darkNode) { $darkNode = $configDoc.CreateElement('GUIConfig'); $darkNode.SetAttribute('name', 'DarkMode'); [void]$guiConfigs.AppendChild($darkNode) }
$darkNode.SetAttribute('enable', 'yes')
$darkNode.SetAttribute('colorTone', '0')
$configDoc.Save($configPath)

# Only opt-in developer/text formats are registered. OS-owned formats, shell handlers,
# Windows configuration/manifest types and language runtimes listed below remain with their native apps.
$allowed = @(
    '.txt','.log','.out','.err','.md','.markdown','.rst','.diff','.patch',
    '.yaml','.yml','.csv','.tsv','.sql',
    '.css','.scss','.sass','.less','.jsx','.ts','.tsx','.mjs','.cjs','.vue','.svelte',
    '.php','.phtml','.java','.kt','.kts','.scala','.groovy','.gradle',
    '.c','.h','.cc','.cpp','.cxx','.hpp','.hh','.hxx','.cs','.fs','.fsx','.vb',
    '.go','.rs','.swift','.rb','.r','.pl','.pm','.lua','.sh',
    '.properties','.env','.editorconfig','.gitignore','.gitattributes','.gitconfig','.dockerignore',
    '.tf','.hcl','.tfvars','.proto','.graphql','.gql','.make','.mk','.cmake',
    '.tex','.bib','.asm','.s','.m','.mm'
)

# Previous release's entire allowlist: used to remove old Notepad++ links for newly blocked types.
$previousAllowed = @(
    '.txt','.log','.out','.err','.md','.markdown','.rst','.diff','.patch','.ini','.inf','.cfg','.conf','.config',
    '.json','.jsonc','.xml','.xsd','.xsl','.xslt','.svg','.yaml','.yml','.toml','.csv','.tsv','.sql',
    '.html','.htm','.css','.scss','.sass','.less','.js','.jsx','.ts','.tsx','.mjs','.cjs','.vue','.svelte',
    '.php','.phtml','.java','.kt','.kts','.scala','.groovy','.gradle','.c','.h','.cc','.cpp','.cxx','.hpp','.hh','.hxx',
    '.cs','.fs','.fsx','.vb','.go','.rs','.swift','.rb','.py','.pyi','.r','.pl','.pm','.lua','.sh',
    '.properties','.env','.editorconfig','.gitignore','.gitattributes','.gitconfig','.dockerignore',
    '.tf','.hcl','.tfvars','.proto','.graphql','.gql','.make','.mk','.cmake','.tex','.bib','.asm','.s','.m','.mm'
)

# Windows shell, script-host, executable, installer, driver, registry, system configuration,
# application package, shortcut, media, archive, Office, browser-document and Python file types.
$excluded = @(
    # CMD, DOS and shell launchers
    '.bat','.cmd','.btm','.com','.pif','.scf',
    # PowerShell and Windows PowerShell data/configuration formats
    '.ps1','.psm1','.psd1','.ps1xml','.psc1','.psc2','.pssc','.psrc','.cdxml','.clixml',
    # Windows Script Host and HTML Application script types
    '.js','.jse','.vbs','.vbe','.wsf','.wsh','.hta','.msh','.msh1','.msh2','.mshxml','.msh1xml','.msh2xml',
    # Python sources, bytecode, extensions, stubs, notebooks and package formats
    '.py','.pyw','.pyi','.pyc','.pyo','.pyd','.pyz','.pyzw','.pyx','.pxd','.pxi','.pyt','.py3','.ipynb','.whl','.egg','.rpy','.rpyc',
    # Windows binaries, drivers, system modules and control-panel components
    '.exe','.dll','.sys','.drv','.ocx','.cpl','.scr','.efi','.mui','.mun','.ax','.acm','.ime','.tsp','.vxd','.386',
    # Windows installers, update packages, application packages and deployment payloads
    '.msi','.msp','.mst','.msm','.msu','.cab','.appx','.msix','.appxbundle','.msixbundle','.appinstaller','.appxmanifest','.msixvc','.ppkg','.provxml',
    # Driver catalogs and setup information
    '.inf','.pnf','.cat','.mum',
    # Registry, policy, OS manifests and native configuration formats
    '.reg','.pol','.ini','.cfg','.conf','.config','.manifest','.application','.mof','.mfl','.admx','.adml','.gpd','.xml','.json','.jsonc','.xsd','.xsl','.xslt','.toml',
    # Windows shortcuts, shell namespace and search files
    '.lnk','.url','.website','.library-ms','.search-ms','.settingcontent-ms','.automaticdestinations-ms','.customdestinations-ms','.searchconnector-ms','.appref-ms',
    # Windows web/document defaults and vector image types
    '.html','.htm','.svg',
    # Images and icon/cursor formats
    '.png','.jpg','.jpeg','.jpe','.jfif','.gif','.bmp','.dib','.ico','.webp','.tif','.tiff','.heic','.heif','.avif','.raw','.dng','.psd','.ai','.eps','.emf','.wmf','.tga','.icns','.cur','.ani',
    # Fonts, themes and screen/display resources
    '.fon','.fnt','.ttf','.otf','.woff','.woff2','.eot','.theme','.themepack','.deskthemepack',
    # Disk images, virtual disks, Windows deployment images and diagnostic payloads
    '.iso','.img','.vhd','.vhdx','.vmdk','.wim','.esd','.swm','.ffu','.diagcab','.diagpkg','.etl','.evtx','.blg','.dmp','.wer','.hdmp','.mdmp','.chk',
    # Audio/video/media formats normally handled by media applications
    '.mp3','.wav','.wma','.aac','.flac','.ogg','.oga','.opus','.m4a','.mid','.midi','.aif','.aiff','.ape','.ac3','.dts',
    '.mp4','.m4v','.mkv','.avi','.mov','.wmv','.mpeg','.mpg','.webm','.asf','.3gp','.3g2','.m2ts','.mts','.vob','.ogv',
    # Documents and archives that should retain their document/archive handlers
    '.pdf','.rtf','.doc','.docx','.docm','.dot','.dotx','.xls','.xlsx','.xlsm','.xlsb','.xlt','.ppt','.pptx','.pptm','.pps','.ppsx','.odt','.ods','.odp','.one','.pub','.vsd','.vsdx',
    '.zip','.7z','.rar','.tar','.gz','.bz2','.xz','.zst','.tgz','.iso'
)

$progId = 'Notepad++_file'
$progRoot = 'HKCU:\Software\Classes\' + $progId
Set-RegValue $progRoot '' 'Notepad++ Document'
Set-RegValue ($progRoot + '\DefaultIcon') '' ('"' + $exe + '",0')
Set-RegValue ($progRoot + '\shell\open\command') '' ('"' + $exe + '" "%1"')
Set-RegValue 'HKCU:\Software\RegisteredApplications' 'Notepad++' 'Software\Notepad++\Capabilities'
$capRoot = 'HKCU:\Software\Notepad++\Capabilities'
Set-RegValue $capRoot 'ApplicationName' 'Notepad++'
Set-RegValue $capRoot 'ApplicationDescription' 'Notepad++ source code and text editor'
$capAssoc = $capRoot + '\FileAssociations'
$supportedTypes = 'HKCU:\Software\Classes\Applications\notepad++.exe\SupportedTypes'
$extBase = 'HKCU:\Software\Classes'


# Build a case-insensitive blocklist and discover any Notepad++ registrations left by earlier versions.
$excludedSet = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
foreach ($ext in $excluded) { if (-not ($allowed -contains $ext)) { [void]$excludedSet.Add($ext) } }
foreach ($ext in $previousAllowed) { if (-not ($allowed -contains $ext)) { [void]$excludedSet.Add($ext) } }

# Discover existing capabilities/SupportedTypes entries on both registry hives.
$registrationPaths = @(
    'HKCU:\Software\Notepad++\Capabilities\FileAssociations',
    'HKLM:\Software\Notepad++\Capabilities\FileAssociations',
    'HKCU:\Software\Classes\Applications\notepad++.exe\SupportedTypes',
    'HKLM:\Software\Classes\Applications\notepad++.exe\SupportedTypes'
)
foreach ($registryPath in $registrationPaths) {
    $registrationKey = Get-Item -LiteralPath $registryPath -ErrorAction SilentlyContinue
    if ($registrationKey) {
        foreach ($valueName in $registrationKey.GetValueNames()) {
            if ($valueName -match '^\.[A-Za-z0-9._-]+
# Remove a generic Notepad++ wildcard context-menu verb, then add a whitelist-only menu below.
$genericPaths = @(
    'HKCU:\Software\Classes\*\shell\pintohome',
    'HKLM:\Software\Classes\*\shell\pintohome',
    'HKCU:\Software\Classes\*\shell\Edit with Notepad++',
    'HKLM:\Software\Classes\*\shell\Edit with Notepad++',
    'HKCU:\Software\Classes\*\shell\Open with Notepad++',
    'HKLM:\Software\Classes\*\shell\Open with Notepad++'
)
foreach ($path in $genericPaths) {
    if (Test-Path -LiteralPath $path) {
        $p = Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue
        $label = [string]$p.MUIVerb
        $commandValue = Get-RegSnapshot -Path ($path + '\command') -Name ''
        if ($label -match 'Notepad\+\+' -or ($commandValue.ValueExisted -and [string]$commandValue.Value -match 'notepad\+\.exe')) {
            $keyLabel = 'WildcardMenu_' + [Math]::Abs($path.GetHashCode())
            [void](Export-RegKey -Path $path -Label $keyLabel)
            Remove-Item -LiteralPath $path -Recurse -Force
        }
    }
}

foreach ($ext in $allowed) {
    Set-RegValue $capAssoc $ext $progId
    Set-RegValue ($extBase + '\' + $ext + '\OpenWithProgids') $progId ''
    Set-RegValue $supportedTypes $ext ''
    $menu = 'HKCU:\Software\Classes\SystemFileAssociations\' + $ext + '\shell\EditWithNotepadPlusPlus'
    Set-RegValue $menu 'MUIVerb' 'Edit with Notepad++'
    Set-RegValue $menu 'Icon' $exe
    Set-RegValue ($menu + '\command') '' ('"' + $exe + '" "%1"')
}

foreach ($ext in $excluded) {
    $openWith = $extBase + '\' + $ext + '\OpenWithProgids'
    Remove-RegValue $openWith $progId
    Remove-RegValue ('HKLM:\Software\Classes\' + $ext + '\OpenWithProgids') $progId
    Remove-RegValue $supportedTypes $ext
    Remove-RegValue 'HKLM:\Software\Classes\Applications\notepad++.exe\SupportedTypes' $ext
    Remove-RegValue $capAssoc $ext
    Remove-RegValue 'HKLM:\Software\Notepad++\Capabilities\FileAssociations' $ext
    $classPath = $extBase + '\' + $ext
    $classSnapshot = Get-RegSnapshot -Path $classPath -Name ''
    if ($classSnapshot.ValueExisted -and [string]$classSnapshot.Value -eq $progId) { Remove-RegValue $classPath '' }
    $machineClassPath = 'HKLM:\Software\Classes\' + $ext
    $machineClassSnapshot = Get-RegSnapshot -Path $machineClassPath -Name ''
    if ($machineClassSnapshot.ValueExisted -and [string]$machineClassSnapshot.Value -eq $progId) { Remove-RegValue $machineClassPath '' }
    $machineMenu = 'HKLM:\Software\Classes\SystemFileAssociations\' + $ext + '\shell\EditWithNotepadPlusPlus'
    if (Test-Path -LiteralPath $machineMenu) {
        $machineMenuLabel = [string](Get-ItemProperty -LiteralPath $machineMenu -ErrorAction SilentlyContinue).MUIVerb
        if ($machineMenuLabel -match 'Notepad\+\+') {
            $keyLabel = 'ExcludedMachineMenu_' + [Math]::Abs($machineMenu.GetHashCode())
            [void](Export-RegKey -Path $machineMenu -Label $keyLabel)
            Remove-Item -LiteralPath $machineMenu -Recurse -Force
        }
    }
    $menu = 'HKCU:\Software\Classes\SystemFileAssociations\' + $ext + '\shell\EditWithNotepadPlusPlus'
    if (Test-Path -LiteralPath $menu) {
        $menuLabel = [string](Get-ItemProperty -LiteralPath $menu -ErrorAction SilentlyContinue).MUIVerb
        if ($menuLabel -match 'Notepad\+\+') {
            $keyLabel = 'ExcludedMenu_' + [Math]::Abs($menu.GetHashCode())
            [void](Export-RegKey -Path $menu -Label $keyLabel)
            Remove-Item -LiteralPath $menu -Recurse -Force
        }
    }
}

$protectedExcluded = @()
foreach ($ext in $excluded) {
    $choicePath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\' + $ext + '\UserChoice'
    if (Test-Path -LiteralPath $choicePath) {
        $choice = Get-ItemProperty -LiteralPath $choicePath -ErrorAction SilentlyContinue
        if ([string]$choice.ProgId -eq $progId) { $protectedExcluded += $ext }
    }
}

# Make the legacy notepad.exe launch resolve through Notepad++ using the official IFEO arguments.
$build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuildNumber
if ($build -ge 22000) {
    $ifeoPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe\0',
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe\1',
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe\2'
    )
} else {
    $ifeoPaths = @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe')
}
$debugger = '"' + $exe + '" -notepadStyleCmdline -z'
foreach ($path in $ifeoPaths) {
    $current = Get-RegSnapshot -Path $path -Name 'Debugger'
    if ($current.ValueExisted -and [string]$current.Value -ne $debugger) {
        throw "A different IFEO debugger is already configured at $path. It was not overwritten."
    }
}

$winNotepadRemoved = $false
if ($build -ge 22000) {
    $notepadPackage = Get-AppxPackage -Name Microsoft.WindowsNotepad -ErrorAction SilentlyContinue
    if ($notepadPackage) {
        Write-Host 'Removing the packaged Windows Notepad app for the current user so the documented Windows 11 replacement can take effect...' -ForegroundColor Yellow
        Remove-AppxPackage -Package $notepadPackage.PackageFullName -ErrorAction Stop
        $winNotepadRemoved = $true
        $script:State.AppxNotepadRemoved = $true
        Save-State
    }
    if (Get-AppxPackage -Name Microsoft.WindowsNotepad -ErrorAction SilentlyContinue) {
        Write-Warning 'Windows Notepad is still installed. File associations and context menus are configured, but IFEO replacement was skipped.'
        $ifeoPaths = @()
    }
}

foreach ($path in $ifeoPaths) { Set-RegValue $path 'Debugger' $debugger }

# Newer Windows 11 builds may not ship a classic notepad.exe stub; add only a zero-byte stub when absent.
$systemStub = Join-Path $env:windir 'System32\notepad.exe'
if ($build -ge 22000 -and $ifeoPaths.Count -gt 0 -and -not (Test-Path -LiteralPath $systemStub)) {
    $appPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\notepad.exe'
    Set-RegValue $appPath '' $exe
    [System.IO.File]::WriteAllBytes($systemStub, [byte[]]@())
    $script:State.SystemStubCreated = $true
    Save-State
}

# Remove stale NoOpenWith flags that hide the redirected classic Notepad entry.
foreach ($path in @('HKCU:\Software\Classes\Applications\notepad.exe', 'HKLM:\Software\Classes\Applications\notepad.exe')) {
    Remove-RegValue $path 'NoOpenWith'
}

Save-State
Write-Host ''
Write-Host 'Notepad++ installation and configuration completed.' -ForegroundColor Green
Write-Host "Version: $($release.tag_name)"
Write-Host "Executable: $exe"
Write-Host 'Dark UI: enabled (Black tone); syntax theme: DarkModeDefault; editor font: Consolas 10 pt.'
Write-Host 'Default-app registration: allowed text/code formats only. Existing protected Windows UserChoice defaults were not bypassed.'
Write-Host 'Excluded: CMD/BAT/PowerShell, Windows Script Host, Python (including notebooks/bytecode/packages), Windows binaries/drivers/installers/packages, registry/policy/config/manifest types, shortcuts, OS images, media, Office documents and archives.'
Write-Host "Allowed formats: $($allowed.Count); blocked/previously-registered formats cleaned: $($excluded.Count)."
if ($protectedExcluded.Count -gt 0) { Write-Warning ('Windows has protected UserChoice defaults still pointing to Notepad++ for: ' + ($protectedExcluded -join ', ') + '. Change those specific types in Default Apps.') }
Write-Host 'Context menu: Edit with Notepad++ on whitelisted text/code formats only.'
if ($ifeoPaths.Count -gt 0) { Write-Host 'Notepad.exe replacement: IFEO debugger configured.' -ForegroundColor Green }
else { Write-Host 'Notepad.exe replacement: not enabled because the packaged Windows Notepad app is still present.' -ForegroundColor Yellow }
Write-Host ''
Write-Host 'Opening Windows Default Apps so you can select Notepad++ for allowed extensions that already have a protected UserChoice.'
Start-Process 'ms-settings:defaultapps'
Start-Process -FilePath $exe
Write-Host 'To undo this setup later, rerun this same BAT file with /restore.' -ForegroundColor Cyan
exit 0
#</POWERSHELL>

:BAT_MAIN
 title Notepad++ - Install, Dark Coding Setup and Notepad Replacement
set "SELF=%~f0"
set "PSARGS="
if /i "%~1"=="/restore" set "PSARGS=-Restore"
fltmc >nul 2>&1
if errorlevel 1 (
    echo Requesting Administrator permission...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath $env:ComSpec -ArgumentList ('/c ""%SELF%"" %*') -Verb RunAs"
    exit /b
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$f='%SELF%'; $l=[IO.File]::ReadAllLines($f); $s=[Array]::IndexOf($l,'#<POWERSHELL>'); $e=[Array]::IndexOf($l,'#</POWERSHELL>'); if($s -lt 0 -or $e -le $s){Write-Error 'Embedded setup code was not found.'; exit 2}; $p=Join-Path $env:TEMP ('NppSetup_'+[guid]::NewGuid().ToString('N')+'.ps1'); [IO.File]::WriteAllLines($p,$l[($s+1)..($e-1)],([System.Text.UTF8Encoding]::new($false))); & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p %PSARGS%; $rc=$LASTEXITCODE; Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue; exit $rc"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" echo Setup ended with error code %RC%.
pause
exit /b %RC%
 -and -not ($allowed -contains $valueName)) {
                [void]$excludedSet.Add($valueName)
            }
        }
    }
}

# Discover existing OpenWithProgids values and extension-specific context-menu entries.
foreach ($classesRoot in @('HKCU:\Software\Classes','HKLM:\Software\Classes')) {
    if (-not (Test-Path -LiteralPath $classesRoot)) { continue }
    $extensionKeys = @(Get-ChildItem -LiteralPath $classesRoot -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\.[A-Za-z0-9._-]+
# Remove a generic Notepad++ wildcard context-menu verb, then add a whitelist-only menu below.
$genericPaths = @(
    'HKCU:\Software\Classes\*\shell\pintohome',
    'HKLM:\Software\Classes\*\shell\pintohome',
    'HKCU:\Software\Classes\*\shell\Edit with Notepad++',
    'HKLM:\Software\Classes\*\shell\Edit with Notepad++',
    'HKCU:\Software\Classes\*\shell\Open with Notepad++',
    'HKLM:\Software\Classes\*\shell\Open with Notepad++'
)
foreach ($path in $genericPaths) {
    if (Test-Path -LiteralPath $path) {
        $p = Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue
        $label = [string]$p.MUIVerb
        $commandValue = Get-RegSnapshot -Path ($path + '\command') -Name ''
        if ($label -match 'Notepad\+\+' -or ($commandValue.ValueExisted -and [string]$commandValue.Value -match 'notepad\+\.exe')) {
            $keyLabel = 'WildcardMenu_' + [Math]::Abs($path.GetHashCode())
            [void](Export-RegKey -Path $path -Label $keyLabel)
            Remove-Item -LiteralPath $path -Recurse -Force
        }
    }
}

foreach ($ext in $allowed) {
    Set-RegValue $capAssoc $ext $progId
    Set-RegValue ($extBase + '\' + $ext + '\OpenWithProgids') $progId ''
    Set-RegValue $supportedTypes $ext ''
    $menu = 'HKCU:\Software\Classes\SystemFileAssociations\' + $ext + '\shell\EditWithNotepadPlusPlus'
    Set-RegValue $menu 'MUIVerb' 'Edit with Notepad++'
    Set-RegValue $menu 'Icon' $exe
    Set-RegValue ($menu + '\command') '' ('"' + $exe + '" "%1"')
}

foreach ($ext in $excluded) {
    $openWith = $extBase + '\' + $ext + '\OpenWithProgids'
    Remove-RegValue $openWith $progId
    Remove-RegValue ('HKLM:\Software\Classes\' + $ext + '\OpenWithProgids') $progId
    Remove-RegValue $supportedTypes $ext
    Remove-RegValue 'HKLM:\Software\Classes\Applications\notepad++.exe\SupportedTypes' $ext
    Remove-RegValue $capAssoc $ext
    Remove-RegValue 'HKLM:\Software\Notepad++\Capabilities\FileAssociations' $ext
    $classPath = $extBase + '\' + $ext
    $classSnapshot = Get-RegSnapshot -Path $classPath -Name ''
    if ($classSnapshot.ValueExisted -and [string]$classSnapshot.Value -eq $progId) { Remove-RegValue $classPath '' }
    $machineClassPath = 'HKLM:\Software\Classes\' + $ext
    $machineClassSnapshot = Get-RegSnapshot -Path $machineClassPath -Name ''
    if ($machineClassSnapshot.ValueExisted -and [string]$machineClassSnapshot.Value -eq $progId) { Remove-RegValue $machineClassPath '' }
    $machineMenu = 'HKLM:\Software\Classes\SystemFileAssociations\' + $ext + '\shell\EditWithNotepadPlusPlus'
    if (Test-Path -LiteralPath $machineMenu) {
        $machineMenuLabel = [string](Get-ItemProperty -LiteralPath $machineMenu -ErrorAction SilentlyContinue).MUIVerb
        if ($machineMenuLabel -match 'Notepad\+\+') {
            $keyLabel = 'ExcludedMachineMenu_' + [Math]::Abs($machineMenu.GetHashCode())
            [void](Export-RegKey -Path $machineMenu -Label $keyLabel)
            Remove-Item -LiteralPath $machineMenu -Recurse -Force
        }
    }
    $menu = 'HKCU:\Software\Classes\SystemFileAssociations\' + $ext + '\shell\EditWithNotepadPlusPlus'
    if (Test-Path -LiteralPath $menu) {
        $menuLabel = [string](Get-ItemProperty -LiteralPath $menu -ErrorAction SilentlyContinue).MUIVerb
        if ($menuLabel -match 'Notepad\+\+') {
            $keyLabel = 'ExcludedMenu_' + [Math]::Abs($menu.GetHashCode())
            [void](Export-RegKey -Path $menu -Label $keyLabel)
            Remove-Item -LiteralPath $menu -Recurse -Force
        }
    }
}

$protectedExcluded = @()
foreach ($ext in $excluded) {
    $choicePath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\' + $ext + '\UserChoice'
    if (Test-Path -LiteralPath $choicePath) {
        $choice = Get-ItemProperty -LiteralPath $choicePath -ErrorAction SilentlyContinue
        if ([string]$choice.ProgId -eq $progId) { $protectedExcluded += $ext }
    }
}

# Make the legacy notepad.exe launch resolve through Notepad++ using the official IFEO arguments.
$build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuildNumber
if ($build -ge 22000) {
    $ifeoPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe\0',
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe\1',
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe\2'
    )
} else {
    $ifeoPaths = @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe')
}
$debugger = '"' + $exe + '" -notepadStyleCmdline -z'
foreach ($path in $ifeoPaths) {
    $current = Get-RegSnapshot -Path $path -Name 'Debugger'
    if ($current.ValueExisted -and [string]$current.Value -ne $debugger) {
        throw "A different IFEO debugger is already configured at $path. It was not overwritten."
    }
}

$winNotepadRemoved = $false
if ($build -ge 22000) {
    $notepadPackage = Get-AppxPackage -Name Microsoft.WindowsNotepad -ErrorAction SilentlyContinue
    if ($notepadPackage) {
        Write-Host 'Removing the packaged Windows Notepad app for the current user so the documented Windows 11 replacement can take effect...' -ForegroundColor Yellow
        Remove-AppxPackage -Package $notepadPackage.PackageFullName -ErrorAction Stop
        $winNotepadRemoved = $true
        $script:State.AppxNotepadRemoved = $true
        Save-State
    }
    if (Get-AppxPackage -Name Microsoft.WindowsNotepad -ErrorAction SilentlyContinue) {
        Write-Warning 'Windows Notepad is still installed. File associations and context menus are configured, but IFEO replacement was skipped.'
        $ifeoPaths = @()
    }
}

foreach ($path in $ifeoPaths) { Set-RegValue $path 'Debugger' $debugger }

# Newer Windows 11 builds may not ship a classic notepad.exe stub; add only a zero-byte stub when absent.
$systemStub = Join-Path $env:windir 'System32\notepad.exe'
if ($build -ge 22000 -and $ifeoPaths.Count -gt 0 -and -not (Test-Path -LiteralPath $systemStub)) {
    $appPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\notepad.exe'
    Set-RegValue $appPath '' $exe
    [System.IO.File]::WriteAllBytes($systemStub, [byte[]]@())
    $script:State.SystemStubCreated = $true
    Save-State
}

# Remove stale NoOpenWith flags that hide the redirected classic Notepad entry.
foreach ($path in @('HKCU:\Software\Classes\Applications\notepad.exe', 'HKLM:\Software\Classes\Applications\notepad.exe')) {
    Remove-RegValue $path 'NoOpenWith'
}

Save-State
Write-Host ''
Write-Host 'Notepad++ installation and configuration completed.' -ForegroundColor Green
Write-Host "Version: $($release.tag_name)"
Write-Host "Executable: $exe"
Write-Host 'Dark UI: enabled (Black tone); syntax theme: DarkModeDefault; editor font: Consolas 10 pt.'
Write-Host 'Default-app registration: allowed text/code formats only. Existing protected Windows UserChoice defaults were not bypassed.'
Write-Host 'Excluded: BAT/CMD/BTM and PowerShell script/module/config formats, EXE/DLL/SYS, common image formats and REG registry scripts.'
if ($protectedExcluded.Count -gt 0) { Write-Warning ('Windows has protected UserChoice defaults still pointing to Notepad++ for: ' + ($protectedExcluded -join ', ') + '. Change those specific types in Default Apps.') }
Write-Host 'Context menu: Edit with Notepad++ on whitelisted text/code formats only.'
if ($ifeoPaths.Count -gt 0) { Write-Host 'Notepad.exe replacement: IFEO debugger configured.' -ForegroundColor Green }
else { Write-Host 'Notepad.exe replacement: not enabled because the packaged Windows Notepad app is still present.' -ForegroundColor Yellow }
Write-Host ''
Write-Host 'Opening Windows Default Apps so you can select Notepad++ for allowed extensions that already have a protected UserChoice.'
Start-Process 'ms-settings:defaultapps'
Start-Process -FilePath $exe
Write-Host 'To undo this setup later, rerun this same BAT file with /restore.' -ForegroundColor Cyan
exit 0
#</POWERSHELL>

:BAT_MAIN
 title Notepad++ - Install, Dark Coding Setup and Notepad Replacement
set "SELF=%~f0"
set "PSARGS="
if /i "%~1"=="/restore" set "PSARGS=-Restore"
fltmc >nul 2>&1
if errorlevel 1 (
    echo Requesting Administrator permission...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath $env:ComSpec -ArgumentList ('/c ""%SELF%"" %*') -Verb RunAs"
    exit /b
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$f='%SELF%'; $l=[IO.File]::ReadAllLines($f); $s=[Array]::IndexOf($l,'#<POWERSHELL>'); $e=[Array]::IndexOf($l,'#</POWERSHELL>'); if($s -lt 0 -or $e -le $s){Write-Error 'Embedded setup code was not found.'; exit 2}; $p=Join-Path $env:TEMP ('NppSetup_'+[guid]::NewGuid().ToString('N')+'.ps1'); [IO.File]::WriteAllLines($p,$l[($s+1)..($e-1)],([System.Text.UTF8Encoding]::new($false))); & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p %PSARGS%; $rc=$LASTEXITCODE; Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue; exit $rc"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" echo Setup ended with error code %RC%.
pause
exit /b %RC%
 })
    foreach ($extensionKey in $extensionKeys) {
        $ext = [string]$extensionKey.PSChildName
        if ($allowed -contains $ext) { continue }
        $openWithPath = $classesRoot + '\' + $ext + '\OpenWithProgids'
        $openWithKey = Get-Item -LiteralPath $openWithPath -ErrorAction SilentlyContinue
        if ($openWithKey -and ($openWithKey.GetValueNames() -contains $progId)) {
            [void]$excludedSet.Add($ext)
        }
    }

    $sfaRoot = $classesRoot + '\SystemFileAssociations'
    if (Test-Path -LiteralPath $sfaRoot) {
        $sfaExtensionKeys = @(Get-ChildItem -LiteralPath $sfaRoot -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\.[A-Za-z0-9._-]+
# Remove a generic Notepad++ wildcard context-menu verb, then add a whitelist-only menu below.
$genericPaths = @(
    'HKCU:\Software\Classes\*\shell\pintohome',
    'HKLM:\Software\Classes\*\shell\pintohome',
    'HKCU:\Software\Classes\*\shell\Edit with Notepad++',
    'HKLM:\Software\Classes\*\shell\Edit with Notepad++',
    'HKCU:\Software\Classes\*\shell\Open with Notepad++',
    'HKLM:\Software\Classes\*\shell\Open with Notepad++'
)
foreach ($path in $genericPaths) {
    if (Test-Path -LiteralPath $path) {
        $p = Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue
        $label = [string]$p.MUIVerb
        $commandValue = Get-RegSnapshot -Path ($path + '\command') -Name ''
        if ($label -match 'Notepad\+\+' -or ($commandValue.ValueExisted -and [string]$commandValue.Value -match 'notepad\+\.exe')) {
            $keyLabel = 'WildcardMenu_' + [Math]::Abs($path.GetHashCode())
            [void](Export-RegKey -Path $path -Label $keyLabel)
            Remove-Item -LiteralPath $path -Recurse -Force
        }
    }
}

foreach ($ext in $allowed) {
    Set-RegValue $capAssoc $ext $progId
    Set-RegValue ($extBase + '\' + $ext + '\OpenWithProgids') $progId ''
    Set-RegValue $supportedTypes $ext ''
    $menu = 'HKCU:\Software\Classes\SystemFileAssociations\' + $ext + '\shell\EditWithNotepadPlusPlus'
    Set-RegValue $menu 'MUIVerb' 'Edit with Notepad++'
    Set-RegValue $menu 'Icon' $exe
    Set-RegValue ($menu + '\command') '' ('"' + $exe + '" "%1"')
}

foreach ($ext in $excluded) {
    $openWith = $extBase + '\' + $ext + '\OpenWithProgids'
    Remove-RegValue $openWith $progId
    Remove-RegValue ('HKLM:\Software\Classes\' + $ext + '\OpenWithProgids') $progId
    Remove-RegValue $supportedTypes $ext
    Remove-RegValue 'HKLM:\Software\Classes\Applications\notepad++.exe\SupportedTypes' $ext
    Remove-RegValue $capAssoc $ext
    Remove-RegValue 'HKLM:\Software\Notepad++\Capabilities\FileAssociations' $ext
    $classPath = $extBase + '\' + $ext
    $classSnapshot = Get-RegSnapshot -Path $classPath -Name ''
    if ($classSnapshot.ValueExisted -and [string]$classSnapshot.Value -eq $progId) { Remove-RegValue $classPath '' }
    $machineClassPath = 'HKLM:\Software\Classes\' + $ext
    $machineClassSnapshot = Get-RegSnapshot -Path $machineClassPath -Name ''
    if ($machineClassSnapshot.ValueExisted -and [string]$machineClassSnapshot.Value -eq $progId) { Remove-RegValue $machineClassPath '' }
    $machineMenu = 'HKLM:\Software\Classes\SystemFileAssociations\' + $ext + '\shell\EditWithNotepadPlusPlus'
    if (Test-Path -LiteralPath $machineMenu) {
        $machineMenuLabel = [string](Get-ItemProperty -LiteralPath $machineMenu -ErrorAction SilentlyContinue).MUIVerb
        if ($machineMenuLabel -match 'Notepad\+\+') {
            $keyLabel = 'ExcludedMachineMenu_' + [Math]::Abs($machineMenu.GetHashCode())
            [void](Export-RegKey -Path $machineMenu -Label $keyLabel)
            Remove-Item -LiteralPath $machineMenu -Recurse -Force
        }
    }
    $menu = 'HKCU:\Software\Classes\SystemFileAssociations\' + $ext + '\shell\EditWithNotepadPlusPlus'
    if (Test-Path -LiteralPath $menu) {
        $menuLabel = [string](Get-ItemProperty -LiteralPath $menu -ErrorAction SilentlyContinue).MUIVerb
        if ($menuLabel -match 'Notepad\+\+') {
            $keyLabel = 'ExcludedMenu_' + [Math]::Abs($menu.GetHashCode())
            [void](Export-RegKey -Path $menu -Label $keyLabel)
            Remove-Item -LiteralPath $menu -Recurse -Force
        }
    }
}

$protectedExcluded = @()
foreach ($ext in $excluded) {
    $choicePath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\' + $ext + '\UserChoice'
    if (Test-Path -LiteralPath $choicePath) {
        $choice = Get-ItemProperty -LiteralPath $choicePath -ErrorAction SilentlyContinue
        if ([string]$choice.ProgId -eq $progId) { $protectedExcluded += $ext }
    }
}

# Make the legacy notepad.exe launch resolve through Notepad++ using the official IFEO arguments.
$build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuildNumber
if ($build -ge 22000) {
    $ifeoPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe\0',
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe\1',
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe\2'
    )
} else {
    $ifeoPaths = @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe')
}
$debugger = '"' + $exe + '" -notepadStyleCmdline -z'
foreach ($path in $ifeoPaths) {
    $current = Get-RegSnapshot -Path $path -Name 'Debugger'
    if ($current.ValueExisted -and [string]$current.Value -ne $debugger) {
        throw "A different IFEO debugger is already configured at $path. It was not overwritten."
    }
}

$winNotepadRemoved = $false
if ($build -ge 22000) {
    $notepadPackage = Get-AppxPackage -Name Microsoft.WindowsNotepad -ErrorAction SilentlyContinue
    if ($notepadPackage) {
        Write-Host 'Removing the packaged Windows Notepad app for the current user so the documented Windows 11 replacement can take effect...' -ForegroundColor Yellow
        Remove-AppxPackage -Package $notepadPackage.PackageFullName -ErrorAction Stop
        $winNotepadRemoved = $true
        $script:State.AppxNotepadRemoved = $true
        Save-State
    }
    if (Get-AppxPackage -Name Microsoft.WindowsNotepad -ErrorAction SilentlyContinue) {
        Write-Warning 'Windows Notepad is still installed. File associations and context menus are configured, but IFEO replacement was skipped.'
        $ifeoPaths = @()
    }
}

foreach ($path in $ifeoPaths) { Set-RegValue $path 'Debugger' $debugger }

# Newer Windows 11 builds may not ship a classic notepad.exe stub; add only a zero-byte stub when absent.
$systemStub = Join-Path $env:windir 'System32\notepad.exe'
if ($build -ge 22000 -and $ifeoPaths.Count -gt 0 -and -not (Test-Path -LiteralPath $systemStub)) {
    $appPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\notepad.exe'
    Set-RegValue $appPath '' $exe
    [System.IO.File]::WriteAllBytes($systemStub, [byte[]]@())
    $script:State.SystemStubCreated = $true
    Save-State
}

# Remove stale NoOpenWith flags that hide the redirected classic Notepad entry.
foreach ($path in @('HKCU:\Software\Classes\Applications\notepad.exe', 'HKLM:\Software\Classes\Applications\notepad.exe')) {
    Remove-RegValue $path 'NoOpenWith'
}

Save-State
Write-Host ''
Write-Host 'Notepad++ installation and configuration completed.' -ForegroundColor Green
Write-Host "Version: $($release.tag_name)"
Write-Host "Executable: $exe"
Write-Host 'Dark UI: enabled (Black tone); syntax theme: DarkModeDefault; editor font: Consolas 10 pt.'
Write-Host 'Default-app registration: allowed text/code formats only. Existing protected Windows UserChoice defaults were not bypassed.'
Write-Host 'Excluded: BAT/CMD/BTM and PowerShell script/module/config formats, EXE/DLL/SYS, common image formats and REG registry scripts.'
if ($protectedExcluded.Count -gt 0) { Write-Warning ('Windows has protected UserChoice defaults still pointing to Notepad++ for: ' + ($protectedExcluded -join ', ') + '. Change those specific types in Default Apps.') }
Write-Host 'Context menu: Edit with Notepad++ on whitelisted text/code formats only.'
if ($ifeoPaths.Count -gt 0) { Write-Host 'Notepad.exe replacement: IFEO debugger configured.' -ForegroundColor Green }
else { Write-Host 'Notepad.exe replacement: not enabled because the packaged Windows Notepad app is still present.' -ForegroundColor Yellow }
Write-Host ''
Write-Host 'Opening Windows Default Apps so you can select Notepad++ for allowed extensions that already have a protected UserChoice.'
Start-Process 'ms-settings:defaultapps'
Start-Process -FilePath $exe
Write-Host 'To undo this setup later, rerun this same BAT file with /restore.' -ForegroundColor Cyan
exit 0
#</POWERSHELL>

:BAT_MAIN
 title Notepad++ - Install, Dark Coding Setup and Notepad Replacement
set "SELF=%~f0"
set "PSARGS="
if /i "%~1"=="/restore" set "PSARGS=-Restore"
fltmc >nul 2>&1
if errorlevel 1 (
    echo Requesting Administrator permission...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath $env:ComSpec -ArgumentList ('/c ""%SELF%"" %*') -Verb RunAs"
    exit /b
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$f='%SELF%'; $l=[IO.File]::ReadAllLines($f); $s=[Array]::IndexOf($l,'#<POWERSHELL>'); $e=[Array]::IndexOf($l,'#</POWERSHELL>'); if($s -lt 0 -or $e -le $s){Write-Error 'Embedded setup code was not found.'; exit 2}; $p=Join-Path $env:TEMP ('NppSetup_'+[guid]::NewGuid().ToString('N')+'.ps1'); [IO.File]::WriteAllLines($p,$l[($s+1)..($e-1)],([System.Text.UTF8Encoding]::new($false))); & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p %PSARGS%; $rc=$LASTEXITCODE; Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue; exit $rc"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" echo Setup ended with error code %RC%.
pause
exit /b %RC%
 })
        foreach ($sfaExtensionKey in $sfaExtensionKeys) {
            $ext = [string]$sfaExtensionKey.PSChildName
            if ($allowed -contains $ext) { continue }
            $menuPath = $sfaRoot + '\' + $ext + '\shell\EditWithNotepadPlusPlus'
            if (Test-Path -LiteralPath $menuPath) {
                $menuLabel = [string](Get-ItemProperty -LiteralPath $menuPath -ErrorAction SilentlyContinue).MUIVerb
                $menuCommand = Get-RegSnapshot -Path ($menuPath + '\command') -Name ''
                if ($menuLabel -match 'Notepad\+\+' -or ($menuCommand.ValueExisted -and [string]$menuCommand.Value -match 'notepad\+\.exe')) {
                    [void]$excludedSet.Add($ext)
                }
            }
        }
    }
}

$excluded = @($excludedSet | Sort-Object)
$overlap = @($allowed | Where-Object { $excludedSet.Contains($_) })
if ($overlap.Count -gt 0) { throw ('Internal association policy error: allowed/excluded overlap: ' + ($overlap -join ', ')) }

# Remove a generic Notepad++ wildcard context-menu verb, then add a whitelist-only menu below.
$genericPaths = @(
    'HKCU:\Software\Classes\*\shell\pintohome',
    'HKLM:\Software\Classes\*\shell\pintohome',
    'HKCU:\Software\Classes\*\shell\Edit with Notepad++',
    'HKLM:\Software\Classes\*\shell\Edit with Notepad++',
    'HKCU:\Software\Classes\*\shell\Open with Notepad++',
    'HKLM:\Software\Classes\*\shell\Open with Notepad++'
)
foreach ($path in $genericPaths) {
    if (Test-Path -LiteralPath $path) {
        $p = Get-ItemProperty -LiteralPath $path -ErrorAction SilentlyContinue
        $label = [string]$p.MUIVerb
        $commandValue = Get-RegSnapshot -Path ($path + '\command') -Name ''
        if ($label -match 'Notepad\+\+' -or ($commandValue.ValueExisted -and [string]$commandValue.Value -match 'notepad\+\.exe')) {
            $keyLabel = 'WildcardMenu_' + [Math]::Abs($path.GetHashCode())
            [void](Export-RegKey -Path $path -Label $keyLabel)
            Remove-Item -LiteralPath $path -Recurse -Force
        }
    }
}

foreach ($ext in $allowed) {
    Set-RegValue $capAssoc $ext $progId
    Set-RegValue ($extBase + '\' + $ext + '\OpenWithProgids') $progId ''
    Set-RegValue $supportedTypes $ext ''
    $menu = 'HKCU:\Software\Classes\SystemFileAssociations\' + $ext + '\shell\EditWithNotepadPlusPlus'
    Set-RegValue $menu 'MUIVerb' 'Edit with Notepad++'
    Set-RegValue $menu 'Icon' $exe
    Set-RegValue ($menu + '\command') '' ('"' + $exe + '" "%1"')
}

foreach ($ext in $excluded) {
    $openWith = $extBase + '\' + $ext + '\OpenWithProgids'
    Remove-RegValue $openWith $progId
    Remove-RegValue ('HKLM:\Software\Classes\' + $ext + '\OpenWithProgids') $progId
    Remove-RegValue $supportedTypes $ext
    Remove-RegValue 'HKLM:\Software\Classes\Applications\notepad++.exe\SupportedTypes' $ext
    Remove-RegValue $capAssoc $ext
    Remove-RegValue 'HKLM:\Software\Notepad++\Capabilities\FileAssociations' $ext
    $classPath = $extBase + '\' + $ext
    $classSnapshot = Get-RegSnapshot -Path $classPath -Name ''
    if ($classSnapshot.ValueExisted -and [string]$classSnapshot.Value -eq $progId) { Remove-RegValue $classPath '' }
    $machineClassPath = 'HKLM:\Software\Classes\' + $ext
    $machineClassSnapshot = Get-RegSnapshot -Path $machineClassPath -Name ''
    if ($machineClassSnapshot.ValueExisted -and [string]$machineClassSnapshot.Value -eq $progId) { Remove-RegValue $machineClassPath '' }
    $machineMenu = 'HKLM:\Software\Classes\SystemFileAssociations\' + $ext + '\shell\EditWithNotepadPlusPlus'
    if (Test-Path -LiteralPath $machineMenu) {
        $machineMenuLabel = [string](Get-ItemProperty -LiteralPath $machineMenu -ErrorAction SilentlyContinue).MUIVerb
        if ($machineMenuLabel -match 'Notepad\+\+') {
            $keyLabel = 'ExcludedMachineMenu_' + [Math]::Abs($machineMenu.GetHashCode())
            [void](Export-RegKey -Path $machineMenu -Label $keyLabel)
            Remove-Item -LiteralPath $machineMenu -Recurse -Force
        }
    }
    $menu = 'HKCU:\Software\Classes\SystemFileAssociations\' + $ext + '\shell\EditWithNotepadPlusPlus'
    if (Test-Path -LiteralPath $menu) {
        $menuLabel = [string](Get-ItemProperty -LiteralPath $menu -ErrorAction SilentlyContinue).MUIVerb
        if ($menuLabel -match 'Notepad\+\+') {
            $keyLabel = 'ExcludedMenu_' + [Math]::Abs($menu.GetHashCode())
            [void](Export-RegKey -Path $menu -Label $keyLabel)
            Remove-Item -LiteralPath $menu -Recurse -Force
        }
    }
}

$protectedExcluded = @()
foreach ($ext in $excluded) {
    $choicePath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\FileExts\' + $ext + '\UserChoice'
    if (Test-Path -LiteralPath $choicePath) {
        $choice = Get-ItemProperty -LiteralPath $choicePath -ErrorAction SilentlyContinue
        if ([string]$choice.ProgId -eq $progId) { $protectedExcluded += $ext }
    }
}

# Make the legacy notepad.exe launch resolve through Notepad++ using the official IFEO arguments.
$build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuildNumber
if ($build -ge 22000) {
    $ifeoPaths = @(
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe\0',
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe\1',
        'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe\2'
    )
} else {
    $ifeoPaths = @('HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion\Image File Execution Options\notepad.exe')
}
$debugger = '"' + $exe + '" -notepadStyleCmdline -z'
foreach ($path in $ifeoPaths) {
    $current = Get-RegSnapshot -Path $path -Name 'Debugger'
    if ($current.ValueExisted -and [string]$current.Value -ne $debugger) {
        throw "A different IFEO debugger is already configured at $path. It was not overwritten."
    }
}

$winNotepadRemoved = $false
if ($build -ge 22000) {
    $notepadPackage = Get-AppxPackage -Name Microsoft.WindowsNotepad -ErrorAction SilentlyContinue
    if ($notepadPackage) {
        Write-Host 'Removing the packaged Windows Notepad app for the current user so the documented Windows 11 replacement can take effect...' -ForegroundColor Yellow
        Remove-AppxPackage -Package $notepadPackage.PackageFullName -ErrorAction Stop
        $winNotepadRemoved = $true
        $script:State.AppxNotepadRemoved = $true
        Save-State
    }
    if (Get-AppxPackage -Name Microsoft.WindowsNotepad -ErrorAction SilentlyContinue) {
        Write-Warning 'Windows Notepad is still installed. File associations and context menus are configured, but IFEO replacement was skipped.'
        $ifeoPaths = @()
    }
}

foreach ($path in $ifeoPaths) { Set-RegValue $path 'Debugger' $debugger }

# Newer Windows 11 builds may not ship a classic notepad.exe stub; add only a zero-byte stub when absent.
$systemStub = Join-Path $env:windir 'System32\notepad.exe'
if ($build -ge 22000 -and $ifeoPaths.Count -gt 0 -and -not (Test-Path -LiteralPath $systemStub)) {
    $appPath = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\notepad.exe'
    Set-RegValue $appPath '' $exe
    [System.IO.File]::WriteAllBytes($systemStub, [byte[]]@())
    $script:State.SystemStubCreated = $true
    Save-State
}

# Remove stale NoOpenWith flags that hide the redirected classic Notepad entry.
foreach ($path in @('HKCU:\Software\Classes\Applications\notepad.exe', 'HKLM:\Software\Classes\Applications\notepad.exe')) {
    Remove-RegValue $path 'NoOpenWith'
}

Save-State
Write-Host ''
Write-Host 'Notepad++ installation and configuration completed.' -ForegroundColor Green
Write-Host "Version: $($release.tag_name)"
Write-Host "Executable: $exe"
Write-Host 'Dark UI: enabled (Black tone); syntax theme: DarkModeDefault; editor font: Consolas 10 pt.'
Write-Host 'Default-app registration: allowed text/code formats only. Existing protected Windows UserChoice defaults were not bypassed.'
Write-Host 'Excluded: BAT/CMD/BTM and PowerShell script/module/config formats, EXE/DLL/SYS, common image formats and REG registry scripts.'
if ($protectedExcluded.Count -gt 0) { Write-Warning ('Windows has protected UserChoice defaults still pointing to Notepad++ for: ' + ($protectedExcluded -join ', ') + '. Change those specific types in Default Apps.') }
Write-Host 'Context menu: Edit with Notepad++ on whitelisted text/code formats only.'
if ($ifeoPaths.Count -gt 0) { Write-Host 'Notepad.exe replacement: IFEO debugger configured.' -ForegroundColor Green }
else { Write-Host 'Notepad.exe replacement: not enabled because the packaged Windows Notepad app is still present.' -ForegroundColor Yellow }
Write-Host ''
Write-Host 'Opening Windows Default Apps so you can select Notepad++ for allowed extensions that already have a protected UserChoice.'
Start-Process 'ms-settings:defaultapps'
Start-Process -FilePath $exe
Write-Host 'To undo this setup later, rerun this same BAT file with /restore.' -ForegroundColor Cyan
exit 0
#</POWERSHELL>

:BAT_MAIN
 title Notepad++ - Install, Dark Coding Setup and Notepad Replacement
set "SELF=%~f0"
set "PSARGS="
if /i "%~1"=="/restore" set "PSARGS=-Restore"
fltmc >nul 2>&1
if errorlevel 1 (
    echo Requesting Administrator permission...
    powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "Start-Process -FilePath $env:ComSpec -ArgumentList ('/c ""%SELF%"" %*') -Verb RunAs"
    exit /b
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command "$f='%SELF%'; $l=[IO.File]::ReadAllLines($f); $s=[Array]::IndexOf($l,'#<POWERSHELL>'); $e=[Array]::IndexOf($l,'#</POWERSHELL>'); if($s -lt 0 -or $e -le $s){Write-Error 'Embedded setup code was not found.'; exit 2}; $p=Join-Path $env:TEMP ('NppSetup_'+[guid]::NewGuid().ToString('N')+'.ps1'); [IO.File]::WriteAllLines($p,$l[($s+1)..($e-1)],([System.Text.UTF8Encoding]::new($false))); & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $p %PSARGS%; $rc=$LASTEXITCODE; Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue; exit $rc"
set "RC=%ERRORLEVEL%"
if not "%RC%"=="0" echo Setup ended with error code %RC%.
pause
exit /b %RC%
