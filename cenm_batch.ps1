function Get-CenmScanFiles {
    param([Parameter(Mandatory)][string]$Folder)
    if (-not (Test-Path -LiteralPath $Folder -PathType Container)) { throw "Khong truy cap duoc thu muc: $Folder" }
    $files = @(Get-ChildItem -LiteralPath $Folder -File | Where-Object {
        $_.Extension.ToLowerInvariant() -eq '.pdf'
    } | Sort-Object @{ Expression = {
        [regex]::Replace($_.Name, '\d+', { param($match) $match.Value.PadLeft(24, '0') })
    } }, Name)
    if ($files.Count -eq 0) { throw 'Thung khong co file PDF.' }
    foreach ($file in $files) {
        # The site's current upload handler rejects sizes >= 30 MiB.
        if ($file.Length -ge 31457280) { throw "File vuot gioi han hien tai cua trang (30MB): $($file.Name)" }
        if ($file.Extension.ToLowerInvariant() -eq '.pdf' -and $file.Extension -cne '.pdf') {
            throw "Trang yeu cau duoi .pdf viet thuong: $($file.Name)"
        }
    }
    return $files
}

function Get-CenmListPage {
    param([string]$SessionId)
    $script = @'
const prefix = 'ctl00_ContentPlaceHolder1_GR_lke';
const grid = document.getElementById(prefix);
if (!grid) throw new Error('Khong tim thay bang GR_lke');
const text = el => el ? el.textContent.replace(/\u00a0/g, ' ').trim() : '';
return {
    page: Number(document.getElementById(prefix + '_slide_an').value),
    total: Number(text(document.getElementById(prefix + '_slide_trang')) || 1),
    rows: [...grid.querySelectorAll('tr[hang]')].map(row => ({
        id: text(row.querySelector('[cot="so_id"]')),
        number: text(row.querySelector('[cot="so_hs"]'))
    })).filter(row => row.id && row.number && Number(row.id) > 0)
};
'@
    return Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{ script = $script; args = @() }
}

function Set-CenmListPage {
    param([string]$SessionId, [int]$Page)
    $script = @'
const input = document.getElementById('ctl00_ContentPlaceHolder1_GR_lke_slide_an');
if (!input) throw new Error('Khong tim thay dieu khien phan trang');
if (Number(input.value) !== arguments[0]) {
    input.value = String(arguments[0]);
    input.dispatchEvent(new Event('change', {bubbles: true}));
}
return Number(input.value);
'@
    $null = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{ script = $script; args = @($Page) }
    Start-Sleep -Milliseconds 500
    Wait-CenmPageIdle -SessionId $SessionId
    $state = Get-CenmListPage -SessionId $SessionId
    if ($state.page -ne $Page) { throw "Khong chuyen duoc sang trang $Page." }
    return $state
}

function Select-CenmDossierRow {
    param([string]$SessionId, [string]$RowId, [switch]$ForceReload)
    $script = @'
const grid = document.getElementById('ctl00_ContentPlaceHolder1_GR_lke');
const row = [...grid.querySelectorAll('tr[hang]')].find(row =>
    (row.querySelector('[cot="so_id"]')?.textContent || '').trim() === arguments[0]);
if (!row) throw new Error('Dong ho so khong con trong trang hien tai');
const cell = row.querySelector('[cot="so_hs"]');
cell.scrollIntoView({block: 'center'});
cell.click();
if (arguments[1]) {
    if (window.b_choAct) clearTimeout(window.b_choAct);
    pcchs_hs_P_CHUYEN_HANG(0);
}
return true;
'@
    $null = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{ script = $script; args = @($RowId, [bool]$ForceReload) }
    # GridX schedules the record request 300 ms after the row click.
    Start-Sleep -Milliseconds 600
    Wait-CenmPageIdle -SessionId $SessionId
    $deadline = (Get-Date).AddSeconds(30)
    do {
        $selected = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
            script = 'return typeof b_so_id !== "undefined" ? String(b_so_id) : "";'; args = @()
        }
        if ($selected -eq $RowId) { return }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    throw "Ho so chua tai dung dong ID $RowId; khong gui file."
}

