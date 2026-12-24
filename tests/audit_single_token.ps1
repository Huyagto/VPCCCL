$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($name in @('cenm_runtime.ps1','cenm_batch.ps1','cenm_audit.ps1','cenm_audit_token.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $name)}
$script:mutexName='Local\CenmSingleTokenFixture-'+[guid]::NewGuid().ToString('N')
$script:originalEnter=${function:Enter-CenmAuditTokenLease}
$script:leases=@();$script:refreshes=0;$script:coreCalls=0;$script:fail=$false;$script:cancel=$false
function Write-CenmLog {}
function Write-CenmAuditProgress {}
function Assert-CenmNotCancelled {}
function Enter-CenmAuditTokenLease {param($SessionId,$RowId) $l=& $script:originalEnter -SessionId $SessionId -RowId $RowId -MutexName $script:mutexName;$script:leases+=@($l);return $l}
function Restore-CenmAuditDownloadPosition {}
function Select-CenmDossierRow {
 param($SessionId,$RowId,[switch]$ForceReload,[switch]$UseObservedLoad)
 if(-not $script:state.DossierLease.Owned -or $script:state.DossierLease.FreshRead){throw 'Dossier read outside its fresh exclusive lease'}
 if($script:cancel){throw (New-CenmCancellationError)}
 if($script:fail){throw 'fixture load error'}
 return $true
}
function Click-CenmNotarizationTab {}
function Get-CenmSelectedCC {return '000001'}
function Get-CenmAuditAttachments {return @{files=@(@{id='fixture';name='fixture.pdf';tcSigned=$false;revision=@('revision')})}}
function Update-CenmAuditSignedDossierView {$script:refreshes++}
function Invoke-CenmAuditTokenSignCore {param($SessionId,$RowId,$Attachment,$ExpectedNumber,$State) $script:coreCalls++;return 'SIGNED'}
$script:state=@{Results=@{};Pending=@{};FastSingleChrome=$true}
function Run-Dossier {
 $row=@{id='101';number='HS101';notaryNumber='000001';date='02/01/2020'}
 $result=Get-CenmAuditResult -Year 2020 -Period '01/2020' -Page 1 -Row $row
 Invoke-CenmAuditDossier -SessionId fixture -Row $row -Result $result -DownloadDirectory $PSScriptRoot -Position @{} -Downloads @{NeedsReset=$false} -Token $script:state -SignOnly
 if($script:state.DossierLease -or $script:leases[-1].Owned){throw 'Mutex not released'}
 return $result
}
$r=Run-Dossier
if($r.SignatureStatus -ne 'SIGNED' -or $script:coreCalls -ne 1 -or $script:refreshes -ne 0){throw ('Single-Chrome path failed: '+$r.Error)}
$script:fail=$true;$null=Run-Dossier;$script:fail=$false
$script:cancel=$true
try{$null=Run-Dossier;throw 'Expected cancellation'}catch{if(-not (Test-CenmCancelledRecord $_)){throw}}
$script:cancel=$false
if($script:state.DossierLease -or $script:leases[-1].Owned){throw 'Cancellation kept mutex'}
$lease=Enter-CenmAuditTokenLease fixture '101'
try{
 foreach($fresh in @($false,$true)){
  $lease.FreshRead=$fresh
  try{$null=Invoke-CenmAuditTokenSign -SessionId fixture -RowId 'wrong' -State @{DossierLease=$lease};throw 'Expected mismatch rejection'}catch{if($_.Exception.Message -eq 'Expected mismatch rejection'){throw}}
 }
}finally{Exit-CenmAuditTokenLease $lease}
$null=Invoke-CenmAuditTokenSign -SessionId fixture -RowId '102' -State @{Results=@{};Pending=@{}}
if($script:refreshes -ne 1){throw 'Non-exclusive fallback skipped its freshness reload'}
'PASS: exclusive fresh dossier read, no duplicate pre-sign reload, mismatched row refused, release on error/cancel, parallel fallback refresh. Fixture token only.'
