$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$output=Join-Path $root 'dist/CENMParallel-v1.0.4.exe'
$compiler=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
$arguments=@('/nologo','/target:winexe','/platform:x64','/optimize+','/codepage:65001','/reference:System.Windows.Forms.dll','/reference:System.Drawing.dll','/reference:System.Security.dll','/reference:System.Web.Extensions.dll','/reference:Microsoft.VisualBasic.dll',"/out:$output")
foreach($file in @('CENMParallel.ps1','cenm_audit_resume.ps1','cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_audit.ps1','cenm_audit_token.ps1','cenm_errors.ps1')){$arguments+='/resource:'+(Join-Path $root $file)+','+$file}
$arguments+='/resource:'+(Join-Path $root '.cenm-driver/158.0.8127/chromedriver-win64/chromedriver.exe')+',chromedriver.exe'
$arguments+=Join-Path $PSScriptRoot 'ParallelLauncher.cs'
$arguments+=Join-Path $PSScriptRoot 'ParallelDashboard.cs'
$arguments+=Join-Path $root 'CenmChromeWindows.cs'
$arguments+=Join-Path $PSScriptRoot 'AuditResumeStore.cs'
& $compiler @arguments
if($LASTEXITCODE -ne 0){throw 'Build failed'}
[IO.File]::WriteAllText(($output+'.SHA256.txt'),(Get-FileHash $output -Algorithm SHA256).Hash+'  '+[IO.Path]::GetFileName($output))
