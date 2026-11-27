    $dispatch = {
        # CENM permits only one active token per account. Pending rows remain
        # queued, and dispatch starts the next only after full worker cleanup.
        if(@($state.Runs|Where-Object{$null -ne $_.Process}).Count -gt 0){& $refreshStarts;return}
        while($state.Pending.Count -gt 0){
            $run=$state.Pending.Dequeue()
            if($run.CancelRequested){continue}
            try{
                $arguments='-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File "'+(Join-Path $run.RunPath 'worker-entry.ps1')+'"'
                $run.Process=Start-Process -FilePath "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -ArgumentList $arguments -WindowStyle Hidden -RedirectStandardOutput (Join-Path $run.RunPath 'stdout.txt') -RedirectStandardError (Join-Path $run.RunPath 'stderr.txt') -PassThru
                $null=$run.Process.Handle
                $run.Row.Cells['Status'].Value='Đang xử lý'
                break
            }catch{
                $run.Row.Cells['Status'].Value='Lỗi'
                $run.Row.Cells['Status'].Tag=New-CenmErrorInfo -Message (Get-CenmErrorText $_)
                Remove-Item -LiteralPath (Join-Path $run.RunPath 'login.xml') -Force -ErrorAction SilentlyContinue
                $null=$state.Runs.Remove($run)
                Write-CenmLog 'QUEUE_START_FAILED_CONTINUING' @{Box=$run.Row.Tag.Name;Error=(Get-CenmErrorText $_)}
            }
        }
        & $refreshStarts
    }
    $startRow = {
        param($row)
        if(-not (Test-CenmClientRowReady $row $user.Text $pass.Text)){return}
        $runPath=$null
        try{
            foreach($existing in $state.Runs){if($existing.Row.Tag.Path -eq $row.Tag.Path){throw 'Thùng này đang được một dòng khác xử lý.'}}
            # Recheck the selected folder before creating a worker. No PDF review/OCR.
            $files=@(Get-CenmScanFiles -Folder $row.Tag.Path)
            $null=Get-CenmFileIndex -Files $files
            $credential=New-Object Management.Automation.PSCredential($user.Text.Trim(),(ConvertTo-SecureString $pass.Text -AsPlainText -Force))
            if($remember.Checked){$credential|Export-Clixml -LiteralPath $savedPath}
            elseif(Test-Path -LiteralPath $savedPath){Remove-Item -LiteralPath $savedPath -Force}
            $runPath=Join-Path $root ('queue-'+[guid]::NewGuid().ToString('N'))
            $null=New-Item -ItemType Directory -Path $runPath
            @($row.Tag)|Export-Clixml -LiteralPath (Join-Path $runPath 'queue.xml')
            $credential|Export-Clixml -LiteralPath (Join-Path $runPath 'login.xml')
            $entry=if($WorkerEntry){$WorkerEntry}else{Join-Path $PSScriptRoot 'click_login.ps1'}
            $entryText='$ErrorActionPreference=''Stop''; $env:CENM_RUN_LOG=''''; $env:CENM_LOG_DIR=Join-Path $PSScriptRoot ''logs''; $env:CENM_CANCEL_FILE=Join-Path $PSScriptRoot ''cancel.request''; $env:CENM_SHARED_ROW_LOCK_DIR=Join-Path (Split-Path $PSScriptRoot -Parent) ''row-locks'';' + [Environment]::NewLine +
                '& '''+$entry.Replace("'","''")+''' -QueuePath (Join-Path $PSScriptRoot ''queue.xml'') -CredentialPath (Join-Path $PSScriptRoot ''login.xml'') -StatusPath (Join-Path $PSScriptRoot ''status.json'')'
            [IO.File]::WriteAllText((Join-Path $runPath 'worker-entry.ps1'),$entryText,[Text.UTF8Encoding]::new($true))
            $credential=$null
            $run=@{Row=$row;Process=$null;RunPath=$runPath;StatusPath=(Join-Path $runPath 'status.json');ErrorInfo=$null;LastMessage='';Progress=$null;CancelRequested=$false;CancelPath=(Join-Path $runPath 'cancel.request');Created=[DateTimeOffset]::Now.ToString('o');CancelHistoryRecorded=$false}
            $row.Cells['Browser'].Tag=$null;$row.Cells['Browser'].Value='Xem Chrome'
            $row.Cells['Status'].Value='Đang chờ';$row.Cells['Status'].Tag=$null;$row.Cells['Status'].ToolTipText=''
            if($editionSlug -eq 'Kiet'){$note.Text='Đợi xíu, Kiệt đang làm nè...'}
            $row.DefaultCellStyle.BackColor=[Drawing.Color]::Empty
            $row.Cells['Uploaded'].Tag=$files.Count;$row.Cells['Uploaded'].Value='0 / '+$files.Count
            $state.Runs.Add($run);$state.Pending.Enqueue($run)
            & $refreshStarts
            & $dispatch
        }catch{
            if($runPath){Remove-Item -LiteralPath (Join-Path $runPath 'login.xml') -Force -ErrorAction SilentlyContinue}
            $row.Cells['Status'].Value='Lỗi';$row.Cells['Status'].Tag=New-CenmErrorInfo -Message (Get-CenmErrorText $_)
            & $refreshStarts
            $row.Cells['Status'].ToolTipText=$row.Cells['Status'].Tag.Message
            $row.DefaultCellStyle.BackColor=[Drawing.Color]::FromArgb(254,242,242)
            Write-CenmLog 'QUEUE_PREPARE_FAILED_CONTINUING' @{Box=$row.Tag.Name;Error=(Get-CenmErrorText $_)}
        }
    }
    $recordCancelled={
        param($run,[string]$message)
        if($run.CancelHistoryRecorded -or $run.Progress.HistoryId){return}
        try{
            $entry=Start-CenmBoxHistory -Box $run.Row.Tag
            $entry.Record.Started=$run.Created
            if($run.Progress.Uploads){$value=$run.Progress.Uploads.PSObject.Properties['0'];if($value){$entry.Record.Uploaded=[int]$value.Value.Uploaded}}
            Update-CenmBoxHistory -Entry $entry -State cancelled -ErrorMessage $message
            $run.CancelHistoryRecorded=$true
        }catch{Write-CenmLog 'CANCEL_HISTORY_WRITE_FAILED' @{Error=(Get-CenmErrorText $_)}}
    }
    $cancelRow={
        param($row)
        $run=$state.Runs|Where-Object{[object]::ReferenceEquals($_.Row,$row)}|Select-Object -First 1
        if(-not $run -or $run.CancelRequested){return}
        try{
            [IO.File]::WriteAllText($run.CancelPath,'cancel',[Text.UTF8Encoding]::new($false))
            $run.CancelRequested=$true
            if(-not $run.Process){
                $row.Cells['Status'].Value='Đã hủy'
                & $recordCancelled $run 'Đã hủy trước khi bắt đầu upload.'
                Remove-Item -LiteralPath (Join-Path $run.RunPath 'login.xml') -Force -ErrorAction SilentlyContinue
                $null=$state.Runs.Remove($run)
            }else{
                $row.Cells['Status'].Value='Đang hủy'
                $row.Cells['Status'].ToolTipText='Đang chờ xác nhận file đã gửi, rồi dừng trước thao tác tiếp theo.'
            }
            & $refreshStarts
        }catch{& $showClientError $_}
    }
    $timer=New-Object Windows.Forms.Timer
    $timer.Interval=500
    $timer.Add_Tick({
        if($state.Polling){return}
        $state.Polling=$true
        try{
            foreach($browser in @($state.Browsers.Values)){
                if(-not $browser.Visible){$null=Set-CenmChromeVisible -Browser $browser -Visible $false}
            }
            & $scanWatchedRoots
            & $dispatch
            foreach($run in @($state.Runs.ToArray())){
                if(-not $run.Process){continue}
                $row=$run.Row
                try{
                    # Atomic status replacement can briefly hide the file. Retain the last snapshot.
                    if([IO.File]::Exists($run.StatusPath)){
                        $stream=$null;$reader=$null
                        try{
                            $stream=[IO.File]::Open($run.StatusPath,'Open','Read',([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
                            $reader=[IO.StreamReader]::new($stream,[Text.Encoding]::UTF8)
                            $run.Progress=$reader.ReadToEnd()|ConvertFrom-Json
                        }catch{ }finally{if($reader){$reader.Dispose()}elseif($stream){$stream.Dispose()}}
                    }
                    $progress=$run.Progress
                    if($progress){
                        $run.LastMessage=[string]$progress.Message
                        if($editionSlug -eq 'Kiet' -and $run.LastMessage){$row.Cells['Status'].ToolTipText=$run.LastMessage}
                        if($progress.Browsers){
                            $browserInfo=$progress.Browsers.PSObject.Properties['0']
                            if($null -ne $browserInfo){
                                $key='{0}:{1}' -f $browserInfo.Value.ProcessId,$browserInfo.Value.StartedAt
                                if(-not $state.Browsers.ContainsKey($key)){
                                    $state.Browsers[$key]=@{ProcessId=$browserInfo.Value.ProcessId;StartedAt=$browserInfo.Value.StartedAt;Visible=$false}
                                    $null=Set-CenmChromeVisible -Browser $state.Browsers[$key] -Visible $false
                                }
                                $row.Cells['Browser'].Tag=$state.Browsers[$key]
                            }
                        }
                        if($progress.Uploads){
                            $counts=$progress.Uploads.PSObject.Properties['0']
                            if($null -ne $counts){$row.Cells['Uploaded'].Value='{0} / {1}' -f $counts.Value.Uploaded,$counts.Value.Total}
                        }
                        if($progress.State -eq 'failed'){
                            $run.ErrorInfo=$progress.ErrorInfo
                            if(-not $run.ErrorInfo){$run.ErrorInfo=New-CenmErrorInfo -Message $progress.Message}
                        }
                        # Full counts are progress only; the worker must finish successfully first.
                        $row.Cells['Status'].Value=if($run.CancelRequested){'Đang hủy'}elseif($progress.State -in @('completed','box-completed')){'Đang hoàn tất'}else{'Đang xử lý'}
                    }
                    if(-not $run.Process.HasExited){continue}
                    $run.Process.WaitForExit();$run.Process.Refresh()
                    # The worker can write its final snapshot between the read above
                    # and exiting. Read again after exit before deciding success/failure.
                    try{
                        $stream=[IO.File]::Open($run.StatusPath,'Open','Read',([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
                        $reader=[IO.StreamReader]::new($stream,[Text.Encoding]::UTF8)
                        try{$progress=$reader.ReadToEnd()|ConvertFrom-Json;$run.Progress=$progress;$run.LastMessage=[string]$progress.Message}finally{$reader.Dispose()}
                    }catch{ }
                    if($progress.Uploads){$finalCounts=$progress.Uploads.PSObject.Properties['0'];if($null -ne $finalCounts){$row.Cells['Uploaded'].Value='{0} / {1}' -f $finalCounts.Value.Uploaded,$finalCounts.Value.Total}}
                    if($progress.State -eq 'failed' -and $progress.ErrorInfo){$run.ErrorInfo=$progress.ErrorInfo}
                    $counts=if($progress.Uploads){$progress.Uploads.PSObject.Properties['0']}else{$null}
                    $completed=$run.Process.ExitCode -eq 0 -and $progress.State -eq 'completed' -and $null -ne $counts -and $counts.Value.Total -gt 0 -and $counts.Value.Uploaded -eq $counts.Value.Total
                    if($completed){$row.Cells['Status'].Value='Hoàn thành'}
                    elseif($progress.State -in @('cancelled','cancelled-unconfirmed')){
                        $row.Cells['Status'].Value=if($progress.State -eq 'cancelled-unconfirmed'){'Đã hủy (chưa xác nhận)'}else{'Đã hủy'}
                        $row.Cells['Status'].ToolTipText=$run.LastMessage
                        & $recordCancelled $run $run.LastMessage
                    }
                    else{
                        $row.Cells['Status'].Value='Lỗi'
                        if(-not $run.ErrorInfo){$run.ErrorInfo=New-CenmErrorInfo -Message ('Thùng chưa hoàn thành. '+$run.LastMessage)}
                        $row.Cells['Status'].Tag=$run.ErrorInfo;$row.Cells['Status'].ToolTipText=$run.ErrorInfo.Message
                        $row.DefaultCellStyle.BackColor=[Drawing.Color]::FromArgb(254,242,242)
                    }
                    # Real workers save history before their final snapshot. Keep
                    # a fallback for workers that exit without a history record.
                    if(-not $progress.HistoryId -and $progress.State -notin @('cancelled','cancelled-unconfirmed')){
                        $entry=Start-CenmBoxHistory -Box $row.Tag
                        $entry.Record.Started=$run.Created
                        $savedState=if($completed){'completed'}else{'failed'}
                        $savedUploaded=if($counts){[int]$counts.Value.Uploaded}else{0}
                        Update-CenmBoxHistory -Entry $entry -Uploaded $savedUploaded -State $savedState -ErrorMessage $(if($completed){''}else{$run.ErrorInfo.Message})
                    }
                    $run.Process.Dispose();$run.Process=$null
                    $row.Cells['Browser'].Tag=$null;$row.Cells['Browser'].Value='Đã đóng'
                    Remove-Item -LiteralPath (Join-Path $run.RunPath 'login.xml') -Force -ErrorAction SilentlyContinue
                    $null=$state.Runs.Remove($run)
                    if($completed){$grid.Rows.Remove($row)}
                    if($editionSlug -eq 'Kiet'){
                        if($state.Runs.Count -gt 0){$note.Text='Đợi xíu, Kiệt đang làm nè...'}
                        elseif(@($grid.Rows|Where-Object{[string]$_.Cells['Status'].Value -eq 'Lỗi'}).Count -gt 0){$note.Text='Kiệt gặp lỗi rồi, xem dòng màu đỏ nha.'}
                        else{$note.Text='Kiệt làm xong hết rồi!'}
                    }
                    & $refreshStarts
                    if($run.ErrorInfo){
                        $note.Text='Có thùng lỗi (dòng màu đỏ). Đang tiếp tục các thùng còn lại; xem chi tiết hoặc lịch sử để xử lý sau.'
                        Write-CenmLog 'QUEUE_BOX_FAILED_CONTINUING' @{Box=$row.Tag.Name;Error=$run.ErrorInfo.Message;WorkerLog=$run.ErrorInfo.LogPath;Detail=$run.ErrorInfo.Detail;WorkerOutput=(Join-Path $run.RunPath 'stdout.txt');WorkerError=(Join-Path $run.RunPath 'stderr.txt')}
                    }
                }catch{& $showErrorInfo (New-CenmErrorInfo -Message (Get-CenmErrorText $_))}
            }
            & $dispatch
        }finally{$state.Polling=$false}
    })
    $form.Add_FormClosing({param($sender,$eventArgs)
        if($state.Runs.Count -gt 0){$eventArgs.Cancel=$true;$null=[Windows.Forms.MessageBox]::Show($form,'Đang xử lý hoặc có dòng đang chờ. Hãy đợi hoàn tất trước khi đóng client.','CENM','OK','Information')}
        else{
            # Preserve v1.1.2: reveal owned hidden Chrome windows when closing the client.
            foreach($browser in @($state.Browsers.Values)){$null=Set-CenmChromeVisible -Browser $browser -Visible $true}
        }
    })
    & $refreshStarts
    if($OnReady){& $OnReady ([pscustomobject]@{Form=$form;Grid=$grid;User=$user;Password=$pass;Remember=$remember;State=$state;StartRow=$startRow;StartSelected=$startSelected;CancelSelected=$cancelSelected;SelectRows=$selectRows;ClearRows=$clearRows;AddBoxes=$addBoxes;ScanWatchedRoots=$scanWatchedRoots;WatchPath=$watchPath;SetWatchRoot=$setWatchRoot;RemoveRows=$remove;Refresh=$refreshStarts})}
    $timer.Start()
    try{$null=$form.ShowDialog()}finally{$timer.Stop();$timer.Dispose();$form.Dispose()}