function Set-CenmAttachmentName {
    param([string]$SessionId, [string]$RowId, [string]$FilePath)
    $fileName = [IO.Path]::GetFileNameWithoutExtension($FilePath)
    $script = @'
if (String(window.b_so_id) !== arguments[0]) throw new Error('Ho so dang chon da thay doi');
const name = arguments[1];
const expectedMatch = name.match(/^\d+-(\d+)-\d{4}-[^.]+$/);
const ccInput = document.getElementById('ctl00_ContentPlaceHolder1_so_cc');
const currentCC = ccInput ? ccInput.value.trim() : '';
const ccKey = value => value.replace(/^0+(?=\d)/, '');
if (!expectedMatch || !/^\d+$/.test(currentCC) || ccKey(expectedMatch[1]) !== ccKey(currentCC))
    throw new Error('Ten PDF khong khop So CC hien tai; khong sua ten dinh kem');
const grid = document.getElementById('ctl00_ContentPlaceHolder1_GR_fi');
if (!grid || typeof GridX_datGtriA !== 'function' || typeof GridX_Fas_layGtriA !== 'function')
    throw new Error('Chua tai bang Van ban dinh kem');
const rows = [...grid.querySelectorAll('tr[hang]')];
function nameCell(row) {
    return [...row.cells].find(cell => (cell.getAttribute('cot') || '').toLowerCase() === 'ten');
}
function nameValue(row) {
    const cell = nameCell(row);
    if (!cell) return '';
    const input = cell.querySelector('input');
    return (input ? input.value : cell.textContent).trim();
}
// Reuse a matching entry; otherwise fill an empty entry without renaming other attachments.
let row = rows.find(row => nameValue(row) === name || nameValue(row) === name + '.pdf');
if (!row) row = rows.find(row => nameCell(row) && !nameValue(row));
if (!row && typeof GridX_ThemHang === 'function') {
    GridX_ThemHang(grid.id);
    row = [...grid.querySelectorAll('tr[hang]')].find(row => nameCell(row) && !nameValue(row));
}
if (!row) throw new Error('Khong tim thay dong trong de dien ten van ban dinh kem');
const selector = row.cells[0];
selector.scrollIntoView({block: 'center'});
selector.click();
const cell = nameCell(row);
const input = cell.querySelector('input');
if (input) {
    input.focus();
    const setter = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
    setter.call(input, name);
    input.dispatchEvent(new Event('input', {bubbles: true}));
}
GridX_datGtriA(grid.id, 'ten', name, 'K');
if (input) input.dispatchEvent(new Event('change', {bubbles: true}));
const typeCell = [...row.cells].find(cell => (cell.getAttribute('cot') || '').toLowerCase() === 'loai');
const typeSelect = typeCell && typeCell.querySelector('select');
if (!typeSelect || ![...typeSelect.options].some(option => option.value === 'VB'))
    throw new Error('Khong tim thay lua chon Van ban (VB) trong dong dinh kem');
typeSelect.value = 'VB';
GridX_datGtriA(grid.id, 'loai', 'VB', 'K');
typeSelect.dispatchEvent(new Event('change', {bubbles: true}));
const actual = String(GridX_Fas_layGtriA(grid.id, 'ten') || '').trim();
if (actual !== name) throw new Error('Chua dien dung ten PDF vao Van ban dinh kem');
if (String(GridX_Fas_layGtriA(grid.id, 'loai')) !== 'VB')
    throw new Error('Loai van ban chua duoc chon la VB');
return actual;
'@
    $actual = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
        script = $script; args = @($RowId, $fileName)
    }
    if ($actual -ne $fileName) { throw "Ten van ban dinh kem khong khop PDF: $fileName" }
    Write-Host "Da dien Van ban dinh kem: $fileName; Loai: Van ban (VB)"
}

