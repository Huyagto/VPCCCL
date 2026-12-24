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
    param([string]$SessionId, [switch]$AllowEmpty)
    $script = @'
const prefix = 'ctl00_ContentPlaceHolder1_GR_lke';
const grid = document.getElementById(prefix);
if (!grid) throw new Error('Khong tim thay bang GR_lke');
const text = el => el ? el.textContent.replace(/\u00a0/g, ' ').trim() : '';
const rows = [...grid.querySelectorAll('tr[hang]')].map(row => ({
    id: text(row.querySelector('[cot="so_id"]')),
    number: text(row.querySelector('[cot="so_hs"]')),
    notaryNumber: text(row.querySelector('[cot="so_cc" i]')),
    date: text(row.querySelector('[cot="ngay_cc" i], [cot="ngay_hs" i], [cot="ngay" i]'))
})).filter(row => row.id && row.number && Number(row.id) > 0);
const input = document.getElementById(prefix + '_slide_an');
const total = document.getElementById(prefix + '_slide_trang');
if (arguments[0] && !rows.length && (!input || !total || Number(text(total)) === 0)) {
    return {page: 1, total: 0, rows};
}
if (!input) throw new Error('Khong tim thay dieu khien phan trang');
return {
    page: Number(input.value) || 1,
    total: Number(text(total) || 1),
    rows
};
'@
    return Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{ script = $script; args = @([bool]$AllowEmpty) }
}

function Set-CenmListPage {
    param([string]$SessionId, [int]$Page, [switch]$AllowEmpty)
    $script = @'
const input = document.getElementById('ctl00_ContentPlaceHolder1_GR_lke_slide_an');
if (!input) throw new Error('Khong tim thay dieu khien phan trang');
if (Number(input.value) !== arguments[0]) {
    input.value = String(arguments[0]);
    input.dispatchEvent(new Event('change', {bubbles: true}));
}
return Number(input.value);
'@
    $state = Get-CenmListPage -SessionId $SessionId -AllowEmpty:$AllowEmpty
    if($AllowEmpty -and $Page -eq 1 -and $state.total -eq 0 -and -not $state.rows){return $state}
    if($Page -lt 1 -or $Page -gt $state.total){throw "Trang $Page nam ngoai danh sach 1-$($state.total)."}
    while($state.page -ne $Page){
        Assert-CenmNotCancelled
        $nextPage=if($state.page -lt $Page){$state.page+1}else{$state.page-1}
        Write-CenmLog 'PAGE_STEP' @{From=$state.page;To=$nextPage;Target=$Page}
        $null = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{ script = $script; args = @($nextPage) }
        Start-Sleep -Milliseconds 500
        Wait-CenmPageIdle -SessionId $SessionId
        $nextState = Get-CenmListPage -SessionId $SessionId
        if ($Audit -and ($nextState.page -ne $nextPage -or
            (($state.rows.id -join ',') -eq ($nextState.rows.id -join ',')))) {
            throw "CENM_RELOGIN_REQUIRED: Khong xac nhan duoc danh sach trang $nextPage."
        }
        if ($nextState.page -ne $nextPage) { throw "Khong chuyen duoc tu trang $($state.page) sang trang $nextPage." }
        $state=$nextState
    }
    if ($Audit) {
        $null = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{script=@'
const prefix = 'ctl00_ContentPlaceHolder1_GR_lke_slide';
const input = document.getElementById(prefix + '_an');
const label = document.getElementById(prefix + '_hien');
if (label && input && Number(input.value) === arguments[0]) label.textContent = String(arguments[0]);
'@
            args=@($state.page)}
    }
    return $state
}

