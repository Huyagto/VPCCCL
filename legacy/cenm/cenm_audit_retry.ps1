function Wait-CenmAuditRetry {
 param([int]$Seconds,[int]$Attempt,[string]$Reason,[ValidateSet('auto','manual','settle')][string]$Kind='auto')
 $deadline=if($Kind -eq 'manual'){[datetime]::MaxValue}else{[datetime]::UtcNow.AddSeconds($Seconds)}
 $last=-2
 Write-CenmLog 'AUDIT_RETRY_WAIT' @{Kind=$Kind;Attempt=$Attempt;Seconds=$Seconds;Reason=$Reason}
 while($true){
  Assert-CenmNotCancelled
  $remaining=if($Kind -eq 'manual'){-1}else{[int][math]::Ceiling(($deadline-[datetime]::UtcNow).TotalSeconds)}
  if($remaining -ne $last){Write-Host ("CENMAUDIT|RETRY_WAIT|$remaining|$Attempt|$Kind|"+($Reason -replace '[\r\n|]',' '));$last=$remaining}
  if($Kind -ne 'settle' -and $env:CENM_AUDIT_RETRY_FILE -and [IO.File]::Exists($env:CENM_AUDIT_RETRY_FILE)){
   [IO.File]::Delete($env:CENM_AUDIT_RETRY_FILE);break
  }
  if($Kind -ne 'manual' -and $remaining -le 0){break}
  Start-Sleep -Milliseconds 250
 }
 Write-Host 'CENMAUDIT|RETRY_RUNNING|'
}
function Restart-CenmAuditPermissionSession {
 param([string]$SessionId)
 Assert-CenmNotCancelled
 Write-CenmAuditProgress STATUS 'Đang đăng nhập lại CENM và kiểm tra quyền Token…'
 Close-CenmOwnedChrome
 New-CenmOwnedChrome
 Open-CenmAuthenticatedPage -SessionId $SessionId
 Publish-CenmAuditSessionReady -SessionId $script:CenmActiveSessionId
 Write-CenmLog 'AUDIT_PERMISSION_SESSION_RENEWED'
}
function Restart-CenmAuditConnectionSession {
 param([string]$SessionId)
 Assert-CenmNotCancelled
 Write-CenmAuditProgress STATUS 'Dang tao phien CENM moi de khoi phuc ket noi; giu nguyen tien do da ky.'
 Close-CenmOwnedChrome
 New-CenmOwnedChrome
 Open-CenmAuthenticatedPage -SessionId $SessionId
 Publish-CenmAuditSessionReady -SessionId $script:CenmActiveSessionId
 $script:CenmAuditConnectionRecoveryUtc=[datetime]::UtcNow
 Write-CenmLog 'AUDIT_CONNECTION_SESSION_RENEWED'
}
function Test-CenmAuditRecentSessionRecovery {
 $now=[datetime]::UtcNow
 if($script:CenmLogPath -and [IO.File]::Exists($script:CenmLogPath)){
  foreach($line in Get-Content -LiteralPath $script:CenmLogPath -Encoding UTF8 -Tail 200 -ErrorAction SilentlyContinue){
   try{
    $event=$line|ConvertFrom-Json -ErrorAction Stop
    if($event.Event -ne 'READ_RETRY'){continue}
    $time=[datetimeoffset]::Parse([string]$event.Time).UtcDateTime
    if($time -le $now -and $time -ge $now.AddSeconds(-120) -and ($script:CenmAuditConnectionRecoveryUtc -isnot [datetime] -or $time -gt $script:CenmAuditConnectionRecoveryUtc)){$script:CenmAuditConnectionRecoveryUtc=$time}
   }catch{}
  }
 }
 $recovery=$script:CenmAuditConnectionRecoveryUtc
 $signed=$script:CenmAuditLastConfirmedTcUtc
 $consumed=$script:CenmAuditPermissionRecoveryConsumedUtc
 if($recovery -isnot [datetime] -or $signed -isnot [datetime]){return $false}
 if($recovery -gt $now -or $recovery -lt $now.AddSeconds(-120)){return $false}
 if($signed -gt $recovery -or $signed -lt $recovery.AddMinutes(-10)){return $false}
 if($consumed -is [datetime] -and $signed -le $consumed){return $false}
 return $true
}
function Invoke-CenmAuditWithRetry {
 param([string]$SessionId,[string]$DownloadDirectory,[hashtable]$Options)
 $job=$Options.Clone();$attempt=0;$fileRounds=0;$renewPermissionSession=$false;$renewConnectionSession=$false
 if(-not $env:CENM_AUDIT_RETRY_FILE){$env:CENM_AUDIT_RETRY_FILE=$job.ReportPath+'.retry-request'}
 while($true){
  Assert-CenmNotCancelled
  try{
   if($renewPermissionSession){Restart-CenmAuditPermissionSession -SessionId $SessionId;$renewPermissionSession=$false}
   elseif($renewConnectionSession){Restart-CenmAuditConnectionSession -SessionId $SessionId;$renewConnectionSession=$false}
   Invoke-CenmAudit -SessionId $SessionId -DownloadDirectory $DownloadDirectory @job;return
  }
  catch{
   if(Test-CenmCancelledRecord $_){throw}
   $attempt++;$message=Get-CenmErrorText $_
   $connection=(Test-CenmVerificationConnectionError $_) -or $_.Exception.Data['CenmConnectionFailure']
   $incomplete=$_.Exception.Data['CenmAuditIncomplete'] -or $message -match 'CENM_AUDIT_INCOMPLETE'
   $readOnlyPending=[bool]$_.Exception.Data['CenmReadOnlyPending']
   if($incomplete -and -not $connection -and -not $readOnlyPending){$fileRounds++}
   $permissionDenied=Test-CenmAuditTokenPermissionNotice $message
   $recoverSession=$permissionDenied -and (Test-CenmAuditRecentSessionRecovery)
   $pluginError=[string]$_.Exception.Data['CenmPluginError']
   $transientPlugin=[bool]$pluginError -and $incomplete -and [bool]$_.Exception.Data['CenmTransientPluginError'] -and -not $permissionDenied
   $manual=[bool]$pluginError -or $permissionDenied -or (-not $connection -and -not $incomplete) -or ($fileRounds -ge 3)
   if($message -match 'từ chối quyền|TOKEN_PERMISSION|không xác định duy nhất|Tên tệp đã chọn không hợp lệ|Cannot verify|Another attachment|GridX contains'){$manual=$true}
   if($recoverSession -and -not $pluginError){
    $manual=$false
    $script:CenmAuditPermissionRecoveryConsumedUtc=$script:CenmAuditConnectionRecoveryUtc
    Write-CenmLog 'AUDIT_PERMISSION_AFTER_RECOVERY' @{RecoveryUtc=$script:CenmAuditConnectionRecoveryUtc.ToString('o');LastConfirmedTcUtc=$script:CenmAuditLastConfirmedTcUtc.ToString('o');AutomaticRenewal=$true}
   }
   if($transientPlugin){$manual=$false;$fileRounds=0}
   $kind=if($manual){'manual'}else{'auto'}
   $reason=if($pluginError -match 'CENM_SOURCE_EMPTY'){'CENM trả nguồn ký rỗng. Cần khôi phục PDF đúng trên CENM; ứng dụng không tự gửi lại chữ ký. Chi tiết: '+$pluginError}
    elseif($transientPlugin){'Máy chủ dấu thời gian CENM tạm lỗi HTTP 502/503/504. Đang chờ rồi kiểm tra lại hồ sơ trước khi ký tiếp; tiến độ đã lưu.'}
    elseif($pluginError){'YTS báo lỗi ký cho tệp này. Đã giữ tiến độ, không tự gửi lại lệnh ký. Chi tiết: '+$pluginError}
    elseif($recoverSession){'CENM từ chối Token ngay sau khi phục hồi phiên. Đang tự đăng nhập lại một lần, giữ nguyên tài khoản và kiểm tra lại đúng hồ sơ.'}
    elseif($permissionDenied){'CENM từ chối serial/vai trò Token. Kiểm tra Token và quyền ký; bấm Thử lại ngay để đăng nhập phiên mới và kiểm tra lại hồ sơ. Chi tiết: '+$message}
    elseif($message -match 'CENM_TOKEN_NOT_READY'){'Không đọc được serial Token. Kiểm tra USB Token và chọn đúng chứng thư số, sau đó bấm Thử lại ngay. Tiến độ đã lưu vẫn giữ nguyên.'}
    elseif($manual){'Chưa hoàn tất. Kiểm tra Token/tệp rồi bấm Thử lại ngay; tiến độ vẫn được giữ.'}
    elseif($message -match 'CENM_SERVICE_UNAVAILABLE'){'May chu CENM tam thoi khong san sang (HTTP 50x). Dang cho tu ket noi lai; khong phai loi Token. '+$message}
    else{'Đang giữ phần chưa hoàn tất để phục hồi và thử lại; không chạy lại tệp đã xác nhận.'}
   Write-CenmLog 'AUDIT_PASS_INCOMPLETE' @{Attempt=$attempt;Manual=$manual;Error=$message;PluginError=$pluginError}
   Wait-CenmAuditRetry -Seconds ([math]::Min(60,5*[math]::Pow(2,[math]::Min(4,$attempt-1)))) -Attempt $attempt -Reason $reason -Kind $kind
   if($permissionDenied){$renewPermissionSession=$true}
   if($connection){$renewConnectionSession=$true}
   if($manual){$fileRounds=0}
   $job.Resume=$true
  }
 }
}