function Send-CenmDossierFile {
    param([string]$SessionId, [string]$RowId, [string]$FilePath, [string]$ExpectedSoCC, [int]$WaitSeconds = 180)
    $script = @'
if (String(window.b_so_id) !== arguments[0]) throw new Error('Ho so dang chon da thay doi');
const ccInput = document.getElementById('ctl00_ContentPlaceHolder1_so_cc');
const cc = ccInput ? ccInput.value.trim() : '';
if (!/^\d+$/.test(cc) || cc.replace(/^0+(?=\d)/, '') !== arguments[2])
    throw new Error('So CC cua ho so khong khop PDF, khong gui file');
const container = document.getElementById('td_them_vban_30');
const button = container && container.querySelector('button');
const input = document.getElementById('ctl00_ContentPlaceHolder1_fileImp');
if (!button || !input || !button.getClientRects().length || button.disabled)
    throw new Error('Khong tim thay nut Luu HS dang san sang');
if (typeof window.UP_FILE_SAVE_KQ !== 'function') throw new Error('Khong tim thay ham xac nhan luu file');
if (typeof GridX_Fas_layGtriA !== 'function' || String(GridX_Fas_layGtriA(b_grfiId, 'ten') || '').trim() !== arguments[1])
    throw new Error('Ten Van ban dinh kem chua khop ten PDF, khong gui file');
if (String(GridX_Fas_layGtriA(b_grfiId, 'loai')) !== 'VB')
    throw new Error('Loai phai la Van ban (VB) truoc khi gui file');
if (!window.__cenmUploadCallbackInstalled) {
    const original = window.UP_FILE_SAVE_KQ;
    window.UP_FILE_SAVE_KQ = function(result) {
        if (window.__cenmUpload) {
            window.__cenmUpload.done = true;
            window.__cenmUpload.ok = result === 'OK';
        }
        return original.apply(this, arguments);
    };
    window.__cenmUploadCallbackInstalled = true;
}
window.__cenmUpload = {done: false, ok: false, record: arguments[0]};
// Run the actual button's permission checks, intercept only the native picker.
const ownClick = Object.getOwnPropertyDescriptor(input, 'click');
let requested = false;
input.click = () => { requested = true; };
try { button.click(); }
finally {
    if (ownClick) Object.defineProperty(input, 'click', ownClick);
    else delete input.click;
}
if (!requested) throw new Error('Trang khong cho phep chon file cho ho so nay');
return input;
'@
    $input = Invoke-CenmReadWithRecovery -SessionId $SessionId -Number $ExpectedSoCC -Operation {
        Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
        script = $script; args = @($RowId, [IO.Path]::GetFileNameWithoutExtension($FilePath), $ExpectedSoCC)
        }
    }
    $inputId = $input.'element-6066-11e4-a52e-4f735466cecf'
    if (-not $inputId) { throw 'Khong lay duoc input file cua trang.' }
    # Send exactly once. If the response is lost, only wait for its callback.
    Write-CenmLog 'UPLOAD_SENT' @{ File = $FilePath; RowId = $RowId; CC = $ExpectedSoCC }
    try {
        $null = Invoke-WebDriver POST "/session/$SessionId/element/$inputId/value" @{ text = $FilePath }
    } catch {
        Write-CenmLog 'UPLOAD_SEND_ERROR' @{ Error = (Get-CenmErrorText $_) }
        if (Test-CenmMissingConnection -Record $_) { throw }
        if (-not (Test-CenmVerificationConnectionError -Record $_)) { throw }
    }
    Wait-CenmMutationResult -SessionId $SessionId -Kind upload -Number $ExpectedSoCC -WaitSeconds $WaitSeconds
    Invoke-CenmReadWithRecovery -SessionId $SessionId -Number $ExpectedSoCC -Operation {
        Wait-CenmPageIdle -SessionId $SessionId
    }
}
function Get-CenmCCKey {
    param([string]$Value)
    $Value = $Value.Trim()
    if ($Value -notmatch '^\d+$') { throw "So CC khong hop le: $Value" }
    $key = $Value.TrimStart('0')
    if (-not $key -or $key -eq '0') { throw 'So CC chua duoc cap.' }
    return $key
}

function Get-CenmFileIndex {
    param([object[]]$Files)
    $lookup = @{}
    foreach ($file in $Files) {
        if ($file.Name -notmatch '^\d+-(?<cc>\d+)-\d{4}-[^.]+\.pdf$') {
            throw "Ten PDF khong dung dang ma-soCC-nam-loai.pdf: $($file.Name)"
        }
        $key = Get-CenmCCKey $Matches.cc
        if ($lookup.ContainsKey($key)) {
            throw "Co nhieu PDF cung So CC $key : $($lookup[$key].Name), $($file.Name). Chua gui file."
        }
        $lookup[$key] = $file
    }
    return $lookup
}

function Get-CenmSelectedCC {
    param([string]$SessionId, [string]$RowId)
    $script = @'
if (String(window.b_so_id) !== arguments[0]) throw new Error('Ho so dang chon da thay doi');
const input = document.getElementById('ctl00_ContentPlaceHolder1_so_cc');
if (!input) throw new Error('Khong tim thay input So CC');
return input.value.trim();
'@
    return Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{ script = $script; args = @($RowId) }
}

