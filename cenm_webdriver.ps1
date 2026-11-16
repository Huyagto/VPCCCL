param(
    [ValidateRange(10, 3600)][int]$TimeoutSeconds = 600,
    [string]$SoThung
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'cenm_runtime.ps1')
Initialize-CenmRuntime
. (Join-Path $PSScriptRoot 'cenm_dates.ps1')
. (Join-Path $PSScriptRoot 'cenm_batch.ps1')
. (Join-Path $PSScriptRoot 'cenm_ui.ps1')
if (-not $SoThung) {
    $SoThung = Show-CenmBoxDialog
    if (-not $SoThung) { return }
}
$box = Get-CenmBox -SoThung $SoThung
$NgayBatDau = $box.NgayBatDau
$NgayKetThuc = $box.NgayKetThuc
Write-Host "Da chon: $($box.Name)"
Write-Host "Tu ngay $NgayBatDau - Den ngay $NgayKetThuc"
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

try {
    $driverProcess = Start-Process -FilePath $driverPath -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
    $ready = $false
    for ($attempt = 0; $attempt -lt 30; $attempt++) {
        try { $null = Invoke-WebDriver GET '/status'; $ready = $true; break }
        catch { Start-Sleep -Milliseconds 300 }
    }
    if (-not $ready) { throw 'Khong khoi dong duoc ChromeDriver.' }
    $session = Invoke-WebDriver POST '/session' @{
        capabilities = @{ alwaysMatch = @{
            browserName = 'chrome'
            unhandledPromptBehavior = 'ignore'
            'goog:chromeOptions' = @{ binary = $chrome; detach = $true; args = @('--start-maximized') }
        } }
    }
    $sessionId = $session.sessionId
    $null = Invoke-WebDriver POST "/session/$sessionId/url" @{ url = 'https://hcm.cenm.vn/login.aspx' }
    Write-Host 'Chrome da mo. Ban tu nhap tai khoan va nhan Dang nhap.'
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
    Invoke-CenmBoxQueue -SessionId $sessionId -FirstBox $box
} finally {
    # Keep Chrome open; stop only this script's driver process.
    if ($driverProcess -and -not $driverProcess.HasExited) {
        Stop-Process -Id $driverProcess.Id -ErrorAction SilentlyContinue
    }
}
