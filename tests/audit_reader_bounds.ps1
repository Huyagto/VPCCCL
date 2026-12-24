$ErrorActionPreference='Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'legacy/cenm/cenm_prefetch.ps1')
$rows=@(foreach($i in 101..140){@{id=[string]$i;number=('HS'+$i)}})
$cursor=@{Page=1;Total=4;CurrentId='105';DoneIds=@('101','102','103','104');RowCount=40}
$seen=@{};$scope='fixture'
$one=@(Get-CenmReaderCandidates $rows $cursor 1 $seen $scope 1)
$two=@(Get-CenmReaderCandidates $rows $cursor 1 $seen $scope 2)
if(@($one+$two|Where-Object {$_.id -le 105 -or $_.id -gt 117}).Count){throw 'Reader passed current/done/look-ahead bound'}
if(@($one|Where-Object {$_.id -in $two.id}).Count){throw 'Reader lanes overlap'}
if(@(Get-CenmReaderCandidates $rows $cursor 2 $seen $scope 1).Count){throw 'Reader navigated to next page before budget was available'}
foreach($row in $one+$two){$seen[$scope+'|'+$row.id]=$true}
if(@(Get-CenmReaderCandidates $rows $cursor 1 $seen $scope 1).Count -or @(Get-CenmReaderCandidates $rows $cursor 1 $seen $scope 2).Count){throw 'Idle readers repeated inspected work'}
$cursor.CurrentId='138';$cursor.DoneIds=@(101..137|ForEach-Object {[string]$_})
$next=@(Get-CenmReaderCandidates $rows $cursor 2 @{} $scope 1)+@(Get-CenmReaderCandidates $rows $cursor 2 @{} $scope 2)
if($next.Count -gt 9){throw 'Next-page look-ahead exceeded available budget'}
$big=@(@{id='1234567890123456789012345678901';number='big'})
$cursor.CurrentId='different';$cursor.DoneIds=@()
if(@(Get-CenmReaderCandidates $big $cursor 1 @{} $scope 2).Count -ne 1){throw 'Large dossier ID parity overflowed'}
'PASS: disjoint lanes, current/completed dossier refusal, twelve-row budget, next-page gating, idle no-work and long numeric IDs.'
