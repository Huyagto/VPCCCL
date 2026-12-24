$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_multibrowser.ps1')
$test=Join-Path $PSScriptRoot ('results/multi-policy-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($test)
$accountKey='fixture-account';$owner=Get-Process -Id $PID
$parts=@(
 @{Index=0;FirstYear=2024;LastYear=2024;FirstMonth=6;LastMonth=6;ReportPath='June.csv';Browser='Chrome'},
 @{Index=1;FirstYear=2024;LastYear=2024;FirstMonth=7;LastMonth=7;ReportPath='July.csv';Browser='Brave'},
 @{Index=2;FirstYear=2024;LastYear=2024;FirstMonth=8;LastMonth=8;ReportPath='August.csv';Browser='Edge'}
)
$env:CENM_MULTI_BROWSER_RUN=Join-Path $test 'run.json';$env:CENM_MULTI_BROWSER_KIND='Brave';$env:CENM_PARALLEL_SIGNING='1'
$manifest=@{Version=1;Account=$accountKey;OwnerPid=$PID;OwnerTicks=$owner.StartTime.ToUniversalTime().Ticks;Assignments=$parts}
function Save-Manifest {$manifest|ConvertTo-Json -Depth 8|Set-Content $env:CENM_MULTI_BROWSER_RUN -Encoding UTF8}
function Reject([scriptblock]$Action,[string]$Name){$failed=$false;try{& $Action|Out-Null}catch{$failed=$true};if(-not $failed){throw "Expected rejection: $Name"}}
Save-Manifest;$Audit=@{QueueParts=@($parts[1].Clone())}
if(-not (Get-CenmMultiRun)){throw 'Valid assignment rejected'}
$Audit.QueueParts[0].FirstMonth=6;Reject {Get-CenmMultiRun} 'tampered month';$Audit.QueueParts[0].FirstMonth=7
$parts[2].FirstMonth=7;Save-Manifest;Reject {Get-CenmMultiRun} 'overlap';$parts[2].FirstMonth=8
$manifest.Account='other-account';Save-Manifest;Reject {Get-CenmMultiRun} 'cross-account';$manifest.Account=$accountKey
$manifest.OwnerTicks=0;Save-Manifest;Reject {Get-CenmMultiRun} 'replaced coordinator';$manifest.OwnerTicks=$owner.StartTime.ToUniversalTime().Ticks
Save-Manifest;$env:CENM_MULTI_BROWSER_KIND='Firefox';Reject {Get-CenmMultiRun} 'unapproved browser';$env:CENM_MULTI_BROWSER_KIND='Brave'
$months=@(Get-CenmMultiOwnedMonths @($parts[0],$parts[2]));if(($months -join ',') -ne '24293,24295'){throw 'Month ownership expands into another browser scope'}
foreach($file in @('cenm_multibrowser.ps1','cenm_webdriver.ps1','cenm_audit_token.ps1','cenm_audit.ps1')){$tokens=$null;$errors=$null;$null=[Management.Automation.Language.Parser]::ParseFile((Join-Path (Join-Path $root 'legacy/cenm') $file),[ref]$tokens,[ref]$errors);if($errors.Count){throw ($errors|Out-String)}}
'PASS: assigned scope, altered scope, overlap, account, owner identity, browser whitelist, sparse month locks, worker parsing'
