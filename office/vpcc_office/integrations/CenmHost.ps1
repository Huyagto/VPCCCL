$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
[Windows.Forms.Application]::SetCompatibleTextRenderingDefault($false)
$mutex = New-Object Threading.Mutex($false, 'Local\VPCCOffice.Cenm.Session')
$owned = $false
try {
    try { $owned = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $owned = $true }
    if (-not $owned) { throw 'Một phiên CENM khác đang mở trong Office.' }
    $module = $env:VPCC_CENM_MODULE
    $null = [Reflection.Assembly]::LoadFrom((Join-Path $PSScriptRoot 'OfficeCenm.dll'))
    $parentHandle = [long]$env:VPCC_CENM_PARENT
    $parentPid = [int]$env:VPCC_CENM_OWNER
    $status = $env:VPCC_CENM_STATUS
    $command = $env:VPCC_CENM_COMMAND
    # Anonymous stdin pipe only: no password in CLI, environment, status or a disk file.
    $identityLine = [Console]::ReadLine()
    $script:officeIdentity = if ($identityLine) { $identityLine | ConvertFrom-Json } else { $null }
    $identityLine = $null
    if ($module -eq 'audit') {
        $script:officeForm = [OfficeCenmBridge]::CreateAudit()
        if ($script:officeIdentity) {
            [OfficeCenmBridge]::UseOfficeIdentity($script:officeForm, $script:officeIdentity.username, $script:officeIdentity.password)
            $script:officeIdentity = $null
        }
        [OfficeCenmBridge]::Attach($script:officeForm, $parentHandle, $parentPid, $status, $command,
            [Func[bool]]{ [OfficeCenmBridge]::AuditBusy($script:officeForm) })
        [Windows.Forms.Application]::Run($script:officeForm)
        $script:officeForm.Dispose()
    } elseif ($module -eq 'scan') {
        # Load the existing Scan UI and worker functions without starting a login or upload.
        foreach ($file in @('cenm_runtime.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_ui.ps1','cenm_client.ps1','cenm_windows.ps1','cenm_history.ps1','cenm_errors.ps1')) {
            . (Join-Path $PSScriptRoot $file)
        }
        Initialize-CenmRuntime
        Show-CenmClient -OnReady {
            param($client)
            $script:officeClient = $client
            if ($script:officeIdentity) {
                $client.State.OfficeIdentity = $true
                [OfficeCenmBridge]::UseScanIdentity($client.User, $client.Password, $client.Remember, $script:officeIdentity.username, $script:officeIdentity.password)
                & $client.Refresh
                $script:officeIdentity = $null
            }
            [OfficeCenmBridge]::Attach($client.Form, $parentHandle, $parentPid, $status, $command,
                [Func[bool]]{ $script:officeClient.State.Runs.Count -gt 0 })
        }
    } else { throw 'Unknown Office CENM module.' }
} catch {
    # Do not serialize exception details: native errors may contain sensitive values.
    [IO.File]::WriteAllText($env:VPCC_CENM_STATUS, '{"error":"Không mở được mô-đun CENM. Hãy đóng phiên cũ rồi thử lại."}', [Text.UTF8Encoding]::new($false))
    exit 1
} finally {
    if ($owned) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
