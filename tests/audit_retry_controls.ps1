$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$root=Split-Path $PSScriptRoot -Parent
$test=Join-Path $PSScriptRoot ('results/retry-controls-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$env:CENM_AUDIT_DATA_DIR=$test
$a=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.10.13.exe'))
$f=[Reflection.BindingFlags]'Instance,Static,Public,NonPublic';$t=$a.GetType('AuditLauncher')
$form=[Activator]::CreateInstance($t,$true)
try{
 $form.Opacity=0;$form.Show();[Windows.Forms.Application]::DoEvents()
 $t.GetField('running',$f).SetValue($form,$true)
 $request=Join-Path $test 'retry';$t.GetField('retryRequestFile',$f).SetValue($form,$request)
 $button=$t.GetField('retryNow',$f).GetValue($form);$method=$t.GetMethod('HandleAuditRetryLine',$f)
 $null=$method.Invoke($form,@('CENMAUDIT|RETRY_WAIT|5|1|auto|fixture',$null))
 if(-not $button.Visible -or -not $button.Enabled){throw 'Recoverable failure hides Try Now'}
 $button.PerformClick();if(-not (Test-Path $request)){throw 'Try Now failed to create worker request'}
 $null=$method.Invoke($form,@('CENMAUDIT|RETRY_WAIT|10|1|settle|fixture',$null))
 if($button.Enabled){throw 'Try Now bypasses uncertain submission cooldown'}
 $null=$method.Invoke($form,@('CENMAUDIT|RETRY_WAIT|-1|4|manual|fixture',$null))
 if(-not $button.Enabled){throw 'Manual recovery cannot be requested'}
 $null=$method.Invoke($form,@('CENMAUDIT|RETRY_RUNNING|',$null))
 if($button.Visible){throw 'Retry button remained after recovery'}
 'PASS: actual WinForms retry control visible/enabled during recoverable errors; manual request delivered; uncertain-submission cooldown protected; no browser or real signing.'
}finally{$t.GetField('running',$f).SetValue($form,$false);$form.Dispose()}
