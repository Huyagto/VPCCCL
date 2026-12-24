function ConvertTo-CenmDate([string]$Value) {
    $parsed = [datetime]::MinValue
    $valid = [datetime]::TryParseExact(
        $Value.Trim(), 'dd/MM/yyyy', [Globalization.CultureInfo]::InvariantCulture,
        [Globalization.DateTimeStyles]::None, [ref]$parsed)
    if (-not $valid) { throw "Ngay '$Value' khong hop le. Nhap dd/MM/yyyy, vi du 01/11/2026." }
    return $parsed
}

function Get-CenmSearchDatePasses {
    param([string]$NgayBatDau,[string]$NgayKetThuc)
    $start=ConvertTo-CenmDate $NgayBatDau
    $end=ConvertTo-CenmDate $NgayKetThuc
    if($start -gt $end){throw 'Ngay bat dau phai nho hon hoac bang ngay ket thuc.'}
    [pscustomobject]@{DateFrom=$start.ToString('dd/MM/yyyy');DateTo=$end.ToString('dd/MM/yyyy');Fallback=$false}
    for($offset=1;$offset -le 2;$offset++){
        foreach($direction in @('NEXT','PREVIOUS')){
            $day=if($direction -eq 'NEXT'){$end.AddDays($offset)}else{$start.AddDays(-$offset)}
            [pscustomobject]@{DateFrom=$day.ToString('dd/MM/yyyy');DateTo=$day.ToString('dd/MM/yyyy');Fallback=$true;Direction=$direction}
        }
    }
}

function Switch-CenmDossierWindow {
    param([Parameter(Mandatory)][string]$SessionId, [int]$WaitSeconds = 60)
    $deadline = (Get-Date).AddSeconds($WaitSeconds)
    $seenUrls = @()
    $openedMenus = @{}
    do {
        Assert-CenmNotCancelled
        $menuHandles = @()
        $handles = @(Invoke-WebDriver GET "/session/$SessionId/window/handles")
        foreach ($handle in $handles) {
            try {
                $null = Invoke-WebDriver POST "/session/$SessionId/window" @{ handle = $handle }
                $null = Invoke-WebDriver POST "/session/$SessionId/frame" @{ id = $null }
                $url = Invoke-WebDriver GET "/session/$SessionId/url"
                $seenUrls += $url
                if ($url -match '^https://hcm\.cenm\.vn/App_form/pcchs/pcchs_hs\.aspx(?:[?#]|$)') {
                    Write-Host "Da chuyen sang cua so Ho so cong chung: $url"
                    return
                }
                if ($url -match '^https://hcm\.cenm\.vn/menuM\.aspx(?:[?#]|$)' -and -not $openedMenus.ContainsKey([string]$handle)) {
                    $menuHandles += $handle
                }
            } catch {
                if ($_.ErrorDetails.Message -match 'no such window') { continue }
                throw
            }
        }
        # Search all existing windows before opening a replacement from the portal menu.
        foreach ($handle in $menuHandles) {
            Assert-CenmNotCancelled
            try {
                $null = Invoke-WebDriver POST "/session/$SessionId/window" @{ handle = $handle }
                $null = Invoke-WebDriver POST "/session/$SessionId/frame" @{ id = $null }
                $url = Invoke-WebDriver GET "/session/$SessionId/url"
                if ($url -notmatch '^https://hcm\.cenm\.vn/menuM\.aspx(?:[?#]|$)') { continue }
                $elements = @(Invoke-WebDriver POST "/session/$SessionId/elements" @{
                    using = 'css selector'; value = 'span[id="barG_pcchs_hs_st"]'
                })
                foreach ($element in $elements) {
                    $elementId = $element.'element-6066-11e4-a52e-4f735466cecf'
                    if (-not $elementId) { continue }
                    if (-not (Invoke-WebDriver GET "/session/$SessionId/element/$elementId/displayed")) { continue }
                    $null = Invoke-WebDriver POST "/session/$SessionId/element/$elementId/click" @{}
                    $openedMenus[[string]$handle] = $true
                    Write-Host 'Da mo lai Ho so cong chung tu menu CENM.'
                    break
                }
            } catch {
                if ($_.ErrorDetails.Message -match 'no such window|stale element reference|element click intercepted|element not interactable') { continue }
                throw
            }
        }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    throw "Khong tim thay cua so pcchs_hs.aspx. Cac URL da thay: $(($seenUrls | Select-Object -Unique) -join ', ')"
}

function Get-CenmBox {
    param(
        [string]$SoThung,
        [string]$RootPath = 'Y:\File scan cũ\NĂM 2023',
        [string]$FolderPath,
        [int]$Year=0
    )
    if($FolderPath){
        $selected=Get-Item -LiteralPath $FolderPath -ErrorAction Stop
        $plain=$selected.Name.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}',''
        if(-not $selected.PSIsContainer -or $plain -notmatch '^THUNG\s+(\d+)(?=\s|[-_(]|$)'){throw 'Thu muc khong phai THUNG hop le.'}
        $SoThung=$Matches[1];$RootPath=$selected.Parent.FullName
        $dateMatch=[regex]::Match($selected.Name,'(?<!\d)\d{1,2}\.\d{1,2}\.(\d{4})(?!\d)')
        if(-not $dateMatch.Success){throw 'Khong xac dinh duoc nam tu ten thung.'}
        $Year=[int]$dateMatch.Groups[1].Value
    }
    $SoThung = $SoThung.Trim()
    if ($SoThung -notmatch '^\d+$') { throw 'Chi nhap so thung, vi du 137.' }
    if (-not (Test-Path -LiteralPath $RootPath -PathType Container)) { throw "Khong truy cap duoc $RootPath" }
    $number = $SoThung.TrimStart('0')
    if (-not $number) { $number = '0' }
    $pattern = '^THUNG\s+0*' + [regex]::Escape($number) + '(?=\s|[-_(]|$)'
    $folders = @(Get-ChildItem -LiteralPath $RootPath -Directory | Where-Object {
        ($_.Name.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '') -match $pattern
    })
    if($Year){$folders=@($folders | Where-Object {
        $match=[regex]::Match($_.Name,'(?<!\d)\d{1,2}\.\d{1,2}\.(\d{4})(?!\d)')
        $match.Success -and [int]$match.Groups[1].Value -eq $Year
    })}
    if ($folders.Count -eq 0) { throw "Khong tim thay THUNG $SoThung trong $RootPath" }
    if ($folders.Count -gt 1) { throw "Co nhieu thu muc cung so thung: $(($folders.Name) -join '; ')" }
    $dates = [regex]::Matches($folders[0].Name, '(?<!\d)(\d{1,2})\.(\d{1,2})\.(\d{4})(?!\d)')
    if ($dates.Count -lt 1 -or $dates.Count -gt 2) { throw "Khong xac dinh duoc khoang ngay tu ten: $($folders[0].Name)" }
    $parsedDates = @($dates | ForEach-Object {
        [datetime]::new([int]$_.Groups[3].Value, [int]$_.Groups[2].Value, [int]$_.Groups[1].Value)
    })
    $start = $parsedDates[0]
    $end = $parsedDates[$parsedDates.Count - 1]
    if ($start -gt $end) { throw 'Khoang ngay trong ten thu muc bi dao nguoc.' }
    return [pscustomobject]@{
        SoThung = $SoThung
        Year = $start.Year
        Path = $folders[0].FullName
        Name = $folders[0].Name
        NgayBatDau = $start.ToString('dd/MM/yyyy')
        NgayKetThuc = $end.ToString('dd/MM/yyyy')
    }
}

