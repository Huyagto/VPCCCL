function Enable-CenmAuditTokenLoopbackPermission {
    param([string]$SessionId)
    try {
        $null = Invoke-WebDriver POST "/session/$SessionId/goog/cdp/execute" @{
            cmd = 'Browser.setPermission'
            params = @{
                origin = 'https://hcm.cenm.vn'
                permission = @{ name = 'loopback-network' }
                setting = 'granted'
            }
        }
        Write-CenmLog 'AUDIT_TOKEN_LOOPBACK_GRANTED' @{ Origin='https://hcm.cenm.vn' }
    } catch {
        Write-CenmLog 'AUDIT_TOKEN_LOOPBACK_MANUAL' @{ Error=(Get-CenmErrorText $_) }
        Write-CenmAuditProgress ATTENTION 'Nếu Chrome hỏi quyền kết nối ứng dụng trên máy cho hcm.cenm.vn, hãy chọn Allow để dùng USB Token.'
    }
}

function Get-CenmViettelPinDialog {
    param([int[]]$Exclude=@())
    Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
    $names = @('viettel-ca_v6_mgr','viettel-ca_v6_certd','viettel-ca_token_agent','signplugin_viettel-ca_v5')
    $scope = [Windows.Automation.TreeScope]
    $root = [Windows.Automation.AutomationElement]::RootElement
    foreach ($process in @(Get-Process -Name $names -ErrorAction SilentlyContinue)) {
        try {
            if ($process.SessionId -ne (Get-Process -Id $PID).SessionId -or -not $process.Path) { continue }
            $owner = [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::ProcessIdProperty,$process.Id)
            foreach ($window in $root.FindAll($scope::Children,$owner)) {
                $handle = $window.Current.NativeWindowHandle
                if (-not $handle -or $handle -in $Exclude -or $window.Current.IsOffscreen -or
                    $window.Current.ControlType -ne [Windows.Automation.ControlType]::Window) { continue }
                $children = $window.FindAll($scope::Descendants,[Windows.Automation.Condition]::TrueCondition)
                $fields = @($children | Where-Object { $_.Current.IsPassword -and $_.Current.IsEnabled -and -not $_.Current.IsOffscreen -and $_.Current.ProcessId -eq $process.Id })
                if ($fields.Count -ne 1) { continue }
                $labels = @($window.Current.Name) + @($children | Where-Object { $_.Current.ControlType -eq [Windows.Automation.ControlType]::Text } | ForEach-Object { $_.Current.Name })
                $label = ($labels -join ' ').Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}','' -replace 'đ','d'
                if ($label -notmatch '(?i)\bpin\b' -and $label -notmatch '(?i)(token.*mat khau|mat khau.*token)') { continue }
                if ($label -match '(?i)change pin|new pin|reset pin|doi.*pin|pin moi|khoa.*pin|pin.*locked|wrong pin|pin.*incorrect|sai.*pin') { continue }
                $buttons = @($children | Where-Object {
                    $_.Current.ControlType -eq [Windows.Automation.ControlType]::Button -and $_.Current.IsEnabled -and -not $_.Current.IsOffscreen -and
                    $_.Current.ProcessId -eq $process.Id -and
                    (($_.Current.Name.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}','' -replace 'đ','d' -replace '&','').Trim() -match '^(ok|login|log in|xac nhan|dong y|dang nhap)$')
                })
                if ($buttons.Count -ne 1) { continue }
                $signature = Get-AuthenticodeSignature -LiteralPath $process.Path
                if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch '(?i)(?:^|,\s*)CN=Mobile-ID Technologies And Services Joint Stock Company(?:,|$)') { continue }
                [pscustomobject]@{ Handle=$handle; Field=$fields[0]; Button=$buttons[0] }
            }
        } catch [Windows.Automation.ElementNotAvailableException] {
            continue
        }
    }
}

