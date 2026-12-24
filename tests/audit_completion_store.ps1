$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$a=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.8.2.exe'));$f=[Reflection.BindingFlags]'Static,NonPublic,Public';$store=$a.GetType('AuditResumeStore')
$test=Join-Path $PSScriptRoot ('results/completion-store-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test);$report=Join-Path $test 'fixture.csv'
$row=[pscustomobject]@{DossierId='101';SignatureStatus='SIGNED';AttachmentNames='A.pdf | B.pdf';AttachmentChecks='[{"Name":"A.pdf","SignatureStatus":"SIGNED"}]';Error=''}
$row|Export-Csv $report -NoTypeInformation -Encoding UTF8
[IO.File]::WriteAllText(($report+'.progress.s001.json'),'{"State":"completed","Count":1}')
$complete=$store.GetMethod('IsComplete',$f)
if($complete.Invoke($null,[object[]]@([string]$report))){throw 'Old completed snapshot hid an unconfirmed sibling'}
$row.AttachmentChecks='[{"Name":"A.pdf","SignatureStatus":"SIGNED"},{"Name":"B.pdf","SignatureStatus":"SIGNED"}]'
$row|Export-Csv $report -NoTypeInformation -Encoding UTF8
if(-not $complete.Invoke($null,[object[]]@([string]$report))){throw 'Fully verified historical scope was not accepted'}
$row.SignatureStatus='SIGN_UNCONFIRMED';$row.AttachmentChecks='[{"Name":"A.pdf","SignatureStatus":"SIGNED"},{"Name":"B.pdf","SignatureStatus":"SIGN_UNCONFIRMED"}]'
$row|Export-Csv $report -NoTypeInformation -Append -Encoding UTF8
if($complete.Invoke($null,[object[]]@([string]$report))){throw 'Old successful row hid newer uncertainty'}
$counts=$store.GetMethod('ReadSignatureCounts',$f).Invoke($null,[object[]]@([string]$report))
if($counts[1] -ne 1){throw 'Historical duplicate rows inflated signed file counters'}
'PASS: native completion store rejects partial legacy results and newer failures; accepts fully verified files; latest-row counters do not double count.'
