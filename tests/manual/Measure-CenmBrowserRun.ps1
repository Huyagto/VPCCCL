param([Parameter(Mandatory)][string]$Label,[int]$Seconds=120,[int]$DashboardPid=20540)
$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$owner=Get-Process -Id $DashboardPid -ErrorAction Stop;$started=[datetime]::UtcNow
$result=Join-Path $root ('tests/results/browser-bench-'+$Label+'-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($result)
$samples=@();$until=$started.AddSeconds($Seconds)
do{
 $owner.Refresh();if($owner.HasExited){throw 'Measured dashboard exited'}
 $snapshot=@(Get-CimInstance Win32_Process);$ids=[Collections.Generic.HashSet[int]]::new();$null=$ids.Add($DashboardPid)
 do{$changed=$false;foreach($process in $snapshot){if($ids.Contains([int]$process.ParentProcessId)-and $ids.Add([int]$process.ProcessId)){$changed=$true}}}while($changed)
 $private=0L;$working=0L;$cpu=0.0;$count=0
 foreach($processId in $ids){try{$process=Get-Process -Id $processId -ErrorAction Stop;$private+=$process.PrivateMemorySize64;$working+=$process.WorkingSet64;$cpu+=$process.CPU;$count++}catch{}}
 $os=Get-CimInstance Win32_OperatingSystem
 $samples+=@{Utc=[datetime]::UtcNow.ToString('o');PrivateMB=[math]::Round($private/1MB,1);WorkingSetMB=[math]::Round($working/1MB,1);FreeSystemMB=[math]::Round($os.FreePhysicalMemory/1024,1);CpuSeconds=$cpu;Processes=$count}
 if([datetime]::UtcNow -ge $until){break};Start-Sleep -Seconds 10
}while($true)
$ended=[datetime]::UtcNow;$events=@()
foreach($log in Get-ChildItem (Join-Path $root 'CENMAudit/logs') -Filter run-*.jsonl|Where-Object LastWriteTimeUtc -ge $started){
 $lines=@(Get-Content $log.FullName -Encoding UTF8|ForEach-Object {try{$_|ConvertFrom-Json}catch{}})
 $pidValue=($lines|Where-Object Event -eq RUN_STARTED|Select-Object -First 1).Data.Process
 if(-not $ids.Contains([int]$pidValue)){continue}
 $events+=@($lines|Where-Object {([datetimeoffset]$_.Time).UtcDateTime -ge $started -and ([datetimeoffset]$_.Time).UtcDateTime -le $ended}|ForEach-Object {$_|Add-Member WorkerPid $pidValue -PassThru})
}
$signed=@($events|Where-Object {$_.Event -eq 'AUDIT_SIGN_PHASES' -and $_.Data.Result -eq 'SIGNED'})
$elapsed=($ended-$started).TotalSeconds
$summary=@{Label=$Label;DashboardPid=$DashboardPid;StartedUtc=$started.ToString('o');EndedUtc=$ended.ToString('o');Seconds=[math]::Round($elapsed,1);ConfirmedNewFiles=$signed.Count;FilesPerMinute=[math]::Round($signed.Count*60/$elapsed,2);MeanPrivateMB=[math]::Round(($samples.PrivateMB|Measure-Object -Average).Average,1);PeakPrivateMB=($samples.PrivateMB|Measure-Object -Maximum).Maximum;MinFreeSystemMB=($samples.FreeSystemMB|Measure-Object -Minimum).Minimum;Retries=@($events|Where-Object Event -match 'READ_RETRY|STARTUP_RETRY|PASS_INCOMPLETE|SIGN_UNCONFIRMED|READER_FAILED').Count;Workers=@($signed|Group-Object WorkerPid|ForEach-Object {@{Pid=$_.Name;Signed=$_.Count}})}
$summary|ConvertTo-Json -Depth 6|Set-Content (Join-Path $result 'summary.json') -Encoding UTF8
$samples|ConvertTo-Json -Depth 5|Set-Content (Join-Path $result 'memory.json') -Encoding UTF8
$events|ConvertTo-Json -Depth 8|Set-Content (Join-Path $result 'events.json') -Encoding UTF8
$summary|ConvertTo-Json -Depth 6
