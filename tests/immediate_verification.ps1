$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
function Start-Sleep {param($Seconds,$Milliseconds)}
function Get-CenmSelectedCC {param($SessionId,$RowId) '003517'}
function Select-CenmDossierRow {param($SessionId,$RowId,[switch]$ForceReload) if(-not $ForceReload){throw 'Refresh did not force reload'};$script:reloads++}
function Click-CenmNotarizationTab {param($SessionId)}
function Resolve-CenmVerificationConnection {param($SessionId,$Record) $script:recoveries++}
function Send-CenmDossierFile {throw 'Verification must never resend a file'}
$script:reloads=0;$script:checks=0;$script:recoveries=0;$script:mode='saved'
function Get-CenmAttachmentVerification {
    param($SessionId,$RowId,$FilePath)
    $script:checks++
    if($script:mode -eq 'connection' -and $script:checks -eq 1){throw 'CENM_RELOGIN_REQUIRED: lost connection'}
    @{ok=($script:mode -eq 'saved' -or $script:mode -eq 'connection' -or ($script:mode -eq 'stale' -and $script:checks -gt 1));wrongNames=@()}
}
$row=@{Id='row';Number='301'}
foreach($mode in @('saved','stale','connection','missing')){
    $script:mode=$mode;$script:checks=0;$script:reloads=0;$script:recoveries=0
    $failed=$false
    try{Confirm-CenmSavedDossierFile offline $row '0014-003517-2020-VB.pdf' 3517}catch{$failed=$true}
    if($mode -eq 'saved' -and ($failed -or $script:reloads -ne 0 -or $script:checks -ne 1)){throw 'Confirmed file was unnecessarily reopened'}
    if($mode -eq 'stale' -and ($failed -or $script:reloads -ne 1 -or $script:checks -ne 2)){throw 'Stale data was not refreshed exactly once'}
    if($mode -eq 'connection' -and ($failed -or $script:recoveries -ne 1)){throw 'Uncertain connection result was not recovered'}
    if($mode -eq 'missing' -and (-not $failed -or $script:checks -ne 2)){throw 'Unconfirmed file was accepted or retried indefinitely'}
}
'PASS: confirmed file read once; stale data reloaded once; connection recovered; missing file blocked; no uploads during verification.'
