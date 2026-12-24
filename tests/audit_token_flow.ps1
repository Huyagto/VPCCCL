param(
    [string]$ExpectedNumber='001234',
    [switch]$SignOnly=$true,
    [switch]$NativeGridMark,
    [switch]$TestTokenPermission
)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_audit.ps1')

. (Join-Path $root 'legacy/cenm/cenm_audit_token.ps1')
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
function Assert-CenmNotCancelled {}
$script:fixtureMutex='Local\CenmPdfFixture-'+[guid]::NewGuid().ToString('N')
$script:originalEnter=${function:Enter-CenmAuditTokenLease}
function Enter-CenmAuditTokenLease {param($SessionId,$RowId) & $script:originalEnter -SessionId $SessionId -RowId $RowId -MutexName $script:fixtureMutex}
$script:periods = [Collections.Generic.HashSet[string]]::new()
$script:recoveryCount = 0
$script:sampleNotaryNumber = $ExpectedNumber
function Test-CenmVerificationConnectionError { param($Record) $Record.Exception.Message -eq 'Fixture connection lost' }
function Resolve-CenmVerificationConnection { $script:recoveryCount++ }
function Set-CenmDateRange {
    param($SessionId,$NgayBatDau,$NgayKetThuc)
    $script:currentPeriod = $NgayBatDau.Substring(6)
    $null = $script:periods.Add($script:currentPeriod)
    if ($script:currentPeriod -eq '2020' -and $script:recoveryCount -eq 0) { throw 'Fixture connection lost' }
    if ($script:currentPeriod -eq '2021') { throw 'Fixture month unavailable' }
    if ($NgayBatDau -ne "01/01/$script:currentPeriod" -or $NgayKetThuc -ne "31/12/$script:currentPeriod") { throw 'Expected a full calendar year' }
}
function Set-CenmAllUsers {}
function Click-CenmNotarizationTab {}
function Wait-CenmPageIdle {}
function Set-CenmListPage {
    if ($script:currentPeriod -eq '2020') { return @{total=1; rows=@(@{id='101'; number='HS1'})} }
    if ($script:currentPeriod -eq '2022') { return @{total=1; rows=@(@{id='104'; number='HS4'})} }
    if ($script:currentPeriod -eq '2023') { return @{total=1; rows=@(@{id='105'; number='HS5'})} }
    if ($script:currentPeriod -eq '2026') { return @{total=1; rows=@(@{id='102'; number='HS2'})} }
    return @{total=0; rows=@()}
}
function Select-CenmDossierRow {
    param($SessionId,$RowId,[switch]$ForceReload)
    $null = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
        script='window.b_so_id = arguments[0]; document.getElementById("ctl00_ContentPlaceHolder1_so_cc").value = arguments[1]; window.renderSignature();'
        args=@($RowId,(Get-CenmSelectedCC))
    }
}
function Get-CenmSelectedCC {
    if ($script:currentPeriod -eq '2022') { return '' }
    if ($script:currentPeriod -eq '2020') { return $script:sampleNotaryNumber }
    [string]([long]$script:sampleNotaryNumber + 1)
}