function Get-CenmAttachmentVerification {
    param([string]$SessionId, [string]$RowId, [string]$FilePath)
    $script = @'
if (String(window.b_so_id) !== arguments[0]) throw new Error('Ho so dang chon da thay doi');
const grid = document.getElementById('ctl00_ContentPlaceHolder1_GR_fi');
if (!grid) throw new Error('Khong tim thay bang dinh kem');
let records = [];
if (typeof GridX_Fdt_layA === 'function') {
    const data = GridX_Fdt_layA(grid.id);
    if (data && Array.isArray(data[0]) && Array.isArray(data[1])) {
        records = data[1].map(values => Object.fromEntries(data[0].map((col, i) =>
            [String(col).toLowerCase(), String(values[i] || '').trim()])));
    }
}
// Also inspect rendered rows, including inputs/selects in the active row.
for (const row of grid.querySelectorAll('tr[hang]')) {
    const record = {};
    for (const cell of row.querySelectorAll('[cot]')) {
        const input = cell.querySelector('input,select');
        record[cell.getAttribute('cot').toLowerCase()] = (input ? input.value : cell.textContent).trim();
    }
    records.push(record);
}
const matches = records.filter(record => record.ten === arguments[1]);
const valid = matches.some(record => record.loai === 'VB' &&
    (record.id_file || record.goc || record.duongdan || /^x$/i.test(record.trangthai || '')));
const ccInput = document.getElementById('ctl00_ContentPlaceHolder1_so_cc');
const currentCC = ccInput ? ccInput.value.trim().replace(/^0+(?=\d)/, '') : '';
const wrongNames = [...new Set(records.filter(record => {
    const match = (record.ten || '').match(/^\d+-(\d+)-\d{4}-[^.]+(?:\.pdf)?$/i);
    return match && match[1].replace(/^0+(?=\d)/, '') !== currentCC;
}).map(record => record.ten))];
return {ok: valid, found: matches.length > 0, wrongNames};
'@
    return Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
        script = $script; args = @($RowId, [IO.Path]::GetFileNameWithoutExtension($FilePath))
    }
}

