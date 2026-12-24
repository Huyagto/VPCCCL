function Get-CenmScanStateKey {
 param([string]$Text)
 $sha=[Security.Cryptography.SHA256]::Create()
 try{return [BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($Text.ToLowerInvariant()))).Replace('-','')}finally{$sha.Dispose()}
}
function Wait-CenmScanRecovery {
 param([int]$Seconds)
 $deadline=[datetime]::UtcNow.AddSeconds($Seconds)
 while([datetime]::UtcNow -lt $deadline){Assert-CenmNotCancelled;Start-Sleep -Milliseconds 250}
}
function Invoke-CenmScanWorkWithRetry {
 param([string]$SessionId,[scriptblock]$Operation)
 $attempt=0
 while($true){
  Assert-CenmNotCancelled
  try{& $Operation;return}catch{
   if((Test-CenmCancelledRecord $_) -or -not (Test-CenmVerificationConnectionError $_)){throw}
   $attempt++;$delay=[int][math]::Min(60,5*[math]::Pow(2,[math]::Min(4,$attempt-1)))
   if($script:CenmMutationPending){$delay=[math]::Max(30,$delay)}
   Write-CenmLog 'SCAN_BOX_RECOVERY_WAIT' @{Attempt=$attempt;Seconds=$delay;Error=(Get-CenmErrorText $_)}
   Set-CenmClientStatus "Đang giữ tiến độ, chờ khôi phục kết nối ($delay giây); các thùng còn lại vẫn trong hàng đợi." $script:CenmActiveBoxIndex
   Wait-CenmScanRecovery -Seconds $delay
   try{Restart-CenmConnection -SessionId $SessionId}catch{
    if((Test-CenmCancelledRecord $_) -or -not (Test-CenmVerificationConnectionError $_)){throw}
    Write-CenmLog 'SCAN_BOX_RECOVERY_PENDING' @{Attempt=$attempt;Error=(Get-CenmErrorText $_)}
   }
  }
 }
}
function Open-CenmScanProgress {
 param([string]$Folder,$Files)
 $identity=(@($Files|Sort-Object Name|ForEach-Object {$_.Name+'|'+$_.Length+'|'+$_.LastWriteTimeUtc.Ticks}) -join "`n")
 $key=Get-CenmScanStateKey ([IO.Path]::GetFullPath($Folder))
 $scope=if($accountKey){[string]$accountKey}else{'unscoped'}
 $path=Join-Path (Get-CenmDataDirectory) ('scan-progress/'+$scope+'/'+$key+'.json')
 $fingerprint=Get-CenmScanStateKey $identity
 $saved=if($accountKey){Read-CenmStatusSnapshot $path}
 $rows=@{};if($saved -and $saved.Version -eq 1 -and $saved.Fingerprint -eq $fingerprint){foreach($row in $saved.Rows){$rows[[string]$row.LookupKey]=$row}}
 return @{Path=$path;Fingerprint=$fingerprint;Rows=$rows;Folder=$Folder;CanResume=[bool]$accountKey}
}
function Save-CenmScanVerifiedRow {
 param($Store,$Row,[string]$CC)
 if(-not $Store.CanResume){return}
 $Store.Rows[[string]$Row.LookupKey]=@{LookupKey=$Row.LookupKey;Id=$Row.Id;Page=$Row.Page;DateFrom=$Row.DateFrom;DateTo=$Row.DateTo;CC=$CC}
 $snapshot=@{Version=1;State='running';Message='Verified Scan progress';Folder=$Store.Folder;Fingerprint=$Store.Fingerprint;Rows=@($Store.Rows.Values)}
 Write-CenmStatusSnapshot -Path $Store.Path -Json ($snapshot|ConvertTo-Json -Depth 8 -Compress)
}
function Test-CenmScanQueueOwnerLive {
 param($Snapshot)
 if($Snapshot.Machine -ne [Environment]::MachineName){return $false}
 try{$p=Get-Process -Id ([int]$Snapshot.OwnerPid) -ErrorAction Stop;return $p.StartTime.ToUniversalTime().ToString('o') -eq $Snapshot.OwnerStartedUtc}catch{return $false}
}
function Get-CenmSavedScanQueues {
 param([string]$Root)
 $directory=Join-Path $Root 'queue-state';if(-not (Test-Path -LiteralPath $directory)){return}
 foreach($group in Get-ChildItem -LiteralPath $directory -File -Filter '*.json.s*.json'|Group-Object {$_.Name -replace '\.s.*$',''}){
  $snapshot=Read-CenmStatusSnapshot (Join-Path $directory $group.Name)
  if($snapshot -and $snapshot.Version -eq 1 -and $snapshot.State -ne 'consumed' -and -not (Test-CenmScanQueueOwnerLive $snapshot)){
   [pscustomobject]@{Path=(Join-Path $directory $group.Name);Snapshot=$snapshot;LastWriteUtc=($group.Group|Sort-Object LastWriteTimeUtc -Descending|Select-Object -First 1).LastWriteTimeUtc}
  }
 }
}
