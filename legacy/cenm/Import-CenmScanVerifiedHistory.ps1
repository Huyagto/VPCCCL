param([string]$SourceRoot,[string]$DestinationRoot,[string]$QueueSnapshot)
$ErrorActionPreference='Stop'
foreach($name in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_scan_state.ps1')){. (Join-Path $PSScriptRoot $name)}
$env:CENM_DATA_DIR=$DestinationRoot
$credential=Import-Clixml -LiteralPath (Join-Path $SourceRoot 'credentials.xml')
$accountKey=(Get-CenmScanStateKey $credential.UserName.Trim()).Substring(0,32);$credential=$null
$snapshot=Read-CenmStatusSnapshot $QueueSnapshot
$boxes=@{};foreach($item in $snapshot.Rows){$boxes[[string]$item.Box.Name]=$item.Box}
$stores=@{};$indices=@{};$proofs=@{};$hashes=@{}
foreach($box in $boxes.Values){$files=@(Get-CenmScanFiles $box.Path);$stores[$box.Name]=Open-CenmScanProgress $box.Path $files;$indices[$box.Name]=Get-CenmFileIndex $files}
foreach($directory in Get-ChildItem -LiteralPath $SourceRoot -Directory -Filter 'queue-*'|Sort-Object CreationTime){
 $queue=Join-Path $directory.FullName 'queue.xml';if(-not (Test-Path $queue)){continue}
 $old=@(Import-Clixml $queue)[0];if(-not $boxes.ContainsKey([string]$old.Name)){continue}
 $logs=@(Get-ChildItem (Join-Path $directory.FullName 'logs') -Filter 'run-*.jsonl' -ErrorAction SilentlyContinue)
 $owned=$false;foreach($log in $logs){foreach($line in Get-Content $log.FullName -TotalCount 8){try{$event=$line|ConvertFrom-Json;if($event.Event -eq 'ACCOUNT_SESSION_LOCK_ACQUIRED' -and $event.Data.Key -eq $accountKey){$owned=$true}}catch{}}}
 if(-not $owned){continue}
 foreach($report in Get-ChildItem (Join-Path $directory.FullName 'logs') -Filter 'cenm-check-*.csv'|Sort-Object LastWriteTimeUtc){
  foreach($record in Import-Csv $report.FullName){
   $id=[string]$record.RowId;if($id -notmatch '^20[0-9]{10,16}$'){continue}
   $box=$boxes[$old.Name];$date=[datetime]::MinValue
   if(-not [datetime]::TryParseExact($id.Substring(0,8),'yyyyMMdd',[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::None,[ref]$date)){continue}
   $first=ConvertTo-CenmDate $box.NgayBatDau;$last=ConvertTo-CenmDate $box.NgayKetThuc
   if($date -ge $first -and $date -le $last){$from=$box.NgayBatDau;$to=$box.NgayKetThuc}else{continue}
   $lookup=$from+'|'+$to+'|'+$id;$proofKey=$old.Name+'|'+$lookup
   if($proofs.ContainsKey($proofKey) -and $proofs[$proofKey].Utc -gt $report.LastWriteTimeUtc){continue}
   $proofs[$proofKey]=@{Utc=$report.LastWriteTimeUtc;Valid=$false;Box=$old.Name;Lookup=$lookup}
   if($record.Status -ne 'PASS'){continue}
   $cc=Get-CenmCCKey ([string]$record.SoCC);$file=$indices[$old.Name][$cc]
   if(-not $file -or $file.Name -cne [IO.Path]::GetFileName($record.File) -or -not (Test-Path -LiteralPath $record.File)){continue}
   $source=Get-Item -LiteralPath $record.File
   if($source.Length -ne $file.Length -or $source.LastWriteTimeUtc -gt $report.LastWriteTimeUtc -or $file.LastWriteTimeUtc -gt $report.LastWriteTimeUtc){continue}
   foreach($path in @($source.FullName,$file.FullName)){if(-not $hashes.ContainsKey($path)){$hashes[$path]=(Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash}}
   if($hashes[$source.FullName] -ne $hashes[$file.FullName]){continue}
   $proofs[$proofKey].Valid=$true;$proofs[$proofKey].CC=$cc;$proofs[$proofKey].Row=@{Id=$id;LookupKey=$lookup;Page=0;DateFrom=$from;DateTo=$to}
  }
 }
}
$imported=0
foreach($proof in $proofs.Values){if($proof.Valid){Save-CenmScanVerifiedRow $stores[$proof.Box] $proof.Row $proof.CC;$imported++}}
[pscustomobject]@{Boxes=$stores.Count;ImportedVerifiedRows=$imported;AccountScoped=$true;ByteHashesChecked=$hashes.Count;SourceUnchanged=$true}|ConvertTo-Json -Compress
