param(
    [Parameter(Mandatory)][string]$SamplePdf,
    [Parameter(Mandatory)][string]$ExpectedNumber,
    [switch]$NativeGridMark,
    [switch]$TestTokenPermission
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'cenm_audit.ps1')
. (Join-Path $root 'cenm_audit_pdf.ps1')
. (Join-Path $root 'cenm_audit_token.ps1')
. (Join-Path $root 'cenm_runtime.ps1')
function Assert-CenmNotCancelled {}
$script:periods = [Collections.Generic.HashSet[string]]::new()
$script:recoveryCount = 0
function Test-CenmVerificationConnectionError { param($Record) $Record.Exception.Message -eq 'Fixture connection lost' }
function Resolve-CenmVerificationConnection { $script:recoveryCount++ }
function Set-CenmDateRange {
    param($SessionId,$NgayBatDau,$NgayKetThuc)
    $script:currentPeriod = $NgayBatDau.Substring(3)
    $null = $script:periods.Add($script:currentPeriod)
    if ($script:currentPeriod -eq '01/2020' -and $script:recoveryCount -eq 0) { throw 'Fixture connection lost' }
    if ($script:currentPeriod -eq '02/2021') { throw 'Fixture month unavailable' }
    if ($script:currentPeriod -eq '02/2020' -and $NgayKetThuc -ne '29/02/2020') { throw 'Leap day missing' }
}
function Set-CenmAllUsers {}
function Click-CenmNotarizationTab {}
function Set-CenmListPage {
    if ($script:currentPeriod -eq '01/2020') { return @{total=1; rows=@(@{id='101'; number='HS1'})} }
    if ($script:currentPeriod -eq '12/2026') { return @{total=1; rows=@(@{id='102'; number='HS2'})} }
    return @{total=0; rows=@()}
}
function Select-CenmDossierRow {
    param($SessionId,$RowId,[switch]$ForceReload)
    $null = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
        script='window.b_so_id = arguments[0]; document.getElementById("ctl00_ContentPlaceHolder1_so_cc").value = arguments[1]; window.renderSignature();'
        args=@($RowId,(Get-CenmSelectedCC))
    }
}
function Get-CenmSelectedCC { if ($script:currentPeriod -eq '01/2020') { $ExpectedNumber } else { [string]([long]$ExpectedNumber + 1) } }

$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$listener.Start()
$port = $listener.LocalEndpoint.Port
$listener.Stop()
function Invoke-WebDriver {
    param($Method,$Path,$Body)
    $request = @{Method=$Method; Uri="http://127.0.0.1:$port$Path"; TimeoutSec=15}
    if ($null -ne $Body) {
        $request.ContentType = 'application/json; charset=utf-8'
        $request.Body = [Text.Encoding]::UTF8.GetBytes(($Body | ConvertTo-Json -Depth 15 -Compress))
    }
    (Invoke-RestMethod @request).value
}

function Get-LoopbackTestPermissions($SessionId) {
    Invoke-WebDriver POST "/session/$SessionId/execute/async" @{
        script = @'
const done = arguments[0];
Promise.all(['loopback-network','local-network'].map(name => navigator.permissions.query({name}).then(p => p.state)))
    .then(done, error => done([String(error)]));
'@
        args = @()
    }
}

