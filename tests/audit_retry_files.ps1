$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_audit.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
function Assert-CenmNotCancelled {}
function Test-CenmCancelRequested {$false}
function Test-CenmVerificationConnectionError {$false}
function Select-CenmDossierRow {$true}
function Click-CenmNotarizationTab {}
function Enter-CenmAuditTokenLease {param($SessionId,$RowId) @{Owned=$true;SessionId=$SessionId;RowId=$RowId}}
function Exit-CenmAuditTokenLease {}
function Write-CenmLog {}
function Get-CenmAuditAttachments {return @{number='001';files=$script:files}}
function Invoke-CenmAuditTokenSign {param($Attachment) $script:submitted.Add($Attachment.id);'SIGNED'}
$row=@{id='101';number='HS101';date='02/09/2020'}
$script:submitted=[Collections.Generic.List[string]]::new()
$script:files=@(@{id='a';name='A.pdf';type='VB';tcSigned=$true},@{id='b';name='B.pdf';type='VB'},@{id='c';name='C.pdf';type='VB'})
function Run-Selected($Names){
 $script:submitted.Clear();$result=Get-CenmAuditResult -Year 2020 -Period '09/2020' -Page 1 -Row $row
 $totals=@{SignedFiles=0;FailedFiles=0;AlreadySigned=0}
 Invoke-CenmAuditDossier -SessionId fixture -Row $row -Result $result -Downloads @{NeedsReset=$false} -Token @{FastSingleChrome=$true} -Totals $totals -SignOnly -RetryAttachmentNames $Names
 return $result
}
$result=Run-Selected @('B.pdf')
$checks=@($result.AttachmentChecks|ConvertFrom-Json)
if(($script:submitted -join ',') -ne 'b' -or $checks.Count -ne 1 -or -not $checks[0].TargetedRetry -or $result.AttachmentNames -ne 'B.pdf'){throw 'Selected file mask was not enforced'}
$result=Run-Selected @('B','B.pdf')
if(($script:submitted -join ',') -ne 'b'){throw 'Duplicate filename aliases created multiple submissions'}
$result=Run-Selected @('')
if($script:submitted.Count -or -not $result.Error){throw 'An empty selected filename widened the signing scope'}
$result=Run-Selected @('missing.pdf')
if($script:submitted.Count -or -not $result.Error){throw 'Missing selected attachment signed another file'}
$script:files+=@{id='b2';name='B';type='VB'}
$result=Run-Selected @('B.pdf')
if($script:submitted.Count -or -not $result.Error){throw 'Ambiguous selected filename signed another file'}
$script:files=@(@{id='b';name='B.pdf';type='VB';tcSigned=$true})
$result=Run-Selected @('B')
if($script:submitted.Count -or $result.SignatureStatus -ne 'ALREADY_SIGNED'){throw 'A freshly signed target was signed twice'}
'PASS: only selected unsigned file submitted; other pending files untouched; missing/ambiguous names blocked; already-signed target skipped; targeted report metadata retained. No Chrome or real signatures.'
