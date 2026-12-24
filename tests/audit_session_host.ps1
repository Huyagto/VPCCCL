$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'legacy/cenm/cenm_webdriver.ps1'),[ref]$null,[ref]$null)
$node=$ast.Find({param($n)$n -is [Management.Automation.Language.IfStatementAst] -and $n.Extent.Text.StartsWith('if($Audit.SessionHost)')},$true)
if(-not $node){throw 'Session host branch missing'}
$script:switches=0;$script:idle=0;$script:ready=$false
function Switch-CenmDossierWindow {$script:switches++}
function Wait-CenmPageIdle {$script:idle++}
function Write-CenmAuditProgress {param($Kind,$Message) if($Kind -eq 'EVENT' -and $Message -eq 'SESSION_READY'){$script:ready=$true}}
function Invoke-CenmAudit {throw 'Session host must not process dossiers'}
function Assert-CenmNotCancelled {$e=[OperationCanceledException]::new('stop host');$e.Data['CenmCancelled']=$true;throw $e}
$Audit=@{SessionHost=$true};$sessionId='fixture'
$publish=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Publish-CenmAuditSessionReady'},$true)
. ([scriptblock]::Create($publish.Extent.Text))
Publish-CenmAuditSessionReady -SessionId $sessionId
try{. ([scriptblock]::Create($node.Extent.Text));throw 'Expected host cancellation'}catch{if(-not (Test-CenmCancelledRecord $_)){throw}}
if($script:switches -ne 1 -or $script:idle -ne 1 -or -not $script:ready){throw 'Host did not signal a ready dossier window before waiting'}
'PASS: shared-session host waits on a ready dossier window and handles cancellation without starting an audit or signing.'
