$ErrorActionPreference='Stop';$root=Split-Path $PSScriptRoot -Parent
foreach($n in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $n)}
$test=Join-Path $PSScriptRoot ('results/scan-fallback-'+[guid]::NewGuid().ToString('N'));$env:CENM_DATA_DIR=$test;$null=[IO.Directory]::CreateDirectory($test);Initialize-CenmRuntime
foreach($id in 101,102){[IO.File]::WriteAllText((Join-Path $test "0014-$id-2021-VB.pdf"),'fixture')}
$script:day='';$script:reads=@()
function Set-CenmDateRange {param($NgayBatDau) $script:day=$NgayBatDau}
function Set-CenmAllUsers {}
function Click-CenmNotarizationTab {}
function Set-CenmListPage {$ids=if($script:day -eq '01/01/2021'){@('101')}else{@('102','999')};@{page=1;total=1;rows=@($ids|ForEach-Object {@{id=$_;number="HS$_"}})}}
function Select-CenmDossierRow {param($RowId) $script:reads+=@($RowId);if($RowId -eq '999'){throw 'Continued scanning unrelated fallback dossiers after all PDFs confirmed'}}
function Get-CenmSelectedCC {param($RowId) $RowId}
function Invoke-CenmResumableUpload {}
function Confirm-CenmSavedDossierFile {}
Invoke-CenmSequentialFiles fixture $test -NgayBatDau '01/01/2021' -NgayKetThuc '01/01/2021'
if(($script:reads -join ',') -ne '101,102'){throw 'Fallback did not finish at complete verified coverage'}
'PASS: primary day scanned; missing PDF found on next day; no unrelated fallback dossier opened after complete verification.'
