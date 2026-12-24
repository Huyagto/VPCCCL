$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
if(Get-Process CENMAudit* -ErrorAction SilentlyContinue){throw 'Run between signing benchmarks, with Audit stopped'}
$result=Join-Path $root ('tests/results/chrome-window-isolation-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($result)
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
$driverPath=Get-ChildItem (Join-Path $root '.cenm-driver') -Filter chromedriver.exe -Recurse|Select-Object -First 1 -ExpandProperty FullName
$driver=Start-Process -FilePath $driverPath -ArgumentList ('--port='+$port) -WindowStyle Hidden -PassThru
$url='http://127.0.0.1:'+$port;$session=$null
function Call-Driver([string]$Method,[string]$Path,$Body=$null){$request=@{Uri=$url+$Path;Method=$Method;TimeoutSec=20;UseBasicParsing=$true};if($null -ne $Body){$request.ContentType='application/json';$request.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 8 -Compress))};(Invoke-RestMethod @request).value}
try{
 $ready=$false;foreach($attempt in 1..40){try{$null=Call-Driver GET '/status';$ready=$true;break}catch{Start-Sleep -Milliseconds 150}};if(-not $ready){throw 'Driver not ready'}
 $session=(Call-Driver POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';'goog:chromeOptions'=@{args=@('--headless=new','--no-first-run',('--user-data-dir='+(Join-Path $result 'profile')))}}}}).sessionId
 $a=Call-Driver GET "/session/$session/window";$null=Call-Driver POST "/session/$session/execute/sync" @{script="window.name='worker-A';return true";args=@()}
 $b=(Call-Driver POST "/session/$session/window/new" @{type='tab'}).handle;$null=Call-Driver POST "/session/$session/window" @{handle=$b};$null=Call-Driver POST "/session/$session/execute/sync" @{script="window.name='worker-B';return true";args=@()}
 $interleavedMismatch=0;$serializedMismatch=0
 foreach($i in 1..10){
  $null=Call-Driver POST "/session/$session/window" @{handle=$a}
  # Worker B switches focus between worker A's switch and command.
  $null=Call-Driver POST "/session/$session/window" @{handle=$b}
  $observed=Call-Driver POST "/session/$session/execute/sync" @{script='return window.name';args=@()}
  if($observed -ne 'worker-A'){$interleavedMismatch++}
  $null=Call-Driver POST "/session/$session/window" @{handle=$a}
  $observed=Call-Driver POST "/session/$session/execute/sync" @{script='return window.name';args=@()}
  if($observed -ne 'worker-A'){$serializedMismatch++}
 }
 $summary=@{Iterations=10;IndependentTabs=2;DriverSessions=1;InterleavedWrongWindow=$interleavedMismatch;SerializedWrongWindow=$serializedMismatch;RealCenmSigning=$false;Conclusion='One driver has shared current-window state; switching and command must be serialized. This does not benchmark signing throughput.'}
 if($interleavedMismatch -ne 10 -or $serializedMismatch -ne 0){throw 'Unexpected window-isolation result'}
 $summary|ConvertTo-Json|Set-Content (Join-Path $result 'result.json') -Encoding UTF8;$summary|ConvertTo-Json
}finally{if($session){try{$null=Call-Driver DELETE "/session/$session"}catch{}};if(-not $driver.HasExited){Stop-Process -Id $driver.Id}}
