$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
$testRoot=Join-Path $root ('tests\results\audit-paging-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($testRoot)
$previous=$env:CENM_AUDIT_DATA_DIR
$env:CENM_AUDIT_DATA_DIR=Join-Path $testRoot 'data'
$flags=[Reflection.BindingFlags]'NonPublic,Instance'
$publicFlags=[Reflection.BindingFlags]'Public,Instance'
$assembly=[Reflection.Assembly]::LoadFrom((Join-Path $root 'dist\CENMAudit-v1.3.57.exe'))
$dialogType=$assembly.GetType('AuditHistoryDialog')
function New-Dialog([string[]]$Paths){return [Activator]::CreateInstance($dialogType,$flags,$null,[object[]]@($Paths,$true,$null),[Globalization.CultureInfo]::InvariantCulture)}
function Field($Object,[string]$Name){return $Object.GetType().GetField($Name,$flags).GetValue($Object)}
function Wait-Dialog($Dialog){
    $deadline=[datetime]::UtcNow.AddSeconds(12)
    do{[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 10;if([datetime]::UtcNow -gt $deadline){throw 'Audit paging timed out'}}
    while($dialogType.GetProperty('IsLoading',$flags).GetValue($Dialog,$null))
}
function Click-Button($Button){$null=[Windows.Forms.Button].GetMethod('OnClick',$flags).Invoke($Button,@([EventArgs]::Empty))}
$dialog=$null;$launcher=$null
try {
    $report=Join-Path $testRoot 'large.csv'
    $fixture=@(foreach($number in 1..237){[pscustomobject][ordered]@{
        Period='01/2020';DossierId=[string](90000000000000L+$number);DossierNumber=('HS-'+$number);NotaryNumber=$number.ToString('D6')
        UploadStatus=if($number -gt 200){'NOT_UPLOADED'}else{'UPLOADED'}
        ContentStatus=if($number -le 100){'REVIEW_DEFERRED'}elseif($number -le 200){'MATCH'}else{'NO_FILE'}
        SignatureStatus='NOT_REQUESTED';AttachmentNames=('long-attachment-'*100);AttachmentChecks='[]';Error='';DossierDate='02/01/2020'
    }})
    $fixture | Export-Csv -LiteralPath $report -Encoding UTF8 -NoTypeInformation
    $dialog=New-Dialog @($report);Wait-Dialog $dialog
    $grid=Field $dialog 'rows';$filter=Field $dialog 'filter';$chosen=Field $dialog 'chosen'
    Assert ($grid.Rows.Count -eq 50 -and (Field (Field $dialog 'session') 'Scanned') -eq 50) 'Audit parsed or displayed the whole CSV on opening'
    Assert ($grid.Rows[0].Cells[4].Value.Length -le 161 -and $grid.Rows[0].Tag.GetType().GetField('Attachments',$flags).GetValue($grid.Rows[0].Tag).Length -gt 1000) 'Long attachment preview lost its full detail'
    $grid.Rows[0].Cells[0].Value=$true
    $null=$dialogType.GetMethod('LoadNextPage',$flags).Invoke($dialog,@());Wait-Dialog $dialog
    $grid.Rows[55].Cells[0].Value=$true
    Assert ($grid.Rows.Count -eq 100 -and $chosen.Count -eq 2) 'Loading another Audit page lost selection'
    $filter.SelectedIndex=1;Wait-Dialog $dialog
    Assert ($grid.Rows.Count -eq 37 -and $chosen.Count -eq 2) 'Filter ignored unloaded rows or discarded selections'
    $null=$dialogType.GetMethod('SetSelection',$flags).Invoke($dialog,@($true))
    Assert ($chosen.Count -eq 39) 'Select loaded page selected the wrong dossiers'
    $null=$dialogType.GetMethod('SetSelection',$flags).Invoke($dialog,@($false))
    Assert ($chosen.Count -eq 0) 'Clear selection left hidden dossiers selected'
    $grid.Rows[0].Cells[0].Value=$true
    $selectedId=$grid.Rows[0].Tag.DossierId
    $filter.SelectedIndex=5;Wait-Dialog $dialog
    foreach($pageNumber in 1..4){$null=$dialogType.GetMethod('LoadNextPage',$flags).Invoke($dialog,@());Wait-Dialog $dialog}
    Assert ($grid.Rows.Count -eq 237 -and @($grid.Rows | ForEach-Object {$_.Tag.DossierId} | Select-Object -Unique).Count -eq 237) 'Audit pages lost or duplicated dossiers'
    $selectedRow=@($grid.Rows | Where-Object {$_.Tag.DossierId -eq $selectedId})[0]
    Assert ($selectedRow.Cells[0].Value -eq $true) 'An earlier selection was not restored when its page loaded'
    $filter.SelectedIndex=4;$filter.SelectedIndex=5;$filter.SelectedIndex=1;Wait-Dialog $dialog
    Assert ($grid.Rows.Count -eq 37) 'Stale Audit reader overwrote the most recent filter'
    Click-Button (Field $dialog 'retry')
    $selection=$dialogType.GetProperty('SelectedDossiers',$flags).GetValue($dialog,$null)
    Assert ($selection.Count -eq 1 -and $selection[0].DossierId -eq $selectedId) 'Retry selection included invisible, unselected dossiers'
    $dialog.Dispose();$dialog=$null

    $paths=@(foreach($number in 1..35){$path=Join-Path $testRoot ('report-'+$number+'.csv');[IO.File]::Copy((Join-Path $root 'release\audit-history\CENMAudit-20261208-125629.csv'),$path);$path})
    $dialog=New-Dialog $paths;Wait-Dialog $dialog
    Assert ((Field $dialog 'reports').Items.Count -eq 20) 'Report selector eagerly displayed every report'
    $null=$dialogType.GetMethod('LoadReportChoices',$flags).Invoke($dialog,@())
    Assert ((Field $dialog 'reports').Items.Count -eq 35) 'More reports omitted stored reports'
    $dialog.Dispose();$dialog=$null

    $shared=Join-Path $testRoot 'shared.csv';[IO.File]::Copy($report,$shared)
    $dialog=New-Dialog @($shared);Wait-Dialog $dialog
    [IO.File]::Delete($shared)
    $null=$dialogType.GetMethod('LoadNextPage',$flags).Invoke($dialog,@());Wait-Dialog $dialog
    Assert ((Field $dialog 'rows').Rows.Count -eq 100) 'Streaming history locked report files or lost its open reader'
    $dialog.Dispose();$dialog=$null

    $launcherType=$assembly.GetType('AuditLauncher')
    $launcher=$launcherType.GetConstructor($flags,$null,[type[]]@(),$null).Invoke(@())
    $session=$launcherType.GetMethod('AddSigningSession',$flags).Invoke($launcher,@('01/2020'))
    $messages=$session.GetType().GetField('Messages',$publicFlags).GetValue($session)
    foreach($number in 1..1005){$messages.Add([Collections.Generic.KeyValuePair[string,bool]]::new(('log-line-'+$number),$false))}
    Click-Button ($session.GetType().GetField('Details',$publicFlags).GetValue($session))
    $log=Field $launcher 'log'
    Assert ([regex]::Matches($log.Text,'log-line-').Count -eq 100 -and $log.Text.Contains('log-line-1005')) 'Opening session details rendered every old log line'
    Click-Button (Field $launcher 'olderLog')
    Assert ($log.Text.Contains('log-line-905') -and -not $log.Text.Contains('log-line-1005')) 'Older log page did not move back'
    $null=$launcherType.GetMethod('ShowSigningSessionProgress',$flags).Invoke($launcher,@($session,'CENMAUDIT|EVENT|newest-entry'))
    Assert (-not $log.Text.Contains('newest-entry')) 'New progress replaced an older log page being read'
    Click-Button (Field $launcher 'newestLog')
    Assert ($log.Text.Contains('newest-entry')) 'Latest log button did not restore live progress'
    'PASS: 50-row streaming; all 237 dossiers; selection across filters/pages; long-text previews retain details; stale readers ignored; 20-report chooser; shared-file reads; 100-line log pages.'
} finally {
    if($dialog){$dialog.Dispose()};if($launcher){$launcher.Dispose()}
    $env:CENM_AUDIT_DATA_DIR=$previous
    $resolved=[IO.Path]::GetFullPath($testRoot)
    $allowed=[IO.Path]::GetFullPath((Join-Path $root 'tests\results')).TrimEnd('\')+'\'
    if($resolved.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path $resolved -Leaf) -like 'audit-paging-*'){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
