# FLASH - Windows Update and Insider Experimental Enabler

This package configures Windows Update on a personally managed Windows 11 PC and requests the earliest Windows Insider preview track descended from Canary. It is not intended for domain-, Entra-, WSUS-, Intune-, or other organization-managed PCs.

## What it configures

- Automatic Windows Update downloads and scheduled installation (daily at 03:00).
- Microsoft's update service for supported Microsoft products, including eligible Office products.
- Public Windows Update as the scan source for all four update classes: Quality, Feature, Driver, and Other.
- Driver updates offered by Windows Update, including OEM drivers/firmware only when the hardware maker publishes them to Microsoft's catalog for that device.
- Microsoft Store application auto-updates.
- Optional updates and monthly servicing feature enablement.
- Windows Insider preview policy: `ManagePreviewBuildsPolicyValue=2` and `BranchReadinessLevel=128` (the legacy Canary selector).
- Optional diagnostic data (`AllowTelemetry=3`), which is required for Insider Preview eligibility.
- "Get the latest updates as soon as they're available" preference where supported.

## Important: Canary is now Experimental

Microsoft transitioned the former Canary channel into the **Experimental** channel in April 2026. Former Canary 29500-series devices moved to **Experimental (Future Platforms)**; former Canary 28000-series devices moved to Experimental (26H1). The package writes the documented legacy Canary CSP value `128` as the preview-channel policy selector. Current Windows Insider naming and enrollment are managed in Settings, so the registry value alone does not enroll the Microsoft account or guarantee that the current Insider UI will offer the desired Future Platforms option.

After running the BAT launcher:

1. Open Settings > Windows Update > Windows Insider Program.
2. Select **Get started**, sign in with the Microsoft account enrolled in the Windows Insider Program, and accept the program terms.
3. Choose **Experimental** and, where offered, select **Future Platforms** under the advanced/version choices to follow the earliest platform builds.
4. Return to Settings > Windows Update and select **Check for updates**.

Keep feature-update deferral at zero. The package removes local deferrals, pause markers, and target-release pins.

## Risks and limitations

- Experimental / Future Platforms builds are pre-release software, can be unstable, and may contain bugs, breaking changes, unfinished features, or features that never ship.
- Microsoft documents that leaving Experimental (Future Platforms) for a different Windows core version can require a clean Windows 11 installation. Back up files and recovery keys before enrolling.
- Optional diagnostic data is enabled to meet Insider Preview requirements. This sends additional device diagnostic information to Microsoft; review Windows diagnostic-data privacy controls before proceeding.
- Windows Insider enrollment also requires a supported, activated Windows edition, a linked and eligible Microsoft account, and acceptance of the Insider Program terms. Some enterprise Insider scenarios have separate Entra/Intune requirements.
- The tool does not disable Microsoft's compatibility safeguard holds.
- It does not enroll Windows Insider by itself, create an account, accept terms, or force the selected track through a Microsoft account.
- If domain join, Entra ID join, or WSUS configuration is detected, the launcher exits without modifying the device. Managed PCs must be configured by their administrator.
- It does not set fixed update server URLs. Microsoft chooses the appropriate Windows Update endpoints and CDN servers dynamically. The tool selects the public Windows Update service for all four update classes; it cannot force Windows to contact every server on the Internet.
- Microsoft Update and Microsoft Store are separate update services. Traditional desktop OEM utilities and OEM firmware tools still need their vendor updater unless the OEM publishes the relevant payload to Microsoft Update/Store.
- The tool does not force downloads on metered networks, disable services, or configure deadline-based forced restarts.

## Backups and rollback

Before applying changes, the PowerShell engine exports the affected registry trees to:

`%ProgramData%\FLASH\WindowsUpdatePolicy\Backups`

Run **Restore-Windows-Update-Policies.bat** as administrator to select and restore a saved snapshot. This restores registry state and, where appropriate, reverses Microsoft Update registration. It does not uninstall an Insider build or return the OS to a previous channel/build.

## Files

- `Enable-Windows-Update-Policies.bat` — administrator launcher.
- `Enable-Windows-Update-Policies.reg` — direct policy import; unlike the BAT, this bypasses managed-device detection and backup.
- `WindowsUpdatePolicyEngine.ps1` — configuration, source selection, logging, backup and scan engine.
- `Restore-Windows-Update-Policies.bat` — registry rollback launcher.

## Microsoft references

- [Manage Insider Preview builds for your organization](https://learn.microsoft.com/en-us/windows-insider/business/manage-builds)
- [Windows Insider Flight Hub](https://learn.microsoft.com/en-us/windows-insider/flight-hub/)
- [Update Policy CSP - BranchReadinessLevel and Canary value 128](https://learn.microsoft.com/en-us/windows/client-management/mdm/policy-csp-Update)
- [Get started with the Windows Insider Program](https://learn.microsoft.com/en-us/windows-insider/get-started)
- [Configure Windows Update client policies](https://learn.microsoft.com/en-us/windows/deployment/update/waas-configure-wufb)
- [Windows Update scan-source policy details](https://learn.microsoft.com/en-us/intune/configmgr/sum/deploy-use/integrate-windows-update-client-policies)
- [Windows 10 end of support](https://support.microsoft.com/windows/windows-10-support-has-ended-on-october-14-2025)
