$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$test=Join-Path $PSScriptRoot ('results/legacy-completion-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$exe=Join-Path $root 'dist/CENMAudit-v1.7.0.exe'
if(-not (Test-Path $exe)){$exe=(Get-ChildItem (Join-Path $root 'release/archive') -Recurse -Filter 'CENMAudit-v1.7.0.exe'|Select-Object -First 1).FullName}
$assembly=[Reflection.Assembly]::LoadFile($exe)
foreach($module in @('cenm_runtime.ps1','cenm_audit.ps1','cenm_audit_resume.ps1')){
 $reader=[IO.StreamReader]::new($assembly.GetManifestResourceStream($module))
 try{[IO.File]::WriteAllText((Join-Path $test $module),$reader.ReadToEnd(),[Text.UTF8Encoding]::new($true))}finally{$reader.Dispose()}
 . (Join-Path $test $module)
}
# Reuse exactly the same three-page, six-dossier fault model as the current regression.
$fixture=[IO.File]::ReadAllText((Join-Path $PSScriptRoot 'audit_completion_retry.ps1'))
$begin=$fixture.IndexOf('$test=');$end=$fixture.IndexOf('$failed=$false')
$literalRoot="'"+$PSScriptRoot.Replace("'","''")+"'"
. ([scriptblock]::Create($fixture.Substring($begin,$end-$begin).Replace('$PSScriptRoot',$literalRoot)))
Invoke-CenmAudit fixture -FromYear 2020 -ToYear 2020 -FirstMonth 5 -LastMonth 5 -ReportPath $report -DownloadDirectory $test -Resume -SignOnly
$saved=Read-CenmStatusSnapshot ($report+'.progress')
if($saved.State -ne 'running' -or $saved.Totals.FailedFiles -ne 1){throw 'The legacy fault reproduction no longer matches the original defect'}
'PASS: packaged 1.7.0 returned normally to its queue despite 1 unconfirmed file and an unfinished checkpoint in the same six-dossier model. The current audit_completion_retry.ps1 requires recovery of that file before successful return. No real signatures.'
