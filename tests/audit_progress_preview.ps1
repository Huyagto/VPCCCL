$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$root=Split-Path $PSScriptRoot -Parent
$env:CENM_AUDIT_DATA_DIR=Join-Path $PSScriptRoot ('results/progress-preview-'+[guid]::NewGuid().ToString('N'))
$a=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.8.2.exe'));$flags=[Reflection.BindingFlags]'Instance,Static,NonPublic,Public';$t=$a.GetType('AuditLauncher');$store=$a.GetType('AuditResumeStore')
$account=$store.GetMethod('AccountKey',$flags).Invoke($null,@('fixture-account'))
function Part($Scope,$State,$Page,$Total){
 $folder=Join-Path $env:CENM_AUDIT_DATA_DIR ("progress/$account/sign/$Scope");$null=[IO.Directory]::CreateDirectory($folder)
 $report=Join-Path $folder 'fixture.csv';[pscustomobject]@{DossierId='101';SignatureStatus='ALREADY_SIGNED';AttachmentNames='fixture.pdf';AttachmentChecks='[{"Name":"fixture.pdf","SignatureStatus":"ALREADY_SIGNED"}]';Error=''}|Export-Csv $report -NoTypeInformation -Encoding UTF8
 @{State=$State;Page=$Page;Total=$Total;Count=1;Totals=@{AlreadySigned=1;SignedFiles=0;NO_FILE=0;FailedFiles=0}}|ConvertTo-Json -Depth 5|Set-Content ($report+'.progress.s001.json') -Encoding UTF8
}
Part '2020-01-2020-01' completed 27 27
Part '2020-09-2020-09' running 21 32
Part '2022-01-2022-06' running 7 323
Part '2022-07-2022-12' running 5 303
$form=[Activator]::CreateInstance($t,$true)
try{
 $null=$form.Handle;$t.GetField('username',$flags).GetValue($form).Text='fixture-account'
 $from=$t.GetField('fromYear',$flags).GetValue($form);$to=$t.GetField('toYear',$flags).GetValue($form);$sections=$t.GetField('sessionCount',$flags).GetValue($form)
 $from.Value=2020;$to.Value=2020;$sections.Value=12
 $task=$t.GetMethod('LoadProgressPreview',$flags).Invoke($form,@($false));$deadline=[datetime]::UtcNow.AddSeconds(10)
 while(-not $task.IsCompleted){[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 10;if([datetime]::UtcNow -gt $deadline){throw 'Preview timeout'}};$task.GetAwaiter().GetResult()
 $views=$t.GetField('signingSessions',$flags).GetValue($form)
 if($views.Count -ne 12 -or $views[0].Bar.Value -ne 100 -or $views[8].Bar.Value -ne 65 -or $views[8].Counts.Text -notmatch '21/32'){throw 'Saved 2020 completion/partial page not previewed before Start'}
 $from.Value=2022;$to.Value=2022
 $task=$t.GetMethod('LoadProgressPreview',$flags).Invoke($form,@($true));$deadline=[datetime]::UtcNow.AddSeconds(10)
 while(-not $task.IsCompleted){[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 10;if([datetime]::UtcNow -gt $deadline){throw 'Preview timeout'}};$task.GetAwaiter().GetResult()
 $views=$t.GetField('signingSessions',$flags).GetValue($form)
 if($sections.Value -ne 2 -or $views.Count -ne 2 -or $views[0].Counts.Text -notmatch '7/323'){throw 'Half-year 2022 progress not restored as two sections'}
 'PASS: saved completed and partial 2020 bars visible before Start; 2022 half-year scopes inferred as two sections; no worker or Chrome started.'
}finally{$form.Dispose()}
