$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'cenm_runtime.ps1')
. (Join-Path $root 'cenm_dates.ps1')
. (Join-Path $root 'cenm_batch.ps1')
$testRoot=Join-Path $PSScriptRoot 'browser-results'
New-Item -ItemType Directory -Path $testRoot -Force|Out-Null
Initialize-CenmRuntime -Root $testRoot
function Show-CenmConnectionRetry {param($Number,$Stage) throw 'Unexpected recovery prompt during browser test'}
$driver=Get-ChildItem (Join-Path $root '.cenm-driver') -Recurse -Filter chromedriver.exe|Select-Object -First 1
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
function Invoke-WebDriver {
 param($Method,$Path,$Body=$null)
 $req=@{Method=$Method;Uri="http://127.0.0.1:$port$Path";TimeoutSec=15}
 if($null -ne $Body){$req.ContentType='application/json; charset=utf-8';$req.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 15 -Compress))}
 (Invoke-RestMethod @req).value
}
$process=Start-Process -FilePath $driver.FullName -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
$sessionId=$null
try{
 for($i=0;$i -lt 30;$i++){try{$null=Invoke-WebDriver GET '/status';break}catch{Start-Sleep -Milliseconds 200}}
 $session=Invoke-WebDriver POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';unhandledPromptBehavior='ignore';'goog:chromeOptions'=@{args=@('--headless=new','--no-first-run','--window-size=1365,900')}}}}
 $sessionId=$session.sessionId
 $url=([uri](Join-Path $PSScriptRoot 'browser_fixture.html')).AbsoluteUri
 $null=Invoke-WebDriver POST "/session/$sessionId/url" @{url=$url}
 $pdfDirectory=Join-Path $testRoot 'pdf'
 New-Item -ItemType Directory -Path $pdfDirectory -Force|Out-Null
 foreach($name in @('0014-007414-2023-VB.pdf','0014-007415-2023-VB.pdf')){[IO.File]::WriteAllText((Join-Path $pdfDirectory $name),'%PDF-1.4 offline test only')}
 Invoke-CenmSequentialFiles -SessionId $sessionId -Folder $pdfDirectory
 $stats=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script='return window.stats;';args=@()}
 if($stats.uploads -ne 2 -or $stats.deletes -ne 1){throw ('Wrong operation counts: '+($stats|ConvertTo-Json -Compress))}
 foreach($pair in $stats.pairs){
  if($pair.file -notmatch ('-'+$pair.cc+'-') -or $pair.name.EndsWith('.pdf') -or $pair.type -ne 'VB'){throw 'Wrong CC/name/type pair'}
 }
 $stats|ConvertTo-Json -Depth 5|Set-Content (Join-Path $testRoot 'summary.json') -Encoding UTF8
 'PASS: actual headless Chrome, 2 pages, CC matching, wrong-file deletion, file inputs, VB selection, callbacks, and complete second-pass verification. Local fixture only.'
}finally{
 if($sessionId){try{$null=Invoke-WebDriver DELETE "/session/$sessionId"}catch{}}
 if(-not $process.HasExited){Stop-Process -Id $process.Id}
}
