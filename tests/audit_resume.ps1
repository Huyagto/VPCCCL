$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_audit.ps1')
. (Join-Path $root 'legacy/cenm/cenm_errors.ps1')
$testRoot=Join-Path $PSScriptRoot ('results/audit-resume-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($testRoot)
$report=Join-Path $testRoot 'month.csv'
$script:stop=$false;$script:reads=@();$script:currentPage=1;$script:jumps=@();$script:cancelAfter=4
function Assert-CenmNotCancelled {if($script:stop){$e=[OperationCanceledException]::new('Test interruption');$e.Data['CenmCancelled']=$true;throw $e}}
function Test-CenmAuditTokenPermissionNotice {return $false}
function Test-CenmVerificationConnectionError {return $false}
function Wait-CenmPageIdle {}
function Set-CenmAuditPeriod {$script:currentPage=1;Get-CenmListPage}
function Get-CenmListPage {
 $first=100+($script:currentPage-1)*2+1
 @{page=$script:currentPage;total=3;rows=@($first,($first+1)|ForEach-Object {@{id=[string]$_;number="HS-$_";date='03/05/2020';notaryNumber=[string]$_}})}
}
function Set-CenmListPage {param($SessionId,$Page) $script:currentPage=$Page;Get-CenmListPage}
function Invoke-WebDriver {param($Method,$Path,$Body) $script:currentPage=[int]$Body.args[0];$script:jumps+=@($script:currentPage);return $true}
function Invoke-CenmAuditDossier {
 param($SessionId,$Row,$Result,$Totals)
 $script:reads+=@($Row.id)
 $Result.NotaryNumber=$Row.id;$Result.UploadStatus='UPLOADED';$Result.ContentStatus='REVIEW_DEFERRED';$Result.SignatureStatus='ALREADY_SIGNED'
 $Result.AttachmentChecks='[{"Name":"fixture","SignatureStatus":"ALREADY_SIGNED"}]'
 $Result.AttachmentNames='fixture'
 $Totals.AlreadySigned++
 if($script:cancelAfter -gt 0 -and $script:reads.Count -eq $script:cancelAfter){$script:stop=$true}
}
try{Invoke-CenmAudit -SessionId fixture -FromYear 2020 -ToYear 2020 -FirstMonth 5 -LastMonth 5 -ReportPath $report -DownloadDirectory $testRoot -SignOnly -Resume;throw 'Expected interruption'}catch{if(-not (Test-CenmCancelledRecord $_)){throw}}
if(@(Import-Csv $report).Count -ne 4){throw 'Completed dossiers were not saved'}
$saved=Read-CenmStatusSnapshot ($report+'.progress')
if($saved.Page -ne 2 -or $saved.State -eq 'completed'){throw 'Interrupted checkpoint is wrong'}
$script:stop=$false;$script:reads=@();$script:cancelAfter=0
Invoke-CenmAudit -SessionId fixture -FromYear 2020 -ToYear 2020 -FirstMonth 5 -LastMonth 5 -ReportPath $report -DownloadDirectory $testRoot -SignOnly -Resume
if(($script:reads -join ',') -ne '105,106'){throw 'Resume reopened already completed dossiers'}
if(($script:jumps -join ',') -ne '2'){throw 'Resume did not jump to the saved page'}
if(@(Import-Csv $report).Count -ne 6){throw 'Resume lost or duplicated results'}
$saved=Read-CenmStatusSnapshot ($report+'.progress')
if($saved.State -ne 'completed' -or $saved.Count -ne 6 -or $saved.Totals.AlreadySigned -ne 6){throw 'Completed snapshot lost counters'}
$legacy=Join-Path $testRoot 'legacy.csv'
@(Import-Csv $report|Select-Object -First 3)|Export-Csv $legacy -NoTypeInformation -Encoding UTF8
Write-CenmStatusSnapshot -Path ($legacy+'.progress') -Json '{"State":"running","Message":"legacy","Scope":"2020|2020|5|5|True","Period":"2020","Page":2,"Total":0,"Rows":"103","Imported":true}'
$script:reads=@();$script:jumps=@()
Invoke-CenmAudit -SessionId fixture -FromYear 2020 -ToYear 2020 -FirstMonth 5 -LastMonth 5 -ReportPath $legacy -DownloadDirectory $testRoot -SignOnly -Resume
if(($script:reads -join ',') -ne '104,105,106' -or ($script:jumps -join ',') -ne '2'){throw 'Legacy partial-page resume lost the unfinished rows'}
$mixed=Join-Path $testRoot 'multi-file.csv'
$row=Import-Csv $report|Select-Object -First 1
$row.SignatureStatus='SEE_ATTACHMENT_CHECKS';$row.AttachmentNames='A | B';$row.AttachmentChecks='[{"Name":"A","SignatureStatus":"ALREADY_SIGNED"},{"Name":"B","SignatureStatus":"SIGNED"}]'
$row|Export-Csv $mixed -NoTypeInformation -Encoding UTF8
Write-CenmStatusSnapshot -Path ($mixed+'.progress') -Json '{"State":"running","Message":"fixture","Scope":"2020|2020|5|5|True","Period":"2020","Page":1,"Total":1,"Rows":"101","CompletedPeriods":{"2020":true}}'
$script:reads=@()
Invoke-CenmAudit -SessionId fixture -FromYear 2020 -ToYear 2020 -FirstMonth 5 -LastMonth 5 -ReportPath $mixed -DownloadDirectory $testRoot -SignOnly -Resume
$mixedState=Read-CenmStatusSnapshot ($mixed+'.progress')
if($script:reads.Count -or $mixedState.Count -ne 1 -or $mixedState.Totals.AlreadySigned -ne 1 -or $mixedState.Totals.SignedFiles -ne 1){throw 'Resume lost multi-attachment statuses or reopened a completed period'}
'PASS: interrupt after 4/6 dossiers, restart jumps to saved page, opens only remaining 2, preserves CSV/counters and completion marker. No server access or signing.'
