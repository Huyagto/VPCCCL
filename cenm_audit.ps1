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
    const file = {name: record.ten || '', type: record.loai || '', id: record.id_file || ''};
    const duplicate = files.find(other => nameKey(other.name) === nameKey(file.name) &&
        (!other.type || !file.type || typeKey(other.type) === typeKey(file.type)) &&
        (!other.id || !file.id || other.id === file.id));
    if (!duplicate) files.push(file);
    else if (!duplicate.id) duplicate.id = file.id;
}
return { files };
'@
    Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{ script = $script; args = @($RowId) }
}

function Get-CenmAuditAttachmentControl {
    param([string]$SessionId, [string]$RowId, $Attachment,
        [ValidateSet('View','PrepareToken','VerifyTokenMark','TokenState')][string]$Action,[string]$ExpectedNumber,
        [switch]$AllowModelOnly)
    $script = @'
const [id, attachment, action, expected, allowModelOnly] = arguments;
if (String(window.b_so_id) !== id) throw new Error('Selected dossier changed');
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
const confirmed = candidates.find(row => {
    if (String(window.b_so_id) !== id) throw new Error('Selected dossier changed');
    if (action !== 'VerifyTokenMark') row.cells[0].click();
    if (String(window.b_so_id) !== id) throw new Error('Selected dossier changed');
    if (attachment.id) return selected('id_file') === attachment.id;
    return nameKey(selected('ten')) === nameKey(attachment.name) &&
        (!attachment.type || typeKey(selected('loai')) === typeKey(attachment.type));
});
if (!confirmed) {
    if (action === 'VerifyTokenMark') return { state:'MARK_PENDING', reason:'GridX has not retained the selected attachment ID' };
    throw new Error('Unable to confirm attachment selection');
}
const controls = [...document.querySelectorAll('button,input[type=button],input[type=submit],input[type=image],a,[role=button]')];
if (action !== 'View') {
    const plain = value => normalize(value).normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g,'d');
    const cc = document.getElementById('ctl00_ContentPlaceHolder1_so_cc')?.value.trim();
    if (!attachment.id || !/^\d+$/.test(expected) || !/^\d+$/.test(cc || '') ||
        cc.replace(/^0+(?=\d)/,'') !== expected.replace(/^0+(?=\d)/,''))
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
    if (action === 'TokenState') return { state:'UNSIGNED' };

    const button = controls.filter(el => el.getClientRects().length && !el.disabled &&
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
const buttons = controls
    .filter(el => el.getClientRects().length && !el.disabled &&
        [el.value, el.textContent, el.title, el.alt, el.getAttribute('aria-label')].some(label => normalize(label) === 'xem file'));
if (buttons.length !== 1) throw new Error('Unable to identify the Xem File button');
return buttons[0];
'@
    Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{ script = $script; args = @($RowId, $Attachment, $Action, $ExpectedNumber, [bool]$AllowModelOnly) }
}

function Get-CenmAuditViewButton {
    param([string]$SessionId, [string]$RowId, $Attachment)
    $element = Get-CenmAuditAttachmentControl -SessionId $SessionId -RowId $RowId -Attachment $Attachment -Action View
    $elementId = $element.'element-6066-11e4-a52e-4f735466cecf'
    if (-not $elementId) { throw 'WebDriver did not return the Xem File button.' }
    $elementId
}

function Save-CenmAuditViewedPdf {
    param([string]$SessionId, [string]$ButtonId, [string]$Directory)
    if (Get-ChildItem -LiteralPath $Directory -Force) { throw 'Download directory is not empty.' }
    $window = Invoke-WebDriver GET "/session/$SessionId/window"
    $url = Invoke-WebDriver GET "/session/$SessionId/url"
    $before = @(Invoke-WebDriver GET "/session/$SessionId/window/handles")
    try {
        $null = Invoke-WebDriver POST "/session/$SessionId/element/$ButtonId/click" @{}
        $limit = [datetime]::UtcNow.AddSeconds(20)
        do {
            Assert-CenmNotCancelled
            $downloads = @(Get-ChildItem -LiteralPath $Directory -File -Force)
            if ($downloads.Count -eq 1 -and $downloads[0].Extension -notin '.crdownload','.tmp' -and
                $downloads[0].Name -notlike '.com.google.Chrome.*') {
                return $downloads[0].FullName
            }
            Start-Sleep -Milliseconds 300
        } while ([datetime]::UtcNow -lt $limit)
        throw 'Xem File did not produce one completed download within 20 seconds.'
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

function ConvertTo-CenmAuditCell([string]$Value) {
    if ($Value -match '^[\s\x00-\x1f]*[=+@-]' -or $Value -match '^[\t\r\n]') { return "'$Value" }
    return $Value
}

function Write-CenmAuditProgress {
    param([ValidateSet('STATUS','EVENT','BROWSER','ATTENTION')][string]$Kind,[string]$Message)
    if ([Console]::IsOutputRedirected) {
        Write-Host ("CENMAUDIT|$Kind|" + ($Message -replace '[\r\n]+',' '))
    } else {
        Write-Host $Message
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

function Invoke-CenmAuditDossier {
    param([string]$SessionId,$Row,$Result,[string]$DownloadDirectory,$Position,$Downloads,$Token)
    $dateLabel = if ($Result.DossierDate) { "Ngày hồ sơ $($Result.DossierDate)" }
        else { "Chưa rõ ngày hồ sơ (tháng $($Result.Period))" }
    $reference = "$dateLabel | Hồ sơ $($Row.number) | Trang $($Result.Page)"
    Write-CenmAuditProgress STATUS "Đang đọc $reference…"
    if ($Token) { $Result.SignatureStatus = 'SKIPPED_UNVERIFIED' }
    Restore-CenmAuditDownloadPosition -SessionId $SessionId -DownloadDirectory $DownloadDirectory -Position $Position -Page $Result.Page -Downloads $Downloads
    try {
        Select-CenmDossierRow -SessionId $SessionId -RowId $Row.id -ForceReload
        Click-CenmNotarizationTab -SessionId $SessionId -QuickIfActive
        $expectedNumber = Get-CenmSelectedCC -SessionId $SessionId -RowId $Row.id
        $Result.NotaryNumber = ConvertTo-CenmAuditCell $expectedNumber
        $attachments = Get-CenmAuditAttachments -SessionId $SessionId -RowId $Row.id
        if (-not $attachments.files.Count) {
            $Result.UploadStatus = 'NOT_UPLOADED'
            $Result.ContentStatus = 'NO_FILE'
            if ($Token) { $Result.SignatureStatus = 'NO_FILE' }
            Write-CenmAuditProgress EVENT "$reference | Chưa có tệp đính kèm"
            return
        }

        $Result.UploadStatus = 'UPLOADED'
        $Result.AttachmentNames = ConvertTo-CenmAuditCell ($attachments.files.name -join ' | ')
        $checks = foreach ($attachment in $attachments.files) {
            Assert-CenmNotCancelled
            $fileLabel = if ($attachment.name) { $attachment.name } else { "Tệp $($attachment.id)" }
            Write-CenmAuditProgress STATUS "$reference | Đang mở $fileLabel"
            if ($Downloads.NeedsReset) {
                Restore-CenmAuditDownloadPosition -SessionId $SessionId -DownloadDirectory $DownloadDirectory -Position $Position -Page $Result.Page -Downloads $Downloads
                Select-CenmDossierRow -SessionId $SessionId -RowId $Row.id -ForceReload
                Click-CenmNotarizationTab -SessionId $SessionId -QuickIfActive
            }

            $check = [ordered]@{ Name = $attachment.name; Status = 'VIEW_UNAVAILABLE'; Numbers = @(); SignatureStatus = 'NOT_REQUESTED'; Error = '' }
            $pdf = $null
            try {
                $button = Get-CenmAuditViewButton -SessionId $SessionId -RowId $Row.id -Attachment $attachment
                try {
                    $pdf = Save-CenmAuditViewedPdf -SessionId $SessionId -ButtonId $button -Directory $DownloadDirectory
                } catch {
                    $Downloads.NeedsReset = $true
                    throw
                }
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
            $message = switch ($check.Status) {
                'MATCH' { 'KHỚP' }
                'MISMATCH' { 'SAI SỐ' }
                'NUMBER_NOT_FOUND' { 'Không đọc được số công chứng' }
                'AMBIGUOUS_NUMBER' { 'Các lần đọc số công chứng chưa thống nhất, cần xem lại PDF' }
                'EXPECTED_NUMBER_UNAVAILABLE' { 'CENM chưa có số công chứng để đối chiếu' }
                'NOT_PDF' { 'Tệp không phải PDF' }
                'OCR_ERROR' { 'Lỗi đọc PDF' }
                default { 'Chưa mở được tệp' }
            }
            $readNumber = if ($check.Numbers.Count) { $check.Numbers -join ', ' } else { 'chưa đọc được' }
            $cenmNumber = if ($expectedNumber) { $expectedNumber } else { 'chưa có số' }
            $detail = if ($check.Error) { ' | ' + (($check.Error -split '[\r\n]')[0]) } else { '' }
            $signatureDetail = ''
            if ($Token) {
                $check.SignatureStatus = 'SKIPPED_UNVERIFIED'
                if ($check.Status -eq 'MATCH') {
                    Write-CenmAuditProgress STATUS "$reference | Đang ký Token (TC) $fileLabel."
                    $check.SignatureStatus = Invoke-CenmAuditTokenSign -SessionId $SessionId -RowId $Row.id -Attachment $attachment -ExpectedNumber $expectedNumber -State $Token
                }
                $signatureMessage = switch ($check.SignatureStatus) {
                    'SIGNED' { 'Đã ký Token (TC), CENM xác nhận' }
                    'ALREADY_SIGNED' { 'Đã có chữ ký TC' }
                    'SKIPPED_UNVERIFIED' { 'Chưa ký vì PDF chưa đối chiếu khớp' }
                    'SIGN_UNCONFIRMED' { 'Chưa xác nhận chữ ký; tạm dừng ký các tệp tiếp theo' }
                    'SIGNING_PAUSED' { 'Tạm dừng ký sau lần ký chưa xác nhận' }
                    default { "Chưa ký ($($check.SignatureStatus))" }
                }
                $signatureDetail = " | $signatureMessage"
            }
            Write-CenmAuditProgress EVENT "$reference | Tệp $fileLabel | $message | Số CENM: $cenmNumber | Số PDF: $readNumber$signatureDetail$detail"
            [pscustomobject]$check
            if (Test-CenmCancelRequested) { break }
        }
        $statuses = @($checks.Status | Select-Object -Unique)
        $Result.ContentStatus = if ('MISMATCH' -in $statuses) { 'MISMATCH' }
            elseif ($statuses.Count -eq 1) { $statuses[0] }
            else { 'REVIEW_REQUIRED' }
        $Result.AttachmentChecks = ConvertTo-Json -InputObject @($checks) -Compress
        $signatures = @($checks.SignatureStatus | Select-Object -Unique)
        $Result.SignatureStatus = if ('SIGN_UNCONFIRMED' -in $signatures) { 'SIGN_UNCONFIRMED' }
            elseif ($signatures.Count -eq 1) { $signatures[0] }
            else { 'SEE_ATTACHMENT_CHECKS' }
    } catch {
        if ((Test-CenmCancelledRecord $_) -or (Test-CenmVerificationConnectionError $_)) { throw }
        $Result.Error = ConvertTo-CenmAuditCell (Get-CenmErrorText $_)
        Write-CenmAuditProgress EVENT "$reference | Lỗi đọc hồ sơ: $($Result.Error)"
    }
}

function Invoke-CenmAudit {
    param([string]$SessionId, [int]$FromYear, [int]$ToYear, [string]$ReportPath, [string]$DownloadDirectory,
        [switch]$SignWithToken,[Security.SecureString]$TokenPin)
    Initialize-CenmAuditOcr
    $stream = [IO.File]::Open($ReportPath, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::Read)
    try {
        $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($true))
        $writer.AutoFlush = $true
        $writer.WriteLine('"Year","Period","Page","DossierId","DossierNumber","NotaryNumber","UploadStatus","ContentStatus","SignatureStatus","AttachmentNames","AttachmentChecks","Error","DossierDate"')
        Write-CenmAuditProgress EVENT "Phạm vi $FromYear–$ToYear | Báo cáo: $ReportPath"
        $seen = [Collections.Generic.HashSet[string]]::new()
        $downloads = @{ NeedsReset = $false }
        $token = if ($SignWithToken) {
            Write-CenmAuditProgress EVENT 'Chế độ ký Token (TC) đang bật. Chỉ ký sau khi số trên PDF khớp số trên CENM.'
            [hashtable]::Synchronized(@{ Pin=$TokenPin; PinAttempted=$false; PinSubmitted=$false; Armed=$false; Paused=$false; Results=@{} })
        }
        $totals = @{ MATCH = 0; MISMATCH = 0; NO_FILE = 0; REVIEW = 0; PeriodErrors = 0 }
        for ($year = $FromYear; $year -le $ToYear; $year++) {
            Write-CenmAuditProgress EVENT "Bắt đầu năm $year ($($year-$FromYear+1)/$($ToYear-$FromYear+1))."
            for ($month = 1; $month -le 12; $month++) {
                Assert-CenmNotCancelled
                $period = '{0:D2}/{1:D4}' -f $month,$year
                $position = @{ DateFrom = "01/$period"; DateTo = ('{0:D2}/{1}' -f [datetime]::DaysInMonth($year,$month),$period) }
                $monthProgress = @{ Count = 0 }
                Write-CenmAuditProgress EVENT "Đang tải danh sách tháng $period…"
                try {
                    $null = Invoke-CenmReadWithRecovery -SessionId $SessionId -Number $period -Operation {
                        if ($downloads.NeedsReset) {
                            Reset-CenmAuditDownloadSession -SessionId $SessionId -Directory $DownloadDirectory
                            $downloads.NeedsReset = $false
                        }
                        $state = Set-CenmAuditPeriod -SessionId $SessionId -DateFrom $position.DateFrom -DateTo $position.DateTo
                        $pageCount = [int]$state.total
                        if ($pageCount -lt 1 -and @($state.rows).Count -eq 0) { return }
                        for ($page = 1; $page -le $pageCount; $page++) {
                            Assert-CenmNotCancelled
                            if ($page -gt 1) {
                                if ($downloads.NeedsReset) {
                                    Restore-CenmAuditDownloadPosition -SessionId $SessionId -DownloadDirectory $DownloadDirectory -Position $position -Page $page -Downloads $downloads
                                }
                                $state = Set-CenmListPage -SessionId $SessionId -Page $page
                            }
                            if ($state.total -ne $pageCount) { throw "Số trang tháng $period thay đổi trong lúc kiểm tra. Hãy kiểm tra lại tháng này." }
                            Write-CenmAuditProgress STATUS "Tháng $period | Trang $page/$pageCount | Đã ghi $($seen.Count) hồ sơ"
                            foreach ($row in $state.rows) {
                                Assert-CenmNotCancelled
                                if ($seen.Contains([string]$row.id)) { continue }
                                $result = Get-CenmAuditResult -Year $year -Period $period -Page $page -Row $row
                                Invoke-CenmAuditDossier -SessionId $SessionId -Row $row -Result $result -DownloadDirectory $DownloadDirectory -Position $position -Downloads $downloads -Token $token
                                Write-CenmAuditRecord $writer $result
                                $null = $seen.Add([string]$row.id)
                                $monthProgress.Count++
                                $key = if ($result.ContentStatus -in 'MATCH','MISMATCH','NO_FILE') { $result.ContentStatus } else { 'REVIEW' }
                                $totals[$key]++
                            }
                        }
                    }
                    Write-CenmAuditProgress EVENT "Xong tháng $period | Đã ghi $($monthProgress.Count) hồ sơ."
                } catch {
                    if (Test-CenmCancelledRecord $_) { throw }
                    $totals.PeriodErrors++
                    $result = Get-CenmAuditResult -Year $year -Period $period
                    $result.UploadStatus = 'PERIOD_ERROR'
                    $result.Error = ConvertTo-CenmAuditCell (Get-CenmErrorText $_)
                    Write-CenmAuditRecord $writer $result
                    Write-CenmAuditProgress EVENT "Tháng $period chưa kiểm tra hết | $($result.Error)"
                }
            }
            Write-CenmAuditProgress EVENT "Đã xử lý các tháng của năm $year | Tổng đã ghi $($seen.Count) hồ sơ."
        }
        Write-CenmAuditProgress EVENT "Tổng $($seen.Count) hồ sơ | Khớp: $($totals.MATCH) | Sai: $($totals.MISMATCH) | Chưa có tệp: $($totals.NO_FILE) | Cần xem lại: $($totals.REVIEW) | Tháng chưa hoàn tất: $($totals.PeriodErrors)"
        if ($token) {
            $signed = @($token.Results.Values | Where-Object { $_ -eq 'SIGNED' }).Count
            Write-CenmAuditProgress EVENT "Token (TC): $signed tệp đã ký và được CENM xác nhận. Chi tiết trong cột SignatureStatus và AttachmentChecks."
        }
        if ($totals.PeriodErrors) { throw "Còn $($totals.PeriodErrors) tháng chưa kiểm tra hết. Xem các dòng PERIOD_ERROR trong CSV." }
    } finally {
        if ($writer) { $writer.Dispose() }
        $stream.Dispose()
    }
}