function Remove-CenmIncorrectAttachments {
    param([string]$SessionId, [string]$RowId, [string]$FilePath, [string]$ExpectedSoCC)
    if (-not (Test-Path -LiteralPath $FilePath -PathType Leaf)) {
        throw 'Khong truy cap duoc PDF thay the; khong xoa file cu.'
    }
    $inspection = Invoke-CenmReadWithRecovery -SessionId $SessionId -Number $ExpectedSoCC -Operation {
        Get-CenmAttachmentVerification -SessionId $SessionId -RowId $RowId -FilePath $FilePath
    }
    foreach ($wrongName in @($inspection.wrongNames)) {
        $script = @'
if (String(window.b_so_id) !== arguments[0]) throw new Error('Ho so dang chon da thay doi');
const cc = document.getElementById('ctl00_ContentPlaceHolder1_so_cc').value.trim().replace(/^0+(?=\d)/, '');
if (cc !== arguments[2]) throw new Error('So CC da thay doi; khong xoa');
const wrong = arguments[1];
const match = wrong.match(/^\d+-(\d+)-\d{4}-[^.]+(?:\.pdf)?$/i);
if (!match || match[1].replace(/^0+(?=\d)/, '') === cc) throw new Error('Ten khong sai So CC; khong xoa');
const grid = document.getElementById('ctl00_ContentPlaceHolder1_GR_fi');
const row = [...grid.querySelectorAll('tr[hang]')].find(row => {
    const cell = [...row.cells].find(cell => (cell.getAttribute('cot') || '').toLowerCase() === 'ten');
    if (!cell) return false;
    const input = cell.querySelector('input');
    return (input ? input.value : cell.textContent).trim() === wrong;
});
if (!row) throw new Error('Dong dinh kem sai khong hien thi; khong xoa dong khac');
row.cells[0].click();
if (String(GridX_Fas_layGtriA(grid.id, 'ten') || '').trim() !== wrong)
    throw new Error('Chua chon dung dong dinh kem sai');
const id = String(GridX_Fas_layGtriA(grid.id, 'id_file') || '').trim();
if (!id) {
    if (['goc','duongdan','trangthai'].some(col => String(GridX_Fas_layGtriA(grid.id, col) || '').trim()))
        throw new Error('Dong co file nhung thieu id_file; khong xoa');
    GridX_datGtriA(grid.id, 'ten', '', 'K');
    return {localOnly: true};
}
const button = document.getElementById('ctl00_ContentPlaceHolder1_xoa_vban');
if (!button || !button.getClientRects().length || button.disabled) throw new Error('Nut Xoa File khong san sang');
if (!window.__cenmDeleteHook) {
    const original = window.pcchs_hs_HS_FI_XOA_KQ;
    if (typeof original !== 'function') throw new Error('Khong tim thay callback xoa file');
    window.pcchs_hs_HS_FI_XOA_KQ = function(result) {
        const ok = !Fb_LOI_KTRA(result);
        window.__cenmDeleteResult = {done: true, ok};
        return original.apply(this, arguments);
    };
    window.__cenmDeleteHook = true;
}
window.__cenmDeleteResult = {done: false, ok: false};
// Return the real button for a WebDriver click, preserving the site's confirmations.
return {localOnly: false, button};
'@
        $target = Invoke-CenmReadWithRecovery -SessionId $SessionId -Number $ExpectedSoCC -Operation {
            Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
            script = $script; args = @($RowId, $wrongName, $ExpectedSoCC)
            }
        }
        if (-not $target.localOnly) {
            Write-Host "Xoa dinh kem sai So CC cua ho so $ExpectedSoCC : $wrongName"
            $buttonId = $target.button.'element-6066-11e4-a52e-4f735466cecf'
            Write-CenmLog 'DELETE_SENT' @{ Name = $wrongName; RowId = $RowId; CC = $ExpectedSoCC }
            try {
                $null = Invoke-WebDriver POST "/session/$SessionId/element/$buttonId/click" @{}
            } catch {
                Write-CenmLog 'DELETE_SEND_ERROR' @{ Error = (Get-CenmErrorText $_) }
                if (Test-CenmMissingConnection -Record $_) { throw }
                if ($_.ErrorDetails.Message -notmatch 'unexpected alert open' -and -not (Test-CenmVerificationConnectionError -Record $_)) { throw }
            }
            Wait-CenmMutationResult -SessionId $SessionId -Kind delete -Number $ExpectedSoCC -WaitSeconds 60
            Invoke-CenmReadWithRecovery -SessionId $SessionId -Number $ExpectedSoCC -Operation {
            $null = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
                script = 'pcchs_hs_P_CHUYEN_HANG(0); return true;'; args = @()
            }
            Wait-CenmPageIdle -SessionId $SessionId
            Click-CenmNotarizationTab -SessionId $SessionId
            }
        }
        $check = Invoke-CenmReadWithRecovery -SessionId $SessionId -Number $ExpectedSoCC -Operation {
            Get-CenmAttachmentVerification -SessionId $SessionId -RowId $RowId -FilePath $FilePath
        }
        if ($wrongName -in @($check.wrongNames)) { throw "Dinh kem sai van con sau khi xoa: $wrongName" }
        Write-Host "Da loai bo dinh kem sai: $wrongName"
    }
}

function Test-CenmVerificationConnectionError {
    param($Record)
    if (Test-CenmMissingConnection -Record $Record) { return $true }
    $raw = [string]$Record.ErrorDetails.Message
    try {
        $value = ($raw | ConvertFrom-Json).value
        if ($value.error -eq 'unexpected alert open') {
            $text = ([string]$value.data.text).Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', ''
            return ($text -match '(?i)chua khai bao ket noi')
        }
        if ($value.error -in @('timeout', 'script timeout', 'disconnected', 'invalid session id', 'no such window')) { return $true }
        # A specific JavaScript/element error is not a connection failure.
        if ($value.error) { return $false }
    } catch { }
    return ($Record.Exception.Message -match '(?i)chua khai bao ket noi|\(500\)|timed out|timeout|unable to connect|connection.*(closed|refused|reset)')
}

function Resolve-CenmVerificationConnection {
    param([string]$SessionId, $Record)
    $relogin = $Record -and (Test-CenmMissingConnection -Record $Record)
    try {
        $alert = Invoke-WebDriver GET "/session/$SessionId/alert/text"
        $plain = ($alert.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '').ToLowerInvariant()
        if ($plain -notmatch 'chua khai bao ket noi') { throw "Trang dang co thong bao can kiem tra: $alert" }
        $relogin = $true
        $null = Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}
    } catch {
        if ($_.ErrorDetails.Message -notmatch 'no such alert') { throw }
    }
    if ($relogin) { Restart-CenmConnection -SessionId $SessionId }
}

