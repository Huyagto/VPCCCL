param([int]$FilesPerBlock=5,[switch]$CompareNativeRefresh)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$data=Join-Path $root 'CENMAudit';$control=Join-Path $data 'performance-tuning.json'
if(Test-Path -LiteralPath $control){throw 'An existing tuning setting must be reviewed before measuring'}
$log=Get-ChildItem (Join-Path $data 'logs') -Filter 'run-*.jsonl'|Sort-Object LastWriteTime -Descending|Select-Object -First 1
$result=Join-Path $PSScriptRoot ('results/live-speed-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($result)
function Events { @(Get-Content -LiteralPath $log.FullName|ForEach-Object {try{$_|ConvertFrom-Json}catch{}}) }
$initial=Events;$skip=@($initial|Where-Object Event -eq AUDIT_SIGN_PHASES).Count;$observations=@();$deadline=[datetime]::UtcNow.AddMinutes(12)
try{
 $settings=if($CompareNativeRefresh){@($false,$true,$true,$false)}else{@(250,125,125,250)}
 foreach($setting in $settings){
  $quiet=if($CompareNativeRefresh){250}else{[int]$setting}
  $configuration=@{RefreshQuietMs=$quiet};if($CompareNativeRefresh){$configuration.ReuseNativeRefresh=[bool]$setting}
  [IO.File]::WriteAllText($control,($configuration|ConvertTo-Json -Compress))
  $target=$skip+$FilesPerBlock
  while($true){
   if([datetime]::UtcNow -gt $deadline){throw 'Live measurement timed out; default timing will be restored'}
   $events=Events;$phases=@($events|Where-Object Event -eq AUDIT_SIGN_PHASES)
   $lastFailure=$events|Where-Object { $_.Event -in @('AUDIT_PASS_INCOMPLETE','AUDIT_STARTUP_RETRY','AUDIT_DRIVER_START_RETRY') -and [datetime]$_.Time -gt $log.CreationTime }|Select-Object -Last 1
   if($lastFailure){throw 'Live recovery occurred; stop the timing experiment and preserve worker recovery'}
   if($phases.Count -ge $target){break}
   Start-Sleep -Seconds 1
  }
  $block=@($phases|Select-Object -Skip $skip -First $FilesPerBlock)
  if(@($block|Where-Object {$_.Data.Result -ne 'SIGNED'}).Count){throw 'A measured file was not confirmed; restore default timing'}
  $observations+=@($block)
  [pscustomobject]@{RequestedQuietMs=$quiet;NativeRefreshRequested=$configuration.ReuseNativeRefresh;NativeRefreshUsed=@($block|Where-Object {$_.Data.NativeRefreshReused}).Count;Files=$block.Count;MeanTokenSeconds=[math]::Round((($block.Data.TotalMs|Measure-Object -Average).Average/1000),3);ActualProfiles=($block.Data.RefreshQuietMs -join ',')}|ConvertTo-Json -Compress
  $skip=$target
 }
 $observations|ConvertTo-Json -Depth 6|Set-Content (Join-Path $result 'sign-phases.json') -Encoding UTF8
 $ids=@($observations.Data.RowId);$events|Where-Object {$_.Event -in @('AUDIT_READ_PHASES','AUDIT_DOSSIER_TIMING') -and $_.Data.RowId -in $ids}|ConvertTo-Json -Depth 6|Set-Content (Join-Path $result 'dossier-phases.json') -Encoding UTF8
 'Completed live measurements: '+$result
}finally{if(Test-Path -LiteralPath $control){Remove-Item -LiteralPath $control}}