$temp = Join-Path ([IO.Path]::GetTempPath()) ('CENMAudit-Test-' + [guid]::NewGuid())
$download = Join-Path $temp 'downloads'
$null = New-Item -ItemType Directory -Path $download -Force
$report = Join-Path $temp 'audit.csv'
$driverBuild = (Get-Content -LiteralPath (Join-Path $root 'release/driver-build.txt') -Raw).Trim()
$driver = Join-Path $root ".cenm-driver/$driverBuild/chromedriver-win64/chromedriver.exe"
try {
    $process = Start-Process -FilePath $driver -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
    for ($i=0; $i -lt 30; $i++) {
        try { $null=Invoke-WebDriver GET '/status'; break } catch { Start-Sleep -Milliseconds 200 }
    }
    $session = Invoke-WebDriver POST '/session' @{ capabilities = @{ alwaysMatch = @{
        browserName = 'chrome'
        'goog:chromeOptions' = @{
            args = @('--headless=new','--no-first-run')
            prefs = @{
                'download.default_directory' = $download
                'download.prompt_for_download' = $false
                'plugins.always_open_pdf_externally' = $true
            }
        }
    }}}
    $id = $session.sessionId
    if ($TestTokenPermission) {
        function Write-CenmLog { param($Event,$Data) $script:lastPermissionEvent = $Event }
        $testOrigin = "http://127.0.0.1:$port"
        $null = Invoke-WebDriver POST "/session/$id/url" @{url="$testOrigin/status"}
        $before = @(Get-LoopbackTestPermissions $id)
        if ($before.Count -ne 2 -or $before[0] -eq 'granted') { throw "Unexpected permission baseline: $before" }
        Enable-CenmAuditTokenLoopbackPermission -SessionId $id
        if ($script:lastPermissionEvent -ne 'AUDIT_TOKEN_LOOPBACK_GRANTED' -or
            ((Get-LoopbackTestPermissions $id) -join ',') -ne ($before -join ',')) {
            throw 'CENM grant failed or changed the fixture origin permissions'
        }
        $null = Invoke-WebDriver POST "/session/$id/goog/cdp/execute" @{
            cmd = 'Browser.setPermission'
            params = @{origin=$testOrigin; permission=@{name='loopback-network'}; setting='granted'}
        }
        $after = @(Get-LoopbackTestPermissions $id)
        if ($after[0] -ne 'granted' -or $after[1] -ne $before[1]) {
            throw "Chrome did not apply the origin-only loopback grant: $after"
        }
        'PASS: Chrome accepted the CENM grant without changing the fixture origin, and recognized a scoped loopback-only grant.'
    }
    $null = Invoke-WebDriver POST "/session/$id/url" @{url='data:text/html,<html><body></body></html>'}
    $base64 = [Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $SamplePdf).ProviderPath))
    $script = @'
const pdf = arguments[0];
const nativeGridMark = arguments[1];
window.b_so_id = '101';
const fields = {ten:'Attachment A',loai:'VB',id_file:'a1',trangthai:'X',chon:''};
const otherFields = {ten:'Other',loai:'HS',id_file:'',trangthai:'',chon:''};
window.GridX_Fas_layGtriA = (_, key) => fields[key];
window.GridX_Fdt_layA = () => [Object.keys(fields),[Object.values(fields),Object.values(otherFields)]];
const markControl = nativeGridMark
    ? '<span id="mark" style="display:inline-block;width:18px;height:18px" onmousedown="window.markFixture(event)"></span>'
    : '<input id="mark" type="checkbox">';
document.body.innerHTML = '<input id="ctl00_ContentPlaceHolder1_so_cc"><table id="ctl00_ContentPlaceHolder1_GR_fi">' +
 '<tr><th></th><th>File name</th><th>Type</th><th>File</th><th>TC k\u00fd</th><th>X</th></tr>' +
 '<tr hang="1"><td>&gt;</td><td cot="TEN"> attachment a.PDF </td><td cot="LOAI">VB</td><td cot="TRANGTHAI">X</td><td id="tc"></td><td' +
 (nativeGridMark ? ' cot="chon"' : '') + '>' + markControl + '</td></tr>' +
 '<tr hang="2"><td>&gt;</td><td cot="ten">Other</td><td cot="loai">HS</td><td></td><td></td><td><input id="other" type="checkbox"></td></tr>' +
 '</table><input id="view" type="button" value="Xem File"><input id="sign" type="button" value="K.s\u1ed1 Token(TC)">';