function Select-CenmDossierRow {
    param([string]$SessionId, [string]$RowId, [switch]$ForceReload, [switch]$UseObservedLoad,
        [ValidateRange(0,60)][int]$WaitSeconds=10)
    $script = @'
const grid = document.getElementById('ctl00_ContentPlaceHolder1_GR_lke');
const row = [...grid.querySelectorAll('tr[hang]')].find(row =>
    (row.querySelector('[cot="so_id"]')?.textContent || '').trim() === arguments[0]);
if (!row) throw new Error('Dong ho so khong con trong trang hien tai');
const cell = row.querySelector('[cot="so_hs"]');
cell.scrollIntoView({block: 'center'});
if (arguments[1]) {
    window.__cenmAuditRowRead = {id: arguments[0], observed: false, completed: false,
        started: window.__cenmActivity?.started, initiallyIdle: window.__cenmActivity?.pending === 0};
    const callback = window.pcchs_hs_P_CHUYEN_HANG_KQ;
    if (typeof callback === 'function' && !callback.__cenmObservedRead) {
        const completed = function(...args) {
            const result = callback.apply(this, args);
            const expected = window.__cenmAuditRowRead;
            if (expected && expected.initiallyIdle && Number.isInteger(expected.started) &&
                window.__cenmActivity.started > expected.started && String(window.b_so_id) === expected.id) {
                expected.observed = true; expected.completed = true;
            }
            return result;
        };
        completed.__cenmObservedRead = true;
        window.pcchs_hs_P_CHUYEN_HANG_KQ = completed;
    }
    const original = window.pcchs_hs_P_CHUYEN_HANG;
    if (typeof original === 'function' && !original.__cenmObservedRead) {
        const wrapped = function(...args) {
            const expected = window.__cenmAuditRowRead;
            const before = window.__cenmActivity?.started;
            let selectedBefore = String(window.b_so_id);
            try {
                if (typeof GridX_Fas_layGtriA === 'function')
                    selectedBefore = String(GridX_Fas_layGtriA('ctl00_ContentPlaceHolder1_GR_lke', 'so_id') || selectedBefore).trim();
            } catch (_) { }
            const result = original.apply(this, args);
            if (expected && (selectedBefore === expected.id || String(window.b_so_id) === expected.id) && Number.isInteger(before) &&
                window.__cenmActivity.started > before) expected.observed = true;
            return result;
        };
        wrapped.__cenmObservedRead = true;
        window.pcchs_hs_P_CHUYEN_HANG = wrapped;
    }
}
return cell;
'@
    $selected=''
    for($attempt=1;$attempt -le 3;$attempt++){
        Assert-CenmNotCancelled
        $cell=Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{script=$script;args=@($RowId,[bool]$UseObservedLoad)}
        $elementId=$cell.'element-6066-11e4-a52e-4f735466cecf'
        if(-not $elementId){throw 'Khong lay duoc o ho so de chon dong.'}
        try { $null=Invoke-WebDriver POST "/session/$SessionId/element/$elementId/click" @{} }
        catch {
            if (-not $Audit -or -not (Test-CenmAuditSigningOverlayError $_)) { throw }
            Write-CenmAuditProgress STATUS 'Cửa sổ ký của CENM đang che danh sách hồ sơ. Đang chờ cửa sổ đóng…'
            if (Wait-CenmAuditSigningOverlay -SessionId $SessionId) { continue }
            throw 'CENM_RELOGIN_REQUIRED: Cửa sổ ký của CENM vẫn đang che danh sách hồ sơ.'
        }
        $observedLoad=$false
        if($UseObservedLoad){
            $observeDeadline=[datetime]::UtcNow.AddMilliseconds(600)
            do {
                Assert-CenmNotCancelled
                $observedLoad=[bool](Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
                    script='const read=window.__cenmAuditRowRead; return !!read && read.id===arguments[0] && read.observed && String(window.b_so_id)===arguments[0];';args=@($RowId)
                })
                if($observedLoad -or [datetime]::UtcNow -ge $observeDeadline){break}
                Start-Sleep -Milliseconds 100
            }while($true)
        }else{Start-Sleep -Milliseconds 600}
        if($observedLoad){Wait-CenmPageIdle -SessionId $SessionId -ConfirmedSigningRefresh}
        else{Wait-CenmPageIdle -SessionId $SessionId}
        if($UseObservedLoad -and -not $observedLoad){
            # Some CENM handlers start the read on a timer. Its completion can
            # arrive after the short initial probe; do not load the same row twice.
            $observedLoad=[bool](Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
                script='const read=window.__cenmAuditRowRead; return !!read && read.id===arguments[0] && read.observed && String(window.b_so_id)===arguments[0];';args=@($RowId)
            })
        }
        if(($ForceReload -and -not $observedLoad) -or $attempt -gt 1){
            $null=Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
                script='if(window.b_choAct) clearTimeout(window.b_choAct); pcchs_hs_P_CHUYEN_HANG(0); return true;';args=@()
            }
            Start-Sleep -Milliseconds 300
            Wait-CenmPageIdle -SessionId $SessionId
        }
        $deadline=(Get-Date).AddSeconds($WaitSeconds)
        do{
            Assert-CenmNotCancelled
            $selected=Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
                script='return typeof b_so_id !== "undefined" ? String(b_so_id) : "";';args=@()
            }
            if($selected -eq $RowId){if($UseObservedLoad){return $observedLoad};return}
            Start-Sleep -Milliseconds 500
        }while((Get-Date) -lt $deadline)
        Write-CenmLog 'DOSSIER_SELECTION_RETRY' @{Expected=$RowId;Actual=$selected;Attempt=$attempt}
    }
    throw "CENM_RELOGIN_REQUIRED: Ho so chua tai dung dong ID $RowId; ID hien tai: $selected. Khong gui file; can khoi phuc dung ho so."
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
    Assert-CenmNotCancelled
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
    Assert-CenmNotCancelled
    Write-CenmLog 'UPLOAD_SENT' @{ File = $FilePath; RowId = $RowId; CC = $ExpectedSoCC }
    $script:CenmMutationPending=$true
    try {
        $null = Invoke-WebDriver POST "/session/$SessionId/element/$inputId/value" @{ text = $FilePath }
    } catch {
        Write-CenmLog 'UPLOAD_SEND_ERROR' @{ Error = (Get-CenmErrorText $_) }
        if (Test-CenmMissingConnection -Record $_) { throw }
        if (-not (Test-CenmVerificationConnectionError -Record $_)) { throw }
    }
    $mutationResult=Wait-CenmMutationResult -SessionId $SessionId -Kind upload -Number $ExpectedSoCC -WaitSeconds $WaitSeconds
    Invoke-CenmReadWithRecovery -SessionId $SessionId -Number $ExpectedSoCC -Operation {
        Wait-CenmPageIdle -SessionId $SessionId
    }
    return $mutationResult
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
const base = arguments[1];
const name = record => (record.ten || '').trim().replace(/\.pdf$/i, '');
const saved = record => record.loai === 'VB' &&
    !!(record.id_file || record.goc || record.duongdan || /^x$/i.test(record.trangthai || ''));
