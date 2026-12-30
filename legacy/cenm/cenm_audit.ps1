function Get-CenmAuditAttachments {
    param([string]$SessionId, [string]$RowId)
    $script = @'
if (String(window.b_so_id) !== arguments[0]) throw new Error('Selected dossier changed');
const grid = document.getElementById('ctl00_ContentPlaceHolder1_GR_fi');
if (!grid || !grid.getClientRects().length) throw new Error('Attachment grid unavailable');
const records = [];
if (typeof GridX_Fdt_layA === 'function') {
    const data = GridX_Fdt_layA(grid.id);
    if (data && Array.isArray(data[0]) && Array.isArray(data[1])) {
        records.push(...data[1].map(values => Object.fromEntries(data[0].map((column, index) =>
            [String(column).toLowerCase(), String(values[index] ?? '').trim()]))));
    }
}
for (const row of grid.querySelectorAll('tr[hang]')) {
    const record = {};
    for (const cell of row.querySelectorAll('[cot]')) {
        const input = cell.querySelector('input,select');
        record[cell.getAttribute('cot').toLowerCase()] = (input ? input.value : cell.textContent).trim();
    }
    records.push(record);
}
const saved = records.filter(record =>
    record.id_file || record.goc || record.duongdan || /^x$/i.test(record.trangthai || ''));
const normalize = value => String(value || '').normalize('NFKC').trim().replace(/\s+/g, ' ').toLowerCase();
const nameKey = value => normalize(value).replace(/\.pdf$/, '');
const typeKey = value => ({'văn bản':'vb','hồ sơ':'hs'}[normalize(value)] || normalize(value));
const files = [];
for (const record of saved) {
    const revision = ['goc','duongdan','ngay_cn','ngay_sua','dungluong'].map(key => record[key] || '');
    const file = {name: record.ten || '', type: record.loai || '', id: record.id_file || '', revision};
    const duplicate = files.find(other => nameKey(other.name) === nameKey(file.name) &&
        (!other.type || !file.type || typeKey(other.type) === typeKey(file.type)) &&
        (!other.id || !file.id || other.id === file.id));
    if (!duplicate) files.push(file);
    else {
        if (!duplicate.id) duplicate.id = file.id;
        duplicate.revision = duplicate.revision.map((value, index) => value || revision[index]);
    }
}
// Read TC marks together, without selecting each attachment or touching column X.
const plain = value => normalize(value).normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd');
const headers = [...grid.rows].filter(row => {
    const labels = [...row.cells].map(cell => plain(cell.textContent));
    return labels.filter(label => label === 'x').length === 1 && labels.filter(label => label === 'tc ky').length === 1;
});
if (headers.length === 1 && [...headers[0].cells].every(cell => cell.colSpan === 1)) {
    const tc = [...headers[0].cells].findIndex(cell => plain(cell.textContent) === 'tc ky');
    const candidates = [...grid.querySelectorAll('tr[hang]')].filter(row => row.getClientRects().length && row.cells.length === headers[0].cells.length);
    const field = (row, name) => {
        const cell = [...row.cells].find(cell => normalize(cell.getAttribute('cot')) === name);
        return (cell?.querySelector('input,select')?.value ?? cell?.textContent ?? '').trim();
    };
    for (const row of candidates) {
        const id = field(row, 'id_file'), name = nameKey(field(row, 'ten')), type = typeKey(field(row, 'loai'));
        const matched = files.filter(file => (id && file.id ? id === file.id : name && nameKey(file.name) === name) &&
            (!type || !file.type || typeKey(file.type) === type));
        if (matched.length !== 1) continue;
        // A file must also have exactly one rendered row; duplicate names/IDs stay on the checked path.
        const rowsForFile = candidates.filter(other => {
            const otherId = field(other, 'id_file');
            return id && otherId ? id === otherId : nameKey(field(other, 'ten')) === name;
        });
        if (rowsForFile.length !== 1) continue;
        const cell = row.cells[tc];
        const marks = [cell.querySelector('input:not([type=checkbox])')?.value, cell.textContent,
            ...[...cell.querySelectorAll('img,[aria-label]')].map(el => el.alt || el.title || el.getAttribute('aria-label'))].map(plain).filter(Boolean);
        const signed = !!cell.querySelector('input[type=checkbox]')?.checked || marks.some(mark =>
            /^(x|v|1|true|yes|da ky|da ky so|[✓✔])$/.test(mark) || /^\d{1,2}[/.\-]\d{1,2}[/.\-]\d{4}(?:\s|$)/.test(mark));
        if (signed) matched[0].tcSigned = true;
    }
}
const numberInput=document.getElementById('ctl00_ContentPlaceHolder1_so_cc');
return { files, number:numberInput ? numberInput.value.trim() : null };
'@
    Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{ script = $script; args = @($RowId) }
}

function Get-CenmAuditDataDirectory {
    if (-not [string]::IsNullOrWhiteSpace($env:CENM_AUDIT_DATA_DIR)) { return [IO.Path]::GetFullPath($env:CENM_AUDIT_DATA_DIR) }
    $source = $PSScriptRoot
    $parent = Split-Path $source -Parent
    if ((Split-Path $source -Leaf) -eq 'cenm' -and (Split-Path $parent -Leaf) -eq 'legacy') {
        $source = Split-Path $parent -Parent
    }
    return Join-Path $source 'CENMAudit'
}

function New-CenmAuditReportPath {
    $directory = Join-Path (Get-CenmAuditDataDirectory) 'BaoCao'
    $null = [IO.Directory]::CreateDirectory($directory)
    $name = 'CENMAudit-' + (Get-Date -Format 'yyyyMMdd-HHmmss')
    $path = Join-Path $directory ($name + '.csv')
    for ($suffix = 2; [IO.File]::Exists($path); $suffix++) { $path = Join-Path $directory ($name + '-' + $suffix + '.csv') }
    return $path
}

