param(
    [ValidateRange(10, 3600)][int]$TimeoutSeconds = 600,
    [string]$SoThung,
    [string]$QueuePath,
    [string]$CredentialPath,
    [string]$StatusPath,
    [hashtable]$Audit,
    [pscredential]$AuditCredential,
    [switch]$AuditChromeControl
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'cenm_runtime.ps1')
if ($Audit) {
    . (Join-Path $PSScriptRoot 'cenm_audit.ps1')
    $env:CENM_DATA_DIR = Get-CenmAuditDataDirectory
}
Initialize-CenmRuntime
. (Join-Path $PSScriptRoot 'cenm_dates.ps1')
. (Join-Path $PSScriptRoot 'cenm_batch.ps1')
. (Join-Path $PSScriptRoot 'cenm_ui.ps1')
. (Join-Path $PSScriptRoot 'cenm_client.ps1')
. (Join-Path $PSScriptRoot 'cenm_windows.ps1')
. (Join-Path $PSScriptRoot 'cenm_history.ps1')
. (Join-Path $PSScriptRoot 'cenm_errors.ps1')
if ($Audit) {
    . (Join-Path $PSScriptRoot 'cenm_audit.ps1')
    . (Join-Path $PSScriptRoot 'cenm_audit_pdf.ps1')
    if ($Audit.SignWithToken) { . (Join-Path $PSScriptRoot 'cenm_audit_token.ps1') }
}
elseif ($QueuePath) { $boxes = @(Import-Clixml -LiteralPath $QueuePath) }
elseif ($SoThung) { $boxes = @(Get-CenmBox -SoThung $SoThung) }
else { Show-CenmClient; return }
$script:CenmBoxProgress = @{}
$script:CenmBrowsers = @{}
$script:CenmEditionSlug=''
$editionPath=Join-Path $PSScriptRoot 'EDITION.txt'
if(Test-Path -LiteralPath $editionPath){$editionLines=@(Get-Content -LiteralPath $editionPath -Encoding UTF8);if($editionLines.Count -gt 2){$script:CenmEditionSlug=[string]$editionLines[2]}}
function ConvertTo-CenmEditionStatus([string]$Message,[string]$State){
    if($script:CenmEditionSlug -ne 'Kiet' -or $State -eq 'failed'){return $Message}
    switch -Regex ($Message){
        'Mất kết nối|Đang đóng tab|Đang đăng nhập lại' {return 'Kiệt đang nhập viện, đợi xíu...'}
        'Đã đăng nhập lại' {return 'Kiệt xuất viện rồi, làm tiếp nha!'}
        'Đang upload' {return ($Message -replace '^Đang upload','Kiệt đang up file, đợi xíu...')}
        'Đang dò ngày kế tiếp' {return ($Message -replace '^Đang dò ngày kế tiếp','Kiệt đang lục hồ sơ ngày hôm sau...')}
        'Đang tìm hồ sơ' {return ($Message -replace '^Đang tìm hồ sơ','Kiệt đang lục hồ sơ, đợi xíu...')}
        'Đang kiểm tra' {return ($Message -replace '^Đang kiểm tra','Kiệt đang kiểm tra lại...')}
        'Đang mở Chrome|Chrome đang chạy ẩn' {return 'Kiệt đang mở Chrome bí mật, đợi xíu...'}
        'Đang đăng nhập' {return 'Kiệt đang đăng nhập, đợi xíu...'}
        'Đang xử lý' {return ($Message -replace '^Đang xử lý','Kiệt đang xử lý')}
        'Đã hoàn tất:' {return ($Message -replace '^Đã hoàn tất:','Kiệt làm xong rồi:')}
        'Đã hoàn tất tất cả thùng' {return 'Kiệt làm xong hết rồi!'}
        default {return $Message}
    }
}
function Set-CenmClientStatus([string]$Message, [int]$Index = -1, [string]$State = 'running') {
    $Message=ConvertTo-CenmEditionStatus $Message $State
    if ($StatusPath) {
        $errorInfo = $null
        if ($State -eq 'failed') {
            $errorInfo = New-CenmErrorInfo -Message $Message -BoxName $script:CenmResumeBox.Name -Dossier $script:CenmContext.Number -File $script:CenmContext.File -Stage $script:CenmContext.Stage -LogPath $script:CenmLogPath
        }
        $data = @{ Message = $Message; Index = $Index; State = $State; Uploads = $script:CenmBoxProgress; Browsers = $script:CenmBrowsers; ErrorInfo = $errorInfo; HistoryId=$script:CenmHistoryEntry.Record.Id } | ConvertTo-Json -Depth 6 -Compress
        Write-CenmStatusSnapshot -Path $StatusPath -Json $data
    } elseif ($Audit -and $State -eq 'running') {
        Write-CenmAuditProgress STATUS $Message
    }
}
Set-CenmClientStatus 'Đang mở Chrome...'
Assert-CenmNotCancelled
$chrome = @(
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
    "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $chrome) { throw 'Khong tim thay Google Chrome.' }

# Reuse exact-build bundled/shared drivers before any network access.
$version = (Get-Item -LiteralPath $chrome).VersionInfo.ProductVersion
$driverCacheRoot=Get-CenmDataDirectory
$driverPath=Get-CenmChromeDriver -ChromeVersion $version -BundledRoot (Join-Path $PSScriptRoot '.cenm-driver') -CacheRoot (Join-Path $driverCacheRoot 'drivers')

$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
Assert-CenmNotCancelled
$listener.Start()
$port = $listener.LocalEndpoint.Port
$listener.Stop()
$baseUrl = "http://127.0.0.1:$port"
$driverProcess = $null
$sessionId = $null
$accountSessionMutex = $null
$accountSessionMutexOwned = $false
$auditYearLocks = [Collections.Generic.List[Threading.Mutex]]::new()
$auditSigningLease = $null
$auditDownloadDirectory = $null

function Invoke-WebDriver([string]$Method, [string]$Path, $Body = $null, [switch]$SkipAlertPreflight) {
    # Callers retain their session argument across recovery. Route those calls
    # to the single active session owned by this worker.
    if ($script:CenmActiveSessionId -and $Path -match '^/session/[^/]+') {
        $Path = $Path -replace '^/session/[^/]+', ('/session/' + $script:CenmActiveSessionId)
    }
    # Inspect alerts before DOM/navigation commands.
    $activeId = ([regex]::Match($Path,'^/session/([^/]+)/')).Groups[1].Value
    $connectionCheck = Get-Command Test-CenmRecoverableConnectionText -ErrorAction SilentlyContinue
    $checkAlerts = $activeId -and $Path -notmatch '/alert/|/window(?:/|$)'
    if ($checkAlerts -and -not $SkipAlertPreflight -and ($Audit -or $connectionCheck)) {
        $notice=$null
        try { $notice=Invoke-WebDriver GET "/session/$activeId/alert/text" }
        catch { if ($_.ErrorDetails.Message -notmatch 'no such alert') { throw } }
        if ($notice -and $connectionCheck -and (Test-CenmRecoverableConnectionText -Text $notice)) {
            Write-CenmLog 'CONNECTION_ALERT_DETECTED' @{Message=$notice;BlockedPath=$Path}
            throw "CENM_RELOGIN_REQUIRED: $notice"
        }
        if ($Audit -and $notice) {
            if (Test-CenmAuditTokenPermissionNotice $notice) { throw "CENM_TOKEN_PERMISSION: $notice" }
            $null = Close-CenmAuditSigningSuccessNotice -SessionId $activeId -Text $notice -IgnoreAttempt:($Path -like '*/element/*/click')
        }
    }
    $requestTimeout=30
    if($Method -eq 'POST' -and $Path -eq '/session'){$requestTimeout=120}
    elseif($Path -match '/url$'){$requestTimeout=65}
    elseif($Method -eq 'DELETE'){$requestTimeout=8}
    $request = @{ Method = $Method; Uri = "$baseUrl$Path"; TimeoutSec = $requestTimeout }
    if ($null -ne $Body) {
        $request.ContentType = 'application/json; charset=utf-8'
        $request.Body = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 15 -Compress))
    }
    $retried = $false
    while ($true) {
        try {
            if ($Audit -and $Path -like '*/alert/text') {
                # ChromeDriver sends UTF-8 JSON. Windows PowerShell can guess the wrong charset.
                $response = Invoke-WebRequest -UseBasicParsing @request
                try {
                    $reader = [IO.StreamReader]::new($response.RawContentStream,[Text.Encoding]::UTF8)
                    try { return ($reader.ReadToEnd() | ConvertFrom-Json).value }
                    finally { $reader.Dispose() }
                } finally { $response.RawContentStream.Dispose() }
            }
            return (Invoke-RestMethod @request).value
        }
        catch {
            if ($Audit -and $Path -like '*/alert/text' -and $_.ErrorDetails.Message -match 'no such alert') { throw }
            if ($Audit -and $checkAlerts -and -not $retried -and $_.ErrorDetails.Message -match 'unexpected alert open') {
                $notice = $null
                try { $notice = Invoke-WebDriver GET "/session/$activeId/alert/text" }
                catch { if ($_.ErrorDetails.Message -notmatch 'no such alert') { throw } }
                if ($notice -and (Test-CenmAuditTokenPermissionNotice $notice)) { throw "CENM_TOKEN_PERMISSION: $notice" }
                if ($notice -and (Close-CenmAuditSigningSuccessNotice -SessionId $activeId -Text $notice)) {
                    # Audit scripts select or read data. Signing uses a separate element click, which is never replayed.
                    if ($Method -eq 'GET' -or $Path -like '*/execute/sync' -or $Path -like '*/url') {
                        $retried = $true
                        continue
                    }
                }
            }
            if ((Get-Command Test-CenmMissingConnection -ErrorAction SilentlyContinue) -and (Test-CenmMissingConnection $_)) {
                Write-CenmLog 'CONNECTION_ALERT_DETECTED' @{Message=(Get-CenmErrorText $_);BlockedPath=$Path}
            }
            Write-CenmLog 'WEBDRIVER_ERROR' @{ Method = $Method; Path = $Path; Error = (Get-CenmErrorText $_) }
            throw
        }
    }
}