const matches = records.filter(record => name(record) === base);
// CENM splits a long VB into base_1, base_2, ... . Match the entire
// original name so another CC, year or document type cannot satisfy it.
const parts = new Map();
for (const record of records) {
    const value = name(record);
    if (!value.startsWith(base + '_')) continue;
    const suffix = value.slice(base.length + 1);
    if (!/^[1-9]\d*$/.test(suffix)) continue;
    const index = Number(suffix);
    parts.set(index, (parts.get(index) || false) || saved(record));
}
const indexes = [...parts.keys()].sort((a,b) => a-b);
const splitValid = indexes.length >= 2 && indexes.every((index,i) => index === i+1 && parts.get(index));
const valid = matches.some(saved) || splitValid;
const ccInput = document.getElementById('ctl00_ContentPlaceHolder1_so_cc');
const currentCC = ccInput ? ccInput.value.trim().replace(/^0+(?=\d)/, '') : '';
const wrongNames = [...new Set(records.filter(record => {
    const match = (record.ten || '').match(/^\d+-(\d+)-\d{4}-[^.]+(?:\.pdf)?$/i);
    return match && match[1].replace(/^0+(?=\d)/, '') !== currentCC;
}).map(record => record.ten))];
return {ok: valid, found: matches.length > 0 || indexes.length > 0, wrongNames,
    splitFound: indexes.length > 0, partCount: indexes.length, splitValid};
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
        Assert-CenmNotCancelled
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
            $script:CenmMutationPending=$true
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

function Test-CenmRecoverableConnectionText {
    param([string]$Text)
    if ([string]::IsNullOrWhiteSpace($Text)) { return $false }
    $plain = (($Text.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '') -replace '[đĐ]', 'd').ToLowerInvariant()
    return ($plain -match 'chua khai bao ket noi|loi duong truyen|chua dang nhap|vui long dang nhap|dang nhap lai|phien dang nhap.{0,30}(het han|khong hop le)|het phien|not logged in|login required|session expired|CENM_RELOGIN_REQUIRED|CENM_SERVICE_UNAVAILABLE')
}

function Test-CenmVerificationConnectionError {
    param($Record)
    if (Test-CenmMissingConnection -Record $Record) { return $true }
    $raw = [string]$Record.ErrorDetails.Message
    try {
        $value = ($raw | ConvertFrom-Json).value
        if ($value.error -eq 'unexpected alert open') {
            return (Test-CenmRecoverableConnectionText -Text ([string]$value.data.text))
        }
        if ($value.error -in @('timeout', 'script timeout', 'disconnected', 'invalid session id', 'no such window', 'tab crashed')) { return $true }
        if(([string]$value.message) -match '(?i)tab crashed|session deleted because of page crash|chrome not reachable'){return $true}
        # A specific JavaScript/element error is not a connection failure.
        if ($value.error) { return $false }
    } catch { }
    return ((Test-CenmRecoverableConnectionText -Text ([string]$Record.Exception.Message)) -or
        ($Record.Exception.Message -match '(?i)\(500\)|timed out|timeout|unable to connect|connection.*(closed|refused|reset)|tab crashed|session deleted because of page crash|chrome not reachable'))
}

function Resolve-CenmVerificationConnection {
    param([string]$SessionId, $Record)
    if ($Audit -and $auditDownloadDirectory -and $Record -and (Test-CenmVerificationConnectionError -Record $Record)) {
        Write-CenmAuditProgress STATUS 'Mất kết nối CENM. Đang mở phiên Chrome mới để tiếp tục tháng đang kiểm tra…'
        Reset-CenmAuditDownloadSession -SessionId $SessionId -Directory $auditDownloadDirectory -SkipLogout
        return
    }
    # Any error classified as a connection failure gets a fresh authenticated
    # tab. Retrying the same broken page is what previously led to Retry/Cancel.
    $relogin = $Record -and (Test-CenmVerificationConnectionError -Record $Record)
    try {
        $alert = Invoke-WebDriver GET "/session/$SessionId/alert/text"
        if (-not (Test-CenmRecoverableConnectionText -Text $alert)) { throw "Trang dang co thong bao can kiem tra: $alert" }
        $relogin = $true
        $null = Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}
    } catch {
        if ($_.ErrorDetails.Message -match 'no such alert') { }
        elseif(Test-CenmVerificationConnectionError -Record $_){$relogin=$true}
        else{throw}
    }
    if ($relogin) { Restart-CenmConnection -SessionId $SessionId }
}

