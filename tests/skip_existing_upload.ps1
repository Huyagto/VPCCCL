$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
function Get-CenmSelectedCC {return '000050'}
function Click-CenmNotarizationTab {}
function Remove-CenmIncorrectAttachments {throw 'Existing server files must never be deleted'}
function Set-CenmAttachmentName {$script:named++}
function Send-CenmDossierFile {$script:sent++}
function Get-CenmAttachmentVerification {return $script:inspection}
$row=@{Id='50';Number='HS50'}
$file=@{FullName='Z:\fixture\0014-000050-2021-VB.pdf'}
$script:sent=0;$script:named=0
$script:inspection=@{ok=$true;found=$true;wrongNames=@();splitFound=$false}
Invoke-CenmResumableUpload -SessionId offline -Row $row -File $file -ExpectedSoCC '50'
Assert ($script:sent -eq 0 -and $script:named -eq 0) 'A saved PDF was prepared or uploaded again'
foreach($inspection in @(
    @{ok=$false;found=$true;wrongNames=@();splitFound=$false},
    @{ok=$false;found=$false;wrongNames=@('other.pdf');splitFound=$false},
    @{ok=$false;found=$true;wrongNames=@();splitFound=$true;partCount=1}
)){
    $script:inspection=$inspection;$blocked=$false
    try{Invoke-CenmResumableUpload -SessionId offline -Row $row -File $file -ExpectedSoCC '50'}catch{$blocked=$true}
    Assert ($blocked -and $script:sent -eq 0 -and $script:named -eq 0) 'An ambiguous existing attachment was changed or uploaded again'
}
$script:inspection=@{ok=$false;found=$false;wrongNames=@();splitFound=$false}
Invoke-CenmResumableUpload -SessionId offline -Row $row -File $file -ExpectedSoCC '50'
Assert ($script:sent -eq 1 -and $script:named -eq 1) 'A genuinely missing PDF was not uploaded'
'PASS: saved PDFs skipped; ambiguous/split/wrong existing files preserved; only a missing PDF reaches upload; no delete or overwrite.'
