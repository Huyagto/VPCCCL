$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$root=Split-Path $PSScriptRoot -Parent
$test=Join-Path $PSScriptRoot ('results/exact-day-ui-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$env:CENM_AUDIT_DATA_DIR=$test
$modulePath=if($env:VPCC_TEST_MODULE_PATH){$env:VPCC_TEST_MODULE_PATH}else{Join-Path $root 'release/.build-temp/office-cenm/OfficeCenm.dll'}
$assembly=[Reflection.Assembly]::LoadFile([IO.Path]::GetFullPath($modulePath))
$flags=[Reflection.BindingFlags]'Instance,Static,Public,NonPublic'
$type=$assembly.GetType('AuditLauncher');$form=[Activator]::CreateInstance($type,$true)
function Assert($condition,$message){if(-not $condition){throw $message}}
try{
 $form.Opacity=0;$form.Show();[Windows.Forms.Application]::DoEvents()
 $single=$type.GetField('dateRange',$flags).GetValue($form);$date=$type.GetField('fromDate',$flags).GetValue($form);$end=$type.GetField('toDate',$flags).GetValue($form)
 $year=$type.GetField('fromYear',$flags).GetValue($form);$parts=$type.GetField('sessionCount',$flags).GetValue($form)
 Assert (-not $single.Checked -and $date.Enabled -and -not $end.Enabled -and $null -eq $year.Parent -and $null -eq $parts.Parent) 'Default single-day mode still shows year controls or enables an end date'
 $date.Value=[datetime]::new(2024,2,29);$single.Checked=$true;$end.Value=[datetime]::new(2025,3,1)
 Assert ($date.Enabled -and $end.Enabled -and $date.CustomFormat -eq 'dd/MM/yyyy' -and $end.CustomFormat -eq 'dd/MM/yyyy') 'Full date range pickers were not enabled'
 $null=$type.GetMethod('SaveRunSettings',$flags).Invoke($form,@())
 $single.Checked=$false;$date.Value=[datetime]::Today
 $null=$type.GetMethod('LoadRunSettings',$flags).Invoke($form,@())
 Assert ($single.Checked -and $date.Value.Date -eq [datetime]::new(2024,2,29) -and $end.Value.Date -eq [datetime]::new(2025,3,1)) 'Saved date range was not restored'
 $type.GetField('running',$flags).SetValue($form,$true)
 $null=$type.GetMethod('UpdateDateMode',$flags).Invoke($form,@())
 Assert (-not $single.Enabled -and -not $date.Enabled -and -not $end.Enabled) 'Date scope can change while a signing run is active'
 $type.GetField('running',$flags).SetValue($form,$false)
 $null=$type.GetMethod('UpdateDateMode',$flags).Invoke($form,@())
 $store=$assembly.GetType('AuditResumeStore');$dayPart=$store.GetMethod('DayPart',$flags)
 $one=$dayPart.Invoke($null,[object[]]@([string]$test,'fixture-account','2024-02-29',$true))
 [IO.File]::WriteAllText($one,'fixture')
 $again=$dayPart.Invoke($null,[object[]]@([string]$test,'fixture-account','2024-02-29',$true))
 $other=$dayPart.Invoke($null,[object[]]@([string]$test,'fixture-account','2024-03-01',$true))
 Assert ($one -eq $again -and [IO.Path]::GetDirectoryName($one) -ne [IO.Path]::GetDirectoryName($other)) 'Different days share progress, or same-day resume does not reuse its own report'
 $rangePart=$store.GetMethod('RangePart',$flags)
 $span=$rangePart.Invoke($null,[object[]]@([string]$test,'fixture-account','2024-02-29','2025-03-01',$true))
 $spanOther=$rangePart.Invoke($null,[object[]]@([string]$test,'fixture-account','2024-02-29','2025-03-02',$true))
 Assert ([IO.Path]::GetDirectoryName($span) -ne [IO.Path]::GetDirectoryName($spanOther)) 'Changing range boundaries reused progress'
 $form.Width=$form.MinimumSize.Width;[Windows.Forms.Application]::DoEvents()
 Assert ($date.Visible -and $date.Right -le $date.Parent.ClientSize.Width -and $date.Bottom -le $date.Parent.ClientSize.Height) 'Date picker is clipped at minimum window width'
 $form.DrawToBitmap(($bitmap=[Drawing.Bitmap]::new($form.Width,$form.Height)),[Drawing.Rectangle]::new(0,0,$form.Width,$form.Height))
 $bitmap.Save((Join-Path $test 'exact-day-ui.png'));$bitmap.Dispose()
 'PASS: date pickers replace year controls, optional range, exact settings, run locking and separate day/range progress. No browser/signatures.'
}finally{$type.GetField('running',$flags).SetValue($form,$false);$form.Dispose()}
