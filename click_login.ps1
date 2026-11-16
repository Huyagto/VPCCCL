param(
    [ValidateRange(10, 3600)][int]$TimeoutSeconds = 600,
    [string]$SoThung
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'cenm_runtime.ps1')
Initialize-CenmRuntime
try {
    & (Join-Path $PSScriptRoot 'cenm_webdriver.ps1') -TimeoutSeconds $TimeoutSeconds -SoThung $SoThung
    Write-CenmLog 'RUN_FINISHED'
} catch {
    $message = Get-CenmErrorText $_
    Write-CenmLog 'RUN_FAILED' @{ Error = $message; Stack = $_.ScriptStackTrace; Position = $_.InvocationInfo.PositionMessage }
    Add-Type -AssemblyName System.Windows.Forms
    $null = [System.Windows.Forms.MessageBox]::Show($message + [Environment]::NewLine + [Environment]::NewLine + 'Log: ' + $script:CenmLogPath, 'CENM - Da dung xu ly', 'OK', 'Error')
    Write-Output 'CENM_ERROR_SHOWN'
    exit 1
}
