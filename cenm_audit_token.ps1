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
    param([int[]]$Exclude=@(),[IntPtr]$FocusedWindow=([IntPtr]::Zero),[switch]$AllowFocusedPin)
    Initialize-CenmViettelNativePin
    $sessionId = (Get-Process -Id $PID).SessionId
    $profile = ''
    if ($env:CENM_DATA_DIR) {
        try {
            $profilePath = Join-Path $env:CENM_DATA_DIR 'viettel-pin-dialog.txt'
            if ([IO.File]::Exists($profilePath)) { $profile = [IO.File]::ReadAllText($profilePath).Trim() }
            if ($profile -notmatch '^[A-F0-9]{64}:[A-F0-9]{64}$') { $profile = '' }
        } catch { }
    }
    $nativeDialogs = @([CenmNativePinEdit]::FindDialogs($profile,$FocusedWindow,[bool]$AllowFocusedPin) | Where-Object {
        $_.Handle.ToInt32() -notin $Exclude
    })
    $verifiedNative = @(foreach ($dialog in $nativeDialogs) {
        $process = Get-Process -Id $dialog.ProcessId -ErrorAction SilentlyContinue
        if ($process -and $process.SessionId -eq $sessionId -and
            ((Test-CenmViettelPinProcess $process) -or (Test-CenmApprovedYtsPinProcess $process $dialog))) {
            [pscustomobject]@{ Handle=$dialog.Handle.ToInt32(); Native=$dialog; ProcessId=$process.Id }
        }
    })
    if ($verifiedNative.Count) { return $verifiedNative }
    if ($FocusedWindow -ne [IntPtr]::Zero) { return }

    Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes
    $names = @('viettel-ca_v6_mgr','viettel-ca_v6_certd','viettel-ca_token_agent','signplugin_viettel-ca_v5')
    $scope = [Windows.Automation.TreeScope]
    $root = [Windows.Automation.AutomationElement]::RootElement
    foreach ($process in @(Get-Process -Name $names -ErrorAction SilentlyContinue)) {
        try {
            if ($process.SessionId -ne $sessionId -or -not $process.Path) { continue }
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
                    $_.Current.ControlType -eq [Windows.Automation.ControlType]::Button -and -not $_.Current.IsOffscreen -and
                    $_.Current.ProcessId -eq $process.Id -and
                    (($_.Current.Name.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}','' -replace 'đ','d' -replace '&','').Trim() -match '^(ok|login|log in|xac nhan|dong y|dang nhap)$')
                })
                if ($buttons.Count -ne 1) { continue }
                if (-not (Test-CenmViettelPinProcess $process)) { continue }
                [pscustomobject]@{ Handle=$handle; Field=$fields[0]; Button=$buttons[0] }
            }
        } catch [Windows.Automation.ElementNotAvailableException] {
            continue
        }
    }
}

function Test-CenmApprovedYtsPinProcess($Process,$Dialog) {
    if (-not $Dialog.StandardViettelPrompt -or $env:CENM_YTS_PIN_HASH -notmatch '^[A-F0-9]{64}$' -or
        -not ${env:ProgramFiles(x86)} -or -not $Process.Path) { return $false }
    $path = Join-Path ${env:ProgramFiles(x86)} 'YTS.Plugin\YTS.Plugin.exe'
    if ($Process.Path -ne $path) { return $false }
    try { return (Get-FileHash -LiteralPath $path -Algorithm SHA256 -ErrorAction Stop).Hash -eq $env:CENM_YTS_PIN_HASH }
    catch { return $false }
}

function Test-CenmViettelPinProcess($Process) {
    if (-not $Process.Path) { return $false }
    $signature = Get-AuthenticodeSignature -LiteralPath $Process.Path -ErrorAction SilentlyContinue
    return $signature.Status -eq 'Valid' -and
        $signature.SignerCertificate.Subject -match '(?i)(?:^|,\s*)CN=Mobile-ID Technologies And Services Joint Stock Company(?:,|$)'
}

