Flash UHD RenderFix 1.0 — diagnostic-first package
=================================================
Purpose
-------
Collect evidence about The Witcher 3 DX12 black-screen failure on Intel UHD.
This package does NOT unlock unsupported GPU features and does not inject,
replace, or proxy Windows graphics DLLs.

Initial target: Intel UHD 610, The Witcher 3 version 5.01, DX12.
The DX11 executable is included as a controlled comparison test.

Why diagnostic-first
--------------------
A black frame with game audio and cursor can result from device creation,
swap-chain/present, shader compilation, resource allocation, driver faults,
or game configuration. A generic replacement DLL cannot safely repair all
of these. The native utility enumerates DXGI adapters and probes D3D12
feature levels without intercepting game calls.

Requirements
------------
- Windows 10/11 x64.
- Visual Studio 2022 Build Tools with Desktop development with C++.
- Windows 10/11 SDK.
- .NET Framework 4.x compiler (Framework64 csc.exe).

Build
-----
Run in PowerShell:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\Build.ps1

Output:
    dist\FlashUHDDetector.exe
    dist\FlashUHDNative.exe

The C# detector uses the .NET Framework inbox compiler. The native DXGI /
D3D12 probe is compiled by MSBuild and Visual C++. csc.exe cannot compile
native C++.

Run
---
    .\dist\FlashUHDDetector.exe
    .\dist\FlashUHDNative.exe --report .\FlashUHD-report.txt

DX11 comparison
---------------
Launch <game folder>\bin\x64\witcher3.exe.
The DX12 executable is normally <game folder>\bin\x64_dx12\witcher3.exe.
If DX11 renders and DX12 does not, that narrows the issue to the DX12 path,
but does not identify the failing API operation by itself.

Safety and scope
----------------
- No game files, registry values, or driver settings are modified.
- No graphics DLLs are copied into the game directory.
- No unsupported feature level is fabricated.
- No kernel driver is included.
- Authenticode signing is optional and requires your own trusted certificate.

Optional signing
----------------
Set FLASH_SIGN_PFX and FLASH_SIGN_PASSWORD environment variables, then run:

    .\scripts\Build.ps1 -Sign

Protect the PFX and password. Never commit either to source control.
Without a trusted certificate, binaries remain unsigned.

This is an initial diagnostic package, not a verified rendering fix.
Testing on Intel UHD 610 hardware and The Witcher 3 5.01 remains necessary.
