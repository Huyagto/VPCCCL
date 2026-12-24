$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_batch.ps1','cenm_audit.ps1','cenm_audit_token.ps1','cenm_audit_retry.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
function Assert-CenmNotCancelled {}
function Test-CenmCancelRequested {$false}
function Write-CenmAuditProgress {}
function Write-CenmLog {}
$test=Join-Path $PSScriptRoot ('results/tsa-recovery-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$path=Join-Path $test 'yts.txt'
$tsa="1:49 PM`t[SetSigCryptoFromX509]`tTSA=True:https://hcm.cenm.vn/tsa.aspx`n"
$failure="1:49 PM`t[SetSigCryptoFromX509]`terror dusign sign:The remote server returned an error: (502) Bad Gateway.`n"
[IO.File]::WriteAllText($path,$tsa+$failure,[Text.Encoding]::UTF8)
$checkpoint=@{Path=$path;Offset=(Get-Item $path).Length}
Assert (-not (Test-CenmAuditYtsTransientFailure $checkpoint)) 'An old YTS error was reused for a new signing attempt'
[IO.File]::AppendAllText($path,$tsa+$failure,[Text.Encoding]::UTF8)
Assert (Test-CenmAuditYtsTransientFailure $checkpoint) 'A new TSA 502 was not recognized'
foreach($code in @('503','504')){
 [IO.File]::WriteAllText($path,$tsa+$failure.Replace('(502)',('('+$code+')')),[Text.Encoding]::UTF8)
 Assert (Test-CenmAuditYtsTransientFailure @{Path=$path;Offset=0}) "TSA $code was not recognized"
}
[IO.File]::WriteAllText($path,$tsa+$failure.Replace('(502)','(403)'),[Text.Encoding]::UTF8)
Assert (-not (Test-CenmAuditYtsTransientFailure @{Path=$path;Offset=0})) 'An authorization error was classified as transient'
[IO.File]::WriteAllText($path,$failure,[Text.Encoding]::UTF8)
Assert (-not (Test-CenmAuditYtsTransientFailure @{Path=$path;Offset=0})) 'HTTP error without TSA context was trusted'
[IO.File]::WriteAllText($path,'truncated',[Text.Encoding]::UTF8)
Assert (-not (Test-CenmAuditYtsTransientFailure $checkpoint)) 'A truncated log was trusted'
function Restore-CenmApprovedYtsPin {}
function Get-CenmSigningRetryGate {'PROCEED'}
function Start-CenmAuditNativeRefreshObservation {}
function Get-CenmAuditAttachmentControl {return @{state='PREPARED';button=@{'element-6066-11e4-a52e-4f735466cecf'='sign'}}}
function Get-CenmAuditSigningSourceState {return @{state='PRESENT'}}
function Write-CenmSigningJournal {}
function Test-CenmAuditYtsTransientFailure {$true}
$script:clicks=0
function Invoke-WebDriver {param($Method,$Path) if($Path.EndsWith('/click')){$script:clicks++;return};if($Path.EndsWith('/alert/text')){return 'Ký số thất bại, Kiểm tra lại Thư mục YTS Log trong Roaming - Error  :3'}}
$state=@{Pending=@{};Results=@{};Pin=''}
$outcome=Invoke-CenmAuditTokenSignCore fixture 101 @{id='file';name='fixture.pdf'} 1 $state
Assert ($outcome -eq 'PLUGIN_ERROR' -and $state.LastSigningTransient -and $script:clicks -eq 1) 'TSA failure was lost or signed twice immediately'
$script:calls=0;$script:waits=@()
$exception=[InvalidOperationException]::new('CENM_AUDIT_INCOMPLETE')
$exception.Data['CenmAuditIncomplete']=$true;$exception.Data['CenmPluginError']='YTS Error 3';$exception.Data['CenmTransientPluginError']=$true
function Invoke-CenmAudit {$script:calls++;if($script:calls -le 4){throw $exception}}
function Wait-CenmAuditRetry {param($Kind,$Seconds) $script:waits+=@($Kind);Assert ($Seconds -le 60) 'Backoff became unresponsive'}
Invoke-CenmAuditWithRetry fixture $test @{ReportPath=(Join-Path $test 'part.csv')}
Assert ($script:calls -eq 5 -and -not @($script:waits|Where-Object {$_ -ne 'auto'}).Count) 'TSA service errors became manual after three rounds'
$script:calls=0
function Wait-CenmAuditRetry {throw (New-CenmCancellationError)}
$caught=$null
try{Invoke-CenmAuditWithRetry fixture $test @{ReportPath=(Join-Path $test 'cancel.csv')}}catch{$caught=$_}
Assert ($caught -and (Test-CenmCancelledRecord $caught) -and $script:calls -eq 1) 'Cancellation during TSA recovery replayed signing'
'PASS: fresh per-attempt TSA 502/503/504 evidence only; stale/missing/truncated/non-TSA/403 evidence rejected; no immediate repeat submission; bounded automatic backoff and cancellation. No CENM/signatures.'
