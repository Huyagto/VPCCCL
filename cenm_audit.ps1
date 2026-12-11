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
return { files };
'@
    Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{ script = $script; args = @($RowId) }
}

function Get-CenmAuditDataDirectory {
    if (-not [string]::IsNullOrWhiteSpace($env:CENM_AUDIT_DATA_DIR)) { return [IO.Path]::GetFullPath($env:CENM_AUDIT_DATA_DIR) }
    return Join-Path $PSScriptRoot 'CENMAudit'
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
    if (fileId && attachment.id) return fileId === attachment.id;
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
const currentFile = () => attachment.id ? selected('id_file') === attachment.id :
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

function Get-CenmAuditViewButton {
    param([string]$SessionId, [string]$RowId, $Attachment)
    $element = Get-CenmAuditAttachmentControl -SessionId $SessionId -RowId $RowId -Attachment $Attachment -Action View
    $elementId = $element.'element-6066-11e4-a52e-4f735466cecf'
    if (-not $elementId) { throw 'WebDriver did not return the Xem File button.' }
    $elementId
}

function Save-CenmAuditViewedPdf {
    param([string]$SessionId, [string]$ButtonId, [string]$Directory, [int]$WaitSeconds = 35)
    if (Get-ChildItem -LiteralPath $Directory -Force) { throw 'Download directory is not empty.' }
    $window = Invoke-WebDriver GET "/session/$SessionId/window"
    $url = Invoke-WebDriver GET "/session/$SessionId/url"
    $before = @(Invoke-WebDriver GET "/session/$SessionId/window/handles")
    try {
        $null = Invoke-WebDriver POST "/session/$SessionId/element/$ButtonId/click" @{}
        $limit = [datetime]::UtcNow.AddSeconds($WaitSeconds)
        do {
            Assert-CenmNotCancelled
            $downloads = @(Get-ChildItem -LiteralPath $Directory -File -Force)
            if ($downloads.Count -eq 1 -and $downloads[0].Extension -notin '.crdownload','.tmp' -and
                $downloads[0].Name -notlike '.com.google.Chrome.*') {
                return $downloads[0].FullName
            }
            Start-Sleep -Milliseconds 300
        } while ([datetime]::UtcNow -lt $limit)
        throw "CENM chưa tải xong một tệp trong $WaitSeconds giây."
    } finally {
        $handles = @(Invoke-WebDriver GET "/session/$SessionId/window/handles")
        foreach ($handle in $handles) {
            if ($handle -notin $before) {
                $null = Invoke-WebDriver POST "/session/$SessionId/window" @{handle=$handle}
                $null = Invoke-WebDriver DELETE "/session/$SessionId/window"
            }
        }
        $null = Invoke-WebDriver POST "/session/$SessionId/window" @{handle=$window}
        if ((Invoke-WebDriver GET "/session/$SessionId/url") -ne $url) {
            throw 'CENM_AUDIT_CONTEXT_LOST: Xem File navigated away from the dossier list.'
        }
    }
}

function Get-CenmAuditDownloadedAttachment {
    param([string]$SessionId,[string]$RowId,$Attachment,[string]$Directory,$Position,[int]$Page,$Downloads)
    foreach ($waitSeconds in 35,45) {
        Assert-CenmNotCancelled
        if ($Downloads.NeedsReset) {
            Restore-CenmAuditDownloadPosition -SessionId $SessionId -DownloadDirectory $Directory -Position $Position -Page $Page -Downloads $Downloads
            Select-CenmDossierRow -SessionId $SessionId -RowId $RowId -ForceReload
            Click-CenmNotarizationTab -SessionId $SessionId -QuickIfActive
        }
        $button = Get-CenmAuditViewButton -SessionId $SessionId -RowId $RowId -Attachment $Attachment
        try {
            return Save-CenmAuditViewedPdf -SessionId $SessionId -ButtonId $button -Directory $Directory -WaitSeconds $waitSeconds
        } catch {
            $Downloads.NeedsReset = $true
            if ($waitSeconds -eq 45 -or (Test-CenmCancelledRecord $_) -or (Test-CenmVerificationConnectionError $_)) { throw }
            Write-CenmAuditProgress EVENT "Chưa tải được tệp $($Attachment.name). Đang mở lại đúng hồ sơ để thử tải thêm một lần."
        }
    }
}

function Test-CenmAuditFileContent {
    param([string]$Path, [string]$ExpectedNumber)
    $stream = [IO.File]::OpenRead($Path)
    try {
        $header = [byte[]]::new(5)
        $read = $stream.Read($header, 0, $header.Length)
        if ($read -ne 5 -or [Text.Encoding]::ASCII.GetString($header) -ne '%PDF-') {
            return [pscustomobject]@{ Status = 'NOT_PDF'; Numbers = @() }
        }
    } finally { $stream.Dispose() }
    $numbers = @(Get-CenmAuditPdfNotaryNumber $Path)
    $keys = @($numbers | ForEach-Object { $_ -replace '^0+(?=\d)', '' } | Select-Object -Unique)
    $status = if (-not $keys.Count) { 'NUMBER_NOT_FOUND' }
        elseif ($keys.Count -gt 1) { 'AMBIGUOUS_NUMBER' }
        elseif ($ExpectedNumber -notmatch '^\d+$') { 'EXPECTED_NUMBER_UNAVAILABLE' }
        elseif ($keys[0] -eq ($ExpectedNumber -replace '^0+(?=\d)', '')) { 'MATCH' }
        else { 'MISMATCH' }
    [pscustomobject]@{ Status = $status; Numbers = $numbers }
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
    $Result.ContentStatus = 'REVIEW_DEFERRED'
    $Result.SignatureStatus = 'ALREADY_SIGNED'
    $Result.AttachmentNames = ConvertTo-CenmAuditCell ($Entry.Names -join ' | ')
    $checks = @(foreach ($name in $Entry.Names) {
        [ordered]@{ Name=$name; Status='REVIEW_DEFERRED'; Numbers=@(); SignatureStatus='ALREADY_SIGNED'; Error=''; Source='SIGNED_CACHE' }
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
    param([string]$SessionId,$Row,$Result,[string]$DownloadDirectory,$Position,$Downloads,$Token,$Cache,$Totals,[switch]$ForceRead,[switch]$SignOnly)
    $dossierTimer=[Diagnostics.Stopwatch]::StartNew()
    $selectionLoaded=$false
    $signedFromGrid=0
    $dateLabel = if ($Result.DossierDate) { "Ngày hồ sơ $($Result.DossierDate)" }
        else { "Chưa rõ ngày hồ sơ (kỳ $($Result.Period))" }
    $reference = "$dateLabel | Hồ sơ $($Row.number) | Trang $($Result.Page)"
    Write-CenmAuditProgress STATUS "Đang đọc $reference…"
    if ($Token) { $Result.SignatureStatus = 'SIGN_NOT_STARTED' }
    Restore-CenmAuditDownloadPosition -SessionId $SessionId -DownloadDirectory $DownloadDirectory -Position $Position -Page $Result.Page -Downloads $Downloads
    try {
        $selectionLoaded=Select-CenmDossierRow -SessionId $SessionId -RowId $Row.id -ForceReload -UseObservedLoad:$SignOnly
        Click-CenmNotarizationTab -SessionId $SessionId -QuickIfActive -PageAlreadyIdle:([bool]$selectionLoaded)
        $expectedNumber = Get-CenmSelectedCC -SessionId $SessionId -RowId $Row.id
        $Result.NotaryNumber = ConvertTo-CenmAuditCell $expectedNumber
        $attachments = Get-CenmAuditAttachments -SessionId $SessionId -RowId $Row.id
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
        $Result.AttachmentNames = ConvertTo-CenmAuditCell ($attachments.files.name -join ' | ')
        $tokenPermissionError = ''
        $checks = foreach ($attachment in $attachments.files) {
            Assert-CenmNotCancelled
            $fileLabel = if ($attachment.name) { $attachment.name } else { "Tệp $($attachment.id)" }
            $check = [ordered]@{ Name = $attachment.name; Status = 'VIEW_UNAVAILABLE'; Numbers = @(); SignatureStatus = 'NOT_REQUESTED'; Error = ''; Source = 'FRESH' }
            $key = if ($Cache) { Get-CenmAuditCheckKey -RowId $Row.id -Attachment $attachment -ExpectedNumber $expectedNumber }
            if (-not $SignOnly -and $attachment.id -and -not $Downloads.NeedsReset) {
                try {
                    $signature = Get-CenmAuditAttachmentControl -SessionId $SessionId -RowId $Row.id -Attachment $attachment -Action TokenState -ExpectedNumber $expectedNumber
                    if ($signature.state -eq 'SIGNED') { $check.SignatureStatus = 'ALREADY_SIGNED' }
                } catch {
                    if ((Test-CenmCancelledRecord $_) -or (Test-CenmVerificationConnectionError $_)) { throw }
                }
            }
            $stored = if ($key -and -not $ForceRead) { $Cache.Records[$key] }
            if ($SignOnly) {
                $check.Status = 'REVIEW_DEFERRED'
                $check.Source = 'SIGN_ONLY'
                if($attachment.tcSigned -eq $true){
                    $check.SignatureStatus='ALREADY_SIGNED'
                    $check.Source='SIGNED_GRID'
                    $signedFromGrid++
                }
            } elseif ($stored) {
                $Cache.Hits++
                $check.Status = $stored.Status
                $check.Numbers = @($stored.Number)
                $check.Source = 'CACHE'
            } elseif ($Token -and -not $ForceRead -and $check.SignatureStatus -eq 'ALREADY_SIGNED') {
                $check.Status = 'SKIPPED_SIGNED'
                $check.Source = 'SIGNATURE'
            } else {
                Write-CenmAuditProgress STATUS "$reference | Đang mở $fileLabel"
                $pdf = $null
                try {
                    $pdf = Get-CenmAuditDownloadedAttachment -SessionId $SessionId -RowId $Row.id -Attachment $attachment -Directory $DownloadDirectory -Position $Position -Page $Result.Page -Downloads $Downloads
                    $check.Status = 'OCR_ERROR'
                    Write-CenmAuditProgress STATUS "$reference | Đang đọc số công chứng trong $fileLabel"
                    $content = Test-CenmAuditFileContent -Path $pdf -ExpectedNumber $expectedNumber
                    $check.Status = $content.Status
                    $check.Numbers = @($content.Numbers)
                } catch {
                    if ((Test-CenmCancelledRecord $_) -or (Test-CenmVerificationConnectionError $_)) { throw }
                    $check.Error = Get-CenmErrorText $_
                } finally {
                    if ($pdf) {
                        try { Remove-Item -LiteralPath $pdf -Force -ErrorAction Stop }
                        catch { $Downloads.NeedsReset = $true }
                    }
                }
                Save-CenmAuditCheckCache -Cache $Cache -Key $key -Check $check
            }
            $message = switch ($check.Status) {
                'MATCH' { 'KHỚP' }
                'MISMATCH' { 'SAI SỐ' }
                'NUMBER_NOT_FOUND' { 'Không đọc được số công chứng' }
                'AMBIGUOUS_NUMBER' { 'Các lần đọc số công chứng chưa thống nhất, cần xem lại PDF' }
                'EXPECTED_NUMBER_UNAVAILABLE' { 'CENM chưa có số công chứng để đối chiếu' }
                'NOT_PDF' { 'Tệp không phải PDF' }
                'OCR_ERROR' { 'Lỗi đọc PDF' }
                'SKIPPED_SIGNED' { 'Bỏ qua đọc PDF vì đã có chữ ký TC' }
                'REVIEW_DEFERRED' { 'PDF để đối chiếu sau' }
                default { 'Chưa mở được tệp' }
            }
            $readNumber = if ($check.Numbers.Count) { $check.Numbers -join ', ' }
                elseif ($check.Status -eq 'SKIPPED_SIGNED') { 'đã bỏ qua' } else { 'chưa đọc được' }
            $cenmNumber = if ($expectedNumber) { $expectedNumber } else { 'chưa có số' }
            $detail = if ($check.Error) { ' | ' + (($check.Error -split '[\r\n]')[0]) } else { '' }
            $sourceDetail = if ($check.Source -eq 'CACHE') { ' | Dùng kết quả đối chiếu đã lưu' } else { '' }
            $signatureDetail = if ($check.SignatureStatus -eq 'ALREADY_SIGNED') { ' | Đã có chữ ký TC' } else { '' }
            if ($Token -and $check.SignatureStatus -ne 'ALREADY_SIGNED') {
                if ($Downloads.NeedsReset) {
                    Restore-CenmAuditDownloadPosition -SessionId $SessionId -DownloadDirectory $DownloadDirectory -Position $Position -Page $Result.Page -Downloads $Downloads
                    Select-CenmDossierRow -SessionId $SessionId -RowId $Row.id -ForceReload
                    Click-CenmNotarizationTab -SessionId $SessionId -QuickIfActive
                }
                Write-CenmAuditProgress STATUS "$reference | Đang ký Token (TC) $fileLabel."
                try {
                    $check.SignatureStatus = Invoke-CenmAuditTokenSign -SessionId $SessionId -RowId $Row.id -Attachment $attachment -ExpectedNumber $expectedNumber -State $Token
                } catch {
                    $signError = Get-CenmErrorText $_
                    if (-not (Test-CenmAuditTokenPermissionNotice $signError)) { throw }
                    $tokenPermissionError = $check.Error = $signError
                    $check.SignatureStatus = 'TOKEN_PERMISSION_DENIED'
                }
                $signatureMessage = switch ($check.SignatureStatus) {
                    'SIGNED' { 'Đã ký Token (TC), CENM xác nhận' }
                    'ALREADY_SIGNED' { 'Đã có chữ ký TC' }
                    'SIGN_UNCONFIRMED' { 'Chưa xác nhận chữ ký cho tệp này; tiếp tục ký các tệp sau' }
                    'TOKEN_PERMISSION_DENIED' { 'CENM từ chối quyền ký của Token' }
                    default { "Chưa ký ($($check.SignatureStatus))" }
                }
                $signatureDetail = " | $signatureMessage"
            }
            $pdfDetail = if (-not $SignOnly) { " | Số PDF: $readNumber" }
            $signatureFailed = $Token -and $check.SignatureStatus -notin 'SIGNED','ALREADY_SIGNED'
            if ($signatureFailed -or (-not $SignOnly -and $check.Status -notin 'MATCH','SKIPPED_SIGNED')) {
                $kind = if ($signatureFailed -or $check.Status -eq 'MISMATCH') { 'ERROR' } else { 'EVENT' }
                Write-CenmAuditProgress $kind "$reference | Tệp $fileLabel | $message | Số CENM: $cenmNumber$pdfDetail$sourceDetail$signatureDetail$detail"
            }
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
        $Result.SignatureStatus = if ($tokenPermissionError) { 'TOKEN_PERMISSION_DENIED' }
            elseif ('SIGN_UNCONFIRMED' -in $signatures) { 'SIGN_UNCONFIRMED' }
            elseif ($signatures.Count -eq 1) { $signatures[0] }
            else { 'SEE_ATTACHMENT_CHECKS' }
        if ($tokenPermissionError) { $Result.Error = ConvertTo-CenmAuditCell $tokenPermissionError }
        if ($Totals) {
            $Totals.AlreadySigned += @($checks | Where-Object SignatureStatus -EQ 'ALREADY_SIGNED').Count
            if ($Token) {
                $Totals.SignedFiles += @($checks | Where-Object SignatureStatus -EQ 'SIGNED').Count
                $Totals.FailedFiles += @($checks | Where-Object SignatureStatus -NotIn @('SIGNED','ALREADY_SIGNED')).Count
            }
        }
        if (@($checks).Count -eq $attachments.files.Count) {
            Update-CenmAuditSignedDossier -Cache $Cache -Row $Row -Number $expectedNumber -Checks $checks
        }
    } catch {
        if ((Test-CenmCancelledRecord $_) -or (Test-CenmVerificationConnectionError $_) -or (Test-CenmAuditTokenPermissionNotice (Get-CenmErrorText $_))) { throw }
        $Result.Error = ConvertTo-CenmAuditCell (Get-CenmErrorText $_)
        Write-CenmAuditProgress ERROR "$reference | Lỗi đọc hồ sơ: $($Result.Error)"
    } finally {
        $dossierTimer.Stop()
        Write-CenmLog 'AUDIT_DOSSIER_TIMING' @{RowId=$Row.id;ElapsedMs=$dossierTimer.ElapsedMilliseconds;ObservedLoad=[bool]$selectionLoaded;SignedFromGrid=$signedFromGrid;Signature=$Result.SignatureStatus}
    }
}

function Invoke-CenmAudit {
    param([string]$SessionId, [int]$FromYear, [int]$ToYear, [string]$ReportPath, [string]$DownloadDirectory,
        [switch]$SignWithToken,[Security.SecureString]$TokenPin,[object[]]$RetryDossiers,[string]$CheckCachePath,[switch]$SignOnly,
        [int]$FirstMonth=1,[int]$LastMonth=12,[switch]$Resume,[switch]$ImportLegacy)
    if($Resume){. (Join-Path $PSScriptRoot 'cenm_audit_resume.ps1')}
    if (-not $SignOnly) { Initialize-CenmAuditOcr }
    $cache = Open-CenmAuditCheckCache $CheckCachePath
    if($Resume -and $ImportLegacy -and $SignOnly -and $FromYear -eq $ToYear){Import-CenmAuditLegacyResume $ReportPath $CheckCachePath $FromYear $FirstMonth $LastMonth}
    $existing=$Resume -and [IO.File]::Exists($ReportPath) -and (Get-Item -LiteralPath $ReportPath).Length -gt 0
    $fileMode=if($Resume -and [IO.File]::Exists($ReportPath)){[IO.FileMode]::Append}else{[IO.FileMode]::CreateNew}
    $stream = [IO.File]::Open($ReportPath, $fileMode, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    try {
        $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($true))
        $writer.AutoFlush = $true
        if(-not $existing){$writer.WriteLine('"Year","Period","Page","DossierId","DossierNumber","NotaryNumber","UploadStatus","ContentStatus","SignatureStatus","AttachmentNames","AttachmentChecks","Error","DossierDate"')}
        Write-CenmAuditProgress EVENT "Phạm vi $FromYear–$ToYear | Báo cáo: $ReportPath"
        $seen = [Collections.Generic.HashSet[string]]::new()
        $retryByPeriod = @{}
        foreach ($target in $RetryDossiers) {
            if (-not $retryByPeriod.ContainsKey($target.Period)) { $retryByPeriod[$target.Period] = @{} }
            $retryByPeriod[$target.Period][[string]$target.DossierId] = $target
        }
        if ($RetryDossiers) {
            $action = if ($SignOnly) { 'Chỉ ký Token và ghi trạng thái từng tệp.' }
                else { 'PDF sẽ được đọc lại, kể cả tệp đã có chữ ký TC.' }
            Write-CenmAuditProgress EVENT "Chạy lại $($RetryDossiers.Count) hồ sơ đã chọn từ lịch sử. $action"
        }
        $downloads = @{ NeedsReset = $false }
        $token = if ($SignWithToken -or $SignOnly) {
            if ($SignOnly) { Write-CenmAuditProgress EVENT 'Chế độ Chỉ ký Token (TC) đang bật. PDF để đối chiếu sau.' }
            else { Write-CenmAuditProgress EVENT 'Chế độ ký Token (TC) đang bật. Các tệp được ký với mọi kết quả đối chiếu PDF.' }
            if ($TokenPin) { Write-CenmAuditProgress EVENT 'Đã bật tự nhập PIN Viettel cho lượt ký này.' }
            [hashtable]::Synchronized(@{ Pin=$TokenPin; PinAttempted=$false; PinSubmitted=$false; Armed=$false; Results=@{}; Pending=@{} })
        }
        $totals = @{ MATCH = 0; MISMATCH = 0; NO_FILE = 0; SKIPPED_SIGNED = 0; REVIEW_DEFERRED = 0; REVIEW = 0; PeriodErrors = 0; RetryPending = 0; AlreadySigned = 0; SignedDossierSkips = 0; SignedFiles = 0; FailedFiles = 0 }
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
        $savedResume=if($Resume){Read-CenmStatusSnapshot ($ReportPath+'.progress')}
        $script:CenmResumeCompletedPeriods=@{}
        if($savedResume -and $savedResume.Scope -eq $resumeScope -and $savedResume.CompletedPeriods){foreach($property in $savedResume.CompletedPeriods.PSObject.Properties){if($property.Value){$script:CenmResumeCompletedPeriods[$property.Name]=$true}}}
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
                $periodProgress = @{ Count = 0 }
                $checkpoint = @{ Page = 1; Total = 0; Rows = ''; Period=$period }
                if($savedResume -and $savedResume.Scope -eq $resumeScope -and $savedResume.Period -eq $period){$checkpoint=@{Page=[int]$savedResume.Page;Total=[int]$savedResume.Total;Rows=[string]$savedResume.Rows;Period=$period}}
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
                                if ($seen.Contains([string]$row.id)) { continue }
                                if ($targets -and -not $targets.ContainsKey([string]$row.id)) { continue }
                                $result = Get-CenmAuditResult -Year $year -Period $period -Page $page -Row $row
                                if ($period -eq "$year" -and $result.DossierDate) { $result.Period = $result.DossierDate.Substring(3) }
                                $signedRecord = if ($SignOnly -and -not $RetryDossiers) {
                                    $signedKey = Get-CenmAuditSignedDossierKey $row
                                    if ($signedKey) { $cache.Signed[$signedKey] }
                                }
                                if ($signedRecord -and (-not $row.notaryNumber -or
                                    ($row.notaryNumber -replace '^0+(?=\d)', '') -eq ($signedRecord.Number -replace '^0+(?=\d)', ''))) {
                                    Set-CenmAuditCachedSignedResult -Result $result -Entry $signedRecord -Totals $totals
                                } else {
                                    Invoke-CenmAuditDossier -SessionId $SessionId -Row $row -Result $result -DownloadDirectory $DownloadDirectory -Position $position -Downloads $downloads -Token $token -Cache $cache -Totals $totals -ForceRead:([bool]$RetryDossiers) -SignOnly:$SignOnly
                                }
                                Write-CenmAuditRecord $writer $result
                                $null = $seen.Add([string]$row.id)
                                $periodProgress.Count++
                                $key = if ($result.ContentStatus -in 'MATCH','MISMATCH','NO_FILE','SKIPPED_SIGNED','REVIEW_DEFERRED') { $result.ContentStatus } else { 'REVIEW' }
                                $totals[$key]++
                                if($Resume){Save-CenmAuditResume $ReportPath $resumeScope $checkpoint $totals $seen.Count}
                                if ($showMeter) { Write-CenmAuditProgress METER "$($page-1)|$pageCount|$($seen.Count)|$($totals.SignedFiles)|$($totals.AlreadySigned)|$($totals.FailedFiles)|$($totals.NO_FILE)" }
                                if ($result.SignatureStatus -eq 'TOKEN_PERMISSION_DENIED') { throw $result.Error }
                            }
                            if ($showMeter) { Write-CenmAuditProgress METER "$page|$pageCount|$($seen.Count)|$($totals.SignedFiles)|$($totals.AlreadySigned)|$($totals.FailedFiles)|$($totals.NO_FILE)" }
                        }
                    }
                    Write-CenmAuditProgress EVENT "$rangeLabel đã xử lý xong | Đã ghi $($periodProgress.Count) hồ sơ."
                    if($Resume -and $totals.FailedFiles -eq $failedBefore -and $totals.REVIEW -eq $reviewBefore){$script:CenmResumeCompletedPeriods[[string]$period]=$true;Save-CenmAuditResume $ReportPath $resumeScope $checkpoint $totals $seen.Count}
                } catch {
                    if (Test-CenmCancelledRecord $_) { throw }
                    $totals.PeriodErrors++
                    $result = Get-CenmAuditResult -Year $year -Period $period
                    if ($period -eq "$year" -and $startMonth -eq $endMonth) { $result.Period = '{0:D2}/{1}' -f $startMonth,$year }
                    $result.UploadStatus = 'PERIOD_ERROR'
                    $periodError = Get-CenmErrorText $_
                    $result.Error = ConvertTo-CenmAuditCell $periodError
                    Write-CenmAuditRecord $writer $result
                    $nextStep = if (Test-CenmAuditTokenPermissionNotice $periodError) {
                        'CENM từ chối serial hoặc vai trò của Token. Kiểm tra USB Token và quyền ký trên CENM trước khi chạy lại.'
                    } elseif ($periodError -match 'CENM_RELOGIN_REQUIRED|khong the khoi phuc|Không thể khôi phục CENM|timed out') {
                        'Mất kết nối CENM sau khi thử khôi phục. Chạy lại phần này để tiếp tục.'
                    } else { (($periodError -split '[\r\n]')[0]) }
                    Write-CenmAuditProgress INCOMPLETE "$rangeLabel | $nextStep"
                    Write-CenmAuditProgress ERROR "$rangeLabel | Chi tiết: $($result.Error)"
                    if (Test-CenmAuditTokenPermissionNotice $periodError) { throw 'CENM từ chối quyền ký của Token cho phần này.' }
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
        if ($SignOnly) {
            Write-CenmAuditProgress EVENT "Tổng $($seen.Count) hồ sơ | PDF để đối chiếu sau: $($totals.REVIEW_DEFERRED) | Chưa có tệp: $($totals.NO_FILE) | Cần xử lý lại: $($totals.REVIEW) | Kỳ chưa hoàn tất: $($totals.PeriodErrors)"
        } else {
            Write-CenmAuditProgress EVENT "Tổng $($seen.Count) hồ sơ | Khớp: $($totals.MATCH) | Sai: $($totals.MISMATCH) | Chưa có tệp: $($totals.NO_FILE) | Bỏ qua PDF đã ký: $($totals.SKIPPED_SIGNED) | Cần xem lại: $($totals.REVIEW) | Kỳ chưa hoàn tất: $($totals.PeriodErrors)"
        }
        if ($cache.Hits) { Write-CenmAuditProgress EVENT "Đã dùng kết quả đối chiếu lưu sẵn cho $($cache.Hits) tệp." }
        if ($totals.SignedDossierSkips) { Write-CenmAuditProgress EVENT "Đã bỏ qua mở $($totals.SignedDossierSkips) hồ sơ đã ký theo lịch sử." }
        if ($token) {
            $signed = @($token.Results.Values | Where-Object { $_ -eq 'SIGNED' }).Count
            $unconfirmed = @($token.Results.Values | Where-Object { $_ -eq 'SIGN_UNCONFIRMED' }).Count
            Write-CenmAuditProgress EVENT "Token (TC): $signed tệp ký mới, $($totals.AlreadySigned) tệp đã có chữ ký TC, $unconfirmed tệp chưa xác nhận chữ ký. Chi tiết trong cột SignatureStatus và AttachmentChecks."
        } elseif ($totals.AlreadySigned) {
            Write-CenmAuditProgress EVENT "CENM xác nhận $($totals.AlreadySigned) tệp đã có chữ ký TC."
        }
        if ($totals.RetryPending) { Write-CenmAuditProgress EVENT "$($totals.RetryPending) hồ sơ đã chọn vẫn chờ chạy lại. Xem các dòng RETRY_PENDING trong CSV." }
        if ($totals.PeriodErrors) { throw "Còn $($totals.PeriodErrors) kỳ chưa kiểm tra hết. Xem các dòng PERIOD_ERROR trong CSV." }
        if($Resume){Save-CenmAuditResume $ReportPath $resumeScope $checkpoint $totals $seen.Count ($totals.FailedFiles -eq 0 -and $totals.RetryPending -eq 0 -and $totals.REVIEW -eq 0)}
    } finally {
        if ($writer) { $writer.Dispose() }
        $stream.Dispose()
    }
}
