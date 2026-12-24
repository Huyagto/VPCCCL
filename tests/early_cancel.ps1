$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
function Assert($Value,$Message){if(-not $Value){throw $Message}}
$oldData=$env:CENM_DATA_DIR;$oldCancel=$env:CENM_CANCEL_FILE;$oldLog=$env:CENM_LOG_DIR;$oldRun=$env:CENM_RUN_LOG
$testRoot=Join-Path $env:TEMP ('cenm-early-cancel-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $testRoot
$scan=Join-Path $testRoot 'THUNG 137 - 22.09.2023';$null=New-Item -ItemType Directory -Path $scan
[IO.File]::WriteAllText((Join-Path $scan '0014-007414-2023-VB.pdf'),'fixture')
$queue=Join-Path $testRoot 'queue.xml';$login=Join-Path $testRoot 'login.xml';$status=Join-Path $testRoot 'status.json';$cancel=Join-Path $testRoot 'cancel.request'
@([pscustomobject]@{SoThung='137';Name='THUNG 137';Path=$scan;NgayBatDau='22/09/2023';NgayKetThuc='22/09/2023'})|Export-Clixml -LiteralPath $queue
(New-Object Management.Automation.PSCredential('FIXTURE_USER',(ConvertTo-SecureString 'fixture-password' -AsPlainText -Force)))|Export-Clixml -LiteralPath $login
[IO.File]::WriteAllText($cancel,'cancel')
try{
    $env:CENM_DATA_DIR=$testRoot;$env:CENM_CANCEL_FILE=$cancel;$env:CENM_LOG_DIR=(Join-Path $testRoot 'logs');$env:CENM_RUN_LOG=''
    $driverBefore=@(Get-Process chromedriver -ErrorAction SilentlyContinue|ForEach-Object Id)
    & (Join-Path $root 'legacy/cenm/click_login.ps1') -QueuePath $queue -CredentialPath $login -StatusPath $status
    Assert ([IO.File]::Exists($status)) 'Early cancellation did not write status'
    $result=[IO.File]::ReadAllText($status)|ConvertFrom-Json
    Assert ($result.State -eq 'cancelled') 'Early cancellation was not classified as cancelled'
    $newDrivers=@(Get-Process chromedriver -ErrorAction SilentlyContinue|Where-Object{$driverBefore -notcontains $_.Id})
    Assert ($newDrivers.Count -eq 0) 'Early cancellation launched ChromeDriver'
    'PASS: cancellation before browser startup exits cleanly and writes cancelled status.'
}finally{$env:CENM_DATA_DIR=$oldData;$env:CENM_CANCEL_FILE=$oldCancel;$env:CENM_LOG_DIR=$oldLog;$env:CENM_RUN_LOG=$oldRun}
