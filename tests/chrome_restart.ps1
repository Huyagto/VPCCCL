$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
$tokens=$null;$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'legacy/cenm/cenm_webdriver.ps1'),[ref]$tokens,[ref]$errors)
if($errors.Count){throw ($errors|Out-String)}
foreach($name in @('Invoke-WebDriver','Close-CenmOwnedChrome','New-CenmOwnedChrome')){
    $node=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
    Invoke-Expression $node.Extent.Text
}
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
$baseUrl="http://127.0.0.1:$port"
$chrome='C:\Program Files\Google\Chrome\Application\chrome.exe'
$StatusPath=''
$script:CenmBrowsers=@{}
$script:CenmActiveBoxIndex=0
$driver=Get-ChildItem (Join-Path $root '.cenm-driver') -Recurse -Filter chromedriver.exe | Sort-Object @{Expression={[version]$_.Directory.Parent.Name};Descending=$true} | Select-Object -First 1
$process=Start-Process $driver.FullName -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
try{
    for($i=0;$i -lt 30;$i++){try{$null=Invoke-WebDriver GET '/status';break}catch{Start-Sleep -Milliseconds 200}}
    New-CenmOwnedChrome
    $oldSession=$script:CenmActiveSessionId
    $oldProcess=$script:CenmOwnedChrome.ProcessId
    Close-CenmOwnedChrome
    if(Get-Process -Id $oldProcess -ErrorAction SilentlyContinue){throw 'Old Chrome still running'}
    New-CenmOwnedChrome
    if($script:CenmActiveSessionId -eq $oldSession){throw 'Session was reused'}
    $null=Invoke-WebDriver POST "/session/$oldSession/url" @{url='data:text/html,<title>restarted</title>'}
    $title=Invoke-WebDriver GET "/session/$oldSession/title"
    if($title -ne 'restarted'){throw 'Old caller session was not routed to replacement'}
    $sessions=@(Invoke-WebDriver GET '/sessions')
    if($sessions.Count -ne 1){throw 'More than one Chrome session exists'}
    $null=Invoke-WebDriver POST "/session/$oldSession/execute/sync" @{script="setTimeout(()=>alert('Lỗi đường truyền'),50);return true;";args=@()}
    Start-Sleep -Milliseconds 200
    $detected=$false
    try { $null=Invoke-WebDriver GET "/session/$oldSession/title" }
    catch { $detected=Test-CenmMissingConnection $_ }
    if(-not $detected){throw 'Real native connection popup was not detected before command'}
    $beforeReload=$script:CenmActiveSessionId
    Reload-CenmConnectionPage -SessionId $oldSession
    if($beforeReload -ne $script:CenmActiveSessionId){throw 'Reload replaced the browser session'}
    if((Invoke-WebDriver GET "/session/$oldSession/title") -ne 'restarted'){throw 'Page did not recover after popup dismissal and reload'}
    'PASS: actual native Loi duong truyen detected before command; popup accepted; refresh succeeds in the same browser session.'
    'PASS: actual Chrome closes before replacement; one session remains; retained caller IDs route to replacement.'
}finally{
    Close-CenmOwnedChrome
    if(-not $process.HasExited){Stop-Process -Id $process.Id}
}
