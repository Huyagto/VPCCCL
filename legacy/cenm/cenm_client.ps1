function Show-CenmClient {
    param([scriptblock]$OnReady,[string]$WorkerEntry)
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing, Microsoft.VisualBasic
    . (Join-Path $PSScriptRoot 'cenm_client_rows.ps1')
    [Windows.Forms.Application]::EnableVisualStyles()
    $root = Get-CenmDataDirectory
    $null = New-Item -ItemType Directory -Path $root -Force
    $savedPath = Join-Path $root 'credentials.xml'
    $editionTitle='';$editionMessage='';$editionSlug=''
    $editionPath=Join-Path $PSScriptRoot 'EDITION.txt'
    if(Test-Path -LiteralPath $editionPath){
        $editionLines=@(Get-Content -LiteralPath $editionPath -Encoding UTF8)
        if($editionLines.Count -gt 0){$editionTitle=[string]$editionLines[0]}
        if($editionLines.Count -gt 1){$editionMessage=[string]$editionLines[1]}
        if($editionLines.Count -gt 2){$editionSlug=[string]$editionLines[2]}
    }
    $form = New-Object Windows.Forms.Form
    $form.Text = 'CENM Scan - Quản lý upload hồ sơ'
    $versionFile = Join-Path $PSScriptRoot 'VERSION'
    if (Test-Path -LiteralPath $versionFile) { $form.Text = 'CENM Scan v' + [IO.File]::ReadAllText($versionFile).Trim() + ' - Quản lý upload hồ sơ' }
    if($editionTitle){$form.Text+=' - '+$editionTitle}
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
    foreach ($height in @(78,132,112)) { $null = $layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',$height))) }
    $null = $layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    $null = $layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',116)))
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
    $title.Text = if($editionTitle){'Upload hồ sơ CENM — '+$editionTitle}else{'Upload hồ sơ CENM'}
    $title.Font = New-Object Drawing.Font('Segoe UI',22,[Drawing.FontStyle]::Bold)
    $title.Dock = 'Fill'
    $subtitle = New-Object Windows.Forms.Label
    $subtitle.Text = if($editionMessage){$editionMessage}else{'Chọn nhiều thùng và theo dõi số PDF đã upload ngay trong danh sách.'}
    $subtitle.Dock = 'Fill'
    $subtitle.ForeColor = [Drawing.Color]::FromArgb(100,116,139)
    if($editionMessage){$subtitle.ForeColor=[Drawing.Color]::FromArgb(190,24,93);$subtitle.Font=New-Object Drawing.Font('Segoe UI',11,[Drawing.FontStyle]::Bold)}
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
    $listTitle.SetBounds(0,17,200,30)
    $checkPending=New-Object Windows.Forms.Button
    $checkPending.Text='Kiểm tra thùng còn sót';$checkPending.SetBounds(205,12,195,38)
    $hint = New-Object Windows.Forms.Label
    $hint.Text = 'Một tài khoản chỉ có một phiên; các thùng sẽ tự chạy lần lượt.'
    $hint.ForeColor = [Drawing.Color]::FromArgb(100,116,139)
    $hint.SetBounds(0,51,600,28)
    $add = New-Object Windows.Forms.Button
    $add.Text = '+ Thêm dòng'
    $add.Size = New-Object Drawing.Size(145,40)
    $bulk = New-Object Windows.Forms.Button
    $bulk.Text = 'Chọn nhiều thùng'
    $bulk.Size = New-Object Drawing.Size(180,40)
    $remove = New-Object Windows.Forms.Button
    $remove.Text = 'Bỏ thùng đã chọn'
    $remove.Size = New-Object Drawing.Size(170,40)
    $actions = New-Object Windows.Forms.FlowLayoutPanel
    $actions.Dock = 'Right'
    $actions.Width = 525
    $actions.Padding = New-Object Windows.Forms.Padding(0,12,0,0)
    $actions.Controls.AddRange(@($bulk,$add,$remove))
    $watchPath = New-Object Windows.Forms.TextBox
    $watchPath.ReadOnly=$true;$watchPath.BorderStyle='None'
    $watchPath.BackColor=$form.BackColor;$watchPath.ForeColor=$form.ForeColor
    $watchPath.Text='Thư mục theo dõi: chưa chọn';$watchPath.Dock='Bottom';$watchPath.Height=24
    $watchBar=New-Object Windows.Forms.Panel;$watchBar.Dock='Bottom';$watchBar.Height=30
    $changeWatch=New-Object Windows.Forms.Button;$changeWatch.Text='Đổi thư mục theo dõi';$changeWatch.Dock='Right';$changeWatch.Width=200
    $watchPath.Dock='Fill';$watchBar.Controls.AddRange(@($watchPath,$changeWatch))
    $toolbar.Controls.AddRange(@($listTitle,$hint,$actions,$watchBar,$checkPending))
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
    $grid.Columns['Status'].Visible = $false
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
    $viewColumn.CellTemplate = New-Object CenmRowButtonCell
    $null = $grid.Columns.Add($viewColumn)
    $startColumn=New-Object Windows.Forms.DataGridViewButtonColumn
    $startColumn.Name='Start';$startColumn.HeaderText='Thao tác';$startColumn.MinimumWidth=145;$startColumn.FillWeight=70
    $startColumn.CellTemplate=New-Object CenmRowButtonCell
    $null=$grid.Columns.Add($startColumn)
    $cancelColumn=New-Object Windows.Forms.DataGridViewButtonColumn
    $cancelColumn.Name='Cancel';$cancelColumn.HeaderText='Hủy';$cancelColumn.MinimumWidth=90;$cancelColumn.FillWeight=45
    $cancelColumn.CellTemplate=New-Object CenmRowButtonCell
    $null=$grid.Columns.Add($cancelColumn)
    $chosenColumn=New-Object Windows.Forms.DataGridViewCheckBoxColumn
    $chosenColumn.Name='Chosen';$chosenColumn.HeaderText='Chọn';$chosenColumn.Width=60
    $chosenColumn.AutoSizeMode='None';$chosenColumn.DefaultCellStyle.Padding=New-Object Windows.Forms.Padding(0)
    $null=$grid.Columns.Add($chosenColumn)
    $null=$grid.Columns.Add('Ordinal','STT')
    $grid.Columns['Ordinal'].Width=55;$grid.Columns['Ordinal'].AutoSizeMode='None'
    $grid.Columns['Ordinal'].DefaultCellStyle.Padding=New-Object Windows.Forms.Padding(2)
    $grid.Columns['Ordinal'].DisplayIndex=0;$grid.Columns['Chosen'].DisplayIndex=1
    $grid.AutoSizeColumnsMode = 'Fill'
    foreach ($column in $grid.Columns) { $column.SortMode = 'NotSortable' }
    1..10 | ForEach-Object { $null = $grid.Rows.Add('','Bấm để chọn thư mục...','Chưa chọn','—','Xem Chrome') }
    $layout.Controls.Add($grid,0,3)
    $footer = New-Object Windows.Forms.TableLayoutPanel
    $footer.Dock = 'Fill'
    $footer.Margin = New-Object Windows.Forms.Padding(0,16,0,0)
    $footer.ColumnCount = 1
    $footer.RowCount = 2
    $null=$footer.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',45)))
    $null=$footer.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    $batchActions=New-Object Windows.Forms.FlowLayoutPanel
    $batchActions.Dock='Fill'
    $selectRows=New-Object Windows.Forms.Button
    $selectRows.Text='Tích tất cả';$selectRows.AutoSize=$true
    $clearRows=New-Object Windows.Forms.Button
    $clearRows.Text='Bỏ tích';$clearRows.AutoSize=$true
    $startSelected=New-Object Windows.Forms.Button
    $startSelected.Text='Bắt đầu các thùng đã tích';$startSelected.AutoSize=$true
    $cancelSelected=New-Object Windows.Forms.Button
    $cancelSelected.Text='Hủy các thùng đã tích';$cancelSelected.AutoSize=$true
    $batchActions.Controls.AddRange(@($selectRows,$clearRows,$startSelected,$cancelSelected))
    $footer.Controls.Add($batchActions,0,0)
    $null = $footer.ColumnStyles.Add((New-Object Windows.Forms.ColumnStyle('Percent',100)))
    $note=New-Object Windows.Forms.Label;$note.Text=if($editionSlug -eq 'Kiet'){'Kiệt đang trực máy — giao nhiều thùng, Kiệt làm lần lượt nha!'}else{'Một Chrome giữ token tại một thời điểm; các thùng đã chọn sẽ chờ và chạy tuần tự.'};$note.Dock='Fill';$footer.Controls.Add($note,0,1)
    if($editionSlug -eq 'Kiet'){$note.ForeColor=[Drawing.Color]::FromArgb(190,24,93);$note.Font=New-Object Drawing.Font('Segoe UI',11,[Drawing.FontStyle]::Bold)}
    $layout.Controls.Add($footer,0,4)
    foreach ($button in @($bulk,$add,$remove,$historyButton)) {
        $button.FlatStyle = 'Flat'
        $button.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(203,213,225)
        $button.BackColor = [Drawing.Color]::White
        $button.Cursor = 'Hand'
    }
    $grid.Add_CellFormatting({
        param($sender,$e)
        if($e.RowIndex -ge 0 -and $e.ColumnIndex -eq $grid.Columns['Ordinal'].Index){$e.Value=[string]($e.RowIndex+1);$e.FormattingApplied=$true}
        if ($e.ColumnIndex -eq 2 -and $null -ne $e.Value) {
            $e.CellStyle.ForeColor = switch ([string]$e.Value) {
                'Hoàn tất' { [Drawing.Color]::FromArgb(21,128,61) }
                'Hoàn thành' { [Drawing.Color]::FromArgb(21,128,61) }
                'Lỗi' { [Drawing.Color]::FromArgb(185,28,28) }
                'Đang xử lý' { [Drawing.Color]::FromArgb(29,78,216) }
                default { [Drawing.Color]::FromArgb(100,116,139) }
            }
        }
    })
    $state = @{ Runs=[Collections.Generic.List[object]]::new();Pending=[Collections.Generic.Queue[object]]::new();Browsers=@{};WatchRoots=@{};Dismissed=@{};LastWatchScan=[datetime]::MinValue;ErrorInfo=$null;ErrorKey=$null;Polling=$false }
    $saveQueue=$null
    $refreshStarts={Update-CenmStartCells $grid $user.Text $pass.Text ($state.Runs.Count -gt 0);if($saveQueue){& $saveQueue}}
    $user.Add_TextChanged($refreshStarts);$pass.Add_TextChanged($refreshStarts)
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
    $watchRoot = {
        param([string]$FolderRoot)
        $fullRoot=[IO.Path]::GetFullPath($FolderRoot)
        if($fullRoot.Length -gt [IO.Path]::GetPathRoot($fullRoot).Length){$fullRoot=$fullRoot.TrimEnd('\')}
        if($state.WatchRoots.ContainsKey($fullRoot)){return}
        $known=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        $signatures=@{}
        foreach($directory in @(Get-CenmBoxDirectories -Root $fullRoot)){
            $null=$known.Add($directory.FullName)
            $signatures[$directory.FullName]=((Get-ChildItem -LiteralPath $directory.FullName -Filter '*.pdf' -File -ErrorAction Stop | Sort-Object Name | ForEach-Object {$_.Name+':'+$_.Length+':'+$_.LastWriteTimeUtc.Ticks}) -join '|')
        }
        $state.WatchRoots[$fullRoot]=@{Root=$fullRoot;Known=$known;Signatures=$signatures;Candidates=@{};LastErrorAt=[datetime]::MinValue}
        $watchPath.Text='Thư mục theo dõi: '+(($state.WatchRoots.Keys | Sort-Object) -join '; ')
        $note.Text=if($editionSlug -eq 'Kiet'){'Kiệt đang canh cả thư mục con; có THÙNG mới Kiệt tự xếp hàng nha!'}else{'Đang theo dõi cả thư mục con; THÙNG mới sẽ tự vào hàng chờ.'}
    }
    $addBoxes = {
        param([string]$FolderRoot,[string]$Selection,[string[]]$Paths=@())
        $boxesToAdd=@()
        if($Paths.Count){$boxesToAdd=@($Paths | ForEach-Object {Get-CenmBox -FolderPath $_})}
        else{$boxesToAdd=@(ConvertFrom-CenmBoxSelection -Text $Selection | ForEach-Object {Get-CenmBox -SoThung $_ -RootPath $FolderRoot})}
        if($boxesToAdd.Count -gt 200){throw 'Chỉ được chọn tối đa 200 thùng mỗi lần.'}
        $existing=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach($existingRow in $grid.Rows){if($existingRow.Tag){$null=$existing.Add([IO.Path]::GetFullPath([string]$existingRow.Tag.Path))}}
        $prepared=[Collections.Generic.List[object]]::new()
        foreach($box in $boxesToAdd){
            $number=$box.SoThung
            $fullPath=[IO.Path]::GetFullPath([string]$box.Path)
            $state.Dismissed.Remove($fullPath)
            if(-not $existing.Add($fullPath)){throw "THÙNG $number đã có trong danh sách."}
            $files=@(Get-CenmScanFiles -Folder $box.Path)
            $null=Get-CenmFileIndex -Files $files
            $prepared.Add([pscustomobject]@{Box=$box;Files=$files})
        }
        $targets=[Collections.Generic.List[object]]::new()
        foreach($candidate in $grid.Rows){
            if(-not $candidate.Tag -and [string]$candidate.Cells['Status'].Value -notin @('Đang xử lý','Đang chờ','Đang hoàn tất','Đang hủy')){$targets.Add($candidate)}
        }
        while($targets.Count -lt $prepared.Count){
            $index=$grid.Rows.Add('','Bấm để chọn thư mục...','Chưa chọn','—','Xem Chrome')
            $targets.Add($grid.Rows[$index])
        }
        for($index=0;$index -lt $prepared.Count;$index++){
            $item=$prepared[$index];$row=$targets[$index]
            $row.Tag=$item.Box
            $row.Cells['Number'].Value=$item.Box.SoThung
            $row.Cells['Folder'].Value=$item.Box.Path
            $row.Cells['Status'].Value='Sẵn sàng';$row.Cells['Status'].Tag=$null;$row.Cells['Status'].ToolTipText=''
            $row.Cells['Uploaded'].Tag=$item.Files.Count;$row.Cells['Uploaded'].Value='0 / '+$item.Files.Count
            $row.Cells['Browser'].Tag=$null;$row.Cells['Browser'].Value='Xem Chrome'
            $row.DefaultCellStyle.BackColor=[Drawing.Color]::Empty
        }
        & $refreshStarts
        & $watchRoot $FolderRoot
        return $prepared.Count
    }
    $scanWatchedRoots = {
        param([switch]$Force)
        $now=[datetime]::UtcNow
        if(-not $Force -and ($now-$state.LastWatchScan).TotalSeconds -lt 3){return}
        $state.LastWatchScan=$now
        foreach($watch in @($state.WatchRoots.Values)){
            try{$directories=@(Get-CenmBoxDirectories -Root $watch.Root)}
            catch{if(($now-$watch.LastErrorAt).TotalSeconds -ge 30){Write-CenmLog 'WATCH_ROOT_UNAVAILABLE' @{Root=$watch.Root;Error=(Get-CenmErrorText $_)};$watch.LastErrorAt=$now};continue}
            foreach($directory in $directories){
                $path=[IO.Path]::GetFullPath($directory.FullName)
                if($state.Dismissed.ContainsKey($path)){continue}
                $plain=($directory.Name.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}','')
                if($plain -match '^THUNG\s+0*(\d+)(?=\s|[-_(]|$)'){$number=([string]$Matches[1]).TrimStart('0')}
                else{continue}
                if(-not $number){$number='0'}
                try{$signature=((Get-ChildItem -LiteralPath $path -Filter '*.pdf' -File -ErrorAction Stop | Sort-Object Name | ForEach-Object {$_.Name+':'+$_.Length+':'+$_.LastWriteTimeUtc.Ticks}) -join '|')}
                catch{continue}
                $newFolder=$watch.Known.Add($path)
                if(-not $newFolder -and $watch.Signatures[$path] -eq $signature){continue}
                $watch.Signatures[$path]=$signature
                if($watch.Candidates.ContainsKey($path)){continue}
                $watch.Candidates[$path]=@{Path=$path;Number=$number;NewFolder=$newFolder;LastSignature='';LastChanged=$now;LastAttempt=[datetime]::MinValue;LastError=''}
                Write-CenmLog 'WATCH_NEW_BOX_DETECTED' @{Root=$watch.Root;Path=$path;Number=$number}
            }
            foreach($path in @($watch.Candidates.Keys)){
                $candidate=$watch.Candidates[$path]
                if(-not [IO.Directory]::Exists($path)){$watch.Candidates.Remove($path);continue}
                try{
                    $pdfs=@(Get-ChildItem -LiteralPath $path -File -ErrorAction Stop|Where-Object{$_.Extension -ieq '.pdf'}|Sort-Object Name)
                    $signature=($pdfs.Count.ToString()+'|'+(($pdfs|ForEach-Object{$_.Name+'|'+$_.Length+'|'+$_.LastWriteTimeUtc.Ticks}) -join ';'))
                }catch{continue}
                if($candidate.LastSignature -ne $signature){$candidate.LastSignature=$signature;$candidate.LastChanged=$now;$candidate.LastError='';continue}
                if($pdfs.Count -eq 0 -or ($now-$candidate.LastChanged).TotalSeconds -lt 10){continue}
                if($candidate.LastError -and ($now-$candidate.LastAttempt).TotalSeconds -lt 30){continue}
                $candidate.LastAttempt=$now
                try{
                    $nameKey=Get-CenmBoxNameKey -Folder $path
                    $copies=@($grid.Rows|Where-Object{$_.Tag -and [IO.Path]::GetFullPath([string]$_.Tag.Path) -ne $path -and (Get-CenmBoxNameKey -Name $_.Tag.Name -Folder $_.Tag.Path) -eq $nameKey})
                    if($copies.Count -or ($candidate.NewFolder -and @(Get-CenmBoxHistory | Where-Object {$_.State -eq 'completed' -and (Get-CenmBoxNameKey -Name $_.Name -Folder $_.Folder) -eq $nameKey}).Count)){
                        $watch.Candidates.Remove($path)
                        continue
                    }
                    $row=@($grid.Rows|Where-Object{$_.Tag -and [IO.Path]::GetFullPath([string]$_.Tag.Path) -eq $path})|Select-Object -First 1
                    if($row){
                        if([string]$row.Cells['Status'].Value -in @('Đang xử lý','Đang chờ','Đang hoàn tất','Đang hủy','Đã hủy (chưa xác nhận)')){continue}
                        $files=@(Get-CenmScanFiles -Folder $path)
                        $null=Get-CenmFileIndex -Files $files
                        $row.Cells['Uploaded'].Tag=$files.Count
                        $row.Cells['Uploaded'].Value='0 / '+$files.Count
                        $row.Cells['Status'].Value='Sẵn sàng';$row.Cells['Status'].Tag=$null
                        $row.Cells['Status'].ToolTipText='Có PDF mới hoặc được cập nhật trong thư mục.'
                    }else{
                        $null=& $addBoxes -FolderRoot $watch.Root -Paths @($path)
                        $row=@($grid.Rows|Where-Object{$_.Tag -and [IO.Path]::GetFullPath([string]$_.Tag.Path) -eq $path})|Select-Object -First 1
                    }
                    if(-not $row){throw "Đã phát hiện THÙNG $($candidate.Number) nhưng chưa tạo được dòng."}
                    $row.Cells['Number'].Tag='auto-queue'
                    $watch.Candidates.Remove($path)
                    Write-CenmLog 'WATCH_NEW_BOX_READY' @{Root=$watch.Root;Path=$path;Number=$candidate.Number;Files=$pdfs.Count}
                }catch{
                    $candidate.LastError=Get-CenmErrorText $_
                    Write-CenmLog 'WATCH_NEW_BOX_WAITING' @{Root=$watch.Root;Path=$path;Number=$candidate.Number;Error=$candidate.LastError}
                }
            }
        }
        foreach($row in $grid.Rows){
            if($row.Cells['Number'].Tag -eq 'auto-queue' -and (Test-CenmClientRowReady $row $user.Text $pass.Text)){
                $row.Cells['Number'].Tag=$null
                & $startRow $row
            }
        }
    }
    $setWatchRoot={
        param([string]$Path)
        $folder=Get-Item -LiteralPath $Path -ErrorAction Stop
        if(-not $folder.PSIsContainer){throw 'Hãy chọn thư mục chứa các THÙNG.'}
        $plain=$folder.Name.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}',''
        $target=if($plain -match '^THUNG\s+\d+'){$folder.Parent.FullName}else{$folder.FullName}
        & $watchRoot $target
        foreach($key in @($state.WatchRoots.Keys)){if($key -ne $target){$state.WatchRoots.Remove($key)}}
        $watchPath.Text='Thư mục theo dõi: '+$target
        $note.Text='Đã đổi thư mục theo dõi. Bấm Kiểm tra thùng còn sót để chọn các thùng có sẵn.'
    }
    $changeWatch.Add_Click({
        $picker=New-Object Windows.Forms.FolderBrowserDialog
        $picker.Description='Chọn thư mục ngày hoặc thư mục nhóm để theo dõi cả các thư mục con'
        if($state.WatchRoots.Count -eq 1){$picker.SelectedPath=@($state.WatchRoots.Keys)[0]}
        try{if($picker.ShowDialog($form) -eq 'OK'){& $setWatchRoot $picker.SelectedPath}}catch{& $showClientError $_}finally{$picker.Dispose()}
    })
    $checkPending.Add_Click({
        try{
            $roots=@($state.WatchRoots.Keys)
            if($roots.Count -eq 0){
                $picker=New-Object Windows.Forms.FolderBrowserDialog
                try{if($picker.ShowDialog($form) -ne 'OK'){return};$roots=@($picker.SelectedPath);& $watchRoot $picker.SelectedPath}finally{$picker.Dispose()}
            }
            $items=@(Get-CenmFolderInventory -Roots $roots -Rows @($grid.Rows))
            if($items.Count -eq 0){$null=[Windows.Forms.MessageBox]::Show($form,'Không có thùng còn sót trong thư mục đang theo dõi.','CENM');return}
            $chosen=@(Show-CenmPendingBoxes -Owner $form -Items $items)
            $chosenNames=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
            foreach($item in $chosen){
                if(-not $chosenNames.Add((Get-CenmBoxNameKey -Name $item.Name))){continue}
                $row=@($grid.Rows | Where-Object {$_.Tag -and [IO.Path]::GetFullPath($_.Tag.Path) -eq $item.Path}) | Select-Object -First 1
                if(-not $row){$null=& $addBoxes -FolderRoot $item.Root -Paths @($item.Path);$row=@($grid.Rows | Where-Object {$_.Tag -and [IO.Path]::GetFullPath($_.Tag.Path) -eq $item.Path}) | Select-Object -First 1}
                if([string]$row.Cells['Status'].Value -in @('Đang xử lý','Đang chờ','Đang hoàn tất','Đang hủy','Đã hủy (chưa xác nhận)')){continue}
                $files=@(Get-CenmScanFiles -Folder $item.Path)
                $null=Get-CenmFileIndex -Files $files
                $row.Cells['Uploaded'].Tag=$files.Count;$row.Cells['Uploaded'].Value='0 / '+$files.Count
                $row.Cells['Status'].Value='Sẵn sàng'
                $row.Cells['Number'].Tag='auto-queue'
            }
            & $scanWatchedRoots -Force
            & $refreshStarts
        }catch{& $showClientError $_}
    })
    $bulk.Add_Click({
        $picker=New-Object Windows.Forms.FolderBrowserDialog
        $picker.Description='Chọn thư mục ngày hoặc thư mục nhóm để tìm THÙNG bên trong'
        try{
            if($picker.ShowDialog($form) -ne 'OK'){return}
            $folder=Get-Item -LiteralPath $picker.SelectedPath
            $folderRoot=$folder.FullName
            $plain=$folder.Name.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}',''
            if($plain -match '^THUNG\s+\d+'){$folderRoot=$folder.Parent.FullName}
            $paths=@(Show-CenmBoxChecklist -Owner $form -FolderRoot $folderRoot -ReturnPaths | Where-Object {$_})
            if($paths.Count -eq 0){return}
            $null=& $addBoxes -FolderRoot $folderRoot -Paths $paths
        }catch{& $showClientError $_}
        finally{$picker.Dispose()}
    })
    $selectRows.Add_Click({foreach($row in $grid.Rows){$row.Cells['Chosen'].Value=($null -ne $row.Tag)}})
    $clearRows.Add_Click({foreach($row in $grid.Rows){$row.Cells['Chosen'].Value=$false}})
    $startSelected.Add_Click({
        foreach($row in @($grid.Rows)){
            if($row.Cells['Chosen'].Value -eq $true -and (Test-CenmClientRowReady $row $user.Text $pass.Text)){& $startRow $row}
        }
    })
    $cancelSelected.Add_Click({
        foreach($row in @($grid.Rows)){
            if($row.Cells['Chosen'].Value -eq $true){& $cancelRow $row}
        }
    })
    $add.Add_Click({ $null = $grid.Rows.Add('','Bấm để chọn thư mục...','Chưa chọn','—','Xem Chrome');& $refreshStarts })
    $remove.Add_Click({
        $targets=@($grid.Rows | Where-Object {$_.Cells['Chosen'].Value -eq $true})
        if($targets.Count -eq 0){$targets=@($grid.SelectedRows)}
        foreach ($row in $targets) {
            if ([string]$row.Cells['Status'].Value -in @('Đang xử lý','Đang chờ','Đang hoàn tất','Đang hủy')) { continue }
            if($row.Tag){
                $path=[IO.Path]::GetFullPath($row.Tag.Path)
                $state.Dismissed[$path]=$true
                foreach($watch in $state.WatchRoots.Values){$watch.Candidates.Remove($path)}
            }
            $grid.Rows.Remove($row)
        }
        & $refreshStarts
    })
    $grid.Add_CellClick({
        param($sender,$eventArgs)
        if ($eventArgs.RowIndex -lt 0) { return }
        $row = $grid.Rows[$eventArgs.RowIndex]
        if($eventArgs.ColumnIndex -eq $grid.Columns['Chosen'].Index){
            if($row.Tag){$row.Cells['Chosen'].Value= -not ($row.Cells['Chosen'].Value -eq $true)}
            return
        }
        if($eventArgs.ColumnIndex -eq $grid.Columns['Ordinal'].Index){return}
        if($eventArgs.ColumnIndex -eq $grid.Columns['Cancel'].Index){if($row.Cells['Cancel'].Enabled){& $cancelRow $row};return}
        if($eventArgs.ColumnIndex -eq $grid.Columns['Start'].Index){
            if($row.Cells['Start'].Enabled -and (Test-CenmClientRowReady $row $user.Text $pass.Text)){& $startRow $row}
            return
        }
        if ($eventArgs.ColumnIndex -eq 2 -and $row.Cells[2].Tag) {
            Show-CenmErrorDialog -Owner $form -Info $row.Cells[2].Tag -Simple
            return
        }
        if ($eventArgs.ColumnIndex -eq $grid.Columns['Browser'].Index) {
            if (-not $row.Cells['Browser'].Enabled) { return }
            $browser = $row.Cells['Browser'].Tag
            if (-not $browser) { $null = [Windows.Forms.MessageBox]::Show($form,'Chrome sẽ sẵn sàng khi bắt đầu xử lý dòng này.','CENM','OK','Information'); return }
            $show = -not $browser.Visible
            if (Set-CenmChromeVisible -Browser $browser -Visible $show -Activate:$show) {
                $browser.Visible = $show
                $row.Cells['Browser'].Value = if ($show) { 'Ẩn Chrome' } else { 'Xem Chrome' }
            } else { $null = [Windows.Forms.MessageBox]::Show($form,'Cửa sổ Chrome của dòng này đã đóng.','CENM','OK','Information') }
            return
        }
        # Rows already submitted to the running queue are immutable. Newly added
        # rows remain available for folder selection while that queue is running.
        if ([string]$row.Cells['Status'].Value -in @('Đang xử lý','Đang chờ','Đang hoàn tất','Đang hủy')) { return }
        $picker = New-Object Windows.Forms.FolderBrowserDialog
        $picker.Description = 'Chọn thư mục chứa các THÙNG, hoặc chọn trực tiếp một THÙNG'
        try {
            if ($picker.ShowDialog($form) -ne 'OK') { return }
            $folder = Get-Item -LiteralPath $picker.SelectedPath
            $folderRoot = $folder.FullName
            $defaultNumber = [string]$row.Cells[0].Value
            $plain = $folder.Name.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}',''
            if ($plain -match '^THUNG\s+(\d+)') {
                $box=Get-CenmBox -FolderPath $folder.FullName
            }else{
                $paths=@(Show-CenmBoxChecklist -Owner $form -FolderRoot $folderRoot -ReturnPaths | Where-Object {$_})
                if($paths.Count){$null=& $addBoxes -FolderRoot $folderRoot -Paths $paths}
                return
            }
            $number=$box.SoThung
            if(@($grid.Rows | Where-Object {$_ -ne $row -and $_.Tag -and $_.Tag.Path -eq $box.Path}).Count){throw 'Thùng này đã có trong danh sách.'}
            $files=@(Get-CenmScanFiles -Folder $box.Path)
            $null=Get-CenmFileIndex -Files $files
            $row.Tag = $box
            $row.Cells[0].Value = $number
            $row.Cells[1].Value = $box.Path
            $row.Cells[2].Value = 'Sẵn sàng'
            $row.Cells[2].Tag = $null
            $row.Cells[2].ToolTipText = ''
            $row.DefaultCellStyle.BackColor = [Drawing.Color]::Empty
            $row.Cells['Uploaded'].Tag=$files.Count
            $row.Cells['Uploaded'].Value='0 / '+$files.Count
            & $refreshStarts
        } catch { & $showClientError $_ }
        finally { $picker.Dispose() }
    })
    . (Join-Path $PSScriptRoot 'cenm_client_jobs.ps1')
}
