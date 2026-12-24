$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent
foreach($n in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_history.ps1','cenm_errors.ps1','cenm_windows.ps1','cenm_client.ps1','cenm_scan_state.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $n)}
$test=Join-Path $PSScriptRoot ('results/scan-pause-'+[guid]::NewGuid().ToString('N'));$env:CENM_DATA_DIR=$test;Initialize-CenmRuntime
foreach($n in 138,139){$d=Join-Path $test "THUNG $n - 01.01.2021";$null=[IO.Directory]::CreateDirectory($d);[IO.File]::WriteAllText((Join-Path $d "0014-$n-2021-VB.pdf"),'fixture')}
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$script:pauseFixture=@{Context=$null;Stage=0;Error=$null;Deadline=[datetime]::UtcNow.AddSeconds(25)}
$pauseTestTimer=[Windows.Forms.Timer]::new();$pauseTestTimer.Interval=100
$script:pauseOriginalWriter=${function:Write-CenmStatusSnapshot}
function Find-PauseButton($control){if($control -is [Windows.Forms.Button] -and $control.Text -eq 'Lưu và đóng'){return $control};foreach($child in $control.Controls){$found=Find-PauseButton $child;if($found){return $found}}}
$pauseTestTimer.Add_Tick({
 $ctx=$script:pauseFixture.Context;if(-not $ctx){return}
 try{
  if([datetime]::UtcNow -gt $script:pauseFixture.Deadline){throw 'Pause/close timeout'}
  if($script:pauseFixture.Stage -eq 0){
   $script:pauseFixture.Stage=1;$null=& $ctx.AddBoxes -FolderRoot $test -Selection '138,139'
   $ctx.User.Text='FIXTURE_USER';$ctx.Password.Text='fixture-password';$ctx.Remember.Checked=$false
   & $ctx.StartRow $ctx.Grid.Rows[0];& $ctx.StartRow $ctx.Grid.Rows[1]
  }elseif($script:pauseFixture.Stage -eq 1 -and $ctx.State.Runs.Count -eq 2){
   $script:pauseFixture.Stage=2
   $ctx.Grid.Rows[0].Cells['Chosen'].Value=$true
   function script:Write-CenmStatusSnapshot {throw 'fixture disk unavailable'}
   try{
    (Find-PauseButton $ctx.Form).PerformClick()
    if($ctx.State.PauseExit){throw 'Save and Close proceeded after failing to save changed queue state'}
   }finally{Set-Item -Path Function:script:Write-CenmStatusSnapshot -Value $script:pauseOriginalWriter}
   (Find-PauseButton $ctx.Form).PerformClick()
  }
 }catch{$script:pauseFixture.Error=$_.Exception.Message;$pauseTestTimer.Stop();$ctx.State.PauseExit=$true;foreach($row in $ctx.Grid.Rows){$row.Cells['Chosen'].Value=$true};& $ctx.CancelSelected;if($ctx.State.Runs.Count -eq 0){$ctx.Form.Close()}}
})
try{
 Show-CenmClient -WorkerEntry (Join-Path $PSScriptRoot 'client_row_worker.ps1') -OnReady {param($ctx)$script:pauseFixture.Context=$ctx;$ctx.Form.Opacity=0;$pauseTestTimer.Start()}
 if($script:pauseFixture.Error){throw $script:pauseFixture.Error}
 $files=Get-ChildItem (Join-Path $test 'queue-state') -Filter '*.json.s*.json'|Sort-Object Name -Descending
 $snapshot=Get-Content $files[0].FullName -Raw|ConvertFrom-Json
 if($snapshot.Rows.Count -ne 2 -or @($snapshot.Rows|Where-Object Queued).Count -ne 2){throw 'Pause discarded active/pending continuation state'}
 if(@(Get-ChildItem $test -Directory -Filter 'queue-*'|Where-Object {Test-Path (Join-Path $_.FullName 'stdout.txt')}).Count -ne 1){throw 'Pause dispatched a pending worker'}
 'PASS: Save and Close waits for active worker cleanup, starts no pending worker, preserves both jobs for continuation and survives disposal. No CENM upload.'
}finally{$pauseTestTimer.Stop();$pauseTestTimer.Dispose()}
