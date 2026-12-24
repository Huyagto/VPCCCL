$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_audit_resume.ps1')
$script:calls=@();$script:stop=$false
function Assert-CenmNotCancelled {if($script:stop){$e=[OperationCanceledException]::new('stop');$e.Data['CenmCancelled']=$true;throw $e}}
function Write-CenmAuditProgress {}
function Invoke-CenmAudit {
 param($SessionId,$FromYear,$ToYear,$FirstMonth,$LastMonth,$ReportPath,[switch]$Resume)
 $script:calls+=@(@{Session=$SessionId;Month=$FirstMonth;Path=$ReportPath;Resume=[bool]$Resume})
}
$parts=@(@{Index=0;FirstYear=2020;LastYear=2020;FirstMonth=5;LastMonth=5;ReportPath='may.csv'},@{Index=1;FirstYear=2020;LastYear=2020;FirstMonth=6;LastMonth=6;ReportPath='june.csv'})
$options=@{FromYear=2020;ToYear=2020;ReportPath='initial.csv';Resume=$true}
Invoke-CenmAuditQueueParts -SessionId same-session -DownloadDirectory fixture -Options $options -Parts $parts
if($script:calls.Count -ne 2 -or @($script:calls|Where-Object Session -ne 'same-session').Count -or ($script:calls.Month -join ',') -ne '5,6'){throw 'Monthly jobs did not reuse one session'}
if($options.ReportPath -ne 'initial.csv'){throw 'Monthly job mutated original options'}
$script:stop=$true
try{Invoke-CenmAuditQueueParts -SessionId same-session -DownloadDirectory fixture -Options $options -Parts $parts;throw 'Expected cancellation'}catch{if(-not (Test-CenmCancelledRecord $_)){throw}}
if($script:calls.Count -ne 2){throw 'Queue ran another job after cancellation'}
'PASS: monthly jobs share session ID, preserve resume/report scopes, stop on cancellation. No login or signing.'
