$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
. (Join-Path $root 'legacy/cenm/cenm_batch.ps1')
$driver=Get-ChildItem (Join-Path $root '.cenm-driver') -Filter chromedriver.exe -Recurse | Sort-Object @{Expression={[version]$_.Directory.Parent.Name};Descending=$true} | Select-Object -First 1
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
function Invoke-WebDriver {
    param($Method,$Path,$Body=$null)
    $request=@{Method=$Method;Uri="http://127.0.0.1:$port$Path";TimeoutSec=15}
    if($null -ne $Body){$request.ContentType='application/json; charset=utf-8';$request.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 15 -Compress))}
    (Invoke-RestMethod @request).value
}
function Get-CenmSelectedCC {param($SessionId,$RowId) '003517'}
function Click-CenmNotarizationTab {param($SessionId)}
function Remove-CenmIncorrectAttachments {param($SessionId,$RowId,$FilePath,$ExpectedSoCC)}
function Set-CenmAttachmentName {param($SessionId,$RowId,$FilePath) throw 'Unexpected attachment rename'}
function Send-CenmDossierFile {param($SessionId,$RowId,$FilePath,$ExpectedSoCC) throw 'Unexpected PDF resend'}
$process=Start-Process $driver.FullName -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
$sessionId=$null
function Set-Parts([string[]]$Names,[string[]]$Unsaved=@(),[string]$Type='VB'){
    $records=@($Names | ForEach-Object {@{ten=$_;loai=$Type;id_file=$(if($_ -in $Unsaved){''}else{'saved-file'})}})
    $null=Invoke-WebDriver POST "/session/$sessionId/execute/sync" @{script='window.testRecords=arguments[0];return true;';args=@(,$records)}
}
$base='0014-003517-2020-VB';$file=@{FullName=$base+'.pdf'}
try{
    for($i=0;$i -lt 30;$i++){try{$null=Invoke-WebDriver GET '/status';break}catch{Start-Sleep -Milliseconds 200}}
    $session=Invoke-WebDriver POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';'goog:chromeOptions'=@{args=@('--headless=new','--no-first-run')}}}}
    $sessionId=$session.sessionId
    $html='<input id="ctl00_ContentPlaceHolder1_so_cc" value="003517"><table id="ctl00_ContentPlaceHolder1_GR_fi"></table><script>window.b_so_id="row";window.testRecords=[];window.GridX_Fdt_layA=()=>{const keys=["ten","loai","id_file"];return [keys,window.testRecords.map(r=>keys.map(k=>r[k]))];};</script>'
    $null=Invoke-WebDriver POST "/session/$sessionId/url" @{url=('data:text/html,'+[uri]::EscapeDataString($html))}
    foreach($names in @(@($base),@("${base}_1","${base}_2"),@("${base}_1","${base}_2","${base}_3"),@("${base}_1","${base}_2","${base}_1","${base}_2"),@("${base}_1.pdf","${base}_2.pdf"))){
        Set-Parts -Names $names
        $check=Get-CenmAttachmentVerification $sessionId row $file.FullName
        if(-not $check.ok){throw ('Saved base or split group was not recognized: '+($names -join ','))}
        Invoke-CenmResumableUpload $sessionId @{Id='row'} $file '3517'
    }
    foreach($names in @(@("${base}_1"),@("${base}_1","${base}_3"))){
        Set-Parts -Names $names
        $blocked=$false
        try{Invoke-CenmResumableUpload $sessionId @{Id='row'} $file '3517'}catch{$blocked=$_.Exception.Message -match 'Khong upload lai'}
        if(-not $blocked){throw 'Partial split group was not protected against resend'}
    }
    Set-Parts -Names @("${base}_1","${base}_2") -Unsaved @("${base}_2")
    if((Get-CenmAttachmentVerification $sessionId row $file.FullName).ok){throw 'Unsaved part accepted'}
    Set-Parts -Names @("${base}_1","${base}_2") -Type 'OTHER'
    if((Get-CenmAttachmentVerification $sessionId row $file.FullName).ok){throw 'Wrong document type accepted'}
    Set-Parts -Names @('0014-003518-2020-VB_1','0014-003518-2020-VB_2','0014-003517-2021-VB_1','0014-003517-2021-VB_2')
    $check=Get-CenmAttachmentVerification $sessionId row $file.FullName
    if($check.ok -or $check.splitFound){throw 'Other CC/year was accepted as the same document'}
    'PASS: actual Chrome recognizes saved base, 2/3 parts, duplicate parts and .pdf suffix; no resend; gaps/single/unsaved/type/CC/year checked.'
}finally{
    if($sessionId){try{$null=Invoke-WebDriver DELETE "/session/$sessionId"}catch{}}
    if(-not $process.HasExited){Stop-Process -Id $process.Id}
}