function Open-CenmScanFolder {
    param([string]$Path = 'Y:\File scan cũ\NĂM 2023')
    if (-not (Test-Path -LiteralPath $Path -PathType Container)) {
        throw "Khong tim thay thu muc hoac o dia chua ket noi: $Path"
    }
    Start-Process -FilePath 'explorer.exe' -ArgumentList ('"{0}"' -f $Path)
    Write-Host "Da yeu cau mo thu muc: $Path"
}

function Wait-CenmPageIdle {
    param([Parameter(Mandatory)][string]$SessionId, [int]$WaitSeconds = 60, [switch]$ConfirmedSigningRefresh)
    $script = @'
function idle(win) {
    try {
        if (win.document.readyState !== 'complete') return false;
        const activity = win.__cenmActivity;
        if (activity && (activity.pending > 0 || Date.now() - activity.last < quietMilliseconds)) return false;
        if (win.Sys && win.Sys.WebForms && win.Sys.WebForms.PageRequestManager &&
            win.Sys.WebForms.PageRequestManager.getInstance().get_isInAsyncPostBack()) return false;
        for (let i = 0; i < win.frames.length; i++) if (!idle(win.frames[i])) return false;
    } catch (_) { /* Ignore inaccessible frames. */ }
    return true;
}
const quietMilliseconds = arguments[0];
return idle(window);
'@
    $quietMilliseconds = if ($ConfirmedSigningRefresh) { 250 } else { 1500 }
    if($ConfirmedSigningRefresh -and $env:CENM_AUDIT_TUNING_FILE -and [IO.File]::Exists($env:CENM_AUDIT_TUNING_FILE)){
        try{
            $profile=[IO.File]::ReadAllText($env:CENM_AUDIT_TUNING_FILE)|ConvertFrom-Json
            if([int]$profile.RefreshQuietMs -in 125,250){$quietMilliseconds=[int]$profile.RefreshQuietMs}
        }catch{}
    }
    if($ConfirmedSigningRefresh){$script:CenmLastSigningQuietMs=$quietMilliseconds}
    $pollMilliseconds = if ($ConfirmedSigningRefresh) { 150 } else { 500 }
    $deadline = (Get-Date).AddSeconds($WaitSeconds)
    do {
        Assert-CenmNotCancelled
        $idle = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{ script = $script; args = @($quietMilliseconds) }
        if ($idle) { return }
        Start-Sleep -Milliseconds $pollMilliseconds
    } while ((Get-Date) -lt $deadline)
    Write-CenmLog 'PAGE_IDLE_TIMEOUT' @{ WaitSeconds = $WaitSeconds }
    throw "CENM_RELOGIN_REQUIRED: Trang CENM chua tai xong sau $WaitSeconds giay. Can khoi phuc phien va doi chieu file da luu."
}