$listener = [Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback, 0)
$listener.Start()
$port = $listener.LocalEndpoint.Port
$listener.Stop()
function Invoke-WebDriver {
    param($Method,$Path,$Body)
    $request = @{Method=$Method; Uri="http://127.0.0.1:$port$Path"; TimeoutSec=15}
    if ($null -ne $Body) {
        if (@($Body.args).Count -gt 2 -and $Body.args[2] -eq 'TokenState') {
            $Body.script = "if (window.retryNeeded) { window.retryNeeded = false; throw new Error('Fixture status read failed'); }`n" + $Body.script
        }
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

$temp = Join-Path (Join-Path $root 'tests\results') ('pdf-'+[guid]::NewGuid().ToString('N').Substring(0,12))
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
    $base64 = ''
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
window.viewClicks = 0;
window.failedSignClicks = 0;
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
window.verificationReloads = 0;
window.pcchs_hs_P_CHUYEN_HANG = () => {
    window.verificationReloads++;
    window.renderSignature();
};
document.getElementById('sign').onclick = () => {
    const selected = nativeGridMark ? fields.chon === 'X' : document.getElementById('mark').checked;
    if (!selected || otherFields.chon || document.getElementById('other').checked) throw Error('Wrong rows selected!');
    if (window.b_so_id === '105' || (window.b_so_id === '104' && window.failedSignClicks === 0)) {
        window.failedSignClicks++;
        window.retryNeeded = true;
        return;
    }
    window.signClicks++;
    signatures.add(window.b_so_id);
    window.renderSignature();
};
document.getElementById('view').onclick = () => {
    window.viewClicks++;
    const link = document.createElement('a');
    link.href = URL.createObjectURL(new Blob([Uint8Array.from(atob(pdf), char => char.charCodeAt(0))], {type:'application/pdf'}));
    link.download = 'attachment.pdf';
    link.click();
};
'@
    $null = Invoke-WebDriver POST "/session/$id/execute/sync" @{script=$script; args=@($base64,[bool]$NativeGridMark)}
    try {
        Invoke-CenmAudit -SessionId $id -FromYear 2020 -ToYear 2026 -ReportPath $report -DownloadDirectory $download -SignWithToken:(!$SignOnly) -SignOnly:$SignOnly
        throw 'Audit should report one incomplete month'
    } catch { if ($_.Exception.Message -notmatch 'PERIOD_ERROR') { throw } }
    $rows = @(Import-Csv -LiteralPath $report)
    $row = $rows[0]
    $details = @($row.AttachmentChecks | ConvertFrom-Json | ForEach-Object { $_ })
    $matched = if ($SignOnly) { 'NOT_REQUIRED' } else { 'MATCH' }
    $unreadable = if ($SignOnly) { 'NOT_REQUIRED' } else { 'NUMBER_NOT_FOUND' }
    $mismatched = if ($SignOnly) { 'NOT_REQUIRED' } else { 'MISMATCH' }
    if ($row.UploadStatus -ne 'UPLOADED' -or $row.ContentStatus -ne $matched -or $row.SignatureStatus -ne 'SIGNED' -or
        $details.Count -ne 1 -or (-not $SignOnly -and
        (($details[0].Numbers -join '') -replace '^0+(?=\d)', '') -ne ($ExpectedNumber -replace '^0+(?=\d)', ''))) {
        throw ($row | ConvertTo-Json -Compress)
    }
    if ($script:periods.Count -ne 7 -or $script:recoveryCount -ne 1 -or $rows.Count -ne 5 -or
        $rows[1].Period -ne '2021' -or $rows[1].UploadStatus -ne 'PERIOD_ERROR' -or
        $rows[2].ContentStatus -ne $unreadable -or $rows[2].SignatureStatus -ne 'SIGNED' -or
        $rows[3].SignatureStatus -ne 'SIGN_UNCONFIRMED' -or
        $rows[4].Period -ne '2026' -or $rows[4].ContentStatus -ne $mismatched -or $rows[4].SignatureStatus -ne 'SIGNED') {
        throw 'Audit did not report the unconfirmed signature and continue signing subsequent attachments.'
    }
    $actualNumber=Get-CenmSelectedCC
    $sameFile=Get-CenmAuditAttachmentControl -SessionId $id -RowId '102' -Attachment @{name='Attachment A';type='VB';id='a1'} -Action PrepareToken -ExpectedNumber $actualNumber
    if($sameFile.state -ne 'SIGNED'){throw 'The correctly identified fixture file was not readable'}
    $renamedBlocked=$false
    try{$null=Get-CenmAuditAttachmentControl -SessionId $id -RowId '102' -Attachment @{name='Renamed file';type='VB';id='a1'} -Action PrepareToken -ExpectedNumber $actualNumber}catch{
        if($_.ErrorDetails.Message -notmatch 'Cannot identify one visible attachment row'){throw}
        $renamedBlocked=$true
    }
    if(-not $renamedBlocked){throw 'Same attachment ID with a different name was accepted'}
    $attachment = @{name='Attachment A'; type='VB'; id='a1'}
    $token = @{Results=@{}; Pending=@{}}
    $script:currentPeriod = '2020'
    $skipLease=Enter-CenmAuditTokenLease -SessionId $id -RowId '101';$token.DossierLease=$skipLease
    try{
    Select-CenmDossierRow -SessionId $id -RowId '101'
    $skipLease.FreshRead=$true
    if ((Invoke-CenmAuditTokenSign -SessionId $id -RowId '101' -ExpectedNumber $ExpectedNumber -Attachment $attachment -State $token) -ne 'ALREADY_SIGNED') {
        throw 'Previously signed attachment was not skipped'
    }
    }finally{$token.DossierLease=$null;Exit-CenmAuditTokenLease $skipLease}
    $rejectLease=Enter-CenmAuditTokenLease -SessionId $id -RowId '103';$token.DossierLease=$rejectLease
    try{
    Select-CenmDossierRow -SessionId $id -RowId '103'
    $rejectLease.FreshRead=$true
    $null = Invoke-WebDriver POST "/session/$id/execute/sync" @{script='window.markOtherFixture();';args=@()}
    if ((Invoke-CenmAuditTokenSign -SessionId $id -RowId '103' -ExpectedNumber $ExpectedNumber -Attachment $attachment -State $token) -ne 'SIGN_NOT_STARTED' -or
        (Invoke-WebDriver POST "/session/$id/execute/sync" @{script='return window.signClicks;';args=@()}) -ne 3) {
        throw 'Unexpected number of Token submissions'
    }
    }finally{$token.DossierLease=$null;Exit-CenmAuditTokenLease $rejectLease}
    if ((Invoke-WebDriver POST "/session/$id/execute/sync" @{script='return window.failedSignClicks;';args=@()}) -ne 3) {
        throw 'Signing retry fixture did not retry each unsuccessful attachment once'
    }
    if ($NativeGridMark -and (Invoke-WebDriver POST "/session/$id/execute/sync" @{script='return window.markClicks;';args=@()}) -ne 6) {
        throw 'Column X did not receive one real mouse action per signing attempt'
    }
    # Six public sign calls each re-read the server state after taking the shared
    # USB Token lock; three successful signatures also re-read for verification.
    $reloads=Invoke-WebDriver POST "/session/$id/execute/sync" @{script='return window.verificationReloads;';args=@()}
    if (($SignOnly -and $reloads -ne 3) -or (-not $SignOnly -and $reloads -lt 3)) {
        throw 'Missing pre-sign freshness check or post-sign verification reload'
    }
    $null = Invoke-WebDriver POST "/session/$id/execute/sync" @{
        script = 'const p=document.createElement("div"); p.id="popup_kyso"; p.style="position:fixed;inset:0"; document.body.appendChild(p);'
        args = @()
    }
    $pending = Get-CenmAuditAttachmentControl -SessionId $id -RowId '103' -Attachment $attachment -Action TokenState -ExpectedNumber $ExpectedNumber
    if ($pending.state -ne 'SIGNING_PENDING') { throw 'Visible signing popup was not treated as pending' }
    if (Get-ChildItem -LiteralPath $download -Force) { throw 'Download survived the audit.' }
    if ($SignOnly) {
        if ($script:CenmOcrEngine -or (Invoke-WebDriver POST "/session/$id/execute/sync" @{script='return window.viewClicks;';args=@()}) -ne 0) {
            throw 'Sign-only mode accessed PDF review or initialized OCR'
        }
        'PASS: sign-only scanned the full year range without opening any PDF or starting OCR.'
    }
    'PASS: signing continued after an unconfirmed signature and still skipped ambiguous or previously signed attachments.'
} finally {
    if ($id) { try { $null = Invoke-WebDriver DELETE "/session/$id" } catch {} }
    if ($process -and -not $process.HasExited) { Stop-Process -Id $process.Id }
    foreach ($file in Get-ChildItem -LiteralPath $download -File -Force) { Remove-Item -LiteralPath $file.FullName -Force }
    if (Test-Path -LiteralPath $report) { Remove-Item -LiteralPath $report }
    Remove-Item -LiteralPath $download
    Remove-Item -LiteralPath $temp
}