function Close-CenmOwnedChrome {
    if ($script:CenmActiveSessionId) {
        try { $null = Invoke-WebDriver DELETE ('/session/' + $script:CenmActiveSessionId) }
        catch { Write-CenmLog 'CHROME_SESSION_DELETE_FAILED' @{Error=(Get-CenmErrorText $_)} }
    }
    $script:CenmActiveSessionId = $null
    $owned = $script:CenmOwnedChrome
    if ($owned) {
        $process = Get-Process -Id $owned.ProcessId -ErrorAction SilentlyContinue
        if ($process -and $process.StartTime.ToUniversalTime().Ticks.ToString() -eq $owned.StartedAt) {
            Stop-Process -Id $process.Id -Force -ErrorAction Stop
            if (-not $process.WaitForExit(10000)) { throw 'Khong dong duoc Chrome cu; chua mo phien moi.' }
        }
    }
    $script:CenmOwnedChrome = $null
    Remove-CenmChromeProfile
    $script:CenmBrowsers.Remove([string]$script:CenmActiveBoxIndex)
    if ($Audit -and $AuditChromeControl) { Write-CenmAuditProgress BROWSER 'CLOSED' }
    Write-CenmLog 'OWNED_CHROME_CLOSED'
}

function New-CenmOwnedChrome {
    Assert-CenmNotCancelled
    $managedWindow = $StatusPath -or ($Audit -and $AuditChromeControl)
    [string[]]$chromeArguments = if ($managedWindow) { @('--start-minimized','--no-first-run') } else { @('--start-maximized') }
    $script:CenmChromeProfileDirectory = Join-Path (Get-CenmTemporaryDirectory) ('chrome-' + [guid]::NewGuid().ToString('N'))
    $chromeArguments += '--user-data-dir=' + $script:CenmChromeProfileDirectory
    $chromeOptions = @{ binary = $chrome; detach = $false; args = @($chromeArguments) }
    if ($auditDownloadDirectory) {
        $chromeOptions.prefs = @{
            'download.default_directory' = $auditDownloadDirectory
            'download.prompt_for_download' = $false
            'plugins.always_open_pdf_externally' = $true
        }
    }
    $session = Invoke-WebDriver POST '/session' @{
        capabilities = @{ alwaysMatch = @{
            browserName = 'chrome'; unhandledPromptBehavior = 'ignore'
            'goog:chromeOptions' = $chromeOptions
        } }
    }
    $script:CenmActiveSessionId = $session.sessionId
    $script:sessionId = $session.sessionId
    $null=Invoke-WebDriver POST "/session/$($session.sessionId)/timeouts" @{pageLoad=45000;script=20000;implicit=0} -SkipAlertPreflight
    $chromeProcessId = $session.capabilities.'goog:processID'
    if (-not $chromeProcessId) { throw 'ChromeDriver khong cung cap processID de quan ly Chrome.' }
    $instance = Get-Process -Id $chromeProcessId -ErrorAction Stop
    $browser = @{ProcessId=$instance.Id;StartedAt=$instance.StartTime.ToUniversalTime().Ticks.ToString()}
    $script:CenmOwnedChrome = $browser
    $script:CenmBrowsers[[string]$script:CenmActiveBoxIndex] = $browser
    if ($managedWindow) { $null = Set-CenmChromeVisible -Browser $browser -Visible $false }
    if ($Audit -and $AuditChromeControl) { Write-CenmAuditProgress BROWSER "$($browser.ProcessId)|$($browser.StartedAt)" }
    Write-CenmLog 'OWNED_CHROME_STARTED' @{ProcessId=$instance.Id}
    if ($Audit -and $Audit.SignWithToken) { Enable-CenmAuditTokenLoopbackPermission -SessionId $session.sessionId }
}

