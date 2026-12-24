$ErrorActionPreference='Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'legacy/cenm/cenm_dates.ps1')
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
function Assert-CenmNotCancelled {if($script:cancel){throw 'CANCELLED'}}
function Start-Sleep {param($Milliseconds)}
function Invoke-WebDriver {
    param($Method,$Path,$Body)
    if($Path.EndsWith('/window/handles')){
        if($script:existing -or ($script:clicks -gt 0 -and -not $script:blocked)){return @('menu','dossier')}
        return @('menu')
    }
    if($Path.EndsWith('/window')){$script:current=$Body.handle;return}
    if($Path.EndsWith('/frame')){return}
    if($Path.EndsWith('/url')){
        if($script:current -eq 'dossier'){return 'https://hcm.cenm.vn/App_form/pcchs/pcchs_hs.aspx'}
        return $script:menuUrl
    }
    if($Path.EndsWith('/elements')){
        $script:lookups++
        if($script:missing){return @()}
        return @(@{'element-6066-11e4-a52e-4f735466cecf'='menu-button'})
    }
    if($Path.EndsWith('/displayed')){return $true}
    if($Path.EndsWith('/click')){
        $script:attempts++
        if($script:stale -and $script:attempts -eq 1){
            $record=[Management.Automation.ErrorRecord]::new([Exception]::new('stale element reference'),'stale','NotSpecified',$null)
            $record.ErrorDetails=[Management.Automation.ErrorDetails]::new('stale element reference')
            throw $record
        }
        $script:clicks++;return
    }
    throw "Unexpected command: $Method $Path"
}
function Reset-Fixture {
    $script:existing=$false;$script:blocked=$false;$script:missing=$false;$script:stale=$false;$script:cancel=$false
    $script:clicks=0;$script:attempts=0;$script:lookups=0
    $script:menuUrl='https://hcm.cenm.vn/menuM.aspx'
}
Reset-Fixture
Switch-CenmDossierWindow test -WaitSeconds 2
Assert ($script:current -eq 'dossier' -and $script:clicks -eq 1) 'Menu-only session did not reopen and select dossier window'
Reset-Fixture
$script:existing=$true
Switch-CenmDossierWindow test -WaitSeconds 0
Assert ($script:clicks -eq 0 -and $script:lookups -eq 0) 'Existing dossier window caused an unnecessary menu click'
Reset-Fixture
$script:stale=$true
Switch-CenmDossierWindow test -WaitSeconds 2
Assert ($script:attempts -eq 2 -and $script:clicks -eq 1) 'Stale menu element was not retried'
Reset-Fixture
$script:blocked=$true
$caught=$null
try{Switch-CenmDossierWindow test -WaitSeconds 1}catch{$caught=$_}
Assert ($caught -and $caught.Exception.Message.Contains('Khong tim thay cua so') -and $script:clicks -eq 1) 'Blocked popup was clicked repeatedly or silently accepted'
foreach($url in @('https://hcm.cenm.vn/login.aspx','https://example.com/menuM.aspx')){
    Reset-Fixture
    $script:menuUrl=$url
    $caught=$null
    try{Switch-CenmDossierWindow test -WaitSeconds 0}catch{$caught=$_}
    Assert ($caught -and $script:lookups -eq 0 -and $script:clicks -eq 0) 'Login or external page was treated as the portal menu'
}
Reset-Fixture
$script:missing=$true
$caught=$null
try{Switch-CenmDossierWindow test -WaitSeconds 0}catch{$caught=$_}
Assert ($caught -and $script:clicks -eq 0) 'Missing menu item was silently accepted'
Reset-Fixture
$script:cancel=$true
$caught=$null
try{Switch-CenmDossierWindow test -WaitSeconds 2}catch{$caught=$_}
Assert ($caught -and $caught.Exception.Message -eq 'CANCELLED' -and $script:clicks -eq 0) 'Cancellation did not stop window recovery'
'PASS: menu-only recovery, existing window preference, stale element retry, bounded popup click, origin/login guard, missing menu, cancellation.'