function Initialize-CenmViettelNativePin {
    if (-not ('CenmNativePinEdit' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Security;
using System.Security.Cryptography;
using System.Text;

public static class CenmNativePinEdit {
    public sealed class Dialog {
        public IntPtr Handle { get; set; }
        public IntPtr Edit { get; set; }
        public IntPtr Login { get; set; }
        public int ProcessId { get; set; }
        public string Profile { get; set; }
        public bool StandardViettelPrompt { get; set; }
    }
    private delegate bool EnumWindow(IntPtr window, IntPtr state);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumWindow callback, IntPtr state);
    [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr window, EnumWindow callback, IntPtr state);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] private static extern bool IsWindowEnabled(IntPtr window);
    [DllImport("user32.dll")] private static extern bool IsChild(IntPtr parent, IntPtr child);
    [DllImport("user32.dll")] private static extern IntPtr GetForegroundWindow();
    [StructLayout(LayoutKind.Sequential)]
    private struct GuiThreadInfo {
        public int Size, Flags;
        public IntPtr Active, Focus, Capture, MenuOwner, MoveSize, Caret;
        public int Left, Top, Right, Bottom;
    }
    [DllImport("user32.dll")] private static extern bool GetGUIThreadInfo(uint thread, ref GuiThreadInfo info);
    [DllImport("user32.dll")] private static extern IntPtr GetWindow(IntPtr window, uint command);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowText(IntPtr window, StringBuilder text, int size);
    [DllImport("user32.dll")] private static extern IntPtr GetParent(IntPtr window);
    [DllImport("user32.dll")] private static extern int GetDlgCtrlID(IntPtr window);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetClassName(IntPtr window, StringBuilder name, int size);
    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr window, out int process);
    [DllImport("user32.dll", EntryPoint = "GetWindowLongW")]
    private static extern int GetWindowLong(IntPtr window, int index);
    [DllImport("user32.dll", EntryPoint = "SendMessageTimeoutW")]
    private static extern IntPtr SendMessageTimeout(IntPtr window, uint message, IntPtr wParam,
        IntPtr lParam, uint flags, uint milliseconds, out IntPtr result);
    [DllImport("user32.dll", EntryPoint = "SendMessageTimeoutW", CharSet = CharSet.Unicode)]
    private static extern IntPtr ReadMessageText(IntPtr window, uint message, IntPtr wParam,
        StringBuilder text, uint flags, uint milliseconds, out IntPtr result);

    private static bool Owns(IntPtr window, int expectedProcess) {
        int owner;
        return window != IntPtr.Zero && GetWindowThreadProcessId(window, out owner) != 0 && owner == expectedProcess;
    }

    private static string ClassName(IntPtr window) {
        var name = new StringBuilder(128);
        GetClassName(window, name, name.Capacity);
        return name.ToString();
    }

    private static string NormalizeLabel(string text) {
        var label = new StringBuilder();
        foreach (char c in text.ToLowerInvariant().Normalize(NormalizationForm.FormD))
            if (c != '&' && CharUnicodeInfo.GetUnicodeCategory(c) != UnicodeCategory.NonSpacingMark)
                label.Append(c == '\u0111' ? 'd' : c);
        return label.ToString().Trim();
    }

    private static string Label(IntPtr window) {
        var text = new StringBuilder(256);
        IntPtr result;
        if (ReadMessageText(window, 0x000D, (IntPtr)text.Capacity, text, 2, 300, out result) == IntPtr.Zero) return "";
        return NormalizeLabel(text.ToString());
    }

    private static string WindowTitle(IntPtr window) {
        var text = new StringBuilder(256);
        GetWindowText(window, text, text.Capacity);
        return NormalizeLabel(text.ToString());
    }

    private static bool IsPinPromptTitle(string label) {
        return label == "kiem tra ma pin" || label == "nhap ma pin" ||
            label == "xac thuc ma pin" || label == "check pin" ||
            label == "enter pin" || label == "verify pin";
    }

    private static bool IsPinWarning(string text) {
        return text.Contains("pin khong dung") || text.Contains("pin khong chinh xac") ||
            text.Contains("pin khong hop le") || text.Contains("sai ma pin") ||
            text.Contains("ma pin sai") || text.Contains("pin bi khoa") ||
            text.Contains("pin da bi khoa") || text.Contains("incorrect pin") ||
            text.Contains("wrong pin") || text.Contains("pin locked") || text.Contains("pin is locked") ||
            text.Contains("pin moi") || text.Contains("new pin") || text.Contains("reset pin") || text.Contains("doi ma pin");
    }

    private static string ProfileHash(string shape) {
        using (var hash = SHA256.Create())
            return BitConverter.ToString(hash.ComputeHash(Encoding.UTF8.GetBytes(shape))).Replace("-", "");
    }

    public static Dialog[] FindDialogs() {
        return FindDialogs("", IntPtr.Zero);
    }

    public static Dialog[] FindDialogs(string learnedProfile, IntPtr focusedWindow, bool allowFocusedPin = false) {
        var dialogs = new List<Dialog>();
        EnumWindows(delegate(IntPtr window, IntPtr state) {
            if (!IsWindowVisible(window)) return true;
            bool requested = focusedWindow != IntPtr.Zero && window == focusedWindow && window == GetForegroundWindow();
            bool foregroundCandidate = allowFocusedPin && window == GetForegroundWindow();
            if (focusedWindow != IntPtr.Zero && !requested) return true;
            string windowClass = ClassName(window);
            if (!requested && !foregroundCandidate && learnedProfile.Length == 0 &&
                windowClass != "#32770" && !windowClass.StartsWith("WindowsForms10.Window.", StringComparison.Ordinal)) return true;
            string title = WindowTitle(window).TrimEnd(':').Trim();
            if (IsPinWarning(title)) return true;
            string titleKey = (requested || foregroundCandidate || learnedProfile.Length > 0) ? ProfileHash(windowClass + "\n" + title) : "";
            bool learnedTitle = titleKey.Length > 0 && learnedProfile.StartsWith(titleKey + ":", StringComparison.Ordinal);
            if (!requested && !foregroundCandidate && !learnedTitle &&
                windowClass != "#32770" && !windowClass.StartsWith("WindowsForms10.Window.", StringComparison.Ordinal)) return true;
            int process;
            uint thread = GetWindowThreadProcessId(window, out process);
            if (thread == 0) return true;
            bool exactTitle = IsPinPromptTitle(title);
            IntPtr owner = GetWindow(window, 4); // GW_OWNER
            if (!requested && !learnedTitle && !exactTitle && !title.Contains("viettel") && window != GetForegroundWindow() &&
                (!Owns(owner, process) || IsWindowEnabled(owner))) return true;
            var fields = new List<IntPtr>();
            var buttons = new List<IntPtr>();
            bool pinLabel = false;
            bool viettelInstruction = false;
            bool pinWarning = false;
            EnumChildWindows(window, delegate(IntPtr child, IntPtr ignored) {
                if (!Owns(child, process) || !IsWindowVisible(child)) return true;
                string kind = ClassName(child);
                if ((kind == "Edit" || kind.StartsWith("WindowsForms10.EDIT.", StringComparison.Ordinal)) &&
                    IsWindowEnabled(child) && IsPasswordEdit(child))
                    fields.Add(child);
                if (IsLoginButton(child)) buttons.Add(child);
                if (kind == "Static" || kind.StartsWith("WindowsForms10.STATIC.", StringComparison.Ordinal)) {
                    string caption = Label(child).TrimEnd(':').Trim();
                    pinLabel |= caption == "ma pin" || caption == "pin" || IsPinPromptTitle(caption) ||
                        caption.Contains("kiem tra ma pin cua ban") || caption.Contains("nhap ma pin cua ban");
                    viettelInstruction |= caption == "bay gio can kiem tra ma pin cua ban";
                    pinWarning |= IsPinWarning(caption);
                }
                return true;
            }, IntPtr.Zero);
            if (fields.Count == 1 && buttons.Count == 1 && !pinWarning) {
                var gui = new GuiThreadInfo { Size = Marshal.SizeOf(typeof(GuiThreadInfo)) };
                bool focusedPin = foregroundCandidate && GetGUIThreadInfo(thread, ref gui) && gui.Focus == fields[0];
                string profile = titleKey.Length == 0 ? "" : titleKey + ":" +
                    ProfileHash(String.Join("\n", ClassName(fields[0]), ClassName(buttons[0]), Label(buttons[0])));
                if (requested || focusedPin || exactTitle || pinLabel || (learnedTitle && String.Equals(learnedProfile, profile, StringComparison.Ordinal)))
                    dialogs.Add(new Dialog { Handle = window, Edit = fields[0], Login = buttons[0], ProcessId = process, Profile = profile,
                        StandardViettelPrompt = windowClass == "#32770" && title == "kiem tra ma pin" &&
                            viettelInstruction && Label(buttons[0]) == "dang nhap" });
            }
            return true;
        }, IntPtr.Zero);
        return dialogs.ToArray();
    }

    public static bool CanLogin(Dialog dialog, int process) {
        return Owns(dialog.Handle, process) && Owns(dialog.Login, process) &&
            IsChild(dialog.Handle, dialog.Login) && IsWindowVisible(dialog.Handle) && IsWindowEnabled(dialog.Login) &&
            IsLoginButton(dialog.Login);
    }

    private static bool IsLoginButton(IntPtr window) {
        string kind = ClassName(window);
        if (kind != "Button" && !kind.StartsWith("WindowsForms10.BUTTON.", StringComparison.Ordinal)) return false;
        string text = Label(window);
        return text == "dang nhap" || text == "login" || text == "log in" || text == "ok" || text == "xac nhan";
    }

    public static bool ClickLogin(Dialog dialog, int process) {
        if (!CanLogin(dialog, process)) return false;
        IntPtr result;
        if (ClassName(dialog.Login) != "Button")
            return SendMessageTimeout(dialog.Login, 0x00F5, IntPtr.Zero, IntPtr.Zero, 2, 2000, out result) != IntPtr.Zero;
        IntPtr parent = GetParent(dialog.Login);
        int control = GetDlgCtrlID(dialog.Login);
        if (!Owns(parent, process) || control <= 0 || control > UInt16.MaxValue) return false;
        // BN_CLICKED sent to the verified button's parent works when the dialog is inactive.
        return SendMessageTimeout(parent, 0x0111, (IntPtr)control, dialog.Login, 2, 2000, out result) != IntPtr.Zero;
    }

    private static bool IsPasswordEdit(IntPtr window) {
        if ((GetWindowLong(window, -16) & 0x20) != 0) return true;
        IntPtr character;
        return SendMessageTimeout(window, 0x00D2, IntPtr.Zero, IntPtr.Zero, 2, 300, out character) != IntPtr.Zero &&
            character != IntPtr.Zero;
    }

    public static bool SetEmptyPasswordEdit(IntPtr window, int expectedProcess, SecureString pin) {
        if (!Owns(window, expectedProcess) || !IsWindowEnabled(window)) return false;
        string kind = ClassName(window);
        if ((kind != "Edit" && !kind.StartsWith("WindowsForms10.EDIT.", StringComparison.Ordinal)) || !IsPasswordEdit(window)) return false;
        IntPtr result;
        if (SendMessageTimeout(window, 0x000E, IntPtr.Zero, IntPtr.Zero, 2, 1000, out result) == IntPtr.Zero ||
            result != IntPtr.Zero) return false;
        IntPtr data = Marshal.SecureStringToGlobalAllocUnicode(pin);
        try {
            // Enter each character so the Viettel edit receives its normal input notifications.
            for (int i = 0; i < pin.Length; i++)
            {
                int character = (ushort)Marshal.ReadInt16(data, i * 2);
                if (SendMessageTimeout(window, 0x0102, (IntPtr)character, (IntPtr)1, 2, 300, out result) == IntPtr.Zero)
                    return false;
            }
            return SendMessageTimeout(window, 0x000E, IntPtr.Zero, IntPtr.Zero, 2, 300, out result) != IntPtr.Zero &&
                result.ToInt64() == pin.Length;
        } finally { Marshal.ZeroFreeGlobalAllocUnicode(data); }
    }
}
'@
    }
}

