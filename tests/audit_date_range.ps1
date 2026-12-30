$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_audit.ps1','cenm_audit_resume.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
function Assert($condition,$message){if(-not $condition){throw $message}}
$test=Join-Path $PSScriptRoot ('results/date-range-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$env:CENM_DATA_DIR=$test;$env:CENM_RUN_LOG=$null;Initialize-CenmRuntime
$script:filters=@();$script:reads=@();$script:page=1;$script:bad=$false
function Invoke-CenmReadWithRecovery {param($Operation) & $Operation}
function Test-CenmVerificationConnectionError {$false}
function Get-CenmListPage {return @{page=$script:page;total=2;rows=@(@{id=[string]($script:filters.Count*10+$script:page);number='fixture';date=$(if($script:bad){'29/12/2025'}elseif($script:page -eq 1){$script:start}else{$script:end});notaryNumber='1'})}}
function Set-CenmAuditPeriod {param($DateFrom,$DateTo) $script:filters+=@("$DateFrom..$DateTo");$script:start=$DateFrom;$script:end=$DateTo;$script:page=1;Get-CenmListPage}
function Set-CenmListPage {param($Page) $script:page=$Page;Get-CenmListPage}
function Invoke-CenmAuditDossier {param($Row,$Result) $script:reads+=@($Row.date);$Result.UploadStatus='NOT_UPLOADED';$Result.ContentStatus='NO_FILE';$Result.SignatureStatus='NO_FILE'}
$report=Join-Path $test 'span.csv'
Invoke-CenmAudit fixture -FromYear 2025 -ToYear 2026 -FromDate '2025-12-30' -ToDate '2026-01-02' -ReportPath $report -DownloadDirectory $test -SignOnly -Resume
Assert (($script:filters -join ',') -eq '30/12/2025..31/12/2025,01/01/2026..02/01/2026') 'Year boundaries widened the requested date range'
Assert (($script:reads -join ',') -eq '30/12/2025,31/12/2025,01/01/2026,02/01/2026') 'Inclusive endpoints or pagination were incorrect'
$snapshot=Read-CenmStatusSnapshot ($report+'.progress')
Assert ($snapshot.State -eq 'completed' -and $snapshot.Scope.EndsWith('|range:2025-12-30:2026-01-02')) 'Progress did not retain both date boundaries'
$before=$script:reads.Count
Invoke-CenmAudit fixture -FromYear 2025 -ToYear 2026 -FromDate '2025-12-30' -ToDate '2026-01-02' -ReportPath $report -DownloadDirectory $test -SignOnly -Resume
Assert ($script:reads.Count -eq $before) 'Completed date range was reopened on resume'
$caught=$null
try{Invoke-CenmAudit fixture -FromYear 2025 -ToYear 2026 -FromDate '2025-12-30' -ToDate '2026-01-03' -ReportPath $report -DownloadDirectory $test -SignOnly -Resume}catch{$caught=$_}
Assert ($caught -and $caught.Exception.Message -match 'CENM_DATE_SCOPE_MISMATCH' -and $script:reads.Count -eq $before) 'Changed date boundary reused a different scope'
$script:bad=$true;$caught=$null
try{Invoke-CenmAudit fixture -FromYear 2025 -ToYear 2026 -FromDate '2025-12-30' -ToDate '2026-01-02' -ReportPath (Join-Path $test 'outside.csv') -DownloadDirectory $test -SignOnly}catch{$caught=$_}
Assert ($caught -and $caught.Exception.Message -match 'CENM_DATE_SCOPE_MISMATCH' -and $script:reads.Count -eq $before) 'Out-of-range dossier reached signer'
$script:bad=$false;$script:filters=@();$script:reads=@()
Invoke-CenmAudit fixture -FromYear 2024 -ToYear 2024 -FromDate '2024-02-29' -ToDate '2024-03-02' -ReportPath (Join-Path $test 'leap.csv') -DownloadDirectory $test -SignOnly
Assert (($script:filters -join ',') -eq '29/02/2024..02/03/2024') 'Partial-month leap-year range was expanded'
foreach($bounds in @(@('2026-01-03','2025-12-30'),@('2025-12-30',''),@('2025-02-30','2026-01-02'))){
 $caught=$null;try{Invoke-CenmAudit fixture -FromYear 2025 -ToYear 2026 -FromDate $bounds[0] -ToDate $bounds[1] -ReportPath (Join-Path $test 'invalid.csv') -DownloadDirectory $test -SignOnly}catch{$caught=$_}
 Assert ($caught -and -not (Test-Path (Join-Path $test 'invalid.csv'))) 'Invalid/reversed/incomplete date range was accepted'
}
'PASS: inclusive date span across years, clipped yearly filters, pagination, leap date across months, separate resume boundaries, wrong-date block and invalid range rejection. No CENM/signatures.'