function Reset-CenmAuditDownloadSession {
    param([string]$SessionId,[string]$Directory,[switch]$SkipLogout)
    Assert-CenmNotCancelled
    if (-not $SkipLogout) { $null = Invoke-CenmLogout -SessionId $SessionId -Quiet }
    Close-CenmOwnedChrome
    foreach ($file in Get-ChildItem -LiteralPath $Directory -File -Force -ErrorAction Stop) {
        Remove-Item -LiteralPath $file.FullName -Force
    }
    New-CenmOwnedChrome
    Open-CenmAuthenticatedPage -SessionId $SessionId
    Publish-CenmAuditSessionReady -SessionId $script:CenmActiveSessionId
}

function Publish-CenmAuditSessionReady {
    param([string]$SessionId)
    Switch-CenmDossierWindow -SessionId $SessionId
    Wait-CenmPageIdle -SessionId $SessionId
    Write-CenmAuditProgress EVENT 'SESSION_READY'
}

function Invoke-CenmLogout {
    param([string]$SessionId,[switch]$Quiet)
    if ($Audit -and $env:CENM_PARALLEL_SIGNING -eq '1') { return $false }
    if(-not $Quiet){Assert-CenmNotCancelled}
    if(-not $Quiet){Set-CenmClientStatus 'Lỗi đường truyền. Đang đăng xuất CENM để tạo lại kết nối...' $script:CenmActiveBoxIndex}
    try {
        $connectionNoticeClosed=$false
        try {
            $notice = Invoke-WebDriver GET "/session/$SessionId/alert/text"
            if (Test-CenmRecoverableConnectionText -Text $notice) {
                $null = Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}
                Write-CenmLog 'LOGOUT_CONNECTION_NOTICE_CLOSED' @{Message=$notice}
                $connectionNoticeClosed=$true
            }
        } catch {
            if ($_.ErrorDetails.Message -notmatch 'no such alert') { Write-CenmLog 'LOGOUT_ALERT_CHECK_FAILED' @{Error=(Get-CenmErrorText $_)} }
        }
        # The broken page can recreate the same connection alert immediately.
        # Do not run more DOM commands on it; recovery will quarantine the page.
        if($connectionNoticeClosed){return $false}
        $logoutScript = @'
const normalize = text => (text || '').normalize('NFD').replace(/[\u0300-\u036f]/g,'').replace(/[đĐ]/g,'d').replace(/\s+/g,' ').trim().toLowerCase();
const visible = el => el && el.getClientRects().length && !el.disabled;
const signature = el => normalize([
    el.textContent, el.value, el.title, el.getAttribute('aria-label'), el.id,
    el.name, el.className, el.getAttribute('href'), el.getAttribute('onclick'),
    el.querySelector('img')?.alt, el.querySelector('img')?.title, el.querySelector('img')?.src
].filter(Boolean).join(' '));
const logoutPattern = /dang xuat|dang thoat|thoat(?: he thong)?|ket thuc|logout|log out|logoff|sign out|signout|login\.aspx/;
const controls = [...document.querySelectorAll('a,button,input,[role="button"],[onclick]')].filter(visible);
const logout = controls.find(el => logoutPattern.test(signature(el)));
if (logout) {
    const description = signature(logout).slice(0,160);
    logout.click();
    return {clicked:true,opened:false,description};
}
const account = controls.find(el => /nguoi sd|nguoi su dung|tai khoan|account|user menu/.test(signature(el)));
if (account) {
    account.click();
    return {clicked:false,opened:true,description:signature(account).slice(0,160)};
}
return {clicked:false,opened:false,description:''};
'@
        $result = $null
        for ($locationAttempt = 0; $locationAttempt -lt 2; $locationAttempt++) {
            for ($pass = 0; $pass -lt 2; $pass++) {
                $result = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{script=$logoutScript;args=@()}
                if ($result.clicked) { break }
                if (-not $result.opened) { break }
                Start-Sleep -Milliseconds 500
            }
            if ($result.clicked) { break }
            if ($locationAttempt -eq 0) {
                Write-CenmLog 'LOGOUT_CONTROL_NOT_FOUND_OPENING_MENU' @{Description=$result.description}
                $null=Invoke-WebDriver POST "/session/$SessionId/url" @{url='https://hcm.cenm.vn/menuM.aspx'}
                Start-Sleep -Seconds 1
                try {
                    $menuNotice=Invoke-WebDriver GET "/session/$SessionId/alert/text"
                    if(Test-CenmRecoverableConnectionText -Text $menuNotice){$null=Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}}
                } catch { if($_.ErrorDetails.Message -notmatch 'no such alert'){Write-CenmLog 'LOGOUT_MENU_NOTICE_FAILED' @{Error=(Get-CenmErrorText $_)}} }
            }
        }
        if (-not $result.clicked) {
            Write-CenmLog 'LOGOUT_CONTROL_NOT_FOUND' @{Description=$result.description}
            return $false
        }
        Write-CenmLog 'LOGOUT_CLICKED' @{Description=$result.description}
        $deadline = (Get-Date).AddSeconds(8)
        do {
            if(-not $Quiet){Assert-CenmNotCancelled}
            try {
                $alert = Invoke-WebDriver GET "/session/$SessionId/alert/text"
                $plain = ((($alert.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '') -replace '[đĐ]', 'd').ToLowerInvariant())
                if(Test-CenmRecoverableConnectionText -Text $alert){
                    $null = Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}
                    Write-CenmLog 'LOGOUT_CONNECTION_NOTICE_REOPENED' @{Message=$alert}
                    return $false
                }
                if ($plain -match 'dang xuat|thoat|logout|log out|co.{0,20}dong y') {
                    $null = Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}
                    Write-CenmLog 'LOGOUT_CONFIRM_ACCEPTED' @{Message=$alert}
                }
            } catch {
                if ($_.ErrorDetails.Message -notmatch 'no such alert') { Write-CenmLog 'LOGOUT_CONFIRM_CHECK_FAILED' @{Error=(Get-CenmErrorText $_)} }
            }
            try {
                $url = Invoke-WebDriver GET "/session/$SessionId/url"
                if ($url -match '/login\.aspx(?:\?|$)') { Write-CenmLog 'LOGOUT_COMPLETED'; return $true }
            } catch { }
            Start-Sleep -Milliseconds 300
        } while ((Get-Date) -lt $deadline)
        Write-CenmLog 'LOGOUT_CLICKED_WITHOUT_REDIRECT'
        return $true
    } catch {
        Write-CenmLog 'LOGOUT_FAILED_CONTINUING_WITH_COOKIE_CLEAR' @{Error=(Get-CenmErrorText $_)}
        return $false
    }
}

