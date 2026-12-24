$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
function Assert($Value,$Message){if(-not $Value){throw $Message}}
function Assert-CenmNotCancelled {}
function Start-Sleep {param($Seconds,$Milliseconds)}
function Wait-CenmPageIdle {param($SessionId)}
function Write-CenmLog {param($Event,$Data)}
$script:page=1
$script:steps=[Collections.Generic.List[int]]::new()
function Get-CenmListPage {param($SessionId)[pscustomobject]@{page=$script:page;total=3;rows=@()}}
function Invoke-WebDriver {
    param($Method,$Path,$Body)
    if($Path.EndsWith('/execute/sync')){
        $script:page=[int]$Body.args[0]
        $script:steps.Add($script:page)
        return $script:page
    }
    throw "Unexpected command: $Method $Path"
}
$state=Set-CenmListPage -SessionId fixture -Page 3
Assert ($state.page -eq 3) 'Did not reach page 3'
Assert (($script:steps -join ',') -eq '2,3') 'Recovery did not navigate page 1 -> 2 -> 3 sequentially'
'PASS: pagination recovery moves sequentially from page 1 through page 2 to page 3.'
