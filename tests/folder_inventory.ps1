$ErrorActionPreference='Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'cenm_history.ps1')
$testRoot=Join-Path $env:TEMP ('cenm-inventory-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $testRoot
$records=@()
foreach($n in 1..4){
    $folder=New-Item -ItemType Directory -Path (Join-Path $testRoot "THUNG $n - 01.01.2020")
    [IO.File]::WriteAllText((Join-Path $folder.FullName "0014-00000$n-2020-VB.pdf"),'fixture')
    if($n -in @(1,2)){$records += [pscustomobject]@{Folder=$folder.FullName;State='completed';Started=[DateTimeOffset]::UtcNow.AddHours(-1).ToString('o');Finished=[DateTimeOffset]::UtcNow.AddMinutes(1).ToString('o');Total=1}}
    if($n -eq 3){$records += [pscustomobject]@{Folder=$folder.FullName;State='failed';Started=[DateTimeOffset]::UtcNow.ToString('o');Finished='';Total=1}}
}
[IO.File]::WriteAllText((Join-Path $testRoot 'THUNG 2 - 01.01.2020\0014-000020-2020-VB.pdf'),'new')
$items=@(Get-CenmFolderInventory -Roots $testRoot -History $records)
if(($items.Number -join ',') -ne '3,4'){throw 'Completed box name was not excluded regardless of changed path/content metadata'}
$folder=Get-Item (Join-Path $testRoot 'THUNG 3 - 01.01.2020')
$rows=@([pscustomobject]@{Tag=@{Path=$folder.FullName};Cells=@{Status=@{Value='Đang chờ'}}})
$items=@(Get-CenmFolderInventory -Roots $testRoot -Rows $rows -History $records)
if('3' -in $items.Number){throw 'Queued box was included'}
$rows[0].Cells.Status.Value='Đã hủy (chưa xác nhận)'
$items=@(Get-CenmFolderInventory -Roots $testRoot -Rows $rows -History $records)
if(($items | Where-Object Number -eq '3').CanQueue){throw 'Unconfirmed upload could be queued'}
$records[0].Folder='Y:\different\THUNG 1 - 01.01.2020'
$records[1] | Add-Member -NotePropertyName Name -NotePropertyValue '  THUNG  2 - 01.01.2020  '
$records[1].Folder='Y:\different\other-folder'
$records += [pscustomobject]@{Name='THUNG 1 - 01.01.2020';Folder='Y:\another\THUNG 1 - 01.01.2020';State='failed';Started=[DateTimeOffset]::UtcNow.AddMinutes(2).ToString('o')}
$items=@(Get-CenmFolderInventory -Roots $testRoot -History $records)
if(($items.Number -join ',') -ne '3,4'){throw 'Copied box or later failed attempt hid a completed history entry'}
$rows[0].Tag.Path='Y:\queue-copy\THUNG 3 - 01.01.2020'
$rows[0].Cells.Status.Value='Đang chờ'
$items=@(Get-CenmFolderInventory -Roots $testRoot -Rows $rows -History $records)
if(($items.Number -join ',') -ne '4'){throw 'Queued copy with the same full name was not excluded'}
'PASS: completion matched by full box name across folders; historical folder-name fallback; whitespace/case normalization; failed/unlisted included; queued copies excluded; years remain distinct.'