function Test-CenmAuditPinRequest {
    param([string]$Path,[datetime]$ArmedAt)
    if (-not $Path -or -not [IO.File]::Exists($Path)) { return $false }
    $writtenAt = [IO.File]::GetLastWriteTimeUtc($Path)
    $age = ([datetime]::UtcNow - $writtenAt).TotalSeconds
    return $writtenAt -ge $ArmedAt -and $age -ge 0 -and $age -le 12
}

function Wait-CenmViettelPinDialog {
    param([Security.SecureString]$Pin,[int[]]$Existing,$Signal,$State,[switch]$ManualOnly)
    while (-not $Signal.IsSet -and -not ($env:CENM_CANCEL_FILE -and [IO.File]::Exists($env:CENM_CANCEL_FILE))) {
        if (-not $State.Armed) { $null = $Signal.Wait(100); continue }
        $manual = Test-CenmAuditPinRequest -Path $env:CENM_PIN_REQUEST_FILE -ArmedAt $State.ArmedAt
        if ($ManualOnly -and -not $manual) { $null = $Signal.Wait(200); continue }
        $focused = 0L
        if ($manual) {
            try { $null = [long]::TryParse([IO.File]::ReadAllText($env:CENM_PIN_REQUEST_FILE).Trim(),[ref]$focused) } catch {}
        }
        $dialogs = if ($manual -and $focused -gt 0) { @(Get-CenmViettelPinDialog -FocusedWindow ([IntPtr]$focused)) }
            elseif ($manual) { @(Get-CenmViettelPinDialog) }
            else { @(Get-CenmViettelPinDialog -Exclude $Existing -AllowFocusedPin:([bool]$State.SigningPopupVisible)) }
        $dialogs = @($dialogs | Where-Object { $_ })
        if ($dialogs.Count -eq 1) {
            $edit = $null
            $dialog = $dialogs[0]
            if ($dialog) {
                if ($Signal.IsSet -or ($env:CENM_CANCEL_FILE -and [IO.File]::Exists($env:CENM_CANCEL_FILE))) { return }
                # Submit at most once for this signing operation.
                Initialize-CenmViettelNativePin
                if ($manual) {
                    try { [IO.File]::Delete($env:CENM_PIN_REQUEST_FILE) } catch {}
                    $State.ManualPinRequest = $true
                }
                $State.PinStage = if ($dialog.Native) { 'NATIVE_DIALOG_FOUND' } else { 'UI_AUTOMATION_DIALOG_FOUND' }
                $State.PinAttempted = $true
                $field = $dialog.Field
                $filled = if ($dialog.Native) {
                    [CenmNativePinEdit]::SetEmptyPasswordEdit($dialog.Native.Edit,$dialog.ProcessId,$Pin)
                } elseif ($field.Current.NativeWindowHandle) {
                    [CenmNativePinEdit]::SetEmptyPasswordEdit([IntPtr]$field.Current.NativeWindowHandle,$field.Current.ProcessId,$Pin)
                } else { $false }
                if (-not $filled -and -not $dialog.Native -and -not $field.Current.NativeWindowHandle -and
                    $field.TryGetCurrentPattern([Windows.Automation.ValuePattern]::Pattern,[ref]$edit) -and -not $edit.Current.IsReadOnly) {
                    $secret = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($Pin)
                    try { $edit.SetValue([Runtime.InteropServices.Marshal]::PtrToStringBSTR($secret)); $filled = $true }
                    finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($secret) }
                }
                if (-not $filled) { return }
                $State.PinStage = 'PIN_FILLED'
                # Viettel keeps Đăng nhập disabled until the password edit processes the change.
                $deadline = [datetime]::UtcNow.AddSeconds(3)
                do {
                    if ($Signal.IsSet -or ($env:CENM_CANCEL_FILE -and [IO.File]::Exists($env:CENM_CANCEL_FILE))) { return }
                    $button = $null
                    if ($dialog.Native) {
                        if ([CenmNativePinEdit]::CanLogin($dialog.Native,$dialog.ProcessId)) {
                            $State.PinSubmitted = [CenmNativePinEdit]::ClickLogin($dialog.Native,$dialog.ProcessId)
                            if ($State.PinSubmitted) { $State.PinStage = 'LOGIN_SENT' }
                            if ($State.PinSubmitted -and ($focused -gt 0 -or $State.SigningPopupVisible)) { $State.PinDialogProfile = $dialog.Native.Profile }
                            return
                        }
                    } elseif ($dialog.Button.Current.IsEnabled -and
                        $dialog.Button.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern,[ref]$button)) {
                        $button.Invoke()
                        $State.PinSubmitted = $true
                        $State.PinStage = 'LOGIN_SENT'
                        return
                    }
                    $null = $Signal.Wait(100)
                } while ([datetime]::UtcNow -lt $deadline)
                return
            }
        }
        $null = $Signal.Wait(350)
    }
}

