$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$test=Join-Path $PSScriptRoot ('results/import-'+[guid]::NewGuid().ToString('N'))
$source=Join-Path $test 'source';$dest=Join-Path $test 'destination';$account='A'*32
$scope="progress\$account\sign\2020-01-2020-01"
$null=[IO.Directory]::CreateDirectory((Join-Path $source $scope));$null=[IO.Directory]::CreateDirectory((Join-Path $source 'BaoCao'));$null=[IO.Directory]::CreateDirectory((Join-Path $dest 'BaoCao'))
$row=[pscustomobject]@{Year=2020;Period='01/2020';Page=1;DossierId='101';DossierNumber='HS101';NotaryNumber='1';UploadStatus='UPLOADED';ContentStatus='NOT_REQUIRED';SignatureStatus='SIGNED';AttachmentNames='a.pdf';AttachmentChecks='[]';Error='';DossierDate='01/01/2020'}
$csv=Join-Path $source "$scope\source.csv";$row|Export-Csv $csv -NoTypeInformation -Encoding UTF8
[IO.File]::WriteAllText(($csv+'.progress.s001.json'),'{"State":"completed","Scope":"2020|2020|1|1|True","Count":1}')
Copy-Item $csv (Join-Path $source 'BaoCao\report.csv')
$row.DossierId='102';$row|Export-Csv (Join-Path $dest 'BaoCao\report.csv') -NoTypeInformation -Encoding UTF8
$keyA='A'*64;$keyB='B'*64;$cache="checks-$account.jsonl"
@(@{Key=$keyA;Status='SIGNED_DOSSIER';Number='1';Names=@('old.pdf')},@{Key=$keyB;Status='SIGNED_DOSSIER';Number='2';Names=@('new.pdf')})|ForEach-Object {$_|ConvertTo-Json -Compress}|Set-Content (Join-Path $source $cache) -Encoding UTF8
@{Key=$keyA;Status='RESET_SIGNED'}|ConvertTo-Json -Compress|Set-Content (Join-Path $dest $cache) -Encoding UTF8
[IO.File]::WriteAllText((Join-Path $dest 'login.dat'),'fixture-not-a-password')
$sourceHash=(Get-FileHash (Join-Path $source $cache)).Hash
$script=Join-Path $root 'legacy/cenm/Import-CenmSigningHistory.ps1'
$first=(& $script -SourceAuditRoot $source -DestinationAuditRoot $dest -SourceParallelRoot '' -ExtraReports @() -Apply)|ConvertFrom-Json
if($first.ImportedCacheKeys -ne 1 -or $first.ImportedReports -ne 1 -or $first.ImportedProgressParts -ne 1){throw 'Missing imported data'}
. (Join-Path $root 'legacy/cenm/cenm_audit.ps1')
$loaded=Open-CenmAuditCheckCache (Join-Path $dest $cache)
if($loaded.Signed.ContainsKey($keyA) -or -not $loaded.Signed.ContainsKey($keyB)){throw 'Import revived a destination reset or lost source history'}
if([IO.File]::ReadAllText((Join-Path $dest 'login.dat')) -ne 'fixture-not-a-password' -or (Get-FileHash (Join-Path $source $cache)).Hash -ne $sourceHash){throw 'Credentials or source modified'}
$second=(& $script -SourceAuditRoot $source -DestinationAuditRoot $dest -SourceParallelRoot '' -ExtraReports @() -Apply)|ConvertFrom-Json
if($second.ImportedCacheKeys -or $second.ImportedReports -or $second.ImportedProgressParts){throw 'Repeated import created duplicates'}
if(@(Get-ChildItem (Join-Path $dest 'BaoCao') -Filter '*.csv').Count -ne 2){throw 'Conflicting report name overwritten'}
if(-not (Test-Path (Join-Path $first.Backup ('destination-before/'+$cache)))){throw 'Destination cache backup missing'}
'PASS: progress/checkpoints imported, report conflict preserved, destination reset retained, cache union deduplicated, idempotent rerun, source and credentials untouched, backup retained.'
