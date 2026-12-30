$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_audit.ps1','cenm_audit_resume.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
function Assert($condition,$message){if(-not $condition){throw $message}}
$test=Join-Path $PSScriptRoot ('results/exact-day-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$env:CENM_DATA_DIR=$test;$env:CENM_RUN_LOG=$null;Initialize-CenmRuntime
$script:page=1;$script:reads=@();$script:badDate=$false;$script:filter=@()
function Invoke-CenmReadWithRecovery {param($Operation) & $Operation}
function Test-CenmVerificationConnectionError {$false}
function Get-CenmListPage {return @{page=$script:page;total=2;rows=@(@{id=[string](100+$script:page);number='fixture';date=$(if($script:badDate){'01/03/2024'}elseif($script:page -eq 1){'2024-02-29'}else{'29/02/2024'});notaryNumber='1'})}}
function Set-CenmAuditPeriod {param($DateFrom,$DateTo) $script:filter=@($DateFrom,$DateTo);$script:page=1;Get-CenmListPage}
function Set-CenmListPage {param($Page) $script:page=$Page;Get-CenmListPage}
function Invoke-CenmAuditDossier {param($Row,$Result,$Totals) $script:reads+=@($Row.id);$Result.UploadStatus='NOT_UPLOADED';$Result.ContentStatus='NO_FILE';$Result.SignatureStatus='NO_FILE'}
$report=Join-Path $test 'day.csv'
Invoke-CenmAudit fixture -FromYear 2024 -ToYear 2024 -ExactDate '2024-02-29' -ReportPath $report -DownloadDirectory $test -SignOnly -Resume
Assert (($script:filter -join ',') -eq '29/02/2024,29/02/2024' -and ($script:reads -join ',') -eq '101,102') 'Exact date was expanded to a month/year or missed pages'
$state=Read-CenmStatusSnapshot ($report+'.progress')
Assert ($state.State -eq 'completed' -and $state.Scope -match '\|day:2024-02-29$') 'Daily progress was not isolated'
$before=$script:reads.Count
Invoke-CenmAudit fixture -FromYear 2024 -ToYear 2024 -ExactDate '2024-02-29' -ReportPath $report -DownloadDirectory $test -SignOnly -Resume
Assert ($script:reads.Count -eq $before) 'Daily resume reread completed dossiers'
$bad=$null
try{Invoke-CenmAudit fixture -FromYear 2024 -ToYear 2024 -ExactDate '2024-03-01' -ReportPath $report -DownloadDirectory $test -SignOnly -Resume}catch{$bad=$_}
Assert ($bad -and $bad.Exception.Message -match 'CENM_DATE_SCOPE_MISMATCH' -and $script:reads.Count -eq $before) 'A different day reused an old report'
$script:badDate=$true;$bad=$null
try{Invoke-CenmAudit fixture -FromYear 2024 -ToYear 2024 -ExactDate '2024-02-29' -ReportPath (Join-Path $test 'wrong.csv') -DownloadDirectory $test -SignOnly}catch{$bad=$_}
Assert ($bad -and $bad.Exception.Message -match 'CENM_DATE_SCOPE_MISMATCH' -and $script:reads.Count -eq $before) "Out-of-day guard failed: $($bad.Exception.Message); reads=$($script:reads.Count), previous=$before"
foreach($invalid in @('2023-02-29','2024-02-30','29/02/2024')){$bad=$null;try{ConvertTo-CenmAuditExactDate $invalid}catch{$bad=$_};Assert $bad 'Invalid date was accepted'}
$bad=$null
try{Invoke-CenmAudit fixture -FromYear 2023 -ToYear 2024 -ExactDate '2024-02-29' -ReportPath (Join-Path $test 'wide.csv') -DownloadDirectory $test -SignOnly}catch{$bad=$_}
Assert ($bad -and -not (Test-Path (Join-Path $test 'wide.csv'))) 'Daily scope accepted a broad year range'
'PASS: exact leap day, two pages, isolated resume, changed-day rejection, out-of-day guard before signing, invalid date/year rejection. Fixtures only; no CENM/signatures.'
