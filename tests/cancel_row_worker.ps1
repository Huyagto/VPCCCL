param([string]$QueuePath,[string]$CredentialPath,[string]$StatusPath)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_history.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
Initialize-CenmRuntime
$box=@(Import-Clixml -LiteralPath $QueuePath)[0]
$credential=Import-Clixml -LiteralPath $CredentialPath
if($credential.UserName -ne 'FIXTURE_USER'){throw 'Bad test credential'}
$entry=Start-CenmBoxHistory -Box $box
$status=@{State='running';Index=0;Message='Offline test';HistoryId=$entry.Record.Id;Uploads=@{'0'=@{Uploaded=0;Total=1}};Browsers=@{'0'=@{ProcessId=(100000+[int]$box.SoThung);StartedAt='fixture'}}}
function Save-Status {
    $temporary=$StatusPath+'.tmp';[IO.File]::WriteAllText($temporary,($status|ConvertTo-Json -Depth 6 -Compress),[Text.UTF8Encoding]::new($false))
    if([IO.File]::Exists($StatusPath)){[IO.File]::Replace($temporary,$StatusPath,[Management.Automation.Language.NullString]::Value)}else{[IO.File]::Move($temporary,$StatusPath)}
}
Save-Status
if($box.SoThung -eq '137'){
    $deadline=[datetime]::UtcNow.AddSeconds(30)
    while(-not (Test-CenmCancelRequested)){if([datetime]::UtcNow -gt $deadline){throw 'Cancel signal timed out'};Start-Sleep -Milliseconds 100}
    # Simulate one already-sent upload finishing after cancellation was requested.
    Start-Sleep -Milliseconds 900
    $status.Uploads['0'].Uploaded=1
    Update-CenmBoxHistory -Entry $entry -Uploaded 1 -State cancelled -ErrorMessage 'Cancelled after confirmed current file'
    $status.State='cancelled';$status.Message='Cancelled after current file';Save-Status
}else{
    Start-Sleep -Seconds 2
    $status.Uploads['0'].Uploaded=1
    Update-CenmBoxHistory -Entry $entry -Uploaded 1 -State completed
    $status.State='completed';$status.Index=1;Save-Status
}