function Get-CenmAuditAttachmentControl {
    param([string]$SessionId, [string]$RowId, $Attachment,
        [ValidateSet('View','PrepareToken','VerifyTokenMark','TokenState')][string]$Action,[string]$ExpectedNumber,
        [switch]$AllowModelOnly,[switch]$AlertAlreadyChecked)
    $script = @'
const [id, attachment, action, expected, allowModelOnly] = arguments;
if (String(window.b_so_id) !== id) throw new Error('Selected dossier changed');
let signingPopupVisible = false;
if (action === 'TokenState') {
    const popup = document.getElementById('popup_kyso');
    if (popup && popup.getClientRects().length) {
        const style = getComputedStyle(popup);
        signingPopupVisible = style.visibility !== 'hidden' && style.pointerEvents !== 'none';
    }
}
const grid = document.getElementById('ctl00_ContentPlaceHolder1_GR_fi');
if (!grid || typeof GridX_Fas_layGtriA !== 'function') throw new Error('Attachment selection unavailable');
const normalize = value => String(value || '').normalize('NFKC').trim().replace(/\s+/g, ' ').toLowerCase();
const nameKey = value => normalize(value).replace(/\.pdf$/, '');
const typeKey = value => ({'văn bản':'vb','hồ sơ':'hs'}[normalize(value)] || normalize(value));
const field = (row, name) => {
    const cell = [...row.cells].find(cell => normalize(cell.getAttribute('cot')) === name);
    if (name === 'id_file') return (cell?.querySelector('input')?.value ?? cell?.textContent ?? '').trim();
    return (cell?.querySelector('input,select')?.value ?? cell?.textContent ?? '').trim();
};
const rows = [...grid.querySelectorAll('tr[hang]')].filter(row => row.cells.length && row.getClientRects().length);
const matching = rows.filter(row => {
    const fileId = field(row, 'id_file');
    const type = typeKey(field(row, 'loai'));
    if (fileId && attachment.id) return fileId === attachment.id &&
        (!attachment.name || nameKey(field(row, 'ten')) === nameKey(attachment.name)) &&
        (!type || !attachment.type || type === typeKey(attachment.type));
    return attachment.name && nameKey(field(row, 'ten')) === nameKey(attachment.name) &&
        (!type || !attachment.type || type === typeKey(attachment.type));
});
if (!attachment.id && matching.length !== 1) throw new Error('Attachment row unavailable or ambiguous');
const selected = key => String(GridX_Fas_layGtriA(grid.id, key) ?? '').trim();
const identified = action === 'View' ? [] : matching.filter(row => attachment.id && field(row, 'id_file') === attachment.id);
if (action === 'VerifyTokenMark' && !matching.length) return { state:'MARK_PENDING', reason:'The attachment row is still reloading' };
if (action !== 'View' && (identified.length > 1 || (!identified.length && matching.length !== 1)))
    throw new Error('Cannot identify one visible attachment row for signing');
const candidates = action !== 'View' ? (identified.length ? identified : matching) :
    (attachment.id ? [...new Set([...matching, ...rows])] : matching);
const currentFile = () => attachment.id ? selected('id_file') === attachment.id &&
    (!attachment.name || nameKey(selected('ten')) === nameKey(attachment.name)) &&
    (!attachment.type || typeKey(selected('loai')) === typeKey(attachment.type)) :
    nameKey(selected('ten')) === nameKey(attachment.name) &&
    (!attachment.type || typeKey(selected('loai')) === typeKey(attachment.type));
const confirmed = candidates.find(row => {
    if (String(window.b_so_id) !== id) throw new Error('Selected dossier changed');
    if (action !== 'VerifyTokenMark' && !signingPopupVisible &&
        !(action === 'TokenState' && attachment.id && currentFile())) row.cells[0].click();
    if (String(window.b_so_id) !== id) throw new Error('Selected dossier changed');
    return currentFile();
});
if (!confirmed) {
    if (signingPopupVisible) return { state:'SIGNING_PENDING' };
    if (action === 'VerifyTokenMark') return { state:'MARK_PENDING', reason:'GridX has not retained the selected attachment ID' };
    throw new Error('Unable to confirm attachment selection');
}
const controls = () => [...document.querySelectorAll('button,input[type=button],input[type=submit],input[type=image],a,[role=button]')];
if (action !== 'View') {
    const plain = value => normalize(value).normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g,'d');
    const cc = document.getElementById('ctl00_ContentPlaceHolder1_so_cc')?.value.trim();
    if (!attachment.id || cc === undefined ||
        cc.replace(/^0+(?=\d+$)/,'') !== expected.replace(/^0+(?=\d+$)/,''))
        throw new Error('Cannot verify the attachment ID and notary number for signing');
    const headers = [...grid.rows].filter(row => {
        const labels = [...row.cells].map(cell => plain(cell.textContent));
        return labels.filter(label => label === 'x').length === 1 && labels.filter(label => label === 'tc ky').length === 1;
    });
    if (headers.length !== 1) throw new Error('Cannot identify the X and TC ky columns');
    const columns = [...headers[0].cells];
    if (columns.some(cell => cell.colSpan !== 1) || confirmed.cells.length !== columns.length)
        throw new Error('Attachment columns do not align with the header');
    const x = columns.findIndex(cell => plain(cell.textContent) === 'x');
    const tc = columns.findIndex(cell => plain(cell.textContent) === 'tc ky');
    const tcCell = confirmed.cells[tc];
    const tcKey = tcCell.getAttribute('cot');
    const marker = [tcCell.querySelector('input:not([type=checkbox])')?.value, tcCell.textContent, tcKey && selected(tcKey),
        ...[...tcCell.querySelectorAll('img,[aria-label]')].map(el => el.alt || el.title || el.getAttribute('aria-label'))]
        .map(plain).filter(Boolean);
    if (tcCell.querySelector('input[type=checkbox]')?.checked || marker.some(value => /^(x|v|1|true|yes|da ky|da ky so|[✓✔])$/.test(value) ||
        /^\d{1,2}[/.\-]\d{1,2}[/.\-]\d{4}(?:\s|$)/.test(value))) return { state:'SIGNED' };
    if (marker.some(value => !/^(0|false|no|-|chua ky)$/.test(value)) || tcCell.querySelector('img,svg,[role=img]'))
        return { state:'UNKNOWN' };
    if (action === 'TokenState') return { state:signingPopupVisible ? 'SIGNING_PENDING' : 'UNSIGNED' };

    const button = controls().filter(el => el.getClientRects().length && !el.disabled &&
        [el.value, el.textContent, el.title, el.alt, el.getAttribute('aria-label')].some(label =>
            plain(label).replace(/[\s.]/g,'') === 'ksotoken(tc)'));
    if (button.length !== 1) throw new Error('Cannot identify K.so Token(TC)');
    const flag = value => {
        const state = plain(value);
        if (/^(x|1|true|yes|checked|selected|da chon|[✓✔])$/.test(state)) return true;
        if (/^(|0|false|no|-|unchecked|unselected|chua chon)$/.test(state)) return false;
        return null;
    };
    const markState = cell => {
        const checkbox = cell.querySelector('input[type=checkbox]');
        if (checkbox) return checkbox.checked;
        const aria = (cell.matches('[aria-checked]') ? cell : cell.querySelector('[aria-checked]'))?.getAttribute('aria-checked');
        if (aria === 'true' || aria === 'false') return aria === 'true';
        const editor = cell.querySelector('input:not([type=hidden]),select');
        if (editor) return flag(editor.value);
        const icon = cell.querySelector('img,svg,[role=img]');
        const text = cell.textContent.trim();
        if (text || !icon) return flag(text);
        const label = icon.getAttribute('aria-label') || icon.getAttribute('alt') || icon.getAttribute('title');
        return label ? flag(label) : null;
    };
    const target = confirmed.cells[x];
    const renderedRows = [...grid.querySelectorAll('tr[hang]')].filter(row => row !== headers[0]);
    if (renderedRows.some(row => row.cells.length !== columns.length && (field(row, 'ten') || field(row, 'id_file'))))
        throw new Error('Cannot verify column X for every attachment row');
    const dataRows = renderedRows.filter(row => row.cells.length === columns.length);
    const otherMarks = dataRows.filter(row => row !== confirmed).map(row => markState(row.cells[x]));
    if (otherMarks.includes(true)) throw new Error('Another attachment is already marked in column X');

    const xKey = target.getAttribute('cot') || columns[x].getAttribute('cot');
    let modelTarget = null;
    let modelComplete = false;
    if (xKey && typeof GridX_Fdt_layA === 'function') {
        const data = GridX_Fdt_layA(grid.id);
        if (data && Array.isArray(data[0]) && Array.isArray(data[1])) {
            const keys = data[0].map(plain);
            const flagIndex = keys.indexOf(plain(xKey));
            const idIndex = keys.indexOf('id_file');
            const nameIndex = keys.indexOf('ten');
            if (flagIndex >= 0 && idIndex >= 0) {
                const entries = data[1].map(values => ({
                    id:String(values[idIndex] ?? '').trim(), name:nameKey(values[nameIndex]),
                    mark:values.length > flagIndex ? flag(values[flagIndex]) : null
                }));
                const matches = entries.filter(entry => entry.id === attachment.id);
                const marked = entries.filter(entry => entry.mark === true);
                if (marked.length > 1 || marked.some(entry => entry.id !== attachment.id))
                    throw new Error('GridX contains a mark for another attachment');
                if (matches.length === 1) {
                    modelTarget = matches[0].mark;
                    modelComplete = entries.every(entry => entry.mark !== null) && dataRows.every(row => {
                        if (row === confirmed) return true;
                        const rowId = field(row, 'id_file');
                        const name = nameKey(field(row, 'ten'));
                        return rowId ? entries.some(entry => entry.id === rowId) :
                            (name ? entries.some(entry => entry.name === name) : markState(row.cells[x]) === false);
                    });
                }
            }
        }
    }
    if (otherMarks.includes(null) && !modelComplete)
        throw new Error('Cannot read column X for another attachment');
    const domTarget = markState(target);
    if ((domTarget === true && modelTarget !== false) || (allowModelOnly && modelTarget === true && modelComplete))
        return { state:'PREPARED', button:button[0] };
    if (action === 'VerifyTokenMark') {
        const reason = domTarget === true ? 'GridX has not confirmed the mark in column X' : 'Column X is still unchecked or unavailable';
        return { state:'MARK_PENDING', reason };
    }
    if (modelTarget === true || domTarget === true || (domTarget === null && modelTarget !== false))
        throw new Error('The initial mark in column X is ambiguous');
    const toggle = target.querySelector('input[type=checkbox],[role=checkbox],button,[onclick],[onmousedown]') || target;
    if (toggle.disabled || toggle.getAttribute('aria-disabled') === 'true')
        throw new Error('Column X is disabled for this attachment');
    return { state:'NEED_MARK', toggle, modelWasClear:modelTarget === false && modelComplete };
}
const buttons = controls()
    .filter(el => el.getClientRects().length && !el.disabled &&
        [el.value, el.textContent, el.title, el.alt, el.getAttribute('aria-label')].some(label => normalize(label) === 'xem file'));
if (buttons.length !== 1) throw new Error('Unable to identify the Xem File button');
return buttons[0];
'@
    Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{ script = $script; args = @($RowId, $Attachment, $Action, $ExpectedNumber, [bool]$AllowModelOnly) } -SkipAlertPreflight:$AlertAlreadyChecked
}

function Test-CenmAuditSigningOverlayError($Record) {
    $text = ([string]$Record.Exception.Message) + ' ' + ([string]$Record.ErrorDetails.Message)
    return $text -match 'element click intercepted' -and $text -match '\bpopup_kyso\b'
}