function Open-CenmAuthenticatedPage {
    param([string]$SessionId,[switch]$ForceFreshLogin)
    if (-not ($Audit -and $env:CENM_PARALLEL_SIGNING -eq '1')) {
        Open-CenmAuthenticatedPageCore @PSBoundParameters
        return
    }
    Write-CenmAuditProgress STATUS 'Đang chờ đến lượt đăng nhập CENM…'
    $loginLock = [Threading.Mutex]::new($false, ('Local\CENMAudit-Login-' + $accountKey))
    $ownsLogin = $false
    try {
        while (-not $ownsLogin) {
            Assert-CenmNotCancelled
            try { $ownsLogin = $loginLock.WaitOne(500) } catch [Threading.AbandonedMutexException] { $ownsLogin = $true }
        }
        Write-CenmAuditProgress STATUS 'Đang đăng nhập CENM…'
        for ($attempt = 1; $attempt -le 2; $attempt++) {
            try {
                Open-CenmAuthenticatedPageCore @PSBoundParameters
                return
            } catch {
                if ($attempt -eq 2 -or $_.Exception.Message -notmatch '^CENM_RELOGIN_REQUIRED:') { throw }
                Write-CenmAuditProgress STATUS 'Mất kết nối khi đăng nhập. Đang thử lại…'
                Start-Sleep -Seconds 2
            }
        }
    } finally {
        if ($ownsLogin) { $loginLock.ReleaseMutex() }
        $loginLock.Dispose()
    }
}

