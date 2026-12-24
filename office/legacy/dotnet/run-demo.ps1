param([switch]$CheckOnly)
$ErrorActionPreference = 'Stop'
if ([Threading.Thread]::CurrentThread.ApartmentState -ne 'STA') { throw 'Run with powershell -STA -NoProfile -ExecutionPolicy Bypass -File office\run-demo.ps1' }
$root = (Get-Item -LiteralPath $PSScriptRoot).Parent.Parent.Parent.FullName
$pdf = Join-Path $PSScriptRoot 'lib\package\lib\net20\PdfSharp.dll'
if (-not (Test-Path -LiteralPath $pdf)) { throw 'Missing PDFsharp dependency.' }
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$null = [Reflection.Assembly]::LoadFrom($pdf)
if (-not ('VPCCOffice.Program' -as [type])) {
    Add-Type -TypeDefinition ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'OfficeApp.cs'))) -ReferencedAssemblies @(
        'System.dll', 'System.Core.dll', 'System.Xml.dll', 'System.Security.dll',
        'System.Windows.Forms.dll', 'System.Drawing.dll', $pdf
    )
}
if ($CheckOnly) {
    Write-Output 'PASS: demo source compiled and dependencies loaded; no EXE exported.'
    return
}
$data = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'VPCCOffice-Demo'
Write-Output ('Demo data: ' + $data)
[VPCCOffice.Program]::Run($root, $data)