function Invoke-CenmAuditTokenSign {
    param([string]$SessionId,[string]$RowId,$Attachment,[string]$ExpectedNumber,$State)
    # Audit and the parallel panel share the same physical USB Token.
    $tokenLock = [Threading.Mutex]::new($false, 'Local\CENMAudit-Viettel-Token')
    $owned = $false
    try {
        Write-CenmAuditProgress STATUS 'Đang chờ lượt dùng USB Token…'
        while (-not $owned) {
            Assert-CenmNotCancelled
            try { $owned = $tokenLock.WaitOne(250) } catch [Threading.AbandonedMutexException] { $owned = $true }
        }
        # Another Chrome may have signed this file while this one waited.
        Update-CenmAuditSignedDossierView -SessionId $SessionId -RowId $RowId
        return Invoke-CenmAuditTokenSignCore @PSBoundParameters
    } finally {
        if ($owned) { $tokenLock.ReleaseMutex() }
        $tokenLock.Dispose()
    }
}

function Invoke-CenmAuditTokenSignCore {
    param([string]$SessionId,[string]$RowId,$Attachment,[string]$ExpectedNumber,$State)
    $key = ConvertTo-Json -InputObject @($RowId,$Attachment.id,$Attachment.name) -Compress
    if ($State.Results.ContainsKey($key)) { return $State.Results[$key] }
    if (-not $Attachment.id) { return 'ATTACHMENT_ID_UNAVAILABLE' }
    $attempt = $State.Pending[$key]
    $outcome = 'SIGN_UNCONFIRMED'
    if (-not $attempt) {
        $attempt = @{ SuccessObserved = $false; PinAttempted = $false; Submissions = 0 }
        $outcome = Invoke-CenmAuditTokenSignAttempt @PSBoundParameters -Key $key -Attempt $attempt
    }
    if ($outcome -eq 'SIGN_UNCONFIRMED' -and -not (Test-CenmCancelRequested)) {
        $disableAutoPin = $attempt.PinAttempted
        try {
            Select-CenmDossierRow -SessionId $SessionId -RowId $RowId -ForceReload
            Click-CenmNotarizationTab -SessionId $SessionId -QuickIfActive
            $saved = Get-CenmAuditAttachmentControl -SessionId $SessionId -RowId $RowId -Attachment $Attachment -Action TokenState -ExpectedNumber $ExpectedNumber
            if ($saved.state -eq 'SIGNED') {
                $outcome = 'SIGNED'
            } elseif ($saved.state -eq 'UNSIGNED' -and -not $attempt.SuccessObserved -and
                $attempt.Submissions -lt 2 -and -not @(Get-CenmViettelPinDialog).Count) {
                Write-CenmAuditProgress EVENT "CENM chưa ghi dấu TC ký cho tệp $($Attachment.name). Đang thử ký lại một lần."
                if ($disableAutoPin) {
                    Write-CenmAuditProgress ATTENTION 'Nếu cửa sổ Viettel hỏi PIN trong lần thử lại, hãy nhập PIN trực tiếp.'
                }
                $retry = Invoke-CenmAuditTokenSignAttempt @PSBoundParameters -Key $key -Attempt $attempt -DisableAutoPin:$disableAutoPin
                if ($retry -in 'SIGNED','ALREADY_SIGNED') { $outcome = 'SIGNED' }
            }
        } catch {
            if ((Test-CenmCancelledRecord $_) -or (Test-CenmVerificationConnectionError $_) -or (Test-CenmAuditTokenPermissionNotice (Get-CenmErrorText $_))) { throw }
            Write-CenmAuditProgress EVENT ("Chưa thể thử lại Token: " + (((Get-CenmErrorText $_) -split '[\r\n]')[0]))
        }
    }
    if ($State.Pending.ContainsKey($key)) {
        $State.Results[$key] = $outcome
        $State.Pending.Remove($key)
    }
    if ($outcome -eq 'SIGNED' -and $State.PinDialogProfile -and $env:CENM_DATA_DIR) {
        try {
            [IO.File]::WriteAllText((Join-Path $env:CENM_DATA_DIR 'viettel-pin-dialog.txt'), $State.PinDialogProfile)
            Write-CenmAuditProgress STATUS 'Đã ghi nhớ mẫu hộp PIN Viettel cho các lần ký sau.'
        } catch { Write-CenmAuditProgress EVENT 'Chưa lưu được mẫu hộp PIN Viettel.' }
    }
    return $outcome
}

