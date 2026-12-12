# Enable Windows Update policies (FLASH)

This package enables supported Windows Update policy settings for Windows 10 and Windows 11 client devices. It is intended for personally managed PCs, not domain/Entra/WSUS-managed devices.

## Files

- **Enable-Windows-Update-Policies.bat** — recommended administrator launcher. Creates a registry backup, applies the policy file, configures update-source routing on unmanaged PCs, registers Microsoft Update when possible, and requests an update scan.
- **Enable-Windows-Update-Policies.reg** — direct registry policy file. Direct import bypasses the BAT launcher's managed-device check and backup; use the BAT launcher for normal installation.
- **WindowsUpdatePolicyEngine.ps1** — helper used by the BAT launchers.
- **Restore-Windows-Update-Policies.bat** — restores a saved registry snapshot and, where appropriate, reverses Microsoft Update service registration.

## What it enables

- Automatic Windows Update download and scheduled installation (daily at 03:00).
- Driver updates offered by Windows Update.
- Optional updates and controlled feature rollouts (CFRs).
- Microsoft Update for supported Microsoft products such as Office and Visual Studio.
- Microsoft Store application auto-updates.
- Windows Update internet access and the Windows Update user interface.
- Windows device metadata retrieval and legacy Windows Update driver-search behavior.
- Servicing features delivered through monthly quality updates.

The package removes locally configured feature/quality deferrals, pause markers, and target-release pins so the device can receive current applicable releases.

## Safety and scope

- Microsoft's compatibility safeguard holds remain enabled. The package does not set DisableWUfBSafeguards.
- It does not enroll the device in Windows Insider Preview.
- It does not force downloads over metered connections.
- It does not set service startup types or disable Windows services.
- It does not configure deadline-based forced restarts. Automatic update behavior remains subject to Windows servicing and restart policies.
- If a domain join, Entra ID join, or WSUS server configuration is detected, the launcher exits without changing anything. Apply update policy changes through the organization management system on managed PCs.
- The launcher backs up the affected registry keys under %ProgramData%\FLASH\WindowsUpdatePolicy\Backups before applying changes.
- Restore with Restore-Windows-Update-Policies.bat and select the snapshot to restore. Restoring replaces the affected registry subtrees with the selected snapshot.
- Standard Windows 10 22H2 support ended on October 14, 2025. This tool cannot bypass the Windows lifecycle; post-support update availability depends on qualifying Extended Security Updates enrollment or the edition's separate LTSC lifecycle.

## OEM applications and firmware

Windows Update can deliver OEM drivers and firmware only when the hardware manufacturer publishes those packages to Microsoft's update catalog for the device. Microsoft Store auto-updates can update OEM utilities distributed through the Store. Traditional desktop OEM utilities (for example, vendor support/management suites) are not universally installable or updateable through Windows Update policy; use the relevant manufacturer's updater for those applications and firmware that the manufacturer does not publish to Windows Update.

## Run

1. Extract the package.
2. Right-click Enable-Windows-Update-Policies.bat and choose Run as administrator (the script also requests elevation).
3. Review the backup path printed when it completes.
4. Open Settings > Windows Update to review available updates.

For rollback, run Restore-Windows-Update-Policies.bat as administrator.

## Official Microsoft references

- [Configure Windows Update client policies](https://learn.microsoft.com/windows/deployment/update/waas-configure-wufb)
- [Manage additional Windows Update settings](https://learn.microsoft.com/windows/deployment/update/waas-wu-settings)
- [Update Policy CSP](https://learn.microsoft.com/windows/client-management/mdm/policy-csp-update)
- [ApplicationManagement Policy CSP — Microsoft Store app updates](https://learn.microsoft.com/windows/client-management/mdm/policy-csp-applicationmanagement)
- [Windows 10 end of support](https://support.microsoft.com/windows/windows-10-support-has-ended-on-october-14-2025)
