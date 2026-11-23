param(
    [ValidateRange(10, 3600)][int]$TimeoutSeconds = 600,
    [string]$SoThung,
    [string]$QueuePath,
    [string]$CredentialPath,
    [string]$StatusPath
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'cenm_runtime.ps1')
. (Join-Path $PSScriptRoot 'cenm_errors.ps1')
Initialize-CenmRuntime
try {
    & (Join-Path $PSScriptRoot 'cenm_webdriver.ps1') -TimeoutSeconds $TimeoutSeconds -SoThung $SoThung -QueuePath $QueuePath -CredentialPath $CredentialPath -StatusPath $StatusPath
    Write-CenmLog 'RUN_FINISHED'
} catch {
    if(Test-CenmCancelledRecord $_){
        $unconfirmed=[bool]$_.Exception.Data['CenmUnconfirmed']
        $cancelState=if($unconfirmed){'cancelled-unconfirmed'}else{'cancelled'}
        Write-CenmLog 'RUN_CANCELLED' @{ Unconfirmed=$unconfirmed }
        if($StatusPath){
            $previous=$null
            if([IO.File]::Exists($StatusPath)){try{$previous=[IO.File]::ReadAllText($StatusPath)|ConvertFrom-Json}catch{}}
            $data=@{State=$cancelState;Index=0;Message=$_.Exception.Message;Uploads=$previous.Uploads;Browsers=$previous.Browsers;HistoryId=$previous.HistoryId}
            [IO.File]::WriteAllText($StatusPath,($data|ConvertTo-Json -Depth 6 -Compress),[Text.UTF8Encoding]::new($false))
        }
        return
    }
    $message = Get-CenmErrorText $_
    Write-CenmLog 'RUN_FAILED' @{ Error = $message; Stack = $_.ScriptStackTrace; Position = $_.InvocationInfo.PositionMessage }
    if ($StatusPath) {
        $failureRecord = $_
        try {
            $previous = $null
            if (Test-Path -LiteralPath $StatusPath) { $previous = Get-Content -LiteralPath $StatusPath -Raw -Encoding UTF8 | ConvertFrom-Json }
            $info = $previous.ErrorInfo
            if (-not $info) { $info = New-CenmErrorInfo -Message $message -LogPath $script:CenmLogPath }
            $info.Detail = $failureRecord.ScriptStackTrace + [Environment]::NewLine + $failureRecord.InvocationInfo.PositionMessage
            $failureIndex = if ($previous) { $previous.Index } else { -1 }
            $failure = @{ Message=$message; State='failed'; Index=$failureIndex; Uploads=$previous.Uploads; Browsers=$previous.Browsers; ErrorInfo=$info }
            [IO.File]::WriteAllText(($StatusPath + '.tmp'),($failure | ConvertTo-Json -Depth 6 -Compress),[Text.UTF8Encoding]::new($false))
            Move-Item -LiteralPath ($StatusPath + '.tmp') -Destination $StatusPath -Force
        } catch { Write-CenmLog 'ERROR_NOTICE_FAILED' @{ Error=(Get-CenmErrorText $_) } }
    }
    if (-not $StatusPath) {
        Add-Type -AssemblyName System.Windows.Forms
        $null = [System.Windows.Forms.MessageBox]::Show($message + [Environment]::NewLine + [Environment]::NewLine + 'Log: ' + $script:CenmLogPath, 'CENM - Da dung xu ly', 'OK', 'Error')
    }
    Write-Output 'CENM_ERROR_SHOWN'
    exit 1
}
