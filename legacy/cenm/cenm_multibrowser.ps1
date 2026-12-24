function Get-CenmMultiRun {
 if(-not $env:CENM_MULTI_BROWSER_RUN){return}
 $manifest=[IO.File]::ReadAllText($env:CENM_MULTI_BROWSER_RUN,[Text.Encoding]::UTF8)|ConvertFrom-Json
 if($manifest.Version -notin @(1,2) -or $manifest.Account -cne $accountKey -or $env:CENM_MULTI_BROWSER_KIND -notin @('Chrome','Brave','Edge','Opera','Firefox') -or $env:CENM_PARALLEL_SIGNING -ne '1'){throw 'Invalid multi-browser signing run'}
 $owner=Get-Process -Id ([int]$manifest.OwnerPid) -ErrorAction Stop
 if($owner.StartTime.ToUniversalTime().Ticks -ne [long]$manifest.OwnerTicks){throw 'Multi-browser coordinator was replaced'}
 if($manifest.Version -eq 2){
  $lane=@($manifest.Lanes|Where-Object Id -ceq $env:CENM_MULTI_LANE_ID)
  if($lane.Count -ne 1 -or $lane[0].Browser -cne $env:CENM_MULTI_BROWSER_KIND -or $lane[0].Role -ne 'Ký TC'){throw 'Worker lane identity does not match the coordinator'}
  if(($env:CENM_MULTI_PRIMARY -eq '1') -ne ($manifest.PrimaryLane -ceq $env:CENM_MULTI_LANE_ID)){throw 'Source lane mismatch'}
  $assigned=@($manifest.Assignments|Where-Object LaneId -ceq $env:CENM_MULTI_LANE_ID)
 }else{$assigned=@($manifest.Assignments|Where-Object Browser -eq $env:CENM_MULTI_BROWSER_KIND)}
 $actual=@($Audit.QueueParts|ForEach-Object {[int]$_.Index}|Sort-Object)
 $sessionHostOnly=($manifest.Version -eq 2 -and $Audit.SessionHost -and $env:CENM_MULTI_PRIMARY -eq '1' -and -not $assigned.Count)
 if(-not $sessionHostOnly -and (-not $assigned.Count -or ($actual -join ',') -cne ((@($assigned|ForEach-Object {[int]$_.Index}|Sort-Object)) -join ','))){throw 'Worker queue does not match assigned browser scope'}
 foreach($part in $Audit.QueueParts){$expected=@($assigned|Where-Object {[int]$_.Index -eq [int]$part.Index});if($expected.Count -ne 1){throw 'Duplicate assignment index'};foreach($field in @('FirstYear','LastYear','FirstMonth','LastMonth','ReportPath')){if([string]$part.$field -cne [string]$expected[0].$field){throw 'Worker scope fields do not match the coordinator assignment'}}}
 $months=@{}
 foreach($part in $manifest.Assignments){
  for($m=12*[int]$part.FirstYear+[int]$part.FirstMonth-1;$m -le 12*[int]$part.LastYear+[int]$part.LastMonth-1;$m++){
   if($months.ContainsKey($m)){throw 'Overlapping month assignments are not allowed'};$months[$m]=$true
  }
 }
 return $manifest
}
function Get-CenmMultiOwnedMonths {
 param($Parts)
 @(foreach($part in $Parts){for($m=12*[int]$part.FirstYear+[int]$part.FirstMonth-1;$m -le 12*[int]$part.LastYear+[int]$part.LastMonth-1;$m++){$m}})|Sort-Object -Unique
}
function Initialize-CenmPrivateBrowserProfile {
 param([string]$Directory)
 $base=[IO.Path]::GetFullPath((Get-CenmAuditDataDirectory)).TrimEnd('\')+'\';$full=[IO.Path]::GetFullPath($Directory)
 if(-not $full.StartsWith($base,[StringComparison]::OrdinalIgnoreCase)){throw 'Browser profile is outside application data'}
 $folder=[IO.Directory]::CreateDirectory($full);$acl=$folder.GetAccessControl([Security.AccessControl.AccessControlSections]::Access);$acl.SetAccessRuleProtection($true,$false)
 foreach($sid in @([Security.Principal.WindowsIdentity]::GetCurrent().User,[Security.Principal.SecurityIdentifier]::new('S-1-5-18'),[Security.Principal.SecurityIdentifier]::new('S-1-5-32-544'))){$acl.SetAccessRule([Security.AccessControl.FileSystemAccessRule]::new($sid,[Security.AccessControl.FileSystemRights]::FullControl,[Security.AccessControl.InheritanceFlags]'ContainerInherit,ObjectInherit',[Security.AccessControl.PropagationFlags]::None,[Security.AccessControl.AccessControlType]::Allow))}
 $folder.SetAccessControl($acl)
}
function Get-CenmFirefoxOptions {
 param([string]$Binary,[string]$ProfilePath,[bool]$Headless)
 Initialize-CenmPrivateBrowserProfile -Directory $ProfilePath
 $arguments=@('-profile',$ProfilePath,'-width','1280','-height','900');if($Headless){$arguments+='-headless'}
 @{binary=$Binary;args=$arguments;prefs=@{'security.enterprise_roots.enabled'=$true;'network.proxy.type'=1;'network.proxy.http'='127.0.0.1';'network.proxy.http_port'=$script:CenmOriginTunnel.Port;'network.proxy.ssl'='127.0.0.1';'network.proxy.ssl_port'=$script:CenmOriginTunnel.Port;'network.proxy.no_proxies_on'='localhost,127.0.0.1,::1';'browser.shell.checkDefaultBrowser'=$false;'network.lna.blocking'=$false;'network.lna.enabled'=$false;'dom.security.https_first'=$false}}
}
function Get-CenmMultiSource {
 $deadline=[datetime]::UtcNow.AddSeconds(90)
 do{
  Assert-CenmNotCancelled
  $state=Read-CenmStatusSnapshot $env:CENM_MULTI_SOURCE
  if($state -and $state.Account -ceq $accountKey -and $state.Port -gt 0 -and $state.Port -le 65535 -and $state.Session -match '^[a-zA-Z0-9_-]{1,128}$'){
   try{$sourceProcess=Get-Process -Id ([int]$state.WorkerPid) -ErrorAction Stop;if($sourceProcess.StartTime.ToUniversalTime().Ticks -eq [long]$state.WorkerTicks){return $state}}catch{}
  }
  Start-Sleep -Milliseconds 250
 }while([datetime]::UtcNow -lt $deadline)
 throw 'CENM_RELOGIN_REQUIRED: Phiên Chrome chính chưa sẵn sàng; giữ nguyên tiến độ.'
}
function Get-CenmMultiBrowserConfiguration {
 param([string]$ChromePath,[string]$ChromeDriver,[ValidateSet("Chrome","Brave","Edge","Firefox","Opera")][string]$StandaloneKind)
 $kind=if($StandaloneKind){$StandaloneKind}else{$env:CENM_MULTI_BROWSER_KIND}
 if($kind -eq 'Chrome' -and (-not $env:CENM_MULTI_LANE_ID -or $env:CENM_MULTI_PRIMARY -eq '1')){
  $addresses=@(Resolve-DnsName hcm.cenm.vn -Type A -ErrorAction Stop|Where-Object IPAddress|ForEach-Object IPAddress)
  $address=$addresses[0];$binary=$ChromePath;$driver=$ChromeDriver;$name='chrome';$key='goog:chromeOptions'
 }else{
  if($StandaloneKind -or $env:CENM_MULTI_PRIMARY -eq '1'){$address=@(Resolve-DnsName hcm.cenm.vn -Type A -ErrorAction Stop|Where-Object IPAddress|ForEach-Object IPAddress)[0]}else{$source=Get-CenmMultiSource;$address=[string]$source.Address}
  if($kind -eq 'Chrome'){$binary=$ChromePath;$driver=$ChromeDriver;$name='chrome';$key='goog:chromeOptions'}
  elseif($kind -eq 'Brave'){
   $binary=Join-Path $env:LOCALAPPDATA 'BraveSoftware/Brave-Browser/Application/brave.exe';$name='chrome';$key='goog:chromeOptions'
   $major=(Get-Item -LiteralPath $binary -ErrorAction Stop).VersionInfo.ProductMajorPart
   $driver=Get-ChildItem (Join-Path (Get-CenmAuditDataDirectory) 'drivers') -Filter chromedriver.exe -Recurse -File|Where-Object {$_.FullName -match ('[\\/]drivers[\\/]'+$major+'\.')}|Sort-Object LastWriteTime -Descending|Select-Object -First 1 -ExpandProperty FullName
   if(-not $driver){throw 'Chưa có ChromeDriver phù hợp với Brave; chưa gửi lệnh ký.'}
  }elseif($kind -eq 'Edge'){
   $binary='C:\Program Files (x86)\Microsoft\Edge\Application\msedge.exe';$name='MicrosoftEdge';$key='ms:edgeOptions'
   $version=(Get-Item -LiteralPath $binary -ErrorAction Stop).VersionInfo.ProductVersion
   $driver=Join-Path (Get-CenmAuditDataDirectory) "drivers/edge-$version/msedgedriver.exe"
   if(-not (Test-Path -LiteralPath $driver)){throw 'Chưa có EdgeDriver đúng phiên bản Edge; chưa gửi lệnh ký.'}
  }elseif($kind -eq 'Firefox'){
   $binary=Join-Path (Get-CenmAuditDataDirectory) 'browsers/firefox/core/firefox.exe';$driver=Join-Path (Get-CenmAuditDataDirectory) 'browsers/geckodriver/geckodriver.exe';$name='firefox';$key='moz:firefoxOptions'
   if(-not (Test-Path -LiteralPath $binary) -or -not (Test-Path -LiteralPath $driver)){throw 'Chưa có Firefox/GeckoDriver đã kiểm tra trong thư mục ứng dụng.'}
   if(-not ('CenmOriginTunnel' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'CenmOriginTunnel.cs')}
   $script:CenmOriginTunnel=[CenmOriginTunnel]::new($address)
  }elseif($kind -eq 'Opera'){
   $data=Get-CenmAuditDataDirectory;$operaConfig=[IO.File]::ReadAllText((Join-Path $data 'opera-driver.json'),[Text.Encoding]::UTF8)|ConvertFrom-Json
   $binary=Join-Path $data $operaConfig.BrowserRelativePath;$driver=Join-Path $data $operaConfig.DriverRelativePath;$name='chrome';$key='goog:chromeOptions'
   if(-not (Test-Path $binary) -or -not (Test-Path $driver) -or (Get-Item $binary).VersionInfo.ProductVersion -cne $operaConfig.ProductVersion){throw 'Opera/OperaDriver đã thay đổi hoặc chưa được kiểm tra; chưa gửi lệnh ký.'}
  }else{throw ('Trình duyệt '+$kind+' chưa có cấu hình driver đã kiểm tra; chưa gửi lệnh ký.')}
 }
 $parsed=$null;if(-not [Net.IPAddress]::TryParse($address,[ref]$parsed) -or $parsed.AddressFamily -ne [Net.Sockets.AddressFamily]::InterNetwork){throw 'Invalid pinned CENM server'}
 @{Kind=$kind;Binary=$binary;Driver=$driver;BrowserName=$name;OptionsKey=$key;Address=$address}
}
function Publish-CenmMultiSource {
 param([string]$SessionId)
 if(-not $script:CenmMultiRun){return}
 $owner=Get-Process -Id $PID
 $value=@{State='ready';Message='Live signing source';Account=$accountKey;Port=$port;Session=$SessionId;WorkerPid=$PID;WorkerTicks=$owner.StartTime.ToUniversalTime().Ticks;Address=$script:CenmMultiBrowser.Address;Browser=$env:CENM_MULTI_BROWSER_KIND}
 if(-not $env:CENM_MULTI_LANE_ID -or $env:CENM_MULTI_PRIMARY -eq '1'){Write-CenmStatusSnapshot -Path $env:CENM_MULTI_SOURCE -Json ($value|ConvertTo-Json -Compress)}
 if($env:CENM_LANE_SOURCE){Write-CenmStatusSnapshot -Path $env:CENM_LANE_SOURCE -Json ($value|ConvertTo-Json -Compress)}
 Write-CenmLog 'MULTI_BROWSER_SOURCE_READY' @{Browser=$env:CENM_MULTI_BROWSER_KIND;Lane=$env:CENM_MULTI_LANE_ID;Address=$script:CenmMultiBrowser.Address}
}

function Open-CenmSharedBrowserSession {
 param([string]$SessionId)
 try{
 $source=Get-CenmMultiSource
 $mainPort=[int]$source.Port;$root=$PSScriptRoot
  # Capture only the active CENM page and origin cookies, in memory. Never log authentication material.
  function Source-Read($Method,$Path,$Body=$null){
   if($source.Browser -eq 'Edge'){$Path=$Path.Replace('/goog/cdp/execute','/ms/cdp/execute')}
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
  $sourceId=if($source.Browser -eq 'Firefox'){$source.Session}else{(Source-Read GET '/sessions')[0].id}
  $deadline=[datetime]::UtcNow.AddSeconds(60)
  do{
   try{$identity=Source-Read POST "/session/$sourceId/execute/sync" @{script="const r=typeof form_F_GOC==='function'?form_F_GOC():null,p=document.getElementById('popup_kyso');return {ready:!!r?.form_nsd&&!(p&&p.getClientRects().length),account:window.b_nsd||'',agent:navigator.userAgent,html:document.documentElement.outerHTML,scripts:[...document.scripts].map(s=>s.src).filter(Boolean),context:r?{form_nsd:r.form_nsd,tm:r.tm,nuoc:r.nuoc,form_br:r.form_br,modal:r.modal,damo:'pcchs_hs',guiF:'',form_chay:0}:null};";args=@()};if($identity.ready){break}}catch{}
   Start-Sleep -Milliseconds 200
  }while([datetime]::UtcNow -lt $deadline)
  if(-not $identity.ready -or -not $identity.account.Trim().Equals($AuditCredential.UserName.Trim(),[StringComparison]::OrdinalIgnoreCase)){throw 'Active source account was not ready for session capture'}
  $cookies=@(Source-Read GET "/session/$sourceId/cookie")
  $tree=if($source.Browser -ne 'Firefox'){Source-Read POST "/session/$sourceId/goog/cdp/execute" @{cmd='Page.getFrameTree';params=@{}}}
  $resources=@{}
  foreach($url in $identity.scripts){$uri=[uri]$url;$blob=$url.StartsWith('blob:https://hcm.cenm.vn/');if(-not $blob -and ($uri.Scheme -ne 'https' -or $uri.Host -ne 'hcm.cenm.vn')){continue};try{
   if($blob -or $source.Browser -eq 'Firefox'){$resources[$url]=Source-Read POST "/session/$sourceId/execute/sync" @{script='return fetch(arguments[0],{credentials:"same-origin"}).then(r=>{if(!r.ok)throw Error("Script unavailable");return r.text();});';args=@($url)}}
   else{$resource=Source-Read POST "/session/$sourceId/goog/cdp/execute" @{cmd='Page.getResourceContent';params=@{frameId=$tree.frameTree.frame.id;url=$url}};$resources[$url]=if($resource.base64Encoded){[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($resource.content))}else{$resource.content}}
  }catch{}}
  $metadata=if($source.Browser -ne 'Firefox'){Source-Read POST "/session/$sourceId/execute/sync" @{script='return navigator.userAgentData.getHighEntropyValues(["architecture","bitness","fullVersionList","model","platformVersion","wow64"]).then(x=>({...x,brands:navigator.userAgentData.brands,mobile:navigator.userAgentData.mobile,platform:navigator.userAgentData.platform}));';args=@()}}
  }finally{if($captureOwned){$captureLock.ReleaseMutex()};$captureLock.Dispose()}
  if($metadata -and $env:CENM_MULTI_BROWSER_KIND -ne 'Firefox'){$metadata|Add-Member -NotePropertyName fullVersion -NotePropertyValue (($metadata.fullVersionList|Where-Object brand -eq 'Chromium'|Select-Object -First 1).version) -Force;$null=Invoke-WebDriver POST "/session/$sessionId/goog/cdp/execute" @{cmd='Network.setUserAgentOverride';params=@{userAgent=$identity.agent;userAgentMetadata=$metadata}}}
  $null=Invoke-WebDriver POST "/session/$sessionId/url" @{url='https://hcm.cenm.vn/favicon.ico'}
  foreach($cookie in $cookies){if($cookie.domain.TrimStart('.') -notin @('hcm.cenm.vn','cenm.vn')){continue};$copy=@{name=$cookie.name;value=$cookie.value;path=$cookie.path;secure=[bool]$cookie.secure;httpOnly=[bool]$cookie.httpOnly};if($cookie.domain.StartsWith('.')){$copy.domain=$cookie.domain};if($cookie.expiry){$copy.expiry=[long]$cookie.expiry};if($cookie.sameSite -in @('None','Lax','Strict')){$copy.sameSite=$cookie.sameSite};$null=Invoke-WebDriver POST "/session/$sessionId/cookie" @{cookie=$copy}}
  $cookies=$null;$cookie=$null;$copy=$null
  if($env:CENM_MULTI_BROWSER_KIND -eq 'Opera'){
   $attached=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script="const root=Object.assign({},arguments[0]);root.name='menu';root.opener=null;root.pcchs_hs=window;root.window=root;root.document=document;root.location=location;root.parent=root;window.opener=root;window.name='pcchs_hs';return window.opener===root;";args=@($identity.context)}
   if(-not $attached){throw 'Opera root context unavailable'}
  }else{
   $rootHandle=Invoke-WebDriver GET "/session/$sessionId/window"
   $null=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script="window.name='menu';Object.assign(window,arguments[0]);window.pcchs_hs=window.open('/favicon.ico','pcchs_hs');return true;";args=@($identity.context)}
   $child=@((Invoke-WebDriver GET "/session/$sessionId/window/handles")|Where-Object {$_ -ne $rootHandle});if($child.Count -ne 1){throw 'Trial child did not open'}
   $null=Invoke-WebDriver POST "/session/$sessionId/window" @{handle=$child[0]}
  }
  $readerText=[IO.File]::ReadAllText((Join-Path $root 'CENMReader.ps1'))
  $restoreStart=$readerText.IndexOf("const snapshot=arguments[0],resources=arguments[1];")
  $restoreEnd=$readerText.IndexOf("'@",$restoreStart)
  $restore=$readerText.Substring($restoreStart,$restoreEnd-$restoreStart)
  $null=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script=$restore;args=@($identity.html,$resources)} -SkipAlertPreflight
  $deadline=[datetime]::UtcNow.AddSeconds(30);$interrupted=$false
  do{
   try{$notice=Invoke-WebDriver GET "/session/$sessionId/alert/text" -SkipAlertPreflight;if($notice -eq 'spcchs is not defined'){$null=Invoke-WebDriver POST "/session/$sessionId/alert/accept" @{} -SkipAlertPreflight;$interrupted=$true}else{throw 'Unexpected session bootstrap notice'}}catch{if($_.ErrorDetails.Message -notmatch 'no such alert'){throw}}
   $ready=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script="return document.readyState==='complete'&&typeof spcchs!=='undefined'&&typeof pcchs_hs_P_TAO==='function';";args=@()}
   if($ready){break};Start-Sleep -Milliseconds 200
  }while([datetime]::UtcNow -lt $deadline)
  if(-not $ready){throw 'Shared browser interface incomplete'}
  if($interrupted){$null=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script='pcchs_hs_P_TAO();return true;';args=@()}}
  $identity=$null;$resources=$null;$resource=$null
 Switch-CenmDossierWindow -SessionId $SessionId
 $same=Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{script='return String(window.b_nsd||"").trim().toLowerCase()===arguments[0];';args=@($AuditCredential.UserName.Trim().ToLowerInvariant())}
 if(-not $same){throw 'Shared browser account mismatch; signing blocked'}
 $null=Invoke-WebDriver POST "/session/$SessionId/execute/sync" @{script='window.name=arguments[0];if(window.opener){window.opener[window.name]=window;window.opener.damo=window.name;}return true;';args=@('sign_'+$env:CENM_MULTI_BROWSER_KIND+'_'+$PID)}
 Write-CenmLog 'MULTI_BROWSER_SESSION_READY' @{Browser=$env:CENM_MULTI_BROWSER_KIND;AccountMatched=$true;Address=$source.Address}
 }catch{
  if(Test-CenmCancelledRecord $_){throw}
  if((Get-CenmErrorText $_) -match 'account mismatch|account was not ready'){throw}
  Write-CenmLog 'MULTI_BROWSER_CAPTURE_RETRY' @{Browser=$env:CENM_MULTI_BROWSER_KIND;Error=(Get-CenmErrorText $_)}
  throw 'CENM_RELOGIN_REQUIRED: Chưa lấy được phiên Chrome chính; sẽ tự nhận lại phiên, không tự đăng nhập mới.'
 }
}

