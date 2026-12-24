$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1');. (Join-Path $root 'legacy/cenm/cenm_multibrowser.ps1')
$test=Join-Path $PSScriptRoot ('results/lane-lifecycle-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$env:CENM_DATA_DIR=$test;$env:CENM_AUDIT_DATA_DIR=$test;$env:CENM_RUN_LOG=$null;$env:CENM_LOG_DIR=$null;$env:CENM_CANCEL_FILE=Join-Path $test 'not-cancelled'
function Get-CenmAuditDataDirectory {return $test}
Initialize-CenmRuntime
$private=Join-Path $test 'private-profile';Initialize-CenmPrivateBrowserProfile $private;Initialize-CenmPrivateBrowserProfile $private
$acl=Get-Acl $private;if(-not $acl.AreAccessRulesProtected){throw 'Private browser profile still inherits public permissions'}
$rejected=$false;try{Initialize-CenmPrivateBrowserProfile (Join-Path (Split-Path $test -Parent) 'outside-profile')}catch{$rejected=$true};if(-not $rejected){throw 'Profile escaped application data'}
$owner=Get-Process -Id $PID;$script:CenmMultiRun=@{Version=2;OwnerPid=$PID;OwnerTicks=$owner.StartTime.ToUniversalTime().Ticks}
$env:CENM_LANE_PAUSE_FILE=Join-Path $test 'lane.pause';Wait-CenmLanePause
$script:CenmMultiRun.OwnerTicks=0;$cancelled=$false;try{Wait-CenmLanePause}catch{$cancelled=[bool]$_.Exception.Data['CenmCancelled']};if(-not $cancelled){throw 'A replaced coordinator left an unmanaged signing lane running'}
'PASS: private profile permissions and path boundary; live owner accepted; stale/reused owner causes cancellation at a dossier boundary.'
