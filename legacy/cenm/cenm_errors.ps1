function New-CenmErrorInfo {
    param([string]$Message, [string]$BoxName, [string]$Dossier, [string]$File,
        [string]$Stage, [string]$LogPath, [string]$TechnicalDetail)
    if (-not $Message) { $Message = 'Chưa có thông báo chi tiết. Hãy xem log của lần chạy.' }
    $plain = ($Message.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}','') -replace '[đĐ]','d'
    $title = 'Không thể hoàn tất thao tác'
    $action = 'Xem chi tiết lỗi và kiểm tra hồ sơ trước khi chạy lại.'
    switch -Regex ($plain) {
        'chua khai bao ket noi|loi duong truyen|CENM_RELOGIN_REQUIRED|timeout|timed out|connection|ket noi' {
            $title = 'Kết nối CENM bị gián đoạn'
            $action = 'Kiểm tra mạng và bấm Xem Chrome ở dòng bị lỗi để kiểm tra đăng nhập.'
            break
        }
        'dang nhap|tai khoan|mat khau|login|password' {
            $title = 'Đăng nhập chưa hoàn tất'
            $action = 'Kiểm tra tài khoản, mật khẩu trên client và bấm Xem Chrome để xem thông báo của CENM.'
            break
        }
        'khong truy cap|khong tim thay.*thu muc|khong tim thay THUNG|drive|path.*not' {
            $title = 'Không truy cập được thư mục thùng'
            $action = 'Kiểm tra ổ đĩa, quyền truy cập và chọn lại đúng thư mục chứa thùng.'
            break
        }
        'PDF|30MB|ten file|ten .*khong|so CC|dinh kem|con \d+.*chua' {
            $title = 'Cần kiểm tra PDF hoặc hồ sơ'
            $action = 'Đối chiếu số thùng, Số CC, tên PDF và kết quả đã lưu trên Chrome trước khi chạy lại.'
            break
        }
    }
    return [pscustomobject]@{
        Title = $title; Message = $Message; Action = $action; Box = $BoxName
        Dossier = $Dossier; File = $File; Stage = $Stage; LogPath = $LogPath
        Detail = $TechnicalDetail; Time = [DateTimeOffset]::Now.ToString('o')
    }
}

function Format-CenmErrorInfo {
    param($Info)
    $lines = [Collections.Generic.List[string]]::new()
    $lines.Add([string]$Info.Title)
    $lines.Add('')
    if ($Info.Box) { $lines.Add('Thùng: ' + $Info.Box) }
    if ($Info.Dossier) { $lines.Add('Hồ sơ / Số CC: ' + $Info.Dossier) }
    if ($Info.File) { $lines.Add('PDF: ' + $Info.File) }
    if ($Info.Stage) { $lines.Add('Bước xử lý: ' + $Info.Stage) }
    $lines.Add('Thông báo: ' + $Info.Message)
    $lines.Add('')
    $lines.Add('Cách xử lý: ' + $Info.Action)
    if ($Info.LogPath) { $lines.Add(''); $lines.Add('Log: ' + $Info.LogPath) }
    if ($Info.Detail) { $lines.Add(''); $lines.Add('Chi tiết kỹ thuật:'); $lines.Add([string]$Info.Detail) }
    return $lines -join [Environment]::NewLine
}

function Show-CenmErrorDialog {
    param($Owner, $Info, [switch]$Simple)
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $errorForm = New-Object Windows.Forms.Form
    $errorForm.Text = 'CENM - Chi tiết lỗi'
    $errorForm.ClientSize = New-Object Drawing.Size(840,540)
    $errorForm.MinimumSize = New-Object Drawing.Size(650,420)
    $errorForm.StartPosition = 'CenterParent'
    $errorForm.Font = New-Object Drawing.Font('Segoe UI',11)
    $errorForm.Padding = New-Object Windows.Forms.Padding(18)
    $errorText = New-Object Windows.Forms.TextBox
    $errorText.Multiline = $true
    $errorText.ReadOnly = $true
    $errorText.WordWrap = $true
    $errorText.ScrollBars = 'Vertical'
    $errorText.Dock = 'Fill'
    $errorText.BackColor = [Drawing.Color]::FromArgb(255,247,247)
    $errorText.Text = Format-CenmErrorInfo $Info
    if ($Simple) {
        $errorForm.Text = $Info.Title
        $errorForm.ClientSize = New-Object Drawing.Size(640,330)
        $errorForm.MinimumSize = New-Object Drawing.Size(500,300)
        $summary = if ($Info.Box) { 'Thùng: ' + $Info.Box + [Environment]::NewLine + [Environment]::NewLine } else { '' }
        $errorText.Text = $summary + $Info.Message + [Environment]::NewLine + [Environment]::NewLine + $Info.Action
    }
    $buttons = New-Object Windows.Forms.FlowLayoutPanel
    $buttons.Dock = 'Bottom'
    $buttons.Height = 54
    $buttons.FlowDirection = 'RightToLeft'
    $close = New-Object Windows.Forms.Button
    $close.Text = 'Đóng'
    $close.Size = New-Object Drawing.Size(110,40)
    $close.DialogResult = 'Cancel'
    if ($Simple) { $close.Text = 'Đã hiểu' }
    $copy = New-Object Windows.Forms.Button
    $copy.Text = 'Sao chép lỗi'
    $copy.Size = New-Object Drawing.Size(150,40)
    $copy.Add_Click({ try { [Windows.Forms.Clipboard]::SetText($errorText.Text); $copy.Text = 'Đã sao chép' } catch { $copy.Text = 'Thử sao chép lại' } })
    $buttons.Controls.Add($close)
    if (-not $Simple) { $buttons.Controls.Add($copy) }
    $errorForm.Controls.AddRange(@($errorText,$buttons))
    $errorForm.CancelButton = $close
    try { $null = $errorForm.ShowDialog($Owner) } finally { $errorForm.Dispose() }
}
