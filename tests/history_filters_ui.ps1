$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
. (Join-Path $root 'cenm_history.ps1')
$previous=$env:CENM_DATA_DIR
$testRoot=Join-Path $env:TEMP ('cenm-history-filter-ui-'+[guid]::NewGuid().ToString('N'));$env:CENM_DATA_DIR=$testRoot
$folder=Join-Path $testRoot 'scan';$null=New-Item -ItemType Directory -Path $folder -Force;[IO.File]::WriteAllText((Join-Path $folder 'fixture.pdf'),'fixture')
foreach($item in @(@('137','completed','2023-09-22T23:59:59+07:00'),@('137','cancelled','2023-09-23T00:00:00+07:00'),@('138','failed','2023-09-24T12:00:00+07:00'))){
    $entry=Start-CenmBoxHistory @{SoThung=$item[0];Name=('THÙNG '+$item[0]+' - Đường A');Path=$folder;NgayBatDau='22/09/2023';NgayKetThuc='24/09/2023'}
    $entry.Record.Started=$item[2];Update-CenmBoxHistory $entry -State $item[1] -Uploaded 1
}
$script:filterTest=@{Context=$null;Error=$null;Done=$false}
function Assert($Value,$Message){if(-not $Value){throw $Message}}
$timer=New-Object Windows.Forms.Timer;$timer.Interval=250
$timer.Add_Tick({
    $ctx=$script:filterTest.Context;if(-not $ctx){return};$timer.Stop()
    try{
        Assert ($ctx.Grid.Rows.Count -eq 3) 'Initial history empty'
        $ctx.Search.Text='137';Assert ($ctx.Grid.Rows.Count -eq 2) 'Search text did not filter grid'
        $ctx.Result.SelectedIndex=4;Assert ($ctx.Grid.Rows.Count -eq 1 -and $ctx.Grid.Rows[0].Cells['Result'].Value -eq 'Đã hủy') 'Cancelled result filter failed'
        $ctx.Clear.PerformClick();Assert ($ctx.Grid.Rows.Count -eq 3 -and $ctx.Search.Text -eq '') 'Clear did not restore history'
        $ctx.From.Value=[datetime]::new(2023,9,22);$ctx.From.Checked=$true;$ctx.To.Value=[datetime]::new(2023,9,23);$ctx.To.Checked=$true;& $ctx.Apply
        Assert ($ctx.Grid.Rows.Count -eq 2) 'Inclusive date filter not applied'
        $ctx.Search.Text='DUONG';Assert ($ctx.Grid.Rows.Count -eq 2) 'Accent insensitive filter failed in UI'
        $ctx.Result.SelectedIndex=3;Assert ($ctx.Grid.Rows.Count -eq 0 -and $ctx.Count.Text -match '^0 / 3') 'Combined filters/count incorrect'
        $ctx.Clear.PerformClick();Assert ($ctx.Grid.Rows.Count -eq 3 -and -not $ctx.From.Checked -and -not $ctx.To.Checked) 'Clear left date filters active'
        $ctx.Result.SelectedIndex=4;$ctx.Refresh.PerformClick();Assert ($ctx.Grid.Rows.Count -eq 1) 'Refresh discarded current filters'
        $bitmap=New-Object Drawing.Bitmap($ctx.Form.Width,$ctx.Form.Height);try{$ctx.Form.DrawToBitmap($bitmap,[Drawing.Rectangle]::new(0,0,$ctx.Form.Width,$ctx.Form.Height));$bitmap.Save((Join-Path $env:CENM_DATA_DIR 'history-filtered.png'))}finally{$bitmap.Dispose()}
        $script:filterTest.Done=$true
    }catch{$script:filterTest.Error=$_.Exception.Message}finally{$ctx.Form.Close()}
})
try{
    Show-CenmHistoryDialog -OnReady {param($ctx)$script:filterTest.Context=$ctx;$timer.Start()}
    if($script:filterTest.Error){throw $script:filterTest.Error};Assert $script:filterTest.Done 'UI test did not finish'
    'PASS: actual history UI search/status/date filters combine, cancelled history shown, clear restores all, refresh retains filters, result count correct.'
    'SCREENSHOT: '+(Join-Path $testRoot 'history-filtered.png')
}finally{$timer.Stop();$timer.Dispose();$env:CENM_DATA_DIR=$previous}
