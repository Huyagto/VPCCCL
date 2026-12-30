$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$modulePath=if($env:VPCC_TEST_MODULE_PATH){$env:VPCC_TEST_MODULE_PATH}else{Join-Path $root 'release/.build-temp/office-cenm/OfficeCenm.dll'}
foreach($binary in @([IO.Path]::GetFullPath($modulePath))){
    $assembly=[Reflection.Assembly]::LoadFile($binary)
    if($assembly.GetType('OfficeCenmBridge') -eq $null -or $assembly.EntryPoint -ne $null){throw 'Expected internal Office DLL, not standalone executable'}
    if(@($assembly.GetManifestResourceNames()|Where-Object{$_ -match 'audit-history|\.csv$|credentials|login\.xml'}).Count){throw 'Private data embedded in module'}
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
    foreach($name in @('cenm_scan_state.ps1','cenm_scan_queue_ui.ps1','click_login.ps1','CENMAudit.ps1','cenm_audit_token.ps1','cenm_audit_journal.ps1')){
        if($assembly.GetManifestResourceNames() -notcontains $name){throw "Missing module function: $name"}
    }
    Write-Output "PASS: internal Office DLL, no private histories and $checked embedded source resources."
}
