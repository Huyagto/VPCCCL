param([int]$Year=2020)
$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$old=Get-Process -Name CENMAudit-v1.10.2 -ErrorAction Stop
Add-Type -Path (Join-Path $PSScriptRoot 'CenmAuditDeploymentWindows.cs')
function Find-Button([string]$Text){[CenmAuditDeploymentWindows]::Buttons($old.MainWindowHandle)|Where-Object Name -eq $Text|Select-Object -First 1}
$children=@(Get-CimInstance Win32_Process|Where-Object {$_.ParentProcessId -eq $old.Id -and $_.Name -eq 'powershell.exe'})
$workers=@($children|ForEach-Object {Get-Process -Id $_.ProcessId -ErrorAction Stop})
$stop=Find-Button 'Dừng'
if($stop -and $stop.Enabled){
 $mutex=[Threading.Mutex]::new($false,'Local\CENMAudit-Viettel-Token');$owned=$false;$deadline=[datetime]::UtcNow.AddMinutes(2)
 try{
  while(-not $owned -and [datetime]::UtcNow -lt $deadline){try{$owned=$mutex.WaitOne(200)}catch [Threading.AbandonedMutexException]{$owned=$true}}
  if(-not $owned){throw 'Safe dossier boundary unavailable; current run unchanged'}
  [CenmAuditDeploymentWindows]::ClickButton($old.MainWindowHandle,$stop.Handle,'Dừng')
 }finally{if($owned){$mutex.ReleaseMutex()};$mutex.Dispose()}
 foreach($worker in $workers){if(-not $worker.WaitForExit(120000)){throw 'Worker is still saving; new run not started'}}
}
$deadline=[datetime]::UtcNow.AddSeconds(90)
do{$start=Find-Button 'Bắt đầu ký';if($start -and $start.Enabled){break};Start-Sleep -Milliseconds 250}while([datetime]::UtcNow -lt $deadline)
if(-not $start -or -not $start.Enabled){throw 'Dashboard has not finished saving; year unchanged'}
if(-not $old.CloseMainWindow() -or -not $old.WaitForExit(30000)){throw 'Idle dashboard did not close; no second app started'}
$preferences=Join-Path $root 'CENMAudit/preferences'
$settings=Join-Path $preferences ('settings-'+[datetime]::UtcNow.ToString('yyyyMMddHHmmssfffffff')+'-'+[guid]::NewGuid().ToString('N')+'.json')
@{FirstYear=$Year;LastYear=$Year;Sections=12;SignOnly=$true;Resume=$true;MultiBrowser=$false}|ConvertTo-Json|Set-Content -LiteralPath $settings -Encoding UTF8
$new=Start-Process (Join-Path $root 'dist/CENMAudit-v1.10.2.exe') -ArgumentList '--continue-saved-run' -PassThru
@{DashboardPid=$new.Id;Year=$Year;Resume=$true;MultiBrowser=$false}|ConvertTo-Json