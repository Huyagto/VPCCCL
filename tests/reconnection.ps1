$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'cenm_runtime.ps1')
. (Join-Path $root 'cenm_batch.ps1')
function Assert($Condition, $Message) { if (-not $Condition) { throw $Message } }
function Write-CenmLog { param($Event,$Data) }
function Set-CenmClientStatus { param($Message,$Index) }
function Start-Sleep { param($Seconds,$Milliseconds) }
$script:steps = [Collections.Generic.List[string]]::new()
function Invoke-WebDriver {
    param($Method,$Path,$Body)
    if ($Path.EndsWith('/alert/text')) {
        if ($script:notice) { return 'Chưa khai báo kết nối' }
        $errorRecord = [Management.Automation.ErrorRecord]::new([Exception]::new('no such alert'),'alert','NotSpecified',$null)
        $errorRecord.ErrorDetails = [Management.Automation.ErrorDetails]::new('{"value":{"error":"no such alert"}}')
        throw $errorRecord
    }
    if ($Path.EndsWith('/alert/accept')) { $script:notice=$false; return }
    if ($Path.EndsWith('/window/new')) { $script:steps.Add('new'); return @{handle='replacement'} }
    if ($Path.EndsWith('/window') -and $Method -eq 'GET') { return 'broken' }
    if ($Path.EndsWith('/window') -and $Method -eq 'DELETE') { $script:steps.Add('close'); return }
    if ($Path.EndsWith('/window') -and $Method -eq 'POST') { $script:steps.Add('switch:'+$Body.handle); return }
    throw "Unexpected command: $Method $Path"
}
function Open-CenmAuthenticatedPage { param($SessionId) $script:steps.Add('login') }
function Set-CenmDateRange { param($SessionId,$NgayBatDau,$NgayKetThuc,$ScanFolder) $script:steps.Add('dates') }
function Set-CenmAllUsers { param($SessionId) }
function Click-CenmNotarizationTab { param($SessionId) }
function Set-CenmListPage { param($SessionId,$Page) $script:steps.Add("page:$Page") }
function Select-CenmDossierRow { param($SessionId,$RowId,[switch]$ForceReload) $script:steps.Add("row:$RowId") }
$script:CenmActiveBoxIndex=2
$script:CenmBoxProgress=@{'2'=@{Uploaded=7;Total=20}}
$script:CenmResumeBox=@{NgayBatDau='01/01/2023';NgayKetThuc='02/01/2023';Path='offline'}
$script:CenmResumeRow=@{Page=3;Id='101'}
$script:notice=$true
$signalled=$false
try { Wait-CenmMutationResult -SessionId offline -Kind upload -Number 7414 } catch { $signalled = Test-CenmMissingConnection $_ }
Assert $signalled 'Connection notice did not interrupt callback wait'
Restart-CenmConnection -SessionId offline
Assert (($script:steps -join '|') -eq 'new|switch:broken|close|switch:replacement|login|dates|page:3|row:101') 'Tab replacement or resume order incorrect'
Assert ($script:CenmBoxProgress['2'].Uploaded -eq 7) 'Reconnect reset PDF count'
function Get-CenmSelectedCC { param($SessionId,$RowId) '007414' }
function Get-CenmAttachmentVerification { param($SessionId,$RowId,$FilePath) @{ok=$script:alreadySaved;wrongNames=@()} }
function Remove-CenmIncorrectAttachments { param($SessionId,$RowId,$FilePath,$ExpectedSoCC) }
function Set-CenmAttachmentName { param($SessionId,$RowId,$FilePath) }
function Send-CenmDossierFile {
    param($SessionId,$RowId,$FilePath,$ExpectedSoCC)
    $script:sends++
    if ($script:sends -eq 1 -or $script:alwaysFail) { throw 'Chưa khai báo kết nối' }
}
foreach ($alreadySaved in @($true,$false)) {
    $script:alreadySaved=$alreadySaved
    $script:sends=0
    Invoke-CenmResumableUpload -SessionId offline -Row $script:CenmResumeRow -File @{FullName='offline.pdf'} -ExpectedSoCC 7414
    $expectedSends=if($alreadySaved){1}else{2}
    Assert ($script:sends -eq $expectedSends) 'Recovery sent an incorrect number of uploads'
    Assert (-not $script:CenmUploadInProgress) 'Upload recovery flag was not cleared'
}
$script:alwaysFail=$true
$script:sends=0
$failed=$false
try { Invoke-CenmResumableUpload -SessionId offline -Row $script:CenmResumeRow -File @{FullName='offline.pdf'} -ExpectedSoCC 7414 } catch { $failed=$true }
Assert ($failed -and $script:sends -eq 4) 'Repeated connection failures did not stop after bounded retries'
'PASS: connection notice, tab replacement, login, page/row restoration, saved-file check, PDF count preservation, bounded retries.'
