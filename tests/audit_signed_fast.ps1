$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
foreach($module in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_audit.ps1')){. (Join-Path (Join-Path $root 'legacy/cenm') $module)}
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
$testRoot=Join-Path $root ('tests\results\audit-signed-fast-'+[guid]::NewGuid().ToString('N'))
$saved=@{};foreach($name in @('CENM_DATA_DIR','CENM_RUN_LOG','CENM_LOG_DIR','TEMP','TMP')){$saved[$name]=[Environment]::GetEnvironmentVariable($name)}
$env:CENM_DATA_DIR=$testRoot;$env:CENM_RUN_LOG=$null;$env:CENM_LOG_DIR=$null
Initialize-CenmRuntime
$listener=[Net.Sockets.TcpListener]::new([Net.IPAddress]::Loopback,0)
$listener.Start();$port=$listener.LocalEndpoint.Port;$listener.Stop()
function Invoke-WebDriver {
    param($Method,$Path,$Body=$null)
    $request=@{Method=$Method;Uri="http://127.0.0.1:$port$Path";TimeoutSec=20}
    if($null -ne $Body){$request.ContentType='application/json; charset=utf-8';$request.Body=[Text.Encoding]::UTF8.GetBytes(($Body|ConvertTo-Json -Depth 15 -Compress))}
    return (Invoke-RestMethod @request).value
}
function Initialize-CenmAuditOcr {throw 'Sign-only must not initialize OCR'}
function Invoke-CenmAuditTokenSign {$script:signChecks++;return 'ALREADY_SIGNED'}
function Enter-CenmAuditTokenLease {param($SessionId,$RowId) return @{Owned=$true;SessionId=$SessionId;RowId=$RowId}}
function Exit-CenmAuditTokenLease {}
$Audit=@{SignOnly=$true}
$driver=Get-ChildItem (Join-Path $root '.cenm-driver') -Filter chromedriver.exe -Recurse | Sort-Object @{Expression={[version]$_.Directory.Parent.Name};Descending=$true} | Select-Object -First 1
$process=Start-Process -FilePath $driver.FullName -ArgumentList "--port=$port" -WindowStyle Hidden -PassThru
$id=$null
try {
    for($attempt=0;$attempt -lt 30;$attempt++){try{$null=Invoke-WebDriver GET '/status';break}catch{Start-Sleep -Milliseconds 200}}
    $session=Invoke-WebDriver POST '/session' @{capabilities=@{alwaysMatch=@{browserName='chrome';'goog:chromeOptions'=@{args=@('--headless=new','--no-first-run',('--user-data-dir='+(Join-Path $testRoot 'browser')))}}}}
    $id=$session.sessionId
    $null=Invoke-WebDriver POST "/session/$id/url" @{url='data:text/html,<html><body></body></html>'}
    $fixture=@'
window.b_so_id = '';
window.__cenmActivity = {pending:0, started:0, last:0};
window.rowLoads = 0; window.attachmentClicks = 0; window.signatureMode = 'signed';
document.body.innerHTML = '<table id="ctl00_ContentPlaceHolder1_GR_lke">' + [101,102,103].map(id =>
 '<tr hang="'+id+'"><td cot="so_id">'+id+'</td><td cot="so_hs" onclick="window.b_so_id=\''+id+'\';pcchs_hs_P_CHUYEN_HANG(0)">HS'+id+'</td></tr>').join('') +
 '</table><input id="ctl00_ContentPlaceHolder1_so_cc"><a id="tabs" paid="tab-panel" class="css_tab_ngang_ac">C\u00f4ng ch\u1ee9ng</a><div id="tab-panel">active</div><table id="ctl00_ContentPlaceHolder1_GR_fi"></table>';
document.getElementById('tabs').id='ctl00_ContentPlaceHolder1_NPa_cc';
window.renderAttachments = () => {
 const mode=window.signatureMode, id=window.b_so_id;
 const names = mode === 'ambiguous' ? ['same.pdf','same.pdf'] : ['A-'+id+'.pdf','B-'+id+'.pdf'];
 window.files = names.map((name,index) => [name,'VB','file-'+id+'-'+index,'X','saved-'+id]);
 const head=mode === 'unknown' ? 'Unknown signature' : 'TC k\u00fd';
 document.getElementById('ctl00_ContentPlaceHolder1_GR_fi').innerHTML='<tr><th></th><th>Name</th><th>Type</th><th>ID</th><th>Saved</th><th>'+head+'</th><th>X</th></tr>' + names.map((name,index) =>
  '<tr hang="'+index+'" onclick="window.attachmentClicks++"><td></td><td cot="ten">'+name+'</td><td cot="loai">VB</td><td cot="id_file">'+(mode === 'ambiguous' ? '' : 'file-'+id+'-'+index)+'</td><td cot="trangthai">X</td><td>X</td><td><input type="checkbox"></td></tr>').join('');
};
window.GridX_Fdt_layA = () => [['ten','loai','id_file','trangthai','goc'],window.files];
window.pcchs_hs_P_CHUYEN_HANG = () => {
 window.rowLoads++;
 const loadingId=window.b_so_id;window.b_so_id='';
 const activity=window.__cenmActivity;
 activity.started++;activity.pending++;activity.last=Date.now();
 setTimeout(() => {
  window.b_so_id=loadingId;
  document.getElementById('ctl00_ContentPlaceHolder1_so_cc').value=window.b_so_id.padStart(6,'0');
  renderAttachments();activity.pending--;activity.last=Date.now();
 },30);
};
'@
    $null=Invoke-WebDriver POST "/session/$id/execute/sync" @{script=$fixture;args=@()}
    $cachePath=Join-Path $testRoot 'checks.jsonl';$cache=Open-CenmAuditCheckCache $cachePath
    $downloads=@{NeedsReset=$false};$token=@{Results=@{};Pending=@{}}
    $totals=@{AlreadySigned=0;SignedFiles=0;FailedFiles=0;SignedDossierSkips=0}
    $script:signChecks=0
    $watch=[Diagnostics.Stopwatch]::StartNew()
    foreach($number in 101..103){
        $row=@{id=[string]$number;number=('HS'+$number);notaryNumber=$number.ToString('D6');date='02/01/2020'}
        $result=Get-CenmAuditResult -Year 2020 -Period '01/2020' -Page 1 -Row $row
        Invoke-CenmAuditDossier -SessionId $id -Row $row -Result $result -DownloadDirectory $testRoot -Position @{} -Downloads $downloads -Token $token -Cache $cache -Totals $totals -SignOnly
        Assert ($result.SignatureStatus -eq 'ALREADY_SIGNED' -and $result.Error -eq '') ('Signed dossier was not handled: '+$result.Error)
        $checks=@($result.AttachmentChecks|ConvertFrom-Json|ForEach-Object {$_})
        Assert (@($checks|Where-Object Source -eq 'SIGNED_GRID').Count -eq 2) ('TC marks were not read together: '+$result.AttachmentChecks)
    }
    $watch.Stop()
    $loads=Invoke-WebDriver POST "/session/$id/execute/sync" @{script='return {loads:window.rowLoads,clicks:window.attachmentClicks};';args=@()}
    Assert ($loads.loads -eq 3 -and $loads.clicks -eq 0 -and $script:signChecks -eq 0 -and $cache.Signed.Count -eq 3) 'Already-signed dossiers triggered redundant reloads, attachment selection or signing checks'
    function Set-CenmAuditPeriod {return @{total=1;page=1;rows=@(foreach($number in 101..103){@{id=[string]$number;number=('HS'+$number);notaryNumber=$number.ToString('D6');date='02/01/2020'}})}}
    $report=Join-Path $testRoot 'repeat.csv'
    Invoke-CenmAudit -SessionId $id -FromYear 2020 -ToYear 2020 -ReportPath $report -DownloadDirectory $testRoot -CheckCachePath $cachePath -SignOnly
    $rows=@(Import-Csv -LiteralPath $report)
    Assert ($rows.Count -eq 3 -and @($rows|Where-Object SignatureStatus -ne ALREADY_SIGNED).Count -eq 0) 'Repeated signed audit lost dossier results'
    Assert ((Invoke-WebDriver POST "/session/$id/execute/sync" @{script='return window.rowLoads;';args=@()}) -eq 6) 'A new run trusted historical signatures without reading the current attachment list'
    $null=Invoke-WebDriver POST "/session/$id/execute/sync" @{script="window.signatureMode='unknown';";args=@()}
    $row=@{id='101';number='HS101';date='02/01/2020'};$result=Get-CenmAuditResult -Year 2020 -Period '01/2020' -Page 1 -Row $row
    Invoke-CenmAuditDossier -SessionId $id -Row $row -Result $result -DownloadDirectory $testRoot -Position @{} -Downloads $downloads -Token $token -Cache $cache -Totals $totals -SignOnly
    Assert ($script:signChecks -eq 2) 'An unknown TC column was silently treated as signed'
    $null=Invoke-WebDriver POST "/session/$id/execute/sync" @{script="window.signatureMode='ambiguous';renderAttachments();";args=@()}
    $attachments=Get-CenmAuditAttachments -SessionId $id -RowId '101'
    Assert ($attachments.files.Count -eq 2 -and @($attachments.files|Where-Object tcSigned -eq $true).Count -eq 0) 'Ambiguous duplicate names were silently treated as signed'
    'PASS: actual Chrome loads each signed dossier once; both TC marks read together; no attachment clicks/sign attempts; a new pass checks current attachments; unknown/ambiguous signatures retain checked path. First 3 dossiers: '+[math]::Round($watch.Elapsed.TotalSeconds,2)+' seconds.'
} finally {
    if($id){try{$null=Invoke-WebDriver DELETE "/session/$id"}catch{}}
    if($process -and -not $process.HasExited){Stop-Process -Id $process.Id}
    foreach($name in $saved.Keys){[Environment]::SetEnvironmentVariable($name,$saved[$name])}
    $resolved=[IO.Path]::GetFullPath($testRoot)
    $allowed=[IO.Path]::GetFullPath((Join-Path $root 'tests\results')).TrimEnd('\')+'\'
    if($resolved.StartsWith($allowed,[StringComparison]::OrdinalIgnoreCase) -and (Split-Path $resolved -Leaf) -like 'audit-signed-fast-*'){Remove-Item -LiteralPath $resolved -Recurse -Force}
}
