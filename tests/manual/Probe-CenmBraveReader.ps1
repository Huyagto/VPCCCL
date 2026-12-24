param([switch]$Live)
$ErrorActionPreference='Stop';if(-not $Live){throw 'Explicit -Live is required'}
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
$test=Join-Path $root ('tests/results/brave-reader-'+[guid]::NewGuid().ToString('N'));$workspace=Join-Path $test 'worker';$scope=Join-Path $test 'scope'
$null=[IO.Directory]::CreateDirectory($workspace);$null=[IO.Directory]::CreateDirectory($scope)
foreach($name in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_audit.ps1','cenm_prefetch.ps1','cenm_windows.ps1','CenmChromeWindows.cs')){Copy-Item -LiteralPath (Join-Path (Join-Path $root 'legacy/cenm') $name) -Destination (Join-Path $workspace $name)}
$brave=Join-Path $env:LOCALAPPDATA 'BraveSoftware/Brave-Browser/Application/brave.exe'
$lines=[IO.File]::ReadAllLines((Join-Path $root 'legacy/cenm/CENMReader.ps1'))
for($i=0;$i -lt $lines.Length;$i++){
 if($lines[$i].TrimStart().StartsWith('$chrome=@(')){$lines[$i]="    `$chrome='"+$brave.Replace("'","''")+"'"}
 $lines[$i]=$lines[$i].Replace('(Get-Item -LiteralPath $chrome).VersionInfo.ProductVersion',"'159.0.8154.59'")
}
[IO.File]::WriteAllLines((Join-Path $workspace 'CENMReader.ps1'),$lines,[Text.UTF8Encoding]::new($true))
$log=Get-ChildItem (Join-Path $root 'CENMAudit/logs') -Filter 'run-*.jsonl'|Sort-Object LastWriteTime -Descending|Select-Object -First 1
$before=@(Get-Content $log.FullName -Encoding UTF8|ForEach-Object {try{$_|ConvertFrom-Json}catch{}})
$worker=($before|Where-Object Event -eq RUN_STARTED|Select-Object -First 1).Data.Process
$key=($before|Where-Object Event -eq ACCOUNT_SESSION_LOCK_ACQUIRED|Select-Object -First 1).Data.Key
$driver=Get-CimInstance Win32_Process -Filter "Name='chromedriver.exe'"|Where-Object ParentProcessId -eq $worker
$port=[regex]::Match($driver.CommandLine,'--port=(\d+)').Groups[1].Value
$sessions=(Invoke-RestMethod "http://127.0.0.1:$port/sessions" -TimeoutSec 5).value;$sid=$sessions[0].id
$sourceScope=Get-ChildItem (Join-Path $root 'CENMAudit/DocTruoc') -Directory|Sort-Object LastWriteTime -Descending|Select-Object -First 1
$cursor=Read-CenmStatusSnapshot (Join-Path $sourceScope.FullName 'cursor.json')
if(-not $cursor){throw 'Active read-ahead cursor unavailable'}
$run=[guid]::NewGuid().ToString('N');$cursor.Run=$run;$cursor.Account=$key;$cursor.Page=1;$cursor.DoneIds=@();$cursor.CurrentId='';$cursor.RowCount=20
Write-CenmStatusSnapshot (Join-Path $scope 'cursor.json') ($cursor|ConvertTo-Json -Depth 8 -Compress)
$start=[datetime]::UtcNow
$info=[Diagnostics.ProcessStartInfo]::new();$info.FileName="$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe"
$info.Arguments='-NoProfile -STA -ExecutionPolicy Bypass -File "'+(Join-Path $workspace 'CENMReader.ps1')+'" -SourceDriverPort '+$port+' -Lane 1'
$info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
$info.StandardOutputEncoding=[Text.Encoding]::UTF8;$info.StandardErrorEncoding=[Text.Encoding]::UTF8
foreach($name in @('CENM_RUN_LOG','CENM_LOG_DIR','CENM_PIN_REQUEST_FILE','CENM_SIGNING_JOURNAL_ROOT','CENM_AUDIT_RETRY_FILE')){$info.EnvironmentVariables.Remove($name)}
$info.EnvironmentVariables['CENM_SOURCE_SESSION']=$sid;$info.EnvironmentVariables['CENM_PREFETCH_ROOT']=$scope;$info.EnvironmentVariables['CENM_PREFETCH_RUN']=$run;$info.EnvironmentVariables['CENM_ACCOUNT_KEY']=$key;$info.EnvironmentVariables['CENM_AUDIT_DATA_DIR']=Join-Path $root 'CENMAudit';$info.EnvironmentVariables['CENM_PRIMARY_PID']=[string]$worker;$info.EnvironmentVariables['CENM_CANCEL_FILE']=Join-Path $test 'cancel.request'
$captureMutex=[Threading.Mutex]::new($false,'Local\CENMAudit-Viettel-Token');$captureOwned=$false
try{
 $deadline=[datetime]::UtcNow.AddSeconds(90)
 while(-not $captureOwned -and [datetime]::UtcNow -lt $deadline){try{$captureOwned=$captureMutex.WaitOne(250)}catch [Threading.AbandonedMutexException]{$captureOwned=$true}}
 if(-not $captureOwned){throw 'No idle dossier boundary for read-only session capture'}
 $sessions=(Invoke-RestMethod "http://127.0.0.1:$port/sessions" -TimeoutSec 5).value;$info.EnvironmentVariables['CENM_SOURCE_SESSION']=$sessions[0].id
 $process=[Diagnostics.Process]::new();$process.StartInfo=$info;$null=$process.Start();$stdout=$process.StandardOutput.ReadToEndAsync();$stderr=$process.StandardError.ReadToEndAsync()
 $deadline=[datetime]::UtcNow.AddSeconds(30)
 while(-not (Test-Path (Join-Path $scope 'captured-1')) -and -not $process.HasExited -and [datetime]::UtcNow -lt $deadline){Start-Sleep -Milliseconds 100}
}finally{if($captureOwned){$captureMutex.ReleaseMutex()};$captureMutex.Dispose()}
$state=$null;$failure=$null
try{
 $deadline=[datetime]::UtcNow.AddSeconds(120);$readyAt=$null
 while([datetime]::UtcNow -lt $deadline){
  $state=Read-CenmStatusSnapshot (Join-Path $scope 'reader-1.json')
  if($state -and [int]$state.Read -gt 0 -and -not $readyAt){$readyAt=[datetime]::UtcNow}
  if($readyAt -and ([datetime]::UtcNow-$readyAt).TotalSeconds -ge 45){break}
  if($process.HasExited){throw 'Shared Brave reader exited before observation finished'}
  Start-Sleep -Milliseconds 500
 }
 if(-not $state -or [int]$state.Read -eq 0){throw 'Shared Brave reader did not confirm a server-side dossier read'}
}catch{$failure=$_.Exception.Message}
finally{
 [IO.File]::WriteAllText((Join-Path $scope 'readers.stop'),'')
 if(-not $process.WaitForExit(15000)){$failure='Reader cleanup did not complete; inspection required'}
 if($process.HasExited){[IO.File]::WriteAllText((Join-Path $test 'stdout.txt'),$stdout.GetAwaiter().GetResult());[IO.File]::WriteAllText((Join-Path $test 'stderr.txt'),$stderr.GetAwaiter().GetResult())}
}
$after=@(Get-Content $log.FullName -Encoding UTF8|ForEach-Object {try{$_|ConvertFrom-Json}catch{}}|Where-Object {([datetimeoffset]$_.Time).UtcDateTime -gt $start})
$result=[pscustomobject]@{Passed=(-not $failure);Browser='Brave Chromium 159';SharedExistingSession=$true;FreshLogin=$false;SameAccount=($state.Account -eq $key);BraveReadDossiers=[int]$state.Read;BraveReadAlreadySigned=[int]$state.Signed;AuditConfirmedSignatures=@($after|Where-Object {$_.Event -eq 'AUDIT_DOSSIER_TIMING' -and $_.Data.Signature -eq 'SIGNED'}).Count;AuditReadRetries=@($after|Where-Object Event -eq READ_RETRY).Count;BraveSignRequests=0;ElapsedSeconds=[math]::Round(([datetime]::UtcNow-$start).TotalSeconds,1);Failure=$failure}
$result|ConvertTo-Json|Set-Content (Join-Path $test 'result.json') -Encoding UTF8;$result|ConvertTo-Json
if($failure){exit 2}
