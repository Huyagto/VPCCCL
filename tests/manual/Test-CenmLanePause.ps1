param([int]$DashboardPid=7496)
$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$run=Get-ChildItem (Join-Path $root 'CENMAudit/MultiBrowser') -Directory|Sort-Object LastWriteTime -Descending|Where-Object {try{(Get-Content (Join-Path $_.FullName 'run.json') -Raw -Encoding UTF8|ConvertFrom-Json).OwnerPid -eq $DashboardPid}catch{$false}}|Select-Object -First 1
if(-not $run){throw 'Live benchmark run not found'}
$manifest=Get-Content (Join-Path $run.FullName 'run.json') -Raw -Encoding UTF8|ConvertFrom-Json
Add-Type -Path (Join-Path $PSScriptRoot 'CenmAuditDeploymentWindows.cs')
$dashboard=Get-Process -Id $DashboardPid
$buttons=@([CenmAuditDeploymentWindows]::Buttons($dashboard.MainWindowHandle)|Where-Object {$_.Name -eq 'Tạm dừng' -and $_.Enabled})
if($buttons.Count -ne 3 -or @(Get-ChildItem $run.FullName -Filter '*.pause').Count){throw 'Expected three running and unpaused lanes'}
$clicked=$buttons[1];$pauseFile=$null
function Read-Events([string]$Lane){
 $stateFile=Get-ChildItem $run.FullName -Filter ($Lane+'-source.json.s*.json')|Sort-Object Name -Descending|Select-Object -First 1
 $workerId=(Get-Content $stateFile.FullName -Raw -Encoding UTF8|ConvertFrom-Json).WorkerPid
 $log=Get-ChildItem (Join-Path $root 'CENMAudit/logs') -Filter '*.jsonl'|Where-Object {try{(Get-Content $_.FullName -TotalCount 1 -Encoding UTF8|ConvertFrom-Json).Data.Process -eq $workerId}catch{$false}}|Select-Object -First 1
 @(Get-Content $log.FullName -Encoding UTF8|ForEach-Object {try{$_|ConvertFrom-Json}catch{}})
}
try{
 [CenmAuditDeploymentWindows]::ClickButton($dashboard.MainWindowHandle,$clicked.Handle,'Tạm dừng')
 $deadline=[datetime]::UtcNow.AddSeconds(60)
 do{$pauseFile=Get-ChildItem $run.FullName -Filter '*.pause'|Select-Object -First 1;if($pauseFile){break};Start-Sleep -Milliseconds 100}while([datetime]::UtcNow -lt $deadline)
 if(-not $pauseFile){throw 'Pause button did not create a lane request'}
 $lane=[IO.Path]::GetFileNameWithoutExtension($pauseFile.Name)
 do{$events=Read-Events $lane;if(@($events|Where-Object Event -eq LANE_PAUSED).Count){break};Start-Sleep -Milliseconds 300}while([datetime]::UtcNow -lt $deadline)
 if(-not @($events|Where-Object Event -eq LANE_PAUSED).Count){throw 'Lane did not reach its safe pause boundary'}
 $baseline=@{};foreach($item in $manifest.Lanes|Where-Object Role -eq 'Ký TC'){$baseline[$item.Id]=@(Read-Events $item.Id|Where-Object {$_.Event -eq 'AUDIT_SIGN_PHASES' -and $_.Data.Result -eq 'SIGNED'}).Count}
 Start-Sleep -Seconds 15
 $delta=@{};foreach($item in $manifest.Lanes|Where-Object Role -eq 'Ký TC'){$delta[$item.Id]=@(Read-Events $item.Id|Where-Object {$_.Event -eq 'AUDIT_SIGN_PHASES' -and $_.Data.Result -eq 'SIGNED'}).Count-$baseline[$item.Id]}
 if($delta[$lane] -ne 0 -or ($delta.GetEnumerator()|Where-Object Key -ne $lane|Measure-Object Value -Sum).Sum -lt 1){throw 'Pause did not isolate a lane while allowing the others to continue'}
 $resume=[CenmAuditDeploymentWindows]::Buttons($dashboard.MainWindowHandle)|Where-Object Name -eq 'Tiếp tục'|Select-Object -First 1
 [CenmAuditDeploymentWindows]::ClickButton($dashboard.MainWindowHandle,$resume.Handle,'Tiếp tục')
 @{State='verified';PausedLane=$lane;ObservationSeconds=15;SignedDelta=$delta;ResumeRequested=$true;DashboardPid=$DashboardPid}|ConvertTo-Json -Depth 5|Set-Content (Join-Path $root 'tests/results/independent-lane-pause.json') -Encoding UTF8
 'PASS: native Pause/Continue buttons isolate '+$lane+'; signed deltas '+($delta|ConvertTo-Json -Compress)
}finally{if($pauseFile -and (Test-Path $pauseFile.FullName)){Remove-Item -LiteralPath $pauseFile.FullName -Force}}
