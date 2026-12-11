param(
    [Parameter(Mandatory)][ValidateRange(1900,9999)][int]$FromYear,
    [Parameter(Mandatory)][ValidateRange(1900,9999)][int]$ToYear,
    [string]$ReportPath,
    [string]$CredentialPath,
    [switch]$ReadCredentialFromStdin,
    [switch]$ReadRetrySelectionFromStdin,
    [switch]$SignWithToken,
    [switch]$SignOnly,
    [switch]$ParallelSigning,
    [ValidateRange(1,12)][int]$FirstMonth = 1,
    [ValidateRange(1,12)][int]$LastMonth = 12,
    [switch]$ControlChromeWindow
)
$ErrorActionPreference = 'Stop'
if ([Console]::IsOutputRedirected) { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) }
if ($FromYear -gt $ToYear) { throw 'FromYear must be less than or equal to ToYear.' }
. (Join-Path $PSScriptRoot 'cenm_audit.ps1')
$env:CENM_DATA_DIR = Get-CenmAuditDataDirectory
if ([string]::IsNullOrWhiteSpace($ReportPath)) { $ReportPath = New-CenmAuditReportPath }
$report = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReportPath)
if (Test-Path -LiteralPath $report) { throw "Report already exists: $report" }
if ($SignOnly) { $SignWithToken = $true }
$options = @{ FromYear = $FromYear; ToYear = $ToYear; ReportPath = $report; SignWithToken = [bool]$SignWithToken; SignOnly = [bool]$SignOnly }
if ($ParallelSigning) {
    if (-not $SignOnly -or $ReadRetrySelectionFromStdin) { throw 'Parallel signing requires a year range in sign-only mode.' }
    $env:CENM_PARALLEL_SIGNING = '1'
}
if ($FirstMonth -ne 1 -or $LastMonth -ne 12) {
    if (-not $SignOnly -or $ReadRetrySelectionFromStdin -or ($FromYear -eq $ToYear -and $FirstMonth -gt $LastMonth)) { throw 'Invalid signing month range.' }
    $options.FirstMonth = $FirstMonth
    $options.LastMonth = $LastMonth
}
$credential = $null
if ($ReadRetrySelectionFromStdin -and -not $ReadCredentialFromStdin) { throw 'Expected retry selection over redirected input.' }
if ($ReadCredentialFromStdin) {
    if ($CredentialPath -or -not [Console]::IsInputRedirected) { throw 'Expected one credential source over redirected input.' }
    $reader = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.Encoding]::UTF8)
    try {
        $username = $reader.ReadLine()
        $password = $reader.ReadLine()
        if ([string]::IsNullOrWhiteSpace($username) -or [string]::IsNullOrEmpty($password)) { throw 'CENM credentials are required.' }
        $credential = [pscredential]::new($username, (ConvertTo-SecureString -String $password -AsPlainText -Force))
        if ($SignWithToken) {
            $pin = $reader.ReadLine()
            if ($pin) { $options.TokenPin = ConvertTo-SecureString -String $pin -AsPlainText -Force }
        }
        if ($ReadRetrySelectionFromStdin) {
            $selection = @($reader.ReadLine() | ConvertFrom-Json | ForEach-Object { $_ })
            if (-not $selection.Count -or @($selection | Where-Object {
                $_.DossierId -notmatch '^[1-9][0-9]{0,31}$' -or $_.Period -notmatch '^(?:(?:0[1-9]|1[0-2])/)?[0-9]{4}$' -or
                [int]($_.Period -split '/')[-1] -lt $FromYear -or [int]($_.Period -split '/')[-1] -gt $ToYear
            }).Count) { throw 'Danh sách hồ sơ chạy lại không hợp lệ.' }
            $options.RetryDossiers = $selection
        }
    } finally {
        $password = $null
        $pin = $null
        $reader.Dispose()
    }
}
& (Join-Path $PSScriptRoot 'cenm_webdriver.ps1') -Audit $options -CredentialPath $CredentialPath -AuditCredential $credential -AuditChromeControl:$ControlChromeWindow
