param([string[]]$Browsers=@('Chrome','Brave','Edge','Firefox','Opera'),[int]$Round=1,[int]$Target=5,[ValidateRange(1,12)][int[]]$Months=@(9,10,11,12))
$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$data=Join-Path $root 'CENMAudit'
Add-Type -AssemblyName System.Security
$result=Join-Path $root ('tests/results/standalone-comparison-r'+$Round+'-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($result)
$raw=[Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes((Join-Path $data 'login.dat')),$null,[Security.Cryptography.DataProtectionScope]::CurrentUser)
try{$user=[Text.Encoding]::UTF8.GetString($raw).Split([char[]]@("`n"),2)[0];$sha=[Security.Cryptography.SHA256]::Create();try{$accountKey=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($user.Trim().ToLowerInvariant()))).Replace('-','').Substring(0,32)}finally{$sha.Dispose()}}finally{[Array]::Clear($raw,0,$raw.Length);$user=$null}
$parts=@(foreach($month in $Months){$folder=Join-Path $data ('progress/'+$accountKey+'/sign/2020-'+$month.ToString('D2')+'-2020-'+$month.ToString('D2'));$report=Get-ChildItem $folder -Filter '*.csv'|Sort-Object LastWriteTimeUtc -Descending|Select-Object -First 1;$reportPath=if($report){$report.FullName}else{Join-Path $folder ([datetime]::UtcNow.ToString('yyyyMMddHHmmssfffffff')+'-'+[guid]::NewGuid().ToString('N')+'.csv')};@{Index=$month-1;FirstYear=2020;LastYear=2020;FirstMonth=$month;LastMonth=$month;ReportPath=$reportPath}})
$queue=[pscustomobject]@{FullName=(Join-Path $result 'queue.json')};$parts|ConvertTo-Json -Depth 5|Set-Content $queue.FullName -Encoding UTF8
$approval=Join-Path $data 'yts-pin-approval.dat'
$bytes=[Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($approval),$null,[Security.Cryptography.DataProtectionScope]::CurrentUser)
try{$pluginHash=[Text.Encoding]::UTF8.GetString($bytes)}finally{[Array]::Clear($bytes,0,$bytes.Length)}
$plugin='C:\Program Files (x86)\YTS.Plugin\YTS.Plugin.exe'
if((Get-FileHash $plugin).Hash -cne $pluginHash){throw 'Approved PIN plugin changed'}
foreach($browser in $Browsers){
 if($browser -notin @('Chrome','Brave','Edge','Firefox','Opera')){throw 'Unknown browser'}
 if(Get-Process CENMAudit* -ErrorAction SilentlyContinue){throw 'Audit must be stopped before a standalone comparison'}
 $trial=Join-Path $result $browser;$null=[IO.Directory]::CreateDirectory($trial)
 $log=Join-Path $trial 'worker.jsonl';[IO.File]::WriteAllText($log,'')
 $cancel=Join-Path $trial 'cancel.request'
 $info=[Diagnostics.ProcessStartInfo]::new()
 $info.FileName=Join-Path $env:WINDIR 'System32/WindowsPowerShell/v1.0/powershell.exe'
 $info.Arguments='-NoProfile -STA -ExecutionPolicy Bypass -File "'+(Join-Path $root 'legacy/cenm/CENMAudit.ps1')+'" -FromYear 2020 -ToYear 2020 -SignOnly -Resume -ImportLegacy -ControlChromeWindow -ReadCredentialFromStdin -ReportPath "'+$parts[0].ReportPath+'" -ResumeQueuePath "'+$queue.FullName+'"'
 $info.WorkingDirectory=$root;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
 $info.RedirectStandardInput=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
 $info.StandardOutputEncoding=[Text.Encoding]::UTF8;$info.StandardErrorEncoding=[Text.Encoding]::UTF8
 foreach($key in @($info.EnvironmentVariables.Keys)){if($key -match '^CENM_(MULTI_|PREFETCH_|PARALLEL_|SHARED_|SOURCE_|LANE_)'){$info.EnvironmentVariables.Remove($key)}}
 $info.EnvironmentVariables['CENM_AUDIT_DATA_DIR']=$data;$info.EnvironmentVariables['CENM_DATA_DIR']=$data
 $info.EnvironmentVariables['CENM_SINGLE_BROWSER_KIND']=$browser;$info.EnvironmentVariables['CENM_BROWSER_HEADLESS']='1'
 $info.EnvironmentVariables['CENM_RUN_LOG']=$log;$info.EnvironmentVariables['CENM_CANCEL_FILE']=$cancel
 $info.EnvironmentVariables['CENM_YTS_PIN_HASH']=$pluginHash
 $info.EnvironmentVariables.Remove('CENM_AUDIT_RETRY_FILE');$info.EnvironmentVariables.Remove('CENM_PIN_REQUEST_FILE')
 $process=[Diagnostics.Process]::new();$process.StartInfo=$info;$started=[datetime]::UtcNow
 $null=$process.Start();$stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
 $clear=$null;$pinBytes=$null
 try{
  $clear=[Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes((Join-Path $data 'login.dat')),$null,[Security.Cryptography.DataProtectionScope]::CurrentUser)
  $credential=[Text.Encoding]::UTF8.GetString($clear).Split([char[]]@("`n"),2)
  $pinBytes=[Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes((Join-Path $data 'token-pin.dat')),$null,[Security.Cryptography.DataProtectionScope]::CurrentUser)
  $process.StandardInput.WriteLine($credential[0]);$process.StandardInput.WriteLine($credential[1]);$process.StandardInput.WriteLine([Text.Encoding]::UTF8.GetString($pinBytes));$process.StandardInput.Close()
 }finally{if($clear){[Array]::Clear($clear,0,$clear.Length)};if($pinBytes){[Array]::Clear($pinBytes,0,$pinBytes.Length)};$credential=$null}
 Write-Output ('START '+$browser+' round '+$Round+' worker '+$process.Id)
 $samples=@();$deadline=$started.AddMinutes(4);$firstRead=$null;$reason='limit';$last=@();$until=[datetime]::UtcNow
 while(-not $process.HasExited){
  $last=@(Get-Content $log -Encoding UTF8|ForEach-Object {try{$_|ConvertFrom-Json}catch{}})
  $signs=@($last|Where-Object {$_.Event -eq 'AUDIT_SIGN_PHASES' -and $_.Data.Result -eq 'SIGNED'})
  if(-not $firstRead){$read=$last|Where-Object Event -eq 'AUDIT_READ_PHASES'|Select-Object -First 1;if($read){$firstRead=([datetimeoffset]$read.Time).UtcDateTime}}
  if($signs.Count -ge $Target){$reason='target';break}
  if(@($last|Where-Object Event -match 'STARTUP_RETRY|PASS_INCOMPLETE|READ_RECOVERY_FAILED').Count){$reason='fault';break}
  if([datetime]::UtcNow -ge $deadline){break}
  $snapshot=@(Get-CimInstance Win32_Process);$ids=[Collections.Generic.HashSet[int]]::new();$null=$ids.Add($process.Id)
  do{$changed=$false;foreach($p in $snapshot){if($ids.Contains([int]$p.ParentProcessId)-and $ids.Add([int]$p.ProcessId)){$changed=$true}}}while($changed)
  $private=0L;foreach($processId in $ids){try{$private+=(Get-Process -Id $processId -ErrorAction Stop).PrivateMemorySize64}catch{}}
  $samples+=@{Utc=[datetime]::UtcNow.ToString('o');PrivateMB=[math]::Round($private/1MB,1);Processes=$ids.Count}
  Start-Sleep -Seconds 2
 }
 $until=[datetime]::UtcNow
 if(-not $process.HasExited){
  $mutex=[Threading.Mutex]::new($false,'Local\CENMAudit-Viettel-Token');$owned=$false;$safeUntil=[datetime]::UtcNow.AddSeconds(70)
  try{while(-not $owned -and [datetime]::UtcNow -lt $safeUntil -and -not $process.HasExited){try{$owned=$mutex.WaitOne(200)}catch [Threading.AbandonedMutexException]{$owned=$true}};if(-not $owned -and -not $process.HasExited){throw 'Signing boundary unavailable; trial left running for observation'};[IO.File]::WriteAllText($cancel,'completed benchmark block')}
  finally{if($owned){$mutex.ReleaseMutex()};$mutex.Dispose()}
  if(-not $process.WaitForExit(90000)){throw 'Worker is still saving; next browser will not start'}
 }
 [IO.File]::WriteAllText((Join-Path $trial 'stdout.txt'),$stdout.GetAwaiter().GetResult(),[Text.UTF8Encoding]::new($true))
 [IO.File]::WriteAllText((Join-Path $trial 'stderr.txt'),$stderr.GetAwaiter().GetResult(),[Text.UTF8Encoding]::new($true))
 $last=@(Get-Content $log -Encoding UTF8|ForEach-Object {try{$_|ConvertFrom-Json}catch{}})
 $signs=@($last|Where-Object {$_.Event -eq 'AUDIT_SIGN_PHASES' -and $_.Data.Result -eq 'SIGNED'})
 $finished=if($signs.Count){([datetimeoffset]$signs[-1].Time).UtcDateTime}else{$until}
 $seconds=if($firstRead){($finished-$firstRead).TotalSeconds}else{0}
 $steady=@($samples|Where-Object {$firstRead -and [datetime]$_.Utc -ge $firstRead})
 $summary=@{Browser=$browser;Round=$Round;Target=$Target;Reason=$reason;WorkerPid=$process.Id;ConfirmedNewFiles=$signs.Count;StartedUtc=$started.ToString('o');FirstReadUtc=$firstRead;SigningSeconds=[math]::Round($seconds,1);StartupToFirstReadSeconds=if($firstRead){[math]::Round(($firstRead-$started).TotalSeconds,1)}else{$null};FilesPerMinute=if($seconds -gt 0){[math]::Round(60*$signs.Count/$seconds,2)}else{0};MeanPrivateMB=if($steady.Count){[math]::Round(($steady.PrivateMB|Measure-Object -Average).Average,1)}else{0};PeakPrivateMB=($samples.PrivateMB|Measure-Object -Maximum).Maximum;Faults=@($last|Where-Object Event -match 'READ_RETRY|STARTUP_RETRY|PASS_INCOMPLETE|SIGN_UNCONFIRMED|READ_RECOVERY_FAILED').Count;Phases=@($signs.Data)}
 $summary|ConvertTo-Json -Depth 8|Set-Content (Join-Path $trial 'summary.json') -Encoding UTF8
 $samples|ConvertTo-Json -Depth 5|Set-Content (Join-Path $trial 'memory.json') -Encoding UTF8
 Write-Output ('DONE '+$browser+' '+$signs.Count+' confirmed; '+$summary.FilesPerMinute+'/min; '+$summary.MeanPrivateMB+' MB; faults '+$summary.Faults+'; '+$reason)
 $process.Dispose()
}
Write-Output ('RESULT '+$result)