function Test-CenmMissingConnection {
    param($Record)
    $text = ([string]$Record.Exception.Message) + ' ' + ([string]$Record.ErrorDetails.Message)
    try { $text += ' ' + (($Record.ErrorDetails.Message | ConvertFrom-Json).value.data.text) } catch { }
    $plain = $text.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', ''
    return ($plain -match '(?i)chua khai bao ket noi|CENM_RELOGIN_REQUIRED')
}

function Restart-CenmConnection {
    param([string]$SessionId)
    Write-CenmLog 'RELOGIN_STARTED'
    Set-CenmClientStatus 'Mất kết nối CENM. Đang đóng tab và đăng nhập lại...' $script:CenmActiveBoxIndex
    # Open a replacement first so closing the last tab cannot end the driver session.
    $oldHandle = Invoke-WebDriver GET "/session/$SessionId/window"
    $replacement = Invoke-WebDriver POST "/session/$SessionId/window/new" @{ type = 'tab' }
    $null = Invoke-WebDriver POST "/session/$SessionId/window" @{ handle = $oldHandle }
    $null = Invoke-WebDriver DELETE "/session/$SessionId/window"
    $null = Invoke-WebDriver POST "/session/$SessionId/window" @{ handle = $replacement.handle }
    Open-CenmAuthenticatedPage -SessionId $SessionId
    if ($script:CenmResumeBox) {
        $box = $script:CenmResumeBox
        Set-CenmDateRange -SessionId $SessionId -NgayBatDau $box.NgayBatDau -NgayKetThuc $box.NgayKetThuc -ScanFolder $box.Path
        Set-CenmAllUsers -SessionId $SessionId
        Click-CenmNotarizationTab -SessionId $SessionId
    }
    if ($script:CenmResumeRow) {
        $row = $script:CenmResumeRow
        $null = Set-CenmListPage -SessionId $SessionId -Page $row.Page
        Select-CenmDossierRow -SessionId $SessionId -RowId $row.Id -ForceReload
        Click-CenmNotarizationTab -SessionId $SessionId
    }
    Write-CenmLog 'RELOGIN_COMPLETED'
    Set-CenmClientStatus 'Đã đăng nhập lại. Đang tiếp tục thùng hiện tại...' $script:CenmActiveBoxIndex
}

function Invoke-CenmResumableUpload {
    param([string]$SessionId, $Row, $File, [string]$ExpectedSoCC)
    $reconnected = $false
    $previousUploadState = $script:CenmUploadInProgress
    $script:CenmUploadInProgress = $true
    try {
    for ($attempt = 0; $attempt -lt 4; $attempt++) {
        try {
            $selectedCC = Get-CenmSelectedCC -SessionId $SessionId -RowId $Row.Id
            if ((Get-CenmCCKey $selectedCC) -ne $ExpectedSoCC) { throw 'So CC thay doi; khong gui file.' }
            Click-CenmNotarizationTab -SessionId $SessionId
            if ($reconnected) {
                # Reloaded server data, never the lost callback, decides whether to resend.
                $check = Get-CenmAttachmentVerification -SessionId $SessionId -RowId $Row.Id -FilePath $File.FullName
                if ($check.ok -and @($check.wrongNames).Count -eq 0) {
                    Write-CenmLog 'UPLOAD_RECOVERED' @{ RowId = $Row.Id; File = $File.FullName }
                    return
                }
            }
            Remove-CenmIncorrectAttachments -SessionId $SessionId -RowId $Row.Id -FilePath $File.FullName -ExpectedSoCC $ExpectedSoCC
            Set-CenmAttachmentName -SessionId $SessionId -RowId $Row.Id -FilePath $File.FullName
            Send-CenmDossierFile -SessionId $SessionId -RowId $Row.Id -FilePath $File.FullName -ExpectedSoCC $ExpectedSoCC
            return
        } catch {
            if (-not (Test-CenmMissingConnection -Record $_) -or $attempt -ge 3) { throw }
            Resolve-CenmVerificationConnection -SessionId $SessionId -Record $_
            $reconnected = $true
        }
    }
    } finally { $script:CenmUploadInProgress = $previousUploadState }
}

