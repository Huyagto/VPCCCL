$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_history.ps1')
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
$previousHistory=$env:CENM_HISTORY_DIR
$previousData=$env:CENM_DATA_DIR
try {
    $env:CENM_HISTORY_DIR=$null
    $env:CENM_DATA_DIR=Join-Path $env:LOCALAPPDATA 'CENMScan'
    $expected=Join-Path $root 'CENMScan-backup\history'
    Assert ((Get-CenmHistoryDirectory) -eq $expected) 'Source run used local AppData instead of application history'
    $env:CENM_HISTORY_DIR='   '
    Assert ((Get-CenmHistoryDirectory) -eq $expected) 'Blank override hid application history'
    $env:CENM_HISTORY_DIR=Join-Path $root 'tests\results\custom-history'
    Assert ((Get-CenmHistoryDirectory) -eq $env:CENM_HISTORY_DIR) 'Explicit history override was ignored'

    $types=Add-Type -Path (Join-Path $root 'release\Launcher.cs') -ReferencedAssemblies System.Windows.Forms -PassThru
    $launcher=$types | Where-Object Name -eq Launcher
    $resolver=$launcher.GetMethod('GetHistoryDirectory',[Reflection.BindingFlags]'NonPublic,Static')
    $dataResolver=$launcher.GetMethod('GetDataDirectory',[Reflection.BindingFlags]'NonPublic,Static')
    Assert ($null -ne $resolver) 'Launcher history resolver missing'
    $cases=@(
        @{Exe=(Join-Path $root 'dist\CENMScan.exe');Expected=$expected},
        @{Exe=(Join-Path $root 'CENMScan.exe');Expected=$expected},
        @{Exe='Y:\Moved Scan\DIST\CENMScan.exe';Expected='Y:\Moved Scan\CENMScan-backup\history'},
        @{Exe='Z:\Moved Scan\CENMScan.exe';Expected='Z:\Moved Scan\CENMScan-backup\history'}
    )
    foreach($case in $cases){
        $actual=$resolver.Invoke($null,@([string]$case.Exe))
        Assert ($actual -eq $case.Expected) ('Wrong packaged history path for '+$case.Exe+': '+$actual)
        Assert ($dataResolver.Invoke($null,@([string]$case.Exe)) -eq (Split-Path $case.Expected -Parent)) 'Scan data did not follow the application directory'
    }
    'PASS: source history ignores AppData; explicit override; EXE paths in dist/root and across drives.'
} finally {
    $env:CENM_HISTORY_DIR=$previousHistory
    $env:CENM_DATA_DIR=$previousData
}