function Test-CenmMissingConnection {
    param($Record)
    $text = ([string]$Record.Exception.Message) + ' ' + ([string]$Record.ErrorDetails.Message)
    try { $text += ' ' + (($Record.ErrorDetails.Message | ConvertFrom-Json).value.data.text) } catch { }
    return (Test-CenmRecoverableConnectionText -Text $text)
}

function Select-CenmLiveWindow {
    param([string]$SessionId)
    $handles = @(Invoke-WebDriver GET "/session/$SessionId/window/handles")
    if ($handles.Count -eq 0) { throw 'Chrome khong con cua so hoat dong. Hay mo lai phien xu ly.' }
    try {
        $current = Invoke-WebDriver GET "/session/$SessionId/window"
        if ($current -in $handles) { return }
    } catch {
        if ($_.ErrorDetails.Message -notmatch 'no such window') { throw }
    }
    foreach ($handle in $handles) {
        try {
            $null = Invoke-WebDriver POST "/session/$SessionId/window" @{handle=$handle}
            Write-CenmLog 'RECOVERY_LIVE_WINDOW_SELECTED' @{}
            return
        } catch {
            if ($_.ErrorDetails.Message -notmatch 'no such window') { throw }
        }
    }
    throw 'Chrome khong con cua so hoat dong. Hay mo lai phien xu ly.'
}

function Reset-CenmBrokenPage {
    param([string]$SessionId,[int]$MaxAttempts=12)
    # A CENM page with a failed token can recreate "Lỗi đường truyền" as soon
    # as OK is pressed. Accept the notice and navigate away in one bounded loop
    # so the page's timers can no longer reopen it.
    for($attempt=1;$attempt -le $MaxAttempts;$attempt++){
        Assert-CenmNotCancelled
        Select-CenmLiveWindow -SessionId $SessionId
        try{
            $notice=Invoke-WebDriver GET "/session/$SessionId/alert/text"
            if(-not (Test-CenmRecoverableConnectionText -Text $notice)){
                throw "Trang dang co thong bao can kiem tra: $notice"
            }
            $null=Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}
            Write-CenmLog 'RELOGIN_CONNECTION_NOTICE_CLOSED' @{Attempt=$attempt;Message=$notice}
        }catch{
            if($_.ErrorDetails.Message -match 'no such alert'){}
            elseif(Test-CenmVerificationConnectionError -Record $_){
                try{$null=Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}}catch{}
                Write-CenmLog 'RELOGIN_NOTICE_RACE' @{Attempt=$attempt;Error=(Get-CenmErrorText $_)}
            }else{throw}
        }
        try{
            $null=Invoke-WebDriver POST "/session/$SessionId/url" @{url='about:blank'}
            Write-CenmLog 'RELOGIN_BROKEN_PAGE_STOPPED' @{Attempt=$attempt}
            return
        }catch{
            if(-not (Test-CenmVerificationConnectionError -Record $_)){throw}
            Write-CenmLog 'RELOGIN_PAGE_STOP_RETRY' @{Attempt=$attempt;Error=(Get-CenmErrorText $_)}
            try{$null=Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}}catch{}
        }
        Start-Sleep -Milliseconds 100
    }
    throw "Khong dong duoc popup loi duong truyen sau $MaxAttempts lan. Da dung phien an toan de khong lam treo ung dung."
}

function Reload-CenmConnectionPage {
    param([string]$SessionId)
    for ($attempt=1; $attempt -le 3; $attempt++) {
        Assert-CenmNotCancelled
        try {
            Select-CenmLiveWindow -SessionId $SessionId
            try {
                $notice=Invoke-WebDriver GET "/session/$SessionId/alert/text"
                if (-not (Test-CenmRecoverableConnectionText $notice)) { throw "Trang dang co thong bao can kiem tra: $notice" }
                Write-CenmLog 'CONNECTION_ALERT_DETECTED' @{Message=$notice;Stage='RELOAD'}
                $null=Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}
            } catch { if ($_.ErrorDetails.Message -notmatch 'no such alert') { throw } }
            $null=Invoke-WebDriver POST "/session/$SessionId/refresh" @{}
            Write-CenmLog 'CONNECTION_PAGE_RELOADED' @{Attempt=$attempt}
            # Refreshing a dossier popup can close it. Select a surviving window
            # before navigating to login; retain the same browser and cookies.
            Select-CenmLiveWindow -SessionId $SessionId
            return
        } catch {
            if (-not (Test-CenmVerificationConnectionError $_)) { throw }
            Write-CenmLog 'CONNECTION_RELOAD_RETRY' @{Attempt=$attempt;Error=(Get-CenmErrorText $_)}
            Start-Sleep -Milliseconds 500
        }
    }
    throw 'CENM_RELOGIN_REQUIRED: Khong reload duoc trang CENM sau 3 lan.'
}

