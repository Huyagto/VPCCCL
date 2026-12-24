$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
$testRoot=Join-Path $env:TEMP ('cenm-shared-cc-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $testRoot
$testRoot=(Get-Item -LiteralPath $testRoot).FullName
$pdf=Join-Path $testRoot '0014-000929-2020-VB.pdf'
[IO.File]::WriteAllText($pdf,'fixture')
$script:CenmReportDirectory=$testRoot
$script:saved=@{};$script:sends=@();$script:progress=@()
function Get-CenmSelectedCC {param($SessionId,$RowId) '000929'}
function Set-CenmListPage {param($SessionId,$Page) @{page=1;total=1;rows=@(@{id='row1';number='HS1'},@{id='row2';number='HS2'})}}
function Select-CenmDossierRow {param($SessionId,$RowId,[switch]$ForceReload)}
function Click-CenmNotarizationTab {param($SessionId)}
function Remove-CenmIncorrectAttachments {param($SessionId,$RowId,$FilePath,$ExpectedSoCC)}
function Set-CenmAttachmentName {param($SessionId,$RowId,$FilePath)}
function Get-CenmAttachmentVerification {param($SessionId,$RowId,$FilePath) @{ok=[bool]$script:saved[$RowId];wrongNames=@()}}
function Send-CenmDossierFile {
    param($SessionId,$RowId,$FilePath,$ExpectedSoCC)
    if($script:saved[$RowId]){throw 'Existing file uploaded again'}
    if($ExpectedSoCC -ne '929' -or $FilePath -ne $pdf){throw 'Wrong shared PDF/CC mapping'}
    $script:saved[$RowId]=$true;$script:sends+=@{Row=$RowId;File=$FilePath}
}
Invoke-CenmSequentialFiles offline $testRoot -OnProgress {param($Uploaded,$Total,$Phase)$script:progress+=@{Uploaded=$Uploaded;Total=$Total}}
if($script:sends.Count -ne 2 -or @($script:sends.Row | Select-Object -Unique).Count -ne 2){throw 'Same-CC dossiers were not both processed'}
if(@($script:progress | Where-Object {$_.Uploaded -gt 1 -or $_.Total -ne 1}).Count){throw 'Duplicate CC inflated PDF count'}
Invoke-CenmSequentialFiles offline $testRoot
if($script:sends.Count -ne 2){throw 'Rerun sent PDFs already present on each dossier'}
'PASS: two dossiers sharing CC use the same PDF; each independently verified; unique PDF progress preserved; rerun skips both saved attachments.'
