param([int]$DashboardPid,[ValidateSet('mixed','requested')][string]$Mode)
$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$run=Get-ChildItem "$root/CENMAudit/MultiBrowser" -Directory|Where-Object {try{(Get-Content (Join-Path $_.FullName 'run.json') -Raw -Encoding UTF8|ConvertFrom-Json).OwnerPid -eq $DashboardPid}catch{$false}}|Select-Object -First 1
if(-not $run){throw 'Active run missing'}
$manifest=Get-Content (Join-Path $run.FullName 'run.json') -Raw -Encoding UTF8|ConvertFrom-Json
$start=[datetime]::UtcNow
foreach($lane in $manifest.Lanes|Where-Object Role -eq 'Ký TC'){[IO.File]::WriteAllText((Join-Path $run.FullName ($lane.Id+'.pause')),'safe configuration change')}
$deadline=[datetime]::UtcNow.AddSeconds(100)
do{
 $ready=0
 foreach($lane in $manifest.Lanes|Where-Object Role -eq 'Ký TC'){
  $stateFile=Get-ChildItem $run.FullName -Filter ($lane.Id+'-source.json.s*.json')|Sort-Object Name -Descending|Select-Object -First 1
  $workerId=(Get-Content $stateFile.FullName -Raw -Encoding UTF8|ConvertFrom-Json).WorkerPid
  $log=Get-ChildItem "$root/CENMAudit/logs" -Filter '*.jsonl'|Where-Object {try{(Get-Content $_.FullName -TotalCount 1 -Encoding UTF8|ConvertFrom-Json).Data.Process -eq $workerId}catch{$false}}|Select-Object -First 1
  if(Get-Content $log.FullName -Tail 12 -Encoding UTF8|Where-Object {$_ -match 'LANE_PAUSED'}){$ready++}
 }
 if($ready -eq @($manifest.Lanes|Where-Object Role -eq 'Ký TC').Count){break}
 Start-Sleep -Seconds 1
}while([datetime]::UtcNow -lt $deadline)
if($ready -ne @($manifest.Lanes|Where-Object Role -eq 'Ký TC').Count){throw 'Not all signers paused safely; configuration unchanged'}
if($Mode -eq 'requested'){Copy-Item "$root/CENMAudit/browser-plan.user-requested.json" "$root/CENMAudit/browser-plan.json" -Force}else{
 $plan=Get-Content "$root/CENMAudit/browser-plan.json" -Raw -Encoding UTF8|ConvertFrom-Json
 $plan[2].Role='Đọc trước';$plan[2].Follow='chrome-main';$plan[2].FirstMonth=9;$plan[2].LastMonth=9
 [IO.File]::WriteAllText("$root/CENMAudit/browser-plan.json",($plan|ConvertTo-Json -Depth 5),[Text.UTF8Encoding]::new($true))
}
& "$PSScriptRoot/Restart-CenmConfiguredAudit.ps1" -OldName 'CENMAudit-v1.10.1' -NewFile 'CENMAudit-v1.10.1.exe'