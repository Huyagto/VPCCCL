$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
$testRoot = Join-Path $PSScriptRoot 'results'
New-Item -ItemType Directory -Path $testRoot -Force | Out-Null
Initialize-CenmRuntime -Root $testRoot
function Assert($Condition, $Message) { if (-not $Condition) { throw $Message } }
function Start-Sleep { param($Seconds, $Milliseconds) }
function Show-CenmConnectionRetry { param($Number, $Stage) $script:prompts++; return $false }
function Wait-CenmPageIdle { param($SessionId) }
function Click-CenmNotarizationTab { param($SessionId) }
function Resolve-CenmVerificationConnection { param($SessionId) }
function Throw-NoAlert {
    $record = [Management.Automation.ErrorRecord]::new([Exception]::new('No alert'), 'alert', 'NotSpecified', $null)
    $record.ErrorDetails = [Management.Automation.ErrorDetails]::new('{"value":{"error":"no such alert"}}')
    throw $record
}

$files = @(
    [pscustomobject]@{Name='0014-007414-2023-VB.pdf';FullName='C:\0014-007414-2023-VB.pdf'},
    [pscustomobject]@{Name='0014-007399-2023-VB.pdf';FullName='C:\0014-007399-2023-VB.pdf'})
$lookup = Get-CenmFileIndex $files
Assert ($lookup[(Get-CenmCCKey '007399')].Name -eq $files[1].Name) 'CC mapping failed'
$rejected = $false
try { $null = Get-CenmFileIndex @($files[0], $files[0]) } catch { $rejected = $true }
Assert $rejected 'Duplicate CC accepted'

$uploaded = [Collections.Generic.HashSet[string]]::new()
$null = $uploaded.Add('7414')
$report = Join-Path $testRoot 'missing.csv'
if (Test-Path -LiteralPath $report) { Remove-Item -LiteralPath $report }
$rejected = $false
try { Confirm-CenmBoxComplete $lookup $uploaded $report } catch { $rejected = $true }
Assert $rejected 'Missing file did not block completion'
Assert ((Import-Csv $report).Status -eq 'MISSING_RECORD') 'Missing file not reported'

$script:attempts = 0
$result = Invoke-CenmReadWithRecovery test HS1 {
    $script:attempts++
    if ($script:attempts -eq 1) { throw 'The remote server returned an error: (500)' }
    return 'recovered'
}
Assert ($result -eq 'recovered' -and $script:attempts -eq 2) 'Read recovery failed'
$script:attempts = 0
$bounded = $false
try { Invoke-CenmReadWithRecovery test HS7 {
    $script:attempts++
    if ($script:attempts -le 7) { throw 'Lỗi đường truyền' }
    return 'recovered-after-seven'
} } catch { $bounded = ($_.Exception.Message.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}','') -match 'sau 3 lan'; Assert (Test-CenmVerificationConnectionError $_) 'Exhausted read recovery lost its connection classification' }
Assert ($bounded -and $script:attempts -eq 4) 'Repeated read failure did not stop after three recovery attempts'

$script:scenario = 'lost-upload-response'
$script:sends = 0
$script:deletes = 0
$script:polls = 0
$script:prompts = 0
$script:confirmed = 0
function Invoke-WebDriver {
    param($Method, $Path, $Body)
    if ($Path.EndsWith('/alert/text')) {
        if ($script:scenario -eq 'lost-delete-response' -and $script:confirmed -lt 2) {
            return 'Co xoa khong?'
        }
        Throw-NoAlert
    }
    if ($Path.EndsWith('/alert/accept')) { $script:confirmed++; return }
    if ($Path.EndsWith('/value')) {
        $script:sends++
        throw 'The remote server returned an error: (500)'
    }
    if ($Path.EndsWith('/click')) {
        $script:deletes++
        throw 'The remote server returned an error: (500)'
    }
    if ($Path.EndsWith('/execute/sync')) {
        if ($Body.script.Contains('const ownClick')) {
            return @{'element-6066-11e4-a52e-4f735466cecf'='file-input'}
        }
        if ($Body.script.Contains('window.__cenmDeleteHook')) {
            return @{localOnly=$false;button=@{'element-6066-11e4-a52e-4f735466cecf'='delete-button'}}
        }
        if ($Body.script.Contains('const kind = arguments[0]')) {
            $script:polls++
            if ($script:scenario -eq 'persistent') { throw 'The remote server returned an error: (500)' }
            if ($script:scenario -eq 'rejected') { return @{done=$true;ok=$false} }
            if ($script:scenario -eq 'lost-delete-response' -and $script:confirmed -lt 2) { return @{done=$false;ok=$false} }
            return @{done=$true;ok=$true}
        }
        return $true
    }
    throw "Unexpected request $Method $Path"
}
Send-CenmDossierFile test 101 $files[0].FullName 7414
Assert ($script:sends -eq 1 -and $script:polls -eq 1) 'Lost response caused repeated upload'

$script:scenario = 'persistent'
$script:sends = 0
$script:polls = 0
$rejected = $false;$failure=$null
try { Send-CenmDossierFile test 101 $files[0].FullName 7414 } catch { $rejected = $true;$failure=$_ }
Assert ($rejected -and $script:sends -eq 1 -and $script:polls -eq 3 -and $script:prompts -eq 0 -and (Test-CenmMissingConnection -Record $failure)) 'Uncertain upload did not request automatic recovery safely'

$script:scenario = 'rejected'
$script:sends = 0
$rejected = $false
try { Send-CenmDossierFile test 101 $files[0].FullName 7414 } catch { $rejected = $true }
Assert ($rejected -and $script:sends -eq 1) 'Rejected upload resent'

$testPdf = Join-Path $testRoot '0014-007414-2023-VB.pdf'
[IO.File]::WriteAllText($testPdf, '%PDF-1.4 test fixture only')
$script:inspections = 0
function Get-CenmAttachmentVerification {
    param($SessionId,$RowId,$FilePath)
    $script:inspections++
    if ($script:inspections -eq 1) { return @{wrongNames=@('0014-007399-2023-VB')} }
    return @{wrongNames=@();ok=$true}
}
$script:scenario='lost-delete-response'
$script:polls=0
Remove-CenmIncorrectAttachments test 101 $testPdf 7414
Assert ($script:deletes -eq 1 -and $script:confirmed -eq 2 -and $script:inspections -eq 2) 'Delete recovery failed or deleted twice'

$events = @(Get-Content $script:CenmLogPath | ForEach-Object { ($_ | ConvertFrom-Json).Event })
Assert ($events -contains 'MUTATION_ACK' -and $events -contains 'MUTATION_CONNECTION_RECOVERY' -and $events -contains 'PDF_UNMATCHED') 'Required log events missing'
Write-Output 'PASS: CC mapping, duplicate rejection, missing-file blocker, read recovery, no repeated upload/delete, rejection, cancellation, structured logs.'
