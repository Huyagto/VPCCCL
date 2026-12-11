$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$root=Split-Path $PSScriptRoot -Parent
$a=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.4.1.exe'))
$t=$a.GetType('ParallelLauncher')
$flags=[Reflection.BindingFlags]'Instance,NonPublic'
$form=[Activator]::CreateInstance($t,$true)
$null=$form.Handle
function Field($o,$n){$o.GetType().GetField($n,[Reflection.BindingFlags]'Instance,Public,NonPublic').GetValue($o)}
function Call($name,[object[]]$values){$t.GetMethod($name,$flags).Invoke($form,$values)}
function Assert($value,$message){if(-not $value){throw $message}}
try{
 $one=Call 'AddSession' @([int]1,[int]1,[int]6,[int]2022)
 $two=Call 'AddSession' @([int]2,[int]7,[int]12,[int]2022)
 $null=Call 'Receive' @($one,'CENMAUDIT|METER|5|10|109|8|90|2|9')
 Assert ((Field $one 'Bar').Value -eq 50) 'Real page progress not shown'
 Assert ((Field $one 'Counts').Text -match '109' -and (Field $one 'Counts').Text -match '90') 'Counters not rendered'
 Assert ((Field $two 'Files') -eq 0) 'Chrome counters mixed'
 $null=Call 'Receive' @($one,'CENMAUDIT|METER|999|1|109|8|90|2|9')
 Assert ((Field $one 'Bar').Value -eq 100) 'Progress not safely bounded'
 $null=Call 'Receive' @($one,'CENMAUDIT|METER|broken|10|109|8|90|2|9')
 Assert ((Field $one 'Files') -eq 109) 'Malformed meter damaged counters'
 $null=Call 'Receive' @($two,'CENMAUDIT|STATUS|Đang chờ lượt dùng USB Token…')
 Assert ((Field $two 'State').Text -match 'USB Token') 'Wait state missing'
 foreach($i in 1..220){$null=Call 'Receive' @($one,"CENMAUDIT|EVENT|Event $i")}
 Assert ((Field $form 'log').Lines.Count -le 100) 'Long log rendered all at once'
 $null=Call 'RenderLog' @([int]120)
 Assert ((Field $form 'log').Lines.Count -eq 100) 'History page wrong size'
 Assert ((Field $form 'newest').Enabled) 'Cannot return to latest messages'
 $null=Call 'Receive' @($two,'CENMAUDIT|BROWSER|-1|0')
 Assert (-not (Field $two 'Browser').Enabled) 'Invalid browser identity enabled control'
 $null=Call 'Receive' @($two,'CENMAUDIT|INCOMPLETE|Có hồ sơ cần kiểm tra')
 $null=Call 'Finish' @($two,[int]0)
 Assert ((Field $two 'Bar').Value -ne 100) 'Incomplete worker falsely completed'
 $null=Call 'Receive' @($one,'CENMAUDIT|METER|5|10|109|8|90|2|9')
 $null=Call 'Finish' @($one,[int]0)
 Assert ((Field $one 'Finished') -and (Field $one 'Bar').Value -eq 100) 'Successful completion missing'
 $form.StartPosition='Manual';$form.Location=[Drawing.Point]::new(-3000,-3000)
 $form.Show();[Windows.Forms.Application]::DoEvents();$form.PerformLayout()
 $bitmap=[Drawing.Bitmap]::new($form.Width,$form.Height)
 try{$form.DrawToBitmap($bitmap,[Drawing.Rectangle]::new(0,0,$form.Width,$form.Height));$bitmap.Save((Join-Path $PSScriptRoot 'results/parallel-dashboard.png'))}finally{$bitmap.Dispose()}
 'PASS: separate Chrome bars/counters, malformed meter, waiting state, 100-line log pages, browser identity validation, incomplete/success completion.'
}finally{$form.Dispose()}
