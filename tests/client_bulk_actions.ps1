$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
foreach($module in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_history.ps1','cenm_errors.ps1','cenm_windows.ps1','cenm_client.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
$oldData=$env:CENM_DATA_DIR
$testRoot=Join-Path $env:TEMP ('cenm-cancel-ui-'+[guid]::NewGuid().ToString('N'));$env:CENM_DATA_DIR=$testRoot
$scan=Join-Path $testRoot 'scan'
foreach($number in 137..139){$folder=Join-Path $scan ('THÙNG '+$number+' - 22.09.2023');$null=New-Item -ItemType Directory -Path $folder -Force;[IO.File]::WriteAllText((Join-Path $folder ('0014-00'+$number+'-2023-VB.pdf')),'fixture')}
$script:cancelTest=@{Context=$null;Phase=0;Error=$null;Deadline=[datetime]::UtcNow.AddSeconds(55);WaitingObserved=$false;MaxWorkers=0;Root=$testRoot;Scan=$scan}
function Set-CenmChromeVisible {param($Browser,[bool]$Visible,[switch]$Activate)return $true}
function Show-CenmErrorDialog {param($Owner,$Info,[switch]$Simple)$script:cancelTest.Error='Unexpected error dialog: '+$Info.Message}
function Assert($Value,$Message){if(-not $Value){throw $Message}}
function Click([int]$Index,[string]$Column){$grid=$script:cancelTest.Context.Grid;$method=[Windows.Forms.DataGridView].GetMethod('OnCellClick',[Reflection.BindingFlags]'Instance,NonPublic');$null=$method.Invoke($grid,@([Windows.Forms.DataGridViewCellEventArgs]::new($grid.Columns[$Column].Index,$Index)))}
$cancelUiTimer=New-Object Windows.Forms.Timer;$cancelUiTimer.Interval=100
$cancelUiTimer.Add_Tick({
    $ctx=$script:cancelTest.Context;if(-not $ctx){return}
    try{
        if([datetime]::UtcNow -gt $script:cancelTest.Deadline){throw ('UI cancel timeout at phase '+$script:cancelTest.Phase)}
        $grid=$ctx.Grid
        $workerCount=@($ctx.State.Runs|Where-Object{$null -ne $_.Process}).Count
        $script:cancelTest.MaxWorkers=[Math]::Max($script:cancelTest.MaxWorkers,$workerCount)
        Assert ($workerCount -le 1) 'Queued cancellation test ran two account workers'
        if($script:cancelTest.Phase -eq 0){
            foreach($index in 0..2){$box=Get-CenmBox ([string](137+$index)) $script:cancelTest.Scan;$row=$grid.Rows[$index];$row.Tag=$box;$row.Cells['Number'].Value=$box.SoThung;$row.Cells['Folder'].Value=$box.Path;$row.Cells['Status'].Value='Sẵn sàng';$row.Cells['Uploaded'].Tag=1;$row.Cells['Uploaded'].Value='0 / 1'}
            $ctx.User.Text='FIXTURE_USER';$ctx.Password.Text='fixture-password';$ctx.Remember.Checked=$false;& $ctx.Refresh
            Assert (-not $ctx.PSObject.Properties['Limit']) 'Session-count selector is still exposed'
            Assert (-not $grid.Rows[0].Cells['Cancel'].Enabled) 'Idle row cancel enabled'
            $ctx.SelectRows.PerformClick();$ctx.ClearRows.PerformClick();Assert (@($grid.Rows|Where-Object{$_.Cells['Chosen'].Value -eq $true}).Count -eq 0) 'Clear selection failed';foreach($i in 0..2){Click $i Chosen};$ctx.StartSelected.PerformClick()
            Assert ($ctx.State.Runs.Count -eq 3 -and @($ctx.State.Runs|Where-Object{$null -ne $_.Process}).Count -eq 1) 'Rows were not queued behind one account session'
            Assert ($grid.Rows[1].Cells['Status'].Value -eq 'Đang chờ' -and $grid.Rows[2].Cells['Status'].Value -eq 'Đang chờ') 'Queued rows do not show waiting state'
            $script:cancelTest.Phase=1
        }elseif($script:cancelTest.Phase -eq 1 -and $grid.Rows[0].Cells['Browser'].Tag){
            Click 2 Chosen;$ctx.CancelSelected.PerformClick()
            Assert ($grid.Rows[0].Cells['Status'].Value -eq 'Đang hủy' -and -not $grid.Rows[0].Cells['Cancel'].Enabled) 'Cancel request not visible or button repeats'
            $script:cancelTest.Phase=2
        }elseif($script:cancelTest.Phase -eq 2){
            Assert ($grid.Rows[0].Cells['Status'].Value -ne 'Hoàn thành') 'Cancelled worker marked complete'
            if($grid.Rows[0].Cells['Status'].Value -eq 'Đang hủy'){$script:cancelTest.WaitingObserved=$true}
            if($ctx.State.Runs.Count -eq 0){
                Assert ($script:cancelTest.WaitingObserved -and $grid.Rows[0].Cells['Status'].Value -eq 'Đã hủy') 'Did not wait then finish cancellation'
                Assert ($grid.Rows[0].Cells['Uploaded'].Value -eq '1 / 1' -and $grid.Rows[0].Cells['Start'].Enabled) 'Cancelled count/restart lost'
                Assert ($grid.Rows[1].Cells['Status'].Value -eq 'Đã hủy') 'Selected queued row was not cancelled'
                Assert (@($grid.Rows | Where-Object {$_.Tag -and $_.Tag.SoThung -eq '139'}).Count -eq 0) 'Completed row was not removed from the queue'
                Assert ($script:cancelTest.MaxWorkers -eq 1) 'Queue never observed exactly one active worker'
                $records=@(Get-CenmBoxHistory)
                Assert ($records.Count -eq 3 -and @($records|Where-Object State -eq cancelled).Count -eq 2) 'Cancelled or completed history absent/duplicated'
                Assert (@($records|Where-Object {$_.BoxNumber -eq '139' -and $_.State -eq 'completed'}).Count -eq 1) 'Unselected queued row did not finish after cancellation'
                Assert (@($records|Where-Object{$_.BoxNumber -eq '137' -and $_.Uploaded -eq 1}).Count -eq 1) 'Confirmed cancelled-file count lost'
                $bitmap=New-Object Drawing.Bitmap($ctx.Form.Width,$ctx.Form.Height);try{$ctx.Form.DrawToBitmap($bitmap,[Drawing.Rectangle]::new(0,0,$ctx.Form.Width,$ctx.Form.Height));$bitmap.Save((Join-Path $script:cancelTest.Root 'cancelled.png'))}finally{$bitmap.Dispose()}
                $script:cancelTest.Phase=3;$cancelUiTimer.Stop();$ctx.Form.Close()
            }
        }
    }catch{[IO.File]::WriteAllText((Join-Path $script:cancelTest.Root 'test-error.txt'),($_ | Out-String));$script:cancelTest.Error=$_.Exception.Message;if($ctx.State.Runs.Count -eq 0){$cancelUiTimer.Stop();$ctx.Form.Close()}}
})
try{
    Show-CenmClient -WorkerEntry (Join-Path $PSScriptRoot 'cancel_row_worker.ps1') -OnReady {param($ctx)$script:cancelTest.Context=$ctx;$cancelUiTimer.Start()}
    if($script:cancelTest.Error){throw $script:cancelTest.Error}
    Assert ($script:cancelTest.Phase -eq 3) 'Cancelled UI closed early'
    'PASS: checkbox bulk start; bulk cancel active and queued rows; unselected row continues; single worker and history preserved. Mock uploads only.'
    'SCREENSHOT: '+(Join-Path $testRoot 'cancelled.png')
}finally{$cancelUiTimer.Stop();$cancelUiTimer.Dispose();$env:CENM_DATA_DIR=$oldData}