function Set-CenmViettelNativePin {
    param($Field,[Security.SecureString]$Pin)
    if (-not ('CenmNativePinEdit' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Security;
using System.Text;

public static class CenmNativePinEdit {
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetClassName(IntPtr window, StringBuilder name, int size);
    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr window, out int process);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")]
    private static extern int GetWindowLong(IntPtr window, int index);
    [DllImport("user32.dll", EntryPoint = "SendMessageTimeoutW")]
    private static extern IntPtr SendMessageTimeout(IntPtr window, uint message, IntPtr wParam,
        IntPtr lParam, uint flags, uint milliseconds, out IntPtr result);

    public static bool SetEmptyPasswordEdit(IntPtr window, int expectedProcess, SecureString pin) {
        int owner;
        var name = new StringBuilder(128);
        if (window == IntPtr.Zero || GetWindowThreadProcessId(window, out owner) == 0 || owner != expectedProcess ||
            GetClassName(window, name, name.Capacity) == 0 || (GetWindowLong(window, -16) & 0x20) == 0) return false;
        string kind = name.ToString();
        if (kind != "Edit" && !kind.StartsWith("WindowsForms10.EDIT.", StringComparison.Ordinal)) return false;
        IntPtr result;
        if (SendMessageTimeout(window, 0x000E, IntPtr.Zero, IntPtr.Zero, 2, 1000, out result) == IntPtr.Zero ||
            result != IntPtr.Zero) return false;
        IntPtr data = Marshal.SecureStringToGlobalAllocUnicode(pin);
        try {
            return SendMessageTimeout(window, 0x000C, IntPtr.Zero, data, 2, 1000, out result) != IntPtr.Zero &&
                result != IntPtr.Zero;
        } finally { Marshal.ZeroFreeGlobalAllocUnicode(data); }
    }
}
'@
    }
    [CenmNativePinEdit]::SetEmptyPasswordEdit([IntPtr]$Field.Current.NativeWindowHandle,$Field.Current.ProcessId,$Pin)
}

function Wait-CenmViettelPinDialog {
    param([Security.SecureString]$Pin,[int[]]$Existing,$Signal,$State)
    while (-not $Signal.IsSet -and -not ($env:CENM_CANCEL_FILE -and [IO.File]::Exists($env:CENM_CANCEL_FILE))) {
        if (-not $State.Armed) { $null = $Signal.Wait(100); continue }
        $dialogs = @(Get-CenmViettelPinDialog -Exclude $Existing)
        if ($dialogs.Count -eq 1) {
            $edit = $null
            $button = $null
            if ($dialogs[0].Button.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern,[ref]$button)) {
                if ($Signal.IsSet -or ($env:CENM_CANCEL_FILE -and [IO.File]::Exists($env:CENM_CANCEL_FILE))) { return }
                # Submit at most once for this signing operation.
                $State.PinAttempted = $true
                $field = $dialogs[0].Field
                $filled = if ($field.Current.NativeWindowHandle) { Set-CenmViettelNativePin -Field $field -Pin $Pin } else { $false }
                if (-not $filled -and -not $field.Current.NativeWindowHandle -and
                    $field.TryGetCurrentPattern([Windows.Automation.ValuePattern]::Pattern,[ref]$edit) -and -not $edit.Current.IsReadOnly) {
                    $secret = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Pin)
                    try { $edit.SetValue([Runtime.InteropServices.Marshal]::PtrToStringBSTR($secret)); $filled = $true }
                    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($secret) }
                }
                if (-not $filled) { return }
                if (-not $Signal.IsSet -and -not ($env:CENM_CANCEL_FILE -and [IO.File]::Exists($env:CENM_CANCEL_FILE))) {
                    $button.Invoke()
                    $State.PinSubmitted = $true
                }
                return
            }
        }
        $null = $Signal.Wait(350)
    }
}

