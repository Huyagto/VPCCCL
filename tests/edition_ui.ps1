$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
foreach($module in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_history.ps1','cenm_errors.ps1','cenm_windows.ps1','cenm_client.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
function Assert($Value,$Message){if(-not $Value){throw $Message}}
function Get-AllControls($Control){foreach($child in $Control.Controls){$child;if($child.HasChildren){Get-AllControls $child}}}
$script:editionTest=@{Context=$null;Error=$null;Done=$false}
$editionTimer=New-Object Windows.Forms.Timer;$editionTimer.Interval=150
$editionTimer.Add_Tick({
    $ctx=$script:editionTest.Context;if(-not $ctx){return}
    try{
        $texts=@(Get-AllControls $ctx.Form|ForEach-Object{[string]$_.Text})
        Assert ($ctx.Form.Text -match 'Kiệt Bot') 'Edition missing from window title'
        Assert (@($texts|Where-Object{$_ -eq 'Upload hồ sơ CENM — Kiệt Bot'}).Count -eq 1) 'Edition heading missing'
        Assert (@($texts|Where-Object{$_ -eq 'Kiệt đang trực máy — giao thùng cho Kiệt xử lý nha!'}).Count -eq 1) 'Edition message missing'
        Assert (@($texts|Where-Object{$_ -eq 'Kiệt đang trực máy — chọn thùng rồi giao Kiệt xử lý nha!'}).Count -eq 1) 'Edition footer missing'
        $bitmap=New-Object Drawing.Bitmap($ctx.Form.Width,$ctx.Form.Height)
        try{$ctx.Form.DrawToBitmap($bitmap,[Drawing.Rectangle]::new(0,0,$ctx.Form.Width,$ctx.Form.Height));$bitmap.Save((Join-Path $root 'edition-kiet.png'))}finally{$bitmap.Dispose()}
        $script:editionTest.Done=$true
    }catch{$script:editionTest.Error=$_.Exception.Message}
    $editionTimer.Stop();$ctx.Form.Close()
})
try{
    Show-CenmClient -OnReady {param($ctx)$script:editionTest.Context=$ctx;$editionTimer.Start()}
    if($script:editionTest.Error){throw $script:editionTest.Error}
    Assert $script:editionTest.Done 'Edition UI test did not finish'
    'PASS: special edition title and message are visible.'
    'SCREENSHOT: '+(Join-Path $root 'edition-kiet.png')
}finally{$editionTimer.Stop();$editionTimer.Dispose()}