function Open-CenmAuthenticatedPageCore {
    param([string]$SessionId,[switch]$ForceFreshLogin)
    Assert-CenmNotCancelled
    if($ForceFreshLogin){
        # Cookie deletion on about:blank does not clear the CENM origin.
        $null = Invoke-WebDriver POST "/session/$SessionId/url" @{ url = 'https://hcm.cenm.vn/login.aspx' }
        try{
            try{
                $notice=Invoke-WebDriver GET "/session/$SessionId/alert/text"
                if(Test-CenmRecoverableConnectionText -Text $notice){$null=Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}}
            }catch{if($_.ErrorDetails.Message -notmatch 'no such alert'){throw}}
            $null=Invoke-WebDriver DELETE "/session/$SessionId/cookie"
            Write-CenmLog 'SESSION_COOKIES_CLEARED'
        }catch{
            Write-CenmLog 'SESSION_COOKIE_CLEAR_FAILED' @{Error=(Get-CenmErrorText $_)}
            throw 'Khong tao duoc phien dang nhap CENM moi de khoi phuc ket noi.'
        }
    }
    $null = Invoke-WebDriver POST "/session/$sessionId/url" @{ url = 'https://hcm.cenm.vn/login.aspx' }
    if ($CredentialPath -or $AuditCredential) {
        $credential = if ($AuditCredential) { $AuditCredential } else { Import-Clixml -LiteralPath $CredentialPath }
        $loginScript = @'
const visible = e => e && e.getClientRects().length && !e.disabled;
const password = document.getElementById('ctl00_ContentPlaceHolder1_pas') || document.querySelector('input[type="password"]');
const inputs = [...document.querySelectorAll('input[type="text"],input:not([type]),input[type="email"]')].filter(e => e.getClientRects().length);
const username = document.getElementById('ctl00_ContentPlaceHolder1_MA_NSD') || inputs.find(e => /ma_nsd|user|tai_khoan|taikhoan|ten_dn|tendn/i.test(e.id+' '+e.name));
const normalize = text => text.normalize('NFD').replace(/[\u0300-\u036f]/g,'').replace(/[đĐ]/g,'d').replace(/\s+/g,' ').trim().toLowerCase();
const button = document.getElementById('ctl00_ContentPlaceHolder1_log') || [...document.querySelectorAll('button,input[type="submit"],input[type="button"],a')].find(e => visible(e) && /^(dang nhap|login|log in)$/.test(normalize(e.textContent || e.value || '')));
if (!visible(password) || !visible(username) || !visible(button)) return {ready:false};
for (const [input,value] of [[username,arguments[0]],[password,arguments[1]]]) {
    const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;
    setter.call(input,value);
    input.dispatchEvent(new Event('input',{bubbles:true}));
    input.dispatchEvent(new Event('change',{bubbles:true}));
}
return {ready:true,button};
'@
        try {
            $loginDeadline = (Get-Date).AddSeconds(30)
            $alreadyAuthenticated=$false
            do {
                Assert-CenmNotCancelled
                try{
                    $loginUrl=Invoke-WebDriver GET "/session/$sessionId/url"
                    if($loginUrl -match '^https://hcm\.cenm\.vn/(?!login\.aspx)'){$alreadyAuthenticated=$true;break}
                }catch{}
                $login = Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{ script = $loginScript; args = @($credential.UserName, $credential.GetNetworkCredential().Password) }
                if ($login.ready) { break }
                Start-Sleep -Milliseconds 300
            } while ((Get-Date) -lt $loginDeadline)
            if(-not $alreadyAuthenticated){
                if (-not $login.ready) { throw 'Khong tim thay day du o tai khoan, mat khau va nut Dang nhap sau 30 giay.' }
                $loginButtonId = $login.button.'element-6066-11e4-a52e-4f735466cecf'
                if (-not $loginButtonId) { throw 'Khong lay duoc nut Dang nhap cua CENM.' }
                $null = Invoke-WebDriver POST "/session/$sessionId/element/$loginButtonId/click" @{}
                Write-CenmLog 'LOGIN_SUBMITTED'
            }else{Write-CenmLog 'LOGIN_ALREADY_AUTHENTICATED'}
        } finally { $credential = $null }
    }
    Set-CenmClientStatus 'Đang đăng nhập. Bấm Xem Chrome ở dòng đang chạy nếu cần.' $script:CenmActiveBoxIndex
    Write-Host 'Dang cho span#barG_pcchs_hs_st. Ctrl+C de dung.'
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $nextStatus = Get-Date
    $clicked = $false
    $loginWaitStarted = Get-Date
    $loginGrace = if ($env:CENM_PARALLEL_SIGNING -eq '1') { 15 } else { 5 }
    while ((Get-Date) -lt $deadline) {
        Assert-CenmNotCancelled
        try {
            $notice = Invoke-WebDriver GET "/session/$sessionId/alert/text"
            if (-not (Test-CenmRecoverableConnectionText -Text $notice)) { throw "Trang dang co thong bao can kiem tra: $notice" }
            Write-CenmLog 'LOGIN_CONNECTION_NOTICE' @{Message=$notice}
            $null = Invoke-WebDriver POST "/session/$sessionId/alert/accept" @{}
            throw "CENM_RELOGIN_REQUIRED: $notice"
        } catch {
            if (Test-CenmMissingConnection -Record $_) { throw }
            if ($_.ErrorDetails.Message -notmatch 'no such alert') { throw }
        }
        $currentUrl = Invoke-WebDriver GET "/session/$sessionId/url"
        if ($currentUrl -match '^https://hcm\.cenm\.vn/login\.aspx' -and ($CredentialPath -or $AuditCredential) -and ((Get-Date) - $loginWaitStarted).TotalSeconds -ge $loginGrace) {
            if ($AuditCredential) { throw 'CENM chua dang nhap thanh cong. Hay kiem tra tai khoan va mat khau.' }
            throw 'CENM_RELOGIN_REQUIRED: Chua dang nhap hoac phien dang nhap da het han.'
        }
        if ($currentUrl -match '^https://hcm\.cenm\.vn/(?!login\.aspx)') {
            $elements = Invoke-WebDriver POST "/session/$sessionId/elements" @{
                using = 'css selector'; value = 'span[id="barG_pcchs_hs_st"]'
            }
            foreach ($element in $elements) {
                $elementId = $element.'element-6066-11e4-a52e-4f735466cecf'
                try {
                    $visible = Invoke-WebDriver GET "/session/$sessionId/element/$elementId/displayed"
                    if (-not $visible) { continue }
                    $null = Invoke-WebDriver POST "/session/$sessionId/element/$elementId/click" @{}
                    $clicked = $true
                    break
                } catch {
                    if ($_.ErrorDetails.Message -match 'stale element reference|element click intercepted|element not interactable') { continue }
                    throw
                }
            }
        }
        if ($clicked) { Write-Host 'Da nhan span#barG_pcchs_hs_st.'; break }
        if ((Get-Date) -ge $nextStatus) {
            Write-Host 'Van dang cho ban dang nhap va menu xuat hien...'
            $nextStatus = (Get-Date).AddSeconds(10)
        }
        Start-Sleep -Seconds 1
    }
    if (-not $clicked) { throw 'Het thoi gian cho: chua tim thay span#barG_pcchs_hs_st.' }
}

