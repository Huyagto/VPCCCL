param([string]$OldName='CENMAudit-v1.10.1',[string]$NewFile='CENMAudit-v1.10.2.exe')
$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$old=Get-Process -Name $OldName -ErrorAction Stop
$activeRun=Get-ChildItem (Join-Path $root 'CENMAudit/MultiBrowser') -Directory|Sort-Object LastWriteTime -Descending|Where-Object {(Get-ChildItem $_.FullName -Filter 'source.json.s*.json' -ErrorAction SilentlyContinue)}|Select-Object -First 1
$sourceFile=Get-ChildItem $activeRun.FullName -Filter 'source.json.s*.json'|Sort-Object Name -Descending|Select-Object -First 1
$state=Get-Content $sourceFile.FullName -Raw -Encoding UTF8|ConvertFrom-Json
$workerId=[int]$state.WorkerPid
$log=Get-ChildItem (Join-Path $root 'CENMAudit/logs') -Filter run-*.jsonl|Where-Object {try{(Get-Content $_.FullName -TotalCount 1 -Encoding UTF8|ConvertFrom-Json).Data.Process -eq $workerId}catch{$false}}|Select-Object -First 1
$worker=Get-Process -Id $workerId -ErrorAction Stop
$deployment=Join-Path $root ('CENMAudit/deployments/single-1.10.2-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($deployment)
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
$preferences=Join-Path $root 'CENMAudit/preferences'
$settings=Join-Path $preferences ('settings-'+[datetime]::UtcNow.ToString('yyyyMMddHHmmssfffffff')+'-'+[guid]::NewGuid().ToString('N')+'.json')
@{FirstYear=2022;LastYear=2024;Sections=12;SignOnly=$true;Resume=$true;MultiBrowser=$false}|ConvertTo-Json|Set-Content -LiteralPath $settings -Encoding UTF8
$new=Start-Process (Join-Path $root ('dist/'+$NewFile)) -ArgumentList '--continue-saved-run' -PassThru
@{State='started';OldWorker=$workerId;OldDashboard=$old.Id;NewDashboard=$new.Id;Year=2024;Resume=$true;MultiBrowser=$false;StartedUtc=[datetime]::UtcNow.ToString('o')}|ConvertTo-Json|Set-Content (Join-Path $deployment 'deployment.json') -Encoding UTF8
Write-Output ('Started configured Audit, PID '+$new.Id+'; deployment '+$deployment)
