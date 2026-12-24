[CmdletBinding()]
param(
 [string]$SourceAuditRoot='Z:\VPCCCL\CENMAudit',
 [string]$DestinationAuditRoot='D:\VPCCCL\CENMAudit',
 [string]$SourceParallelRoot='Z:\VPCCCL\CENMParallel',
 [string[]]$ExtraReports=@('Z:\CENMAudit-20261208-125629.csv'),
 [switch]$Apply
)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'cenm_audit.ps1')
$source=[IO.Path]::GetFullPath($SourceAuditRoot).TrimEnd('\')
$destination=[IO.Path]::GetFullPath($DestinationAuditRoot).TrimEnd('\')
if($source -eq $destination -or -not (Test-Path -LiteralPath $source -PathType Container)){throw 'Distinct, available source and destination roots are required.'}
$progressFiles=@(Get-ChildItem (Join-Path $source 'progress') -Recurse -File -ErrorAction SilentlyContinue|Where-Object {$_.Name -match '\.csv(?:\.progress(?:\.s[^\\]+\.json)?)?$' -and $_.FullName.Substring($source.Length+1) -match '^progress\\[A-Fa-f0-9]{32}\\sign\\\d{4}-\d{2}-\d{4}-\d{2}\\'})
$sourceScopes=@($progressFiles|Where-Object Extension -eq '.csv'|ForEach-Object {$_.Directory.FullName.Substring($source.Length+1)}|Select-Object -Unique)
foreach($scope in $sourceScopes){
 $target=Join-Path $destination $scope
 if(Test-Path -LiteralPath $target){
  foreach($file in Get-ChildItem -LiteralPath (Join-Path $source $scope) -File -Filter '*.csv'){
   $existing=Join-Path $target $file.Name
   if(-not (Test-Path -LiteralPath $existing) -or (Get-FileHash $existing).Hash -ne (Get-FileHash $file.FullName).Hash){throw "Overlapping progress scope requires explicit row reconciliation: $scope"}
  }
 }
}
$reports=@(Get-ChildItem (Join-Path $source 'BaoCao') -File -ErrorAction SilentlyContinue|Where-Object {$_.Extension -in '.csv','.audit-part'})
if($SourceParallelRoot -and (Test-Path $SourceParallelRoot)){
 $reports+=@(Get-ChildItem $SourceParallelRoot -Directory -Filter 'run-*'|ForEach-Object {Get-ChildItem $_.FullName -File -Filter '*.csv'})
}
$reports+=@($ExtraReports|Where-Object {Test-Path -LiteralPath $_ -PathType Leaf}|ForEach-Object {Get-Item -LiteralPath $_})
$reports=@($reports|Sort-Object FullName -Unique)
$caches=@(Get-ChildItem $source -File -Filter 'checks-*.jsonl'|Where-Object {$_.Name -match '^checks-[A-Fa-f0-9]{32}\.jsonl$'})
$plan=@{Source=$source;Destination=$destination;Reports=$reports.Count;ProgressFiles=$progressFiles.Count;Scopes=$sourceScopes.Count;Caches=$caches.Count}
if(-not $Apply){$plan|ConvertTo-Json;return}
$run=Join-Path $destination ('imports/from-Z-'+[datetime]::Now.ToString('yyyyMMdd-HHmmss')+'-'+[guid]::NewGuid().ToString('N').Substring(0,8))
$null=[IO.Directory]::CreateDirectory($run)
$journal=[Collections.Generic.List[object]]::new()
function Save-Journal{$journal|ConvertTo-Json -Depth 5|Set-Content -LiteralPath (Join-Path $run 'manifest.json') -Encoding UTF8}
function Snapshot($file,$relative){
 # Checkpoint names are long; keep staging below Windows' legacy path limit.
 $digest=Get-CenmAuditCacheKey -Parts @($relative)
 $target=Join-Path $run ('source/'+$digest.Substring(0,32)+[IO.Path]::GetExtension($file))
 $null=[IO.Directory]::CreateDirectory((Split-Path $target -Parent))
 for($try=0;$try -lt 3;$try++){
  $before=Get-Item -LiteralPath $file
  $length=$before.Length;$ticks=$before.LastWriteTimeUtc.Ticks
  [IO.File]::Copy($file,$target,$true)
  $after=Get-Item -LiteralPath $file
  if($after.Length -eq $length -and $after.LastWriteTimeUtc.Ticks -eq $ticks -and (Get-FileHash $file).Hash -eq (Get-FileHash $target).Hash){
   [IO.File]::SetLastWriteTimeUtc($target,$after.LastWriteTimeUtc)
   return $target
  }
 }
 throw "Source is changing; snapshot refused: $file"
}
$stagedProgress=@(foreach($file in $progressFiles){$relative=$file.FullName.Substring($source.Length+1);@{Relative=$relative;Path=(Snapshot $file.FullName ('audit/'+$relative))}})
$stagedReports=@();$i=0
foreach($file in $reports){
 $i++;$path=Snapshot $file.FullName ('reports/'+$i+'/'+$file.Name)
 $header=[IO.File]::ReadLines($path)|Select-Object -First 1
 if($header -notmatch 'DossierId' -or $header -notmatch 'SignatureStatus'){throw "Unrecognized Audit report: $($file.FullName)"}
 $stagedReports+=@{Path=$path;Name=$file.BaseName;Source=$file.FullName}
}
$stagedCaches=@(foreach($file in $caches){@{Name=$file.Name;Path=(Snapshot $file.FullName ('audit/'+$file.Name))}})
$addedProgress=0;$progressRows=0;$completed=0
foreach($item in $stagedProgress){
 $target=Join-Path $destination $item.Relative
 $null=[IO.Directory]::CreateDirectory((Split-Path $target -Parent))
 if(Test-Path $target){if((Get-FileHash $target).Hash -ne (Get-FileHash $item.Path).Hash){throw "Existing progress differs: $target"};continue}
 [IO.File]::Copy($item.Path,$target,$false)
 [IO.File]::SetLastWriteTimeUtc($target,[IO.File]::GetLastWriteTimeUtc($item.Path))
 if($target.EndsWith('.csv')){$addedProgress++;$progressRows+=@(Import-Csv $target).Count}
 elseif($target -match '\.json$'){$state=Get-Content $target -Raw|ConvertFrom-Json;if($state.State -eq 'completed'){$completed++}}
 $journal.Add(@{Kind='progress';Destination=$target;Hash=(Get-FileHash $target).Hash});Save-Journal
}
$reportRoot=Join-Path $destination 'BaoCao';$null=[IO.Directory]::CreateDirectory($reportRoot)
$known=@{};foreach($file in Get-ChildItem $reportRoot -File -Filter '*.csv'){$known[(Get-FileHash $file.FullName).Hash]=$file.FullName}
$addedReports=0;$duplicateReports=0
foreach($item in $stagedReports){
 $hash=(Get-FileHash $item.Path).Hash
 if($known.ContainsKey($hash)){$duplicateReports++;continue}
 $target=Join-Path $reportRoot ($item.Name+'.csv');$suffix=2
 while(Test-Path $target){$target=Join-Path $reportRoot ($item.Name+'-from-Z-'+$suffix+'.csv');$suffix++}
 [IO.File]::Copy($item.Path,$target,$false);[IO.File]::SetLastWriteTimeUtc($target,[IO.File]::GetLastWriteTimeUtc($item.Path));$known[$hash]=$target;$addedReports++
 $journal.Add(@{Kind='report';Source=$item.Source;Destination=$target;Hash=$hash});Save-Journal
}
$addedKeys=0;$retainedKeys=0
foreach($item in $stagedCaches){
 $target=Join-Path $destination $item.Name;$cacheLock=Lock-CenmAuditCheckCache $target
 try{
  $current=@{}
  if(Test-Path $target){
   $backup=Join-Path $run ('destination-before/'+$item.Name);$null=[IO.Directory]::CreateDirectory((Split-Path $backup -Parent));[IO.File]::Copy($target,$backup,$false)
   foreach($line in [IO.File]::ReadLines($target,[Text.Encoding]::UTF8)){try{$e=$line|ConvertFrom-Json;if($e.Key){$current[$e.Key]=$true}}catch{}}
  }
  $incoming=@{}
  foreach($line in [IO.File]::ReadLines($item.Path,[Text.Encoding]::UTF8)){
   try{$e=$line|ConvertFrom-Json;if($e.Key -match '^[A-F0-9]{64}$' -and $e.Status -in 'SIGNED_DOSSIER','RESET_SIGNED','MATCH','MISMATCH','RESET'){$incoming[$e.Key]=$line}}catch{}
  }
  $append=@(foreach($key in $incoming.Keys){if($current.ContainsKey($key)){$retainedKeys++}else{$incoming[$key];$addedKeys++}})
  if($append.Count){[IO.File]::AppendAllText($target,"`r`n"+($append -join "`r`n")+"`r`n",[Text.UTF8Encoding]::new($false))}
  $journal.Add(@{Kind='cache';Destination=$target;Added=$append.Count;RetainedDestination=$current.Count});Save-Journal
 }finally{$cacheLock.ReleaseMutex();$cacheLock.Dispose()}
}
$summary=@{Source=$source;Destination=$destination;Backup=$run;ImportedReports=$addedReports;DuplicateReportsSkipped=$duplicateReports;ImportedProgressParts=$addedProgress;ImportedProgressRows=$progressRows;CompletedSnapshots=$completed;ImportedCacheKeys=$addedKeys;ExistingCacheKeysRetained=$retainedKeys;CredentialsCopied=$false;SourceModified=$false}
$summary|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $run 'summary.json') -Encoding UTF8
$summary|ConvertTo-Json
