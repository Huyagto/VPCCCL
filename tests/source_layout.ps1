$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$source = Join-Path $root 'legacy\cenm'
foreach ($name in @('CENM_DATA_DIR','CENM_AUDIT_DATA_DIR','CENM_HISTORY_DIR')) {
    Set-Item -LiteralPath ('Env:'+$name) -Value ''
}
. (Join-Path $source 'cenm_runtime.ps1')
. (Join-Path $source 'cenm_audit.ps1')
. (Join-Path $source 'cenm_history.ps1')
if ((Get-CenmWorkspaceRoot) -ne $root) { throw 'Wrong workspace root after source move.' }
if ((Get-CenmDataDirectory) -ne (Join-Path $root 'CENMScan-backup')) { throw 'Scan data would move.' }
if ((Get-CenmAuditDataDirectory) -ne (Join-Path $root 'CENMAudit')) { throw 'Audit data would move.' }
if ((Get-CenmHistoryDirectory) -ne (Join-Path $root 'CENMScan-backup\history')) { throw 'Scan history would move.' }
foreach ($file in Get-ChildItem -LiteralPath $root -File) {
    if ($file.Extension -in '.ps1','.cs' -or $file.Name -eq 'VERSION') { throw ('Loose source file: '+$file.Name) }
}
foreach ($name in @('build.ps1','build-audit.ps1')) {
    $text = [IO.File]::ReadAllText((Join-Path $root ('release\'+$name)))
    foreach ($match in [regex]::Matches($text, "['"" ]([A-Za-z0-9_-]+\.(?:ps1|cs))['"" ]")) {
        $file = $match.Groups[1].Value
        if (-not (Test-Path -LiteralPath (Join-Path $source $file)) -and -not (Test-Path -LiteralPath (Join-Path $root ('release\'+$file)))) {
            throw ('Missing build input: '+$file)
        }
    }
}
'PASS: root contains no loose legacy sources; Scan/Audit/history roots unchanged; current build inputs exist. No build, upload or signature.'
