param([ValidateSet('Firefox','Opera')][string]$Browser,[string]$Date,[ValidateRange(1,3)][int]$Files=1,[switch]$LiveSign)
$ErrorActionPreference='Stop'
if(-not $LiveSign){throw 'Actual CENM signing requires explicit -LiveSign'}
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
Add-Type -AssemblyName System.Security
foreach($module in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_audit.ps1','cenm_audit_token.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
$day=ConvertTo-CenmDate $Date;if($day.Year -ne 2023){throw 'Trial must stay inside the already authorized 2023 browser trial'}
$auditRoot=Join-Path $root 'CENMAudit';$test=Join-Path $root ('tests/results/browser-sign-'+$Browser.ToLowerInvariant()+'-'+[guid]::NewGuid().ToString('N'))
$env:CENM_DATA_DIR=$test;$env:CENM_AUDIT_DATA_DIR=$auditRoot;$env:CENM_RUN_LOG=$null;$env:CENM_LOG_DIR=$null;$env:CENM_CANCEL_FILE=Join-Path $test 'cancel.request';$env:CENM_AUDIT_RETRY_FILE=$null;$env:CENM_AUDIT_TUNING_FILE=$null
Initialize-CenmRuntime
$activeRun=Get-ChildItem (Join-Path $auditRoot 'MultiBrowser') -Directory|Sort-Object LastWriteTime -Descending|Where-Object {(Read-CenmStatusSnapshot (Join-Path $_.FullName 'source.json'))}|Select-Object -First 1
$live=Read-CenmStatusSnapshot (Join-Path $activeRun.FullName 'source.json');$primaryWorker=[int]$live.WorkerPid;$primaryAccount=$live.Account;$mainPort=[int]$live.Port;$sourceAddress=$live.Address
$primaryLog=Get-ChildItem (Join-Path $auditRoot 'logs') -Filter run-*.jsonl|Sort-Object LastWriteTime -Descending|Where-Object {try{((Get-Content $_.FullName -Encoding UTF8 -TotalCount 1|ConvertFrom-Json).Data.Process) -eq $primaryWorker}catch{$false}}|Select-Object -First 1
function Primary-Events {@(Get-Content $primaryLog.FullName -Encoding UTF8|ForEach-Object {try{$_|ConvertFrom-Json}catch{}})}
$primaryBefore=Primary-Events
$clear=$null;$pinClear=$null;$AuditCredential=$null;$pin=$null
try{
 $clear=[Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes((Join-Path $auditRoot 'login.dat')),$null,[Security.Cryptography.DataProtectionScope]::CurrentUser)
 $credentials=[Text.Encoding]::UTF8.GetString($clear).Split([char[]]@("`n"),2)
 $sha=[Security.Cryptography.SHA256]::Create();try{$key=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($credentials[0].Trim().ToLowerInvariant()))).Replace('-','').Substring(0,32)}finally{$sha.Dispose()}
 if($key -ne $primaryAccount){throw 'Saved account does not match the running Chrome signer'}
 $AuditCredential=[pscredential]::new($credentials[0],(ConvertTo-SecureString $credentials[1] -AsPlainText -Force));$credentials=$null
 $pinPath=Join-Path $auditRoot 'token-pin.dat';if(Test-Path $pinPath){$pinClear=[Security.Cryptography.ProtectedData]::Unprotect([IO.File]::ReadAllBytes($pinPath),$null,[Security.Cryptography.DataProtectionScope]::CurrentUser);$pin=ConvertTo-SecureString ([Text.Encoding]::UTF8.GetString($pinClear)) -AsPlainText -Force}
}finally{if($clear){[Array]::Clear($clear,0,$clear.Length)};if($pinClear){[Array]::Clear($pinClear,0,$pinClear.Length)}}
$env:CENM_SIGNING_JOURNAL_ROOT=Join-Path $auditRoot ('signing-journal/'+$key)
$Audit=@{SignOnly=$true;SignWithToken=$true};$TimeoutSeconds=90;$CredentialPath=$null;$StatusPath=$null;$script:CenmActiveSessionId=$null
function Set-CenmClientStatus {param($Message,$Index,$State) Write-CenmLog 'TRIAL_STATUS' @{Message=$Message}}
# Load the production transport and login functions without executing the worker's batch entry point.
$tokens=$null;$errors=$null;$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'legacy/cenm/cenm_webdriver.ps1'),[ref]$tokens,[ref]$errors)
foreach($name in @('Invoke-WebDriver','Open-CenmAuthenticatedPageCore')){$node=$ast.Find({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $name},$true);$text=$node.Extent.Text;if($name -eq 'Invoke-WebDriver'){$text=$text.Replace('function Invoke-WebDriver(','function Invoke-TrialTransport(')};. ([scriptblock]::Create($text))}
$script:overlaps=@();$script:armOverlap=$false;$script:selectedRow=$null;$script:selectedAttachment=$null;$script:expectedCC=$null
function Invoke-WebDriver {
 param([string]$Method,[string]$Path,$Body=$null,[switch]$SkipAlertPreflight)
 if($Browser -eq 'Firefox' -and $Method -eq 'POST' -and $Path -like '*/execute/sync' -and $Body.script){$code=$Body.script;$values=@($Body.args);$Body=@{script='const w=window.wrappedJSObject||window;return w.Function(arguments[0]).apply(w,arguments[1]);';args=@($code,$values)}}
 if($Browser -eq 'Edge'){$Path=$Path.Replace('/goog/cdp/execute','/ms/cdp/execute')}
 if($script:armOverlap -and $Method -eq 'POST' -and $Path -match '/element/([^/]+)/click$'){
  $element=$Matches[1];$domId=Invoke-TrialTransport GET ($Path -replace '/click$','/attribute/id')
  if($domId -eq 'ctl00_ContentPlaceHolder1_kyso_token'){
   if($env:CENM_TRIAL_BARRIER_ROOT){
    $barrier=[IO.Path]::GetFullPath($env:CENM_TRIAL_BARRIER_ROOT);$allowed=[IO.Path]::GetFullPath((Join-Path $root 'tests/results'))+[IO.Path]::DirectorySeparatorChar
    if(-not $barrier.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase)){throw 'Invalid trial barrier location'}
    $null=[IO.Directory]::CreateDirectory($barrier);[IO.File]::WriteAllText((Join-Path $barrier ($Browser+'.ready')),[datetime]::UtcNow.ToString('o'))
    $other=if($Browser -eq 'Brave'){'Edge'}else{'Brave'};$until=[datetime]::UtcNow.AddSeconds(90)
    while(-not [IO.File]::Exists((Join-Path $barrier ($other+'.ready')))){
     if([IO.File]::Exists((Join-Path $barrier ($other+'.failed'))) -or [datetime]::UtcNow -ge $until){throw 'Other trial browser was not ready; no signature click sent'}
     Assert-CenmNotCancelled;Start-Sleep -Milliseconds 100
    }
   }
   $found=$false;$deadline=[datetime]::UtcNow.AddSeconds(60)
   do{
    try{
     $sessions=(Invoke-RestMethod "http://127.0.0.1:$mainPort/sessions" -TimeoutSec 3).value;$sourceId=$sessions[0].id
     $payload=@{script='const p=document.getElementById("popup_kyso");return {pending:!!p&&!!p.getClientRects().length&&getComputedStyle(p).visibility!=="hidden",row:String(window.b_so_id||"")};';args=@()}|ConvertTo-Json -Compress
     $state=(Invoke-RestMethod "http://127.0.0.1:$mainPort/session/$sourceId/execute/sync" -Method POST -ContentType 'application/json; charset=utf-8' -Body ([Text.Encoding]::UTF8.GetBytes($payload)) -TimeoutSec 3).value
     if($state.pending -and $state.row -and $state.row -ne $script:selectedRow.id){$found=$true;break}
    }catch{}
    Start-Sleep -Milliseconds 200
   }while([datetime]::UtcNow -lt $deadline)
   if(-not $found){throw 'Chrome did not expose an overlapping pending signature; trial click withheld'}
   $checked=Get-CenmAuditAttachmentControl -SessionId $script:CenmActiveSessionId -RowId $script:selectedRow.id -Attachment $script:selectedAttachment -ExpectedNumber $script:expectedCC -Action VerifyTokenMark -AllowModelOnly
   if($checked.state -ne 'PREPARED'){throw 'Target changed while waiting for the overlapping Chrome signature'}
   $script:overlaps+=@(@{Utc=[datetime]::UtcNow.ToString('o');ChromeRow=$state.row;TrialRow=$script:selectedRow.id;DifferentDossiers=$true})
   Write-CenmLog 'TRIAL_SIGN_OVERLAP' $script:overlaps[-1]
  }
 }
 Invoke-TrialTransport -Method $Method -Path $Path -Body $Body -SkipAlertPreflight:$SkipAlertPreflight
}
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop();$baseUrl="http://127.0.0.1:$port"
if($Browser -eq 'Firefox'){$binary=Join-Path $auditRoot 'browsers/firefox/core/firefox.exe';$driverPath=Join-Path $auditRoot 'browsers/geckodriver/geckodriver.exe';$browserName='firefox';$optionsKey='moz:firefoxOptions'}else{$binary=$env:CENM_OPERA_BINARY;$driverPath=$env:CENM_OPERA_DRIVER;$browserName='chrome';$optionsKey='goog:chromeOptions'}
$tunnel=$null
$driver=$null;$sessionId=$null;$receipts=@();$failure=$null;$stage='browser-start';$start=[datetime]::UtcNow
try{
 $driver=Start-Process $driverPath -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
 $ready=$false;for($i=0;$i -lt 30;$i++){try{$null=Invoke-WebDriver GET '/status';$ready=$true;break}catch{Start-Sleep -Milliseconds 200}}
 if(-not $ready){throw 'Browser driver unavailable'}
 $caps=@{browserName=$browserName;unhandledPromptBehavior='ignore'};$caps[$optionsKey]=@{binary=$binary;args=@('--start-minimized','--window-size=1280,900','--no-first-run','--no-default-browser-check','--disable-popup-blocking','--disable-background-timer-throttling','--disable-renderer-backgrounding','--disable-backgrounding-occluded-windows',('--user-data-dir='+(Join-Path $test 'profile')))}
 if($Browser -eq 'Opera' -and $env:CENM_OPERA_HEADED -ne '1'){$caps[$optionsKey].args=@($caps[$optionsKey].args|Where-Object {$_ -ne '--start-minimized'})+@('--headless=new')}
 if($sourceAddress){$caps[$optionsKey].args+=@('--host-resolver-rules=MAP hcm.cenm.vn '+$sourceAddress)}
 if($Browser -eq 'Opera'){$caps[$optionsKey].w3c=$true}
 if($Browser -eq 'Firefox'){
  Add-Type -Path (Join-Path $PSScriptRoot 'CenmOriginTunnel.cs')
  $tunnel=[CenmOriginTunnel]::new($sourceAddress)
  $pac='function FindProxyForURL(url,host){return host==="hcm.cenm.vn"?"PROXY 127.0.0.1:'+ $tunnel.Port+'":"DIRECT";}'
  $pacUrl='data:application/x-ns-proxy-autoconfig;base64,'+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($pac))
  $profile=Join-Path $test 'profile';$null=[IO.Directory]::CreateDirectory($profile)
  $caps[$optionsKey]=@{binary=$binary;args=@('-headless','-profile',$profile,'-width','1280','-height','900');prefs=@{'security.enterprise_roots.enabled'=$true;'network.proxy.type'=1;'network.proxy.http'='127.0.0.1';'network.proxy.http_port'=$tunnel.Port;'network.proxy.ssl'='127.0.0.1';'network.proxy.ssl_port'=$tunnel.Port;'network.proxy.no_proxies_on'='localhost,127.0.0.1,::1';'browser.shell.checkDefaultBrowser'=$false;'network.lna.blocking'=$false;'network.lna.enabled'=$false;'dom.security.https_first'=$false}}
 }
 $created=Invoke-WebDriver POST '/session' @{capabilities=@{alwaysMatch=$caps}};$sessionId=$created.sessionId;$script:CenmActiveSessionId=$sessionId
 if($Browser -eq 'Opera'){
  Write-CenmLog 'TRIAL_BROWSER_CAPABILITIES' @{Browser=$created.capabilities.browserName;Version=$created.capabilities.browserVersion;Fields=@($created.capabilities.PSObject.Properties.Name)}
  Add-Type -Path (Join-Path $root 'legacy/cenm/CenmChromeWindows.cs');$opId=$created.capabilities.'goog:processID';if(-not $opId){$opId=$created.capabilities.'opera:processID'};if(-not $opId){$opId=(Get-CimInstance Win32_Process -Filter "Name='opera.exe'"|Where-Object {$_.ParentProcessId -eq $driver.Id -and $_.CommandLine -like ('*'+$test+'*') -and $_.CommandLine -notlike '*--type=*'}|Select-Object -First 1).ProcessId};$op=Get-Process -Id $opId;$null=[CenmChromeWindows]::SetOwnedVisible($op.Id,$op.StartTime.ToUniversalTime().Ticks,$false,$false)
 }
 $null=Invoke-WebDriver POST "/session/$sessionId/timeouts" @{pageLoad=45000;script=20000;implicit=0}
 Enable-CenmAuditTokenLoopbackPermission -SessionId $sessionId
 $stage='login'
 if($env:CENM_TRIAL_SHARED_SESSION -eq '1'){
  # Capture only the active CENM page and origin cookies, in memory. Never log authentication material.
  function Source-Read($Method,$Path,$Body=$null){
   $request=@{Uri="http://127.0.0.1:$mainPort$Path";Method=$Method;TimeoutSec=8}
   if($null -ne $Body){$request.ContentType='application/json; charset=utf-8';$request.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 25 -Compress))}
   $response=Invoke-WebRequest -UseBasicParsing @request
   try{$reader=[IO.StreamReader]::new($response.RawContentStream,[Text.Encoding]::UTF8);try{($reader.ReadToEnd()|ConvertFrom-Json).value}finally{$reader.Dispose()}}finally{$response.RawContentStream.Dispose()}
  }
  $captureLock=[Threading.Mutex]::new($false,'Local\CENMAudit-Viettel-Token');$captureOwned=$false
  try{
  $captureDeadline=[datetime]::UtcNow.AddSeconds(90)
  while(-not $captureOwned -and [datetime]::UtcNow -lt $captureDeadline){try{$captureOwned=$captureLock.WaitOne(200)}catch [Threading.AbandonedMutexException]{$captureOwned=$true}}
  if(-not $captureOwned){throw 'No dossier boundary available for session capture'}
  $sourceId=(Source-Read GET '/sessions')[0].id
  $deadline=[datetime]::UtcNow.AddSeconds(60)
  do{
   try{$identity=Source-Read POST "/session/$sourceId/execute/sync" @{script="const r=typeof form_F_GOC==='function'?form_F_GOC():null,p=document.getElementById('popup_kyso');return {ready:!!r?.form_nsd&&!(p&&p.getClientRects().length),account:window.b_nsd||'',agent:navigator.userAgent,html:document.documentElement.outerHTML,scripts:[...document.scripts].map(s=>s.src).filter(Boolean),context:r?{form_nsd:r.form_nsd,tm:r.tm,nuoc:r.nuoc,form_br:r.form_br,modal:r.modal,damo:'pcchs_hs',guiF:'',form_chay:0}:null};";args=@()};if($identity.ready){break}}catch{}
   Start-Sleep -Milliseconds 200
  }while([datetime]::UtcNow -lt $deadline)
  if(-not $identity.ready -or -not $identity.account.Trim().Equals($AuditCredential.UserName.Trim(),[StringComparison]::OrdinalIgnoreCase)){throw 'Active source account was not ready for session capture'}
  $cookies=@(Source-Read GET "/session/$sourceId/cookie")
  $tree=Source-Read POST "/session/$sourceId/goog/cdp/execute" @{cmd='Page.getFrameTree';params=@{}}
  $resources=@{}
  foreach($url in $identity.scripts){$uri=[uri]$url;if($uri.Scheme -ne 'https' -or $uri.Host -ne 'hcm.cenm.vn'){continue};try{$resource=Source-Read POST "/session/$sourceId/goog/cdp/execute" @{cmd='Page.getResourceContent';params=@{frameId=$tree.frameTree.frame.id;url=$url}};$resources[$url]=if($resource.base64Encoded){[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($resource.content))}else{$resource.content}}catch{}}
  $metadata=Source-Read POST "/session/$sourceId/execute/sync" @{script='return navigator.userAgentData.getHighEntropyValues(["architecture","bitness","fullVersionList","model","platformVersion","wow64"]).then(x=>({...x,brands:navigator.userAgentData.brands,mobile:navigator.userAgentData.mobile,platform:navigator.userAgentData.platform}));';args=@()}
  }finally{if($captureOwned){$captureLock.ReleaseMutex()};$captureLock.Dispose()}
  $metadata|Add-Member -NotePropertyName fullVersion -NotePropertyValue (($metadata.fullVersionList|Where-Object brand -eq 'Chromium'|Select-Object -First 1).version) -Force
  $stage='shared-user-agent';if($Browser -ne 'Firefox'){$null=Invoke-WebDriver POST "/session/$sessionId/goog/cdp/execute" @{cmd='Network.setUserAgentOverride';params=@{userAgent=$identity.agent;userAgentMetadata=$metadata}}}
  $null=Invoke-WebDriver POST "/session/$sessionId/url" @{url='https://hcm.cenm.vn/favicon.ico'}
  foreach($cookie in $cookies){if($cookie.domain.TrimStart('.') -notin @('hcm.cenm.vn','cenm.vn')){continue};$copy=@{name=$cookie.name;value=$cookie.value;path=$cookie.path;secure=[bool]$cookie.secure;httpOnly=[bool]$cookie.httpOnly};if($cookie.domain.StartsWith('.')){$copy.domain=$cookie.domain};if($cookie.expiry){$copy.expiry=[long]$cookie.expiry};if($cookie.sameSite -in @('None','Lax','Strict')){$copy.sameSite=$cookie.sameSite};$null=Invoke-WebDriver POST "/session/$sessionId/cookie" @{cookie=$copy}}
  $cookies=$null;$cookie=$null;$copy=$null
  $stage='shared-popup'
  if($Browser -eq 'Opera'){
   $attached=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script="const root=Object.assign({},arguments[0]);root.name='menu';root.opener=null;root.pcchs_hs=window;root.window=root;root.document=document;root.location=location;root.parent=root;window.opener=root;window.name='pcchs_hs';return window.opener===root;";args=@($identity.context)}
   if(-not $attached){throw 'Opera did not retain its isolated root context'}
  }else{
   $rootHandle=Invoke-WebDriver GET "/session/$sessionId/window"
   $null=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script="window.name='menu';Object.assign(window,arguments[0]);window.pcchs_hs=window.open('/favicon.ico','pcchs_hs');return true;";args=@($identity.context)}
   $child=@((Invoke-WebDriver GET "/session/$sessionId/window/handles")|Where-Object {$_ -ne $rootHandle});if($child.Count -ne 1){throw 'Trial child did not open'}
   $null=Invoke-WebDriver POST "/session/$sessionId/window" @{handle=$child[0]}
  }
  $readerText=[IO.File]::ReadAllText((Join-Path $root 'legacy/cenm/CENMReader.ps1'))
  $restoreStart=$readerText.IndexOf("const snapshot=arguments[0],resources=arguments[1];")
  $restoreEnd=$readerText.IndexOf("'@",$restoreStart)
  $restore=$readerText.Substring($restoreStart,$restoreEnd-$restoreStart)
  $stage='shared-restore';$null=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script=$restore;args=@($identity.html,$resources)} -SkipAlertPreflight
  $deadline=[datetime]::UtcNow.AddSeconds(30);$interrupted=$false
  do{
   try{$notice=Invoke-TrialTransport GET "/session/$sessionId/alert/text" -SkipAlertPreflight;if($notice -eq 'spcchs is not defined'){$null=Invoke-TrialTransport POST "/session/$sessionId/alert/accept" @{} -SkipAlertPreflight;$interrupted=$true}else{throw 'Unexpected session bootstrap notice'}}catch{if($_.ErrorDetails.Message -notmatch 'no such alert'){throw}}
   $ready=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script="return document.readyState==='complete'&&typeof spcchs!=='undefined'&&typeof pcchs_hs_P_TAO==='function';";args=@()}
   if($ready){break};Start-Sleep -Milliseconds 200
  }while([datetime]::UtcNow -lt $deadline)
  if(-not $ready){throw 'Shared browser interface incomplete'}
  if($Browser -eq 'Opera'){$null=[CenmChromeWindows]::SetOwnedVisible($op.Id,$op.StartTime.ToUniversalTime().Ticks,$false,$false)}
  if($interrupted){$null=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script='pcchs_hs_P_TAO();return true;';args=@()}}
  $identity=$null;$resources=$null;$resource=$null
 }else{Open-CenmAuthenticatedPageCore -SessionId $sessionId}
 Switch-CenmDossierWindow -SessionId $sessionId
 $active=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script='return window.b_nsd||""';args=@()};if(-not ([string]$active).Trim().Equals($AuditCredential.UserName.Trim(),[StringComparison]::OrdinalIgnoreCase)){throw 'Browser account mismatch'}
 $null=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script="window.name=arguments[0];if(window.opener){window.opener[window.name]=window;window.opener.damo=window.name;}window.__trialErrors=[];window.__trialListing=true;for(const n of ['P_LOI_CSDL','P_LOI_TGIAN','form_P_LOI_DICH']){const original=window[n];if(typeof original==='function')window[n]=function(e){const item={handler:n,message:typeof e==='string'?e:(e&&typeof e.get_message==='function'?e.get_message():'unknown'),status:e&&typeof e.get_statusCode==='function'?e.get_statusCode():null};window.__trialErrors.push(item);return original.apply(this,arguments);};}return true;";args=@('signtrial_'+$PID)}
 $null=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script="const original=XMLHttpRequest.prototype.send;XMLHttpRequest.prototype.send=function(){this.addEventListener('loadend',()=>{if(this.status>=400){let m='non-JSON error';try{const r=JSON.parse(this.responseText);m=r.Message||r.message||r.ExceptionType||'JSON error';}catch(_){}window.__trialErrors.push({handler:'XHR',status:this.status,message:m});}},{once:true});return original.apply(this,arguments);};return true;";args=@()}
 if($env:CENM_TRIAL_SHARED_SESSION -eq '1'){
  $auth=Source-Read POST "/session/$sourceId/execute/sync" @{script='return form_Fs_nsd();';args=@()}
  $roundTrip=Source-Read POST "/session/$sourceId/execute/sync" @{script='return form_Fs_nsd()===arguments[0];';args=@($auth)}
  $same=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script='return form_Fs_nsd()===arguments[0];';args=@($auth)}
  Write-CenmLog 'TRIAL_CONTEXT_CHECK' @{SourceRoundTrip=$roundTrip;CloneMatches=$same}
  $srcCookies=@(Source-Read GET "/session/$sourceId/cookie");$dstCookies=@(Invoke-WebDriver GET "/session/$sessionId/cookie")
  Write-CenmLog 'TRIAL_COOKIE_CHECK' @{SourceCount=$srcCookies.Count;CloneCount=$dstCookies.Count;Matches=@($srcCookies|Where-Object {$c=$_;@($dstCookies|Where-Object {$_.name -ceq $c.name -and $_.value -ceq $c.value -and $_.domain -ceq $c.domain}).Count -eq 1}).Count;Names=@($srcCookies|ForEach-Object {$_.name})}
  $srcCookies=$null;$dstCookies=$null
  if(-not $roundTrip -or -not $same){throw 'Authentication context did not survive browser transfer'}
  $auth=$null
 }
 $stage='list';$list=Set-CenmAuditPeriod -SessionId $sessionId -DateFrom $Date -DateTo $Date
 $token=[hashtable]::Synchronized(@{Pin=$pin;Results=@{};Pending=@{};FastSingleChrome=$false})
 $null=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script='window.__trialListing=false;return true;';args=@()}
 foreach($row in $list.rows){
  if($receipts.Count -ge $Files){break};if(([string]$row.id).Substring(0,8) -ne $day.ToString('yyyyMMdd')){continue}
  $stage='read-target';$null=Select-CenmDossierRow -SessionId $sessionId -RowId $row.id -ForceReload;Click-CenmNotarizationTab -SessionId $sessionId -QuickIfActive
  $attachments=Get-CenmAuditAttachments -SessionId $sessionId -RowId $row.id
  $number=[string]$attachments.number
  $candidate=@($attachments.files|Where-Object {$_.id -and $_.tcSigned -ne $true -and $_.type -eq 'VB' -and $_.name -match '^\d+-(\d+)-2023-[^.]+(?:\.pdf)?$' -and (($Matches[1] -replace '^0+(?=\d)','') -eq ($number -replace '^0+(?=\d)',''))}|Select-Object -First 1)
  if(-not $candidate.Count){continue};$attachment=$candidate[0]
  $unsigned=Get-CenmAuditAttachmentControl -SessionId $sessionId -RowId $row.id -Attachment $attachment -ExpectedNumber $number -Action TokenState
  if($unsigned.state -ne 'UNSIGNED'){continue}
  $target=@{Browser=$Browser;Row=$row;FileId=$attachment.id;Name=$attachment.name;Number=$number;Date=$Date;AccountKey=$key;State='selected'}
  Write-CenmStatusSnapshot (Join-Path $test 'target.json') ($target|ConvertTo-Json -Depth 8 -Compress)
  $gate=Get-CenmSigningRetryGate -SessionId $sessionId -RowId $row.id -Attachment $attachment -ExpectedNumber $number -State $token
  if($gate -ne 'PROCEED'){continue}
  $script:selectedRow=$row;$script:selectedAttachment=$attachment;$script:expectedCC=$number;$script:armOverlap=$true
  $stage='sign-once';$attempt=@{SuccessObserved=$false;PinAttempted=$false;Submissions=0}
  $signature=Invoke-CenmAuditTokenSignAttempt -SessionId $sessionId -RowId $row.id -Attachment $attachment -ExpectedNumber $number -State $token -Key ($row.id+'|'+$attachment.id) -Attempt $attempt
  $script:armOverlap=$false
  if($signature -ne 'SIGNED'){throw ('Trial signature not confirmed: '+$signature)}
  $stage='verify-server';Update-CenmAuditSignedDossierView -SessionId $sessionId -RowId $row.id
  $verified=Get-CenmAuditAttachmentControl -SessionId $sessionId -RowId $row.id -Attachment $attachment -ExpectedNumber $number -Action TokenState
  if($verified.state -ne 'SIGNED'){throw 'Independent reload did not retain native TC mark'}
  $result=Get-CenmAuditResult -Year 2023 -Period $day.ToString('MM/yyyy') -Page 1 -Row $row;$result.NotaryNumber=$number;$result.UploadStatus='UPLOADED';$result.ContentStatus='NOT_REQUIRED';$result.SignatureStatus='SIGNED';$result.AttachmentNames=$attachment.name;$result.AttachmentChecks=ConvertTo-Json -InputObject @(@{Name=$attachment.name;SignatureStatus='SIGNED';Source=('BROWSER_TRIAL_'+$Browser)}) -Compress
  $report=Join-Path $auditRoot ('BaoCao/CENMAudit-BrowserTrial-'+$Browser+'-'+[guid]::NewGuid().ToString('N')+'.csv');$result|Export-Csv -LiteralPath $report -NoTypeInformation -Encoding UTF8
  $receipts+=@(@{RowId=$row.id;FileId=$attachment.id;Date=$Date;Result='SIGNED';Submissions=$attempt.Submissions;Report=$report;VerifiedReload=$true})
  Write-CenmStatusSnapshot (Join-Path $test 'receipts.json') (@{State='confirmed';Message='Real signing receipts';Receipts=$receipts}|ConvertTo-Json -Depth 8 -Compress)
 }
 if($receipts.Count -lt $Files){throw 'Not enough verified unsigned matching files on the selected date'}
}catch{
 $failure=Get-CenmErrorText $_;Write-CenmLog 'BROWSER_SIGN_TRIAL_FAILED' @{Stage=$stage;Error=$failure}
 if($env:CENM_TRIAL_BARRIER_ROOT -and [IO.Directory]::Exists($env:CENM_TRIAL_BARRIER_ROOT)){[IO.File]::WriteAllText((Join-Path $env:CENM_TRIAL_BARRIER_ROOT ($Browser+'.failed')),$stage)}
 if($sessionId){try{
  try{$dialog=Invoke-RestMethod ($baseUrl+"/session/$sessionId/alert/text") -TimeoutSec 5;$dialog.value|ConvertTo-Json|Set-Content (Join-Path $test 'notice.json') -Encoding UTF8;$null=Invoke-RestMethod ($baseUrl+"/session/$sessionId/alert/accept") -Method POST -ContentType 'application/json' -Body '{}' -TimeoutSec 5}catch{}
  try{$notice=Invoke-TrialTransport GET "/session/$sessionId/alert/text" -SkipAlertPreflight;if($stage -eq 'list' -or (Test-CenmRecoverableConnectionText $notice)){$null=Invoke-TrialTransport POST "/session/$sessionId/alert/accept" @{} -SkipAlertPreflight}}catch{}
  $network=Invoke-TrialTransport POST "/session/$sessionId/execute/sync" @{script='return performance.getEntriesByType("resource").filter(e=>["xmlhttprequest","fetch"].includes(e.initiatorType)).slice(-25).map(e=>({path:new URL(e.name).pathname,status:e.responseStatus,ms:Math.round(e.duration)}));';args=@()} -SkipAlertPreflight
  $network|ConvertTo-Json -Depth 5|Set-Content (Join-Path $test 'network.json') -Encoding UTF8
  $errors=Invoke-TrialTransport POST "/session/$sessionId/execute/sync" @{script='return window.__trialErrors||[];';args=@()} -SkipAlertPreflight
  $safeErrors=[string]($errors|ConvertTo-Json -Depth 5)
  foreach($sensitive in @($AuditCredential.UserName,$AuditCredential.GetNetworkCredential().Password)){if($sensitive){$safeErrors=$safeErrors.Replace($sensitive,'[redacted]')}}
  $safeErrors|Set-Content (Join-Path $test 'service-errors.json') -Encoding UTF8
 }catch{Write-CenmLog 'TRIAL_DIAGNOSTIC_FAILED' @{Error=(Get-CenmErrorText $_)}}}
}
finally{
 $script:armOverlap=$false
 if($sessionId){try{$null=Invoke-WebDriver DELETE "/session/$sessionId" -SkipAlertPreflight}catch{}}
 if($driver -and -not $driver.HasExited){Stop-Process -Id $driver.Id -ErrorAction SilentlyContinue}
 if($tunnel){$tunnel.Dispose()};$AuditCredential=$null;if($pin){$pin.Dispose()};$pin=$null
}
$after=@(Primary-Events|Where-Object {([datetimeoffset]$_.Time).UtcDateTime -gt $start})
$summary=[pscustomobject]@{Browser=$Browser;Date=$Date;ConfirmedSignatures=$receipts.Count;OverlappingClicks=$script:overlaps.Count;SameAccount=$true;PrimaryChromeStopped=$false;ChromeConfirmedDossiers=@($after|Where-Object {$_.Event -eq 'AUDIT_DOSSIER_TIMING' -and $_.Data.Signature -eq 'SIGNED'}).Count;ChromeReadRetries=@($after|Where-Object Event -eq READ_RETRY).Count;Stage=$stage;Failure=$failure;ElapsedSeconds=[math]::Round(([datetime]::UtcNow-$start).TotalSeconds,1)}
$summary|ConvertTo-Json|Set-Content (Join-Path $test 'result.json') -Encoding UTF8;$summary|ConvertTo-Json
if($failure){exit 2}
