$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
function Start-Sleep { param($Seconds,$Milliseconds) }
function Write-CenmLog { param($Event,$Data) }
$script:recoveries = 0
$script:reads = 0
function Resolve-CenmVerificationConnection {
    param($SessionId,$Record)
    $script:recoveries++
    if ($script:recoveries -eq 1) { throw 'CENM_RELOGIN_REQUIRED: date filter timed out' }
}
$result = Invoke-CenmReadWithRecovery -SessionId offline -Operation {
    $script:reads++
    if ($script:reads -eq 1) { throw 'CENM_RELOGIN_REQUIRED: page timed out' }
    if ($script:recoveries -lt 2) { throw 'Read resumed on partially restored page' }
    'restored'
}
if ($result -ne 'restored' -or $script:reads -ne 2 -or $script:recoveries -ne 2) { throw 'Recovery gate failed' }
function Resolve-CenmVerificationConnection { param($SessionId,$Record) throw 'Unexpected non-connection failure' }
try {
    Invoke-CenmReadWithRecovery -SessionId offline -Operation { throw 'CENM_RELOGIN_REQUIRED: lost' }
    throw 'Unexpected recovery error was swallowed'
} catch { if ($_.Exception.Message -ne 'Unexpected non-connection failure') { throw } }
function Resolve-CenmVerificationConnection { param($SessionId,$Record) throw (New-CenmCancellationError) }
try {
    Invoke-CenmReadWithRecovery -SessionId offline -Operation { throw 'CENM_RELOGIN_REQUIRED: lost' }
    throw 'Cancellation was swallowed'
} catch { if (-not (Test-CenmCancelledRecord $_)) { throw } }
'PASS: failed recovery blocks reads; successful recovery resumes; unexpected errors and cancellation propagate.'
