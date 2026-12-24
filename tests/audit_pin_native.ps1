$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_audit_token.ps1')
Initialize-CenmViettelNativePin
$form=[Windows.Forms.Form]::new();$form.Text='Kiểm tra mã PIN';$form.StartPosition='Manual';$form.Location=[Drawing.Point]::new(-3000,-3000)
$edit=[Windows.Forms.TextBox]::new();$edit.UseSystemPasswordChar=$true;$edit.Location=[Drawing.Point]::new(15,35)
$button=[Windows.Forms.Button]::new();$button.Text='Đăng nhập';$button.Location=[Drawing.Point]::new(15,75)
$label=[Windows.Forms.Label]::new();$label.Text='Mã PIN';$label.AutoSize=$true
$form.Controls.AddRange(@($edit,$button,$label));$script:clicks=0;$button.Add_Click({$script:clicks++})
$pin=ConvertTo-SecureString 'fixture-only-123' -AsPlainText -Force
$signal=[Threading.ManualResetEventSlim]::new()
try {
 $form.Show();[Windows.Forms.Application]::DoEvents()
 $found=@([CenmNativePinEdit]::FindDialogs('',[IntPtr]::Zero)|Where-Object {$_.ProcessId -eq $PID -and $_.Handle -eq $form.Handle})
 if($found.Count -ne 1){throw 'Fixture PIN dialog not detected'}
 if([CenmNativePinEdit]::SetEmptyPasswordEdit($edit.Handle,($PID+100000),$pin)){throw 'Wrong PID accepted PIN'}
 $script:fixtureDialog=@{Native=$found[0];ProcessId=$PID;Handle=$form.Handle.ToInt32()}
 function Get-CenmViettelPinDialog {param($Exclude,$AllowFocusedPin,$FocusedWindow) return $script:fixtureDialog}
 $state=@{Armed=$true;ArmedAt=[datetime]::UtcNow;SigningPopupVisible=$true;PinAttempted=$false;PinSubmitted=$false}
 Wait-CenmViettelPinDialog -Pin $pin -Existing @() -Signal $signal -State $state
 [Windows.Forms.Application]::DoEvents()
 if($edit.Text -cne 'fixture-only-123' -or -not $state.PinSubmitted -or $state.PinStage -ne 'LOGIN_SENT' -or $script:clicks -ne 1){throw ('Watcher did not fill and submit once: '+$state.PinStage)}
 if([CenmNativePinEdit]::SetEmptyPasswordEdit($edit.Handle,$PID,$pin)){throw 'PIN field overwritten'}
 if(-not [CenmNativePinEdit]::ProcessImagePath($PID)){throw 'Limited process lookup failed'}
 if(Test-CenmViettelPinProcess (Get-Process -Id $PID)){throw 'Unrelated signed process trusted for PIN'}
 'PASS: actual watcher fills synthetic password dialog and clicks once; rejects wrong process and nonempty field; unrelated process not trusted. No real PIN or signature.'
}finally{$signal.Dispose();$pin.Dispose();$form.Dispose()}
