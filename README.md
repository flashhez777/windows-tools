# windows-tools

Useful tools and configuration utilities for Windows.

## Windows Update

The FLASH Windows Update Policy Enabler configures automatic Windows updates, optional updates and controlled feature rollouts, Windows Update driver delivery, Microsoft Update, and Microsoft Store app updates.

- [Enable launcher](Enable-Windows-Update-Policies.bat)
- [Registry policy settings](Enable-Windows-Update-Policies.reg)
- [PowerShell policy and backup engine](WindowsUpdatePolicyEngine.ps1)
- [Restore launcher](Restore-Windows-Update-Policies.bat)
- [Package instructions and scope](README-Windows-Update-Policies.md)

Run the BAT launcher as administrator. It backs up registry settings and skips domain-, Entra-, or WSUS-managed devices. OEM desktop utilities still require their vendor updater unless distributed through Windows Update or Microsoft Store.
