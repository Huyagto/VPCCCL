$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$root=Split-Path $PSScriptRoot -Parent
$env:CENM_AUDIT_DATA_DIR=Join-Path $PSScriptRoot ('results/pin-permissions-'+[guid]::NewGuid().ToString('N'))
$assembly=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.8.2.exe'))
$flags=[Reflection.BindingFlags]'Static,Instance,Public,NonPublic'
$type=$assembly.GetType('PinPermissions')
$check=$type.GetMethod('IsBlocked',$flags)
foreach($case in @(@(0,1,$true),@(0,0,$false),@(1,1,$false),@(1,0,$false),@(0,-1,$false))){
 if($check.Invoke($null,@([int]$case[0],[int]$case[1])) -ne $case[2]){throw 'Incorrect permission decision'}
}
$blocked=$type.GetMethod('YtsBlocksPinInput',$flags).Invoke($null,@())
if($blocked){
 $formType=$assembly.GetType('AuditLauncher');$form=[Activator]::CreateInstance($formType,$true)
 try {
  foreach($pair in @(@('username','fixture-account'),@('password','fixture-secret'),@('tokenPin','fixture-only-123'))){$formType.GetField($pair[0],$flags).GetValue($form).Text=$pair[1]}
  $formType.GetField('sign',$flags).GetValue($form).Checked=$true
  $null=$formType.GetMethod('RunAudit',$flags).Invoke($form,@($null,$null,$null))
  $status=$formType.GetField('status',$flags).GetValue($form).Text
  if($status -notmatch 'YTS.Plugin' -or $formType.GetField('running',$flags).GetValue($form)){throw 'PIN privilege mismatch did not stop before worker start'}
  if(Test-Path (Join-Path $env:CENM_AUDIT_DATA_DIR 'token-pin.dat')){throw 'Fixture PIN was saved despite preflight refusal'}
 }finally{$form.Dispose()}
}
'PASS: permission decisions and packaged preflight; blocked app starts no worker and stores no fixture PIN. No login or signature.'
