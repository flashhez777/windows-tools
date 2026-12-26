[CmdletBinding()]
param([ValidateSet('Install','Update','Restore')][string]$Mode='Install',[switch]$NoSchedule)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
$Version='1.0.0';$BaseDir=Join-Path $env:ProgramData 'Flash\Hosts';$BackupDir=Join-Path $BaseDir 'Backups';$LogPath=Join-Path $BaseDir 'Flash-Hosts.log'
$HostsPath=Join-Path $env:SystemRoot 'System32\drivers\etc\hosts';$StartMarker='# >>> FLASH HOSTS MANAGED BLOCK START >>>';$EndMarker='# <<< FLASH HOSTS MANAGED BLOCK END <<<'
$TaskName='Flash Hosts - Weekly Update';$ConfigPath=Join-Path $PSScriptRoot 'config\sources.json'
$script:ActiveConfig=$null
$script:DefaultConfig=[pscustomobject]@{sources=@(
 [pscustomobject]@{name='HaGeZi Ultimate';url='https://raw.githubusercontent.com/hagezi/dns-blocklists/main/hosts/ultimate.txt';minimumDomains=10000;required=$true},
 [pscustomobject]@{name='HaGeZi Threat Intelligence Feeds';url='https://raw.githubusercontent.com/hagezi/dns-blocklists/main/hosts/tif.txt';minimumDomains=100;required=$false},
 [pscustomobject]@{name='StevenBlack Unified';url='https://raw.githubusercontent.com/StevenBlack/hosts/master/hosts';minimumDomains=50000;required=$true},
 [pscustomobject]@{name='WindowsSpyBlocker Spy';url='https://raw.githubusercontent.com/crazy-max/WindowsSpyBlocker/master/data/hosts/spy.txt';minimumDomains=50;required=$false}
)}
function Log([string]$m,[string]$level='INFO'){$line='{0} [{1}] {2}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'),$level,$m;Write-Host $line;try{New-Item -ItemType Directory -Path $BaseDir -Force|Out-Null;Add-Content -LiteralPath $LogPath -Value $line -Encoding UTF8}catch{}}
function Admin{$p=[Security.Principal.WindowsPrincipal]::new([Security.Principal.WindowsIdentity]::GetCurrent());if(-not $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)){throw 'Administrator rights are required.'}}
function DomainFromLine([string]$line){
 $s=$line.Trim();if(-not $s -or $s.StartsWith('#') -or $s.StartsWith('!')){return $null};$s=($s -split '\s+#',2)[0].Trim()
 if($s -match '^(0\.0\.0\.0|127\.0\.0\.1|::1|::|0:0:0:0:0:0:0:1)\s+(.+)$'){foreach($t in ($Matches[2] -split '\s+')){if($t -match '^[A-Za-z0-9][A-Za-z0-9.-]*[A-Za-z0-9]$' -or $t -match '^[A-Za-z0-9]$'){return $t.ToLowerInvariant().TrimEnd('.')}};return $null}
 if($s -match '^[A-Za-z0-9][A-Za-z0-9.-]*[A-Za-z0-9]$' -or $s -match '^[A-Za-z0-9]$'){return $s.ToLowerInvariant().TrimEnd('.')};return $null
}
function ValidDomain([string]$d){
 if(-not $d -or $d.Length -gt 253 -or -not $d.Contains('.') -or $d -match '(^|\.)localhost$|(^|\.)local$|(^|\.)invalid$|(^|\.)test$|^\d{1,3}(\.\d{1,3}){3}$|\.{2}'){return $false}
 foreach($label in $d.Split('.')){if($label.Length -lt 1 -or $label.Length -gt 63 -or $label -notmatch '^[a-z0-9](?:[a-z0-9-]*[a-z0-9])?$'){return $false}};return $true
}
function FetchDomains($source){
 Log "Downloading $($source.name)";$r=Invoke-WebRequest -Uri $source.url -UseBasicParsing -TimeoutSec 90 -MaximumRedirection 5 -Headers @{'User-Agent'='FlashHosts/1.0'}
 if($r.StatusCode -ne 200){throw "HTTP $($r.StatusCode) from $($source.name)"};$body=[string]$r.Content
 if($body.Length -lt 1000 -or $body -match '(?i)^\s*(404: Not Found|Bad Gateway|Access denied)'){throw "Invalid or empty response from $($source.name)"}
 $set=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
 foreach($line in ($body -split '[\r\n]+')){$d=DomainFromLine $line;if($d -and (ValidDomain $d)){[void]$set.Add($d)}}
 if($set.Count -lt [int]$source.minimumDomains){throw "Validation failed for $($source.name): $($set.Count) domains; minimum $($source.minimumDomains)."}
 Log "$($source.name): $($set.Count) unique domains accepted";return ,$set
}
function CustomLines([string[]]$lines){$o=[Collections.Generic.List[string]]::new();$inside=$false;foreach($line in $lines){if($line -eq $StartMarker){$inside=$true;continue};if($line -eq $EndMarker){$inside=$false;continue};if(-not $inside){$o.Add($line)}};return ,$o}
function AddUpdateTask{
 $engineDir=Join-Path $BaseDir 'Engine';$engineConfig=Join-Path $engineDir 'config';New-Item -ItemType Directory -Path $engineConfig -Force|Out-Null
 $script=Join-Path $engineDir 'Install-Flash-Hosts.ps1';Copy-Item -LiteralPath $PSCommandPath -Destination $script -Force
 if(-not $script:ActiveConfig){throw 'Internal error: source configuration was not initialized before registering updates.'}
 $script:ActiveConfig | ConvertTo-Json -Depth 8 | Set-Content -LiteralPath (Join-Path $engineConfig 'sources.json') -Encoding UTF8
 $action=New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -Argument ('-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "'+$script+'" -Mode Update -NoSchedule')
 $trigger=New-ScheduledTaskTrigger -Weekly -DaysOfWeek Sunday -At '4:15AM';$principal=New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
 $settings=New-ScheduledTaskSettingsSet -StartWhenAvailable -ExecutionTimeLimit (New-TimeSpan -Minutes 30) -MultipleInstances IgnoreNew
 Register-ScheduledTask -TaskName $TaskName -Action $action -Trigger $trigger -Principal $principal -Settings $settings -Description 'Weekly Flash Hosts blocklist refresh.' -Force|Out-Null;Log 'Weekly update task registered: Sunday 04:15.'
}
function InitializeSourceConfig{
 $remoteConfigUrl='https://raw.githubusercontent.com/flashhez777/windows-tools/main/hosts/config/sources.json'
 $downloadedConfig=$null;$tempRoot=$null
 try{
  if(Test-Path -LiteralPath $ConfigPath -PathType Leaf){
   try{$downloadedConfig=Get-Content -LiteralPath $ConfigPath -Raw -Encoding UTF8|ConvertFrom-Json -ErrorAction Stop;Log "Loaded local source config: $ConfigPath"}catch{throw "Local source config is invalid JSON: $ConfigPath. $($_.Exception.Message)"}
  }else{
   $tempRoot=Join-Path ([IO.Path]::GetTempPath()) ('FlashHosts-Config-'+[guid]::NewGuid().ToString('N'))
   New-Item -ItemType Directory -Path $tempRoot -Force|Out-Null
   $tempConfig=Join-Path $tempRoot 'sources.json'
   Log 'Local config/sources.json is missing; downloading the official source config to a temporary directory.' 'WARN'
   try{
    [Net.ServicePointManager]::SecurityProtocol=[Net.SecurityProtocolType]::Tls12
    Invoke-WebRequest -Uri $remoteConfigUrl -OutFile $tempConfig -UseBasicParsing -TimeoutSec 45 -MaximumRedirection 5 -Headers @{'User-Agent'='FlashHosts/1.0'}
    if(-not(Test-Path -LiteralPath $tempConfig -PathType Leaf) -or (Get-Item -LiteralPath $tempConfig).Length -lt 20){throw 'Downloaded source config is empty or missing.'}
    $downloadedConfig=Get-Content -LiteralPath $tempConfig -Raw -Encoding UTF8|ConvertFrom-Json -ErrorAction Stop
    Log 'Downloaded and parsed the official source config.'
   }catch{throw "Unable to download or parse source config from $remoteConfigUrl. $($_.Exception.Message)"}
  }
  if(-not $downloadedConfig.sources -or @($downloadedConfig.sources).Count -lt 1){throw 'Downloaded/local source config contains no sources.'}
  $merged=[Collections.Generic.List[object]]::new()
  $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach($source in (@($downloadedConfig.sources)+@($script:DefaultConfig.sources))){
   if(-not $source.name -or -not $source.url -or $source.url -notmatch '^https://'){throw 'A source entry is missing a name or valid HTTPS URL.'}
   $minimum=0;if(-not [int]::TryParse([string]$source.minimumDomains,[ref]$minimum) -or $minimum -lt 1){throw "Invalid minimumDomains for source '$($source.name)'."}
   if($seen.Add([string]$source.url)){
    $merged.Add([pscustomobject]@{name=[string]$source.name;url=[string]$source.url;minimumDomains=$minimum;required=($source.required -eq $true)})
   }
  }
  if($merged.Count -lt 1){throw 'Source configuration merge produced no usable sources.'}
  Log "Source configuration merged: $($merged.Count) unique feeds."
  return [pscustomobject]@{sources=@($merged.ToArray())}
 }finally{
  if($tempRoot -and (Test-Path -LiteralPath $tempRoot)){Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue;Log 'Temporary source-config download cleaned up.'}
 }
}
function InstallLists{
 if(-not(Test-Path $HostsPath)){throw "HOSTS file not found: $HostsPath"}
 $cfg=InitializeSourceConfig
 $script:ActiveConfig=$cfg
 $all=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase);$stats=[Collections.Generic.List[string]]::new()
 foreach($source in $cfg.sources){try{$ds=FetchDomains $source;foreach($d in $ds){[void]$all.Add($d)};$stats.Add("$($source.name)=$($ds.Count)")}catch{if($source.required -eq $true){throw};Log "Optional source skipped: $($source.name): $($_.Exception.Message)" 'WARN'}}
 if($all.Count -lt 50000){throw "Safety stop: only $($all.Count) domains merged."}
 $old=[IO.File]::ReadAllLines($HostsPath);$custom=CustomLines $old;$customSet=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
 foreach($line in $custom){$d=DomainFromLine $line;if($d){[void]$customSet.Add($d)}}
 $blocked=[Collections.Generic.List[string]]::new();$conflicts=0;foreach($d in $all){if($customSet.Contains($d)){$conflicts++}else{$blocked.Add($d)}}
 if($blocked.Count -lt 50000){throw 'Safety stop: too few effective domains after preserving custom HOSTS mappings.'}
 New-Item -ItemType Directory -Path $BackupDir -Force|Out-Null
 $baseline=Get-ChildItem $BackupDir -Filter 'hosts-original-*.bak' -File -ErrorAction SilentlyContinue|Sort-Object LastWriteTime -Descending|Select-Object -First 1
 if(-not $baseline){$backup=Join-Path $BackupDir ('hosts-original-'+(Get-Date -Format 'yyyyMMdd-HHmmss')+'.bak');Copy-Item $HostsPath $backup -Force;Log "Original HOSTS baseline saved: $backup"}else{$backup=$baseline.FullName;Log "Original HOSTS baseline retained: $($baseline.FullName)"}
 $lines=[Collections.Generic.List[string]]::new();foreach($line in $custom){$lines.Add($line)};if($lines.Count -gt 0 -and $lines[$lines.Count-1] -ne ''){$lines.Add('')}
 $lines.Add('# Flash Hosts generated section');$lines.Add("# Version: $Version");$lines.Add("# Updated: $(Get-Date -Format 'yyyy-MM-dd HH:mm:ss')");$lines.Add("# Sources: $($stats -join '; ')");$lines.Add("# Blocked domains: $($blocked.Count)");$lines.Add("# Existing custom mappings preserved on collision: $conflicts");$lines.Add($StartMarker)
 foreach($d in ($blocked|Sort-Object -Unique)){$lines.Add("0.0.0.0 $d")};$lines.Add($EndMarker)
 $tmp=Join-Path (Split-Path $HostsPath -Parent) ('hosts.flash-'+[guid]::NewGuid().ToString('N')+'.tmp')
 try{[IO.File]::WriteAllLines($tmp,$lines,[Text.UTF8Encoding]::new($false));[IO.File]::Replace($tmp,$HostsPath,$null)}finally{if(Test-Path $tmp){Remove-Item $tmp -Force -ErrorAction SilentlyContinue}}
 Clear-DnsClientCache;$check=[IO.File]::ReadAllText($HostsPath);if(-not $check.Contains($StartMarker) -or -not $check.Contains($EndMarker)){throw 'Verification failed: managed markers missing.'}
 $n=([regex]::Matches($check,'(?m)^0\.0\.0\.0\s+')).Count;if($n -lt 50000){throw "Verification failed: only $n block entries."}
 Log "SUCCESS: $n HOSTS block entries verified. Backup: $backup";Log "Preserved custom mapping collisions: $conflicts" 'WARN';Log 'DNS cache flushed.'
 if($Mode -eq 'Install' -and -not $NoSchedule){AddUpdateTask}
}
function Restore{
 $b=Get-ChildItem $BackupDir -Filter 'hosts-original-*.bak' -File -ErrorAction SilentlyContinue|Sort-Object LastWriteTime -Descending|Select-Object -First 1;if(-not $b){throw "No backup found under $BackupDir"}
 $tmp=Join-Path (Split-Path $HostsPath -Parent) ('hosts.restore-'+[guid]::NewGuid().ToString('N')+'.tmp');Copy-Item $b.FullName $tmp -Force
 try{[IO.File]::Replace($tmp,$HostsPath,$null)}finally{if(Test-Path $tmp){Remove-Item $tmp -Force -ErrorAction SilentlyContinue}}
 Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false -ErrorAction SilentlyContinue;Clear-DnsClientCache;Log "Restored from $($b.FullName); weekly task removed."
}
try{Admin;New-Item -ItemType Directory -Path $BaseDir -Force|Out-Null;Log "Flash Hosts v$Version starting; mode=$Mode";if($Mode -eq 'Restore'){Restore}else{InstallLists};Log 'Operation completed.';exit 0}catch{Log $_.Exception.Message 'ERROR';exit 1}