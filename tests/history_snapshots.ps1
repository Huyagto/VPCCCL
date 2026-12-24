$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_history.ps1')
Add-Type -Path (Join-Path $root 'legacy/cenm/CenmHistoryReader.cs') -ReferencedAssemblies System.dll,System.Core.dll,System.Web.Extensions.dll
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
$testRoot=Join-Path $root ('tests\results\history-snapshots-'+[guid]::NewGuid().ToString('N'))
$folder=Join-Path $testRoot 'THUNG 50'
$null=[IO.Directory]::CreateDirectory($folder)
[IO.File]::WriteAllText((Join-Path $folder 'one.pdf'),'fixture')
[IO.File]::WriteAllText((Join-Path $folder 'two.pdf'),'fixture')
$directory=Join-Path $testRoot 'history'
$firstLock=$null;$secondLock=$null
try {
    $entry=Start-CenmBoxHistory -Box @{SoThung='50';Name='THUNG 50';Path=$folder;NgayBatDau='19/04/2021';NgayKetThuc='19/04/2021'} -Directory $directory
    $original=$entry.Path
    $originalBytes=[IO.File]::ReadAllText($original)
    $firstLock=[IO.File]::Open($original,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    Update-CenmBoxHistory $entry -Uploaded 1 -Total 2
    Assert ($entry.Path -ne $original) 'History attempted to replace the locked canonical file'
    $secondLock=[IO.File]::Open($entry.Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
    Update-CenmBoxHistory $entry -Uploaded 2 -State completed
    $records=@(Get-CenmBoxHistory -Directory $directory)
    Assert ($records.Count -eq 1 -and $records[0].Uploaded -eq 2 -and $records[0].State -eq 'completed') 'Retained snapshots duplicated the run or lost its last progress'
    Assert ([IO.File]::ReadAllText($original) -eq $originalBytes) 'History overwrote the previous good snapshot'
    $page=[CenmHistoryCursor]::new($directory,'','all',$null,$null).ReadNextAsync(50).GetAwaiter().GetResult()
    Assert ($page.Records.Count -eq 1 -and $page.Records[0].State -eq 'completed' -and $page.Records[0].Uploaded -eq 2) 'Paged history did not choose the latest snapshot'
    $pending=@(Get-CenmFolderInventory -Roots $testRoot -History $records)
    Assert ($pending.Count -eq 0) 'Snapshot history caused a completed box to be queued again'
    [IO.File]::WriteAllText((Join-Path $directory ($entry.Record.Id+'.r999999999999.json')),'{corrupt')
    $page=[CenmHistoryCursor]::new($directory,'','all',$null,$null).ReadNextAsync(50).GetAwaiter().GetResult()
    Assert ($page.Records.Count -eq 1 -and $page.Records[0].Uploaded -eq 2 -and $page.Errors -eq 1) 'A corrupt later snapshot hid the last valid history'
    $records=@(Get-CenmBoxHistory -Directory $directory -WarningAction SilentlyContinue)
    Assert ($records.Count -eq 1 -and $records[0].Uploaded -eq 2) 'Folder inventory history did not recover from a corrupt snapshot'
    Assert (@(Get-ChildItem -LiteralPath $directory -Filter '*.tmp').Count -eq 0) 'History left unpublished temporary files'
    'PASS: updates succeed while old history files deny replacement/deletion; previous bytes intact; latest progress retained; one logical run; paged/corrupt-snapshot recovery; completed box excluded.'
} finally {
    if($secondLock){$secondLock.Dispose()};if($firstLock){$firstLock.Dispose()}
    $resolved=[IO.Path]::GetFullPath($testRoot)
    $allowed=[IO.Path]::GetFullPath((Join-Path $root 'tests\results')).TrimEnd('\')+'\'
    if($resolved.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path $resolved -Leaf) -like 'history-snapshots-*'){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
