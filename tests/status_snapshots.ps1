$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
. (Join-Path $root 'legacy/cenm/cenm_runtime.ps1')
$ast=[Management.Automation.Language.Parser]::ParseFile((Join-Path $root 'legacy/cenm/cenm_webdriver.ps1'),[ref]$null,[ref]$null)
foreach($name in @('ConvertTo-CenmEditionStatus','Set-CenmClientStatus')){
 $fn=$ast.Find({param($n)$n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
 . ([scriptblock]::Create($fn.Extent.Text))
}
$directory=Join-Path $PSScriptRoot ('results/status-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($directory)
$StatusPath=Join-Path $directory 'status.json'
$legacy='{"Message":"legacy","State":"running"}'
[IO.File]::WriteAllText($StatusPath,$legacy)
if((Read-CenmStatusSnapshot $StatusPath).Message -ne 'legacy'){throw 'Legacy status unreadable'}
$legacyLock=[IO.File]::Open($StatusPath,'Open','Read',[IO.FileShare]::Read)
$snapshotLock=$null
try{
 $script:CenmEditionSlug='';$script:CenmBoxProgress=@{'0'=@{Uploaded=24;Total=61}};$script:CenmBrowsers=@{};$script:CenmHistoryEntry=@{Record=@{Id='box63'}}
 Set-CenmClientStatus 'Thung 63: 24/61' 0
 $first=Get-ChildItem $directory -Filter '*.s*.json'|Select-Object -First 1
 $snapshotLock=[IO.File]::Open($first.FullName,'Open','Read',[IO.FileShare]::Read)
 foreach($uploaded in 25..61){$script:CenmBoxProgress['0'].Uploaded=$uploaded;Set-CenmClientStatus "Thung 63: $uploaded/61" 0}
 Set-CenmClientStatus 'Hoan tat' 0 completed
 $state=Read-CenmStatusSnapshot $StatusPath
 if($state.State -ne 'completed' -or $state.Uploads.'0'.Uploaded -ne 61 -or $state.HistoryId -ne 'box63'){throw 'Final progress lost'}
 if([IO.File]::ReadAllText($StatusPath) -ne $legacy){throw 'Locked legacy status was replaced'}
 [IO.File]::WriteAllText((Join-Path $directory ('status.json.s9999999999999999999-'+[guid]::NewGuid().ToString('N')+'.json')),'{partial')
 if((Read-CenmStatusSnapshot $StatusPath).State -ne 'completed'){throw 'Corrupt snapshot hid final progress'}
 if(@(Get-ChildItem $directory -Filter '*.tmp').Count){throw 'Unpublished temporary files remain'}
 'PASS: real status writer survives locked existing status and snapshot; 38 progress updates; final counts/history ID; legacy and corrupt fallback.'
}finally{if($snapshotLock){$snapshotLock.Dispose()};$legacyLock.Dispose()}