function Wait-CenmAuditSigningOverlay {
    param([string]$SessionId,[int]$WaitSeconds=5)
    $script = @'
const popup = document.getElementById('popup_kyso');
if (!popup || !popup.getClientRects().length) return false;
const style = getComputedStyle(popup);
return style.visibility !== 'hidden' && style.pointerEvents !== 'none';
'@
    $deadline = [datetime]::UtcNow.AddSeconds($WaitSeconds)
    do {
        Assert-CenmNotCancelled
        $blocked = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{script=$script;args=@()}
        if (-not $blocked) { return $true }
        if ([datetime]::UtcNow -ge $deadline) { return $false }
        Start-Sleep -Milliseconds 250
    } while ($true)
}

function Test-CenmAuditSigningSuccessNotice([string]$Text) {
    $pattern = '^(da )?ky( so)?( tep| file| van ban)? thanh cong[.!]?$'
    $plain = $Text.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}','' -replace '[đĐ]','d'
    if ($plain.Trim() -match $pattern) { return $true }
    if ($Text -notmatch '[\u00c2\u00c3\u00e1]') { return $false }
    try {
        $legacy = [Text.Encoding]::GetEncoding(1252,[Text.EncoderFallback]::ExceptionFallback,[Text.DecoderFallback]::ExceptionFallback)
        $decoded = [Text.UTF8Encoding]::new($false,$true).GetString($legacy.GetBytes($Text))
        $plain = $decoded.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}','' -replace '[đĐ]','d'
        return $plain.Trim() -match $pattern
    } catch [ArgumentException] { return $false }
}

function Test-CenmAuditTokenPermissionNotice([string]$Text) {
    $plain = $Text.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '' -replace '[đĐ]', 'd'
    return $plain -match '(?:^|\b)Serial Token dang cam khong duoc phan quyen hoac khong dung vai tro'
}
function Test-CenmAuditTokenUnavailableNotice([string]$Text) {
    $plain = $Text.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '' -replace '[đĐ]', 'd'
    return $plain -match '(?:^|\b)Khong doc duoc serial Token\.'
}

function Close-CenmAuditSigningSuccessNotice {
    param([string]$SessionId,[string]$Text,[switch]$IgnoreAttempt)
    if (-not (Test-CenmAuditSigningSuccessNotice $Text)) { return $false }
    if (-not $IgnoreAttempt -and $script:CenmAuditSignAttempt) { $script:CenmAuditSignAttempt.SuccessObserved = $true }
    try { $null = Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{} }
    catch { if ($_.ErrorDetails.Message -notmatch 'no such alert') { throw } }
    return $true
}

function ConvertTo-CenmAuditCell([string]$Value) {
    if ($Value -match '^[\s\x00-\x1f]*[=+@-]' -or $Value -match '^[\t\r\n]') { return "'$Value" }
    return $Value
}

function Write-CenmAuditProgress {
    param([ValidateSet('STATUS','EVENT','ERROR','BROWSER','ATTENTION','METER','INCOMPLETE')][string]$Kind,[string]$Message)
    if ([Console]::IsOutputRedirected) {
        Write-Host ("CENMAUDIT|$Kind|" + ($Message -replace '[\r\n]+',' '))
    } else {
        if ($Kind -in 'ERROR','INCOMPLETE') { Write-Host $Message -ForegroundColor Red }
        else { Write-Host $Message }
    }
}

function Set-CenmAuditPeriod {
    param([string]$SessionId,[string]$DateFrom,[string]$DateTo,[int]$Page=1)
    Set-CenmDateRange -SessionId $SessionId -NgayBatDau $DateFrom -NgayKetThuc $DateTo
    Set-CenmAllUsers -SessionId $SessionId
    Set-CenmListPage -SessionId $SessionId -Page $Page -AllowEmpty
}

function Write-CenmAuditRecord {
    param($Writer,$Result)
    $csv = $Result | ConvertTo-Csv -NoTypeInformation
    $Writer.WriteLine($csv[1])
}

function ConvertTo-CenmAuditExactDate {
    param([string]$Value)
    $day=[datetime]::MinValue
    if(-not [datetime]::TryParseExact($Value,'yyyy-MM-dd',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$day)){throw 'Ngày ký không hợp lệ; yêu cầu định dạng yyyy-MM-dd.'}
    return $day
}

