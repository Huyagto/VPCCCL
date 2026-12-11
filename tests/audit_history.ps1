$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'cenm_audit.ps1')
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
function Wait-AuditHistory($Dialog,$Type){
    $deadline=[datetime]::UtcNow.AddSeconds(10)
    do{[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 10;if([datetime]::UtcNow -gt $deadline){throw 'Audit history loading timed out'}}
    while($Type.GetProperty('IsLoading',[Reflection.BindingFlags]'NonPublic,Instance').GetValue($Dialog,$null))
}
$previousDirectory=$env:CENM_AUDIT_DATA_DIR
$previousData=$env:CENM_DATA_DIR
$testRoot=Join-Path $env:TEMP ('cenm-audit-history-'+[guid]::NewGuid().ToString('N'))
try {
    $env:CENM_AUDIT_DATA_DIR=$null
    $env:CENM_DATA_DIR=Join-Path $env:LOCALAPPDATA 'CENMAudit'
    Assert ((Get-CenmAuditDataDirectory) -eq (Join-Path $root 'CENMAudit')) 'Source Audit history still depends on AppData'
    $exe=Join-Path $root 'dist\CENMAudit-v1.3.57.exe'
    $assembly=[Reflection.Assembly]::LoadFrom($exe)
    $storeType=$assembly.GetType('AuditHistoryStore')
    $instanceFlags=[Reflection.BindingFlags]'NonPublic,Instance'
    $staticFlags=[Reflection.BindingFlags]'NonPublic,Static'
    $resolver=$storeType.GetMethod('GetDataDirectory',$staticFlags)
    Assert ($resolver.Invoke($null,@([string]$exe)) -eq (Join-Path $root 'CENMAudit')) 'Packaged Audit history used the wrong directory'
    Assert ($resolver.Invoke($null,@('Y:\Moved App\DIST\CENMAudit.exe')) -eq 'Y:\Moved App\CENMAudit') 'History did not follow EXE to another drive'
    $constructor=$storeType.GetConstructor($instanceFlags,$null,[type[]]@([string]),$null)
    $store=$constructor.Invoke(@([string](Join-Path $testRoot 'app\dist\CENMAudit.exe')))
    $reports=[string]$storeType.GetProperty('ReportDirectory',$instanceFlags).GetValue($store,$null)
    $import=$storeType.GetMethod('ImportReport',$instanceFlags)
    $recent=$storeType.GetMethod('RecentReports',$instanceFlags)
    $seed=$storeType.GetMethod('ImportBundledReports',$instanceFlags)
    $read=$assembly.GetType('AuditHistoryDialog').GetMethod('ReadReport',$staticFlags)

    $null=$seed.Invoke($store,@($assembly))
    $seedPath=Join-Path $reports 'CENMAudit-20261208-125629.csv'
    Assert (Test-Path -LiteralPath $seedPath) 'Bundled report was not installed into app history'
    $fixture=Join-Path $root 'release\audit-history\CENMAudit-20261208-125629.csv'
    Assert ((Get-FileHash -LiteralPath $seedPath).Hash -eq (Get-FileHash -LiteralPath $fixture).Hash) 'Bundled report content changed'
    $rows=$read.Invoke($null,@([string]$seedPath))
    Assert ($rows.Count -eq 79) 'Bundled report did not expose all 79 dossiers in app history'
    $category=$assembly.GetType('AuditHistoryRow').GetField('Category',$instanceFlags)
    $pending=@($rows | Where-Object {$category.GetValue($_) -eq 'Chưa đối chiếu PDF'})
    Assert ($pending.Count -eq 78) 'Imported report lost the pending PDF filter'
    $null=$seed.Invoke($store,@($assembly))
    Assert (@($recent.Invoke($store,$null)).Count -eq 1) 'Opening the app twice duplicated bundled history'

    $incoming=Join-Path $testRoot 'incoming'
    $null=[IO.Directory]::CreateDirectory($incoming)
    $source=Join-Path $incoming 'old-report.csv'
    [IO.File]::Copy($fixture,$source)
    $imported=[string]$import.Invoke($store,@([string]$source))
    Assert ($imported -eq (Join-Path $reports 'old-report.csv')) 'CSV was not copied into app history'
    Assert ($import.Invoke($store,@([string]$source)) -eq $imported) 'Importing the same report created a duplicate'
    [IO.File]::WriteAllText($source,([IO.File]::ReadAllText($fixture).Replace('REVIEW_DEFERRED','MATCH')),[Text.UTF8Encoding]::new($true))
    $changed=[string]$import.Invoke($store,@([string]$source))
    Assert ($changed -ne $imported) 'A different report with the same name overwrote history'
    Assert ((Get-FileHash -LiteralPath $imported).Hash -eq (Get-FileHash -LiteralPath $fixture).Hash) 'Original imported history was overwritten'
    [IO.File]::Delete($source)
    $reopened=$constructor.Invoke(@([string](Join-Path $testRoot 'app\dist\CENMAudit.exe')))
    Assert (@($recent.Invoke($reopened,$null)).Count -eq 3) 'App history depended on the original external CSV'
    $bad=Join-Path $incoming 'invalid.csv'
    [IO.File]::WriteAllText($bad,'unrelated,data')
    $rejected=$false
    try{$null=$import.Invoke($store,@([string]$bad))}catch{$rejected=$true}
    Assert ($rejected -and -not (Test-Path -LiteralPath (Join-Path $reports 'invalid.csv'))) 'Invalid CSV entered app history'
    foreach($number in 1..31){[IO.File]::Copy($fixture,(Join-Path $reports ('report-'+$number+'.csv')))}
    Assert (@($recent.Invoke($store,$null)).Count -eq 34) 'App hid reports beyond the old 30-report limit'

    $env:CENM_AUDIT_DATA_DIR=Join-Path $testRoot 'custom'
    $configured=[IO.Path]::GetFullPath($env:CENM_AUDIT_DATA_DIR)
    Assert ((Get-CenmAuditDataDirectory) -eq $configured) 'Source Audit ignored explicit data directory'
    Assert ($resolver.Invoke($null,@([string]$exe)) -eq $configured) 'EXE and source used different override paths'
    $path=New-CenmAuditReportPath
    Assert ((Split-Path $path -Parent) -eq (Join-Path $configured 'BaoCao')) 'New source reports were saved outside app history'
    $cachePath=Join-Path (Get-CenmAuditDataDirectory) 'checks-fixture.jsonl'
    $cache=Open-CenmAuditCheckCache $cachePath
    $key='A'*64
    Save-CenmAuditCheckCache -Cache $cache -Key $key -Check @{Status='MATCH';Numbers=@('000001')}
    $dossier=@{id='20200102000407';number='1/01-20/1VPCCCL'}
    Update-CenmAuditSignedDossier -Cache $cache -Row $dossier -Number '000001' -Checks @(@{Name='fixture.pdf';SignatureStatus='SIGNED'})
    $reloaded=Open-CenmAuditCheckCache $cachePath
    Assert ($reloaded.Records[$key].Number -eq '000001' -and $reloaded.Signed.Count -eq 1) 'PDF/signature history did not persist in the application folder'

    $form=$null;$dialog=$null
    try {
        $launcherType=$assembly.GetType('AuditLauncher')
        $form=$launcherType.GetConstructor($instanceFlags,$null,[type[]]@(),$null).Invoke(@())
        foreach($property in @('CredentialFile','TokenPinFile')) {
            $saved=[string]$launcherType.GetProperty($property,$instanceFlags).GetValue($form,$null)
            Assert ((Split-Path $saved -Parent) -eq $configured) ('App still stored '+$property+' outside its folder')
        }
        $defaultReport=$launcherType.GetField('reportPath',$instanceFlags).GetValue($form)
        Assert ((Split-Path $defaultReport.Text -Parent) -eq (Join-Path $configured 'BaoCao')) 'App screen defaulted to a report outside its history'
        $stored=Join-Path $configured 'BaoCao\CENMAudit-20261208-125629.csv'
        $dialogType=$assembly.GetType('AuditHistoryDialog')
        $dialog=[Activator]::CreateInstance($dialogType,$instanceFlags,$null,[object[]]@([string[]]@($stored),$true,$null),[Globalization.CultureInfo]::InvariantCulture)
        $grid=$dialogType.GetField('rows',$instanceFlags).GetValue($dialog)
        $filter=$dialogType.GetField('filter',$instanceFlags).GetValue($dialog)
        $more=$dialogType.GetField('moreRows',$instanceFlags).GetValue($dialog)
        Wait-AuditHistory $dialog $dialogType
        Assert ($grid.Rows.Count -eq 50) 'App history eagerly loaded the whole report'
        $null=$dialogType.GetMethod('LoadNextPage',$instanceFlags).Invoke($dialog,@())
        Wait-AuditHistory $dialog $dialogType
        Assert ($grid.Rows.Count -eq 79) 'App history screen did not display the bundled dossiers'
        $filter.SelectedIndex=4
        Wait-AuditHistory $dialog $dialogType
        Assert ($grid.Rows.Count -eq 50) 'Filtered history eagerly loaded every matching dossier'
        $null=$dialogType.GetMethod('LoadNextPage',$instanceFlags).Invoke($dialog,@())
        Wait-AuditHistory $dialog $dialogType
        Assert ($grid.Rows.Count -eq 78) 'Pending PDF filter displayed the wrong dossiers'
        $filter.SelectedIndex=1
        Wait-AuditHistory $dialog $dialogType
        Assert ($grid.Rows.Count -eq 1) 'Missing attachment filter displayed the wrong dossiers'
    } finally {
        if($dialog){$dialog.Dispose()}
        if($form){$form.Dispose()}
    }
    'PASS: portable Audit history; bundled 79 dossiers and UI filters; persistent CSV import; duplicate/conflict protection; invalid CSV rejection; all reports retained; PDF/signature cache; source/EXE path agreement.'
} finally {
    $env:CENM_AUDIT_DATA_DIR=$previousDirectory
    $env:CENM_DATA_DIR=$previousData
    $resolved=[IO.Path]::GetFullPath($testRoot)
    $tempRoot=[IO.Path]::GetFullPath($env:TEMP).TrimEnd('\')+'\'
    if($resolved.StartsWith($tempRoot,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path $resolved -Leaf) -like 'cenm-audit-history-*') { Remove-Item -LiteralPath $resolved -Recurse -Force }
}
