$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
function Start-Sleep {param($Milliseconds,$Seconds)}
function Wait-CenmPageIdle {param($SessionId)}
$script:clicks=0;$script:alwaysWrong=$false;$script:refreshed=0
function Invoke-WebDriver {
    param($Method,$Path,$Body)
    if($Path.EndsWith('/element/cell/click')){$script:clicks++;return}
    if($Body.script -match 'return cell;'){return @{'element-6066-11e4-a52e-4f735466cecf'='cell'}}
    if($Body.script -match 'pcchs_hs_P_CHUYEN_HANG'){
        if($script:clicks -eq 0){throw 'Reload ran before native row selection'}
        $script:refreshed++;return $true
    }
    if($Body.script -match 'typeof b_so_id'){
        if($script:alwaysWrong -or $script:clicks -eq 1){return 'old-row'}
        return '20200612000853'
    }
    throw "Unexpected command: $Method $Path"
}
Select-CenmDossierRow offline '20200612000853' -ForceReload -WaitSeconds 0
if($script:clicks -ne 2 -or $script:refreshed -ne 2){throw 'Stale row was not reselected/reloaded'}
$script:clicks=0;$script:alwaysWrong=$true
$blocked=$false
try{Select-CenmDossierRow offline '20200612000853' -ForceReload -WaitSeconds 0}catch{$blocked=Test-CenmMissingConnection $_}
if(-not $blocked -or $script:clicks -ne 3){throw 'Persistent wrong ID was not blocked and routed to recovery after bounded attempts'}
'PASS: native row selection before reload; stale row reselected; persistent mismatch bounded and sent to recovery without upload.'