function Restart-CenmConnection {
    param([string]$SessionId)
    Write-CenmLog 'RELOGIN_STARTED'
    Set-CenmClientStatus 'Đã phát hiện lỗi kết nối CENM. Đang reload trang rồi đăng nhập lại...' $script:CenmActiveBoxIndex
    try{Reload-CenmConnectionPage -SessionId $SessionId}
    catch{
        if($Audit -or -not (Test-CenmVerificationConnectionError $_)){throw}
        Write-CenmLog 'SCAN_OWNED_CHROME_RECREATED' @{Error=(Get-CenmErrorText $_)}
        Close-CenmOwnedChrome
        New-CenmOwnedChrome
    }
    Open-CenmAuthenticatedPage -SessionId $SessionId
    if ($script:CenmResumeBox) {
        $box = $script:CenmResumeBox
        $dateFrom=if($script:CenmResumeRow -and $script:CenmResumeRow.DateFrom){$script:CenmResumeRow.DateFrom}elseif($script:CenmResumeDateFrom){$script:CenmResumeDateFrom}else{$box.NgayBatDau}
        $dateTo=if($script:CenmResumeRow -and $script:CenmResumeRow.DateTo){$script:CenmResumeRow.DateTo}elseif($script:CenmResumeDateTo){$script:CenmResumeDateTo}else{$box.NgayKetThuc}
        Write-CenmLog 'RELOGIN_RESTORE_POSITION' @{DateFrom=$dateFrom;DateTo=$dateTo;RowId=$script:CenmResumeRow.Id;Page=$script:CenmResumeRow.Page}
        Set-CenmDateRange -SessionId $SessionId -NgayBatDau $dateFrom -NgayKetThuc $dateTo -ScanFolder $box.Path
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
            Assert-CenmNotCancelled
            # Always inspect server data before sending. This prevents the normal
            # (non-reconnect) path from opening CENM's overwrite-file warning.
            $check = Get-CenmAttachmentVerification -SessionId $SessionId -RowId $Row.Id -FilePath $File.FullName
            if ($check.ok -and @($check.wrongNames).Count -eq 0) {
                $script:CenmMutationPending=$false
                $event=if($reconnected){'UPLOAD_RECOVERED'}else{'UPLOAD_SKIPPED_EXISTING'}
                Write-CenmLog $event @{ RowId = $Row.Id; File = $File.FullName }
                return
            }
            if($check.splitFound){
                Write-CenmLog 'UPLOAD_BLOCKED_EXISTING_PARTS' @{RowId=$Row.Id;File=$File.FullName;Parts=$check.partCount}
                throw 'CENM da co cac phan _1, _2... cua PDF nay nhung chua xac minh du bo phan da luu. Khong upload lai de tranh tao trung; hay kiem tra tep dinh kem.'
            }
            if($check.found -or @($check.wrongNames).Count -gt 0){
                Write-CenmLog 'UPLOAD_BLOCKED_EXISTING_ATTACHMENT' @{RowId=$Row.Id;File=$File.FullName;WrongNames=@($check.wrongNames)}
                throw 'Ho so da co tep dinh kem nhung chua xac nhan dung PDF. Khong xoa, khong ghi de va khong upload lai; hay kiem tra tep tren CENM.'
            }
            Set-CenmAttachmentName -SessionId $SessionId -RowId $Row.Id -FilePath $File.FullName
            $sendResult=Send-CenmDossierFile -SessionId $SessionId -RowId $Row.Id -FilePath $File.FullName -ExpectedSoCC $ExpectedSoCC
            if($sendResult.DuplicateDeclined){
                $check=Get-CenmAttachmentVerification -SessionId $SessionId -RowId $Row.Id -FilePath $File.FullName
                if($check.ok -and @($check.wrongNames).Count -eq 0){
                    Write-CenmLog 'UPLOAD_DUPLICATE_VERIFIED' @{ RowId=$Row.Id;File=$File.FullName }
                    return
                }
                throw 'CENM báo file đã tồn tại. Đã chọn Không đồng ý để không ghi đè, nhưng chưa xác minh được file đúng trên hồ sơ; chương trình dừng an toàn.'
            }
            return
        } catch {
            if (-not (Test-CenmMissingConnection -Record $_) -or $attempt -ge 3) { throw }
            Resolve-CenmVerificationConnection -SessionId $SessionId -Record $_
            $reconnected = $true
        }
    }
    } finally { $script:CenmUploadInProgress = $previousUploadState }
}

