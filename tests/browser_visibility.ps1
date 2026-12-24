param([string]$AuditExe)
$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_windows.ps1')
$driver=Get-ChildItem (Join-Path $root '.cenm-driver') -Recurse -Filter chromedriver.exe|Select-Object -First 1
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
function Invoke-WebDriver {
    param($Method,$Path,$Body=$null)
    $request=@{Method=$Method;Uri="http://127.0.0.1:$port$Path";TimeoutSec=15}
    if($null -ne $Body){$request.ContentType='application/json; charset=utf-8';$request.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 15 -Compress))}
    (Invoke-RestMethod @request).value
}
$process=Start-Process -FilePath $driver.FullName -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
$sessions=@()
$browsers=@()
function Wait-VisibleChrome($Browser,[bool]$Expected) {
    for($attempt=0;$attempt -lt 30;$attempt++){
        $window=(Get-Process -Id $Browser.ProcessId -ErrorAction Stop).MainWindowHandle
        if(($window -ne [IntPtr]::Zero) -eq $Expected){return}
        Start-Sleep -Milliseconds 100
    }
    throw "Chrome PID $($Browser.ProcessId) did not reach visibility $Expected"
}
try {
    for($i=0;$i -lt 30;$i++){try{$null=Invoke-WebDriver GET '/status';break}catch{Start-Sleep -Milliseconds 200}}
    foreach($number in @(1,2)) {
        $session=Invoke-WebDriver POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';'goog:chromeOptions'=@{args=@('--start-minimized','--no-first-run')}}}}
        $sessions += $session
        $chromeInstance=Get-Process -Id $session.capabilities.'goog:processID'
        $browser=@{ProcessId=$chromeInstance.Id;StartedAt=$chromeInstance.StartTime.ToUniversalTime().Ticks.ToString()}
        $browsers += $browser.Clone()
        if(-not (Set-CenmChromeVisible -Browser $browser -Visible $false)){throw 'Could not hide owned Chrome window'}
        $id=$session.sessionId
        $null=Invoke-WebDriver POST "/session/$id/url" @{url=('data:text/html,'+[uri]::EscapeDataString("<title>Box $number</title><input type=file>"))}
        $title=Invoke-WebDriver GET "/session/$id/title"
        if($title -ne "Box $number"){throw 'Hidden browser stopped responding'}
        if(-not (Set-CenmChromeVisible -Browser $browser -Visible $true)){throw 'Could not show owned Chrome window'}
        $browser.StartedAt='0'
        if(Set-CenmChromeVisible -Browser $browser -Visible $false){throw 'Process identity protection failed'}
    }
    if($sessions[0].capabilities.'goog:processID' -eq $sessions[1].capabilities.'goog:processID'){throw 'Rows shared the same Chrome process'}
    'PASS: two independent Chrome processes, hide/show for each row, WebDriver runs while hidden, process identity guard.'
    if($AuditExe){
        Add-Type -AssemblyName System.Windows.Forms
        $assembly=[Reflection.Assembly]::Load([IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $AuditExe).ProviderPath))
        $type=$assembly.GetType('AuditLauncher',$true)
        $form=[Activator]::CreateInstance($type,$true)
        $flags=[Reflection.BindingFlags]'Instance,NonPublic'
        $running=$type.GetField('running',$flags)
        try {
            $running.SetValue($form,$true)
            $progress=$type.GetMethod('ShowProgress',$flags)
            $toggle=$type.GetMethod('ToggleChrome',$flags)
            $button=$type.GetField('showChrome',$flags).GetValue($form)
            $label=$button.Text
            $null=Set-CenmChromeVisible -Browser $browsers[0] -Visible $true -Activate
            $null=Set-CenmChromeVisible -Browser $browsers[1] -Visible $true -Activate
            Wait-VisibleChrome $browsers[0] $true
            Wait-VisibleChrome $browsers[1] $true
            $null=$progress.Invoke($form,@("CENMAUDIT|BROWSER|$($browsers[1].ProcessId)|$($browsers[1].StartedAt)"))
            if(-not $button.Enabled -or $button.Text -ne $label){throw 'Audit Chrome button was not ready'}
            Wait-VisibleChrome $browsers[1] $false
            Wait-VisibleChrome $browsers[0] $true
            $null=$toggle.Invoke($form,@())
            Wait-VisibleChrome $browsers[1] $true
            if($button.Text -eq $label){throw 'Audit Chrome button did not change to Hide'}
            $null=$toggle.Invoke($form,@())
            Wait-VisibleChrome $browsers[1] $false
            Wait-VisibleChrome $browsers[0] $true
            $null=$progress.Invoke($form,@('CENMAUDIT|BROWSER|CLOSED'))
            if($button.Enabled){throw 'Audit Chrome button enabled after worker closed the session'}
            'PASS: packaged CENMAudit toggles only its Chrome, tracks the worker state and disables the button when Chrome closes.'
        } finally {
            $running.SetValue($form,$false)
            $form.Dispose()
        }
    }
} finally {
    foreach($session in $sessions){try{$null=Invoke-WebDriver DELETE ('/session/'+$session.sessionId)}catch{}}
    if(-not $process.HasExited){Stop-Process -Id $process.Id}
}
