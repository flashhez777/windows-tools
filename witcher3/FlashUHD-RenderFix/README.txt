Flash UHD RenderFix 1.1 — one-command diagnostic installer
===========================================================
Purpose
-------
Collect evidence about The Witcher 3 DX12 black-screen failure on Intel UHD.
This package does NOT unlock unsupported GPU features and does not inject,
replace, or proxy Windows graphics DLLs.

Initial target: Intel UHD 610, The Witcher 3 version 5.01, DX12.
The tools inspect Windows graphics hardware and D3D12 device creation.

One-command install (Windows 10/11)
-----------------------------------
Open PowerShell and run:

    $u = "$env:TEMP\Install-FlashUHD-RenderFix.ps1"
    Invoke-WebRequest "https://raw.githubusercontent.com/flashhez777/windows-tools/main/witcher3/FlashUHD-RenderFix/Install-FlashUHD-RenderFix.ps1" -OutFile $u
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $u

The installer:
- Requests administrator access when needed.
- Detects a Steam/registered Witcher 3 installation, or asks for its folder.
- Installs Visual Studio 2022 Build Tools with the C++ workload and
  recommended Windows SDK through winget if MSVC is missing.
- Downloads only four required source files individually from a pinned
  source commit. It does not download the repository ZIP or Actions artifact.
- Builds Release binaries using MSBuild and the inbox .NET Framework csc.exe.
- Copies the diagnostic executables into <game folder>\FlashUHD-RenderFix.
- Creates Run-Diagnostics.cmd to run both checks and save FlashUHD-report.txt.

Optional trusted signing
------------------------
To sign during installation, run:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $u -Sign

The installer asks for the path to your own trusted code-signing PFX and
prompts for its password without echoing it. It verifies both signatures
after copying. Do not send the PFX or password to anyone or commit them.
If no PFX is provided, the binaries remain unsigned. The installer does not
create or install a self-signed certificate.

Manual build
------------
Requires Windows 10/11 x64, Visual Studio 2022 Build Tools with Desktop
development with C++, a Windows SDK, and .NET Framework 4.x compiler.

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\Build.ps1

Output:
    dist\FlashUHDDetector.exe
    dist\FlashUHDNative.exe

Run
---
From the installed game subfolder, double-click Run-Diagnostics.cmd.
The report is saved as FlashUHD-report.txt in that same folder.

DX11 comparison
---------------
Launch <game folder>\bin\x64\witcher3.exe.
The DX12 executable is normally <game folder>\bin\x64_dx12\witcher3.exe.
If DX11 renders and DX12 does not, that narrows the issue to the DX12 path,
but does not identify the failing API operation by itself.

Safety and scope
----------------
- The installer copies diagnostics into a separate subfolder only.
- It does not replace game files or copy DLLs into the game's DLL search path.
- It does not change registry values, graphics settings, or driver settings.
- No unsupported feature level is fabricated; no kernel driver is included.
- Build Tools installation is a large download and requires winget.
- The package is diagnostic-only, not a verified rendering fix.
- Intel UHD 610 and Witcher 3 5.01 runtime testing remains necessary.
