$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$blocks=@(foreach($dir in Get-ChildItem (Join-Path $root 'tests/results') -Directory -Filter 'standalone-comparison-*'){foreach($browserDir in Get-ChildItem $dir.FullName -Directory){$file=Join-Path $browserDir.FullName 'summary.json';if(Test-Path $file){$row=Get-Content $file -Raw -Encoding UTF8|ConvertFrom-Json;$row|Add-Member EvidenceDirectory $browserDir.FullName -PassThru}}})
function Median($Values){$values=@($Values|Sort-Object);if(-not $values.Count){return 0};$i=[int][math]::Floor($values.Count/2);if($values.Count%2){return [double]$values[$i]};return ([double]$values[$i-1]+[double]$values[$i])/2}
$comparison=@($blocks|Where-Object Round -in @(1,2,11))
$accepted=@($comparison|Where-Object {$_.Reason -eq 'target' -and $_.ConfirmedNewFiles -ge 5 -and $_.Faults -eq 0})
$rows=@(foreach($group in $accepted|Group-Object Browser){
 $phases=@($group.Group|ForEach-Object {$_.Phases})
 $reads=@();foreach($block in $group.Group){$ids=@($block.Phases.RowId);$reads+=@(Get-Content (Join-Path $block.EvidenceDirectory worker.jsonl) -Encoding UTF8|ForEach-Object {try{$_|ConvertFrom-Json}catch{}}|Where-Object {$_.Event -eq 'AUDIT_READ_PHASES' -and $_.Data.RowId -in $ids}|ForEach-Object {$_.Data})}
 $seconds=($group.Group.SigningSeconds|Measure-Object -Sum).Sum;$signed=($group.Group.ConfirmedNewFiles|Measure-Object -Sum).Sum
 [pscustomobject]@{Browser=$group.Name;Blocks=$group.Count;ConfirmedNewFiles=$signed;SigningSeconds=[math]::Round($seconds,1);FilesPerMinute=[math]::Round(60*$signed/$seconds,2);RoundRates=@($group.Group.FilesPerMinute);MeanPrivateMB=[math]::Round(($group.Group.MeanPrivateMB|Measure-Object -Average).Average,1);PeakPrivateMB=($group.Group.PeakPrivateMB|Measure-Object -Maximum).Maximum;MedianSignMs=Median $phases.TotalMs;MedianTokenWaitMs=Median $phases.WaitForTcMs;MedianReloadMs=Median $phases.ReloadVerifyMs;MedianReadSelectMs=Median $reads.SelectMs;MedianPrepareMs=Median $phases.PrepareMs;Evidence=@($group.Group.EvidenceDirectory)}
})
$result=@{GeneratedUtc=[datetime]::UtcNow.ToString('o');Method='Sequential standalone logins, same saved 2020 remaining queue, first order Chrome/Brave/Edge/Firefox/Opera and reversed second order; failed Firefox setup retained separately and retested; fresh TC reload verification; startup excluded from signing rate; adjacent files, not identical payloads.';Rows=$rows;FailedBlocks=@($comparison|Where-Object Reason -ne target|Select-Object Browser,Round,Reason,ConfirmedNewFiles,Faults,EvidenceDirectory)}
$result|ConvertTo-Json -Depth 8|Set-Content (Join-Path $root 'tests/results/standalone-browser-comparison-20261213.json') -Encoding UTF8
$rows|Select-Object Browser,Blocks,ConfirmedNewFiles,FilesPerMinute,MeanPrivateMB,MedianSignMs,MedianTokenWaitMs,MedianReadSelectMs|Format-Table -AutoSize
