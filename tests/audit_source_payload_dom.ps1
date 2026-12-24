$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'legacy/cenm/cenm_audit_token.ps1'),[ref]$null,[ref]$null)
$code=$ast.Find({param($n)$n -is [Management.Automation.Language.StringConstantExpressionAst] -and $n.Value.Contains("const [rowId,fileId]=arguments,done=")},$true).Value
if(-not $code){throw 'Actual signing source JavaScript not found'}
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
 $null=Api POST "/session/$id/url" @{url='data:text/html,<title>Source fixtures</title>'}
 $fixtures=@(
  @{Value='';State='EMPTY';Reason='ZERO_LENGTH'},
  @{Value='loi:Could not find file \\fixture\missing_qr_.pdf.:loi';State='EMPTY';Reason='NOT_FOUND'},
  @{Value='loi:Could not find a part of the path fixture.:loi';State='EMPTY';Reason='NOT_FOUND'},
  @{Value='loi:Permission denied:loi';State='UNAVAILABLE';Reason='BUSINESS_ERROR'},
  @{Value='loi:Service unavailable:loi';State='UNAVAILABLE';Reason='BUSINESS_ERROR'},
  @{Value='not-base64';State='UNAVAILABLE';Reason='INVALID_SOURCE'},
  @{Value=[Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('<html>not a PDF</html>'));State='UNAVAILABLE';Reason='INVALID_SOURCE'},
  @{Value=([Convert]::ToBase64String([Text.Encoding]::ASCII.GetBytes('%PDF-1.7 fixture'))+'#metadata');State='PRESENT';Reason='PDF'}
 )
 foreach($fixture in $fixtures){
  $null=Api POST "/session/$id/execute/sync" @{script="window.b_so_id='101';window.GridX_Fas_layGtriA=()=> 'file';window.form_Fs_nsd=()=> 'fixture';window.spcchs={Fs_HS_FILE_B64_BYIDFILE:(u,f,t,ok)=>ok(arguments[0])};return true;";args=@($fixture.Value)}
  $result=Api POST "/session/$id/execute/async" @{script=$code;args=@('101','file')}
  if($result.state -ne $fixture.State -or $result.reason -ne $fixture.Reason){throw ('Incorrect source classification: '+($result|ConvertTo-Json -Compress))}
 }
 'PASS: actual browser source reader distinguishes missing/empty source, valid PDF, permission/service errors and malformed input. Data URL only; no CENM or signing.'
}finally{
 if($session){try{$null=Api DELETE ('/session/'+$session.sessionId)}catch{}}
 if(-not $process.HasExited){Stop-Process -Id $process.Id}
 $process.Dispose()
}
