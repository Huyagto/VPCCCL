$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
$data=Join-Path $root 'CENMAudit';$binary=Join-Path $data 'browsers/opera-extracted/opera.exe'
$test=Join-Path $root ('tests/results/opera-identity-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0);$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
$process=Start-Process $binary -ArgumentList @('--headless=new','--no-first-run','--no-default-browser-check',('--remote-debugging-port='+$port),('--user-data-dir='+$test),'about:blank') -WindowStyle Hidden -PassThru
$devtools=$null;$connection=$null
try{
 $deadline=[datetime]::UtcNow.AddSeconds(45)
 do{try{$devtools=Invoke-RestMethod "http://127.0.0.1:$port/json/version" -TimeoutSec 2;if($devtools){break}}catch{};Start-Sleep -Milliseconds 200}while([datetime]::UtcNow -lt $deadline)
 if(-not $devtools){throw 'Opera did not expose its own isolated debugging endpoint'}
 $match=[regex]::Match($devtools.'User-Agent','(?:Headless)?Chrome/(\d+\.\d+\.\d+\.\d+)');if(-not $match.Success){$match=[regex]::Match($devtools.Browser,'(?:Headless)?Chrome/(\d+\.\d+\.\d+\.\d+)')}
 if(-not $match.Success){throw 'Cannot verify the actual Chromium engine inside Opera'}
 $engine=$match.Groups[1].Value
 $driver=$null
 if($engine -match '^(\d+)\.0\.0\.0$'){$major=$Matches[1];$driver=Get-ChildItem (Join-Path $data 'drivers') -Filter chromedriver.exe -Recurse -File|Where-Object {$_.FullName -match ('[\\/]drivers[\\/]'+$major+'\.')}|Sort-Object LastWriteTime -Descending|Select-Object -First 1 -ExpandProperty FullName}
 if(-not $driver){$driver=Get-CenmChromeDriver -ChromeVersion $engine -BundledRoot (Join-Path $root '.cenm-driver') -CacheRoot (Join-Path $data 'drivers')}
 $relative=$driver.Substring($data.TrimEnd('\').Length+1)
 @{BrowserRelativePath='browsers/opera-extracted/opera.exe';DriverRelativePath=$relative;EngineVersion=$engine;ProductVersion=(Get-Item $binary).VersionInfo.ProductVersion;VerifiedUtc=[datetime]::UtcNow.ToString('o')}|ConvertTo-Json|Set-Content (Join-Path $data 'opera-driver.json') -Encoding UTF8
 [pscustomobject]@{Opera=(Get-Item $binary).VersionInfo.ProductVersion;Chromium=$engine;Driver=$relative}|ConvertTo-Json
}finally{
 if($devtools.webSocketDebuggerUrl){try{
  Add-Type -AssemblyName System.Web.Extensions
  $source=[IO.File]::ReadAllText((Join-Path $root 'tests/results/brave-probe-sources/Probe-CenmBraveSession.ps1'));$a=$source.IndexOf('using System;using System.Text;using System.Net.WebSockets;');$b=$source.IndexOf("'@ -ReferencedAssemblies",$a)
  Add-Type -TypeDefinition $source.Substring($a,$b-$a) -ReferencedAssemblies System.Web.Extensions
  $connection=[CenmProbeCdp]::new($devtools.webSocketDebuggerUrl);$null=$connection.Call('Browser.close',@{})
 }catch{}}
 if($connection){$connection.Dispose()};Start-Sleep -Milliseconds 300
 if(-not $process.HasExited){$process.Kill()}
}
