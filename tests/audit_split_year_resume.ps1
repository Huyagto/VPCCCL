$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1');. (Join-Path $root 'legacy/cenm/cenm_audit.ps1');. (Join-Path $root 'legacy/cenm/cenm_audit_resume.ps1')
$test=Join-Path $PSScriptRoot ('results/split-year-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$env:CENM_AUDIT_DATA_DIR=$test;$env:CENM_DATA_DIR=$test;$env:CENM_RUN_LOG=$null;$env:CENM_LOG_DIR=$null;Initialize-CenmRuntime
$key='A'*32;$half=Join-Path $test ('progress/'+$key+'/sign/2022-01-2022-06');$null=[IO.Directory]::CreateDirectory($half)
function Open-CenmAuditCheckCache {return @{Signed=@{'1001'=@{Names=@('0014-1-2022-VB')}}}}
function Get-CenmAuditSignedDossierKey {param($Row)return [string]$Row.id}
$row=[pscustomobject]@{Year='2022';Period='2022';Page='41';DossierId='1001';DossierNumber='HS-1';NotaryNumber='1';UploadStatus='UPLOADED';ContentStatus='NOT_REQUIRED';SignatureStatus='SIGNED';AttachmentNames='0014-1-2022-VB';AttachmentChecks='[{"Name":"0014-1-2022-VB","SignatureStatus":"SIGNED"}]';Error='';DossierDate='04/01/2022'}
$empty=[pscustomobject]@{Year='2022';Period='2022';Page='42';DossierId='1002';DossierNumber='HS-2';NotaryNumber='2';UploadStatus='NOT_UPLOADED';ContentStatus='NO_FILE';SignatureStatus='NO_FILE';AttachmentNames='';AttachmentChecks='';Error='';DossierDate='05/01/2022'}
$source=Join-Path $half 'half-year.csv';@($row,$empty)|Export-Csv $source -NoTypeInformation -Encoding UTF8
Write-CenmStatusSnapshot -Path ($source+'.progress') -Json '{"State":"running","Message":"half year","Scope":"2022|2022|1|6|True","Page":42}'
$other=Join-Path $test ('progress/'+('B'*32)+'/sign/2022-01-2022-06');$null=[IO.Directory]::CreateDirectory($other);@($row,$empty,$row)|Export-Csv (Join-Path $other 'other.csv') -NoTypeInformation -Encoding UTF8
$target=Join-Path $test ('progress/'+$key+'/sign/2022-01-2022-01/month.csv')
Import-CenmAuditLegacyResume -ReportPath $target -CheckCachePath (Join-Path $test ('checks-'+$key+'.jsonl')) -Year 2022 -FirstMonth 1 -LastMonth 1
$rows=@(Import-Csv $target -Encoding UTF8);$state=Read-CenmStatusSnapshot ($target+'.progress')
if($rows.Count -ne 2 -or @($rows|Where-Object Period -ne '01/2022').Count){throw 'Split-year data was not scoped to the requested account and month'}
if($state.Page -ne 1 -or $state.Count -ne 2){throw 'A half-year page offset was reused for a monthly search'}
'PASS: keeps verified signed/empty history from an old half-year run, normalizes the month, excludes another account, and avoids an invalid old page offset.'
