$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
$testRoot=Join-Path $PSScriptRoot ('results/observed-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($testRoot)
$env:CENM_DATA_DIR=$testRoot;$env:CENM_RUN_LOG=$null
Initialize-CenmRuntime
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
function Invoke-WebDriver {
 param($Method,$Path,$Body=$null)
 $request=@{Uri="http://127.0.0.1:$port$Path";Method=$Method;TimeoutSec=20}
 if($null -ne $Body){$request.ContentType='application/json; charset=utf-8';$request.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 15 -Compress))}
 (Invoke-RestMethod @request).value
}
$driver=Get-ChildItem (Join-Path $root '.cenm-driver') -Filter chromedriver.exe -Recurse|Select-Object -First 1
$process=Start-Process -FilePath $driver.FullName -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
$session=$null
try{
 for($i=0;$i -lt 30;$i++){try{$null=Invoke-WebDriver GET '/status';break}catch{Start-Sleep -Milliseconds 200}}
 $session=(Invoke-WebDriver POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';'goog:chromeOptions'=@{args=@('--headless=new','--no-first-run',('--user-data-dir='+(Join-Path $testRoot 'browser')))}}}}).sessionId
 $legacyPath=Join-Path $root 'dist/CENMAudit-v1.5.3.exe'
 if(-not (Test-Path $legacyPath)){$legacyPath=(Get-ChildItem (Join-Path $root 'release/archive') -Recurse -Filter 'CENMAudit-v1.5.3.exe'|Select-Object -First 1).FullName}
 $legacy=[Reflection.Assembly]::LoadFile($legacyPath)
 $measurements=@()
 foreach($version in @('1.5.3','1.6.0')){
  foreach($module in @('cenm_dates.ps1','cenm_batch.ps1')){
   if($version -eq '1.5.3'){$reader=[IO.StreamReader]::new($legacy.GetManifestResourceStream($module));try{$source=$reader.ReadToEnd()}finally{$reader.Dispose()}}
   else{$source=[IO.File]::ReadAllText((Join-Path (Join-Path $root 'legacy/cenm') $module))}
   . ([scriptblock]::Create($source))
  }
  $null=Invoke-WebDriver POST "/session/$session/url" @{url='data:text/html,<html><body></body></html>'}
  $fixture=@'
document.body.innerHTML='<table id="ctl00_ContentPlaceHolder1_GR_lke"><tr hang="101"><td cot="so_id">101</td><td cot="so_hs" onclick="pcchs_hs_P_CHUYEN_HANG(0)">HS101</td></tr></table>';
window.b_so_id='';window.loads=0;window.__cenmActivity={pending:0,started:0,last:Date.now()};
window.pcchs_hs_P_CHUYEN_HANG_KQ=function(){window.b_so_id='101';};
window.pcchs_hs_P_CHUYEN_HANG=function(){
 const a=window.__cenmActivity;window.loads++;a.last=Date.now();
 setTimeout(()=>{a.started++;a.pending++;setTimeout(()=>{pcchs_hs_P_CHUYEN_HANG_KQ();a.pending--;a.last=Date.now();},80);},800);
};return true;
'@
  $null=Invoke-WebDriver POST "/session/$session/execute/sync" @{script=$fixture;args=@()}
  $timer=[Diagnostics.Stopwatch]::StartNew()
  $observed=Select-CenmDossierRow -SessionId $session -RowId '101' -ForceReload -UseObservedLoad
  $timer.Stop()
  $count=Invoke-WebDriver POST "/session/$session/execute/sync" @{script='return window.loads;';args=@()}
  if(($version -eq '1.6.0' -and ($count -ne 1 -or -not $observed)) -or ($version -eq '1.5.3' -and $count -ne 2)){throw "Delayed read regression: $version loads=$count observed=$observed"}
  $measurements+=@{Version=$version;Loads=$count;Seconds=$timer.Elapsed.TotalSeconds}
 }
 $measurements|ConvertTo-Json|Set-Content (Join-Path $testRoot 'benchmark.json') -Encoding UTF8
 $measurements|ConvertTo-Json
 'PASS: delayed CENM callback causes two reads on 1.5.3 and one verified read on 1.6.0, using the same actual Chrome fixture. No signing.'
}finally{
 if($session){try{$null=Invoke-WebDriver DELETE "/session/$session"}catch{}}
 if($process -and -not $process.HasExited){$process.Kill()}
}
