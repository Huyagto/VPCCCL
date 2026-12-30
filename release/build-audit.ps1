$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$buildTemporary = Join-Path $PSScriptRoot '.build-temp'
$null = [IO.Directory]::CreateDirectory($buildTemporary)
$env:TEMP = $buildTemporary
$env:TMP = $buildTemporary
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$build = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'driver-build.txt') -Raw).Trim()
$driver = Join-Path $root ".cenm-driver/$build/chromedriver-win64/chromedriver.exe"
$dist = Join-Path $root 'dist'
$null = New-Item -ItemType Directory -Path $dist -Force
$outputName = 'CENMAudit-v1.10.13.exe'
$output = Join-Path $dist $outputName
$arguments = @('/nologo','/define:CENM_UNIFIED','/main:AuditLauncher', '/target:winexe', '/platform:x64', '/optimize+', '/codepage:65001',
    '/reference:System.Windows.Forms.dll', '/reference:System.Drawing.dll', '/reference:System.Security.dll',
    '/reference:System.Web.Extensions.dll', '/reference:Microsoft.VisualBasic.dll', "/out:$output")
foreach ($file in @('CENMAudit.ps1','CenmOriginTunnel.cs','cenm_multibrowser.ps1','cenm_audit.ps1','cenm_audit_token.ps1','cenm_webdriver.ps1','cenm_audit_retry.ps1','cenm_audit_journal.ps1',
    'cenm_audit_refresh.ps1','CENMReader.ps1','cenm_prefetch.ps1','cenm_audit_resume.ps1','cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_ui.ps1','cenm_client.ps1',
    'cenm_client_jobs.ps1','cenm_client_rows.ps1','cenm_windows.ps1','CenmChromeWindows.cs','cenm_history.ps1','cenm_errors.ps1')) {
    $arguments += '/resource:' + (Join-Path (Join-Path $root 'legacy/cenm') $file) + ',' + $file
}
$arguments += "/resource:$driver,chromedriver.exe"
$arguments += '/resource:' + (Join-Path $root 'legacy/cenm/CenmHistoryReader.cs') + ',CenmHistoryReader.cs'
$arguments += '/resource:' + (Join-Path $PSScriptRoot 'driver-build.txt') + ',driver-build.txt'
foreach ($report in Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'audit-history') -Filter '*.csv' -File) {
    $arguments += '/resource:' + $report.FullName + ',audit-history.' + $report.Name
}
$arguments += Join-Path $PSScriptRoot 'AuditLauncher.cs'
$arguments += Join-Path $PSScriptRoot 'PinPermissions.cs'
$arguments += Join-Path $PSScriptRoot 'AuditHistoryDialog.cs'
$arguments += Join-Path $PSScriptRoot 'AuditHistoryQuery.cs'
$arguments += Join-Path $PSScriptRoot 'HistoryRetry.cs'
$arguments += Join-Path $PSScriptRoot 'ProgressPreview.cs'
$arguments += Join-Path $PSScriptRoot 'AuditRetryControls.cs'
$arguments += Join-Path $PSScriptRoot 'AuditCompletion.cs'
$arguments += Join-Path $PSScriptRoot 'AuditHistoryStore.cs'
$arguments += Join-Path $root 'legacy/cenm/CenmChromeWindows.cs'
$arguments += Join-Path $PSScriptRoot 'UnifiedAudit.cs'
$arguments += Join-Path $PSScriptRoot 'MultiBrowserSigning.cs'
$arguments += Join-Path $PSScriptRoot 'BrowserPlan.cs'
$arguments += Join-Path $PSScriptRoot 'ConfiguredReaders.cs'
$arguments += Join-Path $PSScriptRoot 'AuditResumeStore.cs'
$arguments += Join-Path $PSScriptRoot 'AheadReaders.cs'
& $compiler @arguments
if ($LASTEXITCODE -ne 0) { throw 'CENMAudit build failed.' }
$hash = (Get-FileHash -LiteralPath $output -Algorithm SHA256).Hash
[IO.File]::WriteAllText("$output.SHA256.txt", "$hash  $outputName" + [Environment]::NewLine)
Write-Output "Built: $output"
