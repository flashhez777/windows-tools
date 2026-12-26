Flash UHD Black-Screen Test Mod — experimental
================================================

Target: The Witcher 3: Wild Hunt — Remastered 5.01, Windows, Intel UHD.
Initial hardware target: Intel UHD 610.

This is a reversible launcher-level test package, not a rendering hook or a
proven black-screen fix. It adds two launchers under:
    <game root>\FlashUHD-RenderFix\

DX12 Intel GPU-selection test
-----------------------------
Run Flash-UHD-Run-DX12-Intel.cmd. It starts:
    bin\x64_dx12\witcher3.exe -useGpuByVendorId=8086

8086 is Intel's PCI vendor ID. This argument is experimental. Community
reports document the override for other GPU vendors, but there is not yet
verified evidence that it fixes Intel UHD 610 on game build 5.01. CDPR's
5.01 patch notes independently confirm a fix for cases where the game
selected the wrong GPU.

DX11 control test
-----------------
Run Flash-UHD-Run-DX11.cmd. It starts bin\x64\witcher3.exe directly and
bypasses REDlauncher. This establishes whether the DX11 renderer displays.

Test order
----------
1. Run the DX12 Intel test first.
2. If the screen remains black, close the game and run the DX11 comparison.
3. Record whether the menu is visible and whether audio/input still work.
4. Send Flash-UHD-DX12-Intel.log and Flash-UHD-DX11.log from this folder.

Install
-------
From PowerShell:
    $u = "$env:TEMP\Install-Flash-UHD-BlackScreen-Test.ps1"
    Invoke-WebRequest "https://raw.githubusercontent.com/flashhez777/windows-tools/main/witcher3/FlashUHD-RenderFix/Install-UHD-BlackScreen-Test.ps1" -OutFile $u
    powershell.exe -NoProfile -ExecutionPolicy Bypass -File $u

The installer asks for the game root or full witcher3.exe path. It accepts
executables under bin\x64 and bin\x64_dx12. Use -Force to replace existing
launchers; prior files are backed up with a timestamp.

Safety
------
- No proxy/injection DLLs are installed.
- No game executable, dxgi.dll, d3d12.dll or dinput8.dll is replaced.
- No launcher-configuration.json, user.settings or dx12user.settings is edited.
- No registry, driver, GPU control-panel, power or save data is changed.
- Only the two launcher .cmd files are installed in FlashUHD-RenderFix.

Scope
-----
This tests two hypotheses: an explicit Intel adapter selection may avoid a
wrong-adapter initialization path; direct DX11 provides a renderer control.
Neither is confirmed on Intel UHD 610. If both remain black, the next step
is game-process DXGI/D3D12 instrumentation, not blind DLL replacement.
Compatibility is scoped to Remastered 5.01 until tested.