function Wait-CenmLanePause {
 if($script:CenmMultiRun -and $script:CenmMultiRun.Version -eq 2){
  $alive=$false;try{$controller=Get-Process -Id ([int]$script:CenmMultiRun.OwnerPid) -ErrorAction Stop;$alive=$controller.StartTime.ToUniversalTime().Ticks -eq [long]$script:CenmMultiRun.OwnerTicks}catch{}
  if(-not $alive){Write-CenmLog 'COORDINATOR_EXITED_AT_BOUNDARY' @{Lane=$env:CENM_MULTI_LANE_ID};throw (New-CenmCancellationError)}
 }
 if(-not $env:CENM_LANE_PAUSE_FILE -or -not [IO.File]::Exists($env:CENM_LANE_PAUSE_FILE)){return}
 Write-Host ('CENMAUDIT|PAUSED|'+$env:CENM_MULTI_LANE_ID)
 Write-CenmLog 'LANE_PAUSED' @{Lane=$env:CENM_MULTI_LANE_ID;Browser=$env:CENM_MULTI_BROWSER_KIND}
 while([IO.File]::Exists($env:CENM_LANE_PAUSE_FILE)){Assert-CenmNotCancelled;Start-Sleep -Milliseconds 250}
 Write-CenmLog 'LANE_RESUMED' @{Lane=$env:CENM_MULTI_LANE_ID}
}

