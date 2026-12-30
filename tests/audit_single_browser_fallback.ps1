$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$assembly=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.10.14.exe'))
$type=$assembly.GetType('AuditLauncher',$true)
$instance=[Runtime.Serialization.FormatterServices]::GetUninitializedObject($type)
$method=$type.GetMethod('RunMultiBrowserQueue',[Reflection.BindingFlags]'Instance,NonPublic')
$blocked=$false
try{$null=$method.Invoke($instance,@(2022,2024,'not-created.csv','fixture','fixture','fixture','fixture'))}catch {$blocked=$_.Exception.GetBaseException() -is [NotSupportedException]}
if(-not $blocked){throw 'Concurrent session path is still available'}
$worker=$type.GetMethod('RunWorker',[Reflection.BindingFlags]'Instance,NonPublic')
$helper=$assembly.GetType('AheadReaders',$true)
$constructors=@($helper.GetConstructors([Reflection.BindingFlags]'Instance,NonPublic,Public'))
$bytes=$worker.GetMethodBody().GetILAsByteArray()
foreach($ctor in $constructors){$token=[BitConverter]::GetBytes($ctor.MetadataToken);for($i=0;$i -lt $bytes.Length-4;$i++){if($bytes[$i] -eq 0x73 -and $bytes[$i+1] -eq $token[0] -and $bytes[$i+2] -eq $token[1] -and $bytes[$i+3] -eq $token[2] -and $bytes[$i+4] -eq $token[3]){throw 'Worker still starts a shared-session reader'}}}
'PASS: released binary refuses concurrent queue and worker contains no reader construction.'
Add-Type -AssemblyName System.Windows.Forms
$fixture=Join-Path $PSScriptRoot ('results/single-fallback-settings-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory((Join-Path $fixture 'preferences'))
'{"FirstYear":2022,"LastYear":2024,"Sections":12,"Resume":true,"MultiBrowser":true}'|Set-Content (Join-Path $fixture 'preferences/settings-legacy.json') -Encoding UTF8
$flags=[Reflection.BindingFlags]'Instance,NonPublic,Public'
$storeType=$assembly.GetType('AuditHistoryStore',$true);$store=[Runtime.Serialization.FormatterServices]::GetUninitializedObject($storeType);$storeType.GetField('<Root>k__BackingField',$flags).SetValue($store,[string]$fixture);$type.GetField('historyStore',$flags).SetValue($instance,$store)
foreach($name in @('fromYear','toYear','sessionCount')){$control=[Windows.Forms.NumericUpDown]::new();$control.Minimum=1;$control.Maximum=9999;$type.GetField($name,$flags).SetValue($instance,$control)}
$type.GetField('sign',$flags).SetValue($instance,[Windows.Forms.RadioButton]::new())
$type.GetField('resumeProgress',$flags).SetValue($instance,[Windows.Forms.CheckBox]::new())
$type.GetField('multiBrowser',$flags).SetValue($instance,[Windows.Forms.CheckBox]::new())
$type.GetField('dateRange',$flags).SetValue($instance,[Windows.Forms.CheckBox]::new())
$type.GetField('fromDate',$flags).SetValue($instance,[Windows.Forms.DateTimePicker]::new())
$type.GetField('toDate',$flags).SetValue($instance,[Windows.Forms.DateTimePicker]::new())
$choice=[Windows.Forms.ComboBox]::new();$choice.Items.AddRange([object[]]@('Chrome','Brave','Edge','Firefox','Opera'));$type.GetField('singleBrowser',$flags).SetValue($instance,$choice)
$null=$type.GetMethod('LoadRunSettings',$flags).Invoke($instance,@())
if($type.GetField('multiBrowser',$flags).GetValue($instance).Checked){throw 'Legacy settings re-enabled shared sessions'}
if($type.GetField('fromYear',$flags).GetValue($instance).Value -ne 2022 -or $type.GetField('toYear',$flags).GetValue($instance).Value -ne 2024 -or -not $type.GetField('resumeProgress',$flags).GetValue($instance).Checked){throw 'Fallback lost date scope or resume setting'}
'PASS: legacy MultiBrowser=true is ignored while year scope and resume setting are retained.'
if($type.GetField('fromDate',$flags).GetValue($instance).Value.Date -ne [datetime]::new(2022,1,1) -or $type.GetField('toDate',$flags).GetValue($instance).Value.Date -ne [datetime]::new(2024,12,31) -or -not $type.GetField('dateRange',$flags).GetValue($instance).Checked){throw 'Legacy year preferences did not map to inclusive full-date boundaries'}
'{"FirstYear":2020,"LastYear":2020,"Sections":12,"Resume":true,"MultiBrowser":true,"Browser":"Brave"}'|Set-Content (Join-Path $fixture 'preferences/settings-z-choice.json') -Encoding UTF8
$null=$type.GetMethod('LoadRunSettings',$flags).Invoke($instance,@())
if($type.GetField('multiBrowser',$flags).GetValue($instance).Checked -or $type.GetField('standaloneBrowser',$flags).GetValue($instance) -ne 'Brave' -or $type.GetField('fromYear',$flags).GetValue($instance).Value -ne 2020){throw 'Standalone browser choice lost or parallel mode enabled'}
'{"FirstYear":2020,"LastYear":2020,"Sections":12,"Resume":true,"MultiBrowser":true,"Browser":"Unknown"}'|Set-Content (Join-Path $fixture 'preferences/settings-zz-invalid.json') -Encoding UTF8
$null=$type.GetMethod('LoadRunSettings',$flags).Invoke($instance,@())
if($type.GetField('standaloneBrowser',$flags).GetValue($instance) -ne 'Chrome'){throw 'Unknown saved browser did not fall back to Chrome'}
'PASS: standalone Brave choice and 2020 scope load without enabling parallel sessions; unknown browser falls back to Chrome.'
'{"FirstYear":2024,"LastYear":2024,"Sections":12,"Resume":true,"SingleDay":true,"ExactDate":"2024-02-29"}'|Set-Content (Join-Path $fixture 'preferences/settings-zzz-single-day.json') -Encoding UTF8
$null=$type.GetMethod('LoadRunSettings',$flags).Invoke($instance,@())
if($type.GetField('dateRange',$flags).GetValue($instance).Checked -or $type.GetField('fromDate',$flags).GetValue($instance).Value.Date -ne [datetime]::new(2024,2,29) -or $type.GetField('toDate',$flags).GetValue($instance).Value.Date -ne [datetime]::new(2024,2,29)){throw 'Old single-day preferences widened into a year range'}
'PASS: legacy single-day settings keep exactly one date.'
