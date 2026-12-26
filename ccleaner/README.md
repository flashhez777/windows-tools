# CCleaner Free installer

Installs the current official CCleaner Free release silently, verifies the downloaded installer's Authenticode signature, detects the installed executable, and creates a desktop shortcut for the current Windows user.

## Install

From the repository root, run:

    Install-CCleaner.bat

Or run PowerShell directly:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\ccleaner\Install-CCleaner.ps1

The script downloads from the official CCleaner download host, verifies a valid Authenticode signature from Piriform or Gen Digital, and runs the vendor-documented /S silent-install switch. UAC approval may be required because CCleaner normally installs under Program Files. Setup is silent after elevation is approved.

## Options

- -NoDesktopShortcut — install without creating the desktop shortcut.
- -KeepInstaller — retain setup in %TEMP%\Flash-CCleaner-Setup.
- -Locale 1051 — use Slovak locale (Windows LCID 1051). Other numeric Windows locale IDs are accepted.

Example:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\ccleaner\Install-CCleaner.ps1 -Locale 1051

## Safety and configuration

- Does not run cleaning automatically.
- Does not enable Registry Cleaner, scheduled cleaning, startup execution, or background tasks.
- Does not change browser profiles, saved passwords, personal files, Windows services, or system policies.
- Does not silently change CCleaner's in-app privacy, telemetry, update, or cleaning selections.
- CCleaner's documented command-line interface supports silent installation and application launch/cleaning switches, but does not document a supported way to configure every in-app preference externally. The installer preserves defaults/existing preferences instead of editing undocumented registry or configuration values.

After installation, open CCleaner from the desktop shortcut and review Options and Custom Clean before choosing a cleaning operation. The installer does not run /AUTO.

## Logging

    %TEMP%\Flash-CCleaner-Installer.log

A failed or invalid Authenticode signature check aborts installation. Review the log and Windows Security's certificate status before retrying.
