$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_history.ps1','cenm_errors.ps1','cenm_windows.ps1','cenm_client.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
$previous=$env:CENM_DATA_DIR
$scan=Join-Path $env:TEMP ('cenm-mixed-'+[guid]::NewGuid().ToString('N'))
$env:CENM_DATA_DIR=Join-Path $scan 'data'
function New-YearBox($Year){
    $dir=New-Item -ItemType Directory -Path (Join-Path $scan "THUNG 30 - 01.01.$Year") -Force
    [IO.File]::WriteAllText((Join-Path $dir.FullName "0014-000001-$Year-VB.pdf"),'fixture')
    $dir.FullName
}
$first=New-YearBox 2020
$script:mixedError=$null
try{
    Show-CenmClient -OnReady {
        param($ctx)
        try{
            $null=& $ctx.AddBoxes -FolderRoot $scan -Paths @($first)
            $second=New-YearBox 2023
            & $ctx.ScanWatchedRoots -Force
            $watch=@($ctx.State.WatchRoots.Values)[0]
            & $ctx.ScanWatchedRoots -Force
            $watch.Candidates[$second].LastChanged=[datetime]::UtcNow.AddSeconds(-15)
            & $ctx.ScanWatchedRoots -Force
            $rows=@($ctx.Grid.Rows | Where-Object {$_.Tag})
            if($rows.Count -ne 2){throw 'Mixed-year same-number boxes were not both added'}
            if(($rows.Tag.Year | Sort-Object) -join ',' -ne '2020,2023'){throw 'Incorrect years in queue'}
            if(@($rows | Where-Object {$_.Tag.Path -eq $second -and $_.Cells['Number'].Tag -eq 'auto-queue'}).Count -ne 1){throw 'Mixed-year automatic queue candidate missing'}
        }catch{$script:mixedError=$_.Exception.Message}
        $ctx.Form.Add_Shown({$ctx.Form.Close()}.GetNewClosure())
    }
    if($script:mixedError){throw $script:mixedError}
    'PASS: same-number boxes from 2020 and 2023 coexist in one scan root and are independently added by selection and automatic monitoring.'
}finally{$env:CENM_DATA_DIR=$previous}
