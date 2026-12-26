# Flash Hosts – Maximum Privacy & Telemetry Blocking

Flash Hosts builds and installs a Windows HOSTS file from maintained third-party blocklists.

## Quick install — no repository download

Download just these two files into the same folder:

- [Install-Flash-Hosts.bat](Install-Flash-Hosts.bat)
- [Install-Flash-Hosts.ps1](Install-Flash-Hosts.ps1)

Run \`Install-Flash-Hosts.bat\` as administrator. The BAT can also fetch only the PowerShell engine from the official raw GitHub file URL when it is missing. **Do not download or clone the full repository.**

If `config/sources.json` is not beside the PS1, the engine downloads only that one raw JSON manifest into a uniquely named `%TEMP%` directory, validates it, merges its feeds with embedded defaults (deduplicating by URL), then deletes the temporary directory. The resolved merged manifest is saved under `%ProgramData%` for scheduled updates. No full repository download is required.

## Files

- \`Install-Flash-Hosts.bat\` — small bootstrap launcher; fetches only the engine if missing and requests elevation.
- \`Install-Flash-Hosts.ps1\` — self-contained install/update/restore engine.
- \`Update-Flash-Hosts.bat\` — manual refresh.
- \`Restore-Original-Hosts.bat\` — restore newest backup and remove scheduled updates.
- \`config/sources.json\` — editable source manifest (optional at runtime).

## Sources

The default profile uses:
- HaGeZi Ultimate (required)
- StevenBlack Unified (required)
- HaGeZi Threat Intelligence Feeds (optional)
- WindowsSpyBlocker Spy (optional)

Each feed is fetched directly from its upstream raw HTTPS URL. The installer does not clone or download any source repository. It validates response size and parsed domain counts, deduplicates entries, and aborts before changing HOSTS if required feeds fail or the combined result is below the safety threshold.

## What installation changes

- Backs up the original HOSTS file once and retains that baseline.
- Preserves non-managed existing HOSTS lines.
- Replaces only the Flash-managed block on updates.
- Flushes the DNS client cache and verifies the installed block count.
- Registers a weekly update task (Sunday 04:15, SYSTEM) on initial installation.

The scheduled task stores its own engine and resolved source manifest under \`%ProgramData%\Flash\Hosts\Engine\`; it does not depend on the original Downloads folder or repository checkout.

## Restore

Run \`Restore-Original-Hosts.bat\` as administrator. It restores the newest original baseline and removes the weekly update task. Backups are retained.

## Important behavior

This is an aggressive HOSTS profile. It can break Microsoft services, Store/Xbox, games, sign-in, updates, and application functionality. If something stops working, restore the original HOSTS file. HOSTS filtering cannot block first-party or same-domain telemetry and can be bypassed by applications using their own encrypted DNS/resolvers.

## Logs

\`%ProgramData%\Flash\Hosts\Flash-Hosts.log\`

## Sources and licenses

- [HaGeZi DNS blocklists](https://github.com/hagezi/dns-blocklists)
- [StevenBlack hosts](https://github.com/StevenBlack/hosts)
- [WindowsSpyBlocker](https://github.com/crazy-max/WindowsSpyBlocker)
