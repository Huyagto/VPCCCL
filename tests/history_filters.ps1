$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_history.ps1')
function Assert($Value,$Message){if(-not $Value){throw $Message}}
$records=@(
    [pscustomobject]@{BoxNumber='137';Name='THÙNG 137';Folder='Y:\File scan cũ\Đường A [1]';State='completed';Started='2023-09-22T23:59:59+07:00'},
    [pscustomobject]@{BoxNumber='137';Name='THÙNG 137';Folder='Y:\File scan cũ\Đường A [1]';State='cancelled';Started='2023-09-23T00:00:00+07:00'},
    [pscustomobject]@{BoxNumber='138';Name='THÙNG 138';Folder='Y:\Scan B';State='failed';Started='2023-09-24T12:00:00+07:00'})
Assert (@(Get-CenmFilteredHistory $records).Count -eq 3) 'Empty filter hid history'
Assert (@(Get-CenmFilteredHistory $records -Query '137').Count -eq 2) 'Box number filter failed'
Assert (@(Get-CenmFilteredHistory $records -Query 'DUONG [1]').Count -eq 2) 'Accent-insensitive literal folder filter failed'
Assert (@(Get-CenmFilteredHistory $records -Query '*').Count -eq 0) 'Search treated input as wildcard'
Assert (@(Get-CenmFilteredHistory $records -Query '137' -State cancelled).Count -eq 1) 'Combined status/query filter failed'
Assert (@(Get-CenmFilteredHistory $records -DateFrom ([datetime]::new(2023,9,22)) -DateTo ([datetime]::new(2023,9,23))).Count -eq 2) 'Date boundary excluded full day'
Assert (@(Get-CenmFilteredHistory $records -State failed -DateFrom ([datetime]::new(2023,9,24))).Count -eq 1) 'Open-ended date/status filter failed'
$caught=$null;try{Get-CenmFilteredHistory $records -DateFrom ([datetime]::new(2023,9,24)) -DateTo ([datetime]::new(2023,9,22))}catch{$caught=$_}
Assert ($null -ne $caught) 'Inverted dates not rejected'
'PASS: keyword, box, accent-insensitive literal folder, state, inclusive dates, combined filters and invalid date range.'