function Confirm-CenmSavedDossierFile {
    param([string]$SessionId,$Row,[string]$FilePath,[string]$ExpectedSoCC)
    Invoke-CenmReadWithRecovery -SessionId $SessionId -Number $Row.Number -Operation {
        for($read=0;$read -lt 2;$read++){
            if($read -gt 0){
                Select-CenmDossierRow -SessionId $SessionId -RowId $Row.Id -ForceReload
                Click-CenmNotarizationTab -SessionId $SessionId
            }
            try{
                $cc=Get-CenmSelectedCC -SessionId $SessionId -RowId $Row.Id
                if((Get-CenmCCKey $cc) -ne $ExpectedSoCC){
                    if($read -eq 0){continue}
                    throw 'So CC khong khop PDF vua xu ly; chua xac nhan file.'
                }
                $check=Get-CenmAttachmentVerification -SessionId $SessionId -RowId $Row.Id -FilePath $FilePath
            }catch{
                # The upload callback can still be reloading the same dossier.
                if($read -eq 0 -and (Get-CenmErrorText $_) -match 'Ho so dang chon da thay doi'){continue}
                throw
            }
            if($check.ok -and @($check.wrongNames).Count -eq 0){
                Write-CenmLog 'UPLOAD_VERIFIED_IMMEDIATELY' @{RowId=$Row.Id;CC=$ExpectedSoCC;File=$FilePath;Parts=$check.partCount}
                return
            }
        }
        throw 'Chua xac minh duoc file vua xu ly sau khi tai lai ho so. Khong tu upload lai; hay kiem tra tep dinh kem.'
    }
}

