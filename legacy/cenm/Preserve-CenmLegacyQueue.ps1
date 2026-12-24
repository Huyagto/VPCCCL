param([string]$DataRoot,[int]$ClientPid,[string]$MirrorRoot,[switch]$Once)
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'cenm_runtime.ps1')
$client=Get-Process -Id $ClientPid -ErrorAction Stop;$started=$client.StartTime
$path=Join-Path $DataRoot ('queue-state/legacy-'+$ClientPid+'.json');$last=''
do{
 $byFolder=@{}
 foreach($directory in Get-ChildItem -LiteralPath $DataRoot -Directory -Filter 'queue-*'|Where-Object CreationTime -ge $started|Sort-Object CreationTime){
  $queue=Join-Path $directory.FullName 'queue.xml';if(-not (Test-Path -LiteralPath $queue)){continue}
  try{
   $box=@(Import-Clixml -LiteralPath $queue)[0];if(-not $box.Path){continue}
   $status=Read-CenmStatusSnapshot (Join-Path $directory.FullName 'status.json')
   $counts=if($status.Uploads){$status.Uploads.PSObject.Properties['0'].Value}
   $total=if($counts){[int]$counts.Total}elseif(Test-Path -LiteralPath $box.Path){@(Get-ChildItem -LiteralPath $box.Path -File -Filter '*.pdf' -ErrorAction SilentlyContinue).Count}else{0}
   $state=if($status){[string]$status.State}else{'queued'}
   $byFolder[[string]$box.Path]=@{Box=$box;Status=$state;Uploaded=$(if($counts){[string]$counts.Uploaded+' / '+$total}else{'0 / '+$total});Total=$total;Chosen=$true;Queued=$true;RunPath=$directory.FullName;Order=$directory.CreationTimeUtc.Ticks}
  }catch{Write-Warning ('Queue metadata is being updated; will retry: '+$directory.Name);continue}
 }
 $rows=@($byFolder.Values|Where-Object Status -notin 'completed','box-completed','cancelled','cancelled-unconfirmed'|Sort-Object Order)
 $snapshot=@{Version=1;State='saved';Message='Preserved existing Scan queue';Machine=[Environment]::MachineName;OwnerPid=$ClientPid;OwnerStartedUtc=$started.ToUniversalTime().ToString('o');Rows=$rows}
 $json=$snapshot|ConvertTo-Json -Depth 12 -Compress
 if($json -cne $last){
  Write-CenmStatusSnapshot $path $json
  if($MirrorRoot -and [IO.Path]::GetFullPath($MirrorRoot) -ne [IO.Path]::GetFullPath($DataRoot)){Write-CenmStatusSnapshot (Join-Path $MirrorRoot ('queue-state/legacy-'+$ClientPid+'.json')) $json}
  $last=$json
 }
 if($Once){[pscustomobject]@{PreservedRows=$rows.Count;SourceQueues=$byFolder.Count;OwnerPid=$ClientPid}|ConvertTo-Json -Compress;break}
 Start-Sleep -Seconds 10
 $client.Refresh()
}while(-not $client.HasExited)
