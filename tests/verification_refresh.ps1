$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
function Set-CenmDateRange {param($SessionId,$NgayBatDau,$NgayKetThuc,$ScanFolder) if($NgayBatDau -ne '08/01/2020'){throw 'Wrong verification date'}}
function Set-CenmAllUsers {param($SessionId)}
function Click-CenmNotarizationTab {param($SessionId)}
function Set-CenmListPage {param($SessionId,$Page)}
$script:selects=0;$script:checks=0
function Select-CenmDossierRow {param($SessionId,$RowId,[switch]$ForceReload) if(-not $ForceReload){throw 'Verification did not force a server reload'};$script:selects++}
function Get-CenmSelectedCC {param($SessionId,$RowId) '003517'}
function Get-CenmAttachmentVerification {param($SessionId,$RowId,$FilePath) $script:checks++;@{ok=($script:checks -gt 1);wrongNames=@()}}
$row=@{Id='past-row';Number='301';Page=2;DateFrom='08/01/2020';DateTo='08/01/2020';Folder='fixture';LookupKey='past'}
$skip=@{Id='unmatched';Number='unmatched';Page=1;LookupKey='skip'}
$report=Join-Path $env:TEMP ('cenm-verification-'+[guid]::NewGuid().ToString('N')+'.csv')
Test-CenmUploadedFiles -SessionId offline -Plan @($row,$skip) -ExpectedByRow @{past=@{Key='3517';File='0014-003517-2020-VB.pdf'}} -ReportPath $report
if($script:checks -ne 2 -or $script:selects -ne 2){throw 'Attachment refresh or unmatched-row skip was incorrect'}
if((Import-Csv $report).Status -ne 'PASS'){throw 'Refreshed saved file was marked as failed'}
'PASS: correct past-day verification; stale attachment data refreshed without upload; unrelated rows not reopened.'
