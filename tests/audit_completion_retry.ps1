$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_audit.ps1','cenm_audit_resume.ps1','cenm_audit_retry.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
$test=Join-Path $PSScriptRoot ('results/completion-retry-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test);$env:CENM_DATA_DIR=$test;$env:CENM_RUN_LOG=$null;Initialize-CenmRuntime
$report=Join-Path $test 'part.csv';$script:page=1;$script:round=1;$script:reads=@();$script:jumps=@()
function Set-CenmAuditPeriod {$script:page=1;Get-CenmListPage}
function Get-CenmListPage {$first=101+2*($script:page-1);@{page=$script:page;total=3;rows=@($first,($first+1)|ForEach-Object {@{id=[string]$_;number="HS$_";date='03/05/2020';notaryNumber=[string]$_}})}}
function Set-CenmListPage {param($SessionId,$Page) $script:page=$Page;Get-CenmListPage}
function Wait-CenmPageIdle {}
function Invoke-WebDriver {param($Method,$Path,$Body) $script:page=[int]$Body.args[0];$script:jumps+=@($script:page);$true}
function Test-CenmVerificationConnectionError {param($Record) $Record.Exception.Message -match 'timed out'}
function Invoke-CenmAuditDossier {
 param($Row,$Result,$Totals)
 $script:reads+=@($Row.id);$Result.UploadStatus='UPLOADED';$Result.ContentStatus='NOT_REQUIRED';$Result.AttachmentNames='fixture.pdf'
 if($script:round -eq 1 -and $Row.id -eq '103'){$Result.SignatureStatus='SIGN_UNCONFIRMED';$Totals.FailedFiles++}else{$Result.SignatureStatus='SIGNED';$Totals.SignedFiles++}
 $Result.AttachmentChecks=ConvertTo-Json -InputObject @(@{Name='fixture.pdf';SignatureStatus=$Result.SignatureStatus}) -Compress
}
$failed=$false
try{Invoke-CenmAudit fixture -FromYear 2020 -ToYear 2020 -FirstMonth 5 -LastMonth 5 -ReportPath $report -DownloadDirectory $test -Resume -SignOnly}catch{$failed=$_.Exception.Message -match 'CENM_AUDIT_INCOMPLETE'}
if(-not $failed){throw 'Incomplete file was reported as a successful part'}
$saved=Read-CenmStatusSnapshot ($report+'.progress')
if($saved.State -eq 'completed' -or $saved.Page -ne 3 -or $saved.PendingDossiers -ne 1 -or $saved.PendingDetails[0].Page -ne 2){throw 'Pending dossier/page was not saved independently of last page'}
$script:round=2;$script:reads=@();$script:jumps=@()
Invoke-CenmAudit fixture -FromYear 2020 -ToYear 2020 -FirstMonth 5 -LastMonth 5 -ReportPath $report -DownloadDirectory $test -Resume -SignOnly
$saved=Read-CenmStatusSnapshot ($report+'.progress')
if(($script:reads -join ',') -ne '103' -or ($script:jumps -join ',') -ne '2' -or $saved.State -ne 'completed' -or $saved.PendingDossiers -ne 0 -or $saved.Totals.FailedFiles -ne 0){throw 'Retry skipped earlier pending file, reopened completed dossiers, or retained a false failure count'}
$partial=[pscustomobject]@{UploadStatus='UPLOADED';ContentStatus='NOT_REQUIRED';SignatureStatus='SIGNED';AttachmentNames='A.pdf | B.pdf';AttachmentChecks='[{"Name":"A.pdf","SignatureStatus":"SIGNED"}]';Error=''}
if(Test-CenmAuditRowComplete $partial){throw 'Partial multi-file result incorrectly accepted'}
$stale=Join-Path $test 'stale.csv';$rows=@(Import-Csv $report);$last=$rows[-1].PSObject.Copy();$last.SignatureStatus='SIGN_UNCONFIRMED';$last.AttachmentChecks='[{"Name":"fixture.pdf","SignatureStatus":"SIGN_UNCONFIRMED"}]';@($rows)+@($last)|Export-Csv $stale -NoTypeInformation -Encoding UTF8
if(@(Get-CenmAuditResumeRows $stale $true|Where-Object DossierId -eq '103').Count){throw 'An older signed record masked a later unfinished record'}
$actualWait=${function:Wait-CenmAuditRetry};$env:CENM_AUDIT_RETRY_FILE=Join-Path $test 'try-now';[IO.File]::WriteAllText($env:CENM_AUDIT_RETRY_FILE,'')
& $actualWait -Kind manual -Attempt 1 -Reason fixture
if(Test-Path $env:CENM_AUDIT_RETRY_FILE){throw 'Manual retry request was not consumed'}
$script:calls=0;$script:waits=@()
function Restart-CenmAuditConnectionSession {}
function Wait-CenmAuditRetry {param($Kind,$Attempt) $script:waits+=@($Kind)}
function Invoke-CenmAudit {$script:calls++;if($script:calls -le 5){throw [Net.WebException]::new('fixture timed out')}}
Invoke-CenmAuditWithRetry -SessionId fixture -DownloadDirectory $test -Options @{ReportPath=(Join-Path $test 'network.csv')}
if($script:calls -ne 6 -or @($script:waits|Where-Object {$_ -ne 'auto'}).Count){throw 'Network failure still stopped at three attempts'}
$script:calls=0;$script:waits=@()
function Invoke-CenmAudit {$script:calls++;if($script:calls -le 3){$e=[InvalidOperationException]::new('CENM_AUDIT_INCOMPLETE');$e.Data['CenmAuditIncomplete']=$true;throw $e}}
Invoke-CenmAuditWithRetry -SessionId fixture -DownloadDirectory $test -Options @{ReportPath=(Join-Path $test 'files.csv')}
if(($script:waits -join ',') -ne 'auto,auto,manual' -or $script:calls -ne 4){throw 'Exhausted file retries did not remain available for manual retry'}
$script:calls=0;$script:waits=@()
function Invoke-CenmAudit {$script:calls++;if($script:calls -le 4){$e=[InvalidOperationException]::new('CENM_AUDIT_INCOMPLETE');$e.Data['CenmAuditIncomplete']=$true;$e.Data['CenmReadOnlyPending']=$true;throw $e}}
Invoke-CenmAuditWithRetry -SessionId fixture -DownloadDirectory $test -Options @{ReportPath=(Join-Path $test 'ack.csv')}
if($script:calls -ne 5 -or @($script:waits|Where-Object {$_ -ne 'auto'}).Count){throw 'Server-ack-only rechecks incorrectly exhausted signing retries'}
function Assert-CenmNotCancelled {throw [OperationCanceledException]::new('fixture cancellation')}
$cancelled=$false
try{& $actualWait -Kind manual -Attempt 1 -Reason fixture}catch{$cancelled=$_.Exception -is [OperationCanceledException]}
if(-not $cancelled){throw 'Manual wait ignored cancellation'}
'PASS: incomplete file prevents completion; pending earlier page is revisited alone; later failures override old successes; partial multi-file results rejected; Try Now consumed; five network failures recover; exhausted file rounds remain retryable.'
