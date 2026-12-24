$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_multibrowser.ps1')
function Get-CenmAuditDataDirectory {Join-Path $root 'CENMAudit'}
function Get-CenmMultiSource {throw 'Standalone browser attempted to borrow another session'}
function Resolve-DnsName {[pscustomobject]@{IPAddress='160.25.208.28'}}
$env:CENM_MULTI_PRIMARY='0';$env:CENM_MULTI_LANE_ID='stale-lane'
$driver=Get-ChildItem (Join-Path $root '.cenm-driver') -Filter chromedriver.exe -Recurse|Select-Object -First 1 -ExpandProperty FullName
$chrome='C:\Program Files\Google\Chrome\Application\chrome.exe'
foreach($browser in @('Chrome','Brave','Edge','Firefox','Opera')){
 try{
  $config=Get-CenmMultiBrowserConfiguration -ChromePath $chrome -ChromeDriver $driver -StandaloneKind $browser
  if($config.Kind -ne $browser -or $config.Address -ne '160.25.208.28' -or -not (Test-Path $config.Driver) -or -not (Test-Path $config.Binary)){throw 'Incorrect standalone configuration'}
 }finally{if($script:CenmOriginTunnel){$script:CenmOriginTunnel.Dispose();$script:CenmOriginTunnel=$null}}
}
$rejected=$false
try{$null=Get-CenmMultiBrowserConfiguration -StandaloneKind 'unknown'}catch {$rejected=$_.FullyQualifiedErrorId -match 'ParameterArgumentValidationError'}
if(-not $rejected){throw 'Unknown standalone browser accepted'}
'PASS: five standalone configurations resolve without session capture, including stale helper environment; unknown browser refused.'
