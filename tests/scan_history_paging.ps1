$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
. (Join-Path $root 'legacy/cenm/cenm_history.ps1')
Add-Type -Path (Join-Path $root 'legacy/cenm/CenmHistoryReader.cs') -ReferencedAssemblies System.dll,System.Core.dll,System.Web.Extensions.dll
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
$testRoot=Join-Path $root ('tests\results\history-paging-'+[guid]::NewGuid().ToString('N'))
$previousHistory=$env:CENM_HISTORY_DIR
$null=[IO.Directory]::CreateDirectory($testRoot)
$env:CENM_HISTORY_DIR=$testRoot
$timer=New-Object Windows.Forms.Timer;$timer.Interval=100
$script:pagingTest=@{Context=$null;Error=$null;Done=$false}
function Wait-Page($Context){
    $deadline=[datetime]::UtcNow.AddSeconds(15)
    do{[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 10;if([datetime]::UtcNow -gt $deadline){throw 'Paged history UI timed out'}}
    while($Context.State.Loading -or $Context.State.DebounceAt -ne [datetime]::MinValue)
}
try {
    $now=[datetime]::UtcNow
    foreach($number in 1..121){
        $name=if($number -eq 121){'THÙNG 121 Đường cuối'}else{'THÙNG '+$number+' Đường A'}
        $record=@{Version=1;Id=[string]$number;Name=$name;BoxNumber=[string]$number;Folder=('Z:\fixture\'+$name);Started='2023-09-22T12:00:00+07:00';Finished='2023-09-22T12:05:00+07:00';State='completed';Uploaded=1;Total=1;Error='';LogPath=''}
        $path=Join-Path $testRoot ($number.ToString('D4')+'.json')
        [IO.File]::WriteAllText($path,($record|ConvertTo-Json),[Text.UTF8Encoding]::new($false))
        [IO.File]::SetLastWriteTimeUtc($path,$now.AddSeconds(-$number))
    }
    [IO.File]::WriteAllText((Join-Path $testRoot 'broken.json'),'{broken')
    $cursor=[CenmHistoryCursor]::new($testRoot,'','all',$null,$null)
    $first=$cursor.ReadNextAsync(50).GetAwaiter().GetResult()
    Assert ($first.Records.Count -eq 50 -and $first.Scanned -eq 51 -and $first.TotalFiles -eq 122 -and $first.Errors -eq 1 -and $first.HasMore) 'First Scan page read or rendered the entire history'
    $second=$cursor.ReadNextAsync(50).GetAwaiter().GetResult()
    $third=$cursor.ReadNextAsync(50).GetAwaiter().GetResult()
    $ids=@($first.Records.Id)+@($second.Records.Id)+@($third.Records.Id)
    Assert ($ids.Count -eq 121 -and @($ids | Select-Object -Unique).Count -eq 121 -and -not $third.HasMore) 'History paging duplicated or lost records'
    $tail=[CenmHistoryCursor]::new($testRoot,'DUONG CUOI','completed',[datetime]::new(2023,9,22),[datetime]::new(2023,9,22)).ReadNextAsync(50).GetAwaiter().GetResult()
    Assert ($tail.Records.Count -eq 1 -and $tail.Records[0].Id -eq '121') 'Filters did not search unloaded pages'
    $timer.Add_Tick({
        $timer.Stop();$ctx=$script:pagingTest.Context
        try {
            Wait-Page $ctx
            Assert ($ctx.Grid.Rows.Count -eq 50) 'Opening the Scan screen loaded every history row'
            $firstId=$ctx.Grid.Rows[0].Tag.Id
            $ctx.More.PerformClick();Wait-Page $ctx
            Assert ($ctx.Grid.Rows.Count -eq 100 -and $ctx.Grid.Rows[0].Tag.Id -eq $firstId) 'Load more replaced existing Scan rows'
            $ctx.Grid.FirstDisplayedScrollingRowIndex=99;Wait-Page $ctx
            Assert ($ctx.Grid.Rows.Count -eq 121 -and -not $ctx.More.Enabled) 'Scrolling to the bottom did not load the final Scan page'
            $ctx.Search.Text='not present';$ctx.Result.SelectedIndex=3;$ctx.Search.Text='DUONG CUOI';$ctx.Result.SelectedIndex=2
            Wait-Page $ctx
            Assert ($ctx.Grid.Rows.Count -eq 1 -and $ctx.Grid.Rows[0].Tag.Id -eq '121') 'An obsolete background filter replaced the latest result'
            $ctx.Clear.PerformClick();Wait-Page $ctx
            Assert ($ctx.Grid.Rows.Count -eq 50) 'Clearing Scan filters eagerly loaded all rows'
            $ctx.More.PerformClick();$ctx.Form.Close()
            $script:pagingTest.Done=$true
        } catch {$script:pagingTest.Error=$_.Exception.Message;$ctx.Form.Close()}
    })
    Show-CenmHistoryDialog -OnReady {param($ctx)$ctx.Form.Opacity=0;$ctx.Form.ShowInTaskbar=$false;$script:pagingTest.Context=$ctx;$timer.Start()}
    if($script:pagingTest.Error){throw $script:pagingTest.Error}
    Assert $script:pagingTest.Done 'Scan paging UI did not finish'
    'PASS: 50-row cold read; corrupt record isolation; all 121 records without duplicates; filters reach unloaded history; stale requests ignored; safe close while loading.'
} finally {
    $timer.Stop();$timer.Dispose();$env:CENM_HISTORY_DIR=$previousHistory
    $resolved=[IO.Path]::GetFullPath($testRoot)
    $allowed=[IO.Path]::GetFullPath((Join-Path $root 'tests\results')).TrimEnd('\')+'\'
    if($resolved.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path $resolved -Leaf) -like 'history-paging-*'){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
