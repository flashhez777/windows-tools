# windows-tools

Useful tools and configuration utilities for Windows.

## Flash Power Tuner

A reversible PowerShell utility for auditing and applying Windows power-plan profiles. The **MaxPerformanceIdle** profile is based on the built-in Ultimate Performance template, requests aggressive processor boost and maximum performance preferences on AC/DC, disables core parking and plan-driven device power saving where settings are exposed, and deliberately leaves processor idle/C-states enabled.

Package and installation instructions: [Flash Power Tuner](Flash-Power-Tuner/README.md).

The package uses four text-safe payload segments plus a SHA-256-verifying Windows unpacker. After cloning or downloading the folder, run `Unpack-FlashPowerTuner.ps1` from PowerShell to reconstruct and extract the original package.

**Clock behavior:** Windows can request aggressive boost, but a power plan cannot pin every processor core at maximum turbo regardless of workload or override autonomous CPU control, thermal/current/voltage safeguards, OEM firmware, or silicon limits. An instantaneous low clock at idle can be normal when C-states are enabled.
