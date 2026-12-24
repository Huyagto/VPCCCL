$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$dir=Join-Path $PSScriptRoot ('results/retry-entry-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($dir)
foreach($name in @('CENMAudit.ps1','cenm_audit.ps1','cenm_runtime.ps1','cenm_audit_resume.ps1')){Copy-Item (Join-Path (Join-Path $root 'legacy/cenm') $name) (Join-Path $dir $name)}
$stub=@'
param($Audit,$AuditCredential,$CredentialPath,$AuditChromeControl)
. (Join-Path $PSScriptRoot 'cenm_runtime.ps1')
. (Join-Path $PSScriptRoot 'cenm_audit.ps1')
function Invoke-CenmReadWithRecovery {param($Operation) & $Operation}
function Set-CenmAuditPeriod {return @{page=1;total=1;rows=@(@{id='101';number='HS101';date='02/07/2022'},@{id='102';number='HS102';date='02/07/2022'})}}
function Invoke-CenmAuditDossier {
 param($Row,$Result,[string[]]$RetryAttachmentNames)
 @{Id=$Row.id;Names=@($RetryAttachmentNames)}|ConvertTo-Json -Compress|Set-Content (Join-Path $PSScriptRoot 'observed.json') -Encoding UTF8
 $Result.UploadStatus='UPLOADED';$Result.ContentStatus='NOT_REQUIRED';$Result.SignatureStatus='SIGNED'
 $Result.AttachmentNames=$RetryAttachmentNames -join ' | ';$Result.AttachmentChecks=ConvertTo-Json -InputObject @($RetryAttachmentNames|ForEach-Object {@{Name=$_;SignatureStatus='SIGNED';TargetedRetry=$true}}) -Compress
}
Invoke-CenmAudit -SessionId fixture -DownloadDirectory $PSScriptRoot @Audit
'@
[IO.File]::WriteAllText((Join-Path $dir 'cenm_webdriver.ps1'),$stub,[Text.UTF8Encoding]::new($true))
$info=[Diagnostics.ProcessStartInfo]::new();$info.FileName=Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
$info.Arguments='-NoProfile -STA -ExecutionPolicy Bypass -File "'+(Join-Path $dir 'CENMAudit.ps1')+'" -FromYear 2022 -ToYear 2022 -ReadCredentialFromStdin -ReadRetrySelectionFromStdin -SignOnly'
$info.UseShellExecute=$false;$info.CreateNoWindow=$true;$info.RedirectStandardInput=$true;$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true;$info.EnvironmentVariables['CENM_AUDIT_DATA_DIR']=Join-Path $dir 'data'
$process=[Diagnostics.Process]::Start($info)
try{
 $process.StandardInput.WriteLine('fixture-account');$process.StandardInput.WriteLine('fixture-secret');$process.StandardInput.WriteLine('')
 $process.StandardInput.WriteLine('[{"DossierId":"101","DossierNumber":"HS101","Period":"07/2022","DossierDate":"02/07/2022","RetryAttachmentNames":["B.pdf"]}]');$process.StandardInput.Close()
 $output=$process.StandardOutput.ReadToEnd();$errorText=$process.StandardError.ReadToEnd();$process.WaitForExit()
 if($process.ExitCode -ne 0){throw $errorText}
 $record=Get-Content (Join-Path $dir 'observed.json') -Raw|ConvertFrom-Json
 if($record.Id -ne '101' -or ($record.Names -join ',') -ne 'B.pdf'){throw 'Actual stdin entrypoint or period grouping widened the selected file/dossier'}
 'PASS: actual child PowerShell credential/selection entrypoint preserves target dossier, month and selected filename through Invoke-CenmAudit. No server, Chrome or signatures.'
}finally{if(-not $process.HasExited){$process.Kill()};$process.Dispose()}
