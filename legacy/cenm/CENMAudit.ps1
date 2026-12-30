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
    [switch]$Resume,
    [switch]$ImportLegacy,
    [string]$ResumeQueuePath,
    [switch]$SessionHost,
    [ValidateRange(1,12)][int]$FirstMonth = 1,
    [ValidateRange(1,12)][int]$LastMonth = 12,
    [string]$ExactDate,
    [string]$FromDate,
    [string]$ToDate,
    [switch]$ControlChromeWindow
)
$ErrorActionPreference = 'Stop'
if ([Console]::IsOutputRedirected) { [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false) }
if ($FromYear -gt $ToYear) { throw 'FromYear must be less than or equal to ToYear.' }
. (Join-Path $PSScriptRoot 'cenm_audit.ps1')
$env:CENM_DATA_DIR = Get-CenmAuditDataDirectory
if ([string]::IsNullOrWhiteSpace($ReportPath)) { $ReportPath = New-CenmAuditReportPath }
$report = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($ReportPath)
if ((Test-Path -LiteralPath $report) -and -not $Resume) { throw "Report already exists: $report" }
if(-not $SignOnly -and -not $SignWithToken -and -not $SessionHost){throw 'Đã bỏ đối chiếu PDF. Chọn -SignOnly để ký Token TC.'}
if($SignWithToken){$SignOnly=$true}
if ($SignOnly) { $SignWithToken = $true }
$options = @{ FromYear = $FromYear; ToYear = $ToYear; ReportPath = $report; SignWithToken = [bool]$SignWithToken; SignOnly = [bool]$SignOnly }
if($ExactDate){
 $day=ConvertTo-CenmAuditExactDate $ExactDate
 if($day.Year -ne $FromYear -or $day.Year -ne $ToYear -or $ResumeQueuePath -or $ReadRetrySelectionFromStdin -or $ImportLegacy -or $SessionHost -or $ParallelSigning){throw 'Invalid exact-day scope; no browser opened.'}
 $FirstMonth=$LastMonth=$day.Month;$options.ExactDate=$ExactDate
}
if($FromDate -or $ToDate){
 $startDate=ConvertTo-CenmAuditExactDate $FromDate;$endDate=ConvertTo-CenmAuditExactDate $ToDate
 if($ExactDate -or $startDate -gt $endDate -or $startDate.Year -ne $FromYear -or $endDate.Year -ne $ToYear -or $ResumeQueuePath -or $ReadRetrySelectionFromStdin -or $ImportLegacy -or $SessionHost -or $ParallelSigning){throw 'Invalid signing date range; no browser opened.'}
 $FirstMonth=$startDate.Month;$LastMonth=$endDate.Month;$options.FromDate=$FromDate;$options.ToDate=$ToDate
}
if($Resume){$options.Resume=$true}
if($ImportLegacy){$options.ImportLegacy=$true}
if($SessionHost){$options.SessionHost=$true}
if($ResumeQueuePath){
 if(-not $Resume -or -not $SignOnly){throw 'Resume queue requires sign-only resume mode.'}
 $options.QueueParts=@([IO.File]::ReadAllText($ResumeQueuePath)|ConvertFrom-Json|ForEach-Object {$_})
 if(-not $options.QueueParts.Count -or @($options.QueueParts|Where-Object {$_.Index -notmatch '^\d+$' -or $_.FirstYear -lt 1900 -or $_.LastYear -gt 9999 -or $_.FirstYear -gt $_.LastYear -or $_.FirstMonth -lt 1 -or $_.FirstMonth -gt 12 -or $_.LastMonth -lt 1 -or $_.LastMonth -gt 12 -or -not $_.ReportPath}).Count){throw 'Danh sách tháng không hợp lệ; chưa mở Chrome.'}
}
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
