    . (Join-Path $PSScriptRoot 'cenm_scan_state.ps1')
    $queueStatePath=Join-Path $root ('queue-state/'+[guid]::NewGuid().ToString('N')+'.json')
    $queuePersistence=@{Last='';Restoring=$false}
    $saveQueue={
        if($queuePersistence.Restoring -or $state.PauseExit -or $form.IsDisposed -or $form.Disposing -or $grid.IsDisposed -or $grid.Disposing){return}
        $queuePersistence.Saved=$false
        try{
            $rows=@(foreach($row in $grid.Rows){if($row.Tag -and [string]$row.Cells['Status'].Value -notin @('Hoàn thành','Hoàn tất')){
                $run=$state.Runs|Where-Object {[object]::ReferenceEquals($_.Row,$row)}|Select-Object -First 1
                @{Box=$row.Tag;Status=[string]$row.Cells['Status'].Value;Uploaded=[string]$row.Cells['Uploaded'].Value;Total=[int]$row.Cells['Uploaded'].Tag;Chosen=($row.Cells['Chosen'].Value -eq $true);Queued=[bool]$run;RunPath=$(if($run){$run.RunPath})}
            }})
            $snapshot=@{Version=1;State='saved';Message='Scan queue';Machine=[Environment]::MachineName;OwnerPid=$PID;OwnerStartedUtc=(Get-Process -Id $PID).StartTime.ToUniversalTime().ToString('o');Rows=$rows}
            $json=$snapshot|ConvertTo-Json -Depth 12 -Compress
            if($json -cne $queuePersistence.Last){Write-CenmStatusSnapshot $queueStatePath $json;$queuePersistence.Last=$json}
            $queuePersistence.Saved=$true
        }catch{Write-CenmLog 'QUEUE_SAVE_FAILED' @{Error=(Get-CenmErrorText $_)};$note.Text='Chưa lưu được hàng đợi. Kiểm tra ổ dữ liệu trước khi đóng app.'}
    }
    $sources=@(Get-CenmSavedScanQueues $root|Sort-Object LastWriteUtc -Descending)
    $queuePersistence.Restoring=$true
    try{
        $known=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
        foreach($source in $sources){foreach($saved in $source.Snapshot.Rows){
            if(-not $saved.Box.Path -or -not $known.Add([string]$saved.Box.Path)){continue}
            $index=$grid.Rows.Add();$row=$grid.Rows[$index];$row.Tag=$saved.Box
            $row.Cells['Number'].Value=$saved.Box.SoThung;$row.Cells['Folder'].Value=$saved.Box.Path
            $row.Cells['Status'].Value='Sẵn sàng';$row.Cells['Status'].ToolTipText='Đã khôi phục tiến độ. Bấm Chạy các dòng đã tích để tiếp tục.'
            $row.Cells['Uploaded'].Tag=[int]$saved.Total;$row.Cells['Uploaded'].Value=[string]$saved.Uploaded
            $row.Cells['Chosen'].Value=([bool]$saved.Queued -or [bool]$saved.Chosen);$row.Cells['Browser'].Value='Xem Chrome'
        }}
    }finally{$queuePersistence.Restoring=$false}
    & $saveQueue
    if($queuePersistence.Last){foreach($source in $sources){Write-CenmStatusSnapshot $source.Path (@{Version=1;State='consumed';Message='Restored by another Scan window';Destination=$queueStatePath}|ConvertTo-Json -Compress)}}
    if($sources.Count){$note.Text='Đã khôi phục hàng đợi và số đếm. Kiểm tra tài khoản, rồi bấm Chạy các dòng đã tích; không tự mở phiên trùng.'}
    $grid.Add_RowsRemoved({& $saveQueue})
    $form.Add_FormClosing({& $saveQueue})
    $pauseExit=[Windows.Forms.Button]::new();$pauseExit.Text='Lưu và đóng';$pauseExit.AutoSize=$true
    $batchActions.Controls.Add($pauseExit)
    $pauseExit.Add_Click({
        & $saveQueue
        if(-not $queuePersistence.Saved){$note.Text='Chưa lưu được hàng đợi; giữ cửa sổ để kiểm tra ổ dữ liệu.';return}
        $state.PauseExit=$true;$pauseExit.Enabled=$false;$startSelected.Enabled=$false
        $note.Text='Đã lưu hàng đợi. Đang chờ xử lý tệp cuối và đóng Chrome an toàn…'
        foreach($run in @($state.Runs.ToArray())){& $cancelRow $run.Row}
        if($state.Runs.Count -eq 0){$form.Close()}
    })
