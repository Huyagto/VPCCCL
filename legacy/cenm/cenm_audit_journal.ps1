function Get-CenmSigningJournalLocation {
 param([string]$RowId,$Attachment,[string]$ExpectedNumber)
 if(-not $env:CENM_SIGNING_JOURNAL_ROOT){return}
 $hash=[Security.Cryptography.SHA256]::Create()
 try{$key=[BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes((ConvertTo-Json -InputObject @($RowId,$Attachment.id,([string]$Attachment.name).Normalize([Text.NormalizationForm]::FormKC).Trim().ToLowerInvariant(),$ExpectedNumber) -Compress)))).Replace('-','')}finally{$hash.Dispose()}
 @{Key=$key;Path=(Join-Path $env:CENM_SIGNING_JOURNAL_ROOT ($key.Substring(0,2)+'/'+$key.Substring(0,32)+'.json'))}
}
function Write-CenmSigningJournal {
 param([string]$RowId,$Attachment,[string]$ExpectedNumber,$Attempt,$State,[ValidateSet('submitted','confirmed','uncertain')][string]$Phase)
 $location=Get-CenmSigningJournalLocation $RowId $Attachment $ExpectedNumber
 if(-not $location){return}
 $record=@{Version=1;State=$Phase;Message='Token signing journal';Key=$location.Key;RowId=$RowId;FileId=[string]$Attachment.id;Name=[string]$Attachment.name;Number=$ExpectedNumber;
  SubmittedUtc=[string]$Attempt.SubmittedUtc;SuccessObserved=[bool]$Attempt.SuccessObserved;PinAttempted=[bool]$Attempt.PinAttempted;PinMayHaveBeenUsed=($Phase -eq 'submitted' -and [bool]$State.Pin);Submissions=[int]$Attempt.Submissions;Utc=[datetime]::UtcNow.ToString('o')}
 Write-CenmStatusSnapshot -Path $location.Path -Json ($record|ConvertTo-Json -Depth 5 -Compress)
}
function Get-CenmSigningRetryGate {
 param([string]$SessionId,[string]$RowId,$Attachment,[string]$ExpectedNumber,$State)
 $State.PreviousPinAttempted=$false
 $State.JournalAwaitingAck=$false
 $location=Get-CenmSigningJournalLocation $RowId $Attachment $ExpectedNumber
 if(-not $location -or -not [IO.Directory]::Exists((Split-Path $location.Path -Parent))){return 'PROCEED'}
 $file=Get-ChildItem -LiteralPath (Split-Path $location.Path -Parent) -Filter ([IO.Path]::GetFileName($location.Path)+'.s*.json') -File|Sort-Object Name -Descending|Select-Object -First 1
 if(-not $file){return 'PROCEED'}
 $native=Get-CenmAuditAttachmentControl -SessionId $SessionId -RowId $RowId -Attachment $Attachment -ExpectedNumber $ExpectedNumber -Action TokenState
 if($native.state -eq 'SIGNED'){
  $confirmed=@{SubmittedUtc=[datetime]::UtcNow.ToString('o');SuccessObserved=$true;PinAttempted=$false;Submissions=0}
  try{Write-CenmSigningJournal -RowId $RowId -Attachment $Attachment -ExpectedNumber $ExpectedNumber -Attempt $confirmed -State $State -Phase confirmed}catch{Write-CenmLog 'AUDIT_JOURNAL_FINALIZE_PENDING' @{RowId=$RowId;FileId=[string]$Attachment.id}}
  return 'ALREADY_SIGNED'
 }
 try{$record=[IO.File]::ReadAllText($file.FullName,[Text.Encoding]::UTF8)|ConvertFrom-Json -ErrorAction Stop}catch{throw 'CENM_JOURNAL_UNREADABLE: Chưa đọc được trạng thái lần ký trước; không gửi lại lệnh ký.'}
 if($record.Version -ne 1 -or $record.Key -cne $location.Key -or $record.RowId -cne $RowId -or $record.FileId -cne [string]$Attachment.id -or $record.Name -cne [string]$Attachment.name -or $record.Number -cne $ExpectedNumber){throw 'CENM_JOURNAL_UNREADABLE: Nhật ký không khớp đúng tệp đã chọn.'}
 if($record.State -eq 'confirmed'){return 'PROCEED'}
 $State.PreviousPinAttempted=[bool]$record.PinAttempted -or [bool]$record.PinMayHaveBeenUsed
 if($record.SuccessObserved){
  $State.JournalAwaitingAck=$true
  Write-CenmAuditProgress EVENT 'Lần trước CENM đã báo thành công nhưng chưa đọc lại được dấu TC. Chỉ kiểm tra lại, không gửi thêm chữ ký.'
  return 'SIGN_UNCONFIRMED'
 }
 try{$submitted=[datetime]::Parse($record.SubmittedUtc,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind)}catch{throw 'CENM_JOURNAL_UNREADABLE: Thời điểm lần ký trước không hợp lệ.'}
 if($submitted -gt [datetime]::UtcNow.AddSeconds(5)){throw 'CENM_JOURNAL_UNREADABLE: Cần kiểm tra lại thời gian máy trước khi thử lại.'}
 $until=$submitted.ToUniversalTime().AddSeconds(30)
 $seconds=[math]::Max(0,[int][math]::Ceiling(($until-[datetime]::UtcNow).TotalSeconds))
 if($seconds -gt 0){
  if(Get-Command Wait-CenmAuditRetry -ErrorAction SilentlyContinue){Wait-CenmAuditRetry -Seconds $seconds -Attempt 0 -Kind settle -Reason 'Đang chờ kết quả lần ký trước và đọc lại CENM; chưa gửi lệnh ký mới.'}
  else{while([datetime]::UtcNow -lt $until){Assert-CenmNotCancelled;Start-Sleep -Milliseconds 250}}
 }
 if(@(Get-CenmViettelPinDialog).Count){return 'SIGN_UNCONFIRMED'}
 for($check=0;$check -lt 2;$check++){
  Assert-CenmNotCancelled
  Update-CenmAuditSignedDossierView -SessionId $SessionId -RowId $RowId
  $fresh=Get-CenmAuditAttachmentControl -SessionId $SessionId -RowId $RowId -Attachment $Attachment -ExpectedNumber $ExpectedNumber -Action TokenState
  if($fresh.state -eq 'SIGNED'){return 'ALREADY_SIGNED'}
  if($fresh.state -ne 'UNSIGNED'){return 'SIGN_UNCONFIRMED'}
  if($check -eq 0){for($pause=0;$pause -lt 3;$pause++){Assert-CenmNotCancelled;Start-Sleep -Milliseconds 250}}
 }
 $source=Get-CenmAuditSigningSourceState -SessionId $SessionId -RowId $RowId -Attachment $Attachment
 if($source.state -eq 'EMPTY'){
  $State.LastSigningSourceReason=[string]$source.reason
  Write-CenmLog 'AUDIT_SOURCE_EMPTY_BLOCKED' @{RowId=$RowId;FileId=[string]$Attachment.id;Reason=[string]$source.reason}
  $State.LastSigningError="CENM_SOURCE_EMPTY: Bỏ qua tệp $($Attachment.name) vì nguồn PDF rỗng hoặc không tồn tại; tiếp tục ký các tệp sau."
  return 'SOURCE_FILE_EMPTY'
 }
 if($source.state -ne 'PRESENT'){throw 'CENM_RELOGIN_REQUIRED: Chưa xác minh được dữ liệu nguồn trước khi thử lại; chưa gửi lệnh ký.'}
 Write-CenmLog 'AUDIT_PREVIOUS_SUBMISSION_RECHECKED' @{RowId=$RowId;FileId=[string]$Attachment.id;FreshUnsignedReads=2}
 return 'PROCEED'
}
