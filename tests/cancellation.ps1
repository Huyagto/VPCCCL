$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_batch.ps1','cenm_history.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
function Assert($Value,$Message){if(-not $Value){throw $Message}}
function Write-CenmLog {param($Event,$Data)}
function Start-Sleep {param($Seconds,$Milliseconds)}
function Wait-CenmPageIdle {param($SessionId)}
function Show-CenmConnectionRetry {param($Number,$Stage)$script:prompts++;return $false}
$oldCancel=$env:CENM_CANCEL_FILE;$oldData=$env:CENM_DATA_DIR
$testRoot=Join-Path $env:TEMP ('cenm-cancel-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $testRoot
$env:CENM_CANCEL_FILE=Join-Path $testRoot 'cancel.request';$env:CENM_DATA_DIR=$testRoot
$script:CenmReportDirectory=$testRoot
$script:sends=0;$script:polls=0;$script:prompts=0;$script:pending=$false
function Invoke-WebDriver {
    param($Method,$Path,$Body)
    if($Path.EndsWith('/alert/text')){
        $record=[Management.Automation.ErrorRecord]::new([Exception]::new('No alert'),'alert','NotSpecified',$null)
        $record.ErrorDetails=[Management.Automation.ErrorDetails]::new('{"value":{"error":"no such alert"}}');throw $record
    }
    if($Path.EndsWith('/value')){$script:sends++;[IO.File]::WriteAllText($env:CENM_CANCEL_FILE,'cancel');return}
    if($Path.EndsWith('/execute/sync')){
        if($Body.script.Contains('const ownClick')){return @{'element-6066-11e4-a52e-4f735466cecf'='file'}}
        $script:polls++;return @{done=(-not $script:pending -and $script:polls -ge 2);ok=$true}
    }
    throw ('Unexpected call '+$Path)
}
try{
    Assert-CenmNotCancelled
    Send-CenmDossierFile test row fixture.pdf 7414 -WaitSeconds 2
    Assert ($script:sends -eq 1 -and $script:polls -eq 2) 'Cancellation interrupted/replayed an in-flight upload'
    $caught=$null;try{Assert-CenmNotCancelled}catch{$caught=$_}
    Assert (Test-CenmCancelledRecord $caught) 'Cancellation not propagated after confirmed upload'
    $caught=$null;try{Send-CenmDossierFile test row fixture.pdf 7414}catch{$caught=$_}
    Assert ((Test-CenmCancelledRecord $caught) -and $script:sends -eq 1) 'A new upload started after cancellation'
    $script:pending=$true;$script:polls=0
    $caught=$null;try{Wait-CenmMutationResult test upload 7414 -WaitSeconds 0}catch{$caught=$_}
    Assert ((Test-CenmCancelledRecord $caught) -and $caught.Exception.Data['CenmUnconfirmed'] -and $script:prompts -eq 0) 'Unknown result was treated as confirmed cancellation or prompted for resend'
    Remove-Item -LiteralPath $env:CENM_CANCEL_FILE
    $scan=Join-Path $testRoot 'scan';$null=New-Item -ItemType Directory -Path $scan
    foreach($cc in @('007414','007415')){[IO.File]::WriteAllText((Join-Path $scan ('0014-'+$cc+'-2023-VB.pdf')),'fixture')}
    $box=@{SoThung='137';Name='THÙNG 137';Path=$scan;NgayBatDau='22/09/2023';NgayKetThuc='22/09/2023'}
    $history=Start-CenmBoxHistory -Box $box
    function Set-CenmListPage {param($SessionId,$Page)@{total=1;rows=@(@{id='1';number='HS1'},@{id='2';number='HS2'})}}
    function Select-CenmDossierRow {param($SessionId,$RowId,[switch]$ForceReload)}
    function Get-CenmSelectedCC {param($SessionId,$RowId)if($RowId -eq '1'){'007414'}else{'007415'}}
    function Get-CenmAttachmentVerification {param($SessionId,$RowId,$FilePath) @{ok=$true;wrongNames=@()}}
    $script:processed=0
    function Invoke-CenmResumableUpload {param($SessionId,$Row,$File,$ExpectedSoCC)$script:processed++;[IO.File]::WriteAllText($env:CENM_CANCEL_FILE,'cancel')}
    $caught=$null
    try{Invoke-CenmSequentialFiles test $scan -OnProgress {param($Uploaded,$Total,$Phase)Update-CenmBoxHistory -Entry $history -Uploaded $Uploaded -Total $Total}}catch{$caught=$_}
    Assert ((Test-CenmCancelledRecord $caught) -and $script:processed -eq 1 -and $history.Record.Uploaded -eq 1) 'Cancellation lost confirmed count or continued to next PDF'
    Update-CenmBoxHistory -Entry $history -State cancelled -ErrorMessage $caught.Exception.Message
    $record=@(Get-CenmBoxHistory)[0]
    Assert ($record.State -eq 'cancelled' -and $record.Uploaded -eq 1 -and $record.Total -eq 2) 'Cancelled history not preserved'
    'PASS: no new send after cancel; in-flight request awaited exactly once; unknown callback not resent; confirmed count/history retained; second PDF untouched. Mock transport only.'
}finally{$env:CENM_CANCEL_FILE=$oldCancel;$env:CENM_DATA_DIR=$oldData}
