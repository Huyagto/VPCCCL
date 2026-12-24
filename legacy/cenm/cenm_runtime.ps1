function Initialize-CenmRuntime {
    param([string]$Root = (Get-CenmDataDirectory))
    if ($env:CENM_DATA_DIR) { $Root = $env:CENM_DATA_DIR }
    $env:CENM_DATA_DIR = [IO.Path]::GetFullPath($Root)
    $temporary = Join-Path $Root 'temp'
    $null = [IO.Directory]::CreateDirectory($temporary)
    $env:TEMP = $temporary
    $env:TMP = $temporary
    if ($script:CenmLogPath) { return }
    if ($env:CENM_RUN_LOG -and (Test-Path -LiteralPath $env:CENM_RUN_LOG)) {
        $script:CenmLogPath = $env:CENM_RUN_LOG
        $script:CenmReportDirectory = Split-Path $script:CenmLogPath -Parent
        $script:CenmContext = @{}
        return
    }
    $directory = Join-Path $Root 'logs'
    if($env:CENM_LOG_DIR){$directory=$env:CENM_LOG_DIR}
    New-Item -ItemType Directory -Path $directory -Force | Out-Null
    $script:CenmLogPath = Join-Path $directory ('run-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '-' + [guid]::NewGuid().ToString('N').Substring(0, 6) + '.jsonl')
    $script:CenmContext = @{}
    $script:CenmReportDirectory = $directory
    $env:CENM_RUN_LOG = $script:CenmLogPath
    Write-CenmLog 'RUN_STARTED' @{ ScriptRoot = $Root; Process = $PID }
}

function Write-CenmStatusSnapshot {
    param([Parameter(Mandatory)][string]$Path,[Parameter(Mandatory)][string]$Json)
    $directory=Split-Path $Path -Parent
    $null=[IO.Directory]::CreateDirectory($directory)
    $ticks=[Math]::Max([DateTime]::UtcNow.Ticks,([long]$script:CenmStatusTicks+1))
    $script:CenmStatusTicks=$ticks
    $prefix=[IO.Path]::GetFileName($Path)+'.s'
    $destination=Join-Path $directory ($prefix+$ticks.ToString('D19')+'-'+[guid]::NewGuid().ToString('N')+'.json')
    $temporary=$destination+'.tmp'
    try{
        [IO.File]::WriteAllText($temporary,$Json,[Text.UTF8Encoding]::new($false))
        [IO.File]::Move($temporary,$destination)
    }finally{try{if([IO.File]::Exists($temporary)){[IO.File]::Delete($temporary)}}catch{}}
    try{
        Get-ChildItem -LiteralPath $directory -Filter ($prefix+'*.json') -File |
            Where-Object {$_.Name -match ('^'+[regex]::Escape($prefix)+'\d{19}-[a-f0-9]{32}\.json$')} |
            Sort-Object Name -Descending | Select-Object -Skip 2 | ForEach-Object {try{[IO.File]::Delete($_.FullName)}catch{}}
    }catch{}
}

function Read-CenmStatusSnapshot {
    param([Parameter(Mandatory)][string]$Path)
    $directory=Split-Path $Path -Parent
    $prefix=[IO.Path]::GetFileName($Path)+'.s'
    $paths=@(Get-ChildItem -LiteralPath $directory -Filter ($prefix+'*.json') -File -ErrorAction SilentlyContinue |
        Where-Object {$_.Name -match ('^'+[regex]::Escape($prefix)+'\d{19}-[a-f0-9]{32}\.json$')} |
        Sort-Object Name -Descending | Select-Object -ExpandProperty FullName)
    foreach($candidate in @($paths)+@($Path)){
        $stream=$null;$reader=$null
        try{
            $stream=[IO.File]::Open($candidate,'Open','Read',([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
            $reader=[IO.StreamReader]::new($stream,[Text.Encoding]::UTF8)
            $value=$reader.ReadToEnd()|ConvertFrom-Json
            if($value -and $value.State -and $null -ne $value.Message){return $value}
        }catch{}finally{if($reader){$reader.Dispose()}elseif($stream){$stream.Dispose()}}
    }
}

function Get-CenmWorkspaceRoot {
    $source = [IO.Path]::GetFullPath($PSScriptRoot)
    $parent = Split-Path $source -Parent
    if ((Split-Path $source -Leaf) -eq 'cenm' -and (Split-Path $parent -Leaf) -eq 'legacy') {
        return Split-Path $parent -Parent
    }
    return $source
}

function Get-CenmDataDirectory {
    if (-not [string]::IsNullOrWhiteSpace($env:CENM_DATA_DIR)) { return [IO.Path]::GetFullPath($env:CENM_DATA_DIR) }
    return Join-Path (Get-CenmWorkspaceRoot) 'CENMScan-backup'
}

function Get-CenmTemporaryDirectory {
    $directory = Join-Path (Get-CenmDataDirectory) 'temp'
    $null = [IO.Directory]::CreateDirectory($directory)
    return $directory
}

function Remove-CenmChromeProfile {
    if (-not $script:CenmChromeProfileDirectory) { return }
    $path = [IO.Path]::GetFullPath($script:CenmChromeProfileDirectory)
    $temporary = [IO.Path]::GetFullPath((Get-CenmTemporaryDirectory)).TrimEnd('\','/')
    if ([IO.Path]::GetDirectoryName($path) -ne $temporary -or [IO.Path]::GetFileName($path) -notmatch '^chrome-[a-f0-9]{32}$') {
        throw 'Thu muc Chrome tam nam ngoai thu muc du lieu ung dung.'
    }
    try {
        if ([IO.Directory]::Exists($path)) { [IO.Directory]::Delete($path,$true) }
    } catch { Write-CenmLog 'CHROME_PROFILE_CLEANUP_FAILED' @{Error=$_.Exception.Message} }
    $script:CenmChromeProfileDirectory = $null
}

function Write-CenmLog {
    param([string]$Event, $Data = @{})
    if (-not $script:CenmLogPath) { return }
    $entry = @{ Time = [DateTimeOffset]::Now.ToString('o'); Event = $Event; Context = $script:CenmContext; Data = $Data }
    $line = $entry | ConvertTo-Json -Depth 12 -Compress
    [IO.File]::AppendAllText($script:CenmLogPath, $line + [Environment]::NewLine, [Text.UTF8Encoding]::new($false))
}

function Get-CenmChromeDriver {
    param([string]$ChromeVersion,[string]$BundledRoot,[string]$CacheRoot)
    $build=($ChromeVersion.Split('.')[0..2]) -join '.'
    $relative=Join-Path $build 'chromedriver-win64\chromedriver.exe'
    $bundled=Join-Path $BundledRoot $relative
    if(Test-Path -LiteralPath $bundled){return $bundled}
    $driver=Join-Path $CacheRoot $relative
    if(Test-Path -LiteralPath $driver){return $driver}
    $mutex=[Threading.Mutex]::new($false,('Local\CENMChromeDriver-'+$build))
    $owned=$false
    try{
        $deadline=[datetime]::UtcNow.AddSeconds(180)
        while(-not $owned -and [datetime]::UtcNow -lt $deadline){
            Assert-CenmNotCancelled
            try{$owned=$mutex.WaitOne(400)}catch [Threading.AbandonedMutexException]{$owned=$true}
        }
        if(-not $owned){throw 'Phien khac dang chuan bi ChromeDriver. Vui long thu lai sau.'}
        if(Test-Path -LiteralPath $driver){return $driver}
        [Net.ServicePointManager]::SecurityProtocol=[Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $metadataUrl='https://googlechromelabs.github.io/chrome-for-testing/latest-patch-versions-per-build.json'
        $stage='CHROMEDRIVER_METADATA';$requestUrl=$metadataUrl
        Write-CenmLog $stage @{ChromeVersion=$ChromeVersion;Url=$requestUrl}
        if(Get-Command Set-CenmClientStatus -ErrorAction SilentlyContinue){Set-CenmClientStatus "Chrome $ChromeVersion can driver moi. Dang tai thong tin driver..."}
        $metadata=Invoke-RestMethod -Uri $metadataUrl -TimeoutSec 30
        $release=$metadata.builds.PSObject.Properties[$build].Value.version
        if(-not $release -or $release -notmatch '^\d+\.\d+\.\d+\.\d+$'){throw "Khong tim thay ChromeDriver cho Chrome $ChromeVersion."}
        $requestUrl="https://storage.googleapis.com/chrome-for-testing-public/$release/win64/chromedriver-win64.zip"
        $stage='CHROMEDRIVER_DOWNLOAD'
        Write-CenmLog $stage @{ChromeVersion=$ChromeVersion;Url=$requestUrl}
        if(Get-Command Set-CenmClientStatus -ErrorAction SilentlyContinue){Set-CenmClientStatus 'Dang tai ChromeDriver. Chi tai mot lan cho moi ban Chrome.'}
        $cache=Join-Path $CacheRoot $build
        $null=New-Item -ItemType Directory -Path $cache -Force
        $archive=Join-Path $cache 'driver.zip'
        try{
            Invoke-WebRequest -UseBasicParsing -Uri $requestUrl -OutFile $archive -TimeoutSec 120 | Out-Null
            Expand-Archive -LiteralPath $archive -DestinationPath $cache -Force
        }finally{if(Test-Path -LiteralPath $archive){Remove-Item -LiteralPath $archive -Force}}
        if(-not (Test-Path -LiteralPath $driver)){throw 'Driver tai ve khong co chromedriver.exe.'}
        Write-CenmLog 'CHROMEDRIVER_READY' @{ChromeVersion=$ChromeVersion;Path=$driver}
        return $driver
    }catch{
        if(Test-CenmCancelledRecord $_){throw}
        Write-CenmLog 'CHROMEDRIVER_SETUP_FAILED' @{Stage=$stage;ChromeVersion=$ChromeVersion;Url=$requestUrl;Error=$_.Exception.Message}
        throw "Khong chuan bi duoc ChromeDriver cho Chrome $ChromeVersion. Buoc: $stage. Dia chi: $requestUrl. Loi: $($_.Exception.Message)"
    }finally{if($owned){$mutex.ReleaseMutex()};$mutex.Dispose()}
}

function Get-CenmErrorText {
    param($Record)
    try {
        $errorValue = ($Record.ErrorDetails.Message | ConvertFrom-Json).value
        if ($errorValue.message) { return [string]$errorValue.message }
    } catch { }
    return [string]$Record.Exception.Message
}

function Enter-CenmUploadRowLock {
    param([string]$RowId,[int]$WaitSeconds=180)
    if(-not $env:CENM_SHARED_ROW_LOCK_DIR){return $null}
    $null=New-Item -ItemType Directory -Path $env:CENM_SHARED_ROW_LOCK_DIR -Force
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$key=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($RowId))).Replace('-','')}finally{$sha.Dispose()}
    $path=Join-Path $env:CENM_SHARED_ROW_LOCK_DIR ($key+'.lock')
    $deadline=[datetime]::UtcNow.AddSeconds($WaitSeconds)
    while($true){
        Assert-CenmNotCancelled
        try{return [IO.File]::Open($path,'OpenOrCreate','ReadWrite','None')}
        catch [IO.IOException]{if([datetime]::UtcNow -ge $deadline){throw 'Ho so dang duoc phien khac xu ly. Chua gui file. Hay thu lai sau.'};Start-Sleep -Milliseconds 200}
    }
}

function Test-CenmCancelRequested {
    return ($env:CENM_CANCEL_FILE -and [IO.File]::Exists($env:CENM_CANCEL_FILE))
}

function New-CenmCancellationError {
    param([switch]$Unconfirmed)
    $message=if($Unconfirmed){'Đã dừng theo yêu cầu. Chưa xác nhận được kết quả file cuối; chương trình không gửi lại. Xem Chrome và log trước khi tiếp tục.'}else{'Đã hủy theo yêu cầu. Các file đã lưu được giữ nguyên.'}
    $exception=[OperationCanceledException]::new($message)
    $exception.Data['CenmCancelled']=$true;$exception.Data['CenmUnconfirmed']=[bool]$Unconfirmed
    return $exception
}

function Test-CenmCancelledRecord {
    param($Record)
    $exception=$Record.Exception
    while($null -ne $exception){if($exception.Data['CenmCancelled']){return $true};$exception=$exception.InnerException}
    return $false
}

function Assert-CenmNotCancelled {
    if(Test-CenmCancelRequested){throw (New-CenmCancellationError -Unconfirmed:([bool]$script:CenmMutationPending))}
}

function Invoke-CenmReadWithRecovery {
    param([string]$SessionId, [string]$Number, [scriptblock]$Operation, [scriptblock]$GetProgress)
    $attempt = 0
    $lastProgress = if ($GetProgress) { & $GetProgress }
    while ($true) {
        try { return (& $Operation) }
        catch {
            if ($script:CenmUploadInProgress -and (Test-CenmMissingConnection -Record $_)) { throw }
            if (-not (Test-CenmVerificationConnectionError -Record $_)) { throw }
            if ($GetProgress) {
                $currentProgress = & $GetProgress
                if ($currentProgress -gt $lastProgress) { $attempt = 0 }
                $lastProgress = $currentProgress
            }
            $attempt++
            if ($attempt -gt 3) {
                $lastError = ((Get-CenmErrorText $_) -split '[\r\n]')[0]
                throw "CENM_RELOGIN_REQUIRED: Không thể khôi phục CENM sau 3 lần. Lỗi cuối: $lastError. Xem log: $script:CenmLogPath"
            }
            Write-CenmLog 'READ_RETRY' @{ Attempt = $attempt; Number = $Number; Error = (Get-CenmErrorText $_) }
            if(Get-Command Set-CenmClientStatus -ErrorAction SilentlyContinue){
                $statusMessage="Mất kết nối CENM. Đang tự khôi phục lần $attempt/3..."
                Set-CenmClientStatus $statusMessage $script:CenmActiveBoxIndex
            }
            $recoveryRecord = $_
            $recoveryAttempts = 0
            while ($true) {
                Assert-CenmNotCancelled
                $recoveryAttempts++
                try {
                    Resolve-CenmVerificationConnection -SessionId $SessionId -Record $recoveryRecord
                    break
                } catch {
                    Write-CenmLog 'READ_RECOVERY_FAILED' @{Attempt=$attempt;Number=$Number;Error=(Get-CenmErrorText $_)}
                    if (-not (Test-CenmVerificationConnectionError -Record $_)) { throw }
                    if ($recoveryAttempts -ge 3) { throw ('CENM_RELOGIN_REQUIRED: Khong the khoi phuc trang sau 3 lan. Loi cuoi: '+(Get-CenmErrorText $_)+'. Da dung; cac file da luu duoc giu nguyen. Xem log: '+$script:CenmLogPath) }
                    $recoveryRecord = $_
                    # Never run the original operation against a partially restored page.
                    for ($pause = 0; $pause -lt 5; $pause++) {
                        Assert-CenmNotCancelled
                        Start-Sleep -Seconds 1
                    }
                }
            }
            # Retry transient failures with a bounded budget and responsive Cancel.
            $delay=2*$attempt
            for($waited=0;$waited -lt $delay;$waited++){
                Assert-CenmNotCancelled
                Start-Sleep -Seconds 1
            }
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
                $plain = ((($alert.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '') -replace '[đĐ]', 'd').ToLowerInvariant().Trim())
                $connectionLost = Test-CenmRecoverableConnectionText -Text $alert
                $allowed = $connectionLost -or
                    ($Kind -eq 'upload' -and $plain -match 'luu file thanh cong') -or
                    ($Kind -eq 'delete' -and $plain -in @('co xoa khong?', 'co dong y xoa file khong?'))
                if (-not $allowed) { throw "Trang bao loi: $alert" }
                Write-CenmLog 'PAGE_NOTICE' @{ Kind = $Kind; Message = $alert }
                $null = Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}
                if ($connectionLost) { throw "CENM_RELOGIN_REQUIRED: $alert" }
            } catch {
                if (Test-CenmMissingConnection -Record $_) { throw }
                if ($_.ErrorDetails.Message -notmatch 'no such alert') { throw }
            }
            $status = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
                script = @'
const kind = arguments[0];
const normalize = text => (text || '').normalize('NFD').replace(/[\u0300-\u036f]/g,'').replace(/[đĐ]/g,'d').replace(/\s+/g,' ').trim().toLowerCase();
const notices = [...document.querySelectorAll('.sweet-alert,.swal2-popup,.swal-modal,[role="alert"],[role="alertdialog"]')].filter(el => el.getClientRects().length);
const connectionNotice = notices.find(el => /chua khai bao ket noi|loi duong truyen|chua dang nhap|vui long dang nhap|dang nhap lai|phien dang nhap.{0,30}(het han|khong hop le)|het phien|not logged in|login required|session expired/i.test(normalize(el.textContent)));
if (connectionNotice) return {connectionLost: true};
const state = kind === 'upload' ? window.__cenmUpload : window.__cenmDeleteResult;
const overwriteNotice = kind === 'upload' && notices.find(el => {
    const text = normalize(el.textContent);
    return text.includes('canh bao de file') || (text.includes('upload de vao') && text.includes('co de len file cu khong'));
});
if (overwriteNotice) {
    const buttons = [...overwriteNotice.querySelectorAll('button,input[type="button"],input[type="submit"],a')];
    const decline = buttons.find(button => normalize(button.textContent || button.value) === 'khong dong y');
    if (decline) decline.click();
    if (state) {
        state.done = true;
        state.ok = false;
        state.duplicate = true;
        state.declined = !!decline;
    }
    return state || {done: true, ok: false, duplicate: true, declined: !!decline};
}
if (state && state.done && state.ok) {
    const popup = document.querySelector('.swal2-popup');
    if (popup && /luu file thanh cong/.test((popup.textContent || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()))
        popup.querySelector('.swal2-confirm')?.click();
}
return state || {done: false, ok: false};
'@
                args = @($Kind)
            }
            if ($status.connectionLost) { throw 'CENM_RELOGIN_REQUIRED: mat ket noi hoac chua dang nhap' }
            if ($status.done) {
                $script:CenmMutationPending=$false
                if ($status.duplicate) {
                    Write-CenmLog 'UPLOAD_OVERWRITE_DECLINED' @{ Declined=[bool]$status.declined }
                    if (-not $status.declined) { throw 'CENM báo file đã tồn tại nhưng không tìm thấy đúng nút Không đồng ý. Chương trình đã dừng và không ghi đè.' }
                    return [pscustomobject]@{ DuplicateDeclined=$true }
                }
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
        if ($attempt -ge 3) {
            Write-CenmLog 'MUTATION_CONNECTION_RECOVERY' @{ Kind = $Kind; Number=$Number }
            throw "CENM_RELOGIN_REQUIRED: mat ket noi khi cho ket qua $Kind"
        }
        if ((Get-Date) -ge $deadline) {
            Write-CenmLog 'MUTATION_UNCONFIRMED' @{ Kind = $Kind }
            if(Test-CenmCancelRequested){throw (New-CenmCancellationError -Unconfirmed)}
            throw "Chua xac nhan ket qua $Kind. Da dung an toan, khong tu gui lai. Xem log: $script:CenmLogPath"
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
