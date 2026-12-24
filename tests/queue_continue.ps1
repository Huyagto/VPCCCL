$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
foreach($module in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_history.ps1','cenm_errors.ps1','cenm_windows.ps1','cenm_client.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
$previous=$env:CENM_DATA_DIR
$testRoot=Join-Path $env:TEMP ('cenm-continue-'+[guid]::NewGuid().ToString('N'))
$env:CENM_DATA_DIR=$testRoot
$scan=Join-Path $testRoot 'scan'
foreach($n in @(138,139)){
    $dir=New-Item -ItemType Directory -Path (Join-Path $scan "THUNG $n - 22.09.2023") -Force
    [IO.File]::WriteAllText((Join-Path $dir.FullName "0014-000$n-2023-VB.pdf"),'fixture')
}
$other=New-Item -ItemType Directory -Path (Join-Path $testRoot 'other')
$script:continueTest=@{Context=$null;Started=$false;Error=$null;Popups=0;Deadline=[datetime]::UtcNow.AddSeconds(35)}
function Show-CenmErrorDialog {param($Owner,$Info,[switch]$Simple) $script:continueTest.Popups++}
function Set-CenmChromeVisible {param($Browser,[bool]$Visible,[switch]$Activate) return $true}
$testTimer=New-Object Windows.Forms.Timer;$testTimer.Interval=100
$testTimer.Add_Tick({
    $ctx=$script:continueTest.Context;if(-not $ctx){return}
    try{
        if([datetime]::UtcNow -gt $script:continueTest.Deadline){throw 'Queue test timeout'}
        if(-not $script:continueTest.Started){
            $script:continueTest.Started=$true
            $null=& $ctx.AddBoxes $scan '138,139'
            & $ctx.SetWatchRoot $other.FullName
            if($ctx.State.WatchRoots.Count -ne 1 -or -not $ctx.State.WatchRoots.ContainsKey($other.FullName)){throw 'Watch root was not replaced'}
            $ctx.User.Text='FIXTURE_USER';$ctx.Password.Text='fixture-password';$ctx.Remember.Checked=$false
            & $ctx.StartRow $ctx.Grid.Rows[0]
            & $ctx.StartRow $ctx.Grid.Rows[1]
        }elseif($ctx.State.Runs.Count -eq 0){
            if($ctx.Grid.Rows[0].Cells['Status'].Value -ne 'Lỗi'){throw 'Failed row was not retained'}
            if(@($ctx.Grid.Rows | Where-Object {$_.Tag -and $_.Tag.SoThung -eq '139'}).Count -ne 0){throw 'Completed row was not removed'}
            $history=@(Get-CenmBoxHistory)
            if(@($history | Where-Object {$_.BoxNumber -eq '139' -and $_.State -eq 'completed'}).Count -ne 1){throw 'Completed row history is missing'}
            if(@($history | Where-Object {$_.BoxNumber -eq '138' -and $_.State -eq 'failed'}).Count -ne 1){throw 'Failed row history is missing'}
            if($script:continueTest.Popups -ne 0){throw 'Worker failure opened blocking popup'}
            $failed=$ctx.Grid.Rows[0];$failed.Cells['Chosen'].Value=$true
            $ctx.RemoveRows.PerformClick()
            if(@($ctx.Grid.Rows | Where-Object {$_.Tag -and $_.Tag.SoThung -eq '138'}).Count -ne 0){throw 'Checked failed row was not removed'}
            if(-not $ctx.State.Dismissed.ContainsKey([IO.Path]::GetFullPath($failed.Tag.Path))){throw 'Removed failed row was not excluded from automatic monitoring'}
            $testTimer.Stop();$ctx.Form.Close()
        }
    }catch{$script:continueTest.Error=$_.Exception.Message;if($ctx.State.Runs.Count -eq 0){$testTimer.Stop();$ctx.Form.Close()}}
})
try{
    Show-CenmClient -WorkerEntry (Join-Path $PSScriptRoot 'client_row_worker.ps1') -OnReady {param($ctx)$script:continueTest.Context=$ctx;$testTimer.Start()}
    if($script:continueTest.Error){throw $script:continueTest.Error}
    'PASS: queue continues after failure; completion moves to history and leaves queue; checked failed rows can be removed without losing history.'
}finally{$testTimer.Stop();$testTimer.Dispose();$env:CENM_DATA_DIR=$previous}
