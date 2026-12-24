param([int]$Dossiers=4,[int]$Trials=2,[string[]]$Profiles=@('legacy250','current250','current125','current750'),[switch]$NativeAutoRefresh)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$test=Join-Path $PSScriptRoot ('results/sign-speed-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$legacyPath=Join-Path $root 'dist/CENMAudit-v1.7.0.exe';if(-not (Test-Path $legacyPath)){$legacyPath=(Get-ChildItem (Join-Path $root 'release/archive') -Recurse -Filter 'CENMAudit-v1.7.0.exe'|Select-Object -First 1).FullName}
$legacy=[Reflection.Assembly]::LoadFile($legacyPath);$legacyRoot=Join-Path $test 'legacy';$null=[IO.Directory]::CreateDirectory($legacyRoot)
$modules=@('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_audit.ps1','cenm_audit_token.ps1')
foreach($name in $modules){$reader=[IO.StreamReader]::new($legacy.GetManifestResourceStream($name));try{[IO.File]::WriteAllText((Join-Path $legacyRoot $name),$reader.ReadToEnd(),[Text.UTF8Encoding]::new($true))}finally{$reader.Dispose()}}
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
function Invoke-WebDriver {
 param($Method,$Path,$Body=$null)
 $args=@{Uri="http://127.0.0.1:$port$Path";Method=$Method;TimeoutSec=20}
 if($null -ne $Body){$args.ContentType='application/json; charset=utf-8';$args.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 20 -Compress))}
 (Invoke-RestMethod @args).value
}
$driver=Get-ChildItem (Join-Path $root '.cenm-driver') -Recurse -Filter chromedriver.exe|Select-Object -First 1
$process=Start-Process -FilePath $driver.FullName -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
$session=$null;$results=@();$fixtureMutex='Local\CENM-SignSpeed-'+[guid]::NewGuid().ToString('N')
try{
 for($i=0;$i -lt 30;$i++){try{$null=Invoke-WebDriver GET '/status';break}catch{Start-Sleep -Milliseconds 200}}
 $session=(Invoke-WebDriver POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';unhandledPromptBehavior='ignore';'goog:chromeOptions'=@{args=@('--headless=new','--window-size=1280,900','--no-first-run',('--user-data-dir='+(Join-Path $test 'browser')))}}}}).sessionId
 foreach($trial in 1..$Trials){foreach($profile in $Profiles){
  foreach($name in $modules){. (Join-Path $(if($profile -eq 'legacy250'){$legacyRoot}else{$root}) $name)}
  if($profile -eq 'current125' -or $profile -eq 'current750'){
   $quiet=if($profile -eq 'current125'){125}else{750}
   $source=[IO.File]::ReadAllText((Join-Path $root 'legacy/cenm/cenm_dates.ps1')).Replace('if ($ConfirmedSigningRefresh) { 250 }',('if ($ConfirmedSigningRefresh) { '+$quiet+' }'))
   . ([scriptblock]::Create($source))
  }
  $env:CENM_DATA_DIR=Join-Path $test ($profile+'-'+$trial);$env:CENM_AUDIT_DATA_DIR=$env:CENM_DATA_DIR;$env:CENM_RUN_LOG=$null;$env:CENM_LOG_DIR=$null
  $env:CENM_SIGNING_JOURNAL_ROOT=if($profile -eq 'legacy250'){$null}else{Join-Path $env:CENM_DATA_DIR 'journal'}
  Initialize-CenmRuntime
  $script:originalEnter=${function:Enter-CenmAuditTokenLease}
  function Enter-CenmAuditTokenLease {param($SessionId,$RowId) & $script:originalEnter -SessionId $SessionId -RowId $RowId -MutexName $fixtureMutex}
  $null=Invoke-WebDriver POST "/session/$session/url" @{url='data:text/html,<html><body></body></html>'}
  $fixture=@'
const count=arguments[0];window.server={};window.models={};window.b_so_id='';window.selectedDossier='';window.loads=0;window.signRequests=0;window.commits=0;
window.__cenmActivity={pending:0,started:0,last:Date.now()};
document.body.innerHTML='<table id="ctl00_ContentPlaceHolder1_GR_lke">'+Array.from({length:count},(_,i)=>{const id=String(101+i);server[id]={signed:false};return '<tr hang="'+id+'"><td cot="so_id">'+id+'</td><td cot="so_hs" onclick="window.selectedDossier=\''+id+'\';pcchs_hs_P_CHUYEN_HANG(0)">HS'+id+'</td></tr>';}).join('')+'</table><input id="ctl00_ContentPlaceHolder1_so_cc"><a id="ctl00_ContentPlaceHolder1_NPa_cc" paid="tab-panel" class="css_tab_ngang_ac">Công chứng</a><div id="tab-panel">active</div><table id="ctl00_ContentPlaceHolder1_GR_fi"></table><button id="sign">K.số Token(TC)</button><div id="popup_kyso" style="display:none;position:fixed;inset:0">Signing</div>';
window.render=function(id){models={ten:'F-'+id+'.pdf',loai:'VB',id_file:'f-'+id,trangthai:'X',goc:'saved-'+id,chon:''};document.getElementById('ctl00_ContentPlaceHolder1_GR_fi').innerHTML='<tr><th></th><th>Name</th><th>Type</th><th>ID</th><th>Saved</th><th>TC ký</th><th>X</th></tr><tr hang="1"><td></td><td cot="ten">'+models.ten+'</td><td cot="loai">VB</td><td cot="id_file">'+models.id_file+'</td><td cot="trangthai">X</td><td id="tc">'+(server[id].signed?'X':'')+'</td><td cot="chon"><input type="checkbox" onclick="models.chon=this.checked?\'X\':\'\'"></td></tr>';};
window.GridX_Fdt_layA=()=>[['ten','loai','id_file','trangthai','goc','chon'],[[models.ten,models.loai,models.id_file,models.trangthai,models.goc,models.chon]]];
window.GridX_Fas_layGtriA=(grid,key)=>grid==='ctl00_ContentPlaceHolder1_GR_lke'?selectedDossier:models[key];
window.pcchs_hs_P_CHUYEN_HANG_KQ=function(id){window.b_so_id=id;document.getElementById('ctl00_ContentPlaceHolder1_so_cc').value=id.padStart(6,'0');render(id);};
window.pcchs_hs_P_CHUYEN_HANG=function(){const id=selectedDossier,a=__cenmActivity;loads++;a.started++;a.pending++;a.last=Date.now();window.b_so_id='';setTimeout(()=>{pcchs_hs_P_CHUYEN_HANG_KQ(id);a.pending--;a.last=Date.now();},35);};
document.getElementById('sign').onclick=function(){const id=b_so_id;if(models.id_file!=='f-'+id||models.chon!=='X'||server[id].signed)throw Error('Wrong or repeated signature');signRequests++;const a=__cenmActivity;a.started++;a.pending++;document.getElementById('popup_kyso').style.display='block';setTimeout(()=>{server[id].signed=true;commits++;document.getElementById('tc').textContent='X';document.getElementById('popup_kyso').style.display='none';a.pending--;a.last=Date.now();},80);};return true;
'@
  if($NativeAutoRefresh){
   $fixture=$fixture.Replace("window.__cenmActivity={", "window.Fas_ChMang=(v,d)=>String(v).split(d);window.b_id_file_ky='';window.XACNHAN_KY_KQ=function(result){pcchs_hs_P_CHUYEN_HANG(0);document.getElementById('popup_kyso').style.display='none';};window.__cenmActivity={")
   $fixture=$fixture.Replace("models[col]", "(grid==='ctl00_ContentPlaceHolder1_GR_lke'&&col==='so_id'?selectedDossier:models[col])")
   $fixture=$fixture.Replace("const id=b_so_id;if(models.id_file", "const id=b_so_id;window.b_id_file_ky='f-'+id;if(models.id_file")
   $fixture=$fixture.Replace("document.getElementById('tc').textContent='X';document.getElementById('popup_kyso').style.display='none';a.pending--;a.last=Date.now();", "a.pending--;a.last=Date.now();XACNHAN_KY_KQ(arguments[2]?'BAD':'OK');")
   $fixture=$fixture.Replace("const count=arguments[0];", "const count=arguments[0],badAck=arguments[2];").Replace("XACNHAN_KY_KQ(arguments[2]?'BAD':'OK');", "XACNHAN_KY_KQ(badAck?'BAD':'OK');")
  }
  $null=Invoke-WebDriver POST "/session/$session/execute/sync" @{script=$fixture;args=@($Dossiers,[bool]$NativeAutoRefresh,($profile -eq 'currentBadAck'))}
  $token=[hashtable]::Synchronized(@{Results=@{};Pending=@{};FastSingleChrome=$true;Pin=$null});$totals=@{SignedFiles=0;FailedFiles=0;AlreadySigned=0}
  $timer=[Diagnostics.Stopwatch]::StartNew()
  foreach($id in 101..(100+$Dossiers)){
   $row=@{id=[string]$id;number="HS$id";date='02/01/2020';notaryNumber=$id.ToString('D6')};$result=Get-CenmAuditResult -Year 2020 -Period '01/2020' -Page 1 -Row $row
   Invoke-CenmAuditDossier -SessionId $session -Row $row -Result $result -Downloads @{NeedsReset=$false} -Position @{} -Token $token -Totals $totals -SignOnly
   if($result.SignatureStatus -ne 'SIGNED' -or $result.Error){throw "Benchmark did not confirm every simulated signature: $profile $($result.SignatureStatus) $($result.Error)"}
  }
  $timer.Stop();$observed=Invoke-WebDriver POST "/session/$session/execute/sync" @{script='return {loads:loads,requests:signRequests,commits:commits,signed:Object.values(server).filter(x=>x.signed).length};';args=@()}
  $expectedLoads=if($NativeAutoRefresh -and $profile -in 'legacy250','currentBadAck'){3*$Dossiers}else{2*$Dossiers}
  if($observed.loads -ne $expectedLoads -or $observed.requests -ne $Dossiers -or $observed.commits -ne $Dossiers -or $observed.signed -ne $Dossiers){throw ('Speed profile lost mandatory post-sign reload or changed coverage: '+$profile+' '+($observed|ConvertTo-Json -Compress))}
  $result=@{Profile=$profile;Trial=$trial;Seconds=$timer.Elapsed.TotalSeconds;Dossiers=$Dossiers;MockSignatures=$observed.commits;Loads=$observed.loads;RealSignatures=0}
  $results+=@($result);$result|ConvertTo-Json -Compress
 }}
 $results|ConvertTo-Json -Depth 4|Set-Content (Join-Path $test 'benchmark.json') -Encoding UTF8
 'PASS: same actual-Chrome signing fixture; identical complete coverage and one request per file; mandatory post-sign reloads retained; no real credentials, PIN or signatures. Artifact: '+$test
}finally{if($session){try{$null=Invoke-WebDriver DELETE "/session/$session"}catch{}};if($process -and -not $process.HasExited){$process.Kill()}}
