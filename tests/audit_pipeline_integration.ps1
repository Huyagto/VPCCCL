param([switch]$Benchmark,[switch]$CancelDuringStartup,[switch]$ReaderFailureRecovery,[switch]$ReplaceHealthySource,[switch]$MultiPageIdle)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_audit.ps1','cenm_prefetch.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
$testRoot=Join-Path $PSScriptRoot ('results/pf-'+[guid]::NewGuid().ToString('N').Substring(0,12))
$null=[IO.Directory]::CreateDirectory($testRoot)
$env:TEMP=$testRoot;$env:TMP=$testRoot;$env:CENM_DATA_DIR=$testRoot;$env:CENM_AUDIT_DATA_DIR=$testRoot;$env:CENM_RUN_LOG=$null
Initialize-CenmRuntime
Add-Type -AssemblyName System.Windows.Forms
$assembly=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.8.2.exe'))
$flags=[Reflection.BindingFlags]'Instance,Static,Public,NonPublic'
Add-Type @'
using System;using System.Collections.Concurrent;
public static class PipelineFixtureSink {
 public static ConcurrentQueue<string> Lines=new ConcurrentQueue<string>();
 public static Action<int,string> Callback=new Action<int,string>((lane,line)=>Lines.Enqueue(lane+":"+line));
}
'@
$worker=Join-Path $testRoot 'worker';$null=[IO.Directory]::CreateDirectory($worker)
foreach($name in $assembly.GetManifestResourceNames()){
 if($name -eq 'driver-build.txt' -or $name.StartsWith('audit-history.')){continue}
 $target=if($name -eq 'chromedriver.exe'){Join-Path $worker '.cenm-driver/158.0.8127/chromedriver-win64/chromedriver.exe'}else{Join-Path $worker $name}
 $null=[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target))
 $stream=$assembly.GetManifestResourceStream($name);$out=[IO.File]::Create($target);try{$stream.CopyTo($out)}finally{$stream.Dispose();$out.Dispose()}
}
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
function Invoke-WebDriver {
 param($Method,$Path,$Body=$null)
 $request=@{Uri="http://127.0.0.1:$port$Path";Method=$Method;TimeoutSec=30}
 if($null -ne $Body){$request.ContentType='application/json; charset=utf-8';$request.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 25 -Compress))}
 return (Invoke-RestMethod @request).value
}
function Set-CenmAuditPeriod {param($SessionId,$DateFrom,$DateTo,$Page) return Get-CenmListPage -SessionId $SessionId -AllowEmpty}
function Invoke-CenmAuditTokenSign {param($SessionId,$RowId,$Attachment,$ExpectedNumber,$State) if($Benchmark){Start-Sleep -Milliseconds 500};$null=Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{script="document.getElementById('sign').click();return true;";args=@()};$State.Results[$RowId+'|'+$Attachment.id]='SIGNED';return 'SIGNED'}
function Enter-CenmAuditTokenLease {param($SessionId,$RowId) return @{Owned=$true;SessionId=$SessionId;RowId=$RowId;FreshRead=$false}}
function Exit-CenmAuditTokenLease {param($Lease) $Lease.Owned=$false}
$driverPath=Join-Path $worker '.cenm-driver/158.0.8127/chromedriver-win64/chromedriver.exe'
$process=Start-Process -FilePath $driverPath -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
$session=$null;$coordinator=$null
try{
 for($i=0;$i -lt 40;$i++){try{$null=Invoke-WebDriver GET '/status';break}catch{Start-Sleep -Milliseconds 200}}
 $created=Invoke-WebDriver POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';'goog:chromeOptions'=@{args=@('--headless=new','--window-size=1280,900','--no-first-run',('--user-data-dir='+(Join-Path $testRoot 'source-browser')))}}}}
 $session=$created.sessionId
 # The fixture has no CENM login or genuine token. Only the public favicon is requested.
 $null=Invoke-WebDriver POST "/session/$session/url" @{url='https://hcm.cenm.vn/favicon.ico'}
 $html=@'
<!doctype html><html><head><meta charset="utf-8"></head><body>
<span id="ctl00_ContentPlaceHolder1_klk">Tất cả</span><input id="ctl00_ContentPlaceHolder1_NGAYD"><input id="ctl00_ContentPlaceHolder1_NGAYC">
<input id="ctl00_ContentPlaceHolder1_GR_lke_slide_an" value="1"><span id="ctl00_ContentPlaceHolder1_GR_lke_slide_trang">1</span>
<table id="ctl00_ContentPlaceHolder1_GR_lke"></table><input id="ctl00_ContentPlaceHolder1_so_cc">
<a id="ctl00_ContentPlaceHolder1_NPa_cc" paid="tab-panel" class="css_tab_ngang_ac">Công chứng</a><div id="tab-panel">active</div>
<table id="ctl00_ContentPlaceHolder1_GR_fi"></table><button id="sign" onclick="window.signClicks++">K.số Token(TC)</button>
<script>
window.b_nsd='fixture-account';window.form_F_GOC=()=>{if(window.opener){if(window.opener.name!=='menu'||window.opener.pcchs_hs!==window||window.opener.nuoc!=='VIE'||window.opener.form_br!=='fixture-branch')throw Error('Invalid CENM opener context');return window.opener;}return {form_nsd:'fixture-not-a-real-token',tm:'fixture',nuoc:'VIE',form_br:'fixture-branch',modal:0};};window.form_F_GOC();
window.spcchs={Fs_HS_LKE:()=>{}};window.pcchs_hs_P_TAO=()=>{};
window.b_so_id='';window.rowLoads=0;window.signClicks=0;window.__cenmActivity={pending:0,last:0,started:0};
window.ids=Array.from({length:10},(_,i)=>String(i+101));
document.getElementById('ctl00_ContentPlaceHolder1_GR_lke').innerHTML=ids.map(id=>'<tr hang="'+id+'"><td cot="so_id">'+id+'</td><td cot="so_hs" onclick="window.b_so_id=\''+id+'\';pcchs_hs_P_CHUYEN_HANG(0)">HS'+id+'</td><td cot="so_cc">'+id+'</td><td cot="ngay_cc">02/01/2020</td></tr>').join('');
window.files=[];window.GridX_Fdt_layA=()=>[['ten','loai','id_file','trangthai','goc'],window.files];
window.pcchs_hs_P_CHUYEN_HANG=()=>{
 const id=window.b_so_id,a=window.__cenmActivity;window.rowLoads++;a.started++;a.pending++;a.last=Date.now();window.b_so_id='';
 setTimeout(()=>{window.b_so_id=id;document.getElementById('ctl00_ContentPlaceHolder1_so_cc').value=id;
 const empty=Number(id)%3===0,signed=Number(id)%2===0;
 window.files=empty?[]:[['F-'+id+'.pdf','VB','f-'+id,'X','rev-'+id]];
 document.getElementById('ctl00_ContentPlaceHolder1_GR_fi').innerHTML='<tr><th></th><th>Name</th><th>Type</th><th>ID</th><th>Saved</th><th>TC ký</th><th>X</th></tr>'+(empty?'':'<tr hang="1"><td></td><td cot="ten">F-'+id+'.pdf</td><td cot="loai">VB</td><td cot="id_file">f-'+id+'</td><td cot="trangthai">X</td><td>'+(signed?'X':'')+'</td><td><input type="checkbox"></td></tr>');
 a.pending--;a.last=Date.now();},30);
};
</script></body></html>
'@
 if($Benchmark){$html=$html.Replace('length:10','length:30')}
 if($MultiPageIdle){
  $extra=@'
document.getElementById('ctl00_ContentPlaceHolder1_GR_lke_slide_trang').textContent='2';
document.getElementById('ctl00_ContentPlaceHolder1_GR_lke_slide_an').addEventListener('change',event=>{
 const offset=Number(event.target.value)===1?101:111;
 document.querySelectorAll('#ctl00_ContentPlaceHolder1_GR_lke tr[hang]').forEach((row,index)=>{const id=String(offset+index);row.setAttribute('hang',id);row.querySelector('[cot=so_id]').textContent=id;const cell=row.querySelector('[cot=so_hs]');cell.textContent='HS'+id;cell.onclick=()=>{window.b_so_id=id;pcchs_hs_P_CHUYEN_HANG(0);};row.querySelector('[cot=so_cc]').textContent=id;});
});
'@
  $html=$html.Replace('</script></body>',($extra+'</script></body>'))
 }
 $null=Invoke-WebDriver POST "/session/$session/execute/sync" @{script="history.replaceState(null,'','/App_form/pcchs/pcchs_hs.aspx');document.open();document.write(arguments[0]);document.close();return true;";args=@($html)}
 if($Benchmark){
  $env:CENM_PREFETCH_ROOT=$null;$env:CENM_PREFETCH_RUN=$null
  $baselineTimer=[Diagnostics.Stopwatch]::StartNew()
  Invoke-CenmAudit -SessionId $session -FromYear 2020 -ToYear 2020 -FirstMonth 1 -LastMonth 1 -ReportPath (Join-Path $testRoot 'baseline.csv') -DownloadDirectory $testRoot -SignOnly
  $baselineTimer.Stop()
  $baselineCounts=Invoke-WebDriver POST "/session/$session/execute/sync" @{script='return {loads:window.rowLoads,signs:window.signClicks};';args=@()}
  $null=Invoke-WebDriver POST "/session/$session/execute/sync" @{script="window.rowLoads=0;window.signClicks=0;window.b_so_id='';return true;";args=@()}
 }
 $coType=$assembly.GetType('AheadReaders');$keyType=$assembly.GetType('AuditResumeStore')
 if($env:CENM_TEST_REPEATED_READER_FAILURE -eq '1'){
  $readerPath=Join-Path $worker 'CENMReader.ps1'
  $source=[IO.File]::ReadAllText($readerPath);$newline=$source.IndexOf("`n")+1
  $fault=@'
$probe=Join-Path $env:CENM_PREFETCH_ROOT ('fixture-attempt-'+$Lane)
$count=if(Test-Path $probe){[int][IO.File]::ReadAllText($probe)}else{0}
[IO.File]::WriteAllText($probe,[string]($count+1))
if($count -lt 3){exit 2}
'@
  [IO.File]::WriteAllText($readerPath,$source.Substring(0,$newline)+$fault+"`n"+$source.Substring($newline),[Text.UTF8Encoding]::new($true))
 }
 $accountKey=$keyType.GetMethod('AccountKey',$flags).Invoke($null,@('fixture-account'))
 $cancel=Join-Path $testRoot 'cancel'
 $constructor=$coType.GetConstructors($flags)|Select-Object -First 1
 $coordinator=$constructor.Invoke([object[]]@([string]$worker,[string]$testRoot,[string]$accountKey,[string]$cancel,[Action[int,string]][PipelineFixtureSink]::Callback))
 $coType.GetField('PrimaryPid',$flags).SetValue($coordinator,$PID)
 $env:CENM_PREFETCH_ROOT=$coType.GetField('Root',$flags).GetValue($coordinator);$env:CENM_PREFETCH_RUN=$coType.GetField('Run',$flags).GetValue($coordinator);$env:CENM_ACCOUNT_KEY=$accountKey
 if($ReaderFailureRecovery){
  $null=$coType.GetMethod('Observe',$flags).Invoke($coordinator,@("CENMAUDIT|READER_SOURCE|1|$session"))
  $deadline=[datetime]::UtcNow.AddSeconds(30)
  do{$failures=@([PipelineFixtureSink]::Lines.ToArray()|Where-Object {$_ -match 'STATE.*Audit'});if($failures.Count -ge 4){break};Start-Sleep -Milliseconds 200}while([datetime]::UtcNow -lt $deadline)
  if($failures.Count -lt 4){throw 'Source failure was not observed in both lanes'}
  $jobs=$coType.GetField('tasks',$flags).GetValue($coordinator)
  if(@($jobs|Where-Object {$_.IsCompleted}).Count){throw 'Reader gave up instead of waiting to recover'}
 }
 $pipelineTimer=[Diagnostics.Stopwatch]::StartNew()
 $null=$coType.GetMethod('Observe',$flags).Invoke($coordinator,@("CENMAUDIT|READER_SOURCE|$port|$session"))
 if($CancelDuringStartup){
  $deadline=[datetime]::UtcNow.AddSeconds(10)
  do{if(@([PipelineFixtureSink]::Lines.ToArray()|Where-Object {$_ -match '\|DRIVER\|'}).Count){break};Start-Sleep -Milliseconds 100}while([datetime]::UtcNow -lt $deadline)
  [IO.File]::WriteAllText($cancel,'');$stopTimer=[Diagnostics.Stopwatch]::StartNew();$coordinator.Dispose();$stopTimer.Stop();$coordinator=$null
  if($stopTimer.Elapsed.TotalSeconds -gt 26){throw 'Readers did not stop within cleanup bound'}
  if(@(Get-ChildItem -LiteralPath $env:CENM_PREFETCH_ROOT -Directory -Recurse|Where-Object {$_.Name -eq 'browser'}).Count){throw 'Cancelled startup left browser data'}
  if((Invoke-WebDriver POST "/session/$session/execute/sync" @{script='return window.signClicks;';args=@()}) -ne 0){throw 'Cancel touched main signing'}
  'PASS: cancellation during real Chrome startup closes both readers and profiles within bound, leaves primary browser intact, no signing.';return
 }
 if($Benchmark){
  $deadline=[datetime]::UtcNow.AddSeconds(8)
  while([datetime]::UtcNow -lt $deadline){if([IO.File]::Exists((Join-Path $env:CENM_PREFETCH_ROOT 'captured-1')) -and [IO.File]::Exists((Join-Path $env:CENM_PREFETCH_ROOT 'captured-2'))){break};Start-Sleep -Milliseconds 100}
  Invoke-CenmAudit -SessionId $session -FromYear 2020 -ToYear 2020 -FirstMonth 1 -LastMonth 1 -ReportPath (Join-Path $testRoot 'pipeline.csv') -DownloadDirectory $testRoot -SignOnly
  $pipelineTimer.Stop()
  $pipelineCounts=Invoke-WebDriver POST "/session/$session/execute/sync" @{script='return {loads:window.rowLoads,signs:window.signClicks};';args=@()}
  if($baselineCounts.loads -ne 30 -or $pipelineCounts.loads -ge $baselineCounts.loads -or $pipelineCounts.signs -ne $baselineCounts.signs){throw 'Streaming pipeline did not reduce reads or changed signing jobs'}
  $summary=@{Fixture=$true;RealSignatures=0;Dossiers=30;BaselineSeconds=$baselineTimer.Elapsed.TotalSeconds;PipelineIncludingReaderStartupSeconds=$pipelineTimer.Elapsed.TotalSeconds;BaselineLoads=$baselineCounts.loads;PipelineLoads=$pipelineCounts.loads;MainMockSignatures=$pipelineCounts.signs;TimeSavedPercent=(1-$pipelineTimer.Elapsed.TotalSeconds/$baselineTimer.Elapsed.TotalSeconds)*100}
  $summary|ConvertTo-Json|Set-Content -LiteralPath (Join-Path $testRoot 'benchmark.json') -Encoding UTF8
  $coordinator.Dispose();$coordinator=$null;$summary|ConvertTo-Json
  'PASS: same 30 dossiers, one primary and two read-only assistants, measured cold-start streaming throughput with identical simulated signing jobs. No actual signatures.';return
 }
 $pages=if($MultiPageIdle){2}else{1}
 Write-CenmPrefetchCursor -DateFrom '01/01/2020' -DateTo '31/01/2020' -Page 1 -Total $pages -DoneIds @() -CurrentId '101' -RowCount 10
 $rows=@(foreach($n in 102..110){@{id=[string]$n;number=('HS'+$n);date='02/01/2020';notaryNumber=[string]$n}})
 $deadline=[datetime]::UtcNow.AddSeconds(180)
 do{
  $observations=@(foreach($row in $rows){$entry=Read-CenmPrefetchObservation -Row $row -DateFrom '01/01/2020' -DateTo '31/01/2020';if($entry){$entry}})
  if($observations.Count -eq 9){break}
  $readerTasks=$coType.GetField('tasks',$flags).GetValue($coordinator)
  if($readerTasks.Count -ge 2 -and @($readerTasks|Where-Object {-not $_.IsCompleted}).Count -eq 0){break}
  Start-Sleep -Milliseconds 500
 }while([datetime]::UtcNow -lt $deadline)
 if($observations.Count -ne 9){[PipelineFixtureSink]::Lines.ToArray()|Select-Object -Last 12;throw ('Readers inspected '+$observations.Count+'/9 dossiers')}
 if((Invoke-WebDriver POST "/session/$session/execute/sync" @{script='return {loads:window.rowLoads,signs:window.signClicks};';args=@()}).loads -ne 0){throw 'Readers changed the primary browser'}
 foreach($lane in 1..2){$state=Read-CenmStatusSnapshot -Path (Join-Path $env:CENM_PREFETCH_ROOT ('reader-'+$lane+'.json'));if(-not $state.Read -or $state.SigningAuthorized){throw 'Reader lane did not stay read-only'}}
 if($MultiPageIdle){
  $deadline=[datetime]::UtcNow.AddSeconds(20)
  do{$one=Read-CenmStatusSnapshot -Path (Join-Path $env:CENM_PREFETCH_ROOT 'reader-1.json');$two=Read-CenmStatusSnapshot -Path (Join-Path $env:CENM_PREFETCH_ROOT 'reader-2.json');if($one.Read+$two.Read -ge 11){break};Start-Sleep -Milliseconds 200}while([datetime]::UtcNow -lt $deadline)
  if($one.Read+$two.Read -ne 11){throw 'Reader exceeded twelve-row budget including the active primary dossier'}
  $changes=$one.PageChanges+$two.PageChanges;Start-Sleep -Seconds 4
  $one=Read-CenmStatusSnapshot -Path (Join-Path $env:CENM_PREFETCH_ROOT 'reader-1.json');$two=Read-CenmStatusSnapshot -Path (Join-Path $env:CENM_PREFETCH_ROOT 'reader-2.json')
  if($one.PageChanges+$two.PageChanges -ne $changes){throw 'Idle readers kept changing pages'}
  $coordinator.Dispose();$coordinator=$null
  'PASS: actual two-page browser pipeline fills bounded ahead window and stays idle without repeated page changes; primary untouched and no signing.';return
 }
 if($ReplaceHealthySource){
  $before=@(Get-ChildItem -LiteralPath $env:CENM_PREFETCH_ROOT -Directory -Filter 'reader-*').Count
  $null=Invoke-WebDriver DELETE "/session/$session"
  $next=Invoke-WebDriver POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';'goog:chromeOptions'=@{args=@('--headless=new','--window-size=1280,900','--no-first-run',('--user-data-dir='+(Join-Path $testRoot 'replacement-browser')))}}}}
  $session=$next.sessionId
  $null=Invoke-WebDriver POST "/session/$session/url" @{url='https://hcm.cenm.vn/favicon.ico'}
  $null=Invoke-WebDriver POST "/session/$session/execute/sync" @{script="history.replaceState(null,'','/App_form/pcchs/pcchs_hs.aspx');document.open();document.write(arguments[0]);document.close();return true;";args=@($html)}
  $null=$coType.GetMethod('Observe',$flags).Invoke($coordinator,@("CENMAUDIT|READER_SOURCE|$port|$session"))
  $deadline=[datetime]::UtcNow.AddSeconds(45)
  do{
   $a=Read-CenmStatusSnapshot -Path (Join-Path $env:CENM_PREFETCH_ROOT 'reader-1.json');$b=Read-CenmStatusSnapshot -Path (Join-Path $env:CENM_PREFETCH_ROOT 'reader-2.json')
   $newCount=@(Get-ChildItem -LiteralPath $env:CENM_PREFETCH_ROOT -Directory -Filter 'reader-*').Count
   if($newCount -ge $before+2 -and $a.State -eq 'running' -and $b.State -eq 'running'){break};Start-Sleep -Milliseconds 200
  }while([datetime]::UtcNow -lt $deadline)
  if($a.State -ne 'running' -or $b.State -ne 'running' -or $a.Read -lt 1 -or $b.Read -lt 1){throw 'Replacing a live primary session failed to restart readers or preserve counters'}
 }
 # Main Audit consumes signed/empty observations, and opens only pending dossiers.
 $report=Join-Path $testRoot 'main.csv'
 $staleCache=Join-Path $testRoot 'checks.jsonl'
 $staleKey=Get-CenmAuditSignedDossierKey @{id='103';number='HS103'}
 [IO.File]::WriteAllText($staleCache,(@{Key=$staleKey;Status='SIGNED_DOSSIER';Number='103';Names=@('old-file.pdf')}|ConvertTo-Json -Compress))
 Invoke-CenmAudit -SessionId $session -FromYear 2020 -ToYear 2020 -FirstMonth 1 -LastMonth 1 -ReportPath $report -DownloadDirectory $testRoot -CheckCachePath $staleCache -SignOnly
 $results=@(Import-Csv -LiteralPath $report)
 $actual=Invoke-WebDriver POST "/session/$session/execute/sync" @{script='return {loads:window.rowLoads,signs:window.signClicks};';args=@()}
 if($results.Count -ne 10 -or $actual.loads -ne 4 -or $actual.signs -ne 4){throw ('Primary did not skip six known dossiers or process four pending: '+($actual|ConvertTo-Json -Compress))}
 $coordinator.Dispose();$coordinator=$null
 if(@(Get-ChildItem -LiteralPath $env:CENM_PREFETCH_ROOT -Directory -Recurse|Where-Object {$_.Name -eq 'browser'}).Count){throw 'Reader browser data remained after stop'}
 'PASS: three actual Chrome instances; two packaged read-only readers inspect disjoint dossiers; primary untouched; six dossiers skipped and four pending processed by primary only; stop closes reader profiles. No real credentials, PIN or signatures.'
}finally{
 if($coordinator){$coordinator.Dispose()}
 if($session){try{$null=Invoke-WebDriver DELETE "/session/$session"}catch{}}
 if($process -and -not $process.HasExited){$process.Kill()}
}
