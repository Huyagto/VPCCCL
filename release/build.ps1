param([string]$EditionSlug,[string]$EditionTitle,[string]$EditionMessage)
$ErrorActionPreference = 'Stop'
$root = Split-Path $PSScriptRoot -Parent
$buildTemporary = Join-Path $PSScriptRoot '.build-temp'
$null = [IO.Directory]::CreateDirectory($buildTemporary)
$env:TEMP = $buildTemporary
$env:TMP = $buildTemporary
$version = [IO.File]::ReadAllText((Join-Path $root 'legacy/cenm/VERSION')).Trim()
if ($version -notmatch '^\d+\.\d+\.\d+$') { throw 'VERSION phai co dang major.minor.patch, vi du 1.1.0.' }
if($EditionSlug -and $EditionSlug -notmatch '^[A-Za-z0-9-]+$'){throw 'EditionSlug chi duoc chua chu, so va dau gach ngang.'}
$OutputName = 'CENMScan-v' + $version + $(if($EditionSlug){'-'+$EditionSlug}else{''}) + '.exe'
$compiler = Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath $compiler)) { throw 'Khong tim thay C# compiler cua .NET Framework.' }
$driver = Get-ChildItem -LiteralPath (Join-Path $root '.cenm-driver') -Filter chromedriver.exe -Recurse |
    Sort-Object @{Expression={[version]$_.Directory.Parent.Name};Descending=$true} | Select-Object -First 1
if (-not $driver) { throw 'Chua co ChromeDriver de dong goi.' }
$build = $driver.Directory.Parent.Name
$buildFile = Join-Path $PSScriptRoot 'driver-build.txt'
[IO.File]::WriteAllText($buildFile, $build)
$dist = Join-Path $root 'dist'
New-Item -ItemType Directory -Path $dist -Force | Out-Null
$output = Join-Path $dist $OutputName
$arguments = @('/nologo','/target:winexe','/platform:x64','/optimize+', '/codepage:65001', '/reference:System.Windows.Forms.dll',
    ('/win32manifest:' + (Join-Path $PSScriptRoot 'app.manifest')), ('/out:' + $output))
foreach ($file in @('cenm_scan_state.ps1','cenm_scan_queue_ui.ps1','click_login.ps1','cenm_webdriver.ps1','cenm_dates.ps1','cenm_batch.ps1','cenm_ui.ps1','cenm_client.ps1','cenm_client_rows.ps1','cenm_client_jobs.ps1','cenm_windows.ps1','CenmChromeWindows.cs','cenm_history.ps1','cenm_errors.ps1','cenm_runtime.ps1')) {
    $arguments += '/resource:' + (Join-Path (Join-Path $root 'legacy/cenm') $file) + ',' + $file
}
$arguments += '/resource:' + $driver.FullName + ',chromedriver.exe'
$arguments += '/resource:' + (Join-Path $root 'legacy/cenm/CenmHistoryReader.cs') + ',CenmHistoryReader.cs'
$arguments += '/resource:' + $buildFile + ',driver-build.txt'
$arguments += '/resource:' + (Join-Path $root 'legacy/cenm/VERSION') + ',VERSION'
$editionFile=$null
if($EditionSlug){
    if([string]::IsNullOrWhiteSpace($EditionTitle)){$EditionTitle=$EditionSlug}
    if([string]::IsNullOrWhiteSpace($EditionMessage)){$EditionMessage='Phiên bản đặc biệt.'}
    $editionFile=Join-Path $env:TEMP ('CENMScan-edition-'+[guid]::NewGuid().ToString('N')+'.txt')
    [IO.File]::WriteAllText($editionFile,($EditionTitle.Trim()+[Environment]::NewLine+$EditionMessage.Trim()+[Environment]::NewLine+$EditionSlug.Trim()),[Text.UTF8Encoding]::new($true))
    $arguments += '/resource:'+$editionFile+',EDITION.txt'
}
$arguments += Join-Path $PSScriptRoot 'Launcher.cs'
$versionSource = Join-Path $env:TEMP ('CENMScan-version-' + [guid]::NewGuid().ToString('N') + '.cs')
try {
    $assemblyVersion = $version + '.0'
    $informationalVersion=$version+$(if($EditionSlug){'-'+$EditionSlug}else{''})
    $versionCode = 'using System.Reflection;' + [Environment]::NewLine +
        '[assembly: AssemblyVersion("' + $assemblyVersion + '")]' + [Environment]::NewLine +
        '[assembly: AssemblyFileVersion("' + $assemblyVersion + '")]' + [Environment]::NewLine +
        '[assembly: AssemblyInformationalVersion("' + $informationalVersion + '")]'
    [IO.File]::WriteAllText($versionSource,$versionCode,[Text.UTF8Encoding]::new($true))
    $arguments += $versionSource
    & $compiler @arguments
    if ($LASTEXITCODE -ne 0) { throw 'Build EXE failed.' }
} finally {
    if (Test-Path -LiteralPath $versionSource) { Remove-Item -LiteralPath $versionSource -Force }
    if($editionFile -and (Test-Path -LiteralPath $editionFile)){Remove-Item -LiteralPath $editionFile -Force}
}
$hash = (Get-FileHash -LiteralPath $output -Algorithm SHA256).Hash
$hashName = $OutputName + '.SHA256.txt'
[IO.File]::WriteAllText((Join-Path $dist $hashName), $hash + '  ' + $OutputName + [Environment]::NewLine)
Write-Output "Built: $output"