function Test-CenmUploadedFiles {
    param([string]$SessionId, [object[]]$Plan, [hashtable]$ExpectedByRow, [string]$ReportPath)
    Write-Host 'BAT DAU LUOT 2: kiem tra lai tung ho so, khong upload lai.'
    $currentPage = -1
    $failures = 0
    $passed = 0
    foreach ($row in $Plan) {
        $script:CenmResumeRow = $row
        $script:CenmContext = @{ Stage = 'VERIFY_ROW'; RowId = $row.Id; Number = $row.Number }
        $status = 'SKIP'
        $detail = 'Khong co PDF duoc tai cho dong nay trong luot 1.'
        $soCC = ''
        $expected = $ExpectedByRow[$row.Id]
        $attempt = 0
        $forceReload = $false
        do {
        $retry = $false
        try {
            if ($currentPage -ne $row.Page) {
                $null = Set-CenmListPage -SessionId $SessionId -Page $row.Page
                $currentPage = $row.Page
            }
            Select-CenmDossierRow -SessionId $SessionId -RowId $row.Id -ForceReload:$forceReload
            $soCC = Get-CenmSelectedCC -SessionId $SessionId -RowId $row.Id
            if ($null -ne $expected) {
                if ((Get-CenmCCKey $soCC) -ne $expected.Key) { throw 'So CC khong khop PDF da gui.' }
                Click-CenmNotarizationTab -SessionId $SessionId
                $result = Get-CenmAttachmentVerification -SessionId $SessionId -RowId $row.Id -FilePath $expected.File
                if (@($result.wrongNames).Count -gt 0) {
                    throw "Van con dinh kem sai So CC sau khi xu ly: $($result.wrongNames -join '; ')."
                }
                if (-not $result.ok) { throw 'Chua thay dinh kem dung ten, loai VB va dau hieu file da luu.' }
                $status = 'PASS'
                $detail = 'So CC, ten van ban, loai VB va file da luu khop.'
                $passed++
            }
        } catch {
            if (Test-CenmVerificationConnectionError -Record $_) {
                $attempt++
                $currentPage = -1
                $forceReload = $true
                $retry = $true
                Write-Host "Tam dung kiem tra ho so $($row.Number): loi ket noi, khong danh dau ho so sai."
                try { Resolve-CenmVerificationConnection -SessionId $SessionId -Record $_ }
                catch { $attempt = 3 }
                if ($attempt -ge 3) {
                    $continue = Show-CenmConnectionRetry -Number $row.Number
                    if (-not $continue) {
                        [pscustomobject]@{
                            RowId = $row.Id; Number = $row.Number; SoCC = $soCC
                            File = $(if ($expected) { $expected.File } else { '' })
                            Status = 'BLOCKED'; Detail = 'Kiem tra bi gian doan do ket noi; chua ket luan dung/sai.'
                        } | Export-Csv -LiteralPath $ReportPath -Append -NoTypeInformation -Encoding UTF8
                        throw "Da dung luot kiem tra theo yeu cau. Dong chua kiem tra khong phai FAIL. Bao cao: $ReportPath"
                    }
                    $attempt = 0
                }
                Start-Sleep -Seconds 2
            } else {
            $status = 'FAIL'
            $detail = $_.Exception.Message
            $failures++
            }
        }
        } while ($retry)
        Write-Host "[KIEM TRA $status] Ho so $($row.Number), So CC $soCC : $detail"
        Write-CenmLog 'VERIFY_ROW' @{ RowId = $row.Id; CC = $soCC; Status = $status; Detail = $detail }
        [pscustomobject]@{
            RowId = $row.Id; Number = $row.Number; SoCC = $soCC
            File = $(if ($expected) { $expected.File } else { '' }); Status = $status; Detail = $detail
        } | Export-Csv -LiteralPath $ReportPath -Append -NoTypeInformation -Encoding UTF8
    }
    Write-Host "Kiem tra xong: $passed dat, $failures loi. Bao cao: $ReportPath"
    if ($failures -gt 0) { throw "Luot kiem tra co $failures loi. Xem bao cao $ReportPath" }
}

