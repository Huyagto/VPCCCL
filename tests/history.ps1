$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_history.ps1')
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
$testRoot=Join-Path $env:TEMP ('cenm-history-'+[guid]::NewGuid().ToString('N'))
$scanFolder=Join-Path $testRoot 'THÙNG 137'
$historyDirectory=Join-Path $testRoot 'history'
$null=New-Item -ItemType Directory -Path $scanFolder -Force
try {
    [IO.File]::WriteAllText((Join-Path $scanFolder 'one.pdf'),'fixture')
    [IO.File]::WriteAllText((Join-Path $scanFolder 'two.PDF'),'fixture')
    [IO.File]::WriteAllText((Join-Path $scanFolder 'ignore.txt'),'fixture')
    $box=[pscustomobject]@{SoThung='137';Name='THÙNG 137';Path=$scanFolder;NgayBatDau='01/01/2023';NgayKetThuc='02/01/2023'}
    $first=Start-CenmBoxHistory -Box $box -Directory $historyDirectory
    Assert ($first.Record.Total -eq 2) 'Incorrect PDF total'
    Update-CenmBoxHistory -Entry $first -Uploaded 1 -Total 2
    $loaded=@(Get-CenmBoxHistory -Directory $historyDirectory)
    Assert ($loaded.Count -eq 1 -and $loaded[0].State -eq 'running' -and $loaded[0].Uploaded -eq 1) 'Progress did not persist'
    Update-CenmBoxHistory -Entry $first -Uploaded 2 -State completed
    $second=Start-CenmBoxHistory -Box $box -Directory $historyDirectory
    Update-CenmBoxHistory -Entry $second -Uploaded 1 -State failed -ErrorMessage 'Lỗi kết nối'
    $third=Start-CenmBoxHistory -Box $box -Directory $historyDirectory
    $third.Record.WorkerStartedAt='0'
    Save-CenmHistoryEntry -Entry $third
    $loaded=@(Get-CenmBoxHistory -Directory $historyDirectory)
    Assert ($loaded.Count -eq 3) 'Repeat runs overwrote history'
    Assert (@($loaded|Where-Object State -eq completed).Count -eq 1) 'Completed state missing'
    $failed=@($loaded|Where-Object State -eq failed)[0]
    Assert ($failed.Uploaded -eq 1 -and $failed.Error -eq 'Lỗi kết nối') 'Failure lost PDF count or Vietnamese error'
    Assert (@($loaded|Where-Object State -eq interrupted).Count -eq 1) 'Interrupted run counted as running/completed'
    [IO.File]::WriteAllText((Join-Path $historyDirectory 'broken.json'),'{bad json')
    $warnings=@()
    $loaded=@(Get-CenmBoxHistory -Directory $historyDirectory -WarningVariable warnings -WarningAction SilentlyContinue)
    Assert ($loaded.Count -eq 3 -and $warnings.Count -eq 1) 'Corrupt entry hid valid history'
    Assert (@(Get-ChildItem $historyDirectory -Filter '*.tmp').Count -eq 0) 'Temporary files left behind'
    'PASS: persisted progress, repeat runs, success/failure, interrupted worker, Unicode, corrupt-entry isolation.'
} finally {
    $resolved=[IO.Path]::GetFullPath($testRoot)
    $tempRoot=[IO.Path]::GetFullPath($env:TEMP).TrimEnd('\')+'\'
    if($resolved.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path $resolved -Leaf) -like 'cenm-history-*') { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
