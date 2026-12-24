$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$root=Split-Path $PSScriptRoot -Parent
$a=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.8.2.exe'))
$flags=[Reflection.BindingFlags]'Instance,Static,Public,NonPublic';$t=$a.GetType('AuditHistoryDialog')
$test=Join-Path $PSScriptRoot ('results/history-filters-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
function Make-Row($Id,$Year,$Month,$Files){[pscustomobject]@{Year=$Year;Period=('{0:D2}/{1}' -f $Month,$Year);Page=1;DossierId=[string]$Id;DossierNumber=('HS'+$Id);NotaryNumber=[string]$Id;UploadStatus='UPLOADED';ContentStatus='NOT_REQUIRED';SignatureStatus='SEE_ATTACHMENT_CHECKS';AttachmentNames=($Files.Name -join ' | ');AttachmentChecks=(ConvertTo-Json -InputObject @($Files) -Compress);Error='';DossierDate=('02/{0:D2}/{1}' -f $Month,$Year)}}
$base=Join-Path $test 'report.csv'
$legacy=Make-Row 202 2022 7 @(@{Name='C.pdf';SignatureStatus='NOT_REQUESTED'});$legacy.Period='2022'
@(Make-Row 101 2020 9 @(@{Name='A.pdf';SignatureStatus='SIGNED'},@{Name='B.pdf';SignatureStatus='SIGN_UNCONFIRMED'});$legacy;Make-Row 303 2024 1 @(@{Name='D.pdf';SignatureStatus='ALREADY_SIGNED'}))|Export-Csv $base -NoTypeInformation -Encoding UTF8
$progress=Join-Path $test ('progress/'+('A'*32)+'/sign/2020-01-2020-01');$null=[IO.Directory]::CreateDirectory($progress);$done=Join-Path $progress 'done.csv'
Make-Row 404 2020 1 @(@{Name='Done.pdf';SignatureStatus='SIGNED'})|Export-Csv $done -NoTypeInformation -Encoding UTF8
[IO.File]::WriteAllText(($done+'.progress.s001.json'),'{"State":"completed","Count":1}')
$partialFolder=Join-Path $test ('progress/'+('A'*32)+'/sign/2020-09-2020-09');$null=[IO.Directory]::CreateDirectory($partialFolder);$partial=Join-Path $partialFolder 'partial.csv'
Make-Row 101 2020 9 @(@{Name='A.pdf';SignatureStatus='SIGNED'},@{Name='B.pdf';SignatureStatus='SIGN_UNCONFIRMED'})|Export-Csv $partial -NoTypeInformation -Encoding UTF8
[IO.File]::SetLastWriteTimeUtc($partial,[datetime]::UtcNow.AddMinutes(-5));[IO.File]::WriteAllText(($partial+'.progress.s001.json'),'{"State":"running"}')
$dialog=[Activator]::CreateInstance($t,$flags,$null,[object[]]@([string[]]@($base,$done,$partial),$true,$null),[Globalization.CultureInfo]::InvariantCulture)
function Field($Name){$t.GetField($Name,$flags).GetValue($dialog)}
function Wait-Load {
 $deadline=[datetime]::UtcNow.AddSeconds(10)
 do{[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 10;if([datetime]::UtcNow -gt $deadline){throw 'History filter timeout'}}while($t.GetProperty('IsLoading',$flags).GetValue($dialog,$null))
}
try{
 Wait-Load;$grid=Field rows
 if($grid.Rows.Count -ne 5){throw "Default all-history omitted older years or file rows: $($grid.Rows.Count)"}
 (Field yearFilter).SelectedItem='2020';Wait-Load;if($grid.Rows.Count -ne 3){throw 'Year 2020 not visible'}
 (Field monthFilter).SelectedIndex=9;Wait-Load;if($grid.Rows.Count -ne 2){throw 'Month filter failed'}
 (Field filter).SelectedIndex=6;Wait-Load;if($grid.Rows.Count -ne 1 -or $grid.Rows[0].Tag.GetType().GetField('Attachments',$flags).GetValue($grid.Rows[0].Tag) -ne 'B.pdf'){throw 'Failed file filter included a signed sibling'}
 $grid.Rows[0].Cells[0].Value=$true
 $chosen=Field chosen
 $invokeArgs=[object[]]::new(1);$invokeArgs[0]=$chosen.Values
 $selection=$t.GetMethod('BuildRetrySelection',$flags).Invoke($null,$invokeArgs)
 if($selection.Count -ne 1 -or ($selection[0].RetryAttachmentNames -join ',') -ne 'B.pdf'){throw 'Retry selection widened to other files'}
 (Field filter).SelectedIndex=3;(Field monthFilter).SelectedIndex=0;(Field progressFilter).SelectedIndex=2;Wait-Load
 if($grid.Rows.Count -ne 1 -or $grid.Rows[0].Tag.DossierId -ne '404'){$ss=Field session;$cr=$ss.GetType().GetField('Criteria',$flags).GetValue($ss);Write-Output ('CriteriaProgress='+$cr.GetType().GetField('Progress',$flags).GetValue($cr));foreach($rr in $grid.Rows){Write-Output ($rr.Tag.DossierId+':'+$rr.Tag.GetType().GetField('ProgressState',$flags).GetValue($rr.Tag))};throw ('Completed progress not included: rows='+$grid.Rows.Count+' source='+(Field progressFilter).SelectedIndex+' state='+(Field filter).SelectedIndex+' ids='+(($grid.Rows|ForEach-Object {$_.Tag.DossierId}) -join ','))}
 [IO.File]::WriteAllText(($partial+'.progress.s9999.json'),'{"State":"completed","Count":1}');$null=$t.GetMethod('ApplyFilter',$flags).Invoke($dialog,@());Wait-Load
 if($grid.Rows.Count -ne 1){throw 'Incomplete attachment was falsely marked complete by a checkpoint-only update'}
 [IO.File]::WriteAllText(($partial+'.progress.s99999.json'),'{"State":"running"}');(Field progressFilter).SelectedIndex=1;Wait-Load
 if($grid.Rows.Count -ne 2){throw 'A newer report hid the associated saved partial progress'}
 (Field progressFilter).SelectedIndex=0;(Field yearFilter).SelectedItem='2022';(Field filter).SelectedIndex=9;Wait-Load
 if($grid.Rows.Count -ne 1){throw 'Unsigned/year combination failed'}
 $typed=[Array]::CreateInstance($a.GetType('AuditHistoryRow'),1);$typed.SetValue($grid.Rows[0].Tag,0);$invokeArgs[0]=$typed
 $monthly=$t.GetMethod('BuildRetrySelection',$flags).Invoke($null,$invokeArgs)
 if($monthly[0].Period -ne '07/2022'){throw 'Legacy yearly history was not narrowed to the known dossier month for isolated retry'}
 (Field yearFilter).SelectedItem='2024';(Field filter).SelectedIndex=3;Wait-Load
 if($grid.Rows.Count -ne 1 -or -not $grid.Rows[0].Cells[0].ReadOnly){throw 'Already-signed row remained directly retryable'}
 (Field yearFilter).SelectedItem='2020';(Field monthFilter).SelectedIndex=9
 $retry=Join-Path $test 'CENMAudit-KyRieng-new.csv';Make-Row 101 2020 9 @(@{Name='B.pdf';SignatureStatus='SIGNED';TargetedRetry=$true})|Export-Csv $retry -NoTypeInformation -Encoding UTF8
 $t.GetField('allPaths',$flags).SetValue($dialog,[string[]]@($base,$done,$retry));$null=$t.GetMethod('ApplyFilter',$flags).Invoke($dialog,@());Wait-Load
 if($grid.Rows.Count -ne 2 -or @($grid.Rows|Where-Object {$_.Tag.GetType().GetField('Signature',$flags).GetValue($_.Tag) -ne 'SIGNED'}).Count){throw 'Latest targeted retry did not merge with untouched sibling'}
 (Field search).Text='A.pdf';$null=$t.GetMethod('ApplyFilter',$flags).Invoke($dialog,@());Wait-Load
 if($grid.Rows.Count -ne 1 -or $grid.Rows[0].Tag.GetType().GetField('Attachments',$flags).GetValue($grid.Rows[0].Tag) -ne 'A.pdf'){throw 'Filename search failed'}
 (Field search).Clear();$full=Join-Path $test 'full-current.csv';Make-Row 101 2020 9 @(@{Name='E.pdf';SignatureStatus='NOT_REQUESTED'})|Export-Csv $full -NoTypeInformation -Encoding UTF8
 $t.GetField('allPaths',$flags).SetValue($dialog,[string[]]@($base,$done,$retry,$full));$null=$t.GetMethod('ApplyFilter',$flags).Invoke($dialog,@());Wait-Load
 if($grid.Rows.Count -ne 1 -or $grid.Rows[0].Tag.GetType().GetField('Attachments',$flags).GetValue($grid.Rows[0].Tag) -ne 'E.pdf'){throw 'Older removed files survived a newer complete attachment snapshot'}
 $empty=Join-Path $test 'full-empty.csv';$emptyRow=Make-Row 101 2020 9 @();$emptyRow.UploadStatus='NOT_UPLOADED';$emptyRow.ContentStatus='NO_FILE';$emptyRow.SignatureStatus='NO_FILE';$emptyRow|Export-Csv $empty -NoTypeInformation -Encoding UTF8
 $t.GetField('allPaths',$flags).SetValue($dialog,[string[]]@($base,$done,$retry,$full,$empty));$null=$t.GetMethod('ApplyFilter',$flags).Invoke($dialog,@());Wait-Load
 if($grid.Rows.Count -ne 1 -or $grid.Rows[0].Tag.GetType().GetField('Category',$flags).GetValue($grid.Rows[0].Tag) -ne 'Chưa có tệp đính kèm'){throw 'A new empty snapshot resurrected older attachments'}
 'PASS: all years and progress visible by default; year/month/status/source/search filters; file-specific selection; signed siblings protected; latest targeted retry merged with older full snapshot.'
}finally{$dialog.Dispose()}