function Update-CenmAuditSignedDossierView {
    param([string]$SessionId,[string]$RowId)
    $refresh = @'
if (String(window.b_so_id) !== arguments[0] || typeof pcchs_hs_P_CHUYEN_HANG !== 'function') return { refreshed: false };
const activity = window.__cenmActivity;
const started = activity?.started;
if (window.b_choAct) clearTimeout(window.b_choAct);
pcchs_hs_P_CHUYEN_HANG(0);
return { refreshed: true, requestObserved: Number.isInteger(started) && activity.started > started };
'@
    $refreshState = Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{script=$refresh;args=@($RowId)}
    if ($refreshState.refreshed) {
        if (-not $refreshState.requestObserved) { Start-Sleep -Milliseconds 300 }
        Wait-CenmPageIdle -SessionId $SessionId -ConfirmedSigningRefresh:([bool]$refreshState.requestObserved)
    } else {
        Select-CenmDossierRow -SessionId $SessionId -RowId $RowId -ForceReload
    }
    Click-CenmNotarizationTab -SessionId $SessionId -QuickIfActive -PageAlreadyIdle:([bool]$refreshState.requestObserved)
}

function Invoke-CenmAuditTokenSignAttempt {
    param([string]$SessionId,[string]$RowId,$Attachment,[string]$ExpectedNumber,$State,[string]$Key,$Attempt,[switch]$DisableAutoPin)
    $State.PinAttempted = $false
    $State.PinSubmitted = $false
    $State.PinStage = 'WAITING_FOR_DIALOG'
    $State.ManualPinRequest = $false
    $State.PinDialogProfile = $null
    $State.SigningPopupVisible = $false
    $signal = $null
    $watcher = $null
    $pinTask = $null
    $submitted = $false
    $outcome = 'SIGN_NOT_STARTED'
    $timer = [Diagnostics.Stopwatch]::StartNew()
    try {
        Assert-CenmNotCancelled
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
        $existing = @()
        if ($State.Pin -and -not $DisableAutoPin) {
            try { $existing = @(Get-CenmViettelPinDialog | ForEach-Object Handle) }
            catch { $existing = $null }
            if ($existing.Count) {
                $State.PinStage = 'DIALOG_ALREADY_OPEN'
                Write-CenmAuditProgress STATUS 'Có hộp PIN Viettel mở từ trước. Nếu đang chờ ký tệp này, bấm Điền PIN.'
            }
        }
        if ($State.Pin -and $null -ne $existing -and (-not $DisableAutoPin -or $env:CENM_PIN_REQUEST_FILE)) {
            try {
                $signal = [Threading.ManualResetEventSlim]::new()
                $watcher = [PowerShell]::Create()
                $null = $watcher.AddScript({
                    param($ModulePath,$Pin,$Existing,$Signal,$State,$ManualOnly)
                    . $ModulePath
                    Wait-CenmViettelPinDialog -Pin $Pin -Existing $Existing -Signal $Signal -State $State -ManualOnly:$ManualOnly
                }).AddArgument((Join-Path $PSScriptRoot 'cenm_audit_token.ps1')).AddArgument($State.Pin).AddArgument($existing).AddArgument($signal).AddArgument($State).AddArgument([bool]$DisableAutoPin)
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
        $Attempt.Submissions++
        $State.Pending[$key] = $Attempt
        $script:CenmAuditSignAttempt = $Attempt
        $State.ArmedAt = [datetime]::UtcNow
        $State.Armed = $true
        try { $null = Invoke-WebDriver POST "/session/$SessionId/element/$button/click" @{} }
        catch {
            # The click may already have started the signing plugin.
            if ((Test-CenmVerificationConnectionError $_) -or $_.ErrorDetails.Message -notmatch 'unexpected alert open') { throw }
        }
        $deadline = [datetime]::UtcNow.AddSeconds(90)
        $quickPollUntil = [datetime]::UtcNow.AddSeconds(3)
        $requestedAttention = $false
        do {
            Assert-CenmNotCancelled
            try {
                $notice = Invoke-WebDriver GET "/session/$SessionId/alert/text"
                if (Test-CenmAuditTokenPermissionNotice $notice) { throw "CENM_TOKEN_PERMISSION: $notice" }
                if (Test-CenmRecoverableConnectionText -Text $notice) { throw "CENM_RELOGIN_REQUIRED: $notice" }
                if (([string]$notice).Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}', '' -match '^\s*Ky so that bai,\s*Kiem tra lai Thu muc YTS Log trong Roaming\s*-\s*Error\s*:\s*\d+\s*$') {
                    Write-CenmAuditProgress ERROR "Tệp $($Attachment.name) | $notice"
                    $null = Invoke-WebDriver POST "/session/$SessionId/alert/accept" @{}
                    break
                }
                if (-not (Close-CenmAuditSigningSuccessNotice -SessionId $SessionId -Text $notice)) {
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
            $mark = Get-CenmAuditAttachmentControl -SessionId $SessionId -RowId $RowId -Attachment $Attachment -Action TokenState -ExpectedNumber $ExpectedNumber -AlertAlreadyChecked
            $State.SigningPopupVisible = $mark.state -eq 'SIGNING_PENDING'
            if ($mark.state -eq 'SIGNED') {
                $Attempt.SuccessObserved = $true
                Update-CenmAuditSignedDossierView -SessionId $SessionId -RowId $RowId
                $saved = Get-CenmAuditAttachmentControl -SessionId $SessionId -RowId $RowId -Attachment $Attachment -Action TokenState -ExpectedNumber $ExpectedNumber
                if ($saved.state -eq 'SIGNED') { $outcome = 'SIGNED'; break }
            }
            $pollMilliseconds = if ([datetime]::UtcNow -lt $quickPollUntil) { 200 } else { 450 }
            Start-Sleep -Milliseconds $pollMilliseconds
        } while ([datetime]::UtcNow -lt $deadline)
        if ($outcome -ne 'SIGNED') { $outcome = 'SIGN_UNCONFIRMED' }
    } catch {
        if (-not $submitted -and (Test-CenmCancelledRecord $_)) { throw }
        if (Test-CenmAuditTokenPermissionNotice (Get-CenmErrorText $_)) {
            $outcome = 'TOKEN_PERMISSION_DENIED'
            throw
        }
        $outcome = if ($submitted) { 'SIGN_UNCONFIRMED' } else { 'SIGN_NOT_STARTED' }
        if (Test-CenmVerificationConnectionError $_) {
            Write-CenmAuditProgress EVENT "Mất kết nối khi ký tệp $($Attachment.name). Audit sẽ quay lại hồ sơ này sau khi kết nối."
            throw
        }
        if (-not (Test-CenmCancelledRecord $_)) {
            Write-CenmAuditProgress EVENT ("Chi tiết ký Token: " + (((Get-CenmErrorText $_) -split '[\r\n]')[0]))
        }
    } finally {
        if ($submitted) { $script:CenmAuditSignAttempt = $null }
        $State.Armed = $false
        if ($signal) { $signal.Set() }
        if ($pinTask) {
            try { $null = $watcher.EndInvoke($pinTask) } catch { }
            Write-CenmLog 'AUDIT_AUTO_PIN' @{ Stage=$State.PinStage; WatcherError=$watcher.HadErrors; ManualRequest=$State.ManualPinRequest }
            if ($State.PinStage -eq 'PIN_FILLED' -and -not $State.PinSubmitted) {
                Write-CenmAuditProgress EVENT 'Đã điền PIN, nhưng chưa bấm được Đăng nhập trong cửa sổ Viettel.'
            } elseif ($watcher.HadErrors -or ($State.PinAttempted -and -not $State.PinSubmitted)) {
                Write-CenmAuditProgress EVENT 'Đã nhận diện hoặc kiểm tra hộp thoại Viettel, nhưng chưa điền được PIN tự động.'
            } elseif ($State.PinSubmitted) {
                Write-CenmAuditProgress STATUS 'Đã gửi PIN vào hộp thoại Viettel.'
            } elseif ($submitted -and $outcome -eq 'SIGN_UNCONFIRMED' -and $State.PinStage -eq 'DIALOG_ALREADY_OPEN') {
                Write-CenmAuditProgress EVENT 'Hộp PIN Viettel đã mở từ trước. Khi lần ký đang chờ, bấm Điền PIN để dùng PIN đã lưu.'
            } elseif ($submitted -and $outcome -eq 'SIGN_UNCONFIRMED') {
                Write-CenmAuditProgress EVENT 'Ứng dụng chưa nhận diện được hộp thoại PIN Viettel mới trong lần ký này.'
            }
        }
        if ($State.PinAttempted) { $Attempt.PinAttempted = $true }
        if ($watcher) { $watcher.Dispose() }
        if ($signal) { $signal.Dispose() }
        if ($submitted) { Write-CenmLog 'AUDIT_TOKEN_TIMING' @{ Result=$outcome; ElapsedMs=$timer.ElapsedMilliseconds } }
    }
    return $outcome
}
