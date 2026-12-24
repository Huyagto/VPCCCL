function Get-CenmHistoryDirectory {
    if (-not [string]::IsNullOrWhiteSpace($env:CENM_HISTORY_DIR)) { return $env:CENM_HISTORY_DIR }
    if(Get-Command Get-CenmDataDirectory -ErrorAction SilentlyContinue){return Join-Path (Get-CenmDataDirectory) 'history'}
    $source = $PSScriptRoot
    $parent = Split-Path $source -Parent
    if ((Split-Path $source -Leaf) -eq 'cenm' -and (Split-Path $parent -Leaf) -eq 'legacy') {
        $source = Split-Path $parent -Parent
    }
    return Join-Path $source 'CENMScan-backup\history'
}

function Save-CenmHistoryEntry {
    param([Parameter(Mandatory)]$Entry)
    $null = New-Item -ItemType Directory -Path (Split-Path $Entry.Path -Parent) -Force
    $previous = $Entry.Path
    $revision = [long]$Entry.Record.Revision + 1
    $Entry.Record.Revision = $revision
    $basePath = $previous -replace '(?:\.r\d{12,})?\.json$',''
    $destination = if ([IO.File]::Exists($previous)) { $basePath + '.r' + $revision.ToString('D12') + '.json' } else { $previous }
    $temporary = $destination + '.' + [guid]::NewGuid().ToString('N') + '.tmp'
    try {
        $json = $Entry.Record | ConvertTo-Json -Depth 5
        [IO.File]::WriteAllText($temporary,$json,[Text.UTF8Encoding]::new($false))
        # Publish a new snapshot. SMB shares may reject replacement/deletion of
        # an existing file even when creating new files is allowed.
        [IO.File]::Move($temporary,$destination)
        $Entry.Path = $destination
        if ($previous -match '\.r\d{12,}\.json$') {
            try { [IO.File]::Delete($previous) } catch {
                try { if (Get-Command Write-CenmLog -ErrorAction SilentlyContinue) { Write-CenmLog 'HISTORY_OLD_SNAPSHOT_RETAINED' @{Path=$previous} } } catch { }
            }
        }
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
            Version = 1; Revision = 0; Id = $id; BoxNumber = $boxNumber; Name = $Box.Name; Folder = $Box.Path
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
        [ValidateSet('running','completed','failed','cancelled')][string]$State = 'running', [string]$ErrorMessage = '')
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
    $latest = @{}
    foreach ($file in (Get-ChildItem -LiteralPath $Directory -Filter '*.json' -File | Sort-Object LastWriteTimeUtc)) {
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
            if (-not $latest.ContainsKey($record.Id) -or [long]$record.Revision -ge [long]$latest[$record.Id].Revision) { $latest[$record.Id] = $record }
        } catch { Write-Warning "Khong doc duoc lich su $($file.Name): $($_.Exception.Message)" }
    }
    $latest.Values
}

