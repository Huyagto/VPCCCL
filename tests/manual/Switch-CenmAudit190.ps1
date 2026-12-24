$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$old=Get-Process -Name CENMAudit-v1.8.2 -ErrorAction Stop
$log=Get-ChildItem (Join-Path $root 'CENMAudit/logs') -Filter run-*.jsonl|Sort-Object LastWriteTime -Descending|Select-Object -First 1
$workerId=Get-Content $log.FullName -Encoding UTF8|ForEach-Object {try{$event=$_|ConvertFrom-Json;if($event.Event -eq 'RUN_STARTED'){$event.Data.Process}}catch{}}|Select-Object -First 1
$worker=Get-Process -Id $workerId -ErrorAction Stop
$deployment=Join-Path $root ('CENMAudit/deployments/1.9.0-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($deployment)
Add-Type -Path (Join-Path $PSScriptRoot 'CenmAuditDeploymentWindows.cs')
function Find-Button([string]$Text){[CenmAuditDeploymentWindows]::Buttons($old.MainWindowHandle)|Where-Object Name -eq $Text|Select-Object -First 1}
$stop=Find-Button 'Dừng';if(-not $stop -or -not $stop.Enabled){throw 'Old Audit stop control is unavailable; no process was changed'}
$mutex=[Threading.Mutex]::new($false,'Local\CENMAudit-Viettel-Token');$owned=$false;$deadline=[datetime]::UtcNow.AddMinutes(2)
Write-Output 'Waiting for the current dossier to finish; old Chrome continues signing.'
try{
 while(-not $owned -and [datetime]::UtcNow -lt $deadline){try{$owned=$mutex.WaitOne(200)}catch [Threading.AbandonedMutexException]{$owned=$true}}
 if(-not $owned){throw 'Safe dossier boundary unavailable; old Audit remains running'}
 $last=Get-Content $log.FullName -Tail 8 -Encoding UTF8
 [IO.File]::WriteAllLines((Join-Path $deployment 'old-boundary.jsonl'),$last,[Text.UTF8Encoding]::new($true))
 [CenmAuditDeploymentWindows]::ClickButton($old.MainWindowHandle,$stop.Handle,'Dừng')
 Write-Output 'Stop requested at a dossier boundary; waiting for saved progress and browser shutdown.'
}finally{if($owned){$mutex.ReleaseMutex()};$mutex.Dispose()}
if(-not $worker.WaitForExit(120000)){throw 'Old worker is still closing; new Audit was not started'}
$deadline=[datetime]::UtcNow.AddSeconds(90)
do{$start=Find-Button 'Bắt đầu ký';if($start -and $start.Enabled){break};Start-Sleep -Milliseconds 250}while([datetime]::UtcNow -lt $deadline)
if(-not $start.Enabled){throw 'Old dashboard has not completed cleanup; new Audit was not started'}
foreach($file in Get-ChildItem (Join-Path $root 'CENMAudit/progress/966790A6B63845CC5DAD00EB1ABBAC14/sign/2024-06-2024-06') -File){Copy-Item -LiteralPath $file.FullName -Destination (Join-Path $deployment $file.Name)}
if(-not $old.CloseMainWindow()){throw 'Could not close the idle old dashboard'}
if(-not $old.WaitForExit(30000)){throw 'Old dashboard is still open; new Audit was not started'}
$new=Start-Process (Join-Path $root 'dist/CENMAudit-v1.9.0.exe') -ArgumentList '--continue-saved-run' -PassThru
@{State='started';OldWorker=$workerId;OldDashboard=$old.Id;NewDashboard=$new.Id;Year=2024;Resume=$true;MultiBrowser=$true;StartedUtc=[datetime]::UtcNow.ToString('o')}|ConvertTo-Json|Set-Content (Join-Path $deployment 'deployment.json') -Encoding UTF8
Write-Output ('Started Audit 1.9.0, PID '+$new.Id+'; deployment '+$deployment)
