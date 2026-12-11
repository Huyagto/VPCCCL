$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$root=Split-Path $PSScriptRoot -Parent
$env:CENM_AUDIT_DATA_DIR=Join-Path $PSScriptRoot ('results/unified-ui-'+[guid]::NewGuid().ToString('N'))
$assembly=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.4.1.exe'))
$flags=[Reflection.BindingFlags]'Instance,NonPublic,Public'
$type=$assembly.GetType('AuditLauncher')
$form=[Activator]::CreateInstance($type,$true)
try{
 $tabs=@($form.Controls|Where-Object {$_ -is [Windows.Forms.TabControl]})
 if($tabs.Count -ne 1 -or $tabs[0].TabPages.Count -ne 2){throw 'Combined tabs missing'}
 $parallel=$type.GetField('parallelPanel',$flags).GetValue($form)
 if($parallel.TopLevel -or $parallel.Parent -ne $tabs[0].TabPages[1]){throw 'Parallel is not embedded'}
 if($parallel.GetType().GetField('PrepareSource',$flags).GetValue($parallel) -eq $null -or $parallel.GetType().GetField('ReleaseSource',$flags).GetValue($parallel) -eq $null){throw 'Shared-session lifecycle is not connected'}
 if($parallel.GetType().GetField('AuditDataRoot',$flags).GetValue($parallel) -ne $env:CENM_AUDIT_DATA_DIR){throw 'Shared history root differs from Audit root'}
 $null=$form.Handle
 $type.GetField('running',$flags).SetValue($form,$true)
 $type.GetField('auditSessionReady',$flags).SetValue($form,$false)
 $pending=$type.GetMethod('PrepareSharedSource',$flags).Invoke($form,@())
 if($pending.IsCompleted){throw 'Parallel accepted a running Audit before its browser was ready'}
 $type.GetField('auditSessionReady',$flags).SetValue($form,$true)
 $deadline=[DateTime]::UtcNow.AddSeconds(3)
 while(-not $pending.IsCompleted -and [DateTime]::UtcNow -lt $deadline){[Windows.Forms.Application]::DoEvents();Start-Sleep -Milliseconds 30}
 if(-not $pending.IsCompleted -or -not $pending.Result){throw 'Ready Audit did not release the parallel startup gate'}
 if($type.GetField('sharedHostTask',$flags).GetValue($form) -ne $null){throw 'Reusing a ready Audit started another login host'}
 $type.GetField('running',$flags).SetValue($form,$false)
 $resume=$type.GetField('resumeProgress',$flags).GetValue($form)
 if(-not $resume.Checked){throw 'Resume not enabled by default'}
 $store=$assembly.GetType('AuditResumeStore')
 $part=$store.GetMethod('Part',[Reflection.BindingFlags]'Static,NonPublic')
 $one=$part.Invoke($null,@($env:CENM_AUDIT_DATA_DIR,'account-a',$true,2020,2020,5,5,$true))
 [IO.File]::WriteAllText($one,'fixture')
 $same=$part.Invoke($null,@($env:CENM_AUDIT_DATA_DIR,'account-a',$true,2020,2020,5,5,$true))
 $other=$part.Invoke($null,@($env:CENM_AUDIT_DATA_DIR,'account-b',$true,2020,2020,5,5,$true))
 $review=$part.Invoke($null,@($env:CENM_AUDIT_DATA_DIR,'account-a',$false,2020,2020,5,5,$true))
 $fresh=$part.Invoke($null,@($env:CENM_AUDIT_DATA_DIR,'account-a',$true,2020,2020,5,5,$false))
 if($one -ne $same -or $one -eq $other -or $one -eq $review -or $one -eq $fresh){throw 'Resume isolation/new-run selection failed'}
 [pscustomobject]@{DossierId='101';AttachmentChecks='[{"SignatureStatus":"ALREADY_SIGNED"},{"SignatureStatus":"ALREADY_SIGNED"}]'}|Export-Csv $one -NoTypeInformation -Encoding UTF8
 $counts=$store.GetMethod('ReadSignatureCounts',[Reflection.BindingFlags]'Static,NonPublic').Invoke($null,@($one))
 if($counts[0] -ne 2 -or $counts[1] -ne 0){throw 'Legacy multi-file counters were not restored'}
 $json='{"State":"completed","Message":"done","Count":7,"Totals":{"AlreadySigned":7,"SignedFiles":0,"FailedFiles":0,"NO_FILE":0}}'
 [IO.File]::WriteAllText(($one+'.progress.s0999999999999999999-00000000000000000000000000000000.json'),$json)
 $progress=[Progress[string]]::new()
 $completed=$store.GetMethod('Completed',[Reflection.BindingFlags]'Static,NonPublic').Invoke($null,@($one,$progress))
 if(-not $completed){throw 'Completed month was not skipped before browser startup'}
 $type.GetField('fromYear',$flags).GetValue($form).Value=2020
 $type.GetField('toYear',$flags).GetValue($form).Value=2020
 $type.GetField('sign',$flags).GetValue($form).Checked=$true
 $null=$type.GetMethod('SaveRunSettings',$flags).Invoke($form,@())
 $second=[Activator]::CreateInstance($type,$true)
 try{if($type.GetField('fromYear',$flags).GetValue($second).Value -ne 2020 -or -not $type.GetField('sign',$flags).GetValue($second).Checked){throw 'Restart lost selected year/mode'}}finally{$second.Dispose()}
 'PASS: Audit/parallel embedded in one window; resume defaults on; account/mode isolation and explicit new run.'
}finally{$form.Dispose()}
