# windows-tools

Windows setup, development, power-management, and game-integration utilities maintained by [flashhez777](https://github.com/flashhez777).

## Repository contents

| Tool / asset | Purpose | Entry point |
|---|---|---|
| [Flash Windows Developer Tools](#flash-windows-developer-tools) | Installs stable and development builds of Node.js, FFmpeg, and Python, with a separate WinGet fallback helper. | `Install-DevTools.bat` |
| [VS Code development environment](#visual-studio-code-development-environment) | Provisions VS Code, Visual Studio Build Tools, language toolchains, extensions, and workspace templates. | `Install-VSCode.bat` |
| [Unhide all advanced power settings](#unhide-all-advanced-power-settings) | Uses the Windows power-management API to expose registered power settings. | `Unhide-All-Power-Settings.bat` |
| [Restore default power schemes](#restore-default-power-schemes) | Exports existing schemes, then optionally runs Microsoft's default-scheme reset. | `Restore-Default-PowerSchemes.ps1` |
| [CCleaner Free automation](#ccleaner-free-install-and-daily-cleaning) | Installs CCleaner and optionally schedules conservative daily cleaning. | `Install-CCleaner.bat` |
| [Flash Hosts privacy/blocklist installer](#flash-hosts-privacy-and-telemetry-blocking) | Builds a managed Windows HOSTS blocklist with optional weekly refresh and original-file restore. | `hosts/Install-Flash-Hosts.bat` |
| [Witcher 3 Steam registration files](#the-witcher-3-steam-reference-files) | Steam app registration and manifest reference files for AppID 292030. | `Witcher3-Steam-Complete-Registration.reg`, `appmanifest_292030.acf` |

Other repository assets and helper scripts:
- `Install-DevTools-Fallback.ps1` — direct-download fallback helper for the developer-tools installer; normally invoked as part of the installer flow, not as the primary entry point.
- `GMM.reg` — Windows registry configuration file. Inspect its contents before importing.
- `Intel-UHD-IGCC-Color-Profile.txt` — Intel UHD Graphics Command Center color-profile/reference settings.
- `highperformance.pow` — exported Windows power-scheme file; import with `powercfg /import` if appropriate for the target system.
- `LICENSE` — repository license.

## Flash Windows Developer Tools

The installer provisions separate stable and development channels:

- Node.js LTS and the latest available pre-release/nightly build.
- FFmpeg release essentials and FFmpeg Git-master essentials.
- Python stable and, when discoverable, the current CPython pre-release.

Downloads are checked against the publisher-provided SHA-256 metadata before extraction. Installed tools are placed under `%LOCALAPPDATA%\Flash\DevTools`; the installer updates the current user's PATH and creates explicit development-channel command shims. It does not uninstall existing global installations.

### Install

1. Download or clone this repository.
2. Keep `Install-DevTools.bat` and `Install-DevTools.ps1` in the same directory.
3. Run `Install-DevTools.bat`.
4. Review the log at `%TEMP%\Flash-DevTools-Installer.log` if setup fails.
5. Open a new terminal after successful installation so the updated PATH is loaded.

Stable commands include `node`, `npm`, `ffmpeg`, `ffprobe`, and `python`. Development-channel shims include `node-dev`, `npm-dev`, `ffmpeg-dev`, `ffprobe-dev`, and `python-dev` when the corresponding pre-release runtime is available.

The installer requires network access to the official Node.js, Python, and FFmpeg distribution endpoints. The main installer uses publisher metadata and SHA-256 checks where the selected download source provides them; fallback behavior and verification are implementation-specific, so do not assume every fallback asset receives the same checksum validation. `Install-DevTools-Fallback.ps1` is a helper, not a standalone replacement for the main installer. A successful source review is not a substitute for testing the installer on the target Windows system.

## Visual Studio Code development environment

The VS Code installer provisions a Windows development environment with:

- Visual Studio Code stable (per-user installation).
- Visual Studio 2022 Build Tools with the MSVC x64 toolchain.
- Git, PowerShell 7, .NET SDK 10, Python 3.14, Node.js LTS, Microsoft OpenJDK 21, Go, Rust stable/rust-analyzer, PHP 8.4, CMake, Ninja, Terraform, and GitHub CLI.
- .NET Framework 4.8 SDK and targeting pack.
- A curated programming extension set for C#, C/C++, Python, JavaScript/TypeScript, Java, Go, Rust, PHP, PowerShell, Docker, YAML, Markdown, Git, and remote development.
- Debug and Release build tasks for standalone C# and C/C++ source files, plus MSBuild project/solution tasks.
- Per-user Windows 10/11 file-type registrations and Explorer context-menu commands.

### Install

1. Download and extract this repository, or clone it with Git.
2. Run `Install-VSCode.bat`.
3. Approve the Windows UAC prompt when Visual Studio Build Tools are installed.
4. Open a project folder in VS Code.

The installer does not run until you start it. It does not remove existing VS Code extensions or overwrite existing project-level .vscode files. WinGet installs the listed runtimes from exact package IDs. When WinGet fails, the installer tries direct vendor downloads for supported packages. curl.exe is the primary download transport with Invoke-WebRequest as its backup. The official NuGet CLI is installed for legacy .NET package restore and as a compiler/reference-assembly fallback. Newly installed per-user tool directories are prepended to the user PATH so older machine-wide runtimes do not mask them. When WinGet cannot provide Python, Astral uv installs a managed CPython 3.14 distribution.

### Add the build/debug template to a project

After installation, run this in PowerShell:

    & "$env:LOCALAPPDATA\Flash\VSCode\WorkspaceTemplate\New-VSCodeWorkspace.ps1" -Path "C:\Projects\MyProject"

Open that folder in VS Code. Use Terminal → Run Build Task to select a Debug or Release task, or press F5 and choose the matching C# or C++ launch profile.

### Compiler mapping

| Source/project | Compiler/build system | Configurations |
|---|---|---|
| Standalone .cs | Roslyn csc.exe, targeting .NET Framework 4.8 reference assemblies | Debug / Release |
| .csproj / .sln | Visual Studio MSBuild | Debug / Release |
| Standalone .c, .cpp, .cc, .cxx | MSVC cl.exe | Debug / Release |
| .vcxproj / C++ .sln | Visual Studio MSBuild | Debug / Release |

**Compiler distinction:** csc.exe compiles C#. Native C and C++ are compiled by MSVC cl.exe; the installer configures both. VS Code is an editor and does not itself include compilers.

The standalone-file tasks compile the active source file. Project tasks build a matching solution/project in the workspace. The installer also provisions runtimes/toolchains for Python, Java, JavaScript/TypeScript, Go, Rust, PHP, and Terraform. curl.exe downloads installer assets first; PowerShell Invoke-WebRequest is the transport fallback. Docker/WSL extensions can connect to an existing engine or WSL installation; those Windows features are not enabled automatically.

### File associations and context menu

The installer registers common programming extensions under the current Windows user and adds **Edit with VS Code** for files plus **Open with VS Code** for folders and folder backgrounds. These are per-user registrations and do not require changing machine-wide policy.

Windows 10/11 protects the modern per-user default-app choice (UserChoice). The installer does not delete or forge that protected value. Its registry association is an Open-With/preferred ProgID registration; where Windows continues to honor a previous protected default, select VS Code once in **Settings → Apps → Default apps → Choose defaults by file type**. On Windows 11, classic Explorer verbs may appear under **Show more options**.

### Options

The PowerShell installer supports:

- `-SkipBuildTools` — install VS Code, extensions, and workspace template without installing MSVC/.NET Framework build components.
- `-SkipExtensions` — do not install the extension list.
- `-SkipLanguageToolchains` — skip Git and language/toolchain dependencies.
- `-NoLaunch` — do not open VS Code after setup.
- `-NoFileAssociations` — skip file-type registrations while retaining the context-menu integration.
- `-NoContextMenu` — skip Explorer context-menu entries.

Example:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\vscode\Install-VSCode.ps1 -NoLaunch

Related files live under `vscode/`: `Install-VSCode.ps1` is the PowerShell engine, `README.md` contains the component-level documentation, and the workspace-template and Explorer-integration scripts provide the generated build/debug and shell-integration features. See [vscode/README.md](vscode/README.md) for implementation details and troubleshooting.

## Unhide all advanced power settings

`Unhide-All-Power-Settings.bat` launches the companion `Unhide-All-Power-Settings.ps1` engine. The current v7 implementation uses the native `PowerWriteSettingAttributes` and `PowerReadSettingAttributes` functions from Windows `powrprof.dll`.

### Run

1. Download **both** `Unhide-All-Power-Settings.bat` and `Unhide-All-Power-Settings.ps1`.
2. Keep both files in the same folder.
3. Run the BAT launcher. It requests administrator elevation.
4. Review the console summary and generated log/audit files.

The engine enumerates registered power-setting subgroup and setting GUIDs, backs up the PowerSettings registry tree, records a before/after `powercfg /qh` audit, writes the visibility attribute, and checks the result through both the Windows API and independent registry read-back. The target visibility attribute is `REG_DWORD 2`. It retries failed API operations and reports specific failures rather than silently claiming success.

**Scope and limitations:**
- This changes visibility metadata for registered power settings; it does not change active power-plan AC/DC values.
- Exposing a setting does not create hardware, firmware, driver, or platform support for a feature that the system does not implement.
- The script does not forcibly take ownership of protected registry keys or rewrite their ACLs.
- A successful source/static review does not establish runtime success on every Windows build or OEM platform. Check the script's final verification result and log on the target PC.

## Restore default power schemes

Run `Restore-Default-PowerSchemes.ps1` in PowerShell. It supports Windows 10 and Windows 11 and requests administrator elevation when needed.

**Important:** `powercfg -restoredefaultschemes` resets the built-in power schemes and removes custom power schemes. Before asking for confirmation, the script exports each currently listed scheme to a timestamped folder under Documents and writes a backup manifest. It then requires the exact confirmation word `RESTORE`. If confirmed, it runs the reset and verifies that the default Balanced scheme exists afterward.

To import an exported scheme later:

    powercfg /import "FULL_PATH_TO_BACKUP.pow"

The backup is a recovery aid, not an automatic rollback. Review the script's warning and backup location before confirming the reset.

## CCleaner Free install and daily cleaning

Run `Install-CCleaner.bat` from an extracted repository. It downloads and verifies the official CCleaner installer, installs it silently, then opens the one-time Custom Clean review and offers to register daily cleaning at 03:00. You must review/save the in-app selections and type ENABLE; CCleaner does not expose a supported CLI to configure all its cleaning checkboxes externally.

The installer and scheduling/configuration scripts live under `ccleaner/`. See [ccleaner/README.md](ccleaner/README.md) for the conservative profile, exact behavior, logs, and disable instructions.

## The Witcher 3 Steam reference files

The repository includes two Steam metadata/registration files for The Witcher 3: Wild Hunt (Steam AppID `292030`):

- `Witcher3-Steam-Complete-Registration.reg` — registry entries for Steam's game registration.
- `appmanifest_292030.acf` — Steam app manifest reference.

These are configuration/reference files, not a game installer or a game executable. Review paths and values against the actual Steam library before importing or placing either file. Do not overwrite an existing Steam app manifest without first backing it up.


## Helium Browser (silent install + privacy/performance profile)

The `helium/` directory provides a silent installer for official Helium on Windows 10/11. It selects the latest official x64/ARM64 release, verifies its SHA-256 digest and Authenticode signature, installs without launching the browser, applies per-user privacy/background policies, and prunes unused locale resources while retaining English and the Windows UI language.

### Install

1. Keep `helium/Install-Helium.bat` and `helium/Install-Helium.ps1` together.
2. Run `Install-Helium.bat`; normal per-user installation does not require elevation.
3. Review `%TEMP%\Flash-Helium-Installer.log` if setup fails.

The installer does not change the default browser, delete profiles, modify other browsers, or disable security features. It avoids experimental GPU/scheduler flags. Policies disable metrics reporting, user-feedback reporting, and background mode. Helium itself already removes/disables multiple telemetry and Google components upstream.

See [helium/README.md](helium/README.md) for options, verification behavior, and troubleshooting.

## Flash Hosts – maximum privacy and telemetry blocking

The `hosts/` directory contains Flash Hosts, an administrator-run Windows HOSTS manager using the HaGeZi Multi Ultimate and TIF feeds (legacy HOSTS format) plus StevenBlack Unified Hosts. It blocks known advertising, tracking, analytics, telemetry, phishing, malware and scam domains at Windows name-resolution level.

### Install and recover
- Run `hosts/Install-Flash-Hosts.bat` as administrator to download, validate, merge, back up, replace and verify the managed HOSTS section.
- Run `hosts/Update-Flash-Hosts.bat` for a manual refresh.
- Run `hosts/Restore-Original-Hosts.bat` to restore the saved original HOSTS baseline and remove the weekly update task.
- Logs and backups are stored under `%ProgramData%\Flash\Hosts\`.

The installer registers a weekly Sunday 04:15 SYSTEM task after a successful initial install. It preserves pre-existing non-managed lines and the original backup across later updates. See [hosts/README.md](hosts/README.md) for limitations and recovery details.

**Compatibility warning:** HaGeZi Ultimate is explicitly an aggressive list with a high risk of breakage; its maintainers document possible effects on Windows/Xbox functionality and Meta applications. HOSTS filtering cannot block all first-party tracking, same-domain telemetry, IP-literal connections or DNS traffic that bypasses the Windows resolver. HaGeZi warns that legacy HOSTS lists are incomplete by design because dynamic and generic subdomains cannot be represented reliably; modern DNS/adblock formats offer broader coverage but are not standard HOSTS syntax. The full TIF feed can also make the resulting file substantially larger. It does not configure DNS-over-HTTPS, firewall rules or browser settings. Source lists are downloaded over HTTPS at runtime and are not commit-pinned. [HaGeZi documentation](https://github.com/hagezi/dns-blocklists) · [StevenBlack documentation](https://github.com/StevenBlack/hosts).


## Flash Hosts privacy and telemetry blocking

The `hosts/` directory contains a self-contained Windows HOSTS installer. Download only `hosts/Install-Flash-Hosts.bat` and `hosts/Install-Flash-Hosts.ps1`; do not clone or download the full repository. The BAT bootstrap downloads only the PowerShell engine if it is missing. The engine includes embedded default source configuration, so it does not require a separate `config/sources.json` beside the downloaded script. The repository retains that JSON file as an optional editable manifest.

Run `Install-Flash-Hosts.bat` as administrator. The installer validates upstream blocklists, backs up the original HOSTS file, preserves non-managed entries, writes and verifies its managed block, flushes DNS, and registers a weekly refresh task. The scheduled task stores its own script and resolved source manifest under `%ProgramData%\Flash\Hosts\Engine`, independent of the Downloads folder.

Run `hosts/Restore-Original-Hosts.bat` to restore the saved original HOSTS file and remove the scheduled task. This aggressive profile can disrupt Microsoft services, Store/Xbox, games, sign-in, and updates; see [hosts/README.md](hosts/README.md) for source details, limitations, and recovery instructions.

## General safety and compatibility

- Read each script and its local documentation before running it, especially scripts that modify system configuration.
- Run administrative tools only when their requested changes are understood.
- Backups reduce recovery risk but do not guarantee rollback in every Windows/OEM configuration.
- Windows editions, build numbers, architectures, installed drivers, firmware, and vendor policies can affect behavior.
- Unless a section explicitly says otherwise, repository publication and static source inspection should not be interpreted as proof of successful runtime testing on every supported machine.
