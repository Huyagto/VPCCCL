$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
$tokens=$null;$parseErrors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'legacy/cenm/cenm_webdriver.ps1'),[ref]$tokens,[ref]$parseErrors)
$definition=$ast.Find({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Open-CenmAuthenticatedPage'},$true)
$coreDefinition=$ast.Find({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Open-CenmAuthenticatedPageCore'},$true)
Invoke-Expression $coreDefinition.Extent.Text
$logoutDefinition=$ast.Find({param($node)$node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-CenmLogout'},$true)
Invoke-Expression $logoutDefinition.Extent.Text
Invoke-Expression $definition.Extent.Text
function Assert($Value,$Message){if(-not $Value){throw $Message}}
function Assert-CenmNotCancelled {}
function Start-Sleep {param($Seconds,$Milliseconds)}
function Set-CenmClientStatus {param($Message,$Index,$State)}
function Get-CenmErrorText {param($Record)[string]$Record.Exception.Message}
$script:CenmActiveBoxIndex=0;$script:events=[Collections.Generic.List[string]]::new();$script:loggedIn=$false;$script:menuAlert=''
function Write-CenmLog {param($Event,$Data)$script:events.Add($Event)}
function No-Alert {
    $record=[Management.Automation.ErrorRecord]::new([Exception]::new('no such alert'),'alert','NotSpecified',$null)
    $record.ErrorDetails=[Management.Automation.ErrorDetails]::new('{"value":{"error":"no such alert"}}');throw $record
}
function Invoke-WebDriver {
    param($Method,$Path,$Body)
    if($Path.EndsWith('/alert/text')){if($script:loggedIn -and $script:menuAlert){return $script:menuAlert};No-Alert}
    if($Path.EndsWith('/alert/accept')){$script:events.Add('ALERT_ACCEPT');$script:menuAlert='';return}
    if($Path.EndsWith('/cookie') -and $Method -eq 'DELETE'){$script:events.Add('COOKIE_DELETE');$script:loggedIn=$false;return}
    if($Path.EndsWith('/url') -and $Method -eq 'POST'){$script:events.Add('NAVIGATE_LOGIN');return}
    if($Path.EndsWith('/url') -and $Method -eq 'GET'){if($script:loggedIn){return 'https://hcm.cenm.vn/menuM.aspx'}else{return 'https://hcm.cenm.vn/login.aspx'}}
    if($Path.EndsWith('/execute/sync')){
        if(([string]$Body.script) -match 'logoutPattern'){$script:events.Add('LOGOUT_DOM_CLICK');$script:loggedIn=$false;return @{clicked=$true;opened=$false;description='logout'}}
        return @{ready=$true;button=@{'element-6066-11e4-a52e-4f735466cecf'='login'}}
    }
    if($Path.EndsWith('/element/login/click')){$script:events.Add('LOGIN_CLICK');$script:loggedIn=$true;return}
    if($Path.EndsWith('/elements')){return @(@{'element-6066-11e4-a52e-4f735466cecf'='menu'})}
    if($Path.EndsWith('/element/menu/displayed')){return $true}
    if($Path.EndsWith('/element/menu/click')){$script:events.Add('MENU_CLICK');return}
    throw "Unexpected $Method $Path"
}
$testRoot=Join-Path $env:TEMP ('cenm-fresh-login-'+[guid]::NewGuid().ToString('N'));New-Item -ItemType Directory -Path $testRoot|Out-Null
$CredentialPath=Join-Path $testRoot 'login.xml';(New-Object Management.Automation.PSCredential('fixture',(ConvertTo-SecureString 'secret' -AsPlainText -Force)))|Export-Clixml $CredentialPath
$TimeoutSeconds=10
$script:loggedIn=$true
$loggedOut=Invoke-CenmLogout -SessionId fixture
Assert ($loggedOut -and -not $script:loggedIn) 'Logout control was not clicked before fresh login'
Assert (($script:events -join '|') -match 'LOGOUT_DOM_CLICK.*LOGOUT_CLICKED.*LOGOUT_COMPLETED') 'Logout stage was not fully logged'
$script:events.Clear();$script:loggedIn=$true;$script:menuAlert='Lỗi đường truyền'
$loggedOut=Invoke-CenmLogout -SessionId fixture
Assert (-not $loggedOut) 'Logout continued to use a page that reopened the connection popup'
Assert (($script:events -join '|') -eq 'ALERT_ACCEPT|LOGOUT_CONNECTION_NOTICE_CLOSED') 'Connection popup was not closed before abandoning the broken page'
$script:events.Clear()
Open-CenmAuthenticatedPage -SessionId fixture -ForceFreshLogin
$order=$script:events -join '|'
Assert ($order.IndexOf('COOKIE_DELETE') -gt $order.IndexOf('NAVIGATE_LOGIN') -and $order.IndexOf('COOKIE_DELETE') -lt $order.LastIndexOf('NAVIGATE_LOGIN')) 'Cookies must be cleared on the CENM origin before reloading login'
Assert ($order -match 'LOGIN_CLICK' -and $order -match 'MENU_CLICK' -and $order -match 'SESSION_COOKIES_CLEARED') 'Fresh login or menu click missing'
$script:events.Clear();$script:loggedIn=$false;$script:menuAlert='Lỗi đường truyền';$recoverable=$false
try { Open-CenmAuthenticatedPage -SessionId fixture -ForceFreshLogin } catch { $recoverable=Test-CenmMissingConnection -Record $_ }
Assert $recoverable 'Loi duong truyen after login was not classified for automatic relogin'
Assert (($script:events -join '|') -match 'ALERT_ACCEPT') 'Loi duong truyen alert was not closed'
$script:events.Clear();$script:loggedIn=$false
Open-CenmAuthenticatedPage -SessionId fixture -ForceFreshLogin
Assert (($script:events -join '|') -match 'MENU_CLICK') 'Login did not recover after the connection alert'
foreach($message in @('Chưa đăng nhập','Vui lòng đăng nhập lại','Phiên đăng nhập đã hết hạn','session expired')){
    Assert (Test-CenmRecoverableConnectionText -Text $message) "Login state was not recoverable: $message"
}
'PASS: recovery logs out first, handles fresh login, Loi duong truyen, logged-out and expired-session states, then opens the dossier menu.'
