$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$assembly=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.10.3.exe'))
$flags=[Reflection.BindingFlags]'Static,Public,NonPublic'
$type=$assembly.GetType('BrowserPlan');$laneType=$assembly.GetType('BrowserLane')
$listType=[Collections.Generic.List``1].MakeGenericType($laneType)
function New-Lane($Id,$Browser,$Year,$First=1,$Last=12,$Role='Ký TC',$Follow=''){$l=[Activator]::CreateInstance($laneType);foreach($pair in @{Id=$Id;Browser=$Browser;FromYear=$Year;ToYear=$Year;FirstMonth=$First;LastMonth=$Last;Role=$Role;Follow=$Follow}.GetEnumerator()){$laneType.GetField($pair.Key).SetValue($l,$pair.Value)};$l}
function List-Lanes($Items){$list=[Activator]::CreateInstance($listType);foreach($item in $Items){$list.Add($item)};return ,$list}
function Validate($Rows){$argsList=[object[]]::new(1);$argsList[0]=$Rows;$type.GetMethod('Validate',$flags).Invoke($null,$argsList)}
function Reject($Rows,$Name){$rejected=$false;try{Validate $Rows}catch{$rejected=$true};if(-not $rejected){throw ('Invalid configuration accepted: '+$Name)}}
$lanes=List-Lanes @((New-Lane a Chrome 2024),(New-Lane b Brave 2023),(New-Lane c Edge 2022));Validate $lanes
$repeat=List-Lanes @((New-Lane a Brave 2023 1 6),(New-Lane b Brave 2023 7 12));Validate $repeat
Reject (List-Lanes @((New-Lane a Chrome 2024),(New-Lane b Edge 2024))) overlap
Reject (List-Lanes @((New-Lane a Chrome 2024),(New-Lane a Brave 2023))) identity
Reject (List-Lanes @((New-Lane a Safari 2024))) browser
Reject (List-Lanes @((New-Lane a Chrome 2024),(New-Lane r Edge 2024 1 12 'Đọc trước' missing))) reader-target
$mixed=List-Lanes @((New-Lane a Chrome 2024),(New-Lane r Edge 2024 1 12 'Đọc trước' a));Validate $mixed
. (Join-Path $root 'legacy/cenm/cenm_multibrowser.ps1')
$accountKey='fixture-account';$owner=Get-Process -Id $PID
$test=Join-Path $PSScriptRoot ('results/browser-plan-'+[guid]::NewGuid().ToString('N'));$null=[IO.Directory]::CreateDirectory($test)
$env:CENM_MULTI_BROWSER_RUN=Join-Path $test 'run.json';$env:CENM_MULTI_BROWSER_KIND='Brave';$env:CENM_MULTI_LANE_ID='b';$env:CENM_MULTI_PRIMARY='0';$env:CENM_PARALLEL_SIGNING='1'
$assignments=@(@{Index=0;LaneId='a';Browser='Brave';FirstYear=2023;LastYear=2023;FirstMonth=1;LastMonth=1;ReportPath='one.csv'},@{Index=1;LaneId='b';Browser='Brave';FirstYear=2023;LastYear=2023;FirstMonth=2;LastMonth=2;ReportPath='two.csv'})
$manifest=@{Version=2;Account=$accountKey;OwnerPid=$PID;OwnerTicks=$owner.StartTime.ToUniversalTime().Ticks;PrimaryLane='a';Lanes=@(@{Id='a';Browser='Brave';Role='Ký TC'},@{Id='b';Browser='Brave';Role='Ký TC'});Assignments=$assignments}
$manifest|ConvertTo-Json -Depth 8|Set-Content $env:CENM_MULTI_BROWSER_RUN -Encoding UTF8
$Audit=@{QueueParts=@($assignments[1].Clone())};$null=Get-CenmMultiRun
$Audit.QueueParts[0].FirstMonth=1;$rejected=$false;try{$null=Get-CenmMultiRun}catch{$rejected=$true};if(-not $rejected){throw 'A second instance of the same browser escaped lane ownership'}
. (Join-Path $root 'legacy/cenm/cenm_prefetch.ps1')
$slots=@(0..119|ForEach-Object {Get-CenmReaderLaneNumber -Id ('2024121200000000000000000'+$_.ToString('D3')) -Count 12}|Sort-Object -Unique)
if($slots.Count -ne 12){throw 'Reader distribution does not reach every configured instance'}
'PASS: independent years; repeated browser instances; overlap/identity/browser checks; reader target; version-2 lane ownership; 12-reader distribution.'
