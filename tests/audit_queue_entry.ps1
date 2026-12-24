$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$directory=Join-Path $PSScriptRoot ('results/queue-entry-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($directory)
foreach($name in @('CENMAudit.ps1','cenm_audit.ps1','cenm_audit_resume.ps1','cenm_runtime.ps1')){Copy-Item -LiteralPath (Join-Path (Join-Path $root 'legacy/cenm') $name) -Destination (Join-Path $directory $name)}
$stub=@'
param($Audit,$CredentialPath,$AuditCredential,$AuditChromeControl)
. (Join-Path $PSScriptRoot 'cenm_runtime.ps1')
. (Join-Path $PSScriptRoot 'cenm_audit_resume.ps1')
function Write-CenmAuditProgress {}
function Invoke-CenmAudit {
 param([string]$SessionId,[int]$FromYear,[int]$ToYear,[int]$FirstMonth,[int]$LastMonth,[string]$ReportPath,[switch]$Resume)
 $line=@{Session=$SessionId;Year=$FromYear;Month=$FirstMonth;Path=$ReportPath;Resume=[bool]$Resume}|ConvertTo-Json -Compress
 [IO.File]::AppendAllText($env:CENM_QUEUE_TEST_RECORD,$line+[Environment]::NewLine)
}
$parts=@($Audit.QueueParts)
if($parts.Count -eq 0 -or $parts[0] -is [array]){throw 'Nested JSON array reached the worker'}
$Audit.Remove('QueueParts')
Invoke-CenmAuditQueueParts -SessionId one-authenticated-session -DownloadDirectory $PSScriptRoot -Options $Audit -Parts $parts
'@
[IO.File]::WriteAllText((Join-Path $directory 'cenm_webdriver.ps1'),$stub,[Text.UTF8Encoding]::new($true))
$env:CENM_QUEUE_TEST_RECORD=Join-Path $directory 'calls.jsonl'
$env:CENM_AUDIT_DATA_DIR=Join-Path $directory 'data'
$queue=Join-Path $directory 'queue.json'
foreach($months in @(@(5,6),@(7))){
 $parts=@(foreach($m in $months){@{Index=$m-1;FirstYear=2020;LastYear=2020;FirstMonth=$m;LastMonth=$m;ReportPath=(Join-Path $directory ("month-$m.csv"))}})
 [IO.File]::WriteAllText($queue,(ConvertTo-Json -InputObject $parts -Depth 5),[Text.UTF8Encoding]::new($true))
 [IO.File]::WriteAllText($env:CENM_QUEUE_TEST_RECORD,'')
 & (Join-Path $directory 'CENMAudit.ps1') -FromYear 2020 -ToYear 2020 -ReportPath (Join-Path $directory 'unused.csv') -SignOnly -Resume -ImportLegacy -ResumeQueuePath $queue
 $calls=@([IO.File]::ReadAllLines($env:CENM_QUEUE_TEST_RECORD)|ForEach-Object {$_|ConvertFrom-Json})
 if($calls.Count -ne $months.Count -or ($calls.Month -join ',') -ne ($months -join ',')){throw 'Real entrypoint lost queue months'}
 if(@($calls|Where-Object {$_.Session -ne 'one-authenticated-session' -or -not $_.Resume}).Count){throw 'Queue lost shared session or resume flag'}
}
'PASS: actual CENMAudit entrypoint decodes multi-month and single-month JSON, reaches each typed worker job, keeps one session and resume. No Chrome or server access.'
