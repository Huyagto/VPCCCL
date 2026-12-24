$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_batch.ps1','cenm_audit.ps1','cenm_audit_resume.ps1','cenm_audit_retry.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
$test=Join-Path $PSScriptRoot ('results/service-recovery-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($test);$env:CENM_DATA_DIR=$test;$env:CENM_RUN_LOG=$null
Initialize-CenmRuntime
$script:cancel=$false
function Assert-CenmNotCancelled {if($script:cancel){throw (New-CenmCancellationError)}}
function Invoke-CenmReadWithRecovery {param($Operation) & $Operation}
function Set-CenmAuditPeriod {throw 'CENM_SERVICE_UNAVAILABLE: HTTP 503. Service Unavailable'}
$report=Join-Path $test 'part.csv'
$caught=$null
try{Invoke-CenmAudit fixture -FromYear 2025 -ToYear 2025 -FirstMonth 2 -LastMonth 2 -ReportPath $report -DownloadDirectory $test -Resume -SignOnly}catch{$caught=$_}
Assert ($caught.Exception.Data['CenmConnectionFailure'] -eq $true) 'PERIOD_ERROR lost the service failure classification'
Assert ((Import-Csv $report)[-1].Error -match 'HTTP 503') 'Report lost the server error'

$script:events=[Collections.Generic.List[string]]::new();$script:waits=@();$script:renewals=0;$script:passes=0
function Close-CenmOwnedChrome {$script:events.Add('close')}
function New-CenmOwnedChrome {$script:events.Add('new');$script:CenmActiveSessionId='new-session'}
function Open-CenmAuthenticatedPage {
 $script:events.Add('login');$script:renewals++
 if($script:renewals -le 6){throw 'CENM_SERVICE_UNAVAILABLE: HTTP 503. Service Unavailable'}
}
function Publish-CenmAuditSessionReady {param($SessionId) Assert ($SessionId -eq 'new-session') 'Ready signalled on old session';$script:events.Add('ready')}
function Wait-CenmAuditRetry {param($Kind,$Seconds) Assert ($Seconds -gt 0 -and $Seconds -le 60) 'Retry backoff not bounded';$script:waits+=@($Kind)}
function Invoke-CenmAudit {
 param($Resume)
 $script:passes++
 if($script:passes -eq 1){$failure=[InvalidOperationException]::new('CENM_AUDIT_INCOMPLETE: PERIOD_ERROR');$failure.Data['CenmAuditIncomplete']=$true;$failure.Data['CenmConnectionFailure']=$true;throw $failure}
 Assert ($Resume -and $script:renewals -eq 7 -and $script:events[-1] -eq 'ready') 'Audit resumed before verified login'
}
Invoke-CenmAuditWithRetry fixture $test @{ReportPath=$report}
Assert ($script:passes -eq 2 -and $script:renewals -eq 7 -and $script:waits.Count -eq 7) 'Service outage replayed audit without fresh login or stopped retrying'
Assert (@($script:waits|Where-Object {$_ -ne 'auto'}).Count -eq 0) 'Service outage escalated to manual Token repair after three attempts'

# Exercise the actual login function on a server-error response. No real credentials.
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'legacy/cenm/cenm_webdriver.ps1'),[ref]$null,[ref]$null)
$node=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Open-CenmAuthenticatedPageCore'},$true)
. ([scriptblock]::Create($node.Extent.Text))
$AuditCredential=[Management.Automation.PSCredential]::new('fixture',(ConvertTo-SecureString 'fixture-secret' -AsPlainText -Force))
$script:clicks=0
function Invoke-WebDriver {
 param($Method,$Path,$Body)
 if($Path.EndsWith('/url')){if($Method -eq 'GET'){return 'https://hcm.cenm.vn/login.aspx'};return}
 if($Path.EndsWith('/execute/sync')){return @{ready=$false;serviceUnavailable=$true;status='503'}}
 if($Path.EndsWith('/click')){$script:clicks++;throw 'Unexpected login click on service-error page'}
 throw "Unexpected WebDriver call: $Method $Path"
}
$caught=$null
try{Open-CenmAuthenticatedPageCore fixture}catch{$caught=$_}
Assert ($caught -and (Test-CenmVerificationConnectionError $caught) -and $caught.Exception.Message -match 'HTTP 503' -and $script:clicks -eq 0) 'Login reported credential failure or submitted on HTTP 503'
$script:clicks=0;$TimeoutSeconds=10
function Set-CenmClientStatus {}
function Invoke-WebDriver {
 param($Method,$Path,$Body)
 if($Path.EndsWith('/url')){if($Method -eq 'GET'){if($script:clicks){return 'https://hcm.cenm.vn/menuM.aspx'};return 'https://hcm.cenm.vn/login.aspx'};return}
 if($Path.EndsWith('/execute/sync')){
  if($Body.script.Contains('const password =')){return @{ready=$true;button=@{'element-6066-11e4-a52e-4f735466cecf'='login'}}}
  return @{ready=$false;serviceUnavailable=$true;status='503'}
 }
 if($Path.EndsWith('/click')){$script:clicks++;return}
 if($Path.EndsWith('/alert/text')){
  $record=[Management.Automation.ErrorRecord]::new([Exception]::new('no such alert'),'alert','NotSpecified',$null)
  $record.ErrorDetails=[Management.Automation.ErrorDetails]::new('no such alert');throw $record
 }
 throw "Unexpected WebDriver call: $Method $Path"
}
$caught=$null
try{Open-CenmAuthenticatedPageCore fixture}catch{$caught=$_}
Assert ($caught -and (Test-CenmVerificationConnectionError $caught) -and $caught.Exception.Message -match 'HTTP 503' -and $script:clicks -eq 1) 'Post-login service failure was treated as bad credentials or valid authenticated menu'
$script:cancel=$true;$caught=$null
try{Invoke-CenmAuditWithRetry fixture $test @{ReportPath=$report}}catch{$caught=$_}
Assert ($caught -and (Test-CenmCancelledRecord $caught)) 'Outage retry ignored cancellation'
'PASS: HTTP 503 retained through PERIOD_ERROR, six failed renewals stay automatic, only verified new session resumes Audit, login failure classified correctly, cancellation. No CENM login or signatures.'
