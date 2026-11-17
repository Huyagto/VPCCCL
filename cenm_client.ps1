function Show-CenmClient {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Microsoft.VisualBasic
    [Windows.Forms.Application]::EnableVisualStyles()
    $root = Join-Path $env:LOCALAPPDATA 'CENMScan'
    $null = New-Item -ItemType Directory -Path $root -Force
    $savedPath = Join-Path $root 'credentials.xml'
    $form = New-Object Windows.Forms.Form
    $form.Text = 'CENM Scan - Quản lý upload hồ sơ'
    $versionFile = Join-Path $PSScriptRoot 'VERSION'
    if (Test-Path -LiteralPath $versionFile) { $form.Text = 'CENM Scan v' + [IO.File]::ReadAllText($versionFile).Trim() + ' - Quản lý upload hồ sơ' }
    $form.Font = New-Object Drawing.Font('Segoe UI',11)
    $form.AutoScaleMode = 'Dpi'
    $form.AutoScaleDimensions = New-Object Drawing.SizeF(96,96)
    $form.StartPosition = 'CenterScreen'
    $form.BackColor = [Drawing.Color]::FromArgb(243,246,250)
    $form.ForeColor = [Drawing.Color]::FromArgb(30,41,59)
    $form.ClientSize = New-Object Drawing.Size(1180,800)
    $form.MinimumSize = New-Object Drawing.Size(980,680)
    $form.MaximizeBox = $true
    $area = [Windows.Forms.Screen]::PrimaryScreen.WorkingArea
    $form.Size = New-Object Drawing.Size([Math]::Min($form.Width,$area.Width),[Math]::Min($form.Height,$area.Height))
    $layout = New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock = 'Fill'
    $layout.Padding = New-Object Windows.Forms.Padding(24)
    $layout.ColumnCount = 1
    $layout.RowCount = 5
    foreach ($height in @(78,132,88)) { $null = $layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$height))) }
    $null = $layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    $null = $layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',76)))
    $form.Controls.Add($layout)
    $header = New-Object Windows.Forms.TableLayoutPanel
    $header.Dock = 'Fill'
    $header.Margin = New-Object Windows.Forms.Padding(0)
    $header.ColumnCount = 2
    $header.RowCount = 2
    $null = $header.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    $null = $header.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',190)))
    $null = $header.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',46)))
    $null = $header.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    $title = New-Object Windows.Forms.Label
    $title.Text = 'Upload hồ sơ CENM'
    $title.Font = New-Object Drawing.Font('Segoe UI',22,[Drawing.FontStyle]::Bold)
    $title.Dock = 'Fill'
    $subtitle = New-Object Windows.Forms.Label
    $subtitle.Text = 'Chọn nhiều thùng và theo dõi số PDF đã upload ngay trong danh sách.'
    $subtitle.Dock = 'Fill'
    $subtitle.ForeColor = [Drawing.Color]::FromArgb(100,116,139)
    $header.Controls.Add($title,0,0)
    $header.Controls.Add($subtitle,0,1)
    $historyButton = New-Object Windows.Forms.Button
    $historyButton.Text = 'Lịch sử thùng'
    $historyButton.Dock = 'Fill'
    $historyButton.Margin = New-Object Windows.Forms.Padding(12,10,0,16)
    $header.Controls.Add($historyButton,1,0)
    $header.SetRowSpan($historyButton,2)
    $historyButton.Add_Click({ try { Show-CenmHistoryDialog -Owner $form } catch { & $showClientError $_ } })
    $layout.Controls.Add($header,0,0)
    $loginPanel = New-Object Windows.Forms.TableLayoutPanel
    $loginPanel.Dock = 'Fill'
    $loginPanel.BackColor = [Drawing.Color]::White
    $loginPanel.Padding = New-Object Windows.Forms.Padding(16,10,16,12)
    $loginPanel.ColumnCount = 3
    $loginPanel.RowCount = 3
    foreach ($width in @(39,39,22)) { $null = $loginPanel.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',$width))) }
    foreach ($height in @(30,25,42)) { $null = $loginPanel.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$height))) }
    $loginTitle = New-Object Windows.Forms.Label
    $loginTitle.Text = 'Thông tin đăng nhập'
    $loginTitle.Font = New-Object Drawing.Font('Segoe UI',12,[Drawing.FontStyle]::Bold)
    $loginTitle.Dock = 'Fill'
    $loginPanel.Controls.Add($loginTitle,0,0)
    $loginPanel.SetColumnSpan($loginTitle,3)
    $label = New-Object Windows.Forms.Label
    $label.Text = 'Tài khoản'
    $label.Dock = 'Fill'
    $passwordLabel = New-Object Windows.Forms.Label
    $passwordLabel.Text = 'Mật khẩu'
    $passwordLabel.Dock = 'Fill'
    $loginPanel.Controls.Add($label,0,1)
    $loginPanel.Controls.Add($passwordLabel,1,1)
    $user = New-Object Windows.Forms.TextBox
    $user.Dock = 'Fill'
    $user.Margin = New-Object Windows.Forms.Padding(3,3,20,3)
    $pass = New-Object Windows.Forms.TextBox
    $pass.Dock = 'Fill'
    $pass.Margin = New-Object Windows.Forms.Padding(3,3,20,3)
    $pass.UseSystemPasswordChar = $true
    $remember = New-Object Windows.Forms.CheckBox
    $remember.Text = 'Ghi nhớ đăng nhập'
    $remember.Checked = $true
    $remember.Dock = 'Fill'
    $loginPanel.Controls.Add($user,0,2)
    $loginPanel.Controls.Add($pass,1,2)
    $loginPanel.Controls.Add($remember,2,2)
    $layout.Controls.Add($loginPanel,0,1)
    if (Test-Path -LiteralPath $savedPath) {
        try { $saved = Import-Clixml -LiteralPath $savedPath; $user.Text = $saved.UserName; $pass.Text = $saved.GetNetworkCredential().Password; $saved = $null } catch { }
    }
    $toolbar = New-Object Windows.Forms.Panel
    $toolbar.Dock = 'Fill'
    $listTitle = New-Object Windows.Forms.Label
    $listTitle.Text = 'Danh sách thùng'
    $listTitle.Font = New-Object Drawing.Font('Segoe UI',14,[Drawing.FontStyle]::Bold)
    $listTitle.SetBounds(0,17,300,30)
    $hint = New-Object Windows.Forms.Label
    $hint.Text = 'Bấm vào một dòng để chọn thư mục và nhập số thùng. Chạy từ trên xuống.'
    $hint.ForeColor = [Drawing.Color]::FromArgb(100,116,139)
    $hint.SetBounds(0,51,1000,28)
    $add = New-Object Windows.Forms.Button
    $add.Text = '+ Thêm dòng'
    $add.Size = New-Object Drawing.Size(145,40)
    $remove = New-Object Windows.Forms.Button
    $remove.Text = 'Bỏ dòng đã chọn'
    $remove.Size = New-Object Drawing.Size(170,40)
    $actions = New-Object Windows.Forms.FlowLayoutPanel
    $actions.Dock = 'Right'
    $actions.Width = 335
    $actions.Padding = New-Object Windows.Forms.Padding(0,12,0,0)
    $actions.Controls.AddRange(@($add,$remove))
    $toolbar.Controls.AddRange(@($listTitle,$hint,$actions))
    $layout.Controls.Add($toolbar,0,2)
    $grid = New-Object Windows.Forms.DataGridView
    $grid.Dock = 'Fill'
    $grid.Margin = New-Object Windows.Forms.Padding(0)
    $grid.AllowUserToAddRows = $false
    $grid.AllowUserToDeleteRows = $false
    $grid.AllowUserToResizeRows = $false
    $grid.ReadOnly = $true
    $grid.RowHeadersVisible = $false
    $grid.AutoSizeColumnsMode = 'None'
    $grid.SelectionMode = 'FullRowSelect'
    $grid.MultiSelect = $false
    $grid.BackgroundColor = [Drawing.Color]::White
    $grid.BorderStyle = 'None'
    $grid.CellBorderStyle = 'SingleHorizontal'
    $grid.GridColor = [Drawing.Color]::FromArgb(226,232,240)
    $grid.EnableHeadersVisualStyles = $false
    $grid.ColumnHeadersHeightSizeMode = 'DisableResizing'
    $grid.ColumnHeadersHeight = 48
    $grid.ColumnHeadersDefaultCellStyle.BackColor = [Drawing.Color]::FromArgb(226,232,240)
    $grid.ColumnHeadersDefaultCellStyle.ForeColor = [Drawing.Color]::FromArgb(51,65,85)
    $grid.ColumnHeadersDefaultCellStyle.Font = New-Object Drawing.Font('Segoe UI',11,[Drawing.FontStyle]::Bold)
    $grid.ColumnHeadersDefaultCellStyle.SelectionBackColor = $grid.ColumnHeadersDefaultCellStyle.BackColor
    $grid.DefaultCellStyle.Padding = New-Object Windows.Forms.Padding(12,0,12,0)
    $grid.DefaultCellStyle.SelectionBackColor = [Drawing.Color]::FromArgb(219,234,254)
    $grid.DefaultCellStyle.SelectionForeColor = [Drawing.Color]::FromArgb(30,64,175)
    $grid.AlternatingRowsDefaultCellStyle.BackColor = [Drawing.Color]::FromArgb(248,250,252)
    $grid.RowTemplate.Height = 44
    $null = $grid.Columns.Add('Number','Số thùng')
    $null = $grid.Columns.Add('Folder','Thư mục hồ sơ')
    $null = $grid.Columns.Add('Status','Trạng thái')
    $null = $grid.Columns.Add('Uploaded','PDF đã upload / Tổng')
    $grid.Columns['Number'].FillWeight = 55
    $grid.Columns['Number'].MinimumWidth = 100
    $grid.Columns['Folder'].FillWeight = 210
    $grid.Columns['Folder'].MinimumWidth = 260
    $grid.Columns['Status'].FillWeight = 90
    $grid.Columns['Status'].MinimumWidth = 140
    $grid.Columns['Uploaded'].FillWeight = 105
    $grid.Columns['Uploaded'].MinimumWidth = 210
    $grid.Columns['Uploaded'].DefaultCellStyle.Alignment = 'MiddleCenter'
    $grid.Columns['Uploaded'].DefaultCellStyle.Font = New-Object Drawing.Font('Segoe UI',12,[Drawing.FontStyle]::Bold)
    $grid.Columns['Uploaded'].DefaultCellStyle.ForeColor = [Drawing.Color]::FromArgb(29,78,216)
    $viewColumn = New-Object Windows.Forms.DataGridViewButtonColumn
    $viewColumn.Name = 'Browser'
    $viewColumn.HeaderText = 'Chrome'
    $viewColumn.Text = 'Xem Chrome'
    $viewColumn.UseColumnTextForButtonValue = $false
    $viewColumn.MinimumWidth = 135
    $viewColumn.FillWeight = 65
    $null = $grid.Columns.Add($viewColumn)
    $grid.AutoSizeColumnsMode = 'Fill'
    foreach ($column in $grid.Columns) { $column.SortMode = 'NotSortable' }
    1..10 | ForEach-Object { $null = $grid.Rows.Add('','Bấm để chọn thư mục...','Chưa chọn','—','Xem Chrome') }
    $layout.Controls.Add($grid,0,3)
    $footer = New-Object Windows.Forms.TableLayoutPanel
    $footer.Dock = 'Fill'
    $footer.Margin = New-Object Windows.Forms.Padding(0,16,0,0)
    $footer.ColumnCount = 2
    $footer.RowCount = 1
    $null = $footer.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    $null = $footer.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',220)))
    $start = New-Object Windows.Forms.Button
    $start.Text = 'Bắt đầu'
    $start.Dock = 'Top'
    $start.Height = 56
    $start.Margin = New-Object Windows.Forms.Padding(16,0,0,0)
    $start.Font = New-Object Drawing.Font('Segoe UI',12,[Drawing.FontStyle]::Bold)
    $start.BackColor = [Drawing.Color]::FromArgb(37,99,235)
    $start.ForeColor = [Drawing.Color]::White
    $start.FlatStyle = 'Flat'
    $start.FlatAppearance.BorderSize = 0
    $footer.Controls.Add($start,1,0)
    $layout.Controls.Add($footer,0,4)
    foreach ($button in @($add,$remove,$historyButton)) {
        $button.FlatStyle = 'Flat'
        $button.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(203,213,225)
        $button.BackColor = [Drawing.Color]::White
        $button.Cursor = 'Hand'
    }
    $start.Cursor = 'Hand'
    $grid.Add_CellFormatting({
        param($sender,$e)
        if ($e.ColumnIndex -eq 2 -and $null -ne $e.Value) {
            $e.CellStyle.ForeColor = switch ([string]$e.Value) {
                'Hoàn tất' { [Drawing.Color]::FromArgb(21,128,61) }
                'Lỗi' { [Drawing.Color]::FromArgb(185,28,28) }
                'Đang xử lý' { [Drawing.Color]::FromArgb(29,78,216) }
                default { [Drawing.Color]::FromArgb(100,116,139) }
            }
        }
    })
    $state = @{ Process = $null; Rows = @(); RunPath = $null; StatusPath = $null; Browsers = @{}; ErrorInfo = $null; ErrorKey = $null; LastMessage = '' }
    $showErrorInfo = {
        param($Info)
        $key = $Info.Message + '|' + $Info.Box + '|' + $Info.File
        $state.ErrorInfo = $Info
        if ($state.ErrorKey -eq $key) { return }
        $state.ErrorKey = $key
        if ($timer) { $timer.Stop() }
        try { Show-CenmErrorDialog -Owner $form -Info $Info -Simple }
        finally { if ($timer -and -not $form.IsDisposed) { $timer.Start() } }
    }
    $showClientError = {
        param($Record)
        $state.ErrorKey = $null
        & $showErrorInfo (New-CenmErrorInfo -Message (Get-CenmErrorText $Record) -TechnicalDetail $Record.ScriptStackTrace)
    }
    $add.Add_Click({ $null = $grid.Rows.Add('','Bấm để chọn thư mục...','Chưa chọn','—','Xem Chrome') })
    $remove.Add_Click({ foreach ($row in @($grid.SelectedRows)) { $grid.Rows.Remove($row) } })
    $grid.Add_CellClick({
        param($sender,$eventArgs)
        if ($eventArgs.RowIndex -lt 0) { return }
        $row = $grid.Rows[$eventArgs.RowIndex]
        if ($eventArgs.ColumnIndex -eq 2 -and $row.Cells[2].Tag) {
            Show-CenmErrorDialog -Owner $form -Info $row.Cells[2].Tag -Simple
            return
        }
        if ($eventArgs.ColumnIndex -eq $grid.Columns['Browser'].Index) {
            $browser = $row.Cells['Browser'].Tag
            if (-not $browser) { $null = [Windows.Forms.MessageBox]::Show($form,'Chrome sẽ sẵn sàng khi bắt đầu xử lý dòng này.','CENM','OK','Information'); return }
            $show = -not $browser.Visible
            if (Set-CenmChromeVisible -Browser $browser -Visible $show -Activate:$show) {
                $browser.Visible = $show
                $row.Cells['Browser'].Value = if ($show) { 'Ẩn Chrome' } else { 'Xem Chrome' }
            } else { $null = [Windows.Forms.MessageBox]::Show($form,'Cửa sổ Chrome của dòng này đã đóng.','CENM','OK','Information') }
            return
        }
        if ($state.Process) { return }
        $picker = New-Object Windows.Forms.FolderBrowserDialog
        $picker.Description = 'Chọn thư mục chứa các THÙNG, hoặc chọn trực tiếp một THÙNG'
        try {
            if ($picker.ShowDialog($form) -ne 'OK') { return }
            $folder = Get-Item -LiteralPath $picker.SelectedPath
            $folderRoot = $folder.FullName
            $defaultNumber = [string]$row.Cells[0].Value
            $plain = $folder.Name.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}',''
            if ($plain -match '^THUNG\s+(\d+)') { $defaultNumber = $Matches[1]; $folderRoot = $folder.Parent.FullName }
            $number = [Microsoft.VisualBasic.Interaction]::InputBox('Nhập số thùng trong thư mục vừa chọn:','Số thùng',$defaultNumber)
            if (-not $number) { return }
            $box = Get-CenmBox -SoThung $number -RootPath $folderRoot
            $row.Tag = $box
            $row.Cells[0].Value = $number
            $row.Cells[1].Value = $box.Path
            $row.Cells[2].Value = 'Sẵn sàng'
            $row.Cells[2].Tag = $null
            $row.Cells[2].ToolTipText = ''
            $row.DefaultCellStyle.BackColor = [Drawing.Color]::Empty
            $row.Cells['Uploaded'].Value = '0 / ' + @(Get-ChildItem -LiteralPath $box.Path -File | Where-Object { $_.Extension -ieq '.pdf' }).Count
        } catch { & $showClientError $_ }
        finally { $picker.Dispose() }
    })
    $start.Add_Click({
        try {
            $rows = @($grid.Rows | Where-Object { $null -ne $_.Tag })
            if (-not $rows.Count) { throw 'Hãy chọn ít nhất một thùng.' }
            if (-not $user.Text.Trim() -or -not $pass.Text) { throw 'Hãy nhập tài khoản và mật khẩu.' }
            $paths = @($rows | ForEach-Object { $_.Tag.Path })
            if (@($paths | Select-Object -Unique).Count -ne $paths.Count) { throw 'Có thùng bị chọn trùng. Hãy bỏ dòng trùng.' }
            $credential = New-Object Management.Automation.PSCredential($user.Text.Trim(),(ConvertTo-SecureString $pass.Text -AsPlainText -Force))
            if ($remember.Checked) { $credential | Export-Clixml -LiteralPath $savedPath }
            elseif (Test-Path -LiteralPath $savedPath) { Remove-Item -LiteralPath $savedPath }
            $state.RunPath = Join-Path $root ('queue-' + [guid]::NewGuid().ToString('N'))
            $null = New-Item -ItemType Directory -Path $state.RunPath
            $queue = Join-Path $state.RunPath 'queue.xml'
            $login = Join-Path $state.RunPath 'login.xml'
            $state.StatusPath = Join-Path $state.RunPath 'status.json'
            @($rows | ForEach-Object { $_.Tag }) | Export-Clixml -LiteralPath $queue
            $credential | Export-Clixml -LiteralPath $login
            $credential = $null
            $entry = Join-Path $PSScriptRoot 'click_login.ps1'
            $arguments = '-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File "{0}" -QueuePath "{1}" -CredentialPath "{2}" -StatusPath "{3}"' -f $entry,$queue,$login,$state.StatusPath
            $state.Process = Start-Process -FilePath "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $arguments -WindowStyle Hidden -PassThru
            $state.Rows = $rows
            foreach ($row in $rows) {
                $previousBrowser = $row.Cells['Browser'].Tag
                if ($previousBrowser) { $previousBrowser.Visible = $true; $null = Set-CenmChromeVisible -Browser $previousBrowser -Visible $true }
                $row.Cells['Browser'].Tag = $null
                $row.Cells['Browser'].Value = 'Xem Chrome'
                $row.Cells[2].Value = 'Đang chờ'
                $row.Cells[2].Tag = $null
                $row.Cells[2].ToolTipText = ''
                $row.DefaultCellStyle.BackColor = [Drawing.Color]::Empty
                $row.Cells['Uploaded'].Value = '0 / ' + @(Get-ChildItem -LiteralPath $row.Tag.Path -File | Where-Object { $_.Extension -ieq '.pdf' }).Count
            }
            foreach ($control in @($add,$remove,$start,$user,$pass,$remember)) { $control.Enabled = $false }
            $state.ErrorInfo = $null
            $state.ErrorKey = $null
            $state.LastMessage = ''
        } catch { & $showClientError $_ }
    })
    $timer = New-Object Windows.Forms.Timer
    $timer.Interval = 500
    $timer.Add_Tick({
        foreach ($browser in @($state.Browsers.Values)) {
            if (-not $browser.Visible) { $null = Set-CenmChromeVisible -Browser $browser -Visible $false }
        }
        if (-not $state.Process) { return }
        try {
            $pendingErrorInfo = $null
            if (Test-Path -LiteralPath $state.StatusPath) {
                $progress = Get-Content -LiteralPath $state.StatusPath -Raw -Encoding UTF8 | ConvertFrom-Json
                if ($progress.State -eq 'failed') {
                    $info = $progress.ErrorInfo
                    if (-not $info) { $info = New-CenmErrorInfo -Message $progress.Message }
                    $pendingErrorInfo = $info
                    if ($progress.Index -ge 0 -and $progress.Index -lt $state.Rows.Count) {
                        $state.Rows[$progress.Index].Cells[2].Tag = $info
                        $state.Rows[$progress.Index].Cells[2].ToolTipText = $info.Message
                        $state.Rows[$progress.Index].DefaultCellStyle.BackColor = [Drawing.Color]::FromArgb(254,242,242)
                    }
                }
                $state.LastMessage = $progress.Message
                for ($i=0; $i -lt $state.Rows.Count; $i++) {
                    if ($progress.Browsers) {
                        $browserInfo = $progress.Browsers.PSObject.Properties[[string]$i]
                        if ($null -ne $browserInfo) {
                            $browserKey = '{0}:{1}' -f $browserInfo.Value.ProcessId,$browserInfo.Value.StartedAt
                            if (-not $state.Browsers.ContainsKey($browserKey)) {
                                $state.Browsers[$browserKey] = @{ ProcessId = $browserInfo.Value.ProcessId; StartedAt = $browserInfo.Value.StartedAt; Visible = $false }
                                $null = Set-CenmChromeVisible -Browser $state.Browsers[$browserKey] -Visible $false
                            }
                            $state.Rows[$i].Cells['Browser'].Tag = $state.Browsers[$browserKey]
                        }
                    }
                    if ($progress.Uploads) {
                        $counts = $progress.Uploads.PSObject.Properties[[string]$i]
                        if ($null -ne $counts) { $state.Rows[$i].Cells['Uploaded'].Value = '{0} / {1}' -f $counts.Value.Uploaded,$counts.Value.Total }
                    }
                    if ($i -lt $progress.Index) { $state.Rows[$i].Cells[2].Value = 'Hoàn tất' }
                    elseif ($i -eq $progress.Index) { $state.Rows[$i].Cells[2].Value = switch ($progress.State) { 'failed' { 'Lỗi' }; 'box-completed' { 'Hoàn tất' }; default { 'Đang xử lý' } } }
                }
            }
            if ($pendingErrorInfo) { & $showErrorInfo $pendingErrorInfo }
            if ($state.Process.HasExited) {
                if ($state.Process.ExitCode -ne 0 -and -not $state.ErrorInfo) {
                    & $showErrorInfo (New-CenmErrorInfo -Message ('Tiến trình đã dừng bất thường. ' + $state.LastMessage))
                }
                $state.Process.Dispose()
                $state.Process = $null
                Remove-Item -LiteralPath (Join-Path $state.RunPath 'login.xml') -Force -ErrorAction SilentlyContinue
                foreach ($control in @($add,$remove,$start,$user,$pass,$remember)) { $control.Enabled = $true }
            }
        } catch { & $showErrorInfo (New-CenmErrorInfo -Message (Get-CenmErrorText $_)) }
    })
    $form.Add_FormClosing({ param($sender,$eventArgs)
        if ($state.Process -and -not $state.Process.HasExited) { $eventArgs.Cancel = $true; $null = [Windows.Forms.MessageBox]::Show($form,'Đang xử lý. Hãy đợi hoàn tất trước khi đóng client.','CENM','OK','Information') }
        else {
            # Do not leave invisible browser windows stranded after the client closes.
            foreach ($browser in @($state.Browsers.Values)) { $null = Set-CenmChromeVisible -Browser $browser -Visible $true }
        }
    })
    $timer.Start()
    try { $null = $form.ShowDialog() } finally { $timer.Stop(); $timer.Dispose(); $form.Dispose() }
}
