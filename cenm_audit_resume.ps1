function script:Get-CenmAuditResumeRows {
 param([string]$ReportPath,[bool]$SignOnly)
 if(-not [IO.File]::Exists($ReportPath)){return}
 try{
  foreach($row in Import-Csv -LiteralPath $ReportPath -Encoding UTF8){
   if($row.DossierId -notmatch '^[1-9][0-9]+$' -or $row.Page -notmatch '^[1-9][0-9]*$'){continue}
   $valid=if($SignOnly){$row.SignatureStatus -in 'SIGNED','ALREADY_SIGNED','NO_FILE'}else{$row.ContentStatus -in 'MATCH','MISMATCH','NUMBER_NOT_FOUND','NO_FILE','SKIPPED_SIGNED'}
   if($SignOnly -and $row.SignatureStatus -eq 'SEE_ATTACHMENT_CHECKS'){
    try{$checks=@($row.AttachmentChecks|ConvertFrom-Json|ForEach-Object {$_});$valid=$checks.Count -gt 0 -and -not @($checks|Where-Object SignatureStatus -NotIn 'SIGNED','ALREADY_SIGNED').Count}catch{$valid=$false}
   }
   if($valid -and -not $row.Error){$row}
  }
 }catch{Write-CenmAuditProgress EVENT 'Báo cáo có phần chưa đọc được; hồ sơ chưa xác nhận sẽ được kiểm tra lại.'}
}
function script:Invoke-CenmAuditQueueParts {
 param([string]$SessionId,[string]$DownloadDirectory,$Options,[object[]]$Parts)
 $errors=0
 foreach($part in $Parts){
  Assert-CenmNotCancelled
  Write-Host ('CENMQUEUE|START|'+$part.Index)
  $job=$Options.Clone()
  $job.FromYear=[int]$part.FirstYear;$job.ToYear=[int]$part.LastYear
  $job.FirstMonth=[int]$part.FirstMonth;$job.LastMonth=[int]$part.LastMonth;$job.ReportPath=[string]$part.ReportPath
  try{
   Invoke-CenmAudit -SessionId $SessionId -DownloadDirectory $DownloadDirectory @job
   Write-Host ('CENMQUEUE|DONE|'+$part.Index)
  }catch{
   if(Test-CenmCancelledRecord $_){throw}
   $errors++
   Write-CenmAuditProgress INCOMPLETE (Get-CenmErrorText $_)
   Write-Host ('CENMQUEUE|FAILED|'+$part.Index)
  }
 }
 if($errors){throw "Còn $errors phần chưa hoàn tất; tiến độ đã được giữ."}
}

function script:Save-CenmAuditResume {
 param([string]$ReportPath,[string]$Scope,$Checkpoint,$Totals,[int]$Count,[bool]$Complete=$false)
 $data=@{State=$(if($Complete){'completed'}else{'running'});Message='Audit progress';Scope=$Scope;Period=$Checkpoint.Period;Page=$Checkpoint.Page;Total=$Checkpoint.Total;Rows=$Checkpoint.Rows;Count=$Count;Totals=$Totals;CompletedPeriods=$script:CenmResumeCompletedPeriods}
 try{Write-CenmStatusSnapshot -Path ($ReportPath+'.progress') -Json ($data|ConvertTo-Json -Depth 6 -Compress)}catch{Write-CenmAuditProgress EVENT 'Chưa lưu được vị trí trang; kết quả hồ sơ vẫn nằm trong CSV.'}
}
function script:Set-CenmAuditResumePage {
 param([string]$SessionId,[int]$Page,[string]$ExpectedRows,[switch]$AllowPrefix)
 if($Page -le 1){return Get-CenmListPage -SessionId $SessionId -AllowEmpty}
 $null=Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{script=@'
const e=document.getElementById('ctl00_ContentPlaceHolder1_GR_lke_slide_an');
if(!e)throw new Error('Missing page control');e.value=String(arguments[0]);e.dispatchEvent(new Event('change',{bubbles:true}));return true;
'@;args=@($Page)}
 Start-Sleep -Milliseconds 500
 Wait-CenmPageIdle -SessionId $SessionId
 $state=Get-CenmListPage -SessionId $SessionId
 $actual=$state.rows.id -join ','
 if($state.page -eq $Page -and ($actual -eq $ExpectedRows -or ($AllowPrefix -and $ExpectedRows -and $actual.StartsWith($ExpectedRows+',')))){return $state}
 # An altered list is rechecked from page one; successful dossier IDs stay skipped.
 Set-CenmListPage -SessionId $SessionId -Page 1
}
function script:Import-CenmAuditLegacyResume {
 param([string]$ReportPath,[string]$CheckCachePath,[int]$Year,[int]$FirstMonth,[int]$LastMonth)
 if([IO.File]::Exists($ReportPath) -or $FirstMonth -ne $LastMonth -or -not $CheckCachePath){return}
 $cache=Open-CenmAuditCheckCache $CheckCachePath
 if(-not $cache.Signed.Count){return}
 $period='{0:D2}/{1}' -f $FirstMonth,$Year
 $best=@()
 foreach($file in Get-ChildItem -LiteralPath (Join-Path (Get-CenmAuditDataDirectory) 'BaoCao') -File -ErrorAction SilentlyContinue|Where-Object {$_.Extension -in '.csv','.audit-part'}){
  $rows=@(Get-CenmAuditResumeRows $file.FullName $true|Where-Object {$_.Period -eq $period -and [int]$_.Year -eq $Year})
  if($rows.Count -le $best.Count){continue}
  $verified=@(foreach($row in $rows){
   if($row.SignatureStatus -eq 'NO_FILE'){continue}
   $key=Get-CenmAuditSignedDossierKey @{id=$row.DossierId;number=$row.DossierNumber}
   if($key -and $cache.Signed.ContainsKey($key)){$row}
  })
  # Cache writes may lag a live legacy report. Keep verified rows and recheck
  # the others rather than discarding an entire month's progress.
  if($verified.Count){
   $ownedIds=@{};foreach($row in $verified){$ownedIds[[string]$row.DossierId]=$true}
   $verified=@($rows|Where-Object {$_.SignatureStatus -eq 'NO_FILE' -or $ownedIds.ContainsKey([string]$_.DossierId)})
   if($verified.Count -gt $best.Count){$best=$verified}
  }
 }
 if($best.Count){
  $null=[IO.Directory]::CreateDirectory((Split-Path $ReportPath -Parent))
  $best|Export-Csv -LiteralPath $ReportPath -NoTypeInformation -Encoding UTF8
  $last=[int]($best|Measure-Object Page -Maximum).Maximum
  $ids=@($best|Where-Object {[int]$_.Page -eq $last}).DossierId -join ','
  $progress=@{State='running';Message='Imported legacy progress';Scope="$Year|$Year|$FirstMonth|$LastMonth|True";Period=[string]$Year;Page=$last;Total=0;Rows=$ids;Count=$best.Count;Imported=$true}
  Write-CenmStatusSnapshot -Path ($ReportPath+'.progress') -Json ($progress|ConvertTo-Json -Compress)
  Write-CenmAuditProgress EVENT "Đã lấy lại $($best.Count) kết quả từ báo cáo trước của tài khoản này."
 }
}
