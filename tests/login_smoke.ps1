$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$tokens=$null; $parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'legacy/cenm/cenm_webdriver.ps1'),[ref]$tokens,[ref]$parseErrors)
if($parseErrors.Count){throw ($parseErrors|Out-String)}
$assignment=$ast.Find({param($node) $node -is [Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -eq '$loginScript'},$true)
$loginScript=$assignment.Right.Find({param($node) $node -is [Management.Automation.Language.StringConstantExpressionAst]},$true).Value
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
$sessionId=$null
try {
    for($i=0;$i -lt 30;$i++){try{$null=Invoke-WebDriver GET '/status';break}catch{Start-Sleep -Milliseconds 200}}
    $session=Invoke-WebDriver POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';'goog:chromeOptions'=@{args=@('--headless=new','--no-first-run')}}}}
    $sessionId=$session.sessionId
    $html='<meta charset="utf-8"><input id="ctl00_ContentPlaceHolder1_MA_NSD"><input type="password" id="ctl00_ContentPlaceHolder1_pas"><button id="ctl00_ContentPlaceHolder1_log" onclick="window.clicked=(window.clicked||0)+1; return false;">Đăng nhập</button>'
    $url='data:text/html;charset=utf-8,'+[uri]::EscapeDataString($html)
    $null=Invoke-WebDriver POST "/session/$sessionId/url" @{url=$url}
    foreach($fallback in @($false,$true)) {
        if($fallback){$null=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script="document.querySelector('button').removeAttribute('id');return true;";args=@()}}
        $login=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script=$loginScript;args=@('TEST_USER','fake-local-password')}
        if(-not $login.ready){throw 'Login button not detected'}
        $id=$login.button.'element-6066-11e4-a52e-4f735466cecf'
        $null=Invoke-WebDriver POST "/session/$sessionId/element/$id/click" @{}
    }
    $result=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script="return {clicks:window.clicked,user:document.querySelector('input').value,passwordFilled:document.querySelector('input[type=password]').value==='fake-local-password'};";args=@()}
    if($result.clicks -ne 2 -or $result.user -ne 'TEST_USER' -or -not $result.passwordFilled){throw 'Login fill or native click failed'}
    $null=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script="document.querySelector('button').remove();return true;";args=@()}
    $login=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script=$loginScript;args=@('TEST_USER','fake-local-password')}
    if($login.ready){throw 'Missing login button silently accepted'}
    'PASS: Chrome login fields, exact button ID, Vietnamese Đăng nhập fallback, native WebDriver click, missing-button detection. Local page only.'
} finally {
    if($sessionId){try{$null=Invoke-WebDriver DELETE "/session/$sessionId"}catch{}}
    if(-not $process.HasExited){Stop-Process -Id $process.Id}
}
