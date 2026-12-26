Flash UHD RenderFix 2.0 — D3D12 capability and presentation diagnostics
===========================================================================
Purpose
-------
Investigate The Witcher 3 DX12 black-screen failure on Intel UHD by separating
adapter/device initialization from command submission and DXGI presentation.

This is a diagnostic package, NOT a proven Witcher 3 rendering fix. It does
not inject into the game, replace graphics DLLs, modify registry settings,
change drivers, or edit game configuration.

What version 2.0 tests
----------------------
- DXGI adapter and display-output enumeration.
- D3D12 device creation and selected feature level.
- D3D12_OPTIONS and D3D12_OPTIONS1 capability queries.
- Raytracing and variable-shading-rate capability queries where supported.
- Shader-model and root-signature version queries.
- Common color/depth format support.
- DXGI local video-memory budget.
- DRED auto-breadcrumb and page-fault settings, enabled before this process
  creates its own D3D12 device (when the runtime exposes the interface).
- Direct command-queue creation.
- A visible 800x500 D3D12 test window, flip-model swap-chain creation,
  back-buffer retrieval, RTV creation, resource transitions, clear commands,
  command-list execution, fence synchronization, and Present calls.
- GetDeviceRemovedReason after the test.

The presentation test clears the window through D3D12 without shaders. A PASS
shows that this standalone process can create and present a basic D3D12 frame.
It does NOT prove that REDengine's shaders, resource formats, pipeline-state
objects, descriptors, streaming, or game-specific rendering path are
compatible.

DRED is process-local. These settings cannot retroactively instrument the
already-running Witcher 3 process. The report therefore provides an independent
baseline; game-process ETW/PresentMon/PIX or purpose-built instrumentation is
still required to diagnose the game's exact failing API call.

One-command install (Windows 10/11)
-----------------------------------
Open PowerShell and run:

    $u = "$env:TEMP\Install-FlashUHD-RenderFix.ps1"
    Invoke-WebRequest "https://raw.githubusercontent.com/flashhez777/windows-tools/main/witcher3/FlashUHD-RenderFix/Install-FlashUHD-RenderFix.ps1" -OutFile $u
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $u

The installer:
- Requests administrator access when needed.
- Detects a registered/Steam Witcher 3 installation, or asks for its folder.\n- Accepts either the game root folder OR the full DX11/DX12 executable path\n  (for example: D:\\The Witcher 3\\bin\\x64_dx12\\witcher3.exe) and resolves\n  the correct game root automatically.
- Installs official Visual Studio 2022 Build Tools with C++ workload and
  recommended Windows SDK if MSVC is missing. This is a large Microsoft
  download and requires user approval through the installer flow.
- Downloads source files individually from a pinned Git commit.
- Builds Release binaries and copies them into:
  <game folder>\FlashUHD-RenderFix
- Creates Run-Diagnostics.cmd and saves FlashUHD-report.txt beside it.

Run
---
Double-click:

    <game folder>\FlashUHD-RenderFix\Run-Diagnostics.cmd

The D3D12 test window will appear for approximately 1.5 seconds and cycle
through blue, green and magenta clears. Do not close it while the test runs.
The report is saved as FlashUHD-report.txt.

Optional WARP comparison
------------------------
From the installed folder:

    FlashUHDNative.exe --warp --report FlashUHD-WARP-report.txt

WARP is Microsoft's software rasterizer. It is a comparison path, not a
replacement recommendation and not evidence that the game itself supports
WARP. The normal run tests the selected hardware adapter.

Optional capability-only run (no test window)
---------------------------------------------
    FlashUHDNative.exe --no-present --report FlashUHD-capabilities.txt

Manual build
------------
Requires Windows 10/11 x64, Visual Studio 2022 Build Tools with Desktop
development with C++, a Windows SDK, and .NET Framework 4.x compiler.

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\scripts\Build.ps1

Output:
    dist\FlashUHDDetector.exe
    dist\FlashUHDNative.exe

DX11 comparison
---------------
The DX12 executable is normally:
    <game folder>\bin\x64_dx12\witcher3.exe

The DX11 executable is normally:
    <game folder>\bin\x64\witcher3.exe

If DX11 renders and DX12 does not, that narrows the issue to the DX12 path,
but does not identify the failing API operation by itself.

Safety and limitations
----------------------
- No game executable, graphics DLL, driver, registry value, or user setting
  is changed.
- No unsupported feature level is fabricated.
- No kernel driver or API proxy is installed.
- The standalone test uses the selected adapter and a temporary visible
  window. Close the window only after the test completes.
- DRED support depends on the installed D3D12 runtime/driver.
- A successful standalone presentation test does not guarantee Witcher 3
  compatibility or playable performance on Intel UHD 610.
- Actual Intel UHD 610 + Witcher 3 5.01 runtime validation is required.
