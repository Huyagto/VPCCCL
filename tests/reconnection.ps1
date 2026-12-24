$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
function Assert($Condition, $Message) { if (-not $Condition) { throw $Message } }
function Write-CenmLog { param($Event,$Data) }
function Set-CenmClientStatus { param($Message,$Index) }
function Start-Sleep { param($Seconds,$Milliseconds) }
$script:steps = [Collections.Generic.List[string]]::new()
$script:window = 'menu'
function Throw-UnexpectedConnectionAlert {
    $record=[Management.Automation.ErrorRecord]::new([Exception]::new('unexpected alert open'),'alert','NotSpecified',$null)
    $record.ErrorDetails=[Management.Automation.ErrorDetails]::new('{"value":{"error":"unexpected alert open","data":{"text":"Lỗi đường truyền"}}}')
    throw $record
}
function Invoke-WebDriver {
    param($Method,$Path,$Body)
    if ($Path.EndsWith('/window/handles')) { return @('menu','dossier') }
    if ($Path.EndsWith('/alert/text')) {
        if ($script:noticeCount -gt 0) { return 'Chưa khai báo kết nối' }
        $errorRecord = [Management.Automation.ErrorRecord]::new([Exception]::new('no such alert'),'alert','NotSpecified',$null)
        $errorRecord.ErrorDetails = [Management.Automation.ErrorDetails]::new('{"value":{"error":"no such alert"}}')
        throw $errorRecord
    }
    if ($Path.EndsWith('/alert/accept')) { if($script:noticeCount -gt 0){$script:noticeCount--};$script:steps.Add('alert'); return }
    if ($Path.EndsWith('/url') -and $Method -eq 'POST' -and $Body.url -eq 'about:blank') {
        if($script:noticeCount -gt 0){Throw-UnexpectedConnectionAlert}
        $script:steps.Add('blank');return
    }
    if ($Path.EndsWith('/cookie') -and $Method -eq 'DELETE') { $script:steps.Add('cookies'); return }
    if ($Path.EndsWith('/window/new')) { $script:steps.Add('new'); return @{handle='replacement'} }
    if ($Path.EndsWith('/window') -and $Method -eq 'GET') { return $script:window }
    if ($Path.EndsWith('/window') -and $Method -eq 'DELETE') { $script:steps.Add('close'); return }
    if ($Path.EndsWith('/window') -and $Method -eq 'POST') { $script:window=$Body.handle; $script:steps.Add('switch:'+$Body.handle); return }
    throw "Unexpected command: $Method $Path"
}
function Open-CenmAuthenticatedPage { param($SessionId,[switch]$ForceFreshLogin) $script:steps.Add('login') }
function Close-CenmOwnedChrome { $script:steps.Add('close-chrome') }
function New-CenmOwnedChrome { $script:steps.Add('new-chrome') }
function Reload-CenmConnectionPage { param($SessionId) $script:steps.Add('reload') }
function Invoke-CenmLogout { param($SessionId) $script:steps.Add('logout');return $true }
function Set-CenmDateRange { param($SessionId,$NgayBatDau,$NgayKetThuc,$ScanFolder) $script:restoredDates=@($NgayBatDau,$NgayKetThuc);$script:steps.Add('dates') }
function Set-CenmAllUsers { param($SessionId) }
function Click-CenmNotarizationTab { param($SessionId) }
function Set-CenmListPage { param($SessionId,$Page) $script:steps.Add("page:$Page") }
function Select-CenmDossierRow { param($SessionId,$RowId,[switch]$ForceReload) $script:steps.Add("row:$RowId") }
$script:CenmActiveBoxIndex=2
$script:CenmBoxProgress=@{'2'=@{Uploaded=7;Total=20}}
$script:CenmResumeBox=@{NgayBatDau='01/01/2023';NgayKetThuc='02/01/2023';Path='offline'}
$script:CenmResumeRow=@{Page=3;Id='101'}
$script:noticeCount=3
$signalled=$false
try { Wait-CenmMutationResult -SessionId offline -Kind upload -Number 7414 } catch { $signalled = Test-CenmMissingConnection $_ }
Assert $signalled 'Connection notice did not interrupt callback wait'
Restart-CenmConnection -SessionId offline
$firstRecovery=$script:steps -join '|'
Assert ($firstRecovery -eq 'alert|reload|login|dates|page:3|row:101') 'Old menu and dossier windows were not stopped before login and row resume'
Assert ($script:CenmBoxProgress['2'].Uploaded -eq 7) 'Reconnect reset PDF count'
$script:noticeCount=0;$script:steps.Clear();$generic=[Management.Automation.ErrorRecord]::new([Exception]::new('The remote server returned an error: (500)'),'http500','NotSpecified',$null)
Resolve-CenmVerificationConnection -SessionId offline -Record $generic
Assert (($script:steps -join '|') -eq 'reload|login|dates|page:3|row:101') 'Generic 500 did not stop the broken pages, login and restore the row'
foreach($message in @('Lỗi đường truyền','Chưa đăng nhập','Vui lòng đăng nhập lại','Phiên đăng nhập đã hết hạn')){
    $record=[Management.Automation.ErrorRecord]::new([Exception]::new($message),'connection','NotSpecified',$null)
    Assert (Test-CenmVerificationConnectionError -Record $record) "Connection/login notice not classified: $message"
}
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
    $expectedSends=if($alreadySaved){0}else{2}
    Assert ($script:sends -eq $expectedSends) 'Recovery sent an incorrect number of uploads'
    Assert (-not $script:CenmUploadInProgress) 'Upload recovery flag was not cleared'
}
$script:alwaysFail=$true
$script:sends=0
$failed=$false
try { Invoke-CenmResumableUpload -SessionId offline -Row $script:CenmResumeRow -File @{FullName='offline.pdf'} -ExpectedSoCC 7414 } catch { $failed=$true }
Assert ($failed -and $script:sends -eq 4) 'Repeated connection failures did not stop after bounded retries'
'PASS: repeated connection popup quarantine, login, page/row restoration, saved-file check, PDF count preservation, bounded retries.'
$script:CenmResumeDateFrom='09/01/2020';$script:CenmResumeDateTo='09/01/2020'
$script:CenmResumeRow=@{Page=2;Id='past-row';DateFrom='08/01/2020';DateTo='08/01/2020'}
Restart-CenmConnection -SessionId offline
Assert (($script:restoredDates -join ',') -eq '08/01/2020,08/01/2020') 'Recovery used stale date filter instead of current dossier date'
Assert (($script:steps -join '|').EndsWith('page:2|row:past-row')) 'Recovery did not restore past-day page and row'
'PASS: reconnect resumes the exact past-day dossier and page despite stale filter dates.'
