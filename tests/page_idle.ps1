$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
. (Join-Path $root 'legacy/cenm/cenm_dates.ps1')
function Start-Sleep { param($Milliseconds) }
function Invoke-WebDriver { param($Method,$Path,$Body) return $script:idle }
$script:idle = $true
Wait-CenmPageIdle -SessionId offline -WaitSeconds 0
$script:idle = $false
$caught = $false
try { Wait-CenmPageIdle -SessionId offline -WaitSeconds 0 }
catch {
    $caught = $true
    if (-not (Test-CenmMissingConnection $_)) { throw 'Idle timeout must trigger row recovery and attachment verification' }
}
if (-not $caught) { throw 'Busy page was incorrectly accepted' }
function Assert-CenmNotCancelled { throw 'cancelled-test' }
try { Wait-CenmPageIdle -SessionId offline; throw 'Cancellation ignored' }
catch { if ($_.Exception.Message -ne 'cancelled-test') { throw } }
'PASS: idle success, recoverable busy-page timeout, cancellation during page wait.'
