$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_batch.ps1','cenm_audit.ps1','cenm_audit_token.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
$test=Join-Path $PSScriptRoot ('results/empty-source-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$env:CENM_DATA_DIR=$test;$env:CENM_AUDIT_DATA_DIR=$test;$env:CENM_SIGNING_JOURNAL_ROOT=Join-Path $test 'journal';$env:CENM_RUN_LOG=$null
Initialize-CenmRuntime
function Assert-CenmNotCancelled {}
function Start-Sleep {param($Seconds,$Milliseconds)}
function Get-CenmViettelPinDialog {}
function Update-CenmAuditSignedDossierView {$script:refreshes++}
function Get-CenmAuditAttachmentControl {return @{state=$script:native}}
function Get-CenmAuditSigningSourceState {$script:sourceReads++;return @{state=$script:source}}
function Invoke-WebDriver {$script:unexpectedCommands++;throw 'No signing command may be sent by this test'}
$script:native='UNSIGNED';$script:source='EMPTY';$script:sourceReads=0;$script:refreshes=0;$script:unexpectedCommands=0
$attachment=@{id='file1';name='fixture.pdf'}
$state=@{Pin='';Results=@{};Pending=@{}}
$attempt=@{Submissions=1;SubmittedUtc=[datetime]::UtcNow.AddMinutes(-1).ToString('o');SuccessObserved=$false;PinAttempted=$true}
Write-CenmSigningJournal -RowId 101 -Attachment $attachment -ExpectedNumber 1 -Attempt $attempt -State $state -Phase uncertain
$outcome=Invoke-CenmAuditTokenSignCore fixture 101 $attachment 1 $state
Assert ($outcome -eq 'SOURCE_FILE_EMPTY' -and $script:unexpectedCommands -eq 0 -and $script:refreshes -eq 2 -and $state.LastSigningError -match 'CENM_SOURCE_EMPTY') 'Empty source was retried or original journal was not rechecked'
Assert $state.PreviousPinAttempted 'Source check cleared the previous PIN guard'
Assert ((Read-CenmStatusSnapshot (Get-CenmSigningJournalLocation 101 $attachment 1).Path).State -eq 'uncertain') 'Empty source was falsely confirmed'
$script:source='UNAVAILABLE';$caught=$null
try{Invoke-CenmAuditTokenSignCore fixture 101 $attachment 1 $state}catch{$caught=$_}
Assert ($caught -and (Test-CenmVerificationConnectionError $caught) -and $script:unexpectedCommands -eq 0) 'Unverified source allowed another submission'
$script:source='PRESENT'
Assert ((Get-CenmSigningRetryGate fixture 101 $attachment 1 $state) -eq 'PROCEED') 'Restored source remained permanently blocked'
$script:native='SIGNED';$before=$script:sourceReads
Assert ((Get-CenmSigningRetryGate fixture 101 $attachment 1 $state) -eq 'ALREADY_SIGNED' -and $script:sourceReads -eq $before) 'Fresh server TC confirmation was overridden by source diagnosis'
Assert ((Read-CenmStatusSnapshot (Get-CenmSigningJournalLocation 101 $attachment 1).Path).State -eq 'confirmed') 'Fresh confirmed result did not close journal'
'PASS: old uncertain journal blocks empty source without another signing call; requires two fresh reads and source verification; preserves PIN guard; restored source may proceed; actual server TC confirmation wins. No server/signatures.'
