$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$version = [IO.File]::ReadAllText((Join-Path $root 'VERSION')).Trim()
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'VERSION phai co dang major.minor.patch, vi du 1.1.0.' }
$OutputName = 'CENMScan-v' + $version + '.exe'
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
$output = Join-Path $dist $OutputName
$arguments = @('/nologo','/target:winexe','/platform:x64','/optimize+', '/codepage:65001', '/reference:System.Windows.Forms.dll',
    ('/win32manifest:' + (Join-Path $PSScriptRoot 'app.manifest')), ('/out:' + $output))
foreach ($file in @('click_login.ps1','cenm_webdriver.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_ui.ps1','cenm_client.ps1','cenm_windows.ps1','cenm_history.ps1','cenm_errors.ps1','cenm_runtime.ps1')) {
    $arguments += '/resource:' + (Join-Path $root $file) + ',' + $file
}
$arguments += '/resource:' + $driver.FullName + ',chromedriver.exe'
$arguments += '/resource:' + $buildFile + ',driver-build.txt'
$arguments += '/resource:' + (Join-Path $root 'VERSION') + ',VERSION'
$arguments += Join-Path $PSScriptRoot 'Launcher.cs'
$versionSource = Join-Path $env:TEMP ('CENMScan-version-' + [guid]::NewGuid().ToString('N') + '.cs')
try {
    $assemblyVersion = $version + '.0'
    $versionCode = 'using System.Reflection;' + [Environment]::NewLine +
        '[assembly: AssemblyVersion("' + $assemblyVersion + '")]' + [Environment]::NewLine +
        '[assembly: AssemblyFileVersion("' + $assemblyVersion + '")]' + [Environment]::NewLine +
        '[assembly: AssemblyInformationalVersion("' + $version + '")]'
    [IO.File]::WriteAllText($versionSource,$versionCode,[Text.UTF8Encoding]::new($true))
    $arguments += $versionSource
    & $compiler @arguments
    if ($LASTEXITCODE -ne 0) { throw 'Build EXE failed.' }
} finally { if (Test-Path -LiteralPath $versionSource) { Remove-Item -LiteralPath $versionSource -Force } }
$hash = (Get-FileHash -LiteralPath $output -Algorithm SHA256).Hash
$hashName = $OutputName + '.SHA256.txt'
[IO.File]::WriteAllText((Join-Path $dist $hashName), $hash + '  ' + $OutputName + [Environment]::NewLine)
Write-Output "Built: $output"
