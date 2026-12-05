param(
    [Parameter(Mandatory)][ValidateRange(1900,9999)][int]$FromYear,
    [Parameter(Mandatory)][ValidateRange(1900,9999)][int]$ToYear,
    [string]$ReportPath = (Join-Path (Get-Location).Path ("CENMAudit-{0:yyyyMMdd-HHmmss}.csv" -f (Get-Date))),
    [string]$CredentialPath,
    [switch]$ReadCredentialFromStdin,
    [switch]$SignWithToken,
    [switch]$ControlChromeWindow
)
$ErrorActionPreference = 'Stop'
if ([Console]::IsOutputRedirected) { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) }
if ($FromYear -gt $ToYear) { throw 'FromYear must be less than or equal to ToYear.' }
$report = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReportPath)
if (Test-Path -LiteralPath $report) { throw "Report already exists: $report" }
$options = @{ FromYear = $FromYear; ToYear = $ToYear; ReportPath = $report; SignWithToken = [bool]$SignWithToken }
$credential = $null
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
    } finally {
        $password = $null
        $pin = $null
        $reader.Dispose()
    }
}
& (Join-Path $PSScriptRoot 'cenm_webdriver.ps1') -Audit $options -CredentialPath $CredentialPath -AuditCredential $credential -AuditChromeControl:$ControlChromeWindow
