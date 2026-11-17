param(
    [ValidateRange(10, 3600)][int]$TimeoutSeconds = 600,
    [string]$SoThung,
    [string]$QueuePath,
    [string]$CredentialPath,
    [string]$StatusPath
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'cenm_runtime.ps1')
Initialize-CenmRuntime
. (Join-Path $PSScriptRoot 'cenm_dates.ps1')
. (Join-Path $PSScriptRoot 'cenm_batch.ps1')
. (Join-Path $PSScriptRoot 'cenm_ui.ps1')
. (Join-Path $PSScriptRoot 'cenm_client.ps1')
. (Join-Path $PSScriptRoot 'cenm_windows.ps1')
. (Join-Path $PSScriptRoot 'cenm_history.ps1')
. (Join-Path $PSScriptRoot 'cenm_errors.ps1')
if ($QueuePath) { $boxes = @(Import-Clixml -LiteralPath $QueuePath) }
elseif ($SoThung) { $boxes = @(Get-CenmBox -SoThung $SoThung) }
else { Show-CenmClient; return }
$script:CenmBoxProgress = @{}
$script:CenmBrowsers = @{}
function Set-CenmClientStatus([string]$Message, [int]$Index = -1, [string]$State = 'running') {
    if ($StatusPath) {
        $errorInfo = $null
        if ($State -eq 'failed') {
            $errorInfo = New-CenmErrorInfo -Message $Message -BoxName $script:CenmResumeBox.Name -Dossier $script:CenmContext.Number -File $script:CenmContext.File -Stage $script:CenmContext.Stage -LogPath $script:CenmLogPath
        }
        $data = @{ Message = $Message; Index = $Index; State = $State; Uploads = $script:CenmBoxProgress; Browsers = $script:CenmBrowsers; ErrorInfo = $errorInfo } | ConvertTo-Json -Depth 6 -Compress
        [IO.File]::WriteAllText(($StatusPath + '.tmp'), $data, [Text.UTF8Encoding]::new($false))
        Move-Item -LiteralPath ($StatusPath + '.tmp') -Destination $StatusPath -Force
    }
}
Set-CenmClientStatus 'Đang mở Chrome...'
$chrome = @(
    "$env:ProgramFiles\Google\Chrome\Application\chrome.exe",
    "${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe",
    "$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe"
) | Where-Object { Test-Path -LiteralPath $_ } | Select-Object -First 1
if (-not $chrome) { throw 'Khong tim thay Google Chrome.' }

# Download the official driver matching the installed Chrome build once.
$version = (Get-Item -LiteralPath $chrome).VersionInfo.ProductVersion
$build = ($version.Split('.')[0..2]) -join '.'
$cache = Join-Path $PSScriptRoot ".cenm-driver\$build"
$driverPath = Join-Path $cache 'chromedriver-win64\chromedriver.exe'
if (-not (Test-Path -LiteralPath $driverPath)) {
    Write-Host "Dang tai ChromeDriver cho Chrome $version (chi lan dau)..."
    $metadata = Invoke-RestMethod 'https://googlechromelabs.github.io/chrome-for-testing/latest-patch-versions-per-build-with-downloads.json' -TimeoutSec 30
    $release = $metadata.builds.PSObject.Properties[$build].Value
    $download = $release.downloads.chromedriver | Where-Object { $_.platform -eq 'win64' } | Select-Object -First 1
    if (-not $download) { throw "Khong tim thay ChromeDriver cho Chrome $version." }
    New-Item -ItemType Directory -Path $cache -Force | Out-Null
    $archive = Join-Path $cache 'driver.zip'
    Invoke-WebRequest -UseBasicParsing -Uri $download.url -OutFile $archive -TimeoutSec 120
    Expand-Archive -LiteralPath $archive -DestinationPath $cache -Force
}

$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$listener.Start()
$port = $listener.LocalEndpoint.Port
$listener.Stop()
$baseUrl = "http://127.0.0.1:$port"
$driverProcess = $null

function Invoke-WebDriver([string]$Method, [string]$Path, $Body = $null) {
    $request = @{ Method = $Method; Uri = "$baseUrl$Path"; TimeoutSec = 15 }
    if ($null -ne $Body) {
        $request.ContentType = 'application/json; charset=utf-8'
        $request.Body = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 15 -Compress))
    }
    try { return (Invoke-RestMethod @request).value }
    catch {
        Write-CenmLog 'WEBDRIVER_ERROR' @{ Method = $Method; Path = $Path; Error = (Get-CenmErrorText $_) }
        throw
    }
}

