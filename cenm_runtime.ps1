function Initialize-CenmRuntime {
    param([string]$Root = $PSScriptRoot)
    if ($script:CenmLogPath) { return }
    if ($env:CENM_RUN_LOG -and (Test-Path -LiteralPath $env:CENM_RUN_LOG)) {
        $script:CenmLogPath = $env:CENM_RUN_LOG
        $script:CenmReportDirectory = Split-Path $script:CenmLogPath -Parent
        $script:CenmContext = @{}
        return
    }
    if ($env:CENM_DATA_DIR) { $Root = $env:CENM_DATA_DIR }
    $directory = Join-Path $Root 'logs'
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    $script:CenmLogPath = Join-Path $directory ('run-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6) + '.jsonl')
    $script:CenmContext = @{}
    $script:CenmReportDirectory = $directory
    $env:CENM_RUN_LOG = $script:CenmLogPath
    Write-CenmLog 'RUN_STARTED' @{ ScriptRoot = $Root; Process = $PID }
}

function Write-CenmLog {
    param([string]$Event, $Data = @{})
    if (-not $script:CenmLogPath) { return }
    $entry = @{ Time = [DateTimeOffset]::Now.ToString('o'); Event = $Event; Context = $script:CenmContext; Data = $Data }
    $line = $entry | ConvertTo-Json -Depth 12 -Compress
    [IO.File]::AppendAllText($script:CenmLogPath, $line + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
}

function Get-CenmErrorText {
    param($Record)
    try {
        $errorValue = ($Record.ErrorDetails.Message | ConvertFrom-Json).value
        if ($errorValue.message) { return [string]$errorValue.message }
    } catch { }
    return [string]$Record.Exception.Message
}

function Invoke-CenmReadWithRecovery {
    param([string]$SessionId, [string]$Number, [scriptblock]$Operation)
    $attempt = 0
    while ($true) {
        try { return (& $Operation) }
        catch {
            if ($script:CenmUploadInProgress -and (Test-CenmMissingConnection -Record $_)) { throw }
            if (-not (Test-CenmVerificationConnectionError -Record $_)) { throw }
            $attempt++
            Write-CenmLog 'READ_RETRY' @{ Attempt = $attempt; Number = $Number; Error = (Get-CenmErrorText $_) }
            try { Resolve-CenmVerificationConnection -SessionId $SessionId -Record $_ } catch { $attempt = 3 }
            if ($attempt -ge 3) {
                if (-not (Show-CenmConnectionRetry -Number $Number)) { throw 'Da dung theo yeu cau trong khi khoi phuc ket noi.' }
                $attempt = 0
            }
            Start-Sleep -Seconds 2
        }
    }
}

function Wait-CenmMutationResult {
    param([string]$SessionId, [ValidateSet('upload','delete')][string]$Kind, [string]$Number, [int]$WaitSeconds = 180)
    $deadline = (Get-Date).AddSeconds($WaitSeconds)
    $attempt = 0
    while ($true) {
        try {
            try {
                $alert = Invoke-WebDriver GET "/session/$SessionId/alert/text"
                $plain = ($alert.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '').ToLowerInvariant().Trim()
                $allowed = ($plain -match 'chua khai bao ket noi') -or
                    ($Kind -eq 'upload' -and $plain -match 'luu file thanh cong') -or
                    ($Kind -eq 'delete' -and $plain -in @('co xoa khong?', 'co dong y xoa file khong?'))
                if (-not $allowed) { throw "Trang bao loi: $alert" }
                Write-CenmLog 'PAGE_NOTICE' @{ Kind = $Kind; Message = $alert }
                $null = Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}
                if ($plain -match 'chua khai bao ket noi') { throw 'CENM_RELOGIN_REQUIRED: chua khai bao ket noi' }
            } catch {
                if (Test-CenmMissingConnection -Record $_) { throw }
                if ($_.ErrorDetails.Message -notmatch 'no such alert') { throw }
            }
            $status = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
                script = @'
const kind = arguments[0];
const connectionNotice = [...document.querySelectorAll('.swal2-popup,.swal-modal,[role="alert"]')].find(el => el.getClientRects().length && /chua khai bao ket noi/i.test((el.textContent || '').normalize('NFD').replace(/[\u0300-\u036f]/g,'')));
if (connectionNotice) return {connectionLost: true};
const state = kind === 'upload' ? window.__cenmUpload : window.__cenmDeleteResult;
if (state && state.done && state.ok) {
    const popup = document.querySelector('.swal2-popup');
    if (popup && /luu file thanh cong/.test((popup.textContent || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()))
        popup.querySelector('.swal2-confirm')?.click();
}
return state || {done: false, ok: false};
'@
                args = @($Kind)
            }
            if ($status.connectionLost) { throw 'CENM_RELOGIN_REQUIRED: chua khai bao ket noi' }
            if ($status.done) {
                if (-not $status.ok) {
                    Write-CenmLog 'MUTATION_REJECTED' @{ Kind = $Kind }
                    throw "Trang tu choi thao tac $Kind. Khong tu gui lai."
                }
                Write-CenmLog 'MUTATION_ACK' @{ Kind = $Kind }
                return
            }
            $attempt = 0
        } catch {
            if (Test-CenmMissingConnection -Record $_) { throw }
            if ($_.ErrorDetails.Message -match 'unexpected alert open') {
                # Accepting one confirmation can immediately open the next one.
                Write-CenmLog 'MUTATION_NEXT_NOTICE' @{ Kind = $Kind; Error = (Get-CenmErrorText $_) }
                continue
            }
            if (-not (Test-CenmVerificationConnectionError -Record $_)) { throw }
            $attempt++
            Write-CenmLog 'MUTATION_WAIT_CONNECTION' @{ Kind = $Kind; Error = (Get-CenmErrorText $_); Attempt = $attempt }
            # Only observe the original request; never resend a delete or upload.
        }
        if ((Get-Date) -ge $deadline -or $attempt -ge 3) {
            Write-CenmLog 'MUTATION_UNCONFIRMED' @{ Kind = $Kind }
            if (-not (Show-CenmConnectionRetry -Number $Number -Stage $Kind)) {
                throw "Chua xac nhan ket qua $Kind. Da dung, khong tu gui lai. Xem log: $script:CenmLogPath"
            }
            $attempt = 0
            $deadline = (Get-Date).AddSeconds($WaitSeconds)
        }
        Start-Sleep -Milliseconds 500
    }
}

function Confirm-CenmBoxComplete {
    param([hashtable]$FileIndex, $Uploaded, [string]$ReportPath, [switch]$ReportOnly)
    $missing = @($FileIndex.Keys | Where-Object { -not $Uploaded.Contains($_) })
    foreach ($key in $missing) {
        [pscustomobject]@{
            RowId = ''; Number = ''; SoCC = $key; File = $FileIndex[$key].FullName
            Status = 'MISSING_RECORD'; Detail = 'PDF chua duoc ghep va luu vao ho so tuong ung.'
        } | Export-Csv -LiteralPath $ReportPath -Append -NoTypeInformation -Encoding UTF8
        Write-CenmLog 'PDF_UNMATCHED' @{ CC = $key; File = $FileIndex[$key].FullName }
    }
    if ($ReportOnly) { return $missing.Count }
    if ($missing.Count -gt 0) { throw "Con $($missing.Count) PDF chua xu ly. Khong chuyen thung. Xem bao cao: $ReportPath" }
    Write-CenmLog 'BOX_COMPLETE' @{ Files = $Uploaded.Count; Report = $ReportPath }
}
