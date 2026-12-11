param([int]$SourceDriverPort,[int]$FromYear,[int]$ToYear,[int]$FirstMonth=1,[int]$LastMonth=12,[switch]$ReadOnly)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
# Match the UTF-8 readers in the launcher before any Write-Host/module output.
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false)
$OutputEncoding=[Console]::OutputEncoding
$workspace=$PSScriptRoot
$probeId='run-'+[guid]::NewGuid().ToString('N')
$outputRoot=Join-Path $env:CENM_DATA_DIR $probeId
$ownedProfilePath=Join-Path $outputRoot 'browser'
$null=New-Item -ItemType Directory -Path $ownedProfilePath -Force
$env:CENM_DATA_DIR=$outputRoot
foreach($module in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_audit.ps1','cenm_audit_token.ps1','cenm_errors.ps1')){. (Join-Path $workspace $module)}
Initialize-CenmRuntime -Root $outputRoot
$Audit=@{SignOnly=$true}
$env:CENM_PARALLEL_SIGNING='1'
$report=[ordered]@{Started=(Get-Date).ToString('o');SourceDriverPort=$SourceDriverPort;SigningAuthorized=(-not [bool]$ReadOnly);Stage='initializing';SignedFiles=0;InspectedDossiers=0;Checks=@();Success=$false}
$newSessionId=$null;$driverProcess=$null;$sourceId=$null;$clonePort=0;$tokenLock=$null;$ownsToken=$false
function Invoke-ProbeDriver {
 param([int]$Port,[string]$Method,[string]$Path,$Body=$null)
 $timeout=30
 if($Method -eq 'POST' -and $Path -eq '/session'){$timeout=120}
 elseif($Path -match '/url$'){$timeout=65}
 elseif($Method -eq 'DELETE'){$timeout=8}
 elseif($Path -in @('/status','/sessions')){$timeout=10}
 $endpoint=$Path -replace '/session/[^/]+','/session/{id}'
 Write-CenmLog 'DRIVER_REQUEST' @{Port=$Port;Method=$Method;Endpoint=$endpoint;TimeoutSeconds=$timeout}
 $request=@{Method=$Method;Uri="http://127.0.0.1:$Port$Path";TimeoutSec=$timeout}
 if($null -ne $Body){$request.ContentType='application/json; charset=utf-8';$request.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 25 -Compress))}
 try{(Invoke-RestMethod @request).value}catch{
  Write-CenmLog 'DRIVER_REQUEST_FAILED' @{Port=$Port;Method=$Method;Endpoint=$endpoint;TimeoutSeconds=$timeout}
  $script:FailedDriverEndpoint="$Method $endpoint"
  throw
 }
}
function Invoke-WebDriver {
 param($Method,$Path,$Body=$null)
 $value=Invoke-ProbeDriver $clonePort $Method $Path $Body
 if($Path -like '*/alert/text' -and $value -is [string]){
  $notice=($value -replace '[A-Za-z0-9+/_=-]{20,}','[redacted]')
  $notice=$notice.Substring(0,[Math]::Min(350,$notice.Length))
  if($notice -ne $script:LastProbeNotice){
   $script:LastProbeNotice=$notice
   $report.SignNotices+=@($notice)
   Write-Host ('SIGNING_NOTICE: '+$notice)
  }
 }
 return $value
}
function Get-ProbeState {
 param([int]$Port,[string]$Id)
 try {Invoke-ProbeDriver $Port POST "/session/$Id/execute/sync" @{script=@'
const p=document.getElementById('popup_kyso');
return {origin:location.origin,path:location.pathname,loginForm:!!document.querySelector('input[type=password]'),grid:!!document.getElementById('ctl00_ContentPlaceHolder1_GR_lke'),rows:document.querySelectorAll('#ctl00_ContentPlaceHolder1_GR_lke tr[hang]').length,signing:!!(p&&p.getClientRects().length&&getComputedStyle(p).visibility!=='hidden')};
'@;args=@()}}
 catch {return @{error='webdriver-or-alert'}}
}
function Assert-SourceReady {
 $state=Get-ProbeState $SourceDriverPort $sourceId
 $report.Checks+=@(@{Time=(Get-Date).ToString('o');Source=$state})
 if($state.error -or $state.loginForm -or -not $state.grid -or $state.signing){throw 'Source unavailable or currently signing'}
}
function Find-CenmAuditSession {
 param([int]$WaitSeconds=30)
 $deadline=[DateTime]::UtcNow.AddSeconds($WaitSeconds)
 Write-CenmAuditProgress STATUS 'Đang tìm phiên Audit đang đăng nhập…'
 do{
  Assert-CenmNotCancelled
  $candidates=@(Get-CimInstance Win32_Process -Filter "Name='chromedriver.exe'" -ErrorAction SilentlyContinue |
   Where-Object {$_.CommandLine -match '(?i)[\\/]CENMAudit[\\/]worker[\\/]' -and $_.CommandLine -match '--port=([0-9]+)'} | Sort-Object CreationDate -Descending)
  foreach($candidate in $candidates){
   Assert-CenmNotCancelled
   if($candidate.CommandLine -notmatch '--port=([0-9]+)'){continue}
   $candidatePort=[int]$Matches[1]
   try{
    $sessions=@(Invoke-ProbeDriver $candidatePort GET '/sessions')
    foreach($session in $sessions){
     if(-not $session.id){continue}
     $state=Invoke-ProbeDriver $candidatePort POST "/session/$($session.id)/execute/sync" @{script=@'
const p=document.getElementById('popup_kyso');
let root=null;try{if(typeof form_F_GOC==='function')root=form_F_GOC();}catch(_){}
return {authenticated:location.origin==='https://hcm.cenm.vn'&&location.pathname==='/App_form/pcchs/pcchs_hs.aspx'&&!!root?.form_nsd&&!document.querySelector('input[type=password]')&&!!document.getElementById('ctl00_ContentPlaceHolder1_GR_lke'),signing:!!(p&&p.getClientRects().length&&getComputedStyle(p).visibility!=='hidden')};
'@;args=@()}
     if($state.authenticated -and -not $state.signing){return @{Port=$candidatePort;Id=$session.id}}
    }
   }catch{}
  }
  if([DateTime]::UtcNow -ge $deadline){break}
  Start-Sleep -Milliseconds 500
 }while([DateTime]::UtcNow -lt $deadline)
 throw 'Chưa tìm thấy phiên Audit sẵn sàng. Hãy mở Audit, bắt đầu một lượt và chờ trang hồ sơ tải xong rồi chạy lại Parallel.'
}
try {
 $report.Stage='capture-live-session'
 $source=Find-CenmAuditSession
 $SourceDriverPort=$source.Port
 $sourceId=$source.Id
 $report.SourceDriverPort=$SourceDriverPort
 Assert-SourceReady
 # Credentials and the shared session token never leave memory.
 $sourceIdentity=Invoke-ProbeDriver $SourceDriverPort POST "/session/$sourceId/execute/sync" @{script=@'
const root=form_F_GOC();return {account:window.b_nsd||'',userAgent:navigator.userAgent,html:document.documentElement.outerHTML,context:{form_nsd:root.form_nsd,tm:root.tm,modal:root.modal,damo:'pcchs_hs',guiF:'',form_chay:0}};
'@;args=@()}
 if(-not $sourceIdentity.context.form_nsd){throw 'Missing active token'}
 if($env:CENM_ACCOUNT_KEY -and $sourceIdentity.account){$hash=[Security.Cryptography.SHA256]::Create();try{$key=[BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes($sourceIdentity.account.Trim().ToLowerInvariant()))).Replace('-','').Substring(0,32)}finally{$hash.Dispose()};if($key -ne $env:CENM_ACCOUNT_KEY){throw 'Phiên Audit đang dùng tài khoản khác; chưa xử lý hồ sơ.'}}
 $cookies=@(Invoke-ProbeDriver $SourceDriverPort GET "/session/$sourceId/cookie")
 $report.Stage='create-shared-token-chrome'
 $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
 $listener.Start();$clonePort=$listener.LocalEndpoint.Port;$listener.Stop()
 $driverPath=Join-Path $workspace '.cenm-driver/158.0.8127/chromedriver-win64/chromedriver.exe'
 $driverProcess=Start-Process -FilePath $driverPath -ArgumentList "--port=$clonePort" -WindowStyle Hidden -PassThru
 for($i=0;$i -lt 40;$i++){try{$null=Invoke-ProbeDriver $clonePort GET '/status';break}catch{Start-Sleep -Milliseconds 200}}
 $startupLock=[Threading.Mutex]::new($false,'Local\CENMParallel-ChromeStartup')
 $startupOwned=$false
 try{
  Write-Host 'CENMAUDIT|STATUS|Đang chờ lượt mở Chrome…'
  while(-not $startupOwned){Assert-CenmNotCancelled;try{$startupOwned=$startupLock.WaitOne(300)}catch [Threading.AbandonedMutexException]{$startupOwned=$true}}
  Assert-CenmNotCancelled
  Write-Host 'CENMAUDIT|STATUS|Đang mở Chrome (chờ tối đa 120 giây)…'
  $newSession=Invoke-ProbeDriver $clonePort POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';unhandledPromptBehavior='ignore';pageLoadStrategy='normal';'goog:chromeOptions'=@{args=@('--no-first-run','--no-default-browser-check','--disable-background-networking','--disable-component-update','--disable-sync','--window-size=1200,900',"--user-agent=$($sourceIdentity.userAgent)","--user-data-dir=$ownedProfilePath")}}}}
  $newSessionId=$newSession.sessionId
  $chromePid=$newSession.capabilities.'goog:processID'
  if($chromePid){$chromeInstance=Get-Process -Id $chromePid;Write-CenmAuditProgress BROWSER "$chromePid|$($chromeInstance.StartTime.ToUniversalTime().Ticks)"}
 }finally{if($startupOwned){$startupLock.ReleaseMutex()};$startupLock.Dispose()}
 $null=Invoke-WebDriver POST "/session/$newSessionId/timeouts" @{pageLoad=45000;script=20000;implicit=0}
 Enable-CenmAuditTokenLoopbackPermission -SessionId $newSessionId
 $null=Invoke-WebDriver POST "/session/$newSessionId/url" @{url='https://hcm.cenm.vn/favicon.ico'}
 foreach($cookie in $cookies){
  if($cookie.domain.TrimStart('.') -notin @('hcm.cenm.vn','cenm.vn')){continue}
  $cloneCookie=@{name=$cookie.name;value=$cookie.value;path=$cookie.path;domain=$cookie.domain;secure=[bool]$cookie.secure;httpOnly=[bool]$cookie.httpOnly}
  if($cookie.expiry){$cloneCookie.expiry=[long]$cookie.expiry}
  if($cookie.sameSite -in @('None','Lax','Strict')){$cloneCookie.sameSite=$cookie.sameSite}
  $null=Invoke-WebDriver POST "/session/$newSessionId/cookie" @{cookie=$cloneCookie}
 }
 $cookies=$null;$cookie=$null;$cloneCookie=$null
 $report.Stage='bootstrap-dossier-window'
 $rootHandle=Invoke-WebDriver GET "/session/$newSessionId/window"
 $null=Invoke-WebDriver POST "/session/$newSessionId/execute/sync" @{script=@'
window.name='menu';Object.assign(window,arguments[0]);
document.body.textContent='CENMParallel';
window.pcchs_hs=window.open('/App_form/pcchs/pcchs_hs.aspx','pcchs_hs');return !!window.pcchs_hs;
'@;args=@($sourceIdentity.context)}
 for($i=0;$i -lt 40;$i++){
  Start-Sleep -Milliseconds 500
  $handles=@(Invoke-WebDriver GET "/session/$newSessionId/window/handles")
  $child=@($handles|Where-Object {$_ -ne $rootHandle})
  if($child.Count){
   $null=Invoke-WebDriver POST "/session/$newSessionId/window" @{handle=$child[0]}
   $state=Get-ProbeState $clonePort $newSessionId
   if($state.grid -or $state.loginForm){break}
  }
 }
 $cloneState=Get-ProbeState $clonePort $newSessionId
 if($cloneState.loginForm){
  # The server does not restore page authentication from its session cookie.
  # Recreate the already authorized page in memory; all service requests still
  # use the original CENM token and remain subject to the server's permissions.
  $report.Stage='restore-rendered-interface-with-live-token'
  $html=$sourceIdentity.html -replace '(?i)<head([^>]*)>','<head$1><base href="https://hcm.cenm.vn/App_form/pcchs/">'
  $null=Invoke-WebDriver POST "/session/$newSessionId/execute/sync" @{script="history.replaceState(null,'','/App_form/pcchs/pcchs_hs.aspx');document.open();document.write(arguments[0]);document.close();return true;";args=@($html)}
  $html=$null
  Start-Sleep -Seconds 4
  $report.InterfaceRestoredFromMemory=$true
 }
 $sourceIdentity=$null
 $report.Stage='wait-cenm-interface'
 $initializationInterrupted=$false
 $interfaceReady=$false
 for($readyAttempt=0;$readyAttempt -lt 40;$readyAttempt++){
  Assert-CenmNotCancelled
  try{
   $notice=Invoke-ProbeDriver $clonePort GET "/session/$newSessionId/alert/text"
   if($notice -match '^spcchs is not defined$'){
    $null=Invoke-ProbeDriver $clonePort POST "/session/$newSessionId/alert/accept" @{}
    $initializationInterrupted=$true
   }else{throw 'CENM dang hien thong bao can kiem tra; dung truoc khi ky.'}
  }catch{if($_.ErrorDetails.Message -notmatch 'no such alert'){throw}}
  $interfaceReady=Invoke-WebDriver POST "/session/$newSessionId/execute/sync" @{script="return document.readyState==='complete' && typeof spcchs!=='undefined' && typeof spcchs.Fs_HS_LKE==='function' && typeof pcchs_hs_P_TAO==='function';";args=@()}
  if($interfaceReady){break}
  Start-Sleep -Milliseconds 500
 }
 if(-not $interfaceReady){throw 'CENM chua tai du ma giao dien sau 20 giay; chua gui lenh ky.'}
 if($initializationInterrupted){$null=Invoke-WebDriver POST "/session/$newSessionId/execute/sync" @{script='pcchs_hs_P_TAO();return true;';args=@()}}
 $null=Invoke-WebDriver POST "/session/$newSessionId/execute/sync" @{script="window.name='pcchs_p$PID';if(window.opener){window.opener[window.name]=window;window.opener.damo=window.name;}return true;";args=@()}
 $report.IsolatedWindowName=('pcchs_p'+$PID)
 $report.CloneReady=Get-ProbeState $clonePort $newSessionId
 Write-CenmLog 'PARALLEL_INTERFACE_READY' $report.CloneReady
 if(-not $report.CloneReady.grid -or $report.CloneReady.loginForm -or $report.CloneReady.error){throw 'Dossier interface is not ready'}
 Wait-CenmPageIdle -SessionId $newSessionId -WaitSeconds 20
 Assert-SourceReady
 $pin=$null
 if(-not $ReadOnly){
  $pinPath=Join-Path (Get-CenmAuditDataDirectory) 'token-pin.dat'
  if(Test-Path -LiteralPath $pinPath){
   Add-Type -AssemblyName System.Security
   $clear=[Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($pinPath),$null,[Security.Cryptography.DataProtectionScope]::CurrentUser)
   try{$pin=ConvertTo-SecureString ([Text.Encoding]::UTF8.GetString($clear)) -AsPlainText -Force}finally{[Array]::Clear($clear,0,$clear.Length)}
  }
 }
 function Resolve-CenmVerificationConnection {throw 'Phien CENM da thay doi. Dung phan nay; hay cho Audit ket noi lai roi chay tiep.'}
 function Reset-CenmAuditDownloadSession {throw 'Can lay lai phien tu Audit; khong dang nhap moi.'}
 if($ReadOnly){
  Set-CenmAllUsers -SessionId $newSessionId
  Set-CenmDateRange -SessionId $newSessionId -NgayBatDau ('01/{0:D2}/{1}' -f $FirstMonth,$FromYear) -NgayKetThuc ('{0:D2}/{1:D2}/{2}' -f [datetime]::DaysInMonth($ToYear,$LastMonth),$LastMonth,$ToYear)
  $list=Get-CenmListPage -SessionId $newSessionId -AllowEmpty
  Write-Host ('READONLY_READY|'+$list.rows.Count)
 }else{
  $cachePath=if($env:CENM_ACCOUNT_KEY){Join-Path (Get-CenmAuditDataDirectory) ('checks-'+$env:CENM_ACCOUNT_KEY+'.jsonl')}else{Join-Path $outputRoot 'checks.jsonl'}
  $resultPath=if($env:CENM_RESUME_REPORT){$env:CENM_RESUME_REPORT}else{Join-Path $outputRoot 'report.csv'}
  $report.ResultPath=$resultPath
  Invoke-CenmAudit -SessionId $newSessionId -FromYear $FromYear -ToYear $ToYear -FirstMonth $FirstMonth -LastMonth $LastMonth -ReportPath $resultPath -DownloadDirectory $outputRoot -CheckCachePath $cachePath -SignOnly -TokenPin $pin -Resume:([bool]$env:CENM_RESUME_REPORT) -ImportLegacy:($env:CENM_IMPORT_LEGACY -eq '1')
 }
 $report.Success=$true
 $report.Stage='finished'
}catch{
 $report.Error=($_.Exception.Message -replace '[A-Za-z0-9+/_=-]{20,}','[redacted]')
 try{$detail=$_.ErrorDetails.Message|ConvertFrom-Json;$report.Error=([string]$detail.value.message -replace '[A-Za-z0-9+/_=-]{20,}','[redacted]');if($report.Error.Length -gt 400){$report.Error=$report.Error.Substring(0,400)}}catch{}
 $report.FailedEndpoint=$script:FailedDriverEndpoint
 Write-Host ('CENMAUDIT|ERROR|Bước '+$report.Stage+' | '+$report.FailedEndpoint+' | '+$report.Error)
 $report.Failure='Phan viec da dung; xem trang thai va bao cao. Khong tu dang nhap lai.'
 Write-Host ('CENMAUDIT|ERROR|'+$report.Failure)
}finally{
 Write-CenmAuditProgress BROWSER 'CLOSED'
 if($pin){$pin.Dispose()}
 if($newSessionId){try{$null=Invoke-WebDriver DELETE "/session/$newSessionId"}catch{}}
 # A timed-out session creation can leave Chrome alive without a returned ID.
 # Match only the unique profile owned by this worker, never Audit or Scan.
 $ownProfileFull=[IO.Path]::GetFullPath($ownedProfilePath)
 foreach($ownedChrome in @(Get-CimInstance Win32_Process -Filter "Name='chrome.exe'" -ErrorAction SilentlyContinue|Where-Object {$_.CommandLine -and $_.CommandLine.Contains("--user-data-dir=$ownProfileFull")})){
  Stop-Process -Id $ownedChrome.ProcessId -ErrorAction SilentlyContinue
 }
 if($driverProcess -and -not $driverProcess.HasExited){Stop-Process -Id $driverProcess.Id -ErrorAction SilentlyContinue}
 $sourceIdentity=$null;$cookies=$null;$cookie=$null;$cloneCookie=$null
 $profileFull=[IO.Path]::GetFullPath($ownedProfilePath)
 $probeFull=[IO.Path]::GetFullPath($outputRoot).TrimEnd('\')+'\'
 if($profileFull.StartsWith($probeFull,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path $profileFull -Leaf) -eq 'browser'){
  try{Remove-Item -LiteralPath $profileFull -Recurse -Force -ErrorAction Stop}catch{}
 }
 $report.Finished=(Get-Date).ToString('o')
 $report.Checks=@()
 $report|ConvertTo-Json -Depth 8|Set-Content -LiteralPath (Join-Path $outputRoot 'status.json') -Encoding UTF8
}
if(-not $report.Success){exit 1}