function Open-CenmAuthenticatedPage {
    param([string]$SessionId)
    $null = Invoke-WebDriver POST "/session/$sessionId/url" @{ url = 'https://hcm.cenm.vn/login.aspx' }
    if ($CredentialPath) {
        $credential = Import-Clixml -LiteralPath $CredentialPath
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
            do {
                $login = Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{ script = $loginScript; args = @($credential.UserName, $credential.GetNetworkCredential().Password) }
                if ($login.ready) { break }
                Start-Sleep -Milliseconds 300
            } while ((Get-Date) -lt $loginDeadline)
            if (-not $login.ready) { throw 'Khong tim thay day du o tai khoan, mat khau va nut Dang nhap sau 30 giay.' }
            $loginButtonId = $login.button.'element-6066-11e4-a52e-4f735466cecf'
            if (-not $loginButtonId) { throw 'Khong lay duoc nut Dang nhap cua CENM.' }
            $null = Invoke-WebDriver POST "/session/$sessionId/element/$loginButtonId/click" @{}
            Write-CenmLog 'LOGIN_SUBMITTED'
        } finally { $credential = $null }
    }
    Set-CenmClientStatus 'Đang đăng nhập. Bấm Xem Chrome ở dòng đang chạy nếu cần.' $script:CenmActiveBoxIndex
    Write-Host 'Dang cho span#barG_pcchs_hs_st. Ctrl+C de dung.'
    $deadline = (Get-Date).AddSeconds($TimeoutSeconds)
    $nextStatus = Get-Date
    $clicked = $false
    while ((Get-Date) -lt $deadline) {
        $currentUrl = Invoke-WebDriver GET "/session/$sessionId/url"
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
    $driverProcess = Start-Process -FilePath $driverPath -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
    $ready = $false
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        try { $null = Invoke-WebDriver GET '/status'; $ready = $true; break }
        catch { Start-Sleep -Milliseconds 300 }
    }
    if (-not $ready) { throw 'Khong khoi dong duoc ChromeDriver.' }
    $script:CenmHistoryEntry = $null
    for ($index = 0; $index -lt $boxes.Count; $index++) {
        $box = $boxes[$index]
        $script:CenmHistoryEntry = $null
        $script:CenmHistoryEntry = Start-CenmBoxHistory -Box $box
        $script:CenmActiveBoxIndex = $index
        $script:CenmResumeBox = $box
        $script:CenmResumeRow = $null
        Set-CenmClientStatus "Đang mở Chrome cho thùng: $($box.Name)" $index
    $chromeArguments = if ($StatusPath) { @('--start-minimized','--no-first-run') } else { @('--start-maximized') }
    $session = Invoke-WebDriver POST '/session' @{
        capabilities = @{ alwaysMatch = @{
            browserName = 'chrome'
            unhandledPromptBehavior = 'ignore'
            'goog:chromeOptions' = @{ binary = $chrome; detach = $true; args = $chromeArguments }
        } }
    }
    $sessionId = $session.sessionId
    if ($StatusPath) {
        $chromeProcessId = $session.capabilities.'goog:processID'
        if (-not $chromeProcessId) { throw 'ChromeDriver khong cung cap processID de quan ly nut Xem Chrome.' }
        $chromeInstance = Get-Process -Id $chromeProcessId -ErrorAction Stop
        $browser = @{ ProcessId = $chromeInstance.Id; StartedAt = $chromeInstance.StartTime.ToUniversalTime().Ticks.ToString() }
        $script:CenmBrowsers[[string]$index] = $browser
        $null = Set-CenmChromeVisible -Browser $browser -Visible $false
        Set-CenmClientStatus "Chrome đang chạy ẩn cho thùng: $($box.Name)" $index
    }
    Open-CenmAuthenticatedPage -SessionId $sessionId
        Set-CenmClientStatus "Đang xử lý: $($box.Name)" $index
        Write-CenmLog 'BOX_STARTED' @{ Name = $box.Name; Folder = $box.Path }
        Invoke-CenmReadWithRecovery -SessionId $sessionId -Number $box.Name -Operation {
            Set-CenmDateRange -SessionId $sessionId -NgayBatDau $box.NgayBatDau -NgayKetThuc $box.NgayKetThuc -ScanFolder $box.Path
            Set-CenmAllUsers -SessionId $sessionId
            Click-CenmNotarizationTab -SessionId $sessionId
        }
        Invoke-CenmSequentialFiles -SessionId $sessionId -Folder $box.Path -OnProgress {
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
    if ($script:CenmHistoryEntry -and $script:CenmHistoryEntry.Record.State -ne 'completed') {
        $historyError = Get-CenmErrorText $_
        try { Update-CenmBoxHistory -Entry $script:CenmHistoryEntry -State failed -ErrorMessage $historyError }
        catch { Write-CenmLog 'HISTORY_WRITE_FAILED' @{ Error = (Get-CenmErrorText $_) } }
    }
    Set-CenmClientStatus (Get-CenmErrorText $_) $index 'failed'
    throw
} finally {
    # Keep Chrome open; stop only this script's driver process.
    if ($driverProcess -and -not $driverProcess.HasExited) {
        Stop-Process -Id $driverProcess.Id -ErrorAction SilentlyContinue
    }
}