function Invoke-CenmAuditTokenSign {
    param([string]$SessionId,[string]$RowId,$Attachment,[string]$ExpectedNumber,$State)
    $key = ConvertTo-Json -InputObject @($RowId,$Attachment.id,$Attachment.name) -Compress
    if ($State.Results.ContainsKey($key)) { return $State.Results[$key] }
    if ($State.Paused) { return 'SIGNING_PAUSED' }
    if (-not $Attachment.id) { return 'ATTACHMENT_ID_UNAVAILABLE' }
    $State.PinAttempted = $false
    $State.PinSubmitted = $false
    $signal = $null
    $watcher = $null
    $pinTask = $null
    $submitted = $false
    $outcome = 'SIGN_NOT_STARTED'
    try {
        Assert-CenmNotCancelled
        $existing = @()
        if ($State.Pin -and -not $State.PinAttempted) {
            try { $existing = @(Get-CenmViettelPinDialog | ForEach-Object Handle) }
            catch { $existing = $null }
        }
        $target = Get-CenmAuditAttachmentControl -SessionId $SessionId -RowId $RowId -Attachment $Attachment -Action PrepareToken -ExpectedNumber $ExpectedNumber
        if ($target.state -eq 'SIGNED') { return 'ALREADY_SIGNED' }
        $modelWasClear = $false
        if ($target.state -eq 'NEED_MARK') {
            $toggle = $target.toggle.'element-6066-11e4-a52e-4f735466cecf'
            if (-not $toggle) { throw 'Cannot find the clickable control in column X' }
            $modelWasClear = [bool]$target.modelWasClear
            Assert-CenmNotCancelled
            Write-CenmAuditProgress STATUS 'Đang tích cột X và chờ CENM xác nhận đúng tệp…'
            $null = Invoke-WebDriver POST "/session/$SessionId/element/$toggle/click" @{}
            $markDeadline = [datetime]::UtcNow.AddSeconds(5)
            do {
                Assert-CenmNotCancelled
                $target = Get-CenmAuditAttachmentControl -SessionId $SessionId -RowId $RowId -Attachment $Attachment -Action VerifyTokenMark -ExpectedNumber $ExpectedNumber -AllowModelOnly:$modelWasClear
                if ($target.state -eq 'SIGNED') { return 'ALREADY_SIGNED' }
                if ($target.state -eq 'PREPARED') { break }
                Start-Sleep -Milliseconds 200
            } while ([datetime]::UtcNow -lt $markDeadline)
            if ($target.state -ne 'PREPARED') {
                throw "CENM chưa xác nhận dấu X ở đúng tệp. $($target.reason)"
            }
        }
        if ($target.state -ne 'PREPARED') { return 'SIGNATURE_STATE_UNKNOWN' }
        if ($State.Pin -and -not $State.PinAttempted -and $null -ne $existing) {
            try {
                $signal = [Threading.ManualResetEventSlim]::new()
                $watcher = [PowerShell]::Create()
                $null = $watcher.AddScript({
                    param($ModulePath,$Pin,$Existing,$Signal,$State)
                    . $ModulePath
                    Wait-CenmViettelPinDialog -Pin $Pin -Existing $Existing -Signal $Signal -State $State
                }).AddArgument((Join-Path $PSScriptRoot 'cenm_audit_token.ps1')).AddArgument($State.Pin).AddArgument($existing).AddArgument($signal).AddArgument($State)
                $pinTask = $watcher.BeginInvoke()
            } catch {
                Write-CenmAuditProgress EVENT 'Không khởi động được nhận diện PIN tự động. Nhập PIN trong cửa sổ Viettel nếu được yêu cầu.'
            }
        }
        Assert-CenmNotCancelled
        $target = Get-CenmAuditAttachmentControl -SessionId $SessionId -RowId $RowId -Attachment $Attachment -Action VerifyTokenMark -ExpectedNumber $ExpectedNumber -AllowModelOnly:$modelWasClear
        if ($target.state -eq 'SIGNED') { return 'ALREADY_SIGNED' }
        if ($target.state -ne 'PREPARED') { throw "Dấu X đã đổi trước khi ký. $($target.reason)" }
        $button = $target.button.'element-6066-11e4-a52e-4f735466cecf'
        if (-not $button) { throw 'Cannot find the Token (TC) signing button' }
        Write-CenmAuditProgress STATUS 'CENM đã xác nhận dấu X. Đang bấm K.số Token(TC)…'
        $submitted = $true
        $State.Results[$key] = 'SIGN_UNCONFIRMED'
        $State.Armed = $true
        try { $null = Invoke-WebDriver POST "/session/$SessionId/element/$button/click" @{} }
        catch {
            # The click may already have started the signing plugin.
            if (-not (Test-CenmVerificationConnectionError $_) -and $_.ErrorDetails.Message -notmatch 'unexpected alert open') { throw }
        }
        $deadline = [datetime]::UtcNow.AddSeconds(90)
        $requestedAttention = $false
        do {
            Assert-CenmNotCancelled
            try {
                $notice = Invoke-WebDriver GET "/session/$SessionId/alert/text"
                $plain = $notice.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}','' -replace 'đ','d'
                if ($plain.Trim() -match '^(da )?ky( so)?( tep| file| van ban)? thanh cong[.!]?$') {
                    $null = Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}
                } else {
                    if (-not $requestedAttention) {
                        Write-CenmAuditProgress ATTENTION 'CENM đang hiện thông báo ký. Hãy kiểm tra thông báo trong Chrome.'
                        $requestedAttention = $true
                    }
                    Start-Sleep -Milliseconds 750
                    continue
                }
            } catch {
                if ($_.ErrorDetails.Message -notmatch 'no such alert') { throw }
            }
            $mark = Get-CenmAuditAttachmentControl -SessionId $SessionId -RowId $RowId -Attachment $Attachment -Action TokenState -ExpectedNumber $ExpectedNumber
            if ($mark.state -eq 'SIGNED') {
                Select-CenmDossierRow -SessionId $SessionId -RowId $RowId -ForceReload
                Click-CenmNotarizationTab -SessionId $SessionId -QuickIfActive
                $saved = Get-CenmAuditAttachmentControl -SessionId $SessionId -RowId $RowId -Attachment $Attachment -Action TokenState -ExpectedNumber $ExpectedNumber
                if ($saved.state -eq 'SIGNED') { $outcome = 'SIGNED'; break }
            }
            Start-Sleep -Milliseconds 750
        } while ([datetime]::UtcNow -lt $deadline)
        if ($outcome -ne 'SIGNED') { $outcome = 'SIGN_UNCONFIRMED' }
    } catch {
        if (-not $submitted -and (Test-CenmCancelledRecord $_)) { throw }
        $outcome = if ($submitted) { 'SIGN_UNCONFIRMED' } else { 'SIGN_NOT_STARTED' }
        if (-not (Test-CenmCancelledRecord $_)) {
            Write-CenmAuditProgress EVENT ("Chi tiết ký Token: " + (((Get-CenmErrorText $_) -split '[\r\n]')[0]))
        }
    } finally {
        $State.Armed = $false
        if ($signal) { $signal.Set() }
        if ($pinTask) {
            try { $null = $watcher.EndInvoke($pinTask) } catch { }
            if ($watcher.HadErrors -or ($State.PinAttempted -and -not $State.PinSubmitted)) {
                Write-CenmAuditProgress EVENT 'Không xác nhận được việc điền PIN tự động. Kiểm tra cửa sổ Viettel nếu còn mở.'
            }
        }
        if ($watcher) { $watcher.Dispose() }
        if ($signal) { $signal.Dispose() }
    }
    if ($submitted) {
        $State.Results[$key] = $outcome
        if ($outcome -ne 'SIGNED') { $State.Paused = $true }
    }
    return $outcome
}
