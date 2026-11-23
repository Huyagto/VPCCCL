param([string]$QueuePath,[string]$CredentialPath,[string]$StatusPath)
$ErrorActionPreference='Stop'
$boxes=@(Import-Clixml -LiteralPath $QueuePath)
if($boxes.Count -ne 1){throw 'Worker must contain only the clicked row'}
$box=$boxes[0]
$credential=Import-Clixml -LiteralPath $CredentialPath
if($credential.UserName -ne 'FIXTURE_USER' -or $credential.GetNetworkCredential().Password -ne 'fixture-password'){throw 'Credential snapshot incorrect'}
$status=@{Index=0;State='running';Message='Offline fixture';Uploads=@{'0'=@{Uploaded=0;Total=1}};Browsers=@{'0'=@{ProcessId=(100000+[int]$box.SoThung);StartedAt='fixture'}}}
function Save-Status {
    $temporary=$StatusPath+'.tmp'
    [IO.File]::WriteAllText($temporary,($status|ConvertTo-Json -Depth 6 -Compress),[Text.UTF8Encoding]::new($false))
    if([IO.File]::Exists($StatusPath)){[IO.File]::Replace($temporary,$StatusPath,[Management.Automation.Language.NullString]::Value)}else{[IO.File]::Move($temporary,$StatusPath)}
}
Save-Status
Start-Sleep -Seconds 3
$status.Uploads['0'].Uploaded=1;$status.Message='Uploaded; result still pending';Save-Status
Start-Sleep -Seconds 2
$marker=Join-Path $env:CENM_DATA_DIR 'fixture-rejected-138.flag'
if($box.SoThung -eq '138' -and -not (Test-Path -LiteralPath $marker)){
    [IO.File]::WriteAllText($marker,'fixture')
    $status.State='failed';$status.Message='Fixture rejected after full counts';Save-Status
    exit 7
}
$status.Index=1;$status.State='completed';$status.Message='Confirmed complete';Save-Status
