$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$root=Split-Path $PSScriptRoot -Parent
$env:CENM_AUDIT_DATA_DIR=Join-Path $PSScriptRoot ('results/pipeline-ui-'+[guid]::NewGuid().ToString('N'))
$a=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.8.2.exe'))
$flags=[Reflection.BindingFlags]'Instance,Static,NonPublic,Public'
$t=$a.GetType('AuditLauncher');$form=[Activator]::CreateInstance($t,$true)
try{
 $null=$form.Handle
 function All-Controls($control){$control;foreach($child in $control.Controls){All-Controls $child}}
 $controls=@(All-Controls $form)
 if(@($controls|Where-Object {$_ -is [Windows.Forms.TabControl]}).Count){throw 'A separate Parallel tab remains'}
 if($a.GetType('ParallelLauncher')){throw 'Separate signing launcher still packaged'}
 if('CENMParallel.ps1' -in $a.GetManifestResourceNames()){throw 'Signing-capable parallel worker still packaged'}
 if(@($a.GetManifestResourceNames()|Where-Object {$_ -match 'ocr|audit_pdf'}).Count){throw 'PDF review resources remain packaged'}
 if(@($controls|Where-Object {$_.Text -eq 'Đối chiếu PDF'}).Count){throw 'PDF review mode remains visible'}
 if(-not $t.GetField('sign',$flags).GetValue($form).Checked){throw 'Signing is not the only active mode'}
 if(@($controls|Where-Object {$_ -is [Windows.Forms.Button] -and $_.Text -match '^Bắt đầu'}).Count -ne 1){throw 'Multiple start buttons remain'}
 $bars=$t.GetField('readerBars',$flags).GetValue($form);$states=$t.GetField('readerStates',$flags).GetValue($form)
 if($bars.Count -ne 2){throw 'Two assistant meters required'}
 $method=$t.GetMethod('ReceiveReader',$flags)
 $null=$method.Invoke($form,@(1,'CENMREADER|METER|2|4|12|7|3|2'))
 if($bars[0].Value -ne 50 -or $states[0].Text -notmatch '12' -or $bars[1].Value -ne 0){throw 'Reader counters mixed or lost'}
 $null=$method.Invoke($form,@(1,'CENMREADER|METER|bad|4|12|7|3|2'))
 if($bars[0].Value -ne 50){throw 'Malformed worker meter changed progress'}
 $null=$t.GetMethod('ReceiveReadAheadUsed',$flags).Invoke($form,@())
 if($t.GetField('readAheadUsed',$flags).GetValue($form) -ne 1){throw 'Primary reuse count lost'}
 if(-not $t.GetField('resumeProgress',$flags).GetValue($form).Checked){throw 'Resume disabled'}
 'PASS: one window, one start/stop flow, two read-ahead bars, isolated counters, malformed-status guard, skip counter and resume; separate signing app absent.'
}finally{$form.Dispose()}