function Set-CenmAllUsers {
    param([Parameter(Mandatory)][string]$SessionId, [int]$WaitSeconds = 60)
    $script = @'
function find(win) {
    try {
        const el = win.document.getElementById('ctl00_ContentPlaceHolder1_klk');
        if (el && el.getClientRects().length && win.getComputedStyle(el).visibility !== 'hidden') return el;
        for (let i = 0; i < win.frames.length; i++) {
            const nested = find(win.frames[i]);
            if (nested) return nested;
        }
    } catch (_) { /* Ignore inaccessible frames. */ }
    return null;
}
const el = find(window);
if (!el) return {found: false};
const normalize = text => text.normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/\s/g, '').toLowerCase();
const label = () => normalize(el.textContent || '');
let clicked = false;
if (label() === 'nguoisd' && arguments[0]) {
    el.scrollIntoView({block: 'center'});
    el.click();
    clicked = true;
}
return {found: true, all: label() === 'tatca', label: el.textContent, clicked};
'@
    Wait-CenmPageIdle -SessionId $SessionId -WaitSeconds $WaitSeconds
    $deadline = (Get-Date).AddSeconds($WaitSeconds)
    $submitted = $false
    do {
        $state = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
            script = $script; args = @((-not $submitted))
        }
        if ($state.clicked) { $submitted = $true }
        if ($state.all) {
            Wait-CenmPageIdle -SessionId $SessionId -WaitSeconds $WaitSeconds
            $confirmed = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
                script = $script; args = @($false)
            }
            if ($confirmed.all) {
                Write-Host 'Da xac nhan che do Tat ca: ctl00_ContentPlaceHolder1_klk.'
                return
            }
        }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    throw "Khong chuyen duoc ctl00_ContentPlaceHolder1_klk sang Tat ca. Nhan hien tai: $($state.label)"
}

function Click-CenmNotarizationTab {
    param([Parameter(Mandatory)][string]$SessionId, [int]$WaitSeconds = 30, [switch]$QuickIfActive, [switch]$PageAlreadyIdle)
    $script = @'
function find(win) {
    try {
        const el = win.document.getElementById('ctl00_ContentPlaceHolder1_NPa_cc');
        if (el && el.getClientRects().length && !el.disabled &&
            win.getComputedStyle(el).visibility !== 'hidden') return el;
        for (let i = 0; i < win.frames.length; i++) {
            const nested = find(win.frames[i]);
            if (nested) return nested;
        }
    } catch (_) { /* Ignore frames from another origin. */ }
    return null;
}
const tab = find(window);
if (!tab) return {active: false, clicked: false};
const panel = tab.ownerDocument.getElementById(tab.getAttribute('paid'));
function active() {
    return /(?:^|\s)css_tab_ngang_ac(?:\s|$)/.test(tab.className) &&
        !!panel && panel.getClientRects().length > 0;
}
let clicked = false;
if (arguments[0] && !active()) {
    tab.scrollIntoView({block: 'center'});
    tab.click();
    clicked = true;
}
return {active: active(), clicked};
'@
    if (-not $PageAlreadyIdle) { Wait-CenmPageIdle -SessionId $SessionId }
    $deadline = (Get-Date).AddSeconds($WaitSeconds)
    $stableSince = $null
    $attempts = 0
    do {
        Assert-CenmNotCancelled
        $state = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
            script = $script; args = @(($attempts -lt 3))
        }
        if ($state.clicked) { $attempts++; $stableSince = $null }
        if ($state.active) {
            if ($QuickIfActive -and $attempts -eq 0) { return }
            if ($null -eq $stableSince) { $stableSince = Get-Date }
            if (((Get-Date) - $stableSince).TotalSeconds -ge 2) {
                if (-not $QuickIfActive) { Write-Host 'Da xac nhan tab Cong chung giu on dinh.' }
                return
            }
        } else {
            $stableSince = $null
            Wait-CenmPageIdle -SessionId $SessionId
        }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    throw 'Khong giu duoc tab Cong chung sau khi tai du lieu; da dung thu lai.'
}

