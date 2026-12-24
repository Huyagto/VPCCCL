# Window visibility for Chrome instances created by this application only.
if (-not ('CenmChromeWindows' -as [type])) {
    Add-Type -Path (Join-Path $PSScriptRoot 'CenmChromeWindows.cs')
}

function Set-CenmChromeVisible {
    param($Browser, [bool]$Visible, [switch]$Activate)
    if (-not $Browser -or -not $Browser.ProcessId) { return $false }
    try {
        return [CenmChromeWindows]::SetOwnedVisible([int]$Browser.ProcessId,[long]$Browser.StartedAt,$Visible,[bool]$Activate)
    } catch { return $false }
}