try {
    if($CredentialPath -or $AuditCredential){
        $lockCredential=if($AuditCredential){$AuditCredential}else{Import-Clixml -LiteralPath $CredentialPath}
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$accountKey=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($lockCredential.UserName.Trim().ToLowerInvariant()))).Replace('-','').Substring(0,32)}finally{$sha.Dispose();$lockCredential=$null}
        if ($Audit -and $Audit.SignWithToken) {
            $leaseRoot = Get-CenmAuditDataDirectory
            $null = [IO.Directory]::CreateDirectory($leaseRoot)
            $share = if ($env:CENM_PARALLEL_SIGNING -eq '1') { [IO.FileShare]::ReadWrite } else { [IO.FileShare]::None }
            try {
                $auditSigningLease = [IO.File]::Open((Join-Path $leaseRoot 'signing-mode.lock'), [IO.FileMode]::OpenOrCreate, [IO.FileAccess]::ReadWrite, $share)
            } catch [IO.IOException] {
                throw 'Một lượt ký khác đang dùng Token. Hãy đợi lượt đó kết thúc trước khi đổi chế độ ký.'
            }
            $firstMonth = if ($Audit.FirstMonth) { $Audit.FirstMonth } else { 1 }
            $lastMonth = if ($Audit.LastMonth) { $Audit.LastMonth } else { 12 }
            for ($monthIndex = 12 * $Audit.FromYear + $firstMonth - 1; $monthIndex -le 12 * $Audit.ToYear + $lastMonth - 1; $monthIndex++) {
                $yearLock = [Threading.Mutex]::new($false, "Local\CENMAudit-Signing-Month-$monthIndex")
                $owned = $false
                try { $owned = $yearLock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
                if (-not $owned) {
                    $yearLock.Dispose()
                    throw ('Audit đang ký hồ sơ tháng {0:D2}/{1} trong một phiên khác.' -f (($monthIndex % 12) + 1), [math]::Floor($monthIndex / 12))
                }
                $auditYearLocks.Add($yearLock)
            }
        }
        if (-not ($Audit -and $env:CENM_PARALLEL_SIGNING -eq '1')) {
            $accountSessionMutex=[Threading.Mutex]::new($false,('Local\CENMScan-Account-'+$accountKey))
            Set-CenmClientStatus 'Đang chờ phiên tài khoản CENM được giải phóng...' $script:CenmActiveBoxIndex
            while(-not $accountSessionMutexOwned){
                Assert-CenmNotCancelled
                try{$accountSessionMutexOwned=$accountSessionMutex.WaitOne(500)}catch [Threading.AbandonedMutexException]{$accountSessionMutexOwned=$true}
            }
            Write-CenmLog 'ACCOUNT_SESSION_LOCK_ACQUIRED' @{Key=$accountKey}
        }
    }
    $driverProcess = Start-Process -FilePath $driverPath -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
    $ready = $false
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        Assert-CenmNotCancelled
        try { $null = Invoke-WebDriver GET '/status'; $ready = $true; break }
        catch { Start-Sleep -Milliseconds 300 }
    }
    if (-not $ready) { throw 'Khong khoi dong duoc ChromeDriver.' }
    if ($Audit) {
        if ($accountKey) {
            $cacheRoot = Get-CenmAuditDataDirectory
            $Audit.CheckCachePath = Join-Path $cacheRoot "checks-$accountKey.jsonl"
        }
        $auditDownloadDirectory = Join-Path (Get-CenmTemporaryDirectory) ('downloads-' + [guid]::NewGuid().ToString('N'))
        $null = New-Item -ItemType Directory -Path $auditDownloadDirectory
        New-CenmOwnedChrome
        Open-CenmAuthenticatedPage -SessionId $sessionId
        Publish-CenmAuditSessionReady -SessionId $sessionId
        if($Audit.SessionHost){
            Write-CenmAuditProgress STATUS 'Phiên dùng chung đã sẵn sàng cho phần ký nhiều Chrome.'
            while($true){Assert-CenmNotCancelled;Start-Sleep -Milliseconds 500}
        }
        if($Audit.QueueParts){
            $queueParts=@($Audit.QueueParts);$Audit.Remove('QueueParts')
            . (Join-Path $PSScriptRoot 'cenm_audit_resume.ps1')
            Invoke-CenmAuditQueueParts -SessionId $sessionId -DownloadDirectory $auditDownloadDirectory -Options $Audit -Parts $queueParts
        }else{Invoke-CenmAudit -SessionId $sessionId -DownloadDirectory $auditDownloadDirectory @Audit}
        if($env:CENM_SHARED_SESSION_LEASE -and [IO.File]::Exists($env:CENM_SHARED_SESSION_LEASE)){
            Write-CenmAuditProgress STATUS 'Audit đã xong; đang giữ phiên cho phần ký nhiều Chrome.'
            while([IO.File]::Exists($env:CENM_SHARED_SESSION_LEASE)){Assert-CenmNotCancelled;Start-Sleep -Milliseconds 500}
        }
        return
    }
    $script:CenmHistoryEntry = $null
    for ($index = 0; $index -lt $boxes.Count; $index++) {
        Assert-CenmNotCancelled
        $box = $boxes[$index]
        $script:CenmHistoryEntry = $null
        $script:CenmHistoryEntry = Start-CenmBoxHistory -Box $box
        $script:CenmActiveBoxIndex = $index
        $script:CenmResumeBox = $box
        $script:CenmResumeRow = $null
        Set-CenmClientStatus "Đang mở Chrome cho thùng: $($box.Name)" $index
    Close-CenmOwnedChrome
    New-CenmOwnedChrome
    Invoke-CenmReadWithRecovery -SessionId $sessionId -Number $box.Name -Operation {
        Open-CenmAuthenticatedPage -SessionId $sessionId
    }
        Set-CenmClientStatus "Đang xử lý: $($box.Name)" $index
        Write-CenmLog 'BOX_STARTED' @{ Name = $box.Name; Folder = $box.Path }
        Invoke-CenmReadWithRecovery -SessionId $sessionId -Number $box.Name -Operation {
            Set-CenmDateRange -SessionId $sessionId -NgayBatDau $box.NgayBatDau -NgayKetThuc $box.NgayKetThuc -ScanFolder $box.Path
            Set-CenmAllUsers -SessionId $sessionId
            Click-CenmNotarizationTab -SessionId $sessionId
        }
        Invoke-CenmSequentialFiles -SessionId $sessionId -Folder $box.Path -NgayBatDau $box.NgayBatDau -NgayKetThuc $box.NgayKetThuc -OnProgress {
            param($Uploaded, $Total, $Phase)
            $script:CenmBoxProgress[[string]$script:CenmActiveBoxIndex] = @{ Uploaded = $Uploaded; Total = $Total }
            Update-CenmBoxHistory -Entry $script:CenmHistoryEntry -Uploaded $Uploaded -Total $Total
            Set-CenmClientStatus "$Phase : $Uploaded/$Total PDF" $script:CenmActiveBoxIndex
        }
        Update-CenmBoxHistory -Entry $script:CenmHistoryEntry -State completed
        Set-CenmClientStatus "Đã hoàn tất: $($box.Name)" $index 'box-completed'
    }
    Set-CenmClientStatus 'Đã hoàn tất tất cả thùng.' $boxes.Count 'completed'
} catch {
    if((Test-CenmCancelledRecord $_) -or (Test-CenmCancelRequested)){
        $unconfirmed=[bool]($_.Exception.Data['CenmUnconfirmed'] -or $script:CenmMutationPending)
        $cancelMessage=(New-CenmCancellationError -Unconfirmed:$unconfirmed).Message
        $cancelState=if($unconfirmed){'cancelled-unconfirmed'}else{'cancelled'}
        if($script:CenmHistoryEntry -and $script:CenmHistoryEntry.Record.State -ne 'completed'){
            Update-CenmBoxHistory -Entry $script:CenmHistoryEntry -State cancelled -ErrorMessage $cancelMessage
        }
        Set-CenmClientStatus $cancelMessage $index $cancelState
        Write-CenmLog 'RUN_CANCELLED' @{Unconfirmed=$unconfirmed}
        return
    }
    if ($script:CenmHistoryEntry -and $script:CenmHistoryEntry.Record.State -ne 'completed') {
        $historyError = Get-CenmErrorText $_
        try { Update-CenmBoxHistory -Entry $script:CenmHistoryEntry -State failed -ErrorMessage $historyError }
        catch { Write-CenmLog 'HISTORY_WRITE_FAILED' @{ Error = (Get-CenmErrorText $_) } }
    }
    Set-CenmClientStatus (Get-CenmErrorText $_) $index 'failed'
    throw
} finally {
    # CENM allows one authenticated session per account. Release this worker's
    # session and close its Chrome before another row is enabled.
    if(($StatusPath -or $Audit) -and $sessionId){
        try{$null=Invoke-CenmLogout -SessionId $sessionId -Quiet}catch{Write-CenmLog 'FINAL_LOGOUT_FAILED' @{Error=(Get-CenmErrorText $_)}}
        try{Close-CenmOwnedChrome}catch{Write-CenmLog 'FINAL_SESSION_CLOSE_FAILED' @{Error=(Get-CenmErrorText $_)}}
    }
    if ($driverProcess -and -not $driverProcess.HasExited) {
        Stop-Process -Id $driverProcess.Id -ErrorAction SilentlyContinue
    }
    Remove-CenmChromeProfile
    if ($auditDownloadDirectory -and (Test-Path -LiteralPath $auditDownloadDirectory)) {
        Get-ChildItem -LiteralPath $auditDownloadDirectory -File -Force | ForEach-Object {
            Remove-Item -LiteralPath $_.FullName -Force -ErrorAction Continue
        }
        if (-not (Get-ChildItem -LiteralPath $auditDownloadDirectory -Force)) {
            Remove-Item -LiteralPath $auditDownloadDirectory -ErrorAction Continue
        }
    }
    foreach ($yearLock in $auditYearLocks) {
        $yearLock.ReleaseMutex()
        $yearLock.Dispose()
    }
    if ($auditSigningLease) { $auditSigningLease.Dispose() }
    if($accountSessionMutex){
        if($accountSessionMutexOwned){try{$accountSessionMutex.ReleaseMutex();Write-CenmLog 'ACCOUNT_SESSION_LOCK_RELEASED'}catch{}}
        $accountSessionMutex.Dispose()
    }
}
