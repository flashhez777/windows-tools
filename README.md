# windows-tools

Useful tools and configuration utilities for Windows.

## Windows Update and Insider Experimental

FLASH Windows Update enables Windows Update, Microsoft Update, Store auto-updates, and public Windows Update scan routing for Quality, Feature, Driver and Other updates. It also enables the legacy Canary preview policy (successor track: Experimental / Experimental Future Platforms), optional diagnostic data, and automatic update installation.

- [Enable launcher](Enable-Windows-Update-Policies.bat)
- [Registry policy settings](Enable-Windows-Update-Policies.reg)
- [PowerShell policy and backup engine](WindowsUpdatePolicyEngine.ps1)
- [Restore launcher](Restore-Windows-Update-Policies.bat)
- [Package instructions, Insider enrollment, privacy and limitations](README-Windows-Update-Policies.md)

Run the BAT launcher as administrator. It backs up registry settings and skips domain-, Entra-, or WSUS-managed devices. Finish linking your eligible Microsoft account and selecting Experimental / Future Platforms in Windows Settings. Leaving Future Platforms may require a clean Windows installation.