function Get-CenmBoxNameKey {
    param([string]$Name,[string]$Folder)
    if([string]::IsNullOrWhiteSpace($Name)){$Name=($Folder.TrimEnd('\','/') -split '[\\/]')[-1]}
    if([string]::IsNullOrWhiteSpace($Name)){return ''}
    return (($Name.Normalize([Text.NormalizationForm]::FormC).Trim() -replace '\s+',' ').ToLowerInvariant())
}

function Get-CenmBoxDirectories {
    param([Parameter(Mandatory)][string]$Root)
    $pending=[Collections.Generic.Stack[string]]::new()
    $pending.Push($Root)
    while($pending.Count){
        $parent=$pending.Pop()
        foreach($folder in Get-ChildItem -LiteralPath $parent -Directory -ErrorAction Stop){
            if($folder.Attributes -band [IO.FileAttributes]::ReparsePoint){continue}
            $plain=$folder.Name.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}',''
            if($plain -match '^THUNG\s+\d+(?=\s|[-_(]|$)'){$folder}
            else{$pending.Push($folder.FullName)}
        }
    }
}

function Get-CenmFolderInventory {
    param([string[]]$Roots,[object[]]$Rows=@(),[object[]]$History=@(Get-CenmBoxHistory))
    $latest=@{}
    $completedNames=@{}
    foreach($record in ($History | Sort-Object { [DateTimeOffset]::Parse($_.Started) } -Descending)){
        $key=Get-CenmBoxNameKey -Name $record.Name -Folder $record.Folder
        if(-not $key){continue}
        if($record.State -eq 'completed'){$completedNames[$key]=$true}
        if(-not $latest.ContainsKey($key)){$latest[$key]=$record}
    }
    $seenPaths=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($root in $Roots){
        foreach($folder in @(Get-CenmBoxDirectories -Root $root | Sort-Object FullName)){
            $plain=$folder.Name.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}',''
            if($plain -notmatch '^THUNG\s+(\d+)(?=\s|[-_(]|$)'){continue}
            $number=$Matches[1];$path=$folder.FullName
            if(-not $seenPaths.Add($path)){continue}
            $nameKey=Get-CenmBoxNameKey -Name $folder.Name
            if($completedNames.ContainsKey($nameKey)){continue}
            $matchingRows=@($Rows | Where-Object {$_.Tag -and (Get-CenmBoxNameKey -Name $_.Tag.Name -Folder $_.Tag.Path) -eq $nameKey})
            if(@($matchingRows | Where-Object {[string]$_.Cells['Status'].Value -in @('Đang xử lý','Đang chờ','Đang hoàn tất','Đang hủy')}).Count){continue}
            $row=$matchingRows | Select-Object -First 1
            $status=if($row){[string]$row.Cells['Status'].Value}else{''}
            if($status -in @('Đang xử lý','Đang chờ','Đang hoàn tất','Đang hủy')){continue}
            $pdfs=@(Get-ChildItem -LiteralPath $path -File -Filter '*.pdf' -ErrorAction Stop)
            $record=$latest[$nameKey]
            $selected=$row -and $row.Cells['Chosen'] -and $row.Cells['Chosen'].Value -eq $true
            $reason=if($status -eq 'Đã hủy (chưa xác nhận)'){'Chưa xác nhận file cuối — cần kiểm tra'}elseif($record -and $record.State -eq 'completed'){'Có thay đổi sau khi hoàn thành'}elseif($record){'Chưa hoàn thành: '+$record.State}elseif(-not $row){'Chưa chọn / chưa có trong danh sách'}elseif(-not $selected){'Chưa tích chọn / chưa xếp hàng'}else{'Đã tích chọn nhưng chưa xếp hàng'}
            [pscustomobject]@{Root=$root;Number=$number;Path=$path;Name=$folder.Name;PDFs=$pdfs.Count;Reason=$reason;CanQueue=($pdfs.Count -gt 0 -and $status -ne 'Đã hủy (chưa xác nhận)')}
        }
    }
}

function Show-CenmPendingBoxes {
    param($Owner,[object[]]$Items)
    $dialog=New-Object Windows.Forms.Form
    $dialog.Text='Kiểm tra thùng chưa hoàn thành / chưa xếp hàng';$dialog.Size=New-Object Drawing.Size(980,520)
    $dialog.StartPosition='CenterParent';$dialog.Font=$Owner.Font
    $list=New-Object Windows.Forms.CheckedListBox
    $list.Dock='Fill';$list.CheckOnClick=$true;$list.HorizontalScrollbar=$true
    $pendingState=@{Loaded=0}
    $list.Add_ItemCheck({param($sender,$e) if(-not $Items[$e.Index].CanQueue){$e.NewValue=[Windows.Forms.CheckState]::Unchecked}})
    $label=New-Object Windows.Forms.Label;$label.Dock='Top';$label.Height=48
    $label.Text="Có $($Items.Count) thùng cần kiểm tra. Tích chọn rồi bấm Xếp hàng.`r`nĐối chiếu theo lịch sử trong CENMScan-backup; thùng đang chạy/chờ và đã hoàn thành không hiển thị."
    $buttons=New-Object Windows.Forms.FlowLayoutPanel;$buttons.Dock='Bottom';$buttons.Height=48
    $all=New-Object Windows.Forms.Button;$all.Text='Chọn phần đã tải';$all.AutoSize=$true
    $all.Add_Click({for($i=0;$i -lt $list.Items.Count;$i++){if($Items[$i].CanQueue){$list.SetItemChecked($i,$true)}}})
    $more=New-Object Windows.Forms.Button;$more.Text='Xem thêm 50 thùng';$more.AutoSize=$true
    $appendPending={
        $end=[Math]::Min($pendingState.Loaded+50,$Items.Count)
        $list.BeginUpdate()
        try{for($i=$pendingState.Loaded;$i -lt $end;$i++){$item=$Items[$i];$null=$list.Items.Add(($item.Name+' | '+$item.PDFs+' PDF | '+$item.Reason+' | '+(Split-Path -LiteralPath $item.Path)))}}
        finally{$list.EndUpdate()}
        $pendingState.Loaded=$end;$more.Enabled=$end -lt $Items.Count
        $more.Text=if($more.Enabled){'Xem thêm 50 thùng'}else{'Đã tải hết thùng'}
        $label.Text="Đã tải $end / $($Items.Count) thùng. Tích chọn rồi bấm Xếp hàng.`r`nĐối chiếu theo lịch sử trong CENMScan-backup; thùng đang chạy/chờ và đã hoàn thành không hiển thị."
    }
    $more.Add_Click($appendPending)
    $ok=New-Object Windows.Forms.Button;$ok.Text='Xếp hàng đã chọn';$ok.AutoSize=$true;$ok.DialogResult='OK'
    $close=New-Object Windows.Forms.Button;$close.Text='Đóng';$close.DialogResult='Cancel'
    $buttons.Controls.AddRange(@($all,$more,$ok,$close));$dialog.Controls.AddRange(@($list,$label,$buttons))
    & $appendPending
    try{if($dialog.ShowDialog($Owner) -eq 'OK'){foreach($i in $list.CheckedIndices){$Items[$i]}}}finally{$dialog.Dispose()}
}

function Get-CenmFilteredHistory {
    param([object[]]$Records,[string]$Query='',[string]$State='all',$DateFrom=$null,$DateTo=$null)
    if($null -ne $DateFrom -and $null -ne $DateTo -and ([datetime]$DateFrom).Date -gt ([datetime]$DateTo).Date){throw 'Ngày bắt đầu không được lớn hơn ngày kết thúc.'}
    $queryText=($Query.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}','' -replace '[đĐ]','d').ToLowerInvariant()
    $words=@($queryText -split '\s+'|Where-Object{$_})
    foreach($item in $Records){
        if($State -ne 'all' -and $item.State -ne $State){continue}
        $text=([string]($item.BoxNumber+' '+$item.Name+' '+$item.Folder)).Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}','' -replace '[đĐ]','d'
        $text=$text.ToLowerInvariant();$matchesQuery=$true
        foreach($word in $words){if($text.IndexOf($word,[StringComparison]::Ordinal) -lt 0){$matchesQuery=$false;break}}
        if(-not $matchesQuery){continue}
        if($null -ne $DateFrom -or $null -ne $DateTo){
            $day=[DateTimeOffset]::Parse($item.Started,[Globalization.CultureInfo]::InvariantCulture).LocalDateTime.Date
            if($null -ne $DateFrom -and $day -lt ([datetime]$DateFrom).Date){continue}
            if($null -ne $DateTo -and $day -gt ([datetime]$DateTo).Date){continue}
        }
        Write-Output $item
    }
}

