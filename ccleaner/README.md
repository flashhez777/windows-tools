# CCleaner Free install and daily automation

This folder contains a signed-installer-verified CCleaner installer and an optional daily cleaning task.

## 1. Install CCleaner

From the repository root, run:

    Install-CCleaner.bat

This is the all-in-one entry point: it downloads and verifies the official installer, installs CCleaner silently, then opens the one-time Custom Clean review and offers to register daily cleaning at 03:00.

Or run PowerShell directly:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\ccleaner\Install-CCleaner.ps1 -Locale 1051

The installer downloads the official setup package, verifies its Authenticode signature, and runs the vendor-documented silent installation switch. UAC approval may be required.

## 2. Automatic configuration and daily cleaning

To run only the scheduling/configuration phase again, use this from the repository root in an interactive PowerShell window:

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\ccleaner\Enable-CCleanerAutomation.ps1

The all-in-one installer launches this phase immediately after installation. CCleaner opens so you can set and save its Custom Clean checkboxes. It then requires you to type ENABLE before registering the daily task. Default schedule: **03:00 local Windows time**. Change it with -Time, for example -Time 04:30.

### Conservative Custom Clean profile

The vendor-supported /AUTO switch uses selections already saved in Custom Clean. Recommended profile:

- Enable Windows Temporary Files, retaining CCleaner's default 48-hour age rule.
- Enable Windows thumbnail cache.
- Browser cache is optional; enable only if you accept rebuilding cached web content.
- Leave cookies, saved passwords, autofill, browsing history, download history, Downloads, Recycle Bin, recent documents, memory dumps, and Windows logs disabled.
- Leave Registry Cleaner, startup execution, and secure deletion disabled.

Review the exact checkboxes shown by your installed CCleaner version before enabling the task. The script does not claim to change those checkboxes automatically.

## What is and is not automated

- CCleaner runs silently every day at 03:00 using its saved Custom Clean selections.
- The task runs as the current Windows user with limited privileges, only while that user is logged in.
- If the PC is off at 03:00, Task Scheduler is configured to start the missed task when possible after the PC becomes available; it does not wake the PC.
- Overlapping runs are ignored. A 30-minute execution limit is applied.
- The runner logs activity to %LOCALAPPDATA%\Flash\CCleanerAutomation\clean.log.
- Registry cleaning is not invoked by /AUTO; CCleaner documents no command-line switch for it.
- This automation does not enable paid-only CCleaner scheduling or silently modify all privacy, telemetry, update, browser, or application preferences.

Official CCleaner documentation confirms /AUTO runs silently with saved Custom Clean selections, exits afterward, and does not run Registry Cleaner. It also says exported INI files are for reference and changing them does not alter cleaning rules:
https://support.ccleaner.com/articles/en_US/Master_Article/command-line-parameters-for-ccleaner-for-windows

## Disable daily cleaning

    powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\ccleaner\Enable-CCleanerAutomation.ps1 -Disable

This removes the scheduled task. It does not uninstall CCleaner or delete its logs.

## Logs

- Installer: %TEMP%\Flash-CCleaner-Installer.log
- Automatic cleaning: %LOCALAPPDATA%\Flash\CCleanerAutomation\clean.log