$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($entry in @(@('CENMAudit-v1.10.13.exe','1.10.13.0'),@('CENMScan-v1.1.50.exe','1.1.50.0'))){
    $binary=Join-Path $root ('dist/'+$entry[0])
    $assembly=[Reflection.Assembly]::LoadFile($binary)
    if($assembly.GetName().Version.ToString() -ne $entry[1]){throw 'Incorrect assembly version'}
    $expected=([IO.File]::ReadAllText($binary+'.SHA256.txt') -split '\s+')[0]
    if((Get-FileHash -LiteralPath $binary -Algorithm SHA256).Hash -ne $expected){throw 'Release checksum mismatch'}
    $checked=0
    foreach($name in $assembly.GetManifestResourceNames()){
        if($name -notmatch '\.(ps1|cs)$'){continue}
        $source=Join-Path $root ('legacy/cenm/'+$name)
        if(-not (Test-Path -LiteralPath $source)){throw "Missing source: $name"}
        $stream=$assembly.GetManifestResourceStream($name)
        $sha=[Security.Cryptography.SHA256]::Create()
        try{$actual=[BitConverter]::ToString($sha.ComputeHash($stream)).Replace('-','')}finally{$sha.Dispose();$stream.Dispose()}
        if($actual -ne (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash){throw "Embedded resource differs: $name"}
        $checked++
    }
    if($checked -eq 0 -or $assembly.GetManifestResourceNames() -notcontains 'cenm_dates.ps1'){throw 'Worker resources missing'}
    Write-Output "PASS: $($entry[0]), version, SHA256 and $checked embedded source resources."
}