function Show-CenmHistoryDialog {
    param($Owner,[scriptblock]$OnReady)
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    if (-not ('CenmHistoryCursor' -as [type])) {
        Add-Type -Path (Join-Path $PSScriptRoot 'CenmHistoryReader.cs') -ReferencedAssemblies System.dll,System.Core.dll,System.Web.Extensions.dll
    }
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
    $historyLayout.RowCount = 5
    foreach ($height in @(44,108)) { $null = $historyLayout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$height))) }
    $null = $historyLayout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    $null = $historyLayout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',42)))
    $null = $historyLayout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',75)))
    $historyForm.Controls.Add($historyLayout)
    $historyTitle = New-Object Windows.Forms.Label
    $historyTitle.Text = 'Lịch sử xử lý thùng hồ sơ'
    $historyTitle.Font = New-Object Drawing.Font('Segoe UI',19,[Drawing.FontStyle]::Bold)
    $historyTitle.Dock = 'Fill'
    $historyLayout.Controls.Add($historyTitle,0,0)
    $searchBar = New-Object Windows.Forms.TableLayoutPanel
    $searchBar.Dock = 'Fill'
    $searchBar.ColumnCount = 4
    $searchBar.RowCount=2
    $null=$searchBar.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',48)))
    $null=$searchBar.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',56)))
    $null = $searchBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',100)))
    $null = $searchBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    $null = $searchBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',140)))
    $null = $searchBar.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Absolute',120)))
    $searchLabel = New-Object Windows.Forms.Label
    $searchLabel.Text = 'Tìm thùng'
    $searchLabel.Dock = 'Fill'
    $searchLabel.TextAlign = 'MiddleLeft'
    $historySearch = New-Object Windows.Forms.TextBox
    $historySearch.Name='HistorySearch'
    $historySearch.AccessibleName='Tìm số thùng hoặc thư mục'
    $historySearch.Dock = 'Fill'
    $historySearch.Margin = New-Object Windows.Forms.Padding(3,9,16,3)
    $refreshHistory = New-Object Windows.Forms.Button
    $refreshHistory.Text = 'Làm mới'
    $refreshHistory.Dock = 'Fill'
    $refreshHistory.Margin = New-Object Windows.Forms.Padding(3,3,0,8)
    $searchBar.Controls.Add($searchLabel,0,0)
    $searchBar.Controls.Add($historySearch,1,0)
    $searchBar.Controls.Add($refreshHistory,2,0)
    $clearHistory=New-Object Windows.Forms.Button;$clearHistory.Text='Bỏ lọc';$clearHistory.Dock='Fill';$clearHistory.Margin=New-Object Windows.Forms.Padding(3,3,0,8)
    $searchBar.Controls.Add($clearHistory,3,0)
    $filterBar=New-Object Windows.Forms.FlowLayoutPanel;$filterBar.Dock='Fill';$filterBar.WrapContents=$true
    $filterLabel=New-Object Windows.Forms.Label;$filterLabel.Text='Kết quả';$filterLabel.AutoSize=$true;$filterLabel.Margin=New-Object Windows.Forms.Padding(0,8,6,0)
    $historyResult=New-Object Windows.Forms.ComboBox;$historyResult.Name='HistoryResult';$historyResult.DropDownStyle='DropDownList';$historyResult.Width=160
    foreach($label in @('Tất cả','Đang xử lý','Hoàn thành','Lỗi','Đã hủy','Bị gián đoạn')){$null=$historyResult.Items.Add($label)};$historyResult.SelectedIndex=0
    $fromLabel=New-Object Windows.Forms.Label;$fromLabel.Text='Từ ngày';$fromLabel.AutoSize=$true;$fromLabel.Margin=New-Object Windows.Forms.Padding(14,8,4,0)
    $historyFrom=New-Object Windows.Forms.DateTimePicker;$historyFrom.Name='HistoryFrom';$historyFrom.Format='Custom';$historyFrom.CustomFormat='dd/MM/yyyy';$historyFrom.ShowCheckBox=$true;$historyFrom.Checked=$false;$historyFrom.Width=145
    $toLabel=New-Object Windows.Forms.Label;$toLabel.Text='Đến';$toLabel.AutoSize=$true;$toLabel.Margin=New-Object Windows.Forms.Padding(12,8,4,0)
    $historyTo=New-Object Windows.Forms.DateTimePicker;$historyTo.Name='HistoryTo';$historyTo.Format='Custom';$historyTo.CustomFormat='dd/MM/yyyy';$historyTo.ShowCheckBox=$true;$historyTo.Checked=$false;$historyTo.Width=145
    $historyCount=New-Object Windows.Forms.Label;$historyCount.AutoSize=$true;$historyCount.Margin=New-Object Windows.Forms.Padding(16,8,0,0)
    $filterBar.Controls.AddRange(@($filterLabel,$historyResult,$fromLabel,$historyFrom,$toLabel,$historyTo,$historyCount))
    $searchBar.Controls.Add($filterBar,0,1);$searchBar.SetColumnSpan($filterBar,4)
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
    $historyLayout.Controls.Add($historyDetail,0,4)
    $moreHistory=New-Object Windows.Forms.Button
    $moreHistory.Name='MoreHistory';$moreHistory.Text='Xem thêm 50 lượt';$moreHistory.Dock='Fill';$moreHistory.Enabled=$false
    $historyLayout.Controls.Add($moreHistory,0,3)
    $historyState = @{ Suppress=$false;Cursor=$null;Task=$null;Loading=$false;HasMore=$false;DebounceAt=[datetime]::MinValue }
    $historyPoll=New-Object Windows.Forms.Timer;$historyPoll.Interval=80
    $readHistoryPage = {
        if($historyState.Loading -or -not $historyState.Cursor -or -not $historyState.HasMore){return}
        $historyState.Loading=$true;$moreHistory.Enabled=$false;$moreHistory.Text='Đang tải…'
        $historyState.Task=$historyState.Cursor.ReadNextAsync(50)
    }
    $applyHistoryFilter = {
        if($historyState.Suppress){return}
        $historyState.DebounceAt=[datetime]::MinValue
        if($historyState.Cursor){$historyState.Cursor.Cancel()}
        $historyState.Task=$null;$historyState.Loading=$false;$historyState.HasMore=$false
        $historyGrid.Rows.Clear();$historyDetail.Text='Chọn một dòng để xem chi tiết.'
        $stateCodes=@('all','running','completed','failed','cancelled','interrupted')
        $from=if($historyFrom.Checked){$historyFrom.Value.Date}else{$null};$to=if($historyTo.Checked){$historyTo.Value.Date}else{$null}
        try{$historyState.Cursor=[CenmHistoryCursor]::new((Get-CenmHistoryDirectory),$historySearch.Text.Trim(),$stateCodes[[Math]::Max(0,$historyResult.SelectedIndex)],$from,$to)}
        catch{$historyState.Cursor=$null;$historyCount.Text='0 lượt';$historyDetail.Text=$_.Exception.Message;$moreHistory.Enabled=$false;return}
        $historyState.HasMore=$true;$historyCount.Text='Đang tải lịch sử…'
        & $readHistoryPage
    }
    $historyPoll.Add_Tick({
        if($historyState.DebounceAt -ne [datetime]::MinValue -and [datetime]::UtcNow -ge $historyState.DebounceAt){& $applyHistoryFilter}
        if(-not $historyState.Task -or -not $historyState.Task.IsCompleted){return}
        $task=$historyState.Task;$historyState.Task=$null;$historyState.Loading=$false
        if($task.IsCanceled){return}
        if($task.IsFaulted){$historyDetail.Text=$task.Exception.GetBaseException().Message;$moreHistory.Text='Không tải được lịch sử';$historyState.HasMore=$false;return}
        $page=$task.Result;$historyState.HasMore=$page.HasMore
        $wasEmpty=$historyGrid.Rows.Count -eq 0
        $historyGrid.SuspendLayout()
        try { foreach ($record in $page.Records) {
            $resultText = switch ($record.State) { 'completed' { 'Hoàn thành' }; 'failed' { 'Lỗi' }; 'cancelled' {'Đã hủy'}; 'interrupted' { 'Bị gián đoạn' }; default { 'Đang xử lý' } }
            $started = [DateTimeOffset]::Parse($record.Started).LocalDateTime.ToString('dd/MM/yyyy HH:mm:ss')
            $finished = if ($record.Finished) { [DateTimeOffset]::Parse($record.Finished).LocalDateTime.ToString('dd/MM/yyyy HH:mm:ss') } else { '—' }
            $rowIndex = $historyGrid.Rows.Add($record.BoxNumber,$started,$finished,('{0} / {1}' -f $record.Uploaded,$record.Total),$resultText,$record.Folder)
            $historyGrid.Rows[$rowIndex].Tag = $record
            $historyGrid.Rows[$rowIndex].Cells['Result'].Style.ForeColor = switch ($record.State) {
                'completed' { [Drawing.Color]::ForestGreen }; 'failed' { [Drawing.Color]::Firebrick }; default { [Drawing.Color]::DarkOrange }
            }
        } } finally { $historyGrid.ResumeLayout() }
        $historyCount.Text=('Đã tải {0} lượt · Đã đọc {1}/{2} tệp' -f $historyGrid.Rows.Count,$page.Scanned,$page.TotalFiles)
        if($page.Errors){$historyCount.Text+=' · '+$page.Errors+' tệp lỗi'}
        if (-not $historyGrid.Rows.Count) { $historyDetail.Text = 'Chưa có lịch sử phù hợp. Các lần chạy từ phiên bản này sẽ được tự động lưu.' }
        elseif($wasEmpty){$historyGrid.ClearSelection();$historyGrid.Rows[0].Selected=$true}
        $moreHistory.Enabled=$page.HasMore;$moreHistory.Text=if($page.HasMore){'Xem thêm 50 lượt'}else{'Đã tải hết kết quả'}
    })
    $loadHistory = $applyHistoryFilter
    $historySearch.Add_TextChanged({$historyState.DebounceAt=[datetime]::UtcNow.AddMilliseconds(300)})
    $historyResult.Add_SelectedIndexChanged($applyHistoryFilter)
    $historyFrom.Add_ValueChanged($applyHistoryFilter);$historyTo.Add_ValueChanged($applyHistoryFilter)
    $clearHistory.Add_Click({
        $historyState.Suppress=$true
        try{$historySearch.Text='';$historyResult.SelectedIndex=0;$historyFrom.Checked=$false;$historyTo.Checked=$false}
        finally{$historyState.Suppress=$false}
        & $applyHistoryFilter
    })
    $refreshHistory.Add_Click($loadHistory)
    $moreHistory.Add_Click($readHistoryPage)
    $historyGrid.Add_Scroll({param($sender,$e)
        if($e.ScrollOrientation -eq 'VerticalScroll' -and $e.Type -ne 'EndScroll' -and $historyGrid.Rows.Count -gt 0 -and
            $historyGrid.FirstDisplayedScrollingRowIndex+$historyGrid.DisplayedRowCount($false) -ge $historyGrid.Rows.Count-2){& $readHistoryPage}
    })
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
        if ($record -and $record.Error -and $record.State -ne 'cancelled') {
            $info = New-CenmErrorInfo -Message $record.Error -BoxName $record.BoxNumber -LogPath $record.LogPath
            Show-CenmErrorDialog -Owner $historyForm -Info $info
        }
    })
    & $loadHistory
    $historyPoll.Start()
    if($OnReady){& $OnReady ([pscustomobject]@{Form=$historyForm;Search=$historySearch;Result=$historyResult;From=$historyFrom;To=$historyTo;Clear=$clearHistory;Refresh=$refreshHistory;Grid=$historyGrid;Count=$historyCount;Apply=$applyHistoryFilter;More=$moreHistory;State=$historyState})}
    try { $null = $historyForm.ShowDialog($Owner) } finally {
        $historyPoll.Stop();$historyPoll.Dispose()
        if($historyState.Cursor){$historyState.Cursor.Cancel()}
        $historyForm.Dispose()
    }
}
