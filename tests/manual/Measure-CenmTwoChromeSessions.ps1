param([int]$Seconds=900)
$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent;$data=Join-Path $root 'CENMAudit'
if(Get-Process CENMAudit* -ErrorAction SilentlyContinue){throw 'Another Audit is running'}
$result=Join-Path $root ('tests/results/two-chrome-sessions-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($result)
$planPath=Join-Path $data 'browser-plan.json';$backup=[IO.File]::ReadAllBytes($planPath)
$plan=@(@{Id='chrome-one';Enabled=$true;Headless=$true;Browser='Chrome';Role='Ký TC';Follow='';FromYear=2020;ToYear=2020;FirstMonth=9;LastMonth=9},@{Id='chrome-two';Enabled=$true;Headless=$true;Browser='Chrome';Role='Ký TC';Follow='';FromYear=2020;ToYear=2020;FirstMonth=10;LastMonth=10})
$plan|ConvertTo-Json -Depth 6|Set-Content $planPath -Encoding UTF8
$exe=Join-Path $data 'archive/Audit-before-1.10.2-20261213/CENMAudit-v1.10.1.exe'
if(-not (Test-Path $exe)){throw 'Archived controlled-trial coordinator missing'}
$info=[Diagnostics.ProcessStartInfo]::new();$info.FileName=$exe;$info.Arguments='--continue-saved-run';$info.UseShellExecute=$false;$info.WorkingDirectory=$root;$info.EnvironmentVariables['CENM_AUDIT_DATA_DIR']=$data
$app=[Diagnostics.Process]::Start($info);$run=$null;$samples=@();$workers=@();$started=[datetime]::UtcNow;$measurementStart=$null;$faults=@();$reason='duration';$baseline=0;$lastEvents=@()
Write-Output ('TRIAL Audit '+$app.Id+'; two Chrome profiles, 2020 months 09/10')
function Read-WorkerEvents {
 $events=@()
 foreach($workerId in $workers){$log=Get-ChildItem (Join-Path $data logs) -Filter '*.jsonl'|Where-Object {try{(Get-Content $_.FullName -TotalCount 1 -Encoding UTF8|ConvertFrom-Json).Data.Process -eq $workerId}catch{$false}}|Select-Object -First 1;if($log){$events+=@(Get-Content $log.FullName -Encoding UTF8|ForEach-Object {try{$_|ConvertFrom-Json}catch{}})}}
 return $events
}
try{
 $deadline=$started.AddMinutes(3)
 do{
  if($app.HasExited){throw 'Trial coordinator exited'}
  $run=Get-ChildItem (Join-Path $data MultiBrowser) -Directory|Where-Object {try{(Get-Content (Join-Path $_.FullName run.json) -Raw|ConvertFrom-Json).OwnerPid -eq $app.Id}catch{$false}}|Select-Object -First 1
  if($run){$workers=@(foreach($lane in @('chrome-one','chrome-two')){$stateFile=Get-ChildItem $run.FullName -Filter ($lane+'-source.json.s*.json')|Sort-Object Name -Descending|Select-Object -First 1;if($stateFile){(Get-Content $stateFile.FullName -Raw|ConvertFrom-Json).WorkerPid}})}
  if($workers.Count -eq 2){break}
  Start-Sleep -Seconds 1
 }while([datetime]::UtcNow -lt $deadline)
 if($workers.Count -ne 2){throw 'Two live Chrome sources did not become ready'}
 foreach($workerId in $workers){$null=Get-Process -Id $workerId -ErrorAction Stop}
 $measurementStart=[datetime]::UtcNow;$baseline=@(Read-WorkerEvents|Where-Object {$_.Event -eq 'AUDIT_SIGN_PHASES' -and $_.Data.Result -eq 'SIGNED'}).Count
 $deadline=$measurementStart.AddSeconds($Seconds);$nextUpdate=$measurementStart
 do{
  if($app.HasExited){$reason='coordinator-exit';break}
  $lastEvents=@(Read-WorkerEvents)
  $faults=@($lastEvents|Where-Object Event -match 'READ_RETRY|STARTUP_RETRY|PASS_INCOMPLETE|SIGN_UNCONFIRMED|READ_RECOVERY_FAILED')
  if($faults.Count){$reason='fault';break}
  $snapshot=@(Get-CimInstance Win32_Process);$ids=[Collections.Generic.HashSet[int]]::new();$null=$ids.Add($app.Id)
  do{$changed=$false;foreach($p in $snapshot){if($ids.Contains([int]$p.ParentProcessId)-and $ids.Add([int]$p.ProcessId)){$changed=$true}}}while($changed)
  $private=0L;foreach($processId in $ids){try{$private+=(Get-Process -Id $processId -ErrorAction Stop).PrivateMemorySize64}catch{}}
  $browserRoots=@($snapshot|Where-Object {$ids.Contains([int]$_.ProcessId) -and $_.Name -eq 'chrome.exe' -and $_.CommandLine -notmatch '--type='})
  $samples+=@{Utc=[datetime]::UtcNow.ToString('o');PrivateMB=[math]::Round($private/1MB,1);ChromeRoots=$browserRoots.Count}
  if([datetime]::UtcNow -ge $nextUpdate){$signed=@($lastEvents|Where-Object {$_.Event -eq 'AUDIT_SIGN_PHASES' -and $_.Data.Result -eq 'SIGNED'}).Count-$baseline;Write-Output ('LIVE '+[math]::Round(([datetime]::UtcNow-$measurementStart).TotalSeconds)+'s; '+$signed+' new TC; '+$browserRoots.Count+' Chrome roots; '+$samples[-1].PrivateMB+' MB');$nextUpdate=[datetime]::UtcNow.AddSeconds(50)}
  Start-Sleep -Seconds 3
 }while([datetime]::UtcNow -lt $deadline)
}catch{$reason='exception';$faults+=@(@{Event='TRIAL_EXCEPTION';Data=@{Error=$_.Exception.Message}});Write-Output $_.Exception.Message}
finally{
 $ended=[datetime]::UtcNow
 if($run -and $workers.Count -eq 2 -and -not $app.HasExited){
  $pauseStarted=[datetime]::UtcNow
  foreach($lane in @('chrome-one','chrome-two')){[IO.File]::WriteAllText((Join-Path $run.FullName ($lane+'.pause')),'finish trial at dossier boundary')}
  $pauseDeadline=[datetime]::UtcNow.AddSeconds(60)
  do{
   $safe=0
   foreach($workerId in $workers){
    $log=Get-ChildItem (Join-Path $data logs) -Filter '*.jsonl'|Where-Object {try{(Get-Content $_.FullName -TotalCount 1 -Encoding UTF8|ConvertFrom-Json).Data.Process -eq $workerId}catch{$false}}|Select-Object -First 1
    $tail=@(Get-Content $log.FullName -Tail 12 -Encoding UTF8|ForEach-Object {try{$_|ConvertFrom-Json}catch{}})
    if(@($tail|Where-Object {($_.Event -eq 'LANE_PAUSED' -and ([datetimeoffset]$_.Time).UtcDateTime -ge $pauseStarted) -or ($_.Event -eq 'AUDIT_RETRY_WAIT' -and $_.Data.Kind -eq 'manual')}).Count){$safe++}
   }
   if($safe -eq 2){break};Start-Sleep -Milliseconds 300
  }while([datetime]::UtcNow -lt $pauseDeadline)
 }
 if(-not $app.HasExited){& (Join-Path $PSScriptRoot 'Stop-CenmAuditForBenchmark.ps1') -AppName 'CENMAudit-v1.10.1'}
 if(-not $app.HasExited){throw 'Trial remains active; refusing to start another signer'}
 $lastEvents=@(Read-WorkerEvents)
 $signed=@($lastEvents|Where-Object {$_.Event -eq 'AUDIT_SIGN_PHASES' -and $_.Data.Result -eq 'SIGNED'}).Count-$baseline
 $elapsed=if($measurementStart){($ended-$measurementStart).TotalSeconds}else{($ended-$started).TotalSeconds}
 $summary=@{State=$reason;RequestedSeconds=$Seconds;ObservedSeconds=[math]::Round($elapsed,1);ConfirmedNewFiles=$signed;FilesPerMinute=if($elapsed -gt 0){[math]::Round(60*$signed/$elapsed,2)}else{0};MeanPrivateMB=if($samples.Count){[math]::Round(($samples.PrivateMB|Measure-Object -Average).Average,1)}else{0};PeakPrivateMB=($samples.PrivateMB|Measure-Object -Maximum).Maximum;Faults=$faults;Workers=$workers;TwoChromeProcesses=(@($samples|Where-Object ChromeRoots -eq 2).Count -gt 0);StartedUtc=$started.ToString('o');EndedUtc=$ended.ToString('o');Run=if($run){$run.Name}else{$null}}
 $summary|ConvertTo-Json -Depth 8|Set-Content (Join-Path $result summary.json) -Encoding UTF8
 $samples|ConvertTo-Json -Depth 5|Set-Content (Join-Path $result memory.json) -Encoding UTF8
 $lastEvents|ConvertTo-Json -Depth 8|Set-Content (Join-Path $result events.json) -Encoding UTF8
 [IO.File]::WriteAllBytes($planPath,$backup)
 $summary|ConvertTo-Json -Depth 8;Write-Output ('RESULT '+$result)
}
