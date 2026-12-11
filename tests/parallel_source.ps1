$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'CENMParallel.ps1'),[ref]$null,[ref]$null)
$fn=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Find-CenmAuditSession'},$true)
. ([scriptblock]::Create($fn.Extent.Text))
function Assert-CenmNotCancelled {}
function Write-CenmAuditProgress {}
$script:ready=$true;$script:requests=@();$script:hasAudit=$true
function Get-CimInstance {
 if($script:hasAudit){[pscustomobject]@{CommandLine='"Z:\VPCCCL\CENMAudit\worker\new\.cenm-driver\chromedriver.exe" --port=61396';CreationDate=[datetime]::Now}}
 [pscustomobject]@{CommandLine='"Z:\VPCCCL\CENMScan-backup\chromedriver.exe" --port=56692';CreationDate=[datetime]::Now}
}
function Invoke-ProbeDriver {
 param($Port,$Method,$Path,$Body)
 $script:requests+=@(@{Port=$Port;Method=$Method;Path=$Path})
 if($Port -ne 61396){throw 'Connected to non-Audit driver'}
 if($Method -eq 'GET' -and $Path -eq '/sessions'){return @{id='new-session'}}
 if($Path -eq '/session/new-session/execute/sync'){return @{authenticated=$script:ready;signing=$false}}
 throw 'Unexpected request'
}
$SourceDriverPort=51679
$source=Find-CenmAuditSession -WaitSeconds 0
if($source.Port -ne 61396 -or $source.Id -ne 'new-session'){throw 'Did not replace stale source port'}
if(@($script:requests|Where-Object {$_.Port -ne 61396 -or $_.Path -match '/url|/click|/cookie'}).Count){throw 'Source discovery touched another browser or login'}
$script:ready=$false
try{$null=Find-CenmAuditSession -WaitSeconds 0;throw 'Expected not-ready failure'}catch{if($_.Exception.Message -eq 'Expected not-ready failure'){throw}}
$script:hasAudit=$false;$script:requests=@()
try{$null=Find-CenmAuditSession -WaitSeconds 0;throw 'Expected missing Audit failure'}catch{if($_.Exception.Message -eq 'Expected missing Audit failure'){throw}}
if($script:requests.Count){throw 'Missing Audit fell back to Scan or stale port'}
'PASS: discovery follows changed Audit port, rejects not-ready/missing Audit, never attaches to Scan or navigates/logs in.'