window.signClicks = 0;
window.markClicks = 0;
window.markFixture = event => {
    if (!event.isTrusted) return;
    window.markClicks++;
    setTimeout(() => {
        fields.chon = 'X';
        document.getElementById('mark').outerHTML = markControl;
    }, 450);
};
window.markOtherFixture = () => {
    if (nativeGridMark) otherFields.chon = 'X';
    else document.getElementById('other').checked = true;
};
const signatures = new Set();
window.renderSignature = () => {
    document.getElementById('tc').textContent = signatures.has(window.b_so_id) ? 'X' : '';
    document.getElementById('mark').checked = false;
    fields.chon = '';
    otherFields.chon = '';
};
document.getElementById('sign').onclick = () => {
    const selected = nativeGridMark ? fields.chon === 'X' : document.getElementById('mark').checked;
    if (!selected || otherFields.chon || document.getElementById('other').checked) throw Error('Wrong rows selected!');
    window.signClicks++;
    signatures.add(window.b_so_id);
    window.renderSignature();
};
document.getElementById('view').onclick = () => {
    const link = document.createElement('a');
    link.href = URL.createObjectURL(new Blob([Uint8Array.from(atob(pdf), char => char.charCodeAt(0))], {type:'application/pdf'}));
    link.download = 'attachment.pdf';
    link.click();
};
'@
    $null = Invoke-WebDriver POST "/session/$id/execute/sync" @{script=$script; args=@($base64,[bool]$NativeGridMark)}
    try {
        Invoke-CenmAudit -SessionId $id -FromYear 2020 -ToYear 2026 -ReportPath $report -DownloadDirectory $download -SignWithToken
        throw 'Audit should report one incomplete month'
    } catch { if ($_.Exception.Message -notmatch 'PERIOD_ERROR') { throw } }
    $rows = @(Import-Csv -LiteralPath $report)
    $row = $rows[0]
    $details = @($row.AttachmentChecks | ConvertFrom-Json | ForEach-Object { $_ })
    if ($row.UploadStatus -ne 'UPLOADED' -or $row.ContentStatus -ne 'MATCH' -or $row.SignatureStatus -ne 'SIGNED' -or
        $details.Count -ne 1 -or
        (($details[0].Numbers -join '') -replace '^0+(?=\d)', '') -ne ($ExpectedNumber -replace '^0+(?=\d)', '')) {
        throw ($row | ConvertTo-Json -Compress)
    }
    if ($script:periods.Count -ne 84 -or $script:recoveryCount -ne 1 -or $rows.Count -ne 3 -or
        $rows[1].Period -ne '02/2021' -or $rows[1].UploadStatus -ne 'PERIOD_ERROR' -or
        $rows[2].Period -ne '12/2026' -or $rows[2].ContentStatus -ne 'MISMATCH' -or $rows[2].SignatureStatus -ne 'SKIPPED_UNVERIFIED') {
        throw 'Audit did not recover and visit all 84 months, or it failed to report the incomplete month and final mismatch.'
    }
    $attachment = @{name='Attachment A'; type='VB'; id='a1'}
    $token = @{Results=@{}; Paused=$false}
    $script:currentPeriod = '01/2020'
    Select-CenmDossierRow -SessionId $id -RowId '101'
    if ((Invoke-CenmAuditTokenSign -SessionId $id -RowId '101' -ExpectedNumber $ExpectedNumber -Attachment $attachment -State $token) -ne 'ALREADY_SIGNED') {
        throw 'Previously signed attachment was not skipped'
    }
    Select-CenmDossierRow -SessionId $id -RowId '103'
    $null = Invoke-WebDriver POST "/session/$id/execute/sync" @{script='window.markOtherFixture();';args=@()}
    if ((Invoke-CenmAuditTokenSign -SessionId $id -RowId '103' -ExpectedNumber $ExpectedNumber -Attachment $attachment -State $token) -ne 'SIGN_NOT_STARTED' -or
        (Invoke-WebDriver POST "/session/$id/execute/sync" @{script='return window.signClicks;';args=@()}) -ne 1) {
        throw 'Token was invoked for an ambiguous, mismatched, or already signed attachment'
    }
    if ($NativeGridMark -and (Invoke-WebDriver POST "/session/$id/execute/sync" @{script='return window.markClicks;';args=@()}) -ne 1) {
        throw 'Column X did not receive exactly one real mouse action'
    }
    if (Get-ChildItem -LiteralPath $download -Force) { throw 'Download survived the audit.' }
    'PASS: monthly audit, OCR matched only one PDF, X checked before Token (TC), signature confirmed on reload, duplicate and ambiguous marks skipped.'
} finally {
    if ($id) { try { $null = Invoke-WebDriver DELETE "/session/$id" } catch {} }
    if ($process -and -not $process.HasExited) { Stop-Process -Id $process.Id }
    foreach ($file in Get-ChildItem -LiteralPath $download -File -Force) { Remove-Item -LiteralPath $file.FullName -Force }
    if (Test-Path -LiteralPath $report) { Remove-Item -LiteralPath $report }
    Remove-Item -LiteralPath $download
    Remove-Item -LiteralPath $temp
}
