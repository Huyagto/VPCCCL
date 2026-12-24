$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
foreach($module in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_history.ps1','cenm_errors.ps1','cenm_windows.ps1','cenm_client.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
$previous=$env:CENM_DATA_DIR
$testRoot=Join-Path $env:TEMP ('cenm-v112-client-rows-'+[guid]::NewGuid().ToString('N'))
$env:CENM_DATA_DIR=$testRoot
$scan=Join-Path $testRoot 'scan'
foreach($number in @('137','138','139')){
    $folder=Join-Path $scan ('THÙNG '+$number+' - 22.09.2023')
    $null=New-Item -ItemType Directory -Path $folder -Force
    [IO.File]::WriteAllText((Join-Path $folder ('0014-00'+$number+'-2023-VB.pdf')),'fixture')
}
$script:clientTest=@{Context=$null;Phase=0;Error=$null;Deadline=[datetime]::UtcNow.AddSeconds(70);Hidden=0;Shown=0;Errors=0;FullCountsObserved=$false;MaxWorkers=0;Root=$testRoot;Scan=$scan}
function Set-CenmChromeVisible {param($Browser,[bool]$Visible,[switch]$Activate)if($Visible){$script:clientTest.Shown++}else{$script:clientTest.Hidden++};return $true}
function Show-CenmErrorDialog {param($Owner,$Info,[switch]$Simple)$script:clientTest.Errors++}
function Assert-Row($Value,$Message){if(-not $Value){throw $Message}}
function Click-Cell([int]$Row,[string]$Column){
    $grid=$script:clientTest.Context.Grid
    $method=[Windows.Forms.DataGridView].GetMethod('OnCellClick',[Reflection.BindingFlags]'Instance,NonPublic')
    $null=$method.Invoke($grid,@([Windows.Forms.DataGridViewCellEventArgs]::new($grid.Columns[$Column].Index,$Row)))
}
function Save-ClientImage([string]$Name){
    $form=$script:clientTest.Context.Form
    $bitmap=New-Object Drawing.Bitmap($form.Width,$form.Height)
    try{$form.DrawToBitmap($bitmap,[Drawing.Rectangle]::new(0,0,$form.Width,$form.Height));$bitmap.Save((Join-Path $script:clientTest.Root $Name))}finally{$bitmap.Dispose()}
}
$testTimer=New-Object Windows.Forms.Timer;$testTimer.Interval=150
$testTimer.Add_Tick({
    $ctx=$script:clientTest.Context
    if(-not $ctx){return}
    try{
        if([datetime]::UtcNow -gt $script:clientTest.Deadline){throw ('UI test timed out at phase '+$script:clientTest.Phase)}
        $grid=$ctx.Grid
        $workerCount=@($ctx.State.Runs|Where-Object{$null -ne $_.Process}).Count
        $script:clientTest.MaxWorkers=[Math]::Max($script:clientTest.MaxWorkers,$workerCount)
        Assert-Row ($workerCount -le 1) 'Two account workers ran concurrently'
        if($script:clientTest.Phase -eq 0){
            foreach($row in $grid.Rows){
                Assert-Row (-not $row.Cells['Start'].Enabled) 'Blank row can start'
                Assert-Row (-not $row.Cells['Browser'].Enabled) 'Blank row can open Chrome'
            }
            Click-Cell 0 Start;Assert-Row ($ctx.State.Runs.Count -eq 0) 'Disabled cell dispatched worker'
            Assert-Row ($null -ne $ctx.AddBoxes) 'Bulk box action is not exposed by the client'
            $parsed=@(ConvertFrom-CenmBoxSelection 'THÙNG 137, 138-139; 139')
            Assert-Row (($parsed -join ',') -eq '137,138,139') 'Bulk number/range parser failed or kept duplicates'
            $added=& $ctx.AddBoxes $script:clientTest.Scan '137, 138-139'
            Assert-Row ($added -eq 3) 'Bulk selection did not add all boxes'
            foreach($index in 0..2){Assert-Row ($grid.Rows[$index].Cells['Status'].Value -eq 'Sẵn sàng' -and $grid.Rows[$index].Cells['Uploaded'].Value -eq '0 / 1') 'Bulk row was not prepared'}
            Assert-Row (-not $grid.Rows[0].Cells['Start'].Enabled) 'Missing credentials can start'
            $ctx.User.Text='FIXTURE_USER';$ctx.Password.Text='fixture-password';$ctx.Remember.Checked=$false
            Assert-Row ($grid.Rows[0].Cells['Start'].Enabled -and $grid.Rows[1].Cells['Start'].Enabled) 'Ready rows disabled'
            $ctx.Password.Text='';Assert-Row (-not $grid.Rows[0].Cells['Start'].Enabled) 'Empty password did not disable button'
            $ctx.Password.Text='fixture-password';$ctx.User.Text='';Assert-Row (-not $grid.Rows[0].Cells['Start'].Enabled) 'Empty user did not disable button'
            $ctx.User.Text='FIXTURE_USER'
            Save-ClientImage 'ready.png'
            Click-Cell 0 Start
            Assert-Row (-not $grid.Rows[0].Cells['Start'].Enabled -and $grid.Rows[0].Cells['Start'].Value -eq 'Đang xử lý') 'Clicked row not locked immediately'
            Assert-Row ($grid.Rows[1].Cells['Start'].Enabled -and $grid.Rows[2].Cells['Start'].Enabled) 'Other ready rows cannot be queued'
            Assert-Row ($grid.Rows[1].Cells['Start'].Value -eq 'Xếp hàng' -and $grid.Rows[2].Cells['Start'].Value -eq 'Xếp hàng') 'Ready rows do not show queue action'
            Click-Cell 0 Start;Assert-Row ($ctx.State.Runs.Count -eq 1) 'Double click submitted twice'
            Click-Cell 1 Start
            Assert-Row ($ctx.State.Runs.Count -eq 2 -and @($ctx.State.Runs|Where-Object{$null -ne $_.Process}).Count -eq 1) 'Second row was not queued safely'
            Assert-Row ($grid.Rows[1].Cells['Status'].Value -eq 'Đang chờ' -and -not $grid.Rows[1].Cells['Start'].Enabled) 'Queued row state is incorrect'
            Assert-Row (-not $grid.Rows[1].Cells['Browser'].Enabled) 'Queued row can open Chrome'
            Click-Cell 1 Browser
            Assert-Row ($grid.Rows[1].Cells['Browser'].Tag -eq $null) 'Queued Chrome click changed browser state'
            $script:clientTest.Phase=1
        }elseif($script:clientTest.Phase -eq 1){
            Assert-Row ($grid.Rows[2].Cells['Status'].Value -eq 'Sẵn sàng') 'Unclicked row auto-started'
            if($grid.Rows[0].Cells['Browser'].Tag){
                Assert-Row ($grid.Rows[0].Cells['Browser'].Enabled) 'Active row Chrome button is locked'
                Click-Cell 0 Browser;Assert-Row ($grid.Rows[0].Cells['Browser'].Value -eq 'Ẩn Chrome') 'Show Chrome toggle lost'
                Click-Cell 0 Browser;Assert-Row ($grid.Rows[0].Cells['Browser'].Value -eq 'Xem Chrome') 'Hide Chrome toggle lost'
                $script:clientTest.Phase=2
            }
        }elseif($script:clientTest.Phase -eq 2){
            if($grid.Rows[0].Cells['Uploaded'].Value -eq '1 / 1' -and $grid.Rows[0].Cells['Status'].Value -eq 'Đang xử lý'){$script:clientTest.FullCountsObserved=$true}
            if($grid.Rows[1].Cells['Browser'].Tag){
                Assert-Row ($script:clientTest.FullCountsObserved) 'UI skipped pending-confirmation phase'
                Assert-Row ($grid.Rows[0].Cells['Status'].Value -eq 'Hoàn thành') 'First row did not complete before queued row started'
                Assert-Row ($grid.Rows[0].Cells['Browser'].Tag -eq $null) 'First Chrome was not released before queued row started'
                Assert-Row (-not $grid.Rows[0].Cells['Browser'].Enabled) 'Completed row Chrome button stayed enabled'
                Assert-Row ($grid.Rows[1].Cells['Browser'].Enabled) 'New active row Chrome button is locked'
                $script:clientTest.Phase=3
            }
        }elseif($script:clientTest.Phase -eq 3 -and $ctx.State.Runs.Count -eq 0){
            Assert-Row ($grid.Rows[1].Cells['Status'].Value -eq 'Lỗi' -and $grid.Rows[1].Cells['Start'].Value -eq 'Thử lại' -and $grid.Rows[1].Cells['Start'].Enabled) 'Rejected worker was not safely retryable'
            Click-Cell 1 Start;$script:clientTest.Phase=4
        }elseif($script:clientTest.Phase -eq 4 -and $ctx.State.Runs.Count -eq 0){
            Assert-Row ($grid.Rows[1].Cells['Status'].Value -eq 'Hoàn thành') 'Retry did not complete'
            Assert-Row ($script:clientTest.MaxWorkers -eq 1) 'Queue test never observed exactly one active worker'
            Assert-Row ($script:clientTest.Hidden -gt 2 -and $script:clientTest.Shown -ge 1) 'Hidden Chrome integration lost'
            Assert-Row (@(Get-ChildItem $script:clientTest.Root -Recurse -Filter 'login.xml').Count -eq 0) 'Transient login files not removed'
            Save-ClientImage 'completed.png'
            $script:clientTest.Phase=5;$testTimer.Stop();$ctx.Form.Close()
        }
    }catch{
        $script:clientTest.Error=$_.Exception.Message
        if($ctx.State.Runs.Count -eq 0){$testTimer.Stop();$ctx.Form.Close()}
    }
})
try{
    Show-CenmClient -WorkerEntry (Join-Path $PSScriptRoot 'client_row_worker.ps1') -OnReady {param($ctx)$script:clientTest.Context=$ctx;$testTimer.Start()}
    if($script:clientTest.Error){throw $script:clientTest.Error}
    Assert-Row ($script:clientTest.Phase -eq 5) 'UI closed before all assertions'
    'PASS: actual client layout; bulk number/range selection; multiple boxes queue safely; exactly one account worker runs; next row starts only after cleanup; retry and hidden Chrome toggles preserved. Mock uploads only.'
    'SCREENSHOTS: '+$testRoot
}finally{$testTimer.Stop();$testTimer.Dispose();$env:CENM_DATA_DIR=$previous}
