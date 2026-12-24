$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$assembly=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.8.2.exe'))
$directory=Join-Path $PSScriptRoot ('results/parallel-encoding-'+[guid]::NewGuid().ToString('N'))
$null=[IO.Directory]::CreateDirectory($directory)
foreach($name in @('CENMReader.ps1','cenm_audit.ps1')){
 $source=$assembly.GetManifestResourceStream($name);$target=[IO.File]::Create((Join-Path $directory $name))
 try{$source.CopyTo($target)}finally{$source.Dispose();$target.Dispose()}
}
$worker=[IO.File]::ReadAllText((Join-Path $directory 'CENMReader.ps1'))
$prelude=$worker.Substring(0,$worker.IndexOf('$workspace='))
$probe=$prelude+@'

. (Join-Path $PSScriptRoot 'cenm_audit.ps1')
$text=ConvertFrom-Json '"\u0110ang ch\u1edd l\u01b0\u1ee3t m\u1edf Chrome\u2026"'
Write-CenmAuditProgress STATUS $text
[Console]::Error.WriteLine($text)
Write-CenmAuditProgress METER '5|10|109|8|90|2|9'
'@
$probePath=Join-Path $directory 'probe.ps1'
[IO.File]::WriteAllText($probePath,$probe,[Text.UTF8Encoding]::new($true))
$info=[Diagnostics.ProcessStartInfo]::new()
$info.FileName=Join-Path $PSHOME 'powershell.exe'
$info.Arguments='-NoProfile -STA -ExecutionPolicy Bypass -File "'+$probePath+'" -SourceDriverPort 1 -Lane 1'
$info.UseShellExecute=$false;$info.CreateNoWindow=$true
$info.RedirectStandardOutput=$true;$info.RedirectStandardError=$true
$info.StandardOutputEncoding=[Text.Encoding]::UTF8;$info.StandardErrorEncoding=[Text.Encoding]::UTF8
$process=[Diagnostics.Process]::Start($info)
try{
 $stdout=$process.StandardOutput.ReadToEnd();$stderr=$process.StandardError.ReadToEnd();$process.WaitForExit()
 if($process.ExitCode -ne 0){throw 'Encoding child process failed'}
 $expected=ConvertFrom-Json '"\u0110ang ch\u1edd l\u01b0\u1ee3t m\u1edf Chrome\u2026"'
 if(-not $stdout.Contains('CENMAUDIT|STATUS|'+$expected)){throw 'Vietnamese stdout did not round trip through the packaged worker'}
 if($stderr.Trim() -cne $expected){throw 'Vietnamese stderr did not round trip'}
 if(-not $stdout.Contains('CENMAUDIT|METER|5|10|109|8|90|2|9')){throw 'Meter protocol was damaged'}
 'PASS: packaged PowerShell prelude and Audit logger preserve exact Vietnamese on redirected stdout/stderr; meter protocol intact.'
}finally{$process.Dispose()}
