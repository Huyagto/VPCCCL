$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($name in @('cenm_runtime.ps1','cenm_audit.ps1','cenm_prefetch.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $name)}
$env:CENM_PREFETCH_ROOT=Join-Path $PSScriptRoot ('results/prefetch-'+[guid]::NewGuid().ToString('N'))
$env:CENM_PREFETCH_RUN=[guid]::NewGuid().ToString('N');$env:CENM_ACCOUNT_KEY='A'*32
function Write-CenmLog {}
function Assert($value,$message){if(-not $value){throw $message}}
$row=@{id='101';number='HS101';date='02/01/2020';notaryNumber='000001'}
function Publish($files){$null=Write-CenmPrefetchObservation -Row $row -Number '1' -Files @($files) -DateFrom '01/01/2020' -DateTo '31/01/2020'}
function Read-Entry {Read-CenmPrefetchObservation -Row $row -DateFrom '01/01/2020' -DateTo '31/01/2020'}
Publish @();$entry=Read-Entry;Assert ($entry.Kind -eq 'EMPTY') 'No-file observation missing'
$result=Get-CenmAuditResult -Year 2020 -Period '01/2020' -Page 1 -Row $row
Assert (Set-CenmPrefetchResult -Result $result -Entry $entry -Totals @{}) 'Empty result not used'
Assert ($result.SignatureStatus -eq 'NO_FILE') 'Empty dossier incorrectly became a signing job'
Publish @(@{id='f1';name='signed.pdf';tcSigned=$true});$entry=Read-Entry
Assert ($entry.Kind -eq 'SIGNED') 'Signed observation missing'
$totals=@{AlreadySigned=0;SignedDossierSkips=0}
Assert (Set-CenmPrefetchResult -Result $result -Entry $entry -Totals $totals) 'Signed result not used'
Assert ($totals.AlreadySigned -eq 1 -and $result.AttachmentChecks -match 'READ_AHEAD') 'Read-ahead counters/provenance lost'
Publish @(@{id='f1';name='unsigned.pdf';tcSigned=$false});$entry=Read-Entry
Assert ($entry.Kind -eq 'PENDING' -and -not (Set-CenmPrefetchResult -Result $result -Entry $entry -Totals $totals)) 'Unsigned dossier skipped'
Publish @(@{id='f1';name='unknown.pdf';tcSigned=1});Assert ((Read-Entry).Kind -eq 'PENDING') 'Non-boolean signature accepted'
Publish @(@{id='f1';name='signed.pdf';tcSigned=$true})
$run=$env:CENM_PREFETCH_RUN;$env:CENM_PREFETCH_RUN=[guid]::NewGuid().ToString('N');Assert (-not (Read-Entry)) 'Observation from previous run used';$env:CENM_PREFETCH_RUN=$run
$env:CENM_ACCOUNT_KEY='B'*32;Assert (-not (Read-Entry)) 'Other account used';$env:CENM_ACCOUNT_KEY='A'*32
$row.notaryNumber='000002';Assert (-not (Read-Entry)) 'Different notary number used';$row.notaryNumber='000001'
$row.date='03/01/2020';Assert (-not (Read-Entry)) 'Different dossier date used';$row.date='02/01/2020'
$entry=Read-Entry;$entry.Utc=[datetime]::UtcNow.AddMinutes(-6).ToString('o')
Write-CenmStatusSnapshot -Path (Get-CenmPrefetchObservationPath $row) -Json ($entry|ConvertTo-Json -Depth 8 -Compress)
Assert (-not (Read-Entry)) 'Expired observation used'
Publish @(@{id='f1';name='signed.pdf';tcSigned=$true})
$path=Get-CenmPrefetchObservationPath $row
$bad=Join-Path ([IO.Path]::GetDirectoryName($path)) ([IO.Path]::GetFileName($path)+'.s0999999999999999999-00000000000000000000000000000000.json')
[IO.File]::WriteAllText($bad,'incomplete')
Assert (-not (Read-Entry)) 'Corrupt newest observation fell back to an older signed state'
Write-CenmPrefetchCursor -DateFrom '01/01/2020' -DateTo '31/01/2020' -Page 2 -Total 3 -DoneIds @('101') -CurrentId '102' -RowCount 40
$cursor=Read-CenmPrefetchCursor;Assert ($cursor.Page -eq 2 -and $cursor.CurrentId -eq '102' -and $cursor.RowCount -eq 40) 'Resume cursor lost'
'PASS: signed/empty skips, pending/ambiguous fallback, account/run/date/number/expiry isolation, corrupt-state refusal, cursor and portable storage.'
