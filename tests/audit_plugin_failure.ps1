$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_batch.ps1','cenm_audit.ps1','cenm_audit_token.ps1','cenm_audit_resume.ps1','cenm_audit_retry.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
function Assert-CenmNotCancelled {}
function Test-CenmCancelRequested {$false}
function Write-CenmAuditProgress {}
function Restore-CenmApprovedYtsPin {}
function Get-CenmSigningRetryGate {'PROCEED'}
function Start-CenmAuditNativeRefreshObservation {}
function Get-CenmAuditSigningSourceState {return @{state='PRESENT'}}
function Write-CenmSigningJournal {param($Phase) $script:phases+=@($Phase)}
function Write-CenmLog {param($Event,$Data) if($Event -eq 'AUDIT_PLUGIN_ERROR'){$script:pluginLog=$Data}}
function Get-CenmAuditAttachmentControl {return @{state='PREPARED';button=@{'element-6066-11e4-a52e-4f735466cecf'='sign'}}}
$script:notice='Ký số thất bại, Kiểm tra lại Thư mục YTS Log trong Roaming - Error  :1'
$script:clicks=0;$script:phases=@()
function Invoke-WebDriver {
 param($Method,$Path,$Body)
 if($Path.EndsWith('/click')){$script:clicks++;return}
 if($Path.EndsWith('/alert/text')){return $script:notice}
 if($Path.EndsWith('/alert/accept')){$script:accepted++;return}
 throw "Unexpected command: $Method $Path"
}
$state=@{Pending=@{};Results=@{};Pin=''}
$attachment=@{id='file';name='fixture.pdf'}
$outcome=Invoke-CenmAuditTokenSignCore fixture '101' $attachment '001' $state
Assert ($outcome -eq 'PLUGIN_ERROR' -and $script:clicks -eq 1) 'Explicit YTS rejection was retried or treated as unknown acknowledgement'
Assert ($state.LastSigningError.Contains($script:notice) -and $script:pluginLog.Code -eq '1') 'Original YTS error/code not retained'
Assert (($script:phases -join ',') -eq 'submitted,uncertain') 'Plugin error discarded the durable uncertain-submission record'
function Get-CenmSigningRetryGate {'ALREADY_SIGNED'}
$next=Invoke-CenmAuditTokenSignCore fixture '102' @{id='other';name='other.pdf'} '002' $state
Assert ($next -eq 'ALREADY_SIGNED' -and -not $state.LastSigningError -and $script:clicks -eq 1) 'Previous plugin failure leaked into an already-signed file'
function Get-CenmSigningRetryGate {'PROCEED'}
function Get-CenmAuditSigningSourceState {return @{state='EMPTY'}}
$empty=Invoke-CenmAuditTokenSignCore fixture '103' @{id='empty';name='empty.pdf'} '003' $state
Assert ($empty -eq 'SOURCE_FILE_EMPTY' -and $state.LastSigningError -match 'CENM_SOURCE_EMPTY' -and $script:clicks -eq 2) 'Explicit rejection with empty source triggered another signing attempt'
$oldNotice=$script:notice
$script:notice='Ký số thất bại (plugin trả về rỗng). Kiểm tra Token/PIN/serial/ Tắt phần mềm diệt viruts và thư mục YTS Log trong Roaming'
$before=$script:accepted
function Get-CenmAuditSigningSourceState {return @{state='PRESENT'}}
$pluginEmpty=Invoke-CenmAuditTokenSignCore fixture '104' @{id='plugin-empty';name='valid.pdf'} '004' $state
Assert ($pluginEmpty -eq 'PLUGIN_ERROR' -and $script:pluginLog.Code -eq 'EMPTY_PLUGIN_RESULT' -and $script:accepted -eq ($before+1) -and $script:clicks -eq 3) 'Empty plugin response was left open, retried, or confused with an empty PDF'
function Get-CenmAuditSigningSourceState {return @{state='EMPTY'}}
$sourceEmpty=Invoke-CenmAuditTokenSignCore fixture '105' @{id='source-empty';name='empty.pdf'} '005' $state
Assert ($sourceEmpty -eq 'SOURCE_FILE_EMPTY' -and $script:accepted -eq ($before+2) -and $script:clicks -eq 4) 'Plugin empty response with independently empty PDF was not skipped'
Assert (-not (Test-CenmAuditPluginFailureNotice 'Ký số thành công') -and -not (Test-CenmAuditPluginFailureNotice 'Thông báo không xác định')) 'Unrelated notice was accepted as plugin failure'
$script:notice=$oldNotice
$script:notice='Không đọc được serial Token. Vui lòng cắm đúng thiết bị và chọn chứng thư số.'
$before=$script:accepted;$beforeClicks=$script:clicks;$notReady=$null
try{Invoke-CenmAuditTokenSignCore fixture '107' @{id='device';name='device.pdf'} '007' $state}catch{$notReady=$_}
Assert ($notReady -and $notReady.Exception.Message -match 'CENM_TOKEN_NOT_READY' -and $script:accepted -eq ($before+1) -and $script:clicks -eq ($beforeClicks+1) -and $script:phases[-1] -eq 'uncertain') 'Unavailable Token was retried, skipped, left open or lost its journal'
$script:notice=$oldNotice

