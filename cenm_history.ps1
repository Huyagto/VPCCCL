function Get-CenmHistoryDirectory {
    $dataRoot = if ($env:CENM_DATA_DIR) { $env:CENM_DATA_DIR } else { Join-Path $env:LOCALAPPDATA 'CENMScan' }
    return Join-Path $dataRoot 'history'
}

function Save-CenmHistoryEntry {
    param([Parameter(Mandatory)]$Entry)
    $null = New-Item -ItemType Directory -Path (Split-Path $Entry.Path -Parent) -Force
    $temporary = $Entry.Path + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    try {
        $json = $Entry.Record | ConvertTo-Json -Depth 5
        [IO.File]::WriteAllText($temporary,$json,[Text.UTF8Encoding]::new($false))
        if ([IO.File]::Exists($Entry.Path)) { [IO.File]::Replace($temporary,$Entry.Path,[System.Management.Automation.Language.NullString]::Value) }
        else { [IO.File]::Move($temporary,$Entry.Path) }
    } finally {
        if ([IO.File]::Exists($temporary)) { [IO.File]::Delete($temporary) }
    }
}

function Start-CenmBoxHistory {
    param([Parameter(Mandatory)]$Box, [string]$Directory = (Get-CenmHistoryDirectory))
    $boxNumber = [string]$Box.SoThung
    if (-not $boxNumber) {
        $plain = $Box.Name.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}',''
        if ($plain -match '^THUNG\s+(\d+)') { $boxNumber = $Matches[1] }
    }
    $id = [guid]::NewGuid().ToString('N')
    $entry = @{
        Path = Join-Path $Directory ($id + '.json')
        Record = @{
            Version = 1; Id = $id; BoxNumber = $boxNumber; Name = $Box.Name; Folder = $Box.Path
            Started = [DateTimeOffset]::Now.ToString('o'); Finished = ''; State = 'running'
            Uploaded = 0; Total = @(Get-ChildItem -LiteralPath $Box.Path -File -ErrorAction Stop | Where-Object { $_.Extension -ieq '.pdf' }).Count
            DateFrom = $Box.NgayBatDau; DateTo = $Box.NgayKetThuc; Error = ''; LogPath = [string]$script:CenmLogPath
            WorkerProcessId = $PID; WorkerStartedAt = (Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks.ToString()
        }
    }
    Save-CenmHistoryEntry -Entry $entry
    return $entry
}

function Update-CenmBoxHistory {
    param([Parameter(Mandatory)]$Entry, [int]$Uploaded, [int]$Total,
        [ValidateSet('running','completed','failed')][string]$State = 'running', [string]$ErrorMessage = '')
    if ($PSBoundParameters.ContainsKey('Uploaded')) { $Entry.Record.Uploaded = $Uploaded }
    if ($PSBoundParameters.ContainsKey('Total')) { $Entry.Record.Total = $Total }
    $Entry.Record.State = $State
    $Entry.Record.Error = $ErrorMessage
    if ($State -ne 'running') { $Entry.Record.Finished = [DateTimeOffset]::Now.ToString('o') }
    Save-CenmHistoryEntry -Entry $Entry
}

function Get-CenmBoxHistory {
    [CmdletBinding()]
    param([string]$Directory = (Get-CenmHistoryDirectory))
    if (-not (Test-Path -LiteralPath $Directory)) { return }
    foreach ($file in Get-ChildItem -LiteralPath $Directory -Filter '*.json' -File) {
        try {
            $record = [IO.File]::ReadAllText($file.FullName) | ConvertFrom-Json
            if ($record.Version -ne 1 -or -not $record.Id -or -not $record.Started) { throw 'Ban ghi khong hop le.' }
            $null = [DateTimeOffset]::Parse($record.Started)
            if ($record.Finished) { $null = [DateTimeOffset]::Parse($record.Finished) }
            if ($record.State -eq 'running') {
                $worker = Get-Process -Id $record.WorkerProcessId -ErrorAction SilentlyContinue
                if (-not $worker -or $worker.StartTime.ToUniversalTime().Ticks.ToString() -ne $record.WorkerStartedAt) {
                    $record.State = 'interrupted'
                }
            }
            $record
        } catch { Write-Warning "Khong doc duoc lich su $($file.Name): $($_.Exception.Message)" }
    }
}