function Test-CenmAuditDateWithinRange {
    param([string]$Value,[datetime]$Start,[datetime]$End)
    $valueDate=[datetime]::MinValue
    return [datetime]::TryParseExact($Value,[string[]]@('d/M/yyyy','yyyy-MM-dd'),[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$valueDate) -and $valueDate.Date -ge $Start.Date -and $valueDate.Date -le $End.Date
}

function Get-CenmAuditResult {
    param([int]$Year,[string]$Period,[int]$Page,$Row)
    $date = [datetime]::MinValue
    $hasDate = [datetime]::TryParseExact([string]$Row.date, [string[]]@('d/M/yyyy','yyyy-MM-dd'),
        [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::None, [ref]$date)
    [pscustomobject][ordered]@{
        Year = $Year
        Period = $Period
        Page = if ($Page) { $Page } else { '' }
        DossierId = ConvertTo-CenmAuditCell $Row.id
        DossierNumber = ConvertTo-CenmAuditCell $Row.number
        NotaryNumber = ''
        UploadStatus = 'ERROR'
        ContentStatus = 'NOT_CHECKED'
        SignatureStatus = 'NOT_REQUESTED'
        AttachmentNames = ''
        AttachmentChecks = ''
        Error = ''
        DossierDate = if ($hasDate) { $date.ToString('dd/MM/yyyy', [Globalization.CultureInfo]::InvariantCulture) } else { '' }
    }
}

function Restore-CenmAuditDownloadPosition {
    param([string]$SessionId,[string]$DownloadDirectory,$Position,[int]$Page,$Downloads)
    if (-not $Downloads.NeedsReset) { return }
    Write-CenmAuditProgress EVENT 'Đang mở lại Chrome để tiếp tục sau lỗi mở tệp.'
    Reset-CenmAuditDownloadSession -SessionId $SessionId -Directory $DownloadDirectory
    $Downloads.NeedsReset = $false
    $null = Set-CenmAuditPeriod -SessionId $SessionId -DateFrom $Position.DateFrom -DateTo $Position.DateTo -Page $Page
}

function Lock-CenmAuditCheckCache([string]$Path) {
    $mutex = [Threading.Mutex]::new($false, ('Local\CENMAudit-Cache-' + (Get-CenmAuditCacheKey -Parts @($Path.ToUpperInvariant()))))
    try {
        try { $locked = $mutex.WaitOne(30000) } catch [Threading.AbandonedMutexException] { $locked = $true }
        if (-not $locked) { throw 'Audit cache is busy.' }
        return $mutex
    } catch { $mutex.Dispose(); throw }
}

function Open-CenmAuditCheckCache([string]$Path) {
    $cache = @{ Path = $Path; Records = @{}; Signed = @{}; Hits = 0 }
    if (-not $Path -or -not [IO.File]::Exists($Path)) { return $cache }
    $cacheLock = $null
    try {
        $cacheLock = Lock-CenmAuditCheckCache $Path
        foreach ($line in [IO.File]::ReadLines($Path,[Text.Encoding]::UTF8)) {
            if (-not $line.Trim()) { continue }
            try { $entry = ConvertFrom-Json -InputObject $line -ErrorAction Stop }
            catch { continue }
            if ($entry.Key -notmatch '^[0-9A-F]{64}$') { continue }
            if ($entry.Status -eq 'RESET') { $cache.Records.Remove($entry.Key); continue }
            if ($entry.Status -eq 'RESET_SIGNED') { $cache.Signed.Remove($entry.Key); continue }
            if ($entry.Status -eq 'SIGNED_DOSSIER' -and $entry.Number -match '^\d+$' -and $entry.Names) {
                $cache.Signed[$entry.Key] = $entry
                continue
            }
            if ($entry.Status -in 'MATCH','MISMATCH' -and [string]$entry.Number -match '^\d{1,12}$') {
                $cache.Records[$entry.Key] = $entry
            }
        }
    } catch {
        Write-CenmAuditProgress EVENT 'Chưa đọc được bộ nhớ kiểm tra. Ứng dụng sẽ đọc lại các tệp chưa có kết quả sử dụng được.'
    } finally {
        if ($cacheLock) { $cacheLock.ReleaseMutex(); $cacheLock.Dispose() }
    }
    return $cache
}

function Get-CenmAuditCacheKey([object[]]$Parts) {
    $identity = ConvertTo-Json -InputObject $Parts -Depth 4 -Compress
    $hash = [Security.Cryptography.SHA256]::Create()
    try { [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($identity))).Replace('-','') }
    finally { $hash.Dispose() }
}

function Get-CenmAuditCheckKey {
    param([string]$RowId,$Attachment,[string]$ExpectedNumber)
    if (-not $Attachment.id -or $ExpectedNumber -notmatch '^\d+$') { return }
    Get-CenmAuditCacheKey -Parts @($RowId,$Attachment.id,$Attachment.name,$Attachment.type,@($Attachment.revision),$ExpectedNumber)
}

function Get-CenmAuditSignedDossierKey($Row) {
    if ($Row.id -match '^[1-9][0-9]+$' -and $Row.number) {
        Get-CenmAuditCacheKey -Parts @('signed-dossier-v1',[string]$Row.id,[string]$Row.number)
    }
}

function Write-CenmAuditCacheEntry($Cache,$Entry) {
    if ($Cache.Path) {
        $cacheLock = $null
        try {
            $cacheLock = Lock-CenmAuditCheckCache $Cache.Path
            $null = [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($Cache.Path))
            [IO.File]::AppendAllText($Cache.Path, [Environment]::NewLine + (ConvertTo-Json -InputObject $Entry -Compress), [Text.UTF8Encoding]::new($false))
        } catch {
            $Cache.Path = ''
            Write-CenmAuditProgress EVENT 'Không lưu được bộ nhớ kiểm tra cho các lượt sau.'
        } finally {
            if ($cacheLock) { $cacheLock.ReleaseMutex(); $cacheLock.Dispose() }
        }
    }
}

function Update-CenmAuditSignedDossier {
    param($Cache,$Row,[string]$Number,$Checks)
    if (-not $Cache) { return }
    $key = Get-CenmAuditSignedDossierKey $Row
    if (-not $key) { return }
    $files = @($Checks | Where-Object { $_ })
    if ($Number -match '^\d+$' -and $files.Count -gt 0 -and
        -not @($files | Where-Object { $_.SignatureStatus -notin 'SIGNED','ALREADY_SIGNED' }).Count) {
        $names = @($files.Name)
        $previous = $Cache.Signed[$key]
        if ($previous -and $previous.Number -eq $Number -and ($previous.Names -join [char]0) -eq ($names -join [char]0)) { return }
        $entry = @{Key=$key;Status='SIGNED_DOSSIER';Number=$Number;Names=$names}
        $Cache.Signed[$key] = $entry
    } elseif ($Cache.Signed.ContainsKey($key)) {
        $Cache.Signed.Remove($key)
        $entry = @{Key=$key;Status='RESET_SIGNED'}
    } else { return }
    Write-CenmAuditCacheEntry $Cache $entry
}

function Set-CenmAuditCachedSignedResult {
    param($Result,$Entry,$Totals)
    $Result.NotaryNumber = $Entry.Number
    $Result.UploadStatus = 'UPLOADED'
    $Result.ContentStatus = 'NOT_REQUIRED'
    $Result.SignatureStatus = 'ALREADY_SIGNED'
    $Result.AttachmentNames = ConvertTo-CenmAuditCell ($Entry.Names -join ' | ')
    $checks = @(foreach ($name in $Entry.Names) {
        [ordered]@{ Name=$name; Status='NOT_REQUIRED'; Numbers=@(); SignatureStatus='ALREADY_SIGNED'; Error=''; Source='SIGNED_CACHE' }
    })
    $Result.AttachmentChecks = ConvertTo-Json -InputObject $checks -Compress
    $Totals.AlreadySigned += $checks.Count
    $Totals.SignedDossierSkips++
}

function Save-CenmAuditCheckCache {
    param($Cache,[string]$Key,$Check)
    if (-not $Cache -or -not $Key) { return }
    $number = [string](@($Check.Numbers) | Select-Object -First 1)
    if ($Check.Status -in 'MATCH','MISMATCH' -and $number -match '^\d{1,12}$') {
        $previous = $Cache.Records[$Key]
        if ($previous -and $previous.Status -eq $Check.Status -and $previous.Number -eq $number) { return }
        $entry = @{Key=$Key; Status=$Check.Status; Number=$number}
        $Cache.Records[$Key] = $entry
    } elseif ($Cache.Records.ContainsKey($Key)) {
        $Cache.Records.Remove($Key)
        $entry = @{Key=$Key; Status='RESET'}
    } else { return }
    Write-CenmAuditCacheEntry $Cache $entry
}

function Invoke-CenmAuditDossier {
    param([string]$SessionId,$Row,$Result,[string]$DownloadDirectory,$Position,$Downloads,$Token,$Cache,$Totals,[switch]$ForceRead,[switch]$SignOnly,[string[]]$RetryAttachmentNames)
    $dossierTimer=[Diagnostics.Stopwatch]::StartNew()
    $selectionLoaded=$false
    $signedFromGrid=0
    $dateLabel = if ($Result.DossierDate) { "Ngày hồ sơ $($Result.DossierDate)" }
        else { "Chưa rõ ngày hồ sơ (kỳ $($Result.Period))" }
    $reference = "$dateLabel | Hồ sơ $($Row.number) | Trang $($Result.Page)"
    Write-CenmAuditProgress STATUS "Đang đọc $reference…"
    if ($Token) { $Result.SignatureStatus = 'SIGN_NOT_STARTED' }
    Restore-CenmAuditDownloadPosition -SessionId $SessionId -DownloadDirectory $DownloadDirectory -Position $Position -Page $Result.Page -Downloads $Downloads
    $dossierLease=$null
    try {
        if($SignOnly -and $Token -and $Token.FastSingleChrome){
            $dossierLease=Enter-CenmAuditTokenLease -SessionId $SessionId -RowId $Row.id
            $Token.DossierLease=$dossierLease
        }
        $phaseStart=$dossierTimer.ElapsedMilliseconds
        $selectionLoaded=Select-CenmDossierRow -SessionId $SessionId -RowId $Row.id -ForceReload -UseObservedLoad:$SignOnly
        $selectMs=$dossierTimer.ElapsedMilliseconds-$phaseStart
        $phaseStart=$dossierTimer.ElapsedMilliseconds
        Click-CenmNotarizationTab -SessionId $SessionId -QuickIfActive -PageAlreadyIdle:([bool]$selectionLoaded)
        $tabMs=$dossierTimer.ElapsedMilliseconds-$phaseStart
        $phaseStart=$dossierTimer.ElapsedMilliseconds
        $attachments = Get-CenmAuditAttachments -SessionId $SessionId -RowId $Row.id
        Write-CenmLog 'AUDIT_READ_PHASES' @{RowId=$Row.id;SelectMs=$selectMs;TabMs=$tabMs;ReadAttachmentsMs=($dossierTimer.ElapsedMilliseconds-$phaseStart);Files=@($attachments.files).Count}
        $expectedNumber=if($null -ne $attachments.number){[string]$attachments.number}else{Get-CenmSelectedCC -SessionId $SessionId -RowId $Row.id}
        $Result.NotaryNumber = ConvertTo-CenmAuditCell $expectedNumber
        if($dossierLease){$dossierLease.FreshRead=$true}
        if (-not $attachments.files.Count) {
            Update-CenmAuditSignedDossier -Cache $Cache -Row $Row -Number $expectedNumber
            $Result.UploadStatus = 'NOT_UPLOADED'
            $Result.ContentStatus = 'NO_FILE'
            if ($Token) { $Result.SignatureStatus = 'NO_FILE' }
            $notaryNumber = if ($expectedNumber) { $expectedNumber } else { 'trống trên CENM' }
            Write-CenmAuditProgress EVENT "$reference | Số CC: $notaryNumber | Chưa có tệp đính kèm"
            return
        }

        $Result.UploadStatus = 'UPLOADED'
        $selectedAttachments=@($attachments.files)
        if($RetryAttachmentNames.Count){
            $Result.AttachmentNames=ConvertTo-CenmAuditCell ($RetryAttachmentNames -join ' | ')
            $retryNameKeys=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            $selectedAttachments=@(foreach($name in $RetryAttachmentNames){
                if([string]::IsNullOrWhiteSpace($name)){throw 'Tên tệp đã chọn không hợp lệ; không ký tệp khác thay thế.'}
                $nameKey=([string]$name).Normalize([Text.NormalizationForm]::FormKC).Trim().ToLowerInvariant() -replace '\.pdf$',''
                if(-not $retryNameKeys.Add($nameKey)){continue}
                $fileMatches=@($attachments.files|Where-Object {(([string]$_.name).Normalize([Text.NormalizationForm]::FormKC).Trim().ToLowerInvariant() -replace '\.pdf$','') -eq $nameKey})
                if($fileMatches.Count -ne 1){throw "Không xác định duy nhất tệp đã chọn: $name. Không ký tệp khác thay thế."}
                $fileMatches[0]
            })
        }
        $Result.AttachmentNames = ConvertTo-CenmAuditCell ($selectedAttachments.name -join ' | ')
        $tokenPermissionError = ''
        $tokenFailureStatus = 'TOKEN_PERMISSION_DENIED'
        $checks = foreach ($attachment in $selectedAttachments) {
            Assert-CenmNotCancelled
            $fileLabel = if ($attachment.name) { $attachment.name } else { "Tệp $($attachment.id)" }
            $check = [ordered]@{ Name = $attachment.name; Status = 'VIEW_UNAVAILABLE'; Numbers = @(); SignatureStatus = 'NOT_REQUESTED'; Error = ''; Source = 'FRESH'; TargetedRetry=($RetryAttachmentNames.Count -gt 0) }
            $check.Status = 'NOT_REQUIRED'
            $check.Source = 'SIGN_ONLY'
            if($attachment.tcSigned -eq $true){
                $check.SignatureStatus='ALREADY_SIGNED'
                $check.Source='SIGNED_GRID'
                $signedFromGrid++
            }
            $signatureDetail = ''
            if ($Token -and $check.SignatureStatus -ne 'ALREADY_SIGNED') {
                if ($Downloads.NeedsReset) {
                    Restore-CenmAuditDownloadPosition -SessionId $SessionId -DownloadDirectory $DownloadDirectory -Position $Position -Page $Result.Page -Downloads $Downloads
                    Select-CenmDossierRow -SessionId $SessionId -RowId $Row.id -ForceReload
                    Click-CenmNotarizationTab -SessionId $SessionId -QuickIfActive
                }
                Write-CenmAuditProgress STATUS "$reference | Đang ký Token (TC) $fileLabel."
                try {
                    $check.SignatureStatus = Invoke-CenmAuditTokenSign -SessionId $SessionId -RowId $Row.id -Attachment $attachment -ExpectedNumber $expectedNumber -State $Token
                    if($check.SignatureStatus -eq 'PLUGIN_ERROR'){$check.Error="Tệp $fileLabel | $($Token.LastSigningError)"}
                    if($check.SignatureStatus -eq 'PLUGIN_ERROR' -and $Token.LastSigningTransient){$check.TransientSigningFailure=$true}
                    if($check.SignatureStatus -eq 'SOURCE_FILE_EMPTY'){$check.Source='EMPTY_SIGNING_SOURCE';$check.SourceReason=[string]$Token.LastSigningSourceReason}
                    if($Token.JournalAwaitingAck){$check.WaitingForServer=$true}
                } catch {
                    $signError = Get-CenmErrorText $_
                    if(Test-CenmAuditTokenUnavailableNotice $signError){$tokenFailureStatus='TOKEN_NOT_READY'}
                    elseif (-not (Test-CenmAuditTokenPermissionNotice $signError)) { throw }
                    $tokenPermissionError = $check.Error = $signError
                    $check.SignatureStatus = $tokenFailureStatus
                }
                $signatureMessage = switch ($check.SignatureStatus) {
                    'SIGNED' { 'Đã ký Token (TC), CENM xác nhận' }
                    'ALREADY_SIGNED' { 'Đã có chữ ký TC' }
                    'SIGN_UNCONFIRMED' { 'Chưa xác nhận chữ ký cho tệp này; tiếp tục ký các tệp sau' }
                    'PLUGIN_ERROR' { $check.Error }
                    'SOURCE_FILE_EMPTY' { 'Bỏ qua: nguồn PDF rỗng hoặc không tồn tại, tiếp tục tệp sau' }
                    'TOKEN_PERMISSION_DENIED' { 'CENM từ chối quyền ký của Token' }
                    'TOKEN_NOT_READY' { 'Không đọc được serial Token; kiểm tra thiết bị và chứng thư số' }
                    default { "Chưa ký ($($check.SignatureStatus))" }
                }
                $signatureDetail = " | $signatureMessage"
            }
            if ($Token -and $check.SignatureStatus -notin 'SIGNED','ALREADY_SIGNED','SOURCE_FILE_EMPTY' -and -not $check.TransientSigningFailure) {
                Write-CenmAuditProgress ERROR "$reference | Tệp $fileLabel$signatureDetail"
            }
            if($check.SignatureStatus -eq 'SOURCE_FILE_EMPTY'){Write-CenmAuditProgress EVENT "$reference | Tệp $fileLabel$signatureDetail"}
            [pscustomobject]$check
            if ($tokenPermissionError -or (Test-CenmCancelRequested)) { break }
        }
        $statuses = @($checks.Status | Select-Object -Unique)
        if ($statuses.Count -gt 1) { $statuses = @($statuses | Where-Object { $_ -ne 'SKIPPED_SIGNED' }) }
        $Result.ContentStatus = if ('MISMATCH' -in $statuses) { 'MISMATCH' }
            elseif ($statuses.Count -eq 1) { $statuses[0] }
            else { 'REVIEW_REQUIRED' }
        $Result.AttachmentChecks = ConvertTo-Json -InputObject @($checks) -Compress
        $signatures = @($checks.SignatureStatus | Select-Object -Unique)
        $Result.SignatureStatus = if ($tokenPermissionError) { $tokenFailureStatus }
            elseif ('PLUGIN_ERROR' -in $signatures) { 'PLUGIN_ERROR' }
            elseif ('SIGN_UNCONFIRMED' -in $signatures) { 'SIGN_UNCONFIRMED' }
            elseif ($signatures.Count -eq 1) { $signatures[0] }
            else { 'SEE_ATTACHMENT_CHECKS' }
        if ($tokenPermissionError) { $Result.Error = ConvertTo-CenmAuditCell $tokenPermissionError }
        elseif('PLUGIN_ERROR' -in $signatures){$Result.Error=ConvertTo-CenmAuditCell ((@($checks|Where-Object {$_.SignatureStatus -eq 'PLUGIN_ERROR'}|ForEach-Object Error)) -join ' | ')}
        if ($Totals) {
            $Totals.AlreadySigned += @($checks | Where-Object SignatureStatus -EQ 'ALREADY_SIGNED').Count
            if ($Token) {
                $Totals.SignedFiles += @($checks | Where-Object SignatureStatus -EQ 'SIGNED').Count
                $Totals.FailedFiles += @($checks | Where-Object SignatureStatus -NotIn @('SIGNED','ALREADY_SIGNED','SOURCE_FILE_EMPTY')).Count
                Write-CenmLog 'AUDIT_FILE_COUNTS' @{RowId=$Row.id;Signed=$Totals.SignedFiles;Failed=$Totals.FailedFiles;AlreadySigned=$Totals.AlreadySigned}
            }
        }
        if (@($checks).Count -eq $attachments.files.Count) {
            Update-CenmAuditSignedDossier -Cache $Cache -Row $Row -Number $expectedNumber -Checks $checks
        }elseif($RetryAttachmentNames.Count){
            Update-CenmAuditSignedDossier -Cache $Cache -Row $Row -Number $expectedNumber -Checks @()
        }
    } catch {
        if ((Test-CenmCancelledRecord $_) -or (Test-CenmVerificationConnectionError $_) -or (Test-CenmAuditTokenPermissionNotice (Get-CenmErrorText $_))) { throw }
        $Result.Error = ConvertTo-CenmAuditCell (Get-CenmErrorText $_)
        if($RetryAttachmentNames.Count){
            $Result.ContentStatus='NOT_REQUIRED';$Result.SignatureStatus='SIGN_NOT_STARTED'
            $Result.AttachmentChecks=ConvertTo-Json -InputObject @($RetryAttachmentNames|ForEach-Object {@{Name=$_;Status='NOT_REQUIRED';SignatureStatus='SIGN_NOT_STARTED';Error=$Result.Error;TargetedRetry=$true}}) -Compress
            if($Totals){$Totals.FailedFiles+=$RetryAttachmentNames.Count}
        }
        Write-CenmAuditProgress ERROR "$reference | Lỗi đọc hồ sơ: $($Result.Error)"
    } finally {
        if($dossierLease){$Token.DossierLease=$null;Exit-CenmAuditTokenLease $dossierLease}
        $dossierTimer.Stop()
        Write-CenmLog 'AUDIT_DOSSIER_TIMING' @{RowId=$Row.id;ElapsedMs=$dossierTimer.ElapsedMilliseconds;ObservedLoad=[bool]$selectionLoaded;SignedFromGrid=$signedFromGrid;Signature=$Result.SignatureStatus}
    }
}

function Invoke-CenmAudit {
    param([string]$SessionId, [int]$FromYear, [int]$ToYear, [string]$ReportPath, [string]$DownloadDirectory,
        [switch]$SignWithToken,[Security.SecureString]$TokenPin,[object[]]$RetryDossiers,[string]$CheckCachePath,[switch]$SignOnly,
        [int]$FirstMonth=1,[int]$LastMonth=12,[switch]$Resume,[switch]$ImportLegacy,[string]$ExactDate,[string]$FromDate,[string]$ToDate)
    . (Join-Path $PSScriptRoot 'cenm_audit_resume.ps1')
    if(-not $SignOnly -and -not $SignWithToken){throw 'Đã bỏ đối chiếu PDF. Chọn -SignOnly để ký Token TC.'}
    $SignOnly=$true
    $day=$null;$dayLabel=''
    $rangeStart=$rangeEnd=$null
    if($FromDate -or $ToDate){
        $rangeStart=ConvertTo-CenmAuditExactDate $FromDate;$rangeEnd=ConvertTo-CenmAuditExactDate $ToDate
        if($ExactDate -or $rangeStart -gt $rangeEnd -or $FromYear -ne $rangeStart.Year -or $ToYear -ne $rangeEnd.Year -or $RetryDossiers -or $ImportLegacy){throw 'Khoảng ngày ký không hợp lệ hoặc kết hợp với phạm vi khác.'}
        $FirstMonth=$rangeStart.Month;$LastMonth=$rangeEnd.Month
        if($Resume -and [IO.File]::Exists($ReportPath)){
            if(@(Get-CenmAuditLatestRows $ReportPath|Where-Object {-not (Test-CenmAuditDateWithinRange $_.DossierDate $rangeStart $rangeEnd)}).Count){throw 'CENM_DATE_SCOPE_MISMATCH: Báo cáo chứa hồ sơ ngoài khoảng ngày đã chọn; chưa ký.'}
        }
    }
    if($ExactDate){
        $day=ConvertTo-CenmAuditExactDate $ExactDate
        if($FromYear -ne $day.Year -or $ToYear -ne $day.Year -or $RetryDossiers -or $ImportLegacy){throw 'Ký trong ngày không được kết hợp phạm vi năm khác, hàng đợi lịch sử hoặc nhập tiến độ cũ.'}
        $FirstMonth=$LastMonth=$day.Month;$dayLabel=$day.ToString('dd/MM/yyyy',[Globalization.CultureInfo]::InvariantCulture)
        if($Resume -and [IO.File]::Exists($ReportPath)){
            if(@(Get-CenmAuditLatestRows $ReportPath|Where-Object {$_.DossierDate -cne $dayLabel}).Count){throw 'CENM_DATE_SCOPE_MISMATCH: Báo cáo chứa hồ sơ ngoài ngày đã chọn; chưa ký.'}
        }
    }
    $cache = Open-CenmAuditCheckCache $CheckCachePath
    if($Resume -and $ImportLegacy -and $SignOnly -and $FromYear -eq $ToYear){Import-CenmAuditLegacyResume $ReportPath $CheckCachePath $FromYear $FirstMonth $LastMonth}
    $existing=$Resume -and [IO.File]::Exists($ReportPath) -and (Get-Item -LiteralPath $ReportPath).Length -gt 0
    $fileMode=if($Resume -and [IO.File]::Exists($ReportPath)){[IO.FileMode]::Append}else{[IO.FileMode]::CreateNew}
    $stream = [IO.File]::Open($ReportPath, $fileMode, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    try {
        $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($true))
        $writer.AutoFlush = $true
        if(-not $existing){$writer.WriteLine('"Year","Period","Page","DossierId","DossierNumber","NotaryNumber","UploadStatus","ContentStatus","SignatureStatus","AttachmentNames","AttachmentChecks","Error","DossierDate"')}
        Write-CenmAuditProgress EVENT "Phạm vi $(if($day){$dayLabel}elseif($rangeStart){$rangeStart.ToString('dd/MM/yyyy')+'–'+$rangeEnd.ToString('dd/MM/yyyy')}else{"$FromYear–$ToYear"}) | Báo cáo: $ReportPath"
        $seen = [Collections.Generic.HashSet[string]]::new()
        $retryByPeriod = @{}
        foreach ($target in $RetryDossiers) {
            if (-not $retryByPeriod.ContainsKey($target.Period)) { $retryByPeriod[$target.Period] = @{} }
            $retryByPeriod[$target.Period][[string]$target.DossierId] = $target
        }
        if ($RetryDossiers) {
            $action = 'Chỉ ký Token và ghi trạng thái từng tệp.'
            Write-CenmAuditProgress EVENT "Chạy lại $($RetryDossiers.Count) hồ sơ đã chọn từ lịch sử. $action"
        }
        $downloads = @{ NeedsReset = $false }
        $token = if ($SignWithToken -or $SignOnly) {
            Write-CenmAuditProgress EVENT 'Ký Token (TC): bỏ qua tệp đã ký; không đối chiếu PDF.'
            if ($TokenPin) { Write-CenmAuditProgress EVENT 'Đã bật tự nhập PIN Viettel cho lượt ký này.' }
            [hashtable]::Synchronized(@{ Pin=$TokenPin; PinAttempted=$false; PinSubmitted=$false; Armed=$false; Results=@{}; Pending=@{}; FastSingleChrome=($SignOnly -and ($env:CENM_PARALLEL_SIGNING -ne '1' -or ($script:CenmMultiRun -and ($env:CENM_MULTI_PRIMARY -eq '1' -or (-not $env:CENM_MULTI_LANE_ID -and $env:CENM_MULTI_BROWSER_KIND -eq 'Chrome'))))) })
        }
        $totals = @{ MATCH = 0; MISMATCH = 0; NO_FILE = 0; SKIPPED_SIGNED = 0; REVIEW_DEFERRED = 0; NOT_REQUIRED = 0; REVIEW = 0; PeriodErrors = 0; RetryPending = 0; AlreadySigned = 0; SignedDossierSkips = 0; SignedFiles = 0; FailedFiles = 0 }
        $hadConnectionError=$false
        $runFailures=@{PluginError='';TransientFiles=0}
        $resumeRows=@()
        if($Resume -and $existing){
            $resumeRows=@(Get-CenmAuditResumeRows $ReportPath ([bool]$SignOnly)|Group-Object DossierId|ForEach-Object {$_.Group[-1]})
            foreach($old in $resumeRows){
                $null=$seen.Add([string]$old.DossierId)
                if($totals.ContainsKey([string]$old.ContentStatus)){$totals[[string]$old.ContentStatus]++}
                try{foreach($check in @($old.AttachmentChecks|ConvertFrom-Json|ForEach-Object {$_})){if($check.SignatureStatus -eq 'ALREADY_SIGNED'){$totals.AlreadySigned++}elseif($check.SignatureStatus -eq 'SIGNED'){$totals.SignedFiles++}}}catch{}
            }
            Write-CenmAuditProgress EVENT "Tiếp tục với $($seen.Count) hồ sơ đã lưu; không mở lại các hồ sơ này."
        }
        $resumeScope="$FromYear|$ToYear|$FirstMonth|$LastMonth|$([bool]$SignOnly)"
        if($day){$resumeScope+='|day:'+$ExactDate}
        if($rangeStart){$resumeScope+='|range:'+$FromDate+':'+$ToDate}
        $savedResume=if($Resume){Read-CenmStatusSnapshot ($ReportPath+'.progress')}
        if(($day -or $rangeStart) -and $savedResume -and $savedResume.Scope -cne $resumeScope){throw 'CENM_DATE_SCOPE_MISMATCH: Tiến độ không khớp ngày đã chọn; chưa ký.'}
        $script:CenmAuditUnresolved=@{}
        if($Resume -and $existing){foreach($old in Get-CenmAuditLatestRows $ReportPath){if(-not (Test-CenmAuditRowComplete $old)){
            $detail=@{Id=$old.DossierId;Year=[int]$old.Year;Period=$old.Period;Page=[int]$old.Page;Total=0;Rows=''}
            $previous=@($savedResume.PendingDetails|Where-Object Id -eq $old.DossierId|Select-Object -First 1)
            if($previous.Count -and $previous[0].Rows){$detail.Total=[int]$previous[0].Total;$detail.Rows=[string]$previous[0].Rows}
            $script:CenmAuditUnresolved[[string]$old.DossierId]=$detail
        }}}
        $script:CenmResumeCompletedPeriods=@{}
        if($savedResume -and $savedResume.Scope -eq $resumeScope -and $savedResume.CompletedPeriods){foreach($property in $savedResume.CompletedPeriods.PSObject.Properties){if($property.Value){$script:CenmResumeCompletedPeriods[$property.Name]=$true}}}
        foreach($pending in $script:CenmAuditUnresolved.Values){$script:CenmResumeCompletedPeriods.Remove([string]$pending.Year);$script:CenmResumeCompletedPeriods.Remove([string]$pending.Period)}
        $showMeter = $env:CENM_PARALLEL_SIGNING -eq '1' -or $env:CENM_AUDIT_SESSION_PROGRESS -eq '1'
        for ($year = $FromYear; $year -le $ToYear; $year++) {
            $startMonth = if ($year -eq $FromYear) { $FirstMonth } else { 1 }
            $endMonth = if ($year -eq $ToYear) { $LastMonth } else { 12 }
            $periods = if ($RetryDossiers) { $retryByPeriod.Keys | Where-Object { $_ -eq "$year" -or $_ -like "*/$year" } | Sort-Object }
                else { "$year" }
            if (-not $periods) { continue }
            Write-CenmAuditProgress EVENT "Bắt đầu năm $year ($($year-$FromYear+1)/$($ToYear-$FromYear+1))."
            foreach ($period in $periods) {
                Assert-CenmNotCancelled
                if($Resume -and $script:CenmResumeCompletedPeriods.ContainsKey([string]$period)){Write-CenmAuditProgress EVENT "Kỳ $period đã hoàn tất; tiếp tục kỳ còn lại.";continue}
                $targets = $retryByPeriod[$period]
                $position = if ($period -eq "$year") {
                    @{ DateFrom = ('01/{0:D2}/{1}' -f $startMonth,$year)
                       DateTo = ('{0:D2}/{1:D2}/{2}' -f [datetime]::DaysInMonth($year,$endMonth),$endMonth,$year) }
                }
                    else { @{ DateFrom = "01/$period"; DateTo = ('{0:D2}/{1}' -f [datetime]::DaysInMonth($year,[int]$period.Substring(0,2)),$period) } }
                $rangeLabel = if ($period -eq "$year" -and ($startMonth -ne 1 -or $endMonth -ne 12)) { "$($position.DateFrom)–$($position.DateTo)" }
                    elseif ($period -eq "$year") { "Năm $year" } else { "Tháng $period" }
                if($day){$position=@{DateFrom=$dayLabel;DateTo=$dayLabel};$rangeLabel="Ngày $dayLabel"}
                if($rangeStart){
                    $segmentStart=[datetime]::new($year,$startMonth,1);$segmentEnd=[datetime]::new($year,$endMonth,[datetime]::DaysInMonth($year,$endMonth))
                    if($segmentStart -lt $rangeStart){$segmentStart=$rangeStart};if($segmentEnd -gt $rangeEnd){$segmentEnd=$rangeEnd}
                    $position=@{DateFrom=$segmentStart.ToString('dd/MM/yyyy',[Globalization.CultureInfo]::InvariantCulture);DateTo=$segmentEnd.ToString('dd/MM/yyyy',[Globalization.CultureInfo]::InvariantCulture)}
                    $rangeLabel="$($position.DateFrom)–$($position.DateTo)"
                }
                $periodProgress = @{ Count = $(if($targets){@($targets.Keys|Where-Object {$seen.Contains([string]$_)}).Count}else{0}) }
                $checkpoint = @{ Page = 1; Total = 0; Rows = ''; Period=$period }
                if($savedResume -and $savedResume.Scope -eq $resumeScope -and $savedResume.Period -eq $period){$checkpoint=@{Page=[int]$savedResume.Page;Total=[int]$savedResume.Total;Rows=[string]$savedResume.Rows;Period=$period}}
                $firstPending=@($script:CenmAuditUnresolved.Values|Where-Object {([string]$_.Period -eq $period) -or ($period -eq "$year" -and $_.Year -eq $year)}|Sort-Object Page|Select-Object -First 1)
                if($firstPending.Count -and ($firstPending[0].Page -le $checkpoint.Page -or $checkpoint.Page -eq 1)){
                    $p=$firstPending[0];$checkpoint=@{Page=$(if($p.Rows){[int]$p.Page}else{1});Total=[int]$p.Total;Rows=[string]$p.Rows;Period=$period}
                }
                $periodError = ''
                $failedBefore=$totals.FailedFiles;$reviewBefore=$totals.REVIEW
                Write-CenmAuditProgress EVENT "Đang tải danh sách $($position.DateFrom)–$($position.DateTo)…"
                try {
                    $null = Invoke-CenmReadWithRecovery -SessionId $SessionId -Number $period -GetProgress { $periodProgress.Count } -Operation {
                        if ($downloads.NeedsReset) {
                            Reset-CenmAuditDownloadSession -SessionId $SessionId -Directory $DownloadDirectory
                            $downloads.NeedsReset = $false
                        }
                        $state = Set-CenmAuditPeriod -SessionId $SessionId -DateFrom $position.DateFrom -DateTo $position.DateTo
                        $pageCount = [int]$state.total
                        if ($pageCount -lt 1 -and @($state.rows).Count -eq 0) { return }
                        $firstPage = 1
                        if ($checkpoint.Page -gt 1 -and ($checkpoint.Total -eq $pageCount -or ($Resume -and $savedResume.Imported -and $checkpoint.Total -eq 0))) {
                            $state = if($Resume){Set-CenmAuditResumePage -SessionId $SessionId -Page $checkpoint.Page -ExpectedRows $checkpoint.Rows -AllowPrefix:([bool]$savedResume.Imported)}else{Set-CenmListPage -SessionId $SessionId -Page $checkpoint.Page}
                            $actualRows=$state.rows.id -join ','
                            if ($state.page -eq $checkpoint.Page -and ($actualRows -eq $checkpoint.Rows -or ($savedResume.Imported -and $checkpoint.Rows -and $actualRows.StartsWith($checkpoint.Rows+',')))) {
                                $firstPage = $checkpoint.Page
                                Write-CenmAuditProgress STATUS "$rangeLabel | Tiếp tục từ trang $firstPage/$pageCount"
                            } else {
                                $state = Set-CenmListPage -SessionId $SessionId -Page 1
                            }
                        }
                        for ($page = $firstPage; $page -le $pageCount -and (-not $targets -or $periodProgress.Count -lt $targets.Count); $page++) {
                            Assert-CenmNotCancelled
                            if ($page -gt $firstPage) {
                                if ($downloads.NeedsReset) {
                                    Restore-CenmAuditDownloadPosition -SessionId $SessionId -DownloadDirectory $DownloadDirectory -Position $position -Page $page -Downloads $downloads
                                }
                                $state = Set-CenmListPage -SessionId $SessionId -Page $page
                            }
                            if ($state.total -ne $pageCount) { throw "$rangeLabel có số trang thay đổi trong lúc kiểm tra." }
                            $checkpoint.Page = $page
                            $checkpoint.Total = $pageCount
                            $checkpoint.Rows = $state.rows.id -join ','
                            Write-CenmAuditProgress STATUS "$rangeLabel | Trang $page/$pageCount | Đã ghi $($seen.Count) hồ sơ"
                            if ($showMeter) { Write-CenmAuditProgress METER "$($page-1)|$pageCount|$($seen.Count)|$($totals.SignedFiles)|$($totals.AlreadySigned)|$($totals.FailedFiles)|$($totals.NO_FILE)" }
                            foreach ($row in $state.rows) {
                                Assert-CenmNotCancelled
                                if($day -and (Get-CenmAuditResult -Year $year -Period $period -Page $page -Row $row).DossierDate -cne $dayLabel){throw 'CENM_DATE_SCOPE_MISMATCH: CENM trả hồ sơ ngoài ngày đã chọn hoặc thiếu ngày; chưa gửi ký hồ sơ này.'}
                                if($rangeStart -and -not (Test-CenmAuditDateWithinRange ([string]$row.date) $segmentStart $segmentEnd)){throw 'CENM_DATE_SCOPE_MISMATCH: Hồ sơ ngoài khoảng ngày đã chọn hoặc thiếu ngày; chưa gửi ký hồ sơ này.'}
                                if($env:CENM_LANE_PAUSE_FILE){Wait-CenmLanePause}
                                if ($seen.Contains([string]$row.id)) { continue }
                                if ($targets -and -not $targets.ContainsKey([string]$row.id)) { continue }
                                if($SignOnly -and $env:CENM_PREFETCH_ROOT){Write-CenmPrefetchCursor -DateFrom $position.DateFrom -DateTo $position.DateTo -Page $page -Total $pageCount -DoneIds @($state.rows.id|Where-Object {$seen.Contains([string]$_)}) -CurrentId $row.id -RowCount $state.rows.Count}
                                $result = Get-CenmAuditResult -Year $year -Period $period -Page $page -Row $row
                                if ($period -eq "$year" -and $result.DossierDate) { $result.Period = $result.DossierDate.Substring(3) }
                                $signedRecord = if ($SignOnly -and -not $RetryDossiers) {
                                    $signedKey = Get-CenmAuditSignedDossierKey $row
                                    if ($signedKey) { $cache.Signed[$signedKey] }
                                }
                                $ahead=if($SignOnly -and -not $RetryDossiers -and $env:CENM_PREFETCH_ROOT){Read-CenmPrefetchObservation -Row $row -DateFrom $position.DateFrom -DateTo $position.DateTo}
                                if($ahead -and $ahead.Kind -ne 'SIGNED'){
                                    # A fresh observation takes precedence over historical signed cache.
                                    Update-CenmAuditSignedDossier -Cache $cache -Row $row -Number $ahead.Number -Checks @()
                                    $signedRecord=$null
                                }
                                if($ahead -and $ahead.Kind -in @('EMPTY','SIGNED')){
                                    $null=Set-CenmPrefetchResult -Result $result -Entry $ahead -Totals $totals
                                    if($ahead.Kind -eq 'SIGNED'){
                                        $aheadChecks=@($ahead.Files|ForEach-Object {@{Name=$_.name;SignatureStatus='ALREADY_SIGNED'}})
                                        Update-CenmAuditSignedDossier -Cache $cache -Row $row -Number $ahead.Number -Checks $aheadChecks
                                    }
                                } else {
                                    $retryNames=if($targets -and $targets.ContainsKey([string]$row.id)){@($targets[[string]$row.id].RetryAttachmentNames)}else{@()}
                                    Invoke-CenmAuditDossier -SessionId $SessionId -Row $row -Result $result -DownloadDirectory $DownloadDirectory -Position $position -Downloads $downloads -Token $token -Cache $cache -Totals $totals -ForceRead:([bool]$RetryDossiers) -SignOnly:$SignOnly -RetryAttachmentNames $retryNames
                                }
                                Write-CenmAuditRecord $writer $result
                                if($result.SignatureStatus -eq 'PLUGIN_ERROR'){$runFailures.PluginError=$result.Error}
                                if($result.SignatureStatus -eq 'PLUGIN_ERROR'){
                                    $runFailures.TransientFiles+=@($result.AttachmentChecks|ConvertFrom-Json|ForEach-Object {$_}|Where-Object {$_.SignatureStatus -eq 'PLUGIN_ERROR' -and $_.TransientSigningFailure -eq $true}).Count
                                }
                                if(Test-CenmAuditRowComplete $result){$script:CenmAuditUnresolved.Remove([string]$row.id)}else{$script:CenmAuditUnresolved[[string]$row.id]=@{Id=[string]$row.id;Year=$year;Period=$result.Period;Page=$page;Total=$pageCount;Rows=($state.rows.id -join ',');AckOnly=(Test-CenmAuditRowAckOnly $result)}}
                                $null = $seen.Add([string]$row.id)
                                $periodProgress.Count++
                                $key = if ($result.ContentStatus -in 'MATCH','MISMATCH','NO_FILE','SKIPPED_SIGNED','REVIEW_DEFERRED','NOT_REQUIRED') { $result.ContentStatus } else { 'REVIEW' }
                                $totals[$key]++
                                if($Resume){Save-CenmAuditResume $ReportPath $resumeScope $checkpoint $totals $seen.Count}
                                if ($showMeter) { Write-CenmAuditProgress METER "$($page-1)|$pageCount|$($seen.Count)|$($totals.SignedFiles)|$($totals.AlreadySigned)|$($totals.FailedFiles)|$($totals.NO_FILE)" }
                                if ($result.SignatureStatus -in 'TOKEN_PERMISSION_DENIED','TOKEN_NOT_READY') { throw $result.Error }
                            }
                            if ($showMeter) { Write-CenmAuditProgress METER "$page|$pageCount|$($seen.Count)|$($totals.SignedFiles)|$($totals.AlreadySigned)|$($totals.FailedFiles)|$($totals.NO_FILE)" }
                        }
                    }
                    Write-CenmAuditProgress EVENT "$rangeLabel đã xử lý xong | Đã ghi $($periodProgress.Count) hồ sơ."
                    if($Resume -and $totals.FailedFiles -eq $failedBefore -and $totals.REVIEW -eq $reviewBefore -and -not @($script:CenmAuditUnresolved.Values|Where-Object Year -eq $year).Count){$script:CenmResumeCompletedPeriods[[string]$period]=$true;Save-CenmAuditResume $ReportPath $resumeScope $checkpoint $totals $seen.Count}
                } catch {
                    if (Test-CenmCancelledRecord $_) { throw }
                    $totals.PeriodErrors++
                    $result = Get-CenmAuditResult -Year $year -Period $period
                    if ($period -eq "$year" -and $startMonth -eq $endMonth) { $result.Period = '{0:D2}/{1}' -f $startMonth,$year }
                    $result.UploadStatus = 'PERIOD_ERROR'
                    $periodError = Get-CenmErrorText $_
                    if(Test-CenmVerificationConnectionError $_){$hadConnectionError=$true}
                    $result.Error = ConvertTo-CenmAuditCell $periodError
                    Write-CenmAuditRecord $writer $result
                    $nextStep = if (Test-CenmAuditTokenPermissionNotice $periodError) {
                        'CENM từ chối serial hoặc vai trò của Token. Kiểm tra USB Token và quyền ký trên CENM trước khi chạy lại.'
                    } elseif ($periodError -match 'CENM_RELOGIN_REQUIRED|khong the khoi phuc|Không thể khôi phục CENM|timed out') {
                        'Mất kết nối CENM sau khi thử khôi phục. Chạy lại phần này để tiếp tục.'
                    } else { (($periodError -split '[\r\n]')[0]) }
                    Write-CenmAuditProgress INCOMPLETE "$rangeLabel | $nextStep"
                    Write-CenmAuditProgress ERROR "$rangeLabel | Chi tiết: $($result.Error)"
                    if ((Test-CenmAuditTokenPermissionNotice $periodError) -or (Test-CenmAuditTokenUnavailableNotice $periodError) -or $periodError -match 'CENM_DATE_SCOPE_MISMATCH') { throw }
                }
                foreach ($target in $targets.Values) {
                    if ($seen.Contains([string]$target.DossierId)) { continue }
                    $result = Get-CenmAuditResult -Year $year -Period $period -Row @{
                        id = $target.DossierId; number = $target.DossierNumber; date = $target.DossierDate
                    }
                    $result.UploadStatus = 'RETRY_PENDING'
                    $reason = if ($periodError) { $periodError } else { "Chưa tìm thấy hồ sơ trong kỳ $period." }
                    $result.Error = ConvertTo-CenmAuditCell $reason
                    Write-CenmAuditRecord $writer $result
                    $totals.RetryPending++
                    Write-CenmAuditProgress EVENT "Hồ sơ $($target.DossierNumber) | $reason"
                }
            }
            Write-CenmAuditProgress EVENT "Kết thúc xử lý năm $year | Tổng đã ghi $($seen.Count) hồ sơ."
        }
        Write-CenmAuditProgress EVENT "Tổng $($seen.Count) hồ sơ | Chưa có tệp: $($totals.NO_FILE) | Cần xử lý lại: $($totals.REVIEW) | Kỳ chưa hoàn tất: $($totals.PeriodErrors)"
        if ($totals.SignedDossierSkips) { Write-CenmAuditProgress EVENT "Đã bỏ qua mở $($totals.SignedDossierSkips) hồ sơ đã ký theo lịch sử." }
        if ($token) {
            $signed = @($token.Results.Values | Where-Object { $_ -eq 'SIGNED' }).Count
            $unconfirmed = @($token.Results.Values | Where-Object { $_ -eq 'SIGN_UNCONFIRMED' }).Count
            Write-CenmAuditProgress EVENT "Token (TC): $signed tệp ký mới, $($totals.AlreadySigned) tệp đã có chữ ký TC, $unconfirmed tệp chưa xác nhận chữ ký. Chi tiết trong cột SignatureStatus và AttachmentChecks."
        } elseif ($totals.AlreadySigned) {
            Write-CenmAuditProgress EVENT "CENM xác nhận $($totals.AlreadySigned) tệp đã có chữ ký TC."
        }
        if ($totals.RetryPending) { Write-CenmAuditProgress EVENT "$($totals.RetryPending) hồ sơ đã chọn vẫn chờ chạy lại. Xem các dòng RETRY_PENDING trong CSV." }
        if ($totals.PeriodErrors -or $script:CenmAuditUnresolved.Count -or $totals.RetryPending) {
            if($Resume){Save-CenmAuditResume $ReportPath $resumeScope $checkpoint $totals $seen.Count $false}
            $failure=[InvalidOperationException]::new("CENM_AUDIT_INCOMPLETE: Còn $($script:CenmAuditUnresolved.Count) hồ sơ chưa xác nhận và $($totals.PeriodErrors) kỳ chưa kiểm tra hết (PERIOD_ERROR). Tiến độ đã lưu để thử lại.")
            $failure.Data['CenmAuditIncomplete']=$true;$failure.Data['CenmConnectionFailure']=$hadConnectionError
            $failure.Data['CenmPluginError']=$runFailures.PluginError
            $failure.Data['CenmTransientPluginError']=([bool]$runFailures.PluginError -and $runFailures.TransientFiles -gt 0 -and $runFailures.TransientFiles -eq $totals.FailedFiles -and $totals.PeriodErrors -eq 0 -and $totals.REVIEW -eq 0)
            $failure.Data['CenmReadOnlyPending']=($script:CenmAuditUnresolved.Count -gt 0 -and -not @($script:CenmAuditUnresolved.Values|Where-Object {-not $_.AckOnly}).Count -and $totals.PeriodErrors -eq 0)
            throw $failure
        }
        if($Resume){Save-CenmAuditResume $ReportPath $resumeScope $checkpoint $totals $seen.Count ($totals.FailedFiles -eq 0 -and $totals.RetryPending -eq 0 -and $totals.REVIEW -eq 0)}
    } finally {
        if ($writer) { $writer.Dispose() }
        $stream.Dispose()
    }
}
