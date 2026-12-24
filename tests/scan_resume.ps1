$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_batch.ps1','cenm_scan_state.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
$test=Join-Path $PSScriptRoot ('results/scan-resume-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$env:CENM_DATA_DIR=$test;Initialize-CenmRuntime;$accountKey='fixture-account'
$folder=Join-Path $test 'pdf';$null=[IO.Directory]::CreateDirectory($folder)
foreach($id in 101..103){[IO.File]::WriteAllText((Join-Path $folder ('0014-'+$id+'-2021-VB.pdf')),'fixture')}
$script:reads=@();$script:interrupt=$true
function Set-CenmListPage {@{total=1;page=1;rows=@(101..103|ForEach-Object {@{id=[string]$_;number="HS$_"}})}}
function Select-CenmDossierRow {param($RowId) $script:reads+=@($RowId)}
function Get-CenmSelectedCC {param($RowId) $RowId}
function Invoke-CenmResumableUpload {}
function Confirm-CenmSavedDossierFile {param($Row) if($script:interrupt -and $Row.Id -eq '103'){throw 'fixture interruption before confirmation'}}
$caught=$false;try{Invoke-CenmSequentialFiles fixture $folder}catch{$caught=$_.Exception.Message -match 'fixture interruption'}
if(-not $caught){throw 'Expected interrupted confirmation'}
$store=Open-CenmScanProgress $folder (Get-CenmScanFiles $folder)
if($store.Rows.Count -ne 2){throw 'Unconfirmed upload was saved, or verified progress was lost'}
$script:reads=@();$script:interrupt=$false
Invoke-CenmSequentialFiles fixture $folder
if(($script:reads -join ',') -ne '103'){throw 'Restart reopened verified dossiers or skipped unfinished one'}
$store=Open-CenmScanProgress $folder (Get-CenmScanFiles $folder);if($store.Rows.Count -ne 3){throw 'Resumed box did not save all verified rows'}
$accountKey='other-account';if((Open-CenmScanProgress $folder (Get-CenmScanFiles $folder)).Rows.Count){throw 'Another account inherited upload confirmations'}
$accountKey='fixture-account';[IO.File]::AppendAllText((Join-Path $folder '0014-101-2021-VB.pdf'),'changed')
if((Open-CenmScanProgress $folder (Get-CenmScanFiles $folder)).Rows.Count){throw 'Modified files reused stale confirmations'}
$errorRecord=[Management.Automation.ErrorRecord]::new([Exception]::new('tab crashed'),'fixture','NotSpecified',$null)
$errorRecord.ErrorDetails=[Management.Automation.ErrorDetails]::new('{"value":{"error":"unknown error","message":"tab crashed"}}')
if(-not (Test-CenmVerificationConnectionError $errorRecord)){throw 'Renderer crash still bypasses recovery'}
function Wait-CenmScanRecovery {}
function Set-CenmClientStatus {}
$script:recovered=0;$script:calls=0
function Restart-CenmConnection {$script:recovered++}
Invoke-CenmScanWorkWithRetry fixture {$script:calls++;if($script:calls -le 5){throw 'CENM_RELOGIN_REQUIRED: fixture offline'}}
if($script:calls -ne 6 -or $script:recovered -ne 5){throw 'Scan still terminated after three recoverable failures'}
'PASS: interrupted 2/3 uploads resume only the unfinished dossier; confirmations scoped to account and file manifest; uncertain uploads not skipped; renderer crashes recoverable. No server uploads.'
