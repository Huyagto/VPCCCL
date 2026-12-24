param([switch]$PreviousDayScenario)
$ErrorActionPreference='Stop'
$ProgressPreference='SilentlyContinue'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_dates.ps1')
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
$testRoot=Join-Path $PSScriptRoot 'browser-results'
New-Item -ItemType Directory -Path $testRoot -Force|Out-Null
Initialize-CenmRuntime -Root $testRoot
function Show-CenmConnectionRetry {param($Number,$Stage) throw 'Unexpected recovery prompt during browser test'}
function Switch-CenmDossierWindow {param($SessionId,$WaitSeconds)}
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
 $null=Set-CenmListPage -SessionId $sessionId -Page 1
 Select-CenmDossierRow -SessionId $sessionId -RowId '101' -ForceReload
 Click-CenmNotarizationTab -SessionId $sessionId
 $blocked=$false
 try{Invoke-CenmResumableUpload -SessionId $sessionId -Row @{Id='101'} -File @{FullName=(Join-Path $pdfDirectory '0014-007414-2023-VB.pdf')} -ExpectedSoCC '7414'}catch{$blocked=$_.Exception.Message -match 'Khong xoa'}
 $before=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script='return window.stats;';args=@()}
 if(-not $blocked -or $before.uploads -ne 0 -or $before.deletes -ne 0){throw 'Existing ambiguous file was changed instead of being preserved'}
 # Only the fixture operator clears this deliberately wrong attachment.
 $null=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script='window.resolveWrongAttachmentFixture();';args=@()}
 $scanDate=if($PreviousDayScenario){'23/09/2023'}else{'22/09/2023'}
 Invoke-CenmSequentialFiles -SessionId $sessionId -Folder $pdfDirectory -NgayBatDau $scanDate -NgayKetThuc $scanDate
 $verificationEvents=@(Get-Content -LiteralPath $script:CenmLogPath | ForEach-Object {$_ | ConvertFrom-Json})
 if(@($verificationEvents | Where-Object Event -eq 'UPLOAD_VERIFIED_IMMEDIATELY').Count -ne 2){throw 'Both PDFs were not immediately verified'}
 if(@($verificationEvents | Where-Object Event -eq 'VERIFY_ROW').Count -ne 0){throw 'Full final verification sweep still ran'}
 if($PreviousDayScenario){
  $events=@(Get-Content -LiteralPath $script:CenmLogPath | ForEach-Object {$_ | ConvertFrom-Json})
  if(@($events | Where-Object Event -eq 'PREVIOUS_DAY_SEARCH_STARTED').Count -ne 1){throw 'Previous-day search was not run exactly once'}
  if(@($events | Where-Object Event -eq 'NEXT_DAY_SEARCH_STARTED').Count -ne 1){throw 'Search did not stop after matching the previous day'}
 }
 Set-CenmDateRange -SessionId $sessionId -NgayBatDau '23/09/2023' -NgayKetThuc '23/09/2023'
 # Force one duplicate-send attempt to exercise the safety fallback. The code
 # must click "Không đồng ý", keep the existing file and return without hanging.
 $null=Set-CenmListPage -SessionId $sessionId -Page 1
 Select-CenmDossierRow -SessionId $sessionId -RowId '103' -ForceReload
 Click-CenmNotarizationTab -SessionId $sessionId
 Set-CenmAttachmentName -SessionId $sessionId -RowId '103' -FilePath (Join-Path $pdfDirectory '0014-007415-2023-VB.pdf')
 $duplicateResult=Send-CenmDossierFile -SessionId $sessionId -RowId '103' -FilePath (Join-Path $pdfDirectory '0014-007415-2023-VB.pdf') -ExpectedSoCC '7415' -WaitSeconds 5
 if(-not $duplicateResult.DuplicateDeclined){throw 'Overwrite warning was not declined automatically'}
 $existing=Get-CenmAttachmentVerification -SessionId $sessionId -RowId '103' -FilePath (Join-Path $pdfDirectory '0014-007415-2023-VB.pdf')
 if(-not $existing.ok){throw 'Existing file was lost after declining overwrite'}
 $stats=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script='return window.stats;';args=@()}
 if($stats.uploads -ne 1 -or $stats.deletes -ne 0){throw ('Existing correct file was uploaded again or operation counts are wrong: '+($stats|ConvertTo-Json -Compress))}
 foreach($pair in $stats.pairs){
  if($pair.file -notmatch ('-'+$pair.cc+'-') -or $pair.name.EndsWith('.pdf') -or $pair.type -ne 'VB'){throw 'Wrong CC/name/type pair'}
 }
 $stats|ConvertTo-Json -Depth 5|Set-Content (Join-Path $testRoot 'summary.json') -Encoding UTF8
 'PASS: actual headless Chrome; ambiguous existing file preserved; no deletion; next-day search; date-aware verification; saved PDF skipped; overwrite warning declined. Local fixture only.'
}finally{
 if($sessionId){try{$null=Invoke-WebDriver DELETE "/session/$sessionId"}catch{}}
 if(-not $process.HasExited){Stop-Process -Id $process.Id}
}
