$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($name in @('cenm_runtime.ps1','cenm_batch.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $name)}
$test=Join-Path $PSScriptRoot ('results/scan-crash-'+[guid]::NewGuid().ToString('N'));$env:CENM_DATA_DIR=$test;Initialize-CenmRuntime
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$portNumber=$listener.LocalEndpoint.Port;$listener.Stop()
$driver=Get-ChildItem (Join-Path $root '.cenm-driver') -Recurse -Filter chromedriver.exe|Select-Object -First 1
$ownedDriver=Start-Process $driver.FullName -ArgumentList "--port=$portNumber" -WindowStyle Hidden -PassThru
$script:activeSession=$null;$script:created=0;$script:restored=@()
function Invoke-WebDriver {
 param($Method,$Path,$Body=$null)
 if($script:activeSession -and $Path -match '^/session/[^/]+'){$Path=$Path -replace '^/session/[^/]+',('/session/'+$script:activeSession)}
 $request=@{Uri="http://127.0.0.1:$portNumber$Path";Method=$Method;TimeoutSec=10}
 if($null -ne $Body){$request.ContentType='application/json; charset=utf-8';$request.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 15 -Compress))}
 (Invoke-RestMethod @request).value
}
function New-CenmOwnedChrome {
 $script:activeSession=$null
 $session=Invoke-WebDriver POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';'goog:chromeOptions'=@{args=@('--headless=new','--no-first-run',('--user-data-dir='+(Join-Path $test ('browser-'+[guid]::NewGuid().ToString('N')))))}}}}
 $script:activeSession=$session.sessionId;$script:created++
}
function Close-CenmOwnedChrome {if($script:activeSession){try{$null=Invoke-WebDriver DELETE ('/session/'+$script:activeSession)}catch{};$script:activeSession=$null}}
function Open-CenmAuthenticatedPage {param($SessionId) $null=Invoke-WebDriver POST "/session/$SessionId/url" @{url='data:text/html,<title>fixture ready</title><body>offline recovery</body>'}}
function Set-CenmClientStatus {}
function Set-CenmDateRange {param($NgayBatDau,$NgayKetThuc) $script:restored+=@($NgayBatDau,$NgayKetThuc)}
function Set-CenmAllUsers {}
function Click-CenmNotarizationTab {}
function Set-CenmListPage {param($Page) $script:restored+=@("page:$Page")}
function Select-CenmDossierRow {param($RowId) $script:restored+=@("row:$RowId")}
try{
 for($i=0;$i -lt 30;$i++){try{$null=Invoke-WebDriver GET '/status';break}catch{Start-Sleep -Milliseconds 200}}
 New-CenmOwnedChrome;$original=$script:activeSession;Open-CenmAuthenticatedPage $original
 $script:CenmResumeBox=@{Path='fixture';NgayBatDau='01/01/2021';NgayKetThuc='02/01/2021'}
 $script:CenmResumeRow=@{Id='20210102001';Page=2;DateFrom='02/01/2021';DateTo='02/01/2021'}
 try{$null=Invoke-WebDriver POST "/session/$original/url" @{url='chrome://crash'}}catch{}
 $result=Invoke-CenmReadWithRecovery -SessionId $original -Number fixture -Operation {Invoke-WebDriver GET "/session/$original/title"}
 if($result -ne 'fixture ready' -or $script:created -ne 2 -or $script:activeSession -eq $original){throw 'Real crashed renderer was not replaced and retried'}
 if(($script:restored -join ',') -ne '02/01/2021,02/01/2021,page:2,row:20210102001'){throw 'Recovery lost date/page/dossier position'}
 'PASS: actual Chrome renderer crashed, broken session replaced, original caller routed to new session, exact date/page/row restored; no CENM login, PDF or upload.'
}finally{Close-CenmOwnedChrome;if(-not $ownedDriver.HasExited){Stop-Process -Id $ownedDriver.Id}}
