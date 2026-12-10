# Flash Power Tuner — Ultimate Performance profile

This folder contains the distributable package as four Base64 text segments. GitHub's file API is text-oriented; the unpacker reconstructs the original `tar.xz` archive and checks its SHA-256 before extracting it.

## Download and extract on Windows

Download this folder (or clone the repository), then open PowerShell in this directory and run:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Unpack-FlashPowerTuner.ps1
```

The unpacker verifies the package and extracts the source to:

`.ExtractedFlash-Power-Tuner\`

Then open an elevated PowerShell in that extracted folder and run:

```powershell
.\Start-FlashPower.cmd
```

## Direct commands

```powershell
# Audit current plan, CPU topology and instantaneous clock/idle telemetry
.\FlashPower.ps1 -Action Analyze

# Apply the Ultimate Performance-derived profile, with processor idle states enabled
.\FlashPower.ps1 -Action Apply -Profile MaxPerformanceIdle

# Restore the original power plan
.\FlashPower.ps1 -Action Restore
```

The full package includes `FlashPower.ps1`, the detailed README, launcher, and four Python regression-test modules.

## Important clock note

A Task Manager reading of 1.00 GHz at idle does not by itself prove a power-plan fault. This profile requests aggressive boost and maximum performance preferences while leaving processor C-states enabled. Idle clocks can fall normally; hardware firmware, autonomous CPPC, workload, cooling, and electrical limits still govern actual frequency. The utility's Analyze report samples Windows processor-power telemetry, including current MHz, platform-reported MHz limit, and idle-state index.

This utility does not disable thermal/current/voltage safeguards or alter BIOS SMT/HTT settings. Validate clocks during a sustained real workload and monitor temperatures.
