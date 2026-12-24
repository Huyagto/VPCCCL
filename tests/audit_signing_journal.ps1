$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_audit.ps1','cenm_audit_token.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
$test=Join-Path $PSScriptRoot ('results/sign-journal-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$env:CENM_DATA_DIR=$test;$env:CENM_AUDIT_DATA_DIR=$test;$env:CENM_SIGNING_JOURNAL_ROOT=Join-Path $test 'journal';$env:CENM_RUN_LOG=$null;Initialize-CenmRuntime
$attachment=@{id='file1';name='A.pdf';type='VB'};$state=[hashtable]::Synchronized(@{Pin=$null;Results=@{};Pending=@{}})
$attempt=@{Submissions=1;SubmittedUtc=[datetime]::UtcNow.AddSeconds(-31).ToString('o');SuccessObserved=$false;PinAttempted=$true}
$script:native='UNSIGNED';$script:refreshes=0;$script:clicks=0;$script:prepare=$false;$script:dialog=$false
function Get-CenmAuditAttachmentControl {param($Action) if($script:prepare){@{state='PREPARED';button=@{'element-6066-11e4-a52e-4f735466cecf'='sign'}}}else{@{state=$script:native}}}
function Update-CenmAuditSignedDossierView {$script:refreshes++}
function Get-CenmViettelPinDialog {if($script:dialog){1}}
function Get-CenmAuditSigningSourceState {return @{state='PRESENT'}}
function Start-Sleep {param($Milliseconds,$Seconds)}
function Test-CenmVerificationConnectionError {param($Record) $Record.Exception.Message -match 'timed out'}
Write-CenmSigningJournal -RowId 101 -Attachment $attachment -ExpectedNumber 1 -Attempt $attempt -State $state -Phase uncertain
$gate=Get-CenmSigningRetryGate fixture 101 $attachment 1 $state
if($gate -ne 'PROCEED' -or $script:refreshes -ne 2 -or -not $state.PreviousPinAttempted){throw 'Unknown previous submission did not require fresh unsigned checks or preserve PIN-attempt guard'}
$attempt.SuccessObserved=$true
Write-CenmSigningJournal -RowId 101 -Attachment $attachment -ExpectedNumber 1 -Attempt $attempt -State $state -Phase uncertain
$script:refreshes=0;$gate=Get-CenmSigningRetryGate fixture 101 $attachment 1 $state
if($gate -ne 'SIGN_UNCONFIRMED' -or -not $state.JournalAwaitingAck -or $script:refreshes){throw 'Previously acknowledged signature was eligible for another submission'}
$script:native='SIGNED';$gate=Get-CenmSigningRetryGate fixture 101 $attachment 1 $state
$location=Get-CenmSigningJournalLocation 101 $attachment 1
$saved=Read-CenmStatusSnapshot $location.Path
if($gate -ne 'ALREADY_SIGNED' -or $saved.State -ne 'confirmed'){throw 'Fresh server confirmation did not finish the uncertain journal'}
$script:native='UNSIGNED';Write-CenmStatusSnapshot -Path $location.Path -Json 'malformed'
$blocked=$false;try{$null=Get-CenmSigningRetryGate fixture 101 $attachment 1 $state}catch{$blocked=$_.Exception.Message -match 'CENM_JOURNAL_UNREADABLE'}
if(-not $blocked){throw 'A corrupt newest journal fell back to an older confirmed record'}
$script:prepare=$true;$script:submittedRecorded=$false
$attachment=@{id='file2';name='B.pdf';type='VB'}
function Invoke-WebDriver {
 param($Method,$Path,$Body)
 if($Path -like '*/element/sign/click'){
  $script:clicks++;$location=Get-CenmSigningJournalLocation 102 $attachment 2;$record=Read-CenmStatusSnapshot $location.Path
  $script:submittedRecorded=$record.State -eq 'submitted'
  throw [Net.WebException]::new('fixture timed out')
 }
 throw 'Unexpected fixture command'
}
$newAttempt=@{Submissions=0;SuccessObserved=$false;PinAttempted=$false};$failed=$false
try{$null=Invoke-CenmAuditTokenSignAttempt -SessionId fixture -RowId 102 -Attachment $attachment -ExpectedNumber 2 -State $state -Key fixture -Attempt $newAttempt}catch{$failed=$true}
if(-not $failed -or $script:clicks -ne 1 -or -not $script:submittedRecorded){throw 'Signing click was replayed or not journaled before mutation'}
$saved=Read-CenmStatusSnapshot (Get-CenmSigningJournalLocation 102 $attachment 2).Path
if($saved.State -ne 'uncertain'){throw 'Lost acknowledgement did not remain durably uncertain'}
'PASS: durable pre-click record; one click after lost acknowledgement; two fresh unsigned checks before retry; acknowledged outcome never resubmitted; fresh TC completes journal; corrupt newest record blocks replay; PIN-attempt guard retained. No real signatures.'
