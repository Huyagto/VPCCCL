$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'legacy/cenm/cenm_webdriver.ps1'),[ref]$null,[ref]$null)
$fn=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Invoke-WebDriver'},$true)
. ([scriptblock]::Create($fn.Extent.Text))
$baseUrl='http://127.0.0.1:12345';$Audit=@{SignOnly=$true};$script:CenmActiveSessionId=$null
$script:requests=@();$script:fail=$false
function Write-CenmLog {}
function Get-CenmErrorText {param($Record) $Record.Exception.Message}
function Invoke-RestMethod {param($Method,$Uri,$TimeoutSec,$ContentType,$Body)
 $script:requests+=@(@{Method=$Method;Timeout=$TimeoutSec})
 if($script:fail){throw [Net.WebException]::new('fixture timeout')}
 @{value='ok'}
}
foreach($case in @(@('POST','/session',120),@('POST','/session/id/url',65),@('POST','/session/id/execute/sync',30),@('DELETE','/session/id',8))){
 $null=Invoke-WebDriver $case[0] $case[1] @{} -SkipAlertPreflight
 if($script:requests[-1].Timeout -ne $case[2]){throw 'Audit transport timeout mismatch'}
}
$script:fail=$true;$before=$script:requests.Count
try{$null=Invoke-WebDriver POST '/session/id/element/sign/click' @{} -SkipAlertPreflight;throw 'Expected failure'}catch{if($_.Exception.Message -eq 'Expected failure'){throw}}
if($script:requests.Count -ne $before+1){throw 'Signing request retried after timeout'}
'PASS: Audit startup/navigation deadlines exceed browser deadlines; timeout never replays a signing click.'
