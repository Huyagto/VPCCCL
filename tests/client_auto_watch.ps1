$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
foreach($module in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_history.ps1','cenm_errors.ps1','cenm_windows.ps1','cenm_client.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
$previous=$env:CENM_DATA_DIR
$testRoot=Join-Path $env:TEMP ('cenm-auto-watch-'+[guid]::NewGuid().ToString('N'));$env:CENM_DATA_DIR=$testRoot
$scan=Join-Path $testRoot 'scan';$null=New-Item -ItemType Directory -Path $scan -Force
function New-FixtureBox([string]$Number,[string]$Group){
    $folder=Join-Path (Join-Path $scan $Group) ('THUNG '+$Number+' - 22.09.2023')
    $null=New-Item -ItemType Directory -Path $folder -Force
    [IO.File]::WriteAllText((Join-Path $folder ('0014-000'+$Number+'-2023-VB.pdf')),'fixture')
    return $folder
}
$scan=(Get-Item -LiteralPath $scan).FullName
$oldPath=New-FixtureBox '140' 'Nhom 1\Ca sang'
$script:watchTest=@{Context=$null;Phase=0;Error=$null;Errors=0;Deadline=[datetime]::UtcNow.AddSeconds(25);MaxWorkers=0}
function Set-CenmChromeVisible {param($Browser,[bool]$Visible,[switch]$Activate)return $true}
function Show-CenmErrorDialog {param($Owner,$Info,[switch]$Simple)$script:watchTest.Errors++}
function Assert-Watch($Value,$Message){if(-not $Value){throw $Message}}
$testTimer=New-Object Windows.Forms.Timer;$testTimer.Interval=100
$testTimer.Add_Tick({
    $ctx=$script:watchTest.Context;if(-not $ctx){return}
    try{
        if([datetime]::UtcNow -gt $script:watchTest.Deadline){throw ('Auto-watch test timed out at phase '+$script:watchTest.Phase)}
        $workers=@($ctx.State.Runs|Where-Object{$null -ne $_.Process}).Count
        $script:watchTest.MaxWorkers=[Math]::Max($script:watchTest.MaxWorkers,$workers)
        if($script:watchTest.Error -and $ctx.State.Runs.Count -eq 0){$testTimer.Stop();$ctx.Form.Close();return}
        Assert-Watch ($workers -le 1) 'Auto-watch started two account workers'
        if($script:watchTest.Phase -eq 0){
            # Starting a process can pump a nested UI message; lock this setup
            # phase before invoking StartRow so the timer cannot add 140 twice.
            $script:watchTest.Phase=99
            Assert-Watch ($null -ne $ctx.ScanWatchedRoots) 'Watch scanner is not exposed'
            $null=& $ctx.AddBoxes -FolderRoot $scan -Paths @($oldPath)
            Assert-Watch ($ctx.State.WatchRoots.Count -eq 1) 'Bulk selection did not start watching its parent folder'
            Assert-Watch ($ctx.WatchPath.Text.Contains($scan)) ("Monitored path is not visible: " + $ctx.WatchPath.Text + " expected " + $scan)
            $ctx.User.Text='FIXTURE_USER';$ctx.Password.Text='fixture-password';$ctx.Remember.Checked=$false
            & $ctx.StartRow $ctx.Grid.Rows[0]
            $newPath=New-FixtureBox '141' 'Nhom 2'
            & $ctx.ScanWatchedRoots -Force
            $watch=@($ctx.State.WatchRoots.Values)[0]
            $candidate=@($watch.Candidates.Values)[0]
            Assert-Watch ($candidate.Number -eq '141') 'New THUNG folder was not detected'
            $candidate.LastChanged=[datetime]::UtcNow.AddSeconds(-15)
            & $ctx.ScanWatchedRoots -Force
            $autoRow=@($ctx.Grid.Rows|Where-Object{$_.Tag -and $_.Tag.SoThung -eq '141'})|Select-Object -First 1
            $candidateError=if($watch.Candidates.ContainsKey($newPath)){$watch.Candidates[$newPath].LastError}else{''}
            $autoStatus=if($autoRow){[string]$autoRow.Cells['Status'].Value}else{'missing-row'}
            $queuedRun=@($ctx.State.Runs|Where-Object{$autoRow -and [object]::ReferenceEquals($_.Row,$autoRow) -and $null -eq $_.Process})|Select-Object -First 1
            Assert-Watch ($autoRow -and $queuedRun) ("Stable new THUNG was not automatically queued. Status=$autoStatus; CandidateError=$candidateError")
            Assert-Watch ($ctx.State.Runs.Count -eq 2 -and @($ctx.State.Runs|Where-Object{$null -ne $_.Process}).Count -eq 1) 'Automatic row bypassed the single-session queue'
            $script:watchTest.Phase=1
        }elseif($script:watchTest.Phase -eq 1 -and $ctx.State.Runs.Count -eq 0){
            foreach($number in @('140','141')){
                Assert-Watch (@($ctx.Grid.Rows|Where-Object{$_.Tag -and $_.Tag.SoThung -eq $number}).Count -eq 0) "Completed THUNG $number is still in queue"
                Assert-Watch (@(Get-CenmBoxHistory | Where-Object {$_.BoxNumber -eq $number -and $_.State -eq 'completed'}).Count -eq 1) "THUNG $number completion history missing"
            }
            Assert-Watch ($script:watchTest.MaxWorkers -eq 1) 'Auto-watch test never observed one active worker'
            Assert-Watch ($script:watchTest.Errors -eq 0) 'Auto-watch opened an unexpected error dialog'
            $script:watchTest.Phase=2
            $folder=$oldPath
            [IO.File]::WriteAllText((Join-Path $folder '0014-000142-2023-VB.pdf'),'fixture-new')
            & $ctx.ScanWatchedRoots -Force
            $watch=@($ctx.State.WatchRoots.Values)[0]
            $candidate=$watch.Candidates[$folder]
            Assert-Watch ($null -ne $candidate) 'New PDF in existing box was not detected'
            & $ctx.ScanWatchedRoots -Force
            $candidate.LastChanged=[datetime]::UtcNow.AddSeconds(-15)
            & $ctx.ScanWatchedRoots -Force
            Assert-Watch ($ctx.State.Runs.Count -eq 1) 'Existing box with new PDF was not requeued exactly once'
            $script:watchTest.Phase=3
        }elseif($script:watchTest.Phase -eq 3 -and $ctx.State.Runs.Count -eq 0){
            $script:watchTest.Phase=4;$testTimer.Stop();$ctx.Form.Close()
        }
    }catch{if(-not $script:watchTest.Error){$script:watchTest.Error=$_.Exception.Message+[Environment]::NewLine+$_.ScriptStackTrace};if($ctx.State.Runs.Count -eq 0){$testTimer.Stop();$ctx.Form.Close()}}
})
try{
    Show-CenmClient -WorkerEntry (Join-Path $PSScriptRoot 'client_row_worker.ps1') -OnReady {param($ctx)$script:watchTest.Context=$ctx;$testTimer.Start()}
    if($script:watchTest.Error){throw $script:watchTest.Error}
    Assert-Watch ($script:watchTest.Phase -eq 4) 'Auto-watch UI closed before completion'
    'PASS: bulk parent monitoring detects a new stable THUNG folder, auto-queues it and preserves one CENM worker.'
}finally{$testTimer.Stop();$testTimer.Dispose();$env:CENM_DATA_DIR=$previous}
