$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
$testRoot=Join-Path $env:TEMP ('cenm-client-concurrency-'+[guid]::NewGuid().ToString('N'))
$null=New-Item -ItemType Directory -Path $testRoot
$saved=@{};foreach($name in @('CENM_DATA_DIR','CENM_RUN_LOG','CENM_LOG_DIR','CENM_SHARED_ROW_LOCK_DIR')){$saved[$name]=[Environment]::GetEnvironmentVariable($name)}
try{
    $env:CENM_SHARED_ROW_LOCK_DIR=Join-Path $testRoot 'locks'
    $guard=Enter-CenmUploadRowLock 'shared-dossier'
    $other=Enter-CenmUploadRowLock 'different-dossier' -WaitSeconds 0
    $other.Dispose()
    $entry=Join-Path $testRoot 'probe.ps1'
    $text='$ErrorActionPreference=''Stop''; . '''+(Join-Path $root 'legacy/cenm/cenm_runtime.ps1').Replace("'","''")+'''; try{$lock=Enter-CenmUploadRowLock ''shared-dossier'' -WaitSeconds 0;$lock.Dispose();''acquired''|Set-Content (Join-Path $PSScriptRoot ''result.txt'')}catch{''blocked''|Set-Content (Join-Path $PSScriptRoot ''result.txt'')}'
    [IO.File]::WriteAllText($entry,$text,[Text.UTF8Encoding]::new($true))
    foreach($expected in @('blocked','acquired')){
        if($expected -eq 'acquired'){$guard.Dispose()}
        $probe=Start-Process -FilePath (Join-Path $PSHOME 'powershell.exe') -ArgumentList ('-NoProfile -ExecutionPolicy Bypass -File "'+$entry+'"') -WindowStyle Hidden -PassThru
        $null=$probe.Handle
        if(-not $probe.WaitForExit(15000)){throw 'Lock probe timed out'}
        if(([IO.File]::ReadAllText((Join-Path $testRoot 'result.txt'))).Trim() -ne $expected){throw 'Cross-process dossier lock failed'}
        $probe.Dispose()
    }
    $env:CENM_DATA_DIR=$testRoot;$env:CENM_RUN_LOG='';$script:CenmLogPath=$null
    $env:CENM_LOG_DIR=Join-Path $testRoot 'run1\logs';Initialize-CenmRuntime
    $firstReport=$script:CenmReportDirectory
    $env:CENM_RUN_LOG='';$script:CenmLogPath=$null;$env:CENM_LOG_DIR=Join-Path $testRoot 'run2\logs';Initialize-CenmRuntime
    if($firstReport -eq $script:CenmReportDirectory){throw 'Parallel reports share a directory'}
    'PASS: separate processes exclude same dossier, unrelated dossiers remain concurrent, lock released after completion, CSV/log directories isolated.'
}finally{if($guard){$guard.Dispose()};foreach($name in $saved.Keys){[Environment]::SetEnvironmentVariable($name,$saved[$name])}}
