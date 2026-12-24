$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_audit.ps1','cenm_audit_resume.ps1','cenm_audit_retry.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
$test=Join-Path $PSScriptRoot ('results/permission-retry-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($test)
$env:CENM_DATA_DIR=$test;$env:CENM_RUN_LOG=$null
Initialize-CenmRuntime
$script:denial='CENM_TOKEN_PERMISSION: Serial Token đang cắm không được phân quyền hoặc không đúng vai trò Công chứng viên/TCHN đã đăng ký trong hệ thống'
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
function Assert-CenmNotCancelled {if($script:cancel){throw (New-CenmCancellationError)}}
function Test-CenmVerificationConnectionError {param($Record) $Record.Exception.Message -match 'fixture timed out'}
function Invoke-CenmReadWithRecovery {param($Operation) & $Operation}
function Set-CenmAuditPeriod {return @{page=1;total=1;rows=@(@{id='101';number='HS101';date='25/09/2023'})}}
function Invoke-CenmAuditDossier {
 param($Result,$Totals)
 $Result.UploadStatus='UPLOADED';$Result.ContentStatus='NOT_REQUIRED';$Result.SignatureStatus='TOKEN_PERMISSION_DENIED'
 $Result.AttachmentNames='fixture.pdf';$Result.AttachmentChecks='[{"Name":"fixture.pdf","SignatureStatus":"TOKEN_PERMISSION_DENIED"}]'
 $Result.Error=$script:denial;$Totals.FailedFiles++
}
$report=Join-Path $test 'part.csv'
$caught=$null
try{Invoke-CenmAudit -SessionId fixture -FromYear 2023 -ToYear 2023 -FirstMonth 9 -LastMonth 9 -ReportPath $report -DownloadDirectory $test -SignOnly -Resume}catch{$caught=$_}
Assert ($caught -and $caught.Exception.Message -eq $script:denial) 'Period discarded the original server permission error'
$rows=@(Import-Csv $report)
Assert ($rows[-1].UploadStatus -eq 'PERIOD_ERROR' -and $rows[-1].Error -eq $script:denial) 'Report lost permission denial'

$script:events=[Collections.Generic.List[string]]::new()
$script:waits=@();$script:reasons=@();$script:pass=0;$script:failRenew=$false;$script:cancel=$false
function Close-CenmOwnedChrome {$script:events.Add('close')}
function New-CenmOwnedChrome {$script:events.Add('new');$script:CenmActiveSessionId='fresh-session'}
function Open-CenmAuthenticatedPage {
 $script:events.Add('login')
 if($script:failRenew){$script:failRenew=$false;throw 'fixture timed out'}
}
function Publish-CenmAuditSessionReady {param($SessionId) Assert ($SessionId -eq 'fresh-session') 'Published an old session';$script:events.Add('ready')}
function Wait-CenmAuditRetry {
 param($Kind,$Reason)
 $script:waits+=@($Kind);$script:reasons+=@($Reason);$script:events.Add('manual-ack')
 Assert ($script:events[-2] -eq 'audit' -or $script:events[-2] -eq 'login') 'Session restarted before manual acknowledgement'
}
function Invoke-CenmAudit {
 param($Resume)
 $script:events.Add('audit');$script:pass++
 if($script:pass -le 2){throw $script:denial}
 Assert $Resume 'Permission retry did not retain resume mode'
}
Invoke-CenmAuditWithRetry -SessionId old-session -DownloadDirectory $test -Options @{ReportPath=$report}
Assert (($script:waits -join ',') -eq 'manual,manual') 'Repeated permission denial was retried automatically'
Assert (($script:events -join ',') -eq 'audit,manual-ack,close,new,login,ready,audit,manual-ack,close,new,login,ready,audit') 'Permission retry did not renew the session after each manual request'
Assert ($script:reasons[0].Contains($script:denial)) 'Manual retry UI omitted the actual permission error'

$script:events.Clear();$script:waits=@();$script:pass=1;$script:failRenew=$true
Invoke-CenmAuditWithRetry -SessionId old-session -DownloadDirectory $test -Options @{ReportPath=$report}
Assert (($script:waits -join ',') -eq 'manual,auto') 'Session renewal network failure did not remain recoverable'
Assert (($script:events -join ',') -eq 'audit,manual-ack,close,new,login,manual-ack,close,new,login,ready,audit') 'Failed renewal allowed audit to run on an unauthenticated session'

$script:events.Clear();$script:pass=0
$script:CenmAuditLastConfirmedTcUtc=[datetime]::UtcNow.AddSeconds(-30)
$script:CenmAuditConnectionRecoveryUtc=[datetime]::UtcNow.AddSeconds(-5)
$script:CenmAuditPermissionRecoveryConsumedUtc=$null
Assert (Test-CenmAuditRecentSessionRecovery) 'Recent successful signing and recovered session were not eligible'
$realLog=$script:CenmLogPath
$script:CenmLogPath=Join-Path $test 'recovery-fixture.jsonl'
@{Time=[datetimeoffset]::UtcNow.AddSeconds(-5).ToString('o');Event='READ_RETRY';Data=@{Error='CENM_RELOGIN_REQUIRED: session expired'}}|ConvertTo-Json -Compress|Set-Content -LiteralPath $script:CenmLogPath -Encoding UTF8
$script:CenmAuditConnectionRecoveryUtc=$null
Assert (Test-CenmAuditRecentSessionRecovery) 'Recovery inside the read loop was not detected in this worker log'
$script:CenmLogPath=$realLog
$script:events.Clear();$script:waits=@();$script:pass=0
Invoke-CenmAuditWithRetry -SessionId old-session -DownloadDirectory $test -Options @{ReportPath=$report}
Assert (($script:waits -join ',') -eq 'auto,manual') 'Recent session failure was not renewed once, or repeated denial stayed automatic'
Assert (-not (Test-CenmAuditRecentSessionRecovery)) 'Automatic recovery could repeat without successful signing'
$script:CenmAuditConnectionRecoveryUtc=[datetime]::UtcNow
Assert (-not (Test-CenmAuditRecentSessionRecovery)) 'Another connection failure reset the permission recovery budget without signing progress'
$script:CenmAuditPermissionRecoveryConsumedUtc=$null
$script:CenmAuditLastConfirmedTcUtc=$null
Assert (-not (Test-CenmAuditRecentSessionRecovery)) 'No actual TC signing evidence allowed automatic permission retry'
$script:CenmAuditLastConfirmedTcUtc=[datetime]::UtcNow.AddMinutes(-20)
Assert (-not (Test-CenmAuditRecentSessionRecovery)) 'Stale signing evidence allowed automatic permission retry'
$script:CenmAuditLastConfirmedTcUtc=[datetime]::UtcNow.AddSeconds(-30)
$script:CenmAuditConnectionRecoveryUtc=[datetime]::UtcNow.AddMinutes(-5)
Assert (-not (Test-CenmAuditRecentSessionRecovery)) 'Old connection recovery was treated as fresh'
$script:CenmAuditConnectionRecoveryUtc=[datetime]::UtcNow.AddSeconds(-5)
$script:events.Clear();$script:pass=0
function Wait-CenmAuditRetry {$script:cancel=$true;Assert-CenmNotCancelled}
$caught=$null
try{Invoke-CenmAuditWithRetry -SessionId old-session -DownloadDirectory $test -Options @{ReportPath=$report}}catch{$caught=$_}
Assert ($caught -and (Test-CenmCancelledRecord $caught) -and ($script:events -join ',') -eq 'audit') 'Cancellation renewed a session or retried signing'
$script:cancel=$false;$script:pass=0;$script:waits=@();$script:reasons=@();$script:events.Clear()
function Invoke-CenmAudit {$script:events.Add('audit');$script:pass++;if($script:pass -eq 1){throw 'CENM_TOKEN_NOT_READY: Không đọc được serial Token. Vui lòng cắm đúng thiết bị và chọn chứng thư số.'}}
function Wait-CenmAuditRetry {param($Kind,$Reason) $script:waits+=@($Kind);$script:reasons+=@($Reason)}
Invoke-CenmAuditWithRetry -SessionId old-session -DownloadDirectory $test -Options @{ReportPath=$report}
Assert (($script:waits -join ',') -eq 'manual' -and $script:reasons[0] -match 'serial Token' -and ($script:events -join ',') -eq 'audit,audit') 'Unavailable Token was automatically resubmitted or treated as a session permission problem'
'PASS: original denial retained; recent session recovery with actual TC signing permits one fresh login; repeated denial and absent/stale evidence stay manual; network recovery and cancellation. No browser/server/signatures.'
