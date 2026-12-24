function script:Get-CenmAuditResumeRows {
 param([string]$ReportPath,[bool]$SignOnly)
 if(-not [IO.File]::Exists($ReportPath)){return}
 try{
  foreach($row in Get-CenmAuditLatestRows $ReportPath){
   if($row.DossierId -notmatch '^[1-9][0-9]+$' -or $row.Page -notmatch '^[1-9][0-9]*$'){continue}
   $valid=if($SignOnly){Test-CenmAuditRowComplete $row}else{$row.ContentStatus -in 'MATCH','MISMATCH','NUMBER_NOT_FOUND','NO_FILE','SKIPPED_SIGNED'}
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
   if(Get-Command Invoke-CenmAuditWithRetry -ErrorAction SilentlyContinue){Invoke-CenmAuditWithRetry -SessionId $SessionId -DownloadDirectory $DownloadDirectory -Options $job}else{Invoke-CenmAudit -SessionId $SessionId -DownloadDirectory $DownloadDirectory @job}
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
 $pending=@(if($script:CenmAuditUnresolved){$script:CenmAuditUnresolved.Values})
 $data=@{State=$(if($Complete -and -not $pending.Count){'completed'}else{'running'});Message='Audit progress';Scope=$Scope;Period=$Checkpoint.Period;Page=$Checkpoint.Page;Total=$Checkpoint.Total;Rows=$Checkpoint.Rows;Count=$Count;Totals=$Totals;CompletedPeriods=$script:CenmResumeCompletedPeriods;PendingDetails=$pending;PendingDossiers=$pending.Count}
 if($Complete -and -not $pending.Count){$data.CompletionVersion=2;$data.ReportLength=(Get-Item -LiteralPath $ReportPath).Length}
 try{Write-CenmStatusSnapshot -Path ($ReportPath+'.progress') -Json ($data|ConvertTo-Json -Depth 8 -Compress)}catch{Write-CenmAuditProgress EVENT 'Chưa lưu được vị trí trang; kết quả hồ sơ vẫn nằm trong CSV.'}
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
 $best=@();$bestPage=1
 $sources=@(Get-ChildItem -LiteralPath (Join-Path (Get-CenmAuditDataDirectory) 'BaoCao') -File -ErrorAction SilentlyContinue|Where-Object {$_.Extension -in '.csv','.audit-part'})
 $keyMatch=[regex]::Match([IO.Path]::GetFileName($CheckCachePath),'^checks-([A-F0-9]{32})\.jsonl$')
 if($keyMatch.Success){$progressRoot=Join-Path (Get-CenmAuditDataDirectory) ('progress/'+$keyMatch.Groups[1].Value+'/sign');foreach($folder in Get-ChildItem $progressRoot -Directory -ErrorAction SilentlyContinue|Where-Object Name -like ($Year.ToString()+'-*')){$sources+=@(Get-ChildItem $folder.FullName -Filter '*.csv' -File -ErrorAction SilentlyContinue)}}
 foreach($file in $sources|Sort-Object FullName -Unique){
  $rows=@(Get-CenmAuditResumeRows $file.FullName $true|Where-Object {[int]$_.Year -eq $Year -and ($_.Period -eq $period -or ($_.DossierDate -and $_.DossierDate.Length -eq 10 -and $_.DossierDate.Substring(3) -eq $period))}|ForEach-Object {$_.Period=$period;$_})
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
   if($verified.Count -gt $best.Count){$best=$verified;$bestPage=1;$sourceState=Read-CenmStatusSnapshot ($file.FullName+'.progress');if($sourceState -and $sourceState.Scope -ceq "$Year|$Year|$FirstMonth|$LastMonth|True"){$bestPage=[int]($best|Measure-Object Page -Maximum).Maximum}}
  }
 }
 if($best.Count){
  $null=[IO.Directory]::CreateDirectory((Split-Path $ReportPath -Parent))
  $best|Export-Csv -LiteralPath $ReportPath -NoTypeInformation -Encoding UTF8
  $last=$bestPage
  $ids=@($best|Where-Object {[int]$_.Page -eq $last}).DossierId -join ','
  $progress=@{State='running';Message='Imported legacy progress';Scope="$Year|$Year|$FirstMonth|$LastMonth|True";Period=[string]$Year;Page=$last;Total=0;Rows=$ids;Count=$best.Count;Imported=$true}
  Write-CenmStatusSnapshot -Path ($ReportPath+'.progress') -Json ($progress|ConvertTo-Json -Compress)
  Write-CenmAuditProgress EVENT "Đã lấy lại $($best.Count) kết quả từ báo cáo trước của tài khoản này."
 }
}
function script:Get-CenmAuditLatestRows {
 param([string]$ReportPath)
 if(-not [IO.File]::Exists($ReportPath)){return}
 $latest=@{}
 foreach($row in Import-Csv -LiteralPath $ReportPath -Encoding UTF8){if($row.DossierId -match '^[1-9][0-9]{0,31}$' -and $row.Page -match '^[1-9][0-9]*$'){$latest[[string]$row.DossierId]=$row}}
 return $latest.Values
}
function script:Test-CenmAuditRowComplete {
 param($Row)
 if($Row.Error){return $false}
 if($Row.SignatureStatus -eq 'NO_FILE'){return $Row.ContentStatus -eq 'NO_FILE' -and $Row.UploadStatus -eq 'NOT_UPLOADED'}
 if($Row.SignatureStatus -notin 'SIGNED','ALREADY_SIGNED','SEE_ATTACHMENT_CHECKS','SOURCE_FILE_EMPTY'){return $false}
 try{
  $checks=@($Row.AttachmentChecks|ConvertFrom-Json|ForEach-Object {$_})
  if(-not $checks.Count -or @($checks|Where-Object {$_.SignatureStatus -notin 'SIGNED','ALREADY_SIGNED','SOURCE_FILE_EMPTY' -or $_.Error -or ($_.SignatureStatus -eq 'SOURCE_FILE_EMPTY' -and $_.Source -ne 'EMPTY_SIGNING_SOURCE')}).Count){return $false}
  $expected=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  $actual=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach($name in ([string]$Row.AttachmentNames -split ' \| ')){if($name.Trim()){$null=$expected.Add(($name.Normalize([Text.NormalizationForm]::FormKC).Trim() -replace '\.pdf$',''))}}
  if(@(([string]$Row.AttachmentNames -split ' \| ')|Where-Object {$_}).Count -ne $checks.Count){return $false}
  foreach($check in $checks){if(-not $check.Name){return $false};$null=$actual.Add((([string]$check.Name).Normalize([Text.NormalizationForm]::FormKC).Trim() -replace '\.pdf$',''))}
  return $expected.Count -gt 0 -and $expected.SetEquals($actual)
 }catch{return $false}
}
function script:Test-CenmAuditRowAckOnly {
 param($Row)
 try{
  $pending=@($Row.AttachmentChecks|ConvertFrom-Json|ForEach-Object {$_}|Where-Object SignatureStatus -NotIn 'SIGNED','ALREADY_SIGNED')
  return $pending.Count -gt 0 -and -not @($pending|Where-Object {$_.WaitingForServer -ne $true}).Count
 }catch{return $false}
}
