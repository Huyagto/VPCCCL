$ErrorActionPreference='Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'legacy/cenm/cenm_runtime.ps1')
$testRoot=Join-Path $env:TEMP ('cenm-driver-cache-'+[guid]::NewGuid().ToString('N'))
$bundle=Join-Path $testRoot 'bundle';$cache=Join-Path $testRoot 'cache'
$script:downloads=0;$script:metadataCalls=0;$script:offline=$false
function Invoke-RestMethod {
    param($Uri,$TimeoutSec)
    $script:metadataCalls++
    if($script:offline){throw 'The operation has timed out.'}
    if($Uri -notlike '*/latest-patch-versions-per-build.json'){throw 'Large metadata endpoint was used'}
    return ('{"builds":{"158.0.8127":{"version":"158.0.8127.37"}}}' | ConvertFrom-Json)
}
function Invoke-WebRequest {param([switch]$UseBasicParsing,$Uri,$OutFile,$TimeoutSec) $script:downloads++;[IO.File]::WriteAllText($OutFile,'fixture')}
function Expand-Archive {param($LiteralPath,$DestinationPath,[switch]$Force) $null=New-Item -ItemType Directory -Path (Join-Path $DestinationPath 'chromedriver-win64') -Force;[IO.File]::WriteAllText((Join-Path $DestinationPath 'chromedriver-win64\chromedriver.exe'),'fixture')}
$first=Get-CenmChromeDriver '158.0.8127.37' $bundle $cache
$script:offline=$true
$second=Get-CenmChromeDriver '158.0.8127.42' $bundle $cache
if($first -ne $second -or $script:downloads -ne 1 -or $script:metadataCalls -ne 1){throw 'Exact build driver was not reused across workers/releases/patches'}
$caught=$false
try{Get-CenmChromeDriver '159.0.9000.1' $bundle $cache}catch{
    $caught=$_.Exception.Message -match 'CHROMEDRIVER_METADATA' -and $_.Exception.Message -match 'googlechromelabs' -and $_.Exception.Message -match '159.0.9000.1'
}
if(-not $caught){throw 'Network timeout lost startup stage/version/URL details'}
'PASS: shared exact-build driver cached once; offline reuse; updated Chrome timeout identifies stage, version and URL.'