function Enter-CenmAuditTokenLease {param($SessionId,$RowId) @{Owned=$true;SessionId=$SessionId;RowId=$RowId}}
function Exit-CenmAuditTokenLease {}
function Select-CenmDossierRow {$true}
function Click-CenmNotarizationTab {}
function Get-CenmViettelPinDialog {}
$actualAttempt=${function:Invoke-CenmAuditTokenSignAttempt}
$actualControl=${function:Get-CenmAuditAttachmentControl}
function Get-CenmAuditAttachmentControl {return @{state='UNSIGNED'}}
foreach($retryOutcome in @('PLUGIN_ERROR','SOURCE_FILE_EMPTY')){
 $script:attemptCalls=0;$script:retryOutcome=$retryOutcome
 function Invoke-CenmAuditTokenSignAttempt {param($Attempt,$State) $script:attemptCalls++;$Attempt.Submissions++;if($script:attemptCalls -eq 1){return 'SIGN_UNCONFIRMED'};$State.LastSigningError='fixture retry failure';return $script:retryOutcome}
 $retryState=@{Pending=@{};Results=@{};Pin=''}
 $retryResult=Invoke-CenmAuditTokenSignCore fixture '106' @{id='retry';name='retry.pdf'} '006' $retryState
 Assert ($retryResult -eq $retryOutcome -and $script:attemptCalls -eq 2) 'Explicit failure on second attempt was lost and made automatically retryable'
}
${function:Invoke-CenmAuditTokenSignAttempt}=$actualAttempt
${function:Get-CenmAuditAttachmentControl}=$actualControl
function Get-CenmSelectedCC {'001'}
function Get-CenmAuditAttachments {return @{number='001';files=@(@{id='file';name='fixture.pdf';type='VB'})}}
function Invoke-CenmAuditTokenSign {param($State) $State.LastSigningError='CENM_PLUGIN_ERROR: '+$script:notice;'PLUGIN_ERROR'}
$row=@{id='101';number='HS101';date='26/03/2025'}
$result=Get-CenmAuditResult -Year 2025 -Period '03/2025' -Page 1 -Row $row
$totals=@{SignedFiles=0;FailedFiles=0;AlreadySigned=0}
Invoke-CenmAuditDossier fixture $row $result $PSScriptRoot @{} @{NeedsReset=$false} @{FastSingleChrome=$true} -Totals $totals -SignOnly
$check=@($result.AttachmentChecks|ConvertFrom-Json)[0]
Assert ($result.SignatureStatus -eq 'PLUGIN_ERROR' -and $result.Error.Contains($script:notice) -and $check.Error.Contains($script:notice) -and $totals.FailedFiles -eq 1) 'Dossier report lost plugin rejection'
function Invoke-CenmAuditTokenSign {throw 'CENM_TOKEN_NOT_READY: Không đọc được serial Token. Vui lòng cắm đúng thiết bị và chọn chứng thư số.'}
$deviceResult=Get-CenmAuditResult -Year 2025 -Period '03/2025' -Page 1 -Row $row
$deviceTotals=@{SignedFiles=0;FailedFiles=0;AlreadySigned=0}
Invoke-CenmAuditDossier fixture $row $deviceResult $PSScriptRoot @{} @{NeedsReset=$false} @{FastSingleChrome=$true} -Totals $deviceTotals -SignOnly
Assert ($deviceResult.SignatureStatus -eq 'TOKEN_NOT_READY' -and $deviceResult.Error -match 'CENM_TOKEN_NOT_READY' -and $deviceTotals.FailedFiles -eq 1 -and -not (Test-CenmAuditRowComplete $deviceResult)) 'Unavailable Token was confused with missing PDF or server permission'
function Invoke-CenmAuditTokenSign {param($State) $State.LastSigningError='CENM_SOURCE_EMPTY: source is empty';'SOURCE_FILE_EMPTY'}
$emptyResult=Get-CenmAuditResult -Year 2025 -Period '03/2025' -Page 1 -Row $row
$emptyTotals=@{SignedFiles=0;FailedFiles=0;AlreadySigned=0}
Invoke-CenmAuditDossier fixture $row $emptyResult $PSScriptRoot @{} @{NeedsReset=$false} @{FastSingleChrome=$true} -Totals $emptyTotals -SignOnly
Assert ($emptyResult.SignatureStatus -eq 'SOURCE_FILE_EMPTY' -and -not $emptyResult.Error -and $emptyTotals.FailedFiles -eq 0 -and $emptyTotals.SignedFiles -eq 0 -and (Test-CenmAuditRowComplete $emptyResult)) 'Empty source must be explicitly skipped without failure or signed credit'
$test=Join-Path $PSScriptRoot ('results/plugin-failure-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
function Invoke-CenmReadWithRecovery {param($Operation) & $Operation}
function Set-CenmAuditPeriod {return @{page=1;total=1;rows=@(@{id='101';number='HS101';date='26/03/2025'})}}
$emptyReport=Join-Path $test 'empty.csv'
Invoke-CenmAudit fixture -FromYear 2025 -ToYear 2025 -FirstMonth 3 -LastMonth 3 -ReportPath $emptyReport -DownloadDirectory $test -SignOnly -Resume
$latest=@(Get-CenmAuditLatestRows $emptyReport)
Assert ($latest.Count -eq 1 -and (Test-CenmAuditRowComplete $latest[0]) -and $latest[0].SignatureStatus -eq 'SOURCE_FILE_EMPTY') 'Empty source kept period incomplete'
$assembly=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.10.13.exe'))
$verified=$assembly.GetType('AuditCompletion').GetMethod('RowVerified',[Reflection.BindingFlags]'Static,NonPublic')
$columns=@($latest[0].PSObject.Properties.Name);$header=New-Object 'Collections.Generic.Dictionary[string,int]'
for($i=0;$i -lt $columns.Count;$i++){$header.Add($columns[$i],$i)}
$values=[string[]]@($columns|ForEach-Object {$latest[0].$_})
Assert ($verified.Invoke($null,[object[]]@($values,$header.PSObject.BaseObject))) 'Released UI still rejects skipped empty source'
$values[$header['Error']]='CENM_SOURCE_EMPTY: legacy failure'
Assert (-not $verified.Invoke($null,[object[]]@($values,$header.PSObject.BaseObject))) 'Released UI trusts legacy error without fresh skip'
function Get-CenmAuditAttachments {return @{number='001';files=@(@{id='empty';name='empty.pdf'},@{id='bad';name='bad.pdf'})}}
function Invoke-CenmAuditTokenSign {param($Attachment,$State) if($Attachment.id -eq 'empty'){'SOURCE_FILE_EMPTY'}else{$State.LastSigningError='real plugin failure';'PLUGIN_ERROR'}}
$mixed=Get-CenmAuditResult -Year 2025 -Period '03/2025' -Page 1 -Row $row
$mixedTotals=@{SignedFiles=0;FailedFiles=0;AlreadySigned=0}
Invoke-CenmAuditDossier fixture $row $mixed $test @{} @{NeedsReset=$false} @{FastSingleChrome=$true} -Totals $mixedTotals -SignOnly
Assert ($mixed.SignatureStatus -eq 'PLUGIN_ERROR' -and $mixedTotals.FailedFiles -eq 1 -and -not (Test-CenmAuditRowComplete $mixed)) 'Empty skip swallowed a real error on another attachment'
function Invoke-CenmAuditTokenSign {param($Attachment,$State) if($Attachment.id -eq 'empty'){'SOURCE_FILE_EMPTY'}else{'SIGNED'}}
$mixedOk=Get-CenmAuditResult -Year 2025 -Period '03/2025' -Page 1 -Row $row
$mixedOkTotals=@{SignedFiles=0;FailedFiles=0;AlreadySigned=0}
Invoke-CenmAuditDossier fixture $row $mixedOk $test @{} @{NeedsReset=$false} @{FastSingleChrome=$true} -Totals $mixedOkTotals -SignOnly
Assert ((Test-CenmAuditRowComplete $mixedOk) -and $mixedOk.ContentStatus -eq 'NOT_REQUIRED' -and $mixedOkTotals.SignedFiles -eq 1 -and $mixedOkTotals.FailedFiles -eq 0) 'Mixed signed and skipped files became a content-review failure'
function Get-CenmAuditAttachments {return @{number='001';files=@(@{id='file';name='fixture.pdf';type='VB'})}}
function Invoke-CenmAuditTokenSign {param($State) $State.LastSigningError='CENM_PLUGIN_ERROR: '+$script:notice;'PLUGIN_ERROR'}
$caught=$null
try{Invoke-CenmAudit fixture -FromYear 2025 -ToYear 2025 -FirstMonth 3 -LastMonth 3 -ReportPath (Join-Path $test 'part.csv') -DownloadDirectory $test -SignOnly -Resume}catch{$caught=$_}
Assert ($caught -and ([string]$caught.Exception.Data['CenmPluginError']).Contains($script:notice)) "Period failure lost plugin error classification: $($caught.Exception.Message)"
$normalFailure=$caught.Exception
function Invoke-CenmAuditTokenSign {param($State) $State.LastSigningError='CENM_PLUGIN_ERROR: transient TSA';$State.LastSigningTransient=$true;'PLUGIN_ERROR'}
$tsaCaught=$null
try{Invoke-CenmAudit fixture -FromYear 2025 -ToYear 2025 -FirstMonth 3 -LastMonth 3 -ReportPath (Join-Path $test 'tsa.csv') -DownloadDirectory $test -SignOnly -Resume}catch{$tsaCaught=$_}
Assert ($tsaCaught -and $tsaCaught.Exception.Data['CenmTransientPluginError']) 'Period lost independently verified TSA failure classification'
function Get-CenmAuditAttachments {return @{number='001';files=@(@{id='transient';name='transient.pdf'},@{id='real-error';name='real-error.pdf'})}}
function Invoke-CenmAuditTokenSign {param($Attachment,$State) $State.LastSigningError='CENM_PLUGIN_ERROR: fixture';$State.LastSigningTransient=($Attachment.id -eq 'transient');'PLUGIN_ERROR'}
$mixedCaught=$null
try{Invoke-CenmAudit fixture -FromYear 2025 -ToYear 2025 -FirstMonth 3 -LastMonth 3 -ReportPath (Join-Path $test 'mixed-tsa.csv') -DownloadDirectory $test -SignOnly -Resume}catch{$mixedCaught=$_}
Assert ($mixedCaught -and -not $mixedCaught.Exception.Data['CenmTransientPluginError']) 'TSA recovery swallowed a different real signing error'
$script:auditCalls=0
function Invoke-CenmAudit {$script:auditCalls++;throw $script:periodFailure}
$script:periodFailure=$normalFailure
function Wait-CenmAuditRetry {param($Kind,$Reason) Assert ($Kind -eq 'manual' -and $Reason.Contains($script:notice)) 'Explicit plugin error did not wait with original detail';throw (New-CenmCancellationError)}
$caught=$null
try{Invoke-CenmAuditWithRetry fixture $test @{ReportPath=(Join-Path $test 'part.csv')}}catch{$caught=$_}
Assert ($caught -and (Test-CenmCancelledRecord $caught) -and $script:auditCalls -eq 1) 'Plugin failure automatically replayed signing or ignored cancellation'
'PASS: explicit YTS Error 1 retained in logs/file/report/period/UI; one submission only; uncertain journal preserved; manual retry and cancellation. No actual Token/server/signatures.'
