# Flash Hosts – Maximum Privacy & Telemetry Blocking

Flash Hosts builds and installs a Windows HOSTS file from maintained third-party domain blocklists. The **maximum** profile combines HaGeZi Multi Ultimate, HaGeZi TIF threat intelligence, StevenBlack Unified Hosts, and WindowsSpyBlocker telemetry domains.

## Files
- `Install-Flash-Hosts.bat` — elevated installer.
- `Install-Flash-Hosts.ps1` — PowerShell engine.
- `Update-Flash-Hosts.bat` — manual refresh.
- `Restore-Original-Hosts.bat` — restore newest backup and remove scheduled updates.
- `config/sources.json` — source URLs and validation thresholds.

## Install
1. Download the complete `hosts` directory, preserving folder structure.
2. Run `Install-Flash-Hosts.bat` as administrator.
3. Review `%ProgramData%\Flash\Hosts\Flash-Hosts.log`.

The installer creates a timestamped backup in `%ProgramData%\Flash\Hosts\Backups`, preserves pre-existing non-managed HOSTS lines, replaces only its marked section on subsequent updates, flushes DNS, and verifies the result. A required-source failure or unexpectedly small merged list stops the write. Optional-source failures are logged.

## Automatic updates
Installation registers **Flash Hosts - Weekly Update**, running Sundays at 04:15 as SYSTEM. Updates validate and rebuild the lists before replacement. The task does not change DNS providers, browser settings, firewall rules, proxy settings, or Windows services.

## Restore
Run `Restore-Original-Hosts.bat` as administrator. It restores the newest timestamped backup and removes the scheduled task. Backups are retained.

## Maximum profile: scope and trade-offs
Blocks known advertising, tracking, analytics, telemetry, fingerprinting-related, malware, phishing, scam, and unwanted domains. HOSTS filtering cannot eliminate all telemetry or fingerprinting: first-party and same-domain tracking, IP-literal connections, encrypted DNS that bypasses the Windows resolver, and non-domain techniques can evade it. HaGeZi explicitly warns that its legacy HOSTS format is incomplete by design: it must enumerate subdomains individually and cannot reliably cover generic, dynamic, or newly created subdomains. The full modern DNS/adblock formats provide broader coverage but cannot be installed directly as a standard Windows HOSTS file. The TIF feed can also make the generated file substantially larger.

Aggressive lists can break Windows, Microsoft Store, Xbox, games, browser sign-in, updates, and third-party application features. If something breaks, restore the original HOSTS file before troubleshooting. The updater does not automatically whitelist domains or modify DNS-over-HTTPS.

## Data handling and source trust
Lists are downloaded over HTTPS at runtime. The updater validates HTTP responses, parses syntactically valid hostnames, rejects malformed/undersized sources, deduplicates entries, and logs per-source counts. It does not pin upstream commits or independently review each domain; upstream maintainers control list contents.

Sources:
- https://github.com/hagezi/dns-blocklists
- https://github.com/StevenBlack/hosts
- https://github.com/crazy-max/WindowsSpyBlocker

## Requirements and limits
- Windows 10/11, Windows PowerShell 5.1, administrator rights.
- Standard HOSTS file at `%SystemRoot%\System32\drivers\etc\hosts`.
- Uses 0.0.0.0 sinkhole entries; preserves existing non-managed lines.
- Does not configure DNS, install a service, install browser extensions, or protect other devices on the network.
- Publishing this code is not proof of runtime testing on the target PC. Test in a recoverable environment first.
