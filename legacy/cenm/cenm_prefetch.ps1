# Read-ahead results are observations, never signing instructions or credentials.
function Get-CenmPrefetchEnabled {
    return -not $script:CenmPrefetchDisabled -and $env:CENM_PREFETCH_ROOT -and $env:CENM_PREFETCH_RUN -match '^[a-f0-9]{32}$' -and $env:CENM_ACCOUNT_KEY -match '^[A-F0-9]{32,64}$'
}
function Get-CenmPrefetchKey($Row) {
    $hash=[Security.Cryptography.SHA256]::Create()
    try{return [BitConverter]::ToString($hash.ComputeHash([Text.Encoding]::UTF8.GetBytes(([string]$Row.id)+'|'+[string]$Row.number))).Replace('-','').Substring(0,32)}
    finally{$hash.Dispose()}
}
function Get-CenmPrefetchObservationPath($Row){
    $key=Get-CenmPrefetchKey $Row
    return Join-Path $env:CENM_PREFETCH_ROOT ('observations/'+$key.Substring(0,2)+'/'+$key+'.json')
}
function Write-CenmPrefetchCursor {
    param([string]$DateFrom,[string]$DateTo,[int]$Page,[int]$Total,[string[]]$DoneIds,[string]$CurrentId,[int]$RowCount=0)
    if(-not (Get-CenmPrefetchEnabled)){return}
    $record=@{State='running';Message='cursor';Version=1;Run=$env:CENM_PREFETCH_RUN;Account=$env:CENM_ACCOUNT_KEY;DateFrom=$DateFrom;DateTo=$DateTo;Page=$Page;Total=$Total;DoneIds=@($DoneIds);CurrentId=$CurrentId;RowCount=$RowCount;Utc=[datetime]::UtcNow.ToString('o')}
    try{Write-CenmStatusSnapshot -Path (Join-Path $env:CENM_PREFETCH_ROOT 'cursor.json') -Json ($record|ConvertTo-Json -Depth 5 -Compress)}
    catch{$script:CenmPrefetchDisabled=$true;Write-CenmLog 'PREFETCH_STORAGE_UNAVAILABLE' @{Fallback='primary-read'}}
}
function Read-CenmPrefetchCursor {
    if(-not (Get-CenmPrefetchEnabled)){return}
    $cursor=Read-CenmStatusSnapshot -Path (Join-Path $env:CENM_PREFETCH_ROOT 'cursor.json')
    if($cursor -and $cursor.Version -eq 1 -and $cursor.Run -ceq $env:CENM_PREFETCH_RUN -and $cursor.Account -ceq $env:CENM_ACCOUNT_KEY -and $cursor.Page -ge 1 -and $cursor.Total -ge $cursor.Page){return $cursor}
}
function Write-CenmPrefetchObservation {
    param($Row,[string]$Number,[object[]]$Files,[string]$DateFrom,[string]$DateTo)
    if(-not (Get-CenmPrefetchEnabled)){return}
    if($Row.id -notmatch '^[1-9][0-9]{0,31}$' -or -not $Row.number){throw 'Invalid read-ahead dossier identity'}
    $files=@($Files|Where-Object {$_})
    $kind=if(-not $files.Count){'EMPTY'}elseif(-not @($files|Where-Object {-not $_.name -or $_.tcSigned -isnot [bool] -or $_.tcSigned -ne $true}).Count){'SIGNED'}else{'PENDING'}
    $record=@{State='ready';Message=$kind;Version=1;Run=$env:CENM_PREFETCH_RUN;Account=$env:CENM_ACCOUNT_KEY;Id=[string]$Row.id;DossierNumber=[string]$Row.number;DossierDate=[string]$Row.date;Number=$Number;Kind=$kind;Files=$files;DateFrom=$DateFrom;DateTo=$DateTo;Utc=[datetime]::UtcNow.ToString('o')}
    $path=Get-CenmPrefetchObservationPath $Row
    Write-CenmStatusSnapshot -Path $path -Json ($record|ConvertTo-Json -Depth 8 -Compress)
    return $kind
}
function Read-CenmPrefetchObservation {
    param($Row,[string]$DateFrom,[string]$DateTo)
    if(-not (Get-CenmPrefetchEnabled)){return}
    $path=Get-CenmPrefetchObservationPath $Row
    $file=Get-ChildItem -LiteralPath ([IO.Path]::GetDirectoryName($path)) -Filter ([IO.Path]::GetFileName($path)+'.s*.json') -File -ErrorAction SilentlyContinue|Sort-Object Name -Descending|Select-Object -First 1
    if(-not $file){return}
    try{$entry=[IO.File]::ReadAllText($file.FullName,[Text.Encoding]::UTF8)|ConvertFrom-Json -ErrorAction Stop}catch{return}
    if(-not $entry -or $entry.Version -ne 1 -or $entry.Run -cne $env:CENM_PREFETCH_RUN -or $entry.Account -cne $env:CENM_ACCOUNT_KEY){return}
    if($entry.Id -cne [string]$Row.id -or $entry.DossierNumber -cne [string]$Row.number -or $entry.DossierDate -cne [string]$Row.date -or $entry.DateFrom -ne $DateFrom -or $entry.DateTo -ne $DateTo){return}
    try{$age=([datetime]::UtcNow-[datetime]::Parse($entry.Utc,[Globalization.CultureInfo]::InvariantCulture,[Globalization.DateTimeStyles]::RoundtripKind)).TotalSeconds}catch{return}
    if($age -lt 0 -or $age -gt 300 -or $entry.Kind -notin @('EMPTY','SIGNED','PENDING')){return}
    if($Row.notaryNumber -and ($Row.notaryNumber -replace '^0+(?=\d)','') -ne ($entry.Number -replace '^0+(?=\d)','')){return}
    $files=@($entry.Files|Where-Object {$_})
    if($entry.Kind -eq 'EMPTY' -and $files.Count){return}
    if($entry.Kind -eq 'SIGNED' -and (-not $files.Count -or @($files|Where-Object {-not $_.name -or $_.tcSigned -isnot [bool] -or $_.tcSigned -ne $true}).Count)){return}
    return $entry
}
function Set-CenmPrefetchResult {
    param($Result,$Entry,$Totals)
    if($Entry.Kind -eq 'EMPTY'){
        $Result.NotaryNumber=$Entry.Number;$Result.UploadStatus='NOT_UPLOADED';$Result.ContentStatus='NO_FILE';$Result.SignatureStatus='NO_FILE'
    }elseif($Entry.Kind -eq 'SIGNED'){
        Set-CenmAuditCachedSignedResult -Result $Result -Entry @{Number=$Entry.Number;Names=@($Entry.Files.name)} -Totals $Totals
        $checks=@($Result.AttachmentChecks|ConvertFrom-Json|ForEach-Object {$_})
        foreach($check in $checks){$check.Source='READ_AHEAD'}
        $Result.AttachmentChecks=ConvertTo-Json -InputObject $checks -Compress
    }else{return $false}
    Write-CenmLog 'AUDIT_READ_AHEAD_USED' @{RowId=$Result.DossierId;Kind=$Entry.Kind}
    Write-Host ('CENMAUDIT|READ_AHEAD_USED|'+$Entry.Kind)
    return $true
}
function Get-CenmReaderCandidates {
    param([object[]]$Rows,$Cursor,[int]$Page,[hashtable]$Visited,[string]$Scope,[int]$Lane)
    if($Page -lt $Cursor.Page -or $Page -gt $Cursor.Page+1){return}
    $current=[Array]::IndexOf([object[]]@($Rows.id),[string]$Cursor.CurrentId)
    for($i=0;$i -lt $Rows.Count;$i++){
        if($Page -eq $Cursor.Page){if($current -ge 0 -and $i -gt $current+12){break}}
        elseif($i -ge [math]::Max(0,12-([int]$Cursor.RowCount-@($Cursor.DoneIds).Count))){break}
        $row=$Rows[$i];$id=[string]$row.id
        if($id -notmatch '^[1-9][0-9]{0,31}$'){continue}
        $readerCount=if($env:CENM_READER_COUNT){[int]$env:CENM_READER_COUNT}else{2}
        if($readerCount -lt 1 -or $readerCount -gt 12){throw 'Invalid reader count'}
        if((Get-CenmReaderLaneNumber -Id $id -Count $readerCount) -ne $Lane){continue}
        if($Page -eq $Cursor.Page -and ($id -eq $Cursor.CurrentId -or $id -in @($Cursor.DoneIds))){continue}
        if($Visited.ContainsKey($Scope+'|'+$id)){continue}
        $row
    }
}
function Get-CenmReaderLaneNumber {
 param([string]$Id,[ValidateRange(1,12)][int]$Count)
 $slot=0;foreach($digit in $Id.ToCharArray()){$slot=($slot*10+[int][char]$digit-48)%$Count};return $slot+1
}