function Test-CenmUploadedFiles {
    param([string]$SessionId, [object[]]$Plan, [hashtable]$ExpectedByRow, [string]$ReportPath)
    Write-Host 'BAT DAU LUOT 2: kiem tra lai tung ho so, khong upload lai.'
    $currentPage = -1
    $currentDateKey = ''
    $failures = 0
    $passed = 0
    foreach ($row in $Plan) {
        Assert-CenmNotCancelled
        $script:CenmResumeRow = $row
        $script:CenmContext = @{ Stage = 'VERIFY_ROW'; RowId = $row.Id; Number = $row.Number }
        $status = 'SKIP'
        $detail = 'Khong co PDF duoc tai cho dong nay trong luot 1.'
        $soCC = ''
        $lookupKey=if($row.LookupKey){$row.LookupKey}else{[string]$row.Id}
        $expected = $ExpectedByRow[$lookupKey]
        $attempt = 0
        $forceReload = $true
        if($null -eq $expected){continue}
        do {
        Assert-CenmNotCancelled
        $retry = $false
        try {
            $rowDateKey=if($row.DateFrom -and $row.DateTo){$row.DateFrom+'|'+$row.DateTo}else{''}
            if($rowDateKey -and $rowDateKey -ne $currentDateKey){
                Set-CenmDateRange -SessionId $SessionId -NgayBatDau $row.DateFrom -NgayKetThuc $row.DateTo -ScanFolder $row.Folder
                Set-CenmAllUsers -SessionId $SessionId
                Click-CenmNotarizationTab -SessionId $SessionId
                $currentDateKey=$rowDateKey;$currentPage=-1
            }
            $null = Set-CenmListPage -SessionId $SessionId -Page $row.Page
            $currentPage = $row.Page
            Select-CenmDossierRow -SessionId $SessionId -RowId $row.Id -ForceReload:$forceReload
            $soCC = Get-CenmSelectedCC -SessionId $SessionId -RowId $row.Id
            if ($null -ne $expected) {
                if ((Get-CenmCCKey $soCC) -ne $expected.Key) { throw 'So CC khong khop PDF da gui.' }
                Click-CenmNotarizationTab -SessionId $SessionId
                $result = Get-CenmAttachmentVerification -SessionId $SessionId -RowId $row.Id -FilePath $expected.File
                if(-not $result.ok -and @($result.wrongNames).Count -eq 0){
                    # A list/date change can leave stale attachment data. Read the
                    # saved dossier once more without resending its PDF.
                    Write-CenmLog 'VERIFY_ATTACHMENT_REFRESH' @{RowId=$row.Id;DateFrom=$row.DateFrom;DateTo=$row.DateTo}
                    Select-CenmDossierRow -SessionId $SessionId -RowId $row.Id -ForceReload
                    Click-CenmNotarizationTab -SessionId $SessionId
                    $result=Get-CenmAttachmentVerification -SessionId $SessionId -RowId $row.Id -FilePath $expected.File
                }
                if (@($result.wrongNames).Count -gt 0) {
                    throw "Van con dinh kem sai So CC sau khi xu ly: $($result.wrongNames -join '; ')."
                }
                if (-not $result.ok) { throw 'Chua thay dinh kem dung ten, loai VB va dau hieu file da luu.' }
                $status = 'PASS'
                $detail = 'So CC, ten van ban, loai VB va file da luu khop.'
                $passed++
            }
        } catch {
            if(Test-CenmCancelledRecord $_){throw}
            if (Test-CenmVerificationConnectionError -Record $_) {
                $attempt++
                $currentPage = -1
                $currentDateKey = ''
                $forceReload = $true
                $retry = $true
                Write-Host "Tam dung kiem tra ho so $($row.Number): loi ket noi, khong danh dau ho so sai."
                if($attempt -ge 3){throw}
                try { Resolve-CenmVerificationConnection -SessionId $SessionId -Record $_ }
                catch { Write-CenmLog 'VERIFY_RECOVERY_FAILED' @{Attempt=$attempt;RowId=$row.Id;Error=(Get-CenmErrorText $_)};throw }
                $delay=if($attempt -lt 6){[Math]::Min(10,2*$attempt)}else{30}
                for($waited=0;$waited -lt $delay;$waited++){
                    Assert-CenmNotCancelled
                    Start-Sleep -Seconds 1
                }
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
    param([Parameter(Mandatory)][string]$SessionId, [Parameter(Mandatory)][string]$Folder,
        [string]$NgayBatDau, [string]$NgayKetThuc, [scriptblock]$OnProgress)
    . (Join-Path $PSScriptRoot 'cenm_scan_state.ps1')
    $files = @(Get-CenmScanFiles -Folder $Folder)
    $resumeStore=Open-CenmScanProgress -Folder $Folder -Files $files
    if ($OnProgress) { & $OnProgress 0 $files.Count 'Đang tìm hồ sơ' }
    $fileIndex = Get-CenmFileIndex -Files $files
    $seen = [Collections.Generic.HashSet[string]]::new()
    $log = Join-Path $script:CenmReportDirectory ('cenm-upload-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.csv')
    $report = Join-Path $script:CenmReportDirectory ('cenm-check-' + (Get-Date -Format 'yyyyMMdd-HHmmss') + '.csv')
    $uploaded = [Collections.Generic.HashSet[string]]::new()
    foreach($savedRow in $resumeStore.Rows.Values){if($fileIndex.ContainsKey([string]$savedRow.CC)){$null=$uploaded.Add([string]$savedRow.CC)}}
    if($uploaded.Count -and $OnProgress){& $OnProgress $uploaded.Count $files.Count 'Tiếp tục tiến độ đã lưu'}
    $passes=[Collections.Generic.List[object]]::new()
    $hasDates=(-not [string]::IsNullOrWhiteSpace($NgayBatDau)) -and (-not [string]::IsNullOrWhiteSpace($NgayKetThuc))
    if($hasDates){
        foreach($datePass in @(Get-CenmSearchDatePasses -NgayBatDau $NgayBatDau -NgayKetThuc $NgayKetThuc)){$passes.Add($datePass)}
    }else{$passes.Add([pscustomobject]@{DateFrom='';DateTo='';Fallback=$false})}
    foreach($pass in $passes){
        if($pass.Fallback -and $uploaded.Count -ge $files.Count){break}
        Assert-CenmNotCancelled
        if($pass.DateFrom){
            $script:CenmResumeRow=$null
            $phase=if(-not $pass.Fallback){'Đang tìm hồ sơ'}elseif($pass.Direction -eq 'PREVIOUS'){'Đang dò các ngày trước đó'}else{'Đang dò ngày kế tiếp'}
            if($OnProgress){& $OnProgress $uploaded.Count $files.Count $phase}
            Invoke-CenmReadWithRecovery -SessionId $SessionId -Number ($pass.DateFrom+' - '+$pass.DateTo) -Operation {
                Set-CenmDateRange -SessionId $SessionId -NgayBatDau $pass.DateFrom -NgayKetThuc $pass.DateTo -ScanFolder $Folder
                Set-CenmAllUsers -SessionId $SessionId
                Click-CenmNotarizationTab -SessionId $SessionId
            }
            if($pass.Fallback){
                Write-Host "Con $($files.Count-$uploaded.Count) PDF chua khop. $phase : $($pass.DateFrom) - $($pass.DateTo)."
                Write-CenmLog ($pass.Direction+'_DAY_SEARCH_STARTED') @{Date=$pass.DateFrom;DateTo=$pass.DateTo;Missing=($files.Count-$uploaded.Count)}
            }
        }
        $passPlan=[Collections.Generic.List[object]]::new();$passSeen=[Collections.Generic.HashSet[string]]::new();$page=1
        do{
            Assert-CenmNotCancelled
            $state=Invoke-CenmReadWithRecovery -SessionId $SessionId -Number "trang $page" -Operation {Set-CenmListPage -SessionId $SessionId -Page $page}
            if($state.total -lt 1 -or $state.total -gt 10000){throw 'So trang danh sach khong hop le.'}
            foreach($item in $state.rows){
                $id=[string]$item.id
                if(-not $passSeen.Add($id)){throw 'Danh sach lap lai ho so khi chuyen trang; da dung truoc khi gui file.'}
                if(-not $seen.Add($id)){continue}
                $dateKey=if($pass.DateFrom){$pass.DateFrom+'|'+$pass.DateTo}else{'current'}
                $row=[pscustomobject]@{Page=$page;Id=$id;Number=$item.number;DateFrom=$pass.DateFrom;DateTo=$pass.DateTo;Folder=$Folder;LookupKey=($dateKey+'|'+$id)}
                $passPlan.Add($row)
            }
            $page++
        }while($page -le $state.total)
        $currentPage=-1
        for ($index = 0; $index -lt $passPlan.Count; $index++) {
        Assert-CenmNotCancelled
        if($pass.Fallback -and $uploaded.Count -ge $files.Count){break}
        $row = $passPlan[$index]
        if($resumeStore.Rows.ContainsKey([string]$row.LookupKey)){continue}
        $rowLock=$null
        try{
        $rowLock=Enter-CenmUploadRowLock -RowId $row.Id
        $script:CenmResumeRow = $row
        $script:CenmContext = @{ Stage = 'PROCESS_ROW'; RowId = $row.Id; Number = $row.Number; Folder = $Folder }
        $soCC = Invoke-CenmReadWithRecovery -SessionId $SessionId -Number $row.Number -Operation {
        $null = Set-CenmListPage -SessionId $SessionId -Page $row.Page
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
        if ($uploaded.Contains($key)) {
            Write-CenmLog 'SHARED_CC_DOSSIER' @{CC=$soCC;RowId=$row.Id;File=$fileIndex[$key].FullName}
            Write-Host "Ho so $($row.Number) cung So CC $soCC : dung cung PDF, kiem tra rieng tep da luu tren dong nay."
        }
        $file = $fileIndex[$key]
        $script:CenmContext.CC = $soCC
        $script:CenmContext.File = $file.FullName
        Write-CenmLog 'ROW_MATCHED' @{ CC = $soCC; File = $file.FullName }
        Write-Host "[$($index + 1)/$($passPlan.Count)] So CC $soCC <- $($file.Name)"
        Invoke-CenmResumableUpload -SessionId $SessionId -Row $row -File $file -ExpectedSoCC $key
        try{Confirm-CenmSavedDossierFile -SessionId $SessionId -Row $row -FilePath $file.FullName -ExpectedSoCC $key}
        catch{
            [pscustomobject]@{RowId=$row.Id;Number=$row.Number;SoCC=$soCC;File=$file.FullName;Status='FAIL';Detail=(Get-CenmErrorText $_)} |
                Export-Csv -LiteralPath $report -Append -NoTypeInformation -Encoding UTF8
            throw
        }
        [pscustomobject]@{RowId=$row.Id;Number=$row.Number;SoCC=$soCC;File=$file.FullName;Status='PASS';Detail='Da xac minh ngay sau khi xu ly file.'} |
            Export-Csv -LiteralPath $report -Append -NoTypeInformation -Encoding UTF8
        Save-CenmScanVerifiedRow -Store $resumeStore -Row $row -CC $key
        $null = $uploaded.Add($key)
        if ($OnProgress) { & $OnProgress $uploaded.Count $files.Count 'Đang upload' }
        [pscustomobject]@{
            Time = (Get-Date -Format 's'); RowId = $row.Id; Number = $row.Number; SoCC = $soCC; File = $file.FullName; Status = 'OK'
        } | Export-Csv -LiteralPath $log -Append -NoTypeInformation -Encoding UTF8
        Assert-CenmNotCancelled
        }finally{if($rowLock){$rowLock.Dispose()}}
        }
        if($pass.Fallback){Write-CenmLog ($pass.Direction+'_DAY_SEARCH_FINISHED') @{Date=$pass.DateFrom;DateTo=$pass.DateTo;Uploaded=$uploaded.Count;Total=$files.Count}}
    }
    Write-Host "Da luu $($uploaded.Count)/$($files.Count) PDF khop So CC."
    foreach ($key in $fileIndex.Keys) {
        if (-not $uploaded.Contains($key)) { Write-Host "PDF chua co ho so khop So CC: $($fileIndex[$key].Name)" }
    }
    if ($uploaded.Count -gt 0) { Write-Host "Nhat ky: $log" }
    $missingCount = Confirm-CenmBoxComplete -FileIndex $fileIndex -Uploaded $uploaded -ReportPath $report -ReportOnly
    if ($missingCount -gt 0) { throw "Con $missingCount PDF chua xu ly. Khong chuyen thung. Xem bao cao: $report" }
    Write-CenmLog 'BOX_COMPLETE' @{ Files = $uploaded.Count; Report = $report }
}
