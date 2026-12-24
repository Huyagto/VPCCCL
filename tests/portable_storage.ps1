$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
$testRoot=Join-Path $root ('tests\results\portable-'+[guid]::NewGuid().ToString('N'))
$previous=@{}
foreach($name in @('CENM_DATA_DIR','CENM_RUN_LOG','CENM_LOG_DIR','TEMP','TMP')){$previous[$name]=[Environment]::GetEnvironmentVariable($name)}
$process=$null
try {
    $env:CENM_DATA_DIR=$null
    Assert ((Get-CenmDataDirectory) -eq (Join-Path $root 'CENMScan-backup')) 'Source Scan data still uses AppData'
    $env:CENM_DATA_DIR=$testRoot
    $env:CENM_RUN_LOG=$null;$env:CENM_LOG_DIR=$null
    Initialize-CenmRuntime
    $expectedTemporary=Join-Path $testRoot 'temp'
    Assert ($env:TEMP -eq $expectedTemporary -and $env:TMP -eq $expectedTemporary) 'Compiler/browser temporary files still use Windows Temp'
    Assert ([IO.Path]::GetTempPath().TrimEnd('\') -eq $expectedTemporary) '.NET temporary directory escaped application storage'
    Assert ((Split-Path $script:CenmLogPath -Parent) -eq (Join-Path $testRoot 'logs')) 'Logs escaped application storage'
    $tokens=$null;$parseErrors=$null
    $ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'legacy/cenm/cenm_webdriver.ps1'),[ref]$tokens,[ref]$parseErrors)
    if($parseErrors.Count){throw ($parseErrors|Out-String)}
    foreach($name in @('Close-CenmOwnedChrome','New-CenmOwnedChrome')){
        $node=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
        Invoke-Expression $node.Extent.Text
    }
    $listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
    $listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
    function Invoke-WebDriver {
        param($Method,$Path,$Body=$null)
        if($Path -eq '/session' -and $Method -eq 'POST'){$Body.capabilities.alwaysMatch.'goog:chromeOptions'.args += '--headless=new'}
        $request=@{Method=$Method;Uri="http://127.0.0.1:$port$Path";TimeoutSec=25}
        if($null -ne $Body){$request.ContentType='application/json; charset=utf-8';$request.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 12 -Compress))}
        $value=(Invoke-RestMethod @request).value
        if($Path -eq '/session' -and $Method -eq 'POST'){$script:actualProfile=$value.capabilities.chrome.userDataDir}
        return $value
    }
    $chrome=@("$env:ProgramFiles\Google\Chrome\Application\chrome.exe","${env:ProgramFiles(x86)}\Google\Chrome\Application\chrome.exe","$env:LOCALAPPDATA\Google\Chrome\Application\chrome.exe") | Where-Object {Test-Path -LiteralPath $_} | Select-Object -First 1
    if(-not $chrome){throw 'Chrome is required for the portable storage browser check'}
    $StatusPath='';$Audit=$null;$auditDownloadDirectory=$null
    $script:CenmBrowsers=@{};$script:CenmActiveBoxIndex=0
    $driver=Get-ChildItem (Join-Path $root '.cenm-driver') -Recurse -Filter chromedriver.exe | Sort-Object @{Expression={[version]$_.Directory.Parent.Name};Descending=$true} | Select-Object -First 1
    $process=Start-Process -FilePath $driver.FullName -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
    for($attempt=0;$attempt -lt 30;$attempt++){try{$null=Invoke-WebDriver GET '/status';break}catch{Start-Sleep -Milliseconds 200}}
    New-CenmOwnedChrome
    $ownedProfilePath=$script:CenmChromeProfileDirectory
    Assert ($script:actualProfile -eq $ownedProfilePath) ('Chrome profile mismatch: '+$script:actualProfile+'; expected '+$ownedProfilePath)
    Assert ((Split-Path $ownedProfilePath -Parent) -eq $expectedTemporary -and (Test-Path -LiteralPath $ownedProfilePath)) 'Chrome profile was not created in the application temp folder'
    Close-CenmOwnedChrome
    Assert (-not (Test-Path -LiteralPath $ownedProfilePath)) 'Closed Chrome left its profile behind'
    $script:CenmChromeProfileDirectory=$root
    $rejected=$false
    try{Remove-CenmChromeProfile}catch{$rejected=$true}
    $script:CenmChromeProfileDirectory=$null
    Assert ($rejected -and (Test-Path -LiteralPath $root)) 'Profile cleanup accepted a path outside application temp'
    'PASS: portable source storage, logs and .NET temp; real Chrome profile in app directory; profile cleanup; outside-directory deletion blocked.'
} finally {
    if($script:CenmActiveSessionId){Close-CenmOwnedChrome}
    if($process -and -not $process.HasExited){Stop-Process -Id $process.Id}
    foreach($name in $previous.Keys){[Environment]::SetEnvironmentVariable($name,$previous[$name])}
    $resolved=[IO.Path]::GetFullPath($testRoot)
    $allowed=[IO.Path]::GetFullPath((Join-Path $root 'tests\results')).TrimEnd('\')+'\'
    if($resolved.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path $resolved -Leaf) -like 'portable-*' -and (Test-Path -LiteralPath $resolved)){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
