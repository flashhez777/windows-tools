# VS Code Windows development setup

## What it installs

- Visual Studio Code stable in the current user's profile.
- Visual Studio 2022 Build Tools: MSVC x64 C/C++ compiler, MSBuild, .NET desktop build tools, .NET Framework 4.8 SDK and targeting pack.
- A curated set of VS Code extensions for common programming languages and development workflows.
- Git, PowerShell 7, .NET SDK 10, Python 3.14, Node.js LTS, Microsoft OpenJDK 21, Go, Rust stable with rust-analyzer, PHP 8.4, CMake, Ninja, Terraform, and GitHub CLI via WinGet.
- User settings, reusable Debug/Release tasks, and launch configurations.
- Per-user file association registrations and Explorer context-menu commands.

## Installer

Run Install-VSCode.bat from the repository root, or:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\vscode\Install-VSCode.ps1

The Build Tools bootstrapper is downloaded from Microsoft and its Authenticode signature is checked before execution. WinGet is the primary application installer. When WinGet is unavailable or a package install fails, supported tools use direct vendor download/install fallbacks. curl.exe is the primary transfer utility; PowerShell Invoke-WebRequest is its fallback. NuGet CLI is installed from dist.nuget.org for legacy package restore and compiler/reference-assembly fallback. Newly installed user tool directories are prepended to the user PATH; JDK 21 sets JAVA_HOME to its resolved installation directory. Build Tools and machine-scoped package installations may trigger UAC prompts. The installer does not reboot Windows automatically.

## Installer options

- `-SkipBuildTools` skips MSVC, MSBuild, and .NET Framework 4.8 Build Tools components.
- `-SkipLanguageToolchains` skips Git, PowerShell 7, .NET SDK 10, Python, Node.js, Java, Go, Rust, PHP, CMake, Ninja, Terraform, and GitHub CLI. NuGet CLI is still bootstrapped for .NET restore/compiler fallback.
- `-SkipExtensions` skips Marketplace extension installation.
- `-NoLaunch` leaves VS Code closed after installation.
- `-NoFileAssociations` and `-NoContextMenu` skip the respective Explorer integrations.

## Build and debug

Run New-VSCodeWorkspace.ps1 from the installed template against a project directory. It creates .vscode/tasks.json, launch.json, settings.json, and helper scripts. Existing files are preserved unless the template command receives -Force.

- **C# standalone**: Roslyn csc.exe compiles the active .cs file against .NET Framework 4.8 reference assemblies. If the Visual Studio copy is absent, NuGet downloads Microsoft.Net.Compilers.Toolset and Microsoft.NETFramework.ReferenceAssemblies.net48. Debug produces symbols and disables optimization; Release enables optimization.
- **C# project**: MSBuild builds the nearest unambiguous .sln or .csproj in Debug/Release.
- **C/C++ standalone**: MSVC cl.exe compiles the active .c, .cc, .cpp, or .cxx file. The script imports the x64 environment from Visual Studio's VsDevCmd.bat.
- **C++ project**: MSBuild builds the nearest unambiguous .sln or .vcxproj using the x64 platform.

The C# compiler and C/C++ compiler are intentionally distinct. csc.exe cannot compile C++; cl.exe cannot compile C#.

## Windows Explorer integration

File registrations are written to HKCU\Software\Classes, not HKLM. Context menu verbs are registered for files, directories, and directory backgrounds. The integration script saves the pre-existing extension ProgID values on first run; running this same integration script with -Unregister restores those values and removes only entries created by this installer.

Windows 10/11's protected UserChoice association is intentionally left untouched. If Settings keeps a previous app as the default, choose VS Code once in Default apps. Windows 11 may place classic shell verbs under **Show more options**.

To remove the registry integration without uninstalling VS Code, run:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\vscode\Register-VSCodeIntegration.ps1 -Unregister

## Dependencies not provisioned automatically

Docker Desktop/engine and WSL2 are not enabled or installed. They require Windows feature/virtualization decisions and may require a restart. The Docker and remote-development extensions can connect to an existing engine or WSL environment.

## Limitations

- This package targets Windows 10/11 x64.
- It configures .NET Framework 4.8. .NET Framework is Windows-only; modern .NET SDK projects use the .NET SDK and their own target framework.
- Legacy packages.config projects restore through nuget.exe; modern PackageReference projects restore through MSBuild. Python fallback uses Astral uv to install a managed CPython runtime; PowerShell fallback extracts the official ZIP release. Debugging project types and languages depends on the corresponding compiler/debugger/runtime being installed.
- VS Code extensions are sourced from the Visual Studio Code Marketplace. Marketplace availability or publisher changes can cause individual extension installs to fail; failures are logged and do not abort the rest of the setup.
