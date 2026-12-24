param([Parameter(Mandatory)][ValidateRange(1,65535)][int]$SourceDriverPort,[Parameter(Mandatory)][ValidateRange(1,12)][int]$Lane)
$ErrorActionPreference='Stop';$ProgressPreference='SilentlyContinue'
[Console]::OutputEncoding=[Text.UTF8Encoding]::new($false);$OutputEncoding=[Console]::OutputEncoding
$workspace=$PSScriptRoot
foreach($name in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_audit.ps1','cenm_prefetch.ps1','cenm_windows.ps1')){. (Join-Path $workspace $name)}
if(-not (Get-CenmPrefetchEnabled)){throw 'Reader must be started by Audit with an account and run scope.'}
$readerRoot=Join-Path $env:CENM_PREFETCH_ROOT ('reader-'+$Lane+'-'+[guid]::NewGuid().ToString('N'))
$env:CENM_DATA_DIR=$readerRoot;$env:CENM_RUN_LOG=$null;$env:CENM_LOG_DIR=$null
Initialize-CenmRuntime
$Audit=@{SignOnly=$true};$driver=$null;$session=$null;$clonePort=0;$startupLock=$null;$startupOwned=$false;$chromeIdentity=$null
$profile=Join-Path $readerRoot 'browser';$phase='capture';$read=0;$signed=0;$empty=0;$pending=0;$lastCursor='';$lastPage=0;$visited=@{};$pageLists=@{};$pageChanges=0
$previous=Read-CenmStatusSnapshot -Path (Join-Path $env:CENM_PREFETCH_ROOT ('reader-'+$Lane+'.json'))
if($previous -and $previous.Run -ceq $env:CENM_PREFETCH_RUN -and $previous.Account -ceq $env:CENM_ACCOUNT_KEY){$read=[int]$previous.Read;$signed=[int]$previous.Signed;$empty=[int]$previous.Empty;$pending=[int]$previous.Pending}
function Invoke-CenmAuditTokenSign {throw 'Read-ahead workers are not permitted to sign.'}
function Get-CenmAuditAttachmentControl {throw 'Read-ahead workers are not permitted to prepare or select attachments.'}
function Assert-ReaderActive {
    $reason=if(Test-CenmCancelRequested){'user-cancel'}elseif($env:CENM_READER_STOP -and [IO.File]::Exists($env:CENM_READER_STOP)){'source-replaced'}elseif([IO.File]::Exists((Join-Path $env:CENM_PREFETCH_ROOT 'readers.stop'))){'primary-finished'}
    if(-not $reason -and $env:CENM_PRIMARY_PID){$owner=Get-Process -Id ([int]$env:CENM_PRIMARY_PID) -ErrorAction SilentlyContinue;if(-not $owner -or $owner.HasExited){$reason='primary-exited'}}
    if($reason){Write-CenmLog 'READER_STOP_REQUESTED' @{Reason=$reason;Lane=$Lane};throw (New-CenmCancellationError)}
}
function Reader-Api {
    param([int]$Port,[string]$Method,[string]$Path,$Body=$null)
    $timeout=30;if($Path -eq '/session' -and $Method -eq 'POST'){$timeout=120}elseif($Method -eq 'DELETE'){$timeout=5}
    $request=@{Uri="http://127.0.0.1:$Port$Path";Method=$Method;TimeoutSec=$timeout}
    if($null -ne $Body){$request.ContentType='application/json; charset=utf-8';$request.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 25 -Compress))}
    $response=Invoke-WebRequest -UseBasicParsing @request
    try{$decoder=[IO.StreamReader]::new($response.RawContentStream,[Text.Encoding]::UTF8);try{return ($decoder.ReadToEnd()|ConvertFrom-Json).value}finally{$decoder.Dispose()}}finally{$response.RawContentStream.Dispose()}
}
function Invoke-WebDriver {
    param($Method,$Path,$Body=$null,[switch]$SkipAlertPreflight)
    Assert-ReaderActive
    if($env:CENM_MULTI_BROWSER_KIND -eq 'Edge'){$Path=$Path.Replace('/goog/cdp/execute','/ms/cdp/execute')}
    if($env:CENM_MULTI_BROWSER_KIND -eq 'Firefox' -and $Method -eq 'POST' -and $Path -like '*/execute/sync' -and $Body.script){$code=$Body.script;$values=@($Body.args);$Body=@{script='const w=window.wrappedJSObject||window;return w.Function(arguments[0]).apply(w,arguments[1]);';args=@($code,$values)}}
    if($Body -and $Body.args -and @($Body.args|Where-Object {$_ -is [string] -and $_ -in @('PrepareToken','VerifyTokenMark')}).Count){throw 'A reader cannot prepare a signature.'}
    if($Method -eq 'POST' -and $Path -match '/element/([^/]+)/click$'){
        $element=$Matches[1]
        $allowed=Reader-Api $clonePort POST "/session/$session/execute/sync" @{script="const e=arguments[0];return !!e&&e.matches('#ctl00_ContentPlaceHolder1_GR_lke [cot=so_hs]');";args=@(@{'element-6066-11e4-a52e-4f735466cecf'=$element})}
        if(-not $allowed){throw 'A reader can click only a dossier selection cell.'}
    }
    return Reader-Api $clonePort $Method $Path $Body
}
function Reader-State([string]$Text){Write-Host ('CENMREADER|STATE|'+$Text)}
function Reader-Meter($Page,$Total,[int]$Percent){Write-Host ("CENMREADER|METER|$Page|$Total|$read|$signed|$empty|$pending|$Percent")}
function Set-ReaderPage([int]$Page){
    $before=Get-CenmListPage -SessionId $session -AllowEmpty
    if($before.page -eq $Page){return $before}
    $script:pageChanges++
    $null=Invoke-WebDriver POST "/session/$session/execute/sync" @{script="const e=document.getElementById('ctl00_ContentPlaceHolder1_GR_lke_slide_an');if(!e)throw Error('Missing pagination');e.value=String(arguments[0]);e.dispatchEvent(new Event('change',{bubbles:true}));return true;";args=@($Page)}
    Wait-CenmPageIdle -SessionId $session
    $after=Get-CenmListPage -SessionId $session -AllowEmpty
    if($after.page -ne $Page -or ($before.rows.Count -and ($before.rows.id -join ',') -eq ($after.rows.id -join ','))){throw 'Reader could not verify requested list page.'}
    return $after
}
function Write-ReaderCheckpoint([string]$State,[string]$Message){
    $record=@{State=$State;Message=$Message;Run=$env:CENM_PREFETCH_RUN;Account=$env:CENM_ACCOUNT_KEY;Lane=$Lane;Read=$read;Signed=$signed;Empty=$empty;Pending=$pending;Page=$lastPage;PageChanges=$pageChanges;Utc=[datetime]::UtcNow.ToString('o');SigningAuthorized=$false}
    Write-CenmStatusSnapshot -Path (Join-Path $env:CENM_PREFETCH_ROOT ('reader-'+$Lane+'.json')) -Json ($record|ConvertTo-Json -Compress)
}
try {
 if($env:CENM_READER_CONFIGURED -eq '1'){
    . (Join-Path $workspace 'cenm_multibrowser.ps1')
    $accountKey=$env:CENM_ACCOUNT_KEY
    $AuditCredential=[pscredential]::new($env:CENM_READER_ACCOUNT,[Security.SecureString]::new())
    Start-CenmConfiguredReaderBrowser
    [IO.File]::WriteAllText((Join-Path $env:CENM_PREFETCH_ROOT ('captured-'+$Lane)),'')
 }else{
    Reader-State 'Đang nhận phiên Audit…'
    $sourceId=$env:CENM_SOURCE_SESSION
    if($sourceId -notmatch '^[a-zA-Z0-9_-]{1,128}$'){throw 'Invalid source session.'}
    $captureDeadline=[datetime]::UtcNow.AddSeconds(60)
    do {
        Assert-ReaderActive
        $identity=Reader-Api $SourceDriverPort POST "/session/$sourceId/execute/sync" @{script=@'
const root=typeof form_F_GOC==='function'?form_F_GOC():null,p=document.getElementById('popup_kyso');
return {ready:location.origin==='https://hcm.cenm.vn'&&location.pathname==='/App_form/pcchs/pcchs_hs.aspx'&&!!root?.form_nsd&&!!document.getElementById('ctl00_ContentPlaceHolder1_GR_lke')&&!document.querySelector('input[type=password]')&&!(p&&p.getClientRects().length),account:window.b_nsd||'',agent:navigator.userAgent,html:document.documentElement.outerHTML,scripts:[...document.scripts].map(s=>s.src).filter(Boolean),context:root?{form_nsd:root.form_nsd,tm:root.tm,nuoc:root.nuoc,form_br:root.form_br,modal:root.modal,damo:'pcchs_hs',guiF:'',form_chay:0}:null};
'@;args=@()}
        if($identity.ready){break}
        Start-Sleep -Milliseconds 250
    }while([datetime]::UtcNow -lt $captureDeadline)
    if(-not $identity.ready){throw 'Audit source is not ready.'}
    $sha=[Security.Cryptography.SHA256]::Create()
    try{$key=[BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($identity.account.Trim().ToLowerInvariant()))).Replace('-','').Substring(0,32)}finally{$sha.Dispose()}
    if($key -cne $env:CENM_ACCOUNT_KEY){throw 'Reader account differs from Audit.'}
    $cookies=@(Reader-Api $SourceDriverPort GET "/session/$sourceId/cookie")
    $tree=Reader-Api $SourceDriverPort POST "/session/$sourceId/goog/cdp/execute" @{cmd='Page.getFrameTree';params=@{}}
    $resources=@{}
    foreach($url in $identity.scripts){
        Assert-ReaderActive;$uri=[Uri]$url
        if($uri.Scheme -ne 'https' -or $uri.Authority -ne 'hcm.cenm.vn'){continue}
        try{
            $resource=Reader-Api $SourceDriverPort POST "/session/$sourceId/goog/cdp/execute" @{cmd='Page.getResourceContent';params=@{frameId=$tree.frameTree.frame.id;url=$url}}
            $content=if($resource.base64Encoded){[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($resource.content))}else{$resource.content}
            if($content -and $content.Length -le 2097152){$resources[$url]=$content}
        }catch{Write-CenmLog 'READER_RESOURCE_CACHE_MISS' @{Path=$uri.AbsolutePath}}finally{$content=$null;$resource=$null}
    }
    [IO.File]::WriteAllText((Join-Path $env:CENM_PREFETCH_ROOT ('captured-'+$Lane)),'')
    $phase='open-browser';Reader-State 'Đang mở Chrome đọc trước…'
    $startupLock=[Threading.Mutex]::new($false,'Local\CENMAudit-ReaderStartup')
    $deadline=[datetime]::UtcNow.AddSeconds(180)
    while(-not $startupOwned){Assert-ReaderActive;if([datetime]::UtcNow -ge $deadline){throw 'Reader startup queue timeout.'};try{$startupOwned=$startupLock.WaitOne(250)}catch [Threading.AbandonedMutexException]{$startupOwned=$true}}
    $chrome=@("$env:ProgramFiles\Google\Chrome\Application\chrome.exe","${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe","$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe")|Where-Object {Test-Path -LiteralPath $_}|Select-Object -First 1
    if(-not $chrome){throw 'Chrome not installed.'}
    $driverPath=Get-CenmChromeDriver -ChromeVersion (Get-Item -LiteralPath $chrome).VersionInfo.ProductVersion -BundledRoot (Join-Path $workspace '.cenm-driver') -CacheRoot (Join-Path $env:CENM_AUDIT_DATA_DIR 'drivers')
    $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$clonePort=$listener.LocalEndpoint.Port;$listener.Stop()
    $driver=Start-Process -FilePath $driverPath -ArgumentList "--port=$clonePort" -WindowStyle Hidden -PassThru
    Write-Host ('CENMREADER|DRIVER|'+$driver.Id+'|'+$driver.StartTime.ToUniversalTime().Ticks)
    $ready=$false
    for($i=0;$i -lt 40;$i++){Assert-ReaderActive;try{$null=Reader-Api $clonePort GET '/status';$ready=$true;break}catch{Start-Sleep -Milliseconds 200}}
    if(-not $ready){throw 'Reader driver did not start.'}
    $created=Reader-Api $clonePort POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';unhandledPromptBehavior='ignore';'goog:chromeOptions'=@{binary=$chrome;args=@('--headless=new','--window-size=1280,900','--no-first-run','--no-default-browser-check','--disable-background-networking','--disable-sync','--disable-background-timer-throttling','--disable-renderer-backgrounding','--disable-backgrounding-occluded-windows',"--user-agent=$($identity.agent)","--user-data-dir=$profile")}}}}
    $session=$created.sessionId
    if($created.capabilities.'goog:processID'){$cp=Get-Process -Id $created.capabilities.'goog:processID';$chromeIdentity=@{Id=$cp.Id;Ticks=$cp.StartTime.ToUniversalTime().Ticks};Write-Host ('CENMREADER|BROWSER|'+$cp.Id+'|'+$chromeIdentity.Ticks);$null=[CenmChromeWindows]::SetOwnedVisible($cp.Id,$chromeIdentity.Ticks,$false,$false)}
    $null=Reader-Api $clonePort POST "/session/$session/timeouts" @{pageLoad=45000;script=30000;implicit=0}
    $null=Reader-Api $clonePort POST "/session/$session/url" @{url='https://hcm.cenm.vn/favicon.ico'}
    foreach($cookie in $cookies){
        if($cookie.domain.TrimStart('.') -notin @('hcm.cenm.vn','cenm.vn')){continue}
        $copy=@{name=$cookie.name;value=$cookie.value;path=$cookie.path;domain=$cookie.domain;secure=[bool]$cookie.secure;httpOnly=[bool]$cookie.httpOnly}
        if($cookie.expiry){$copy.expiry=[long]$cookie.expiry};if($cookie.sameSite -in @('None','Lax','Strict')){$copy.sameSite=$cookie.sameSite}
        $null=Reader-Api $clonePort POST "/session/$session/cookie" @{cookie=$copy}
    }
    $cookies=$null;$copy=$null;$cookie=$null
    $rootHandle=Reader-Api $clonePort GET "/session/$session/window"
    $null=Reader-Api $clonePort POST "/session/$session/execute/sync" @{script="window.name='menu';Object.assign(window,arguments[0]);window.pcchs_hs=window.open('/favicon.ico','pcchs_hs');return true;";args=@($identity.context)}
    $handles=@(Reader-Api $clonePort GET "/session/$session/window/handles");$child=@($handles|Where-Object {$_ -ne $rootHandle})
    if($child.Count -ne 1){throw 'Reader child window did not open.'}
    $null=Reader-Api $clonePort POST "/session/$session/window" @{handle=$child[0]}
    $phase='load-interface'
    $restore=@'
const snapshot=arguments[0],resources=arguments[1];
const doc=new DOMParser().parseFromString(snapshot,'text/html');
const base=doc.createElement('base');base.href='https://hcm.cenm.vn/App_form/pcchs/';doc.head.prepend(base);
for(const s of doc.scripts){if(!s.hasAttribute('src'))continue;const url=new URL(s.getAttribute('src'),base.href).href;if(Object.prototype.hasOwnProperty.call(resources,url))s.setAttribute('src',URL.createObjectURL(new Blob([resources[url]],{type:'application/javascript'})));}
history.replaceState(null,'','/App_form/pcchs/pcchs_hs.aspx');document.open();document.write('<!doctype html>'+doc.documentElement.outerHTML);document.close();return true;
'@
    $interfaceReady=$false
    for($restoreAttempt=0;$restoreAttempt -lt 2;$restoreAttempt++){
        Assert-ReaderActive
        $null=Reader-Api $clonePort POST "/session/$session/execute/sync" @{script=$restore;args=@($identity.html,$resources)}
        $deadline=[datetime]::UtcNow.AddSeconds(45);$interrupted=$false
        do{
            Assert-ReaderActive
            try{$notice=Reader-Api $clonePort GET "/session/$session/alert/text";if($notice -eq 'spcchs is not defined'){$null=Reader-Api $clonePort POST "/session/$session/alert/accept" @{};$interrupted=$true}else{throw 'Reader encountered an unexpected notice.'}}catch{if($_.ErrorDetails.Message -notmatch 'no such alert'){throw}}
            $interfaceReady=Reader-Api $clonePort POST "/session/$session/execute/sync" @{script="return document.readyState==='complete'&&typeof spcchs!=='undefined'&&typeof spcchs.Fs_HS_LKE==='function'&&typeof pcchs_hs_P_TAO==='function';";args=@()}
            if($interfaceReady){break};Start-Sleep -Milliseconds 250
        }while([datetime]::UtcNow -lt $deadline)
        if($interfaceReady){break}
        $null=Reader-Api $clonePort POST "/session/$session/url" @{url='https://hcm.cenm.vn/favicon.ico'}
    }
    if(-not $interfaceReady){throw 'Reader interface incomplete.'}
    if($interrupted){$null=Invoke-WebDriver POST "/session/$session/execute/sync" @{script='pcchs_hs_P_TAO();return true;';args=@()}}
    $null=Invoke-WebDriver POST "/session/$session/execute/sync" @{script="window.name=arguments[0];if(window.opener){window.opener[window.name]=window;window.opener.damo=window.name;}return true;";args=@('reader_'+$PID)}
    $identity=$null;$resources=$null
    $startupLock.ReleaseMutex();$startupOwned=$false;$startupLock.Dispose();$startupLock=$null
 }
    Reader-State 'Đọc trước đã sẵn sàng';$phase='read-ahead';Write-ReaderCheckpoint running 'ready'
    while($true){
        Assert-ReaderActive
        if($env:CENM_LANE_PAUSE_FILE){Wait-CenmLanePause}
        $cursor=Read-CenmPrefetchCursor
        if(-not $cursor){Start-Sleep -Milliseconds 300;continue}
        $scope=$cursor.DateFrom+'|'+$cursor.DateTo
        if($scope -ne $lastCursor){
            $phase='set-scope'
            $null=ConvertTo-CenmDate $cursor.DateFrom;$null=ConvertTo-CenmDate $cursor.DateTo
            Set-CenmAllUsers -SessionId $session
            Set-CenmDateRange -SessionId $session -NgayBatDau $cursor.DateFrom -NgayKetThuc $cursor.DateTo
            $lastCursor=$scope;$lastPage=0;$visited=@{};$pageLists=@{}
            $phase='read-ahead'
        }
        $worked=$false
        foreach($page in @($cursor.Page,($cursor.Page+1))){
            if($page -gt $cursor.Total){continue}
            if($page -gt $cursor.Page -and 12-([int]$cursor.RowCount-@($cursor.DoneIds).Count) -le 0){continue}
            if($pageLists.ContainsKey([int]$page)){
                $jobs=@(Get-CenmReaderCandidates -Rows @($pageLists[[int]$page].rows) -Cursor $cursor -Page $page -Visited $visited -Scope $scope -Lane $Lane)
                if(-not $jobs.Count){continue}
            }
            $phase='change-page'
            if($lastPage -ne $page){$list=Set-ReaderPage $page;$lastPage=$page}else{$list=Get-CenmListPage -SessionId $session -AllowEmpty}
            $phase='read-ahead'
            $pageLists[[int]$page]=$list
            $jobs=@(Get-CenmReaderCandidates -Rows @($list.rows) -Cursor $cursor -Page $page -Visited $visited -Scope $scope -Lane $Lane)
            foreach($row in $jobs){
                Assert-ReaderActive;$live=Read-CenmPrefetchCursor
                if(-not $live -or ($live.DateFrom+'|'+$live.DateTo) -ne $scope -or $live.Page -gt $page){break}
                $allowed=@(Get-CenmReaderCandidates -Rows @($list.rows) -Cursor $live -Page $page -Visited $visited -Scope $scope -Lane $Lane)
                if([string]$row.id -notin @($allowed.id)){continue}
                $visitKey=$scope+'|'+$row.id
                if($visited.ContainsKey($visitKey)){continue}
                $existing=Read-CenmPrefetchObservation -Row $row -DateFrom $cursor.DateFrom -DateTo $cursor.DateTo
                if($existing){$visited[$visitKey]=$true;continue}
                $phase='read-dossier'
                $loaded=Select-CenmDossierRow -SessionId $session -RowId $row.id -ForceReload -UseObservedLoad
                Click-CenmNotarizationTab -SessionId $session -QuickIfActive -PageAlreadyIdle:([bool]$loaded)
                $attachments=Get-CenmAuditAttachments -SessionId $session -RowId $row.id
                if(-not $attachments -or -not $attachments.PSObject.Properties['files']){throw 'Reader received no verified attachment snapshot.'}
                $number=if($null -ne $attachments.number){[string]$attachments.number}else{Get-CenmSelectedCC -SessionId $session -RowId $row.id}
                $kind=Write-CenmPrefetchObservation -Row $row -Number $number -Files @($attachments.files) -DateFrom $cursor.DateFrom -DateTo $cursor.DateTo
                $phase='read-ahead'
                $visited[$visitKey]=$true;$read++;$worked=$true
                switch($kind){SIGNED{$signed++} EMPTY{$empty++} default{$pending++}}
                $readerCount=if($env:CENM_READER_COUNT){[int]$env:CENM_READER_COUNT}else{2}
                $mine=@($list.rows|Where-Object {(Get-CenmReaderLaneNumber -Id ([string]$_.id) -Count $readerCount) -eq $Lane})
                $known=@($mine|Where-Object {$visited.ContainsKey($scope+'|'+$_.id) -or $_.id -in @($live.DoneIds) -or $_.id -eq $live.CurrentId}).Count
                $fraction=if($mine.Count){$known/[double]$mine.Count}else{1.0}
                $percent=[int][math]::Floor((($page-1)+$fraction)*100/[math]::Max(1,$cursor.Total))
                Reader-Meter $page $cursor.Total $percent;Write-ReaderCheckpoint running $kind
            }
        }
        if(-not $worked){Start-Sleep -Milliseconds 400}
    }
}catch{
    if(Test-CenmCancelledRecord $_){Reader-State 'Đã dừng đọc trước';Write-ReaderCheckpoint stopped 'stopped'}
    else{
        $detail=((Get-CenmErrorText $_) -split '[\r\n]')[0] -replace '[A-Za-z0-9+/_=-]{20,}','[redacted]'
        if($detail -match '<html|<script'){$detail='Unexpected page response'}
        if($detail.Length -gt 180){$detail=$detail.Substring(0,180)}
        Write-CenmLog 'READER_FAILED' @{Stage=$phase;ErrorType=$_.Exception.GetType().Name;Error=$detail;Frame=($_.ScriptStackTrace -split '[\r\n]')[0]}
        Reader-State ('Đọc trước dừng ở bước '+$phase+'; Audit chính tự đọc tiếp.');Write-ReaderCheckpoint failed $phase;exit 2
    }
}finally{
    if($startupOwned){$startupLock.ReleaseMutex()};if($startupLock){$startupLock.Dispose()}
    if($session){try{$null=Reader-Api $clonePort DELETE "/session/$session"}catch{}}
    if($chromeIdentity){try{$p=Get-Process -Id $chromeIdentity.Id -ErrorAction Stop;if($p.StartTime.ToUniversalTime().Ticks -eq $chromeIdentity.Ticks){$p.Kill()}}catch{}}
    if($driver -and -not $driver.HasExited){try{$driver.Kill()}catch{}}
    if($script:CenmOriginTunnel){$script:CenmOriginTunnel.Dispose()}
    $identity=$null;$resources=$null;$cookies=$null;$content=$null;$copy=$null;$cookie=$null
    $allowed=[IO.Path]::GetFullPath($readerRoot).TrimEnd('\')+'\';$resolved=[IO.Path]::GetFullPath($profile)
    if($resolved.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase) -and [IO.Path]::GetFileName($resolved) -eq 'browser'){
        try{if([IO.Directory]::Exists($resolved)){Remove-Item -LiteralPath $resolved -Recurse -Force -ErrorAction Stop}}catch{Write-CenmLog 'READER_PROFILE_CLEANUP_PENDING' @{Pending=$true}}
    }
    Write-Host 'CENMREADER|CLOSED'
}