function Show-CenmHistoryDialog {
    param($Owner)
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $historyForm = New-Object Windows.Forms.Form
    $historyForm.Text = 'CENM - Lịch sử thùng đã xử lý'
    $historyForm.ClientSize = New-Object Drawing.Size(1150,680)
    $historyForm.MinimumSize = New-Object Drawing.Size(900,560)
    $historyForm.StartPosition = 'CenterParent'
    $historyForm.Font = New-Object Drawing.Font('Segoe UI',11)
    $historyForm.BackColor = [Drawing.Color]::FromArgb(243,246,250)
    $historyLayout = New-Object Windows.Forms.TableLayoutPanel
    $historyLayout.Dock = 'Fill'
    $historyLayout.Padding = New-Object Windows.Forms.Padding(20)
    $historyLayout.ColumnCount = 1
    $historyLayout.RowCount = 4
    foreach ($height in @(44,52)) { $null = $historyLayout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$height))) }
    $null = $historyLayout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    $null = $historyLayout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',75)))
    $historyForm.Controls.Add($historyLayout)
    $historyTitle = New-Object Windows.Forms.Label
    $historyTitle.Text = 'Lịch sử xử lý thùng hồ sơ'
    $historyTitle.Font = New-Object Drawing.Font('Segoe UI',19,[Drawing.FontStyle]::Bold)
    $historyTitle.Dock = 'Fill'
    $historyLayout.Controls.Add($historyTitle,0,0)
    $searchBar = New-Object Windows.Forms.TableLayoutPanel
    $searchBar.Dock = 'Fill'
    $searchBar.ColumnCount = 3
    $null = $searchBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',100)))
    $null = $searchBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    $null = $searchBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',140)))
    $searchLabel = New-Object Windows.Forms.Label
    $searchLabel.Text = 'Tìm thùng'
    $searchLabel.Dock = 'Fill'
    $searchLabel.TextAlign = 'MiddleLeft'
    $historySearch = New-Object Windows.Forms.TextBox
    $historySearch.Dock = 'Fill'
    $historySearch.Margin = New-Object Windows.Forms.Padding(3,9,16,3)
    $refreshHistory = New-Object Windows.Forms.Button
    $refreshHistory.Text = 'Làm mới'
    $refreshHistory.Dock = 'Fill'
    $refreshHistory.Margin = New-Object Windows.Forms.Padding(3,3,0,8)
    $searchBar.Controls.Add($searchLabel,0,0)
    $searchBar.Controls.Add($historySearch,1,0)
    $searchBar.Controls.Add($refreshHistory,2,0)
    $historyLayout.Controls.Add($searchBar,0,1)
    $historyGrid = New-Object Windows.Forms.DataGridView
    $historyGrid.Dock = 'Fill'
    $historyGrid.ReadOnly = $true
    $historyGrid.AllowUserToAddRows = $false
    $historyGrid.AllowUserToDeleteRows = $false
    $historyGrid.RowHeadersVisible = $false
    $historyGrid.SelectionMode = 'FullRowSelect'
    $historyGrid.AutoSizeColumnsMode = 'None'
    $historyGrid.BackgroundColor = [Drawing.Color]::White
    $historyGrid.BorderStyle = 'None'
    $historyGrid.RowTemplate.Height = 40
    $historyGrid.ColumnHeadersHeight = 44
    $historyGrid.EnableHeadersVisualStyles = $false
    $historyGrid.ColumnHeadersDefaultCellStyle.BackColor = [Drawing.Color]::FromArgb(226,232,240)
    $historyGrid.AlternatingRowsDefaultCellStyle.BackColor = [Drawing.Color]::FromArgb(248,250,252)
    foreach ($column in @(@('Box','Số thùng',95),@('Started','Bắt đầu',170),@('Finished','Kết thúc',170),@('PDF','PDF đã upload / Tổng',190),@('Result','Kết quả',145),@('Folder','Thư mục',320))) {
        $null = $historyGrid.Columns.Add($column[0],$column[1])
        $historyGrid.Columns[$column[0]].Width = $column[2]
        $historyGrid.Columns[$column[0]].SortMode = 'NotSortable'
    }
    $historyLayout.Controls.Add($historyGrid,0,2)
    $historyDetail = New-Object Windows.Forms.TextBox
    $historyDetail.Dock = 'Fill'
    $historyDetail.Multiline = $true
    $historyDetail.ReadOnly = $true
    $historyDetail.ScrollBars = 'Vertical'
    $historyDetail.Margin = New-Object Windows.Forms.Padding(0,12,0,0)
    $historyDetail.Text = 'Chọn một dòng để xem chi tiết. Lịch sử được lưu trên máy này.'
    $historyLayout.Controls.Add($historyDetail,0,3)
    $historyState = @{ Records = @() }
    $applyHistoryFilter = {
        $historyGrid.Rows.Clear()
        $query = $historySearch.Text.Trim()
        foreach ($record in $historyState.Records) {
            if ($query -and ($record.BoxNumber+' '+$record.Name+' '+$record.Folder).IndexOf($query,[StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
            $resultText = switch ($record.State) { 'completed' { 'Hoàn tất' }; 'failed' { 'Lỗi' }; 'interrupted' { 'Bị gián đoạn' }; default { 'Đang xử lý' } }
            $started = [DateTimeOffset]::Parse($record.Started).LocalDateTime.ToString('dd/MM/yyyy HH:mm:ss')
            $finished = if ($record.Finished) { [DateTimeOffset]::Parse($record.Finished).LocalDateTime.ToString('dd/MM/yyyy HH:mm:ss') } else { '—' }
            $rowIndex = $historyGrid.Rows.Add($record.BoxNumber,$started,$finished,('{0} / {1}' -f $record.Uploaded,$record.Total),$resultText,$record.Folder)
            $historyGrid.Rows[$rowIndex].Tag = $record
            $historyGrid.Rows[$rowIndex].Cells['Result'].Style.ForeColor = switch ($record.State) {
                'completed' { [Drawing.Color]::ForestGreen }; 'failed' { [Drawing.Color]::Firebrick }; default { [Drawing.Color]::DarkOrange }
            }
        }
        if (-not $historyGrid.Rows.Count) { $historyDetail.Text = 'Chưa có lịch sử phù hợp. Các lần chạy từ phiên bản này sẽ được tự động lưu.' }
        else { $historyGrid.ClearSelection(); $historyGrid.Rows[0].Selected = $true }
    }
    $loadHistory = {
        $historyState.Records = @(Get-CenmBoxHistory | Sort-Object Started -Descending)
        & $applyHistoryFilter
    }
    $historySearch.Add_TextChanged($applyHistoryFilter)
    $refreshHistory.Add_Click($loadHistory)
    $historyGrid.Add_SelectionChanged({
        if ($historyGrid.SelectedRows.Count) {
            $record = $historyGrid.SelectedRows[0].Tag
            if ($record) { $historyDetail.Text = "Thùng: $($record.Name)`r`n$($record.Error)`r`nLog: $($record.LogPath)" }
        }
    })
    $historyGrid.Add_CellDoubleClick({
        param($sender,$eventArgs)
        if ($eventArgs.RowIndex -lt 0) { return }
        $record = $historyGrid.Rows[$eventArgs.RowIndex].Tag
        if ($record -and $record.Error) {
            $info = New-CenmErrorInfo -Message $record.Error -BoxName $record.BoxNumber -LogPath $record.LogPath
            Show-CenmErrorDialog -Owner $historyForm -Info $info
        }
    })
    & $loadHistory
    try { $null = $historyForm.ShowDialog($Owner) } finally { $historyForm.Dispose() }
}
