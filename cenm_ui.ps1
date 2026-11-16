function Show-CenmBoxDialog {
    param([string]$CompletedBox)
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $form = New-Object System.Windows.Forms.Form
    $form.Text = 'CENM - Chọn thùng hồ sơ'
    $form.ClientSize = New-Object System.Drawing.Size(520, 310)
    $form.StartPosition = 'CenterScreen'
    $form.FormBorderStyle = 'FixedDialog'
    $form.MaximizeBox = $false
    $form.MinimizeBox = $false
    $form.BackColor = [System.Drawing.Color]::White
    $form.Font = New-Object System.Drawing.Font('Segoe UI', 10)

    $title = New-Object System.Windows.Forms.Label
    $title.Text = 'Chọn thùng hồ sơ'
    $title.Location = New-Object System.Drawing.Point(24, 22)
    $title.Size = New-Object System.Drawing.Size(470, 32)
    $title.Font = New-Object System.Drawing.Font('Segoe UI', 17, [System.Drawing.FontStyle]::Bold)
    $form.Controls.Add($title)

    $hint = New-Object System.Windows.Forms.Label
    $hint.Text = 'Nhập số thùng, ví dụ 137. Không cần nhập chữ THÙNG.'
    if ($CompletedBox) { $hint.Text = "Đã kiểm tra xong. Nhập số thùng tiếp theo hoặc bấm Hủy." }
    $hint.Location = New-Object System.Drawing.Point(24, 67)
    $hint.Size = New-Object System.Drawing.Size(472, 26)
    $form.Controls.Add($hint)

    $boxInput = New-Object System.Windows.Forms.TextBox
    $boxInput.Location = New-Object System.Drawing.Point(24, 105)
    $boxInput.Size = New-Object System.Drawing.Size(472, 34)
    $boxInput.Font = New-Object System.Drawing.Font('Segoe UI', 15)
    $boxInput.MaxLength = 10
    $boxInput.AccessibleName = 'Số thùng'
    $form.Controls.Add($boxInput)

    $folder = New-Object System.Windows.Forms.Label
    $folder.Text = 'Thư mục: Y:\File scan cũ\NĂM 2023'
    $folder.Location = New-Object System.Drawing.Point(24, 151)
    $folder.Size = New-Object System.Drawing.Size(472, 24)
    $folder.ForeColor = [System.Drawing.Color]::DimGray
    $form.Controls.Add($folder)

    $errorLabel = New-Object System.Windows.Forms.Label
    $errorLabel.Location = New-Object System.Drawing.Point(24, 181)
    $errorLabel.Size = New-Object System.Drawing.Size(472, 50)
    $errorLabel.ForeColor = [System.Drawing.Color]::Firebrick
    $form.Controls.Add($errorLabel)

    $cancel = New-Object System.Windows.Forms.Button
    $cancel.Text = 'Hủy'
    $cancel.Location = New-Object System.Drawing.Point(260, 248)
    $cancel.Size = New-Object System.Drawing.Size(110, 38)
    $cancel.DialogResult = [System.Windows.Forms.DialogResult]::Cancel
    $form.Controls.Add($cancel)

    $start = New-Object System.Windows.Forms.Button
    $start.Text = 'Bắt đầu'
    $start.Location = New-Object System.Drawing.Point(382, 248)
    $start.Size = New-Object System.Drawing.Size(114, 38)
    $start.BackColor = [System.Drawing.Color]::FromArgb(0, 101, 179)
    $start.ForeColor = [System.Drawing.Color]::White
    $start.FlatStyle = 'Flat'
    $form.Controls.Add($start)
    $form.AcceptButton = $start
    $form.CancelButton = $cancel
    $start.Add_Click({
        $number = $boxInput.Text.Trim()
        if ($number -notmatch '^[0-9]+$') {
            $errorLabel.Text = 'Vui lòng chỉ nhập số thùng, ví dụ 137.'
            $boxInput.Focus()
            return
        }
        $start.Enabled = $false
        $form.UseWaitCursor = $true
        try {
            $null = Get-CenmBox -SoThung $number
            $form.Tag = $number
            $form.DialogResult = [System.Windows.Forms.DialogResult]::OK
            $form.Close()
        } catch {
            $errorLabel.Text = $_.Exception.Message
        } finally {
            $start.Enabled = $true
            $form.UseWaitCursor = $false
        }
    })
    $form.Add_Shown({ $boxInput.Focus() })
    try {
        if ($form.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return [string]$form.Tag }
        return $null
    } finally { $form.Dispose() }
}

function Show-CenmConnectionRetry {
    param([string]$Number, [string]$Stage = 'read')
    Add-Type -AssemblyName System.Windows.Forms
    $message = "Trang CENM đang báo lỗi kết nối khi kiểm tra hồ sơ $Number.`r`n`r`nHãy kiểm tra kết nối hoặc đăng nhập lại trong cửa sổ Chrome đang mở, rồi bấm Thử lại.`r`nScript chỉ kiểm tra lại, không xóa hoặc upload lại file. Bấm Hủy để dừng."
    if ($Stage -ne 'read') {
        $message = "Chưa xác định được kết quả thao tác $Stage cho Số CC $Number.`r`n`r`nBấm Thử lại để tiếp tục chờ xác nhận của yêu cầu đã gửi. Chương trình không gửi lại thao tác xóa/upload.`r`nNếu yêu cầu không hoàn tất, bấm Hủy và kiểm tra hồ sơ cùng log trước khi chạy lại."
    }
    $answer = [System.Windows.Forms.MessageBox]::Show($message, 'CENM - Tạm dừng kiểm tra',
        [System.Windows.Forms.MessageBoxButtons]::RetryCancel, [System.Windows.Forms.MessageBoxIcon]::Warning)
    return ($answer -eq [System.Windows.Forms.DialogResult]::Retry)
}

function Invoke-CenmBoxQueue {
    param([Parameter(Mandatory)][string]$SessionId, [Parameter(Mandatory)]$FirstBox)
    $currentBox = $FirstBox
    while ($null -ne $currentBox) {
        Write-CenmLog 'BOX_STARTED' @{ Name = $currentBox.Name; Folder = $currentBox.Path }
        Write-Host "Dang xu ly: $($currentBox.Name)"
        Set-CenmDateRange -SessionId $SessionId -NgayBatDau $currentBox.NgayBatDau -NgayKetThuc $currentBox.NgayKetThuc -ScanFolder $currentBox.Path
        Set-CenmAllUsers -SessionId $SessionId
        Click-CenmNotarizationTab -SessionId $SessionId
        # Returns after processing all pages and completing verification.
        Invoke-CenmSequentialFiles -SessionId $SessionId -Folder $currentBox.Path
        Write-Host "Da xu ly va kiem tra xong: $($currentBox.Name)"
        $nextNumber = Show-CenmBoxDialog -CompletedBox $currentBox.Name
        if (-not $nextNumber) { break }
        $currentBox = Get-CenmBox -SoThung $nextNumber
    }
    Write-Host 'Da ket thuc theo yeu cau nguoi dung.'
}
