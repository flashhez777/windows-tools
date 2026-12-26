# Flash Helium Browser Installer

Silent installer and conservative privacy/performance configuration for official Helium on Windows 10/11.

## Install
1. Keep \`Install-Helium.bat\` and \`Install-Helium.ps1\` together.
2. Run \`Install-Helium.bat\`.
3. The script selects the latest official Windows release for native x64/ARM64, requires the release API's SHA-256 asset digest, verifies the digest and Authenticode signature, and installs silently for the current user.
4. It applies per-user Helium policies, prunes unused locale .pak files (retaining en-US and the Windows UI language), and creates a desktop shortcut.
5. Log: \`%TEMP%\Flash-Helium-Installer.log\`.

The browser is not launched. The script does not change the default browser, delete profiles, modify other browsers, or disable Windows security features.

## Policies
Registry path: \`HKCU\Software\Policies\Helium\`

| Policy | Value | Purpose |
|---|---:|---|
| MetricsReportingEnabled | 0 | Disable browser metrics reporting. |
| UserFeedbackAllowed | 0 | Disable user feedback reporting. |
| BackgroundModeEnabled | 0 | Prevent background browser operation after windows close. |

Helium already removes/disables multiple Google features and telemetry components upstream. This policy set is additional enforcement, not a claim that every network request is telemetry. Ordinary browsing and user-enabled services still require network access.

## Performance choices
No experimental GPU, renderer, timer, or process-priority flags are forced. Chromium defaults are generally the safest baseline; forced flags can regress stability/performance on specific hardware. Sandboxing, certificate validation, security features, and GPU components are retained.

## Options
\`\`\`powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-Helium.ps1 -SkipLocaleCleanup
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Install-Helium.ps1 -SkipPolicies -NoDesktopShortcut
\`\`\`
- \`-SkipLocaleCleanup\`: keep all language resources.
- \`-SkipPolicies\`: skip policy writes.
- \`-NoDesktopShortcut\`: do not create a shortcut.
- \`-AllowUnverifiedDownload\`: explicit override if release digest or Authenticode verification is unavailable; not recommended.

## Failure behavior
The installer fails closed on missing release metadata, digest mismatch, or invalid Authenticode signature unless the explicit override is supplied. Inspect the log before retrying.

## Sources
- [Helium project](https://github.com/imputnet/helium)
- [Official Windows releases](https://github.com/imputnet/helium-windows/releases)
- [Helium Windows packaging](https://github.com/imputnet/helium-windows)
- [Helium's Windows policy-key fix](https://github.com/imputnet/helium-windows/issues/136)