function Set-CenmDateRange {
    param(
        [Parameter(Mandatory)][string]$SessionId,
        [Parameter(Mandatory)][string]$NgayBatDau,
        [Parameter(Mandatory)][string]$NgayKetThuc,
        [string]$ScanFolder = 'Y:\File scan cũ\NĂM 2023',
        [int]$WaitSeconds = 60
    )
    $startDate = ConvertTo-CenmDate $NgayBatDau
    $endDate = ConvertTo-CenmDate $NgayKetThuc
    if ($startDate -gt $endDate) { throw 'Ngay bat dau phai nho hon hoac bang ngay ket thuc.' }
    $values = @($startDate.ToString('dd/MM/yyyy'), $endDate.ToString('dd/MM/yyyy'))
    Switch-CenmDossierWindow -SessionId $SessionId -WaitSeconds $WaitSeconds
    # Folder access is automatic; do not open Explorer over the client.
    Write-Host 'Dang cho hai input NGAYD/NGAYC trong trang ho so...'

    # Search the page and same-origin frames; set both values before change handlers run.
    $script = @'
const values = arguments[0], apply = arguments[1];
const ids = ['ctl00_ContentPlaceHolder1_NGAYD', 'ctl00_ContentPlaceHolder1_NGAYC'];
function find(win, id) {
    try {
        const el = win.document.getElementById(id);
        if (el && el.getClientRects().length && !el.disabled) return el;
        for (let i = 0; i < win.frames.length; i++) {
            const nested = find(win.frames[i], id);
            if (nested) return nested;
        }
    } catch (_) { /* Ignore frames from another origin. */ }
    return null;
}
const inputs = ids.map(id => find(window, id));
if (inputs.some(el => !el)) return {ready: false};
if (apply) {
    // Track requests started by the date handlers before dispatching events.
    for (const win of new Set(inputs.map(el => el.ownerDocument.defaultView))) {
        if (!win.__cenmActivity) {
            const state = win.__cenmActivity = {pending: 0, last: Date.now(), started: 0};
            const originalSend = win.XMLHttpRequest.prototype.send;
            win.XMLHttpRequest.prototype.send = function(...args) {
                state.pending++;
                state.started++;
                state.last = Date.now();
                let finished = false;
                const finish = () => {
                    if (finished) return;
                    finished = true;
                    state.pending--;
                    state.last = Date.now();
                };
                this.addEventListener('loadend', finish, {once: true});
                try { return originalSend.apply(this, args); }
                catch (error) { finish(); throw error; }
            };
        }
        win.__cenmActivity.last = Date.now();
    }
    inputs.forEach((el, i) => {
        const setter = Object.getOwnPropertyDescriptor(el.ownerDocument.defaultView.HTMLInputElement.prototype, 'value').set;
        setter.call(el, values[i]);
    });
    inputs.forEach(el => {
        const EventType = el.ownerDocument.defaultView.Event;
        el.dispatchEvent(new EventType('input', {bubbles: true}));
        el.dispatchEvent(new EventType('change', {bubbles: true}));
    });
    // NGAYC filters records on blur, which can reset the selected tab.
    const end = inputs[1];
    const EventType = end.ownerDocument.defaultView.Event;
    end.dispatchEvent(new EventType('blur'));
}
return {ready: true, values: inputs.map(el => el.value)};
'@
    $deadline = (Get-Date).AddSeconds($WaitSeconds)
    do {
        $state = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
            script = $script; args = @($values, $false)
        }
        if ($state.ready) { break }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    if (-not $state.ready) { throw 'Khong tim thay hai o NGAYD/NGAYC sau khi mo Ho so cong chung.' }

    $null = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
        script = $script; args = @($values, $true)
    }
    # Finish the date filter and its callbacks before selecting the next tab.
    Wait-CenmPageIdle -SessionId $SessionId -WaitSeconds $WaitSeconds
    $deadline = (Get-Date).AddSeconds($WaitSeconds)
    do {
        $state = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{
            script = $script; args = @($values, $false)
        }
        if ($state.ready) {
            if ($state.values[0] -eq $values[0] -and $state.values[1] -eq $values[1]) {
                $script:CenmResumeDateFrom=$values[0]
                $script:CenmResumeDateTo=$values[1]
                Write-Host "Da dien Tu ngay $($values[0]) - Den ngay $($values[1])."
                return
            }
            throw "Trang da thay doi gia tri ngay: $($state.values -join ' - ')."
        }
        Start-Sleep -Milliseconds 500
    } while ((Get-Date) -lt $deadline)
    throw 'Khong doc lai duoc hai o ngay de xac nhan.'
}