function Start-CenmConfiguredReaderBrowser {
 $chromePath=@("$env:ProgramFiles\Google\Chrome\Application\chrome.exe","${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe","$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")|Where-Object {Test-Path -LiteralPath $_}|Select-Object -First 1
 if(-not $chromePath){throw 'Chrome source browser not installed'}
 $chromeDriver=Get-CenmChromeDriver -ChromeVersion (Get-Item $chromePath).VersionInfo.ProductVersion -BundledRoot (Join-Path $workspace '.cenm-driver') -CacheRoot (Join-Path (Get-CenmAuditDataDirectory) 'drivers')
 $configuration=Get-CenmMultiBrowserConfiguration -ChromePath $chromePath -ChromeDriver $chromeDriver
 $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$script:clonePort=$listener.LocalEndpoint.Port;$listener.Stop()
 $script:driver=Start-Process -FilePath $configuration.Driver -ArgumentList "--port=$script:clonePort" -WindowStyle Hidden -PassThru
 Write-Host ('CENMREADER|DRIVER|'+$script:driver.Id+'|'+$script:driver.StartTime.ToUniversalTime().Ticks)
 $ready=$false;for($n=0;$n -lt 40;$n++){Assert-ReaderActive;try{$null=Reader-Api $script:clonePort GET '/status';$ready=$true;break}catch{Start-Sleep -Milliseconds 200}}
 if(-not $ready){throw 'Configured reader driver did not start'}
 $arguments=@('--no-first-run','--disable-popup-blocking','--disable-background-timer-throttling','--disable-renderer-backgrounding','--disable-backgrounding-occluded-windows','--window-size=1280,900',('--user-data-dir='+$profile),('--host-resolver-rules=MAP hcm.cenm.vn '+$configuration.Address))
 Initialize-CenmPrivateBrowserProfile -Directory $profile
 if($env:CENM_BROWSER_HEADLESS -eq '1'){$arguments+='--headless=new'}else{$arguments+='--start-minimized'}
 $caps=@{browserName=$configuration.BrowserName;unhandledPromptBehavior='ignore'};$caps[$configuration.OptionsKey]=@{binary=$configuration.Binary;args=$arguments}
 if($configuration.Kind -eq 'Opera'){$caps[$configuration.OptionsKey].w3c=$true}
 if($configuration.Kind -eq 'Firefox'){$caps[$configuration.OptionsKey]=Get-CenmFirefoxOptions -Binary $configuration.Binary -ProfilePath $profile -Headless ($env:CENM_BROWSER_HEADLESS -eq '1')}
 $created=Reader-Api $script:clonePort POST '/session' @{capabilities=@{alwaysMatch=$caps}};$script:session=$created.sessionId
 $browserPid=$created.capabilities.'goog:processID';if(-not $browserPid){$browserPid=$created.capabilities.'ms:processID'}
 if(-not $browserPid){$browserPid=$created.capabilities.'opera:processID'}
 if(-not $browserPid){$browserPid=$created.capabilities.'moz:processID'}
 if(-not $browserPid){$browserPid=(Get-CimInstance Win32_Process|Where-Object {$_.ParentProcessId -eq $script:driver.Id -and $_.CommandLine -like ('*'+$profile+'*') -and $_.CommandLine -notlike '*--type=*'}|Select-Object -First 1).ProcessId}
 if(-not $browserPid){throw 'Configured reader process identity unavailable'}
 $instance=Get-Process -Id $browserPid;$script:chromeIdentity=@{Id=$instance.Id;Ticks=$instance.StartTime.ToUniversalTime().Ticks}
 Write-Host ('CENMREADER|BROWSER|'+$instance.Id+'|'+$script:chromeIdentity.Ticks)
 $null=[CenmChromeWindows]::SetOwnedVisible($instance.Id,$script:chromeIdentity.Ticks,$false,$false)
 $null=Reader-Api $script:clonePort POST "/session/$script:session/timeouts" @{pageLoad=45000;script=30000;implicit=0}
 Open-CenmSharedBrowserSession -SessionId $script:session
 $null=[CenmChromeWindows]::SetOwnedVisible($instance.Id,$script:chromeIdentity.Ticks,$false,$false)
}
