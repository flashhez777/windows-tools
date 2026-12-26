# windows-tools

Windows setup utilities maintained by [flashhez777](https://github.com/flashhez777).

## Visual Studio Code development installer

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
2. Run Install-VSCode.bat.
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

- -SkipBuildTools — install VS Code, extensions, and workspace template without installing MSVC/.NET Framework build components.
- -SkipExtensions — do not install the extension list.
- -SkipLanguageToolchains — skip Git and language/toolchain dependencies.
- -NoLaunch — do not open VS Code after setup.
- -NoFileAssociations — skip file-type registrations while retaining the context-menu integration.
- -NoContextMenu — skip Explorer context-menu entries.

Example:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\vscode\Install-VSCode.ps1 -NoLaunch

See vscode/README.md for implementation details and troubleshooting.



## CCleaner Free installer and scheduled cleaning

Install CCleaner with Install-CCleaner.bat. Optional daily cleaning can be enabled with ccleaner/Enable-CCleanerAutomation.ps1 after you review and save the Custom Clean selections in CCleaner. The schedule defaults to 03:00 local time. Personal and browser data are preserved only when their corresponding Custom Clean checkboxes remain disabled; the setup requires explicit confirmation before creating the task.

See ccleaner/README.md for the conservative profile, exact behavior, logs, and disable instructions.