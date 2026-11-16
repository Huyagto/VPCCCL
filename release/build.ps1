$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $compiler)) { throw 'Khong tim thay C# compiler cua .NET Framework.' }
$driver = Get-ChildItem -LiteralPath (Join-Path $root '.cenm-driver') -Filter chromedriver.exe -Recurse |
    Sort-Object LastWriteTime -Descending | Select-Object -First 1
if (-not $driver) { throw 'Chua co ChromeDriver de dong goi.' }
$build = $driver.Directory.Parent.Name
$buildFile = Join-Path $PSScriptRoot 'driver-build.txt'
[IO.File]::WriteAllText($buildFile, $build)
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Path $dist -Force | Out-Null
$output = Join-Path $dist 'CENMScan.exe'
$arguments = @('/nologo','/target:winexe','/platform:x64','/optimize+', '/codepage:65001', '/reference:System.Windows.Forms.dll',
    ('/win32manifest:' + (Join-Path $PSScriptRoot 'app.manifest')), ('/out:' + $output))
foreach ($file in @('click_login.ps1','cenm_webdriver.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_ui.ps1','cenm_runtime.ps1')) {
    $arguments += '/resource:' + (Join-Path $root $file) + ',' + $file
}
$arguments += '/resource:' + $driver.FullName + ',chromedriver.exe'
$arguments += '/resource:' + $buildFile + ',driver-build.txt'
$arguments += Join-Path $PSScriptRoot 'Launcher.cs'
& $compiler @arguments
if ($LASTEXITCODE -ne 0) { throw 'Build EXE failed.' }
$hash = (Get-FileHash -LiteralPath $output -Algorithm SHA256).Hash
[IO.File]::WriteAllText((Join-Path $dist 'SHA256.txt'), $hash + '  CENMScan.exe' + [Environment]::NewLine)
Write-Output "Built: $output"
