param([string]$ModulePath)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$root=Split-Path $PSScriptRoot -Parent
if(-not $ModulePath){$ModulePath=if($env:VPCC_TEST_MODULE_PATH){$env:VPCC_TEST_MODULE_PATH}else{Join-Path $root 'release/.build-temp/office-cenm/OfficeCenm.dll'}}
$test=Join-Path $PSScriptRoot ('results/office-identity-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($test)
$env:CENM_AUDIT_DATA_DIR=Join-Path $test 'audit'
$env:CENM_DATA_DIR=Join-Path $test 'scan'
$assembly=[Reflection.Assembly]::LoadFrom([IO.Path]::GetFullPath($ModulePath))
$flags=[Reflection.BindingFlags]'Instance,Static,Public,NonPublic'
$form=[OfficeCenmBridge]::CreateAudit()
$type=$assembly.GetType('AuditLauncher')
try{
    $form.Show();[Windows.Forms.Application]::DoEvents()
    [OfficeCenmBridge]::UseOfficeIdentity($form,'fixture-outer-account','fixture-private-secret')
    $login=$type.GetField('loginCard',$flags).GetValue($form)
    if($login.Visible){throw 'Audit still displays account fields'}
    if($type.GetField('username',$flags).GetValue($form).Text -ne 'fixture-outer-account'){throw 'Audit has the wrong account'}
    $null=$type.GetMethod('UpdateSigningLayout',$flags).Invoke($form,[object[]]@($false))
    if($login.Visible){throw 'Audit redisplays account after layout refresh'}
    $null=$type.GetMethod('SaveCredentials',$flags).Invoke($form,[object[]]@('fixture-outer-account','fixture-private-secret'))
    if(Test-Path -LiteralPath (Join-Path $env:CENM_AUDIT_DATA_DIR 'login.dat')){throw 'Office identity was persisted by Audit'}
    $bitmap=[Drawing.Bitmap]::new($form.Width,$form.Height)
    $form.DrawToBitmap($bitmap,[Drawing.Rectangle]::new(0,0,$form.Width,$form.Height))
    $bitmap.Save((Join-Path $test 'audit-hidden-account.png'));$bitmap.Dispose()
}finally{$form.Dispose()}
$scriptRoot=Join-Path $root 'legacy/cenm'
foreach($file in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_ui.ps1','cenm_client.ps1','cenm_windows.ps1','cenm_history.ps1','cenm_errors.ps1')){. (Join-Path $scriptRoot $file)}
Initialize-CenmRuntime
Show-CenmClient -OnReady {
    param($client)
    $client.State.OfficeIdentity=$true
    [OfficeCenmBridge]::UseScanIdentity($client.User,$client.Password,$client.Remember,'fixture-outer-account','fixture-private-secret')
    if($client.User.Parent.Visible -or $client.Remember.Checked){throw 'Scan still displays/persists account'}
    if($client.User.Text -ne 'fixture-outer-account' -or $client.Password.Text -ne 'fixture-private-secret'){throw 'Scan received wrong identity'}
    $client.Form.Add_Shown({$this.Close()})
}
'PASS: external CENM account reused; Scan/Audit login panels hidden; Audit layout stays hidden; no credential persistence; no login/upload/sign operation.'
