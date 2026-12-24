$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'legacy/cenm/cenm_webdriver.ps1'),[ref]$null,[ref]$null)
$serviceCode=$ast.Find({param($n)$n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value.Contains('const serviceText')},$true).Value
$formCode=$ast.Find({param($n)$n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value.Contains('const password =')},$true).Value
$loginCode=$serviceCode+$formCode
if(-not $loginCode){throw 'Actual login JavaScript not found'}
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
$baseUrl="http://127.0.0.1:$port"
function Api($Method,$Path,$Body){
 $request=@{Method=$Method;Uri=$baseUrl+$Path;TimeoutSec=15}
 if($null -ne $Body){$request.ContentType='application/json; charset=utf-8';$request.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 10 -Compress))}
 (Invoke-RestMethod @request).value
}
$build=(Get-Content (Join-Path $root 'release/driver-build.txt') -Raw).Trim()
$driver=Join-Path $root ".cenm-driver/$build/chromedriver-win64/chromedriver.exe"
$process=Start-Process $driver -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
$session=$null
try{
 for($i=0;$i -lt 30;$i++){try{$null=Api GET '/status';break}catch{Start-Sleep -Milliseconds 200}}
 $session=Api POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';'goog:chromeOptions'=@{args=@('--headless=new','--no-first-run')}}}}
 $id=$session.sessionId
 foreach($code in @('502','503','504','healthy')){
  $html=if($code -eq 'healthy'){'<title>Login</title><input id="ctl00_ContentPlaceHolder1_MA_NSD"><input id="ctl00_ContentPlaceHolder1_pas" type="password"><button id="ctl00_ContentPlaceHolder1_log">Login</button>'}else{"<title>Service Unavailable</title><h1>Service Unavailable</h1><p>HTTP Error $code. The service is unavailable.</p>"}
  $null=Api POST "/session/$id/url" @{url=('data:text/html;base64,'+[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($html)))}
  $result=Api POST "/session/$id/execute/sync" @{script=$loginCode;args=@('fixture','fixture-secret')}
  if($code -eq 'healthy'){if(-not $result.ready -or $result.serviceUnavailable){throw 'Healthy login misclassified'}}
  elseif(-not $result.serviceUnavailable -or $result.ready -or $result.status -ne $code){throw "HTTP $code not detected by actual DOM script"}
 }
 'PASS: actual login JavaScript recognizes 502/503/504 pages and healthy form in isolated Chrome; data URLs only, no CENM session/signatures.'
}finally{
 if($session){try{$null=Api DELETE ('/session/'+$session.sessionId)}catch{}}
 if(-not $process.HasExited){Stop-Process -Id $process.Id}
 $process.Dispose()
}