function Invoke-CenmSequentialFiles {
    param([Parameter(Mandatory)][string]$SessionId, [Parameter(Mandatory)][string]$Folder, [scriptblock]$OnProgress)
    $files = @(Get-CenmScanFiles -Folder $Folder)
    if ($OnProgress) { & $OnProgress 0 $files.Count 'Đang tìm hồ sơ' }
    $fileIndex = Get-CenmFileIndex -Files $files
    $plan = [Collections.Generic.List[object]]::new()
    $seen = [Collections.Generic.HashSet[string]]::new()
    $page = 1
    do {
        $state = Invoke-CenmReadWithRecovery -SessionId $SessionId -Number "trang $page" -Operation {
            Set-CenmListPage -SessionId $SessionId -Page $page
        }
        if ($state.total -lt 1 -or $state.total -gt 10000) { throw 'So trang danh sach khong hop le.' }
        foreach ($row in $state.rows) {
            if (-not $seen.Add([string]$row.id)) { throw 'Danh sach lap lai ho so khi chuyen trang; da dung truoc khi gui file.' }
            $plan.Add([pscustomobject]@{ Page = $page; Id = [string]$row.id; Number = $row.number })
        }
        $page++
    } while ($page -le $state.total)
    $log = Join-Path $script:CenmReportDirectory ('cenm-upload-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.csv')
    $currentPage = -1
    $uploaded = [Collections.Generic.HashSet[string]]::new()
    $expectedByRow = @{}
    for ($index = 0; $index -lt $plan.Count; $index++) {
        $row = $plan[$index]
        $script:CenmResumeRow = $row
        $script:CenmContext = @{ Stage = 'PROCESS_ROW'; RowId = $row.Id; Number = $row.Number; Folder = $Folder }
        $soCC = Invoke-CenmReadWithRecovery -SessionId $SessionId -Number $row.Number -Operation {
        if ($currentPage -ne $row.Page) {
            $null = Set-CenmListPage -SessionId $SessionId -Page $row.Page
        }
        Select-CenmDossierRow -SessionId $SessionId -RowId $row.Id -ForceReload
        Get-CenmSelectedCC -SessionId $SessionId -RowId $row.Id
        }
        $currentPage = $row.Page
        if ($soCC -notmatch '^\d+$' -or $soCC -match '^0+$') {
            Write-Host "Bo qua ho so $($row.Number): chua co So CC hop le."
            continue
        }
        $key = Get-CenmCCKey $soCC
        if (-not $fileIndex.ContainsKey($key)) {
            Write-Host "Bo qua ho so $($row.Number), So CC $soCC : khong co PDF tuong ung trong thung."
            continue
        }
        if ($uploaded.Contains($key)) { throw "Nhieu dong ho so cung So CC $soCC. Da dung, khong gui lai PDF." }
        $file = $fileIndex[$key]
        $script:CenmContext.CC = $soCC
        $script:CenmContext.File = $file.FullName
        Write-CenmLog 'ROW_MATCHED' @{ CC = $soCC; File = $file.FullName }
        Write-Host "[$($index + 1)/$($plan.Count)] So CC $soCC <- $($file.Name)"
        Invoke-CenmResumableUpload -SessionId $SessionId -Row $row -File $file -ExpectedSoCC $key
        $null = $uploaded.Add($key)
        if ($OnProgress) { & $OnProgress $uploaded.Count $files.Count 'Đang upload' }
        $expectedByRow[$row.Id] = @{ Key = $key; File = $file.FullName }
        [pscustomobject]@{
            Time = (Get-Date -Format 's'); RowId = $row.Id; Number = $row.Number; SoCC = $soCC; File = $file.FullName; Status = 'OK'
        } | Export-Csv -LiteralPath $log -Append -NoTypeInformation -Encoding UTF8
    }
    Write-Host "Da luu $($uploaded.Count)/$($files.Count) PDF khop So CC."
    foreach ($key in $fileIndex.Keys) {
        if (-not $uploaded.Contains($key)) { Write-Host "PDF chua co ho so khop So CC: $($fileIndex[$key].Name)" }
    }
    if ($uploaded.Count -gt 0) { Write-Host "Nhat ky: $log" }
    $report = Join-Path $script:CenmReportDirectory ('cenm-check-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.csv')
    $missingCount = Confirm-CenmBoxComplete -FileIndex $fileIndex -Uploaded $uploaded -ReportPath $report -ReportOnly
    if ($OnProgress) { & $OnProgress $uploaded.Count $files.Count 'Đang kiểm tra' }
    Test-CenmUploadedFiles -SessionId $SessionId -Plan $plan.ToArray() -ExpectedByRow $expectedByRow -ReportPath $report
    if ($missingCount -gt 0) { throw "Con $missingCount PDF chua xu ly. Khong chuyen thung. Xem bao cao: $report" }
    Write-CenmLog 'BOX_COMPLETE' @{ Files = $uploaded.Count; Report = $report }
}
