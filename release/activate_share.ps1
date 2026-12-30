$ErrorActionPreference = 'Stop'
if ($env:COMPUTERNAME -ine 'PC-SCAN') { throw 'Run this command on PC-SCAN, the computer that stores the shared folder.' }
$share = Get-SmbShare -Name 'scan_2025'
$folder = Join-Path $share.Path 'VPCCOffice'
$exe = Join-Path $folder 'VPCCOffice-v1.3.0.exe'
if (-not (Test-Path -LiteralPath $exe)) { throw 'Office executable is missing from the local share folder.' }
$connection = Join-Path $folder 'office-connection.json'
if (-not (Test-Path -LiteralPath $connection)) {
    $source = Join-Path $folder 'DU-LIEU-CHO-KICH-HOAT'
    if (-not (Test-Path -LiteralPath $source)) {
        Expand-Archive -LiteralPath (Join-Path $folder 'DU-LIEU-CHO-KICH-HOAT.zip') -DestinationPath $source
    }
    $manifest = Get-Content -LiteralPath (Join-Path $source 'snapshot-sha256.json') -Raw -Encoding UTF8 | ConvertFrom-Json
    foreach ($entry in $manifest.PSObject.Properties) {
        $target = [IO.Path]::GetFullPath((Join-Path $source $entry.Name))
        if (-not $target.StartsWith(([IO.Path]::GetFullPath($source).TrimEnd('\')+'\'),[StringComparison]::OrdinalIgnoreCase)) { throw 'Snapshot path is outside the source folder.' }
        if ((Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash -ine $entry.Value) { throw 'Snapshot file checksum mismatch.' }
    }
    $arguments = @('--prepare-shared','--folder',('"'+$folder+'"'),'--source',('"'+$source+'"'),'--legacy-root',('"'+(Join-Path $source 'cenm')+'"'),'--share-path','"\\PC-SCAN\scan_2025\VPCCOffice"')
    $prepare = Start-Process -FilePath $exe -ArgumentList $arguments -WindowStyle Hidden -PassThru -Wait
    if ($prepare.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $connection)) { throw 'Shared data preparation failed. Original snapshot is preserved.' }
}
# This uses the local disk path on PC-SCAN. Clients never open SQLite over SMB.
Start-Process -FilePath $exe -ArgumentList @('--serve','--folder',('"'+$folder+'"')) -WindowStyle Hidden
Write-Output 'Data service started. If needed, an administrator must allow TCP 8765 from LocalSubnet on the private office network.'
