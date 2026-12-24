$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_dates.ps1')
. (Join-Path $root 'legacy/cenm/cenm_history.ps1')
$testRoot=Join-Path $env:TEMP ('cenm-years-'+[guid]::NewGuid().ToString('N'))
$boxes=@()
foreach($year in @(2020,2023)){
    $yearRoot=Join-Path $testRoot "NAM $year"
    $folder=New-Item -ItemType Directory -Path (Join-Path $yearRoot "THUNG 30 - 01.01.$year") -Force
    [IO.File]::WriteAllText((Join-Path $folder.FullName "0014-000001-$year-VB.pdf"),'fixture')
    $boxes+=Get-CenmBox -SoThung 30 -RootPath $yearRoot
}
if($boxes.Count -ne 2 -or $boxes[0].Path -eq $boxes[1].Path){throw 'Same number across years was merged'}
$records=@([pscustomobject]@{Folder=$boxes[0].Path;State='completed';Started=[DateTimeOffset]::UtcNow.AddHours(-1).ToString('o');Finished=[DateTimeOffset]::UtcNow.AddMinutes(1).ToString('o');Total=1})
$items=@(Get-CenmFolderInventory -Roots @((Split-Path $boxes[0].Path),(Split-Path $boxes[1].Path)) -History $records)
if($items.Count -ne 1 -or $items[0].Path -ne $boxes[1].Path){throw 'Completion in 2020 incorrectly completed box 30 in 2023'}
$null=New-Item -ItemType Directory -Path (Join-Path (Split-Path $boxes[0].Path) 'THUNG 30 - 02.01.2020')
$duplicate=$false
try{Get-CenmBox -SoThung 30 -RootPath (Split-Path $boxes[0].Path)}catch{$duplicate=$_.Exception.Message -match 'Co nhieu thu muc'}
if(-not $duplicate){throw 'Duplicate box number within a year was accepted'}
'PASS: same box number across years remains distinct; completion stays in its year; duplicates within a year are rejected.'
$mixed=Join-Path $testRoot 'mixed'
foreach($year in @(2020,2023)){
    $folder=New-Item -ItemType Directory -Path (Join-Path $mixed "THUNG 30 - 01.01.$year") -Force
    $box=Get-CenmBox -FolderPath $folder.FullName
    if($box.Year -ne $year){throw 'Exact mixed-year selection resolved the wrong year'}
    $byYear=Get-CenmBox -SoThung 30 -RootPath $mixed -Year $year
    if($byYear.Path -ne $folder.FullName){throw 'Year-qualified selection resolved the wrong folder'}
}
$null=New-Item -ItemType Directory -Path (Join-Path $mixed 'THUNG 30 - 02.01.2020')
$duplicate=$false
try{Get-CenmBox -FolderPath (Join-Path $mixed 'THUNG 30 - 01.01.2020')}catch{$duplicate=$_.Exception.Message -match 'Co nhieu thu muc'}
if(-not $duplicate){throw 'Same-year duplicate in mixed folder was accepted'}
'PASS: same-number mixed-year siblings select independently by exact path/year; same-year duplicates rejected.'
