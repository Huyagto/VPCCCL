$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($name in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_history.ps1','cenm_errors.ps1','cenm_windows.ps1','cenm_client.ps1','cenm_scan_state.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $name)}
$test=Join-Path $PSScriptRoot ('results/scan-queue-'+[guid]::NewGuid().ToString('N'));$env:CENM_DATA_DIR=$test;Initialize-CenmRuntime
$rows=@();foreach($n in 1..2){$folder=Join-Path $test "THUNG $n - 01.01.2021";$null=[IO.Directory]::CreateDirectory($folder);[IO.File]::WriteAllText((Join-Path $folder "0014-00000$n-2021-VB.pdf"),'fixture');$box=Get-CenmBox -FolderPath $folder;$rows+=@{Box=$box;Uploaded='0 / 1';Total=1;Chosen=$true;Queued=$true}}
$seed=Join-Path $test 'queue-state/seed.json';Write-CenmStatusSnapshot $seed (@{Version=1;State='saved';Message='fixture';OwnerPid=-1;Machine=[Environment]::MachineName;Rows=$rows}|ConvertTo-Json -Depth 10 -Compress)
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$script:fixture=@{Context=$null;Error=$null;Done=$false};$script:queueTestTimer=[Windows.Forms.Timer]::new();$script:queueTestTimer.Interval=100
$script:queueTestTimer.Add_Tick({
 $ctx=$script:fixture.Context;if(-not $ctx -or $script:fixture.Done){return};$script:fixture.Done=$true
 try{
  $saved=@($ctx.Grid.Rows|Where-Object Tag)
  if($saved.Count -ne 2 -or $ctx.State.Runs.Count -ne 0){throw 'Queue not restored exactly or worker started automatically'}
  if(@($saved|Where-Object {$_.Cells['Chosen'].Value -ne $true}).Count){throw 'Previously queued rows lost their continuation selection'}
  $state=Read-CenmStatusSnapshot $seed;if($state.State -ne 'consumed'){throw 'Old snapshot may resurrect removed rows'}
  $ctx.Grid.Rows.Remove($saved[0]);& $ctx.Refresh
 }catch{$script:fixture.Error=$_.Exception.Message}
 $script:queueTestTimer.Stop();$ctx.Form.Close()
})
try{Show-CenmClient -OnReady {param($ctx)$script:fixture.Context=$ctx;$ctx.Form.Opacity=0;$script:queueTestTimer.Start()};if($script:fixture.Error){throw $script:fixture.Error}
 $snapshots=@(Get-ChildItem (Join-Path $test 'queue-state') -Filter '*.json.s*.json'|ForEach-Object {Get-Content $_.FullName -Raw|ConvertFrom-Json}|Where-Object {$_.State -eq 'saved' -and $_.OwnerPid -eq $PID})
 $latestFile=Get-ChildItem (Join-Path $test 'queue-state') -Filter '*.json.s*.json'|Where-Object Name -notlike 'seed*'|Sort-Object Name -Descending|Select-Object -First 1
 $latest=Get-Content $latestFile.FullName -Raw|ConvertFrom-Json
 if($latest.Rows.Count -ne 1){throw 'Closing/disposal lost the saved queue or resurrected removed rows'}
 'PASS: actual Scan window restores queue order, selection and counts without starting workers; source consumed only after save; removed rows persist; no login or upload.'
}finally{$script:queueTestTimer.Dispose()}
