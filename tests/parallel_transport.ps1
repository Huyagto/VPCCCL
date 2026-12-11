$ErrorActionPreference='Stop'
$path=Join-Path (Split-Path $PSScriptRoot -Parent) 'CENMParallel.ps1'
$errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($path,[ref]$null,[ref]$errors)
if($errors){throw 'Parallel worker has syntax errors'}
$definition=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-ProbeDriver'},$true)
. ([scriptblock]::Create($definition.Extent.Text))
$script:requests=@();$script:events=@();$script:fail=$false
function Write-CenmLog {param($Event,$Data) $script:events+=@(@{Event=$Event;Data=$Data})}
function Invoke-RestMethod {
 param($Method,$Uri,$TimeoutSec,$ContentType,$Body)
 $script:requests+=@(@{Method=$Method;Timeout=$TimeoutSec;Uri=$Uri})
 if($script:fail){throw [Net.WebException]::new('Simulated timeout')}
 return @{value='ok'}
}
foreach($case in @(@('POST','/session',120),@('POST','/session/test/url',65),@('POST','/session/test/execute/sync',30),@('GET','/sessions',10),@('DELETE','/session/test',8))){
 $null=Invoke-ProbeDriver 12345 $case[0] $case[1] @{cookie='must-not-be-logged'}
 if($script:requests[-1].Timeout -ne $case[2]){throw 'Incorrect request deadline'}
}
$script:fail=$true;$before=$script:requests.Count
try{$null=Invoke-ProbeDriver 12345 POST '/session/test/element/sign/click' @{};throw 'Expected request failure'}catch{if($_.Exception.Message -eq 'Expected request failure'){throw}}
if($script:requests.Count -ne $before+1){throw 'Mutation was retried after timeout'}
if(($script:events|ConvertTo-Json -Depth 8) -match 'must-not-be-logged'){throw 'Request body leaked into log'}
if($script:FailedDriverEndpoint -ne 'POST /session/{id}/element/sign/click'){throw 'Failed step was not recorded'}
'PASS: startup/navigation deadlines, bounded cleanup, timeout does not retry signing, request bodies stay out of logs.'
