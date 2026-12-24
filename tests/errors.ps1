$ErrorActionPreference='Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'legacy/cenm/cenm_errors.ps1')
function Assert($Condition,$Message){if(-not $Condition){throw $Message}}
$info=New-CenmErrorInfo -Message 'Chưa khai báo kết nối' -BoxName '137' -Dossier '007414' -File '0014-007414-2023-VB.pdf' -Stage 'UPLOAD' -LogPath 'C:\CENMScan\logs\run.jsonl' -TechnicalDetail 'Original stack trace'
Assert ($info.Title -eq 'Kết nối CENM bị gián đoạn') 'Vietnamese connection error was not categorized'
$text=Format-CenmErrorInfo $info
foreach($expected in @('Chưa khai báo kết nối','137','007414','0014-007414-2023-VB.pdf','UPLOAD','run.jsonl','Original stack trace','Cách xử lý:')){Assert ($text.Contains($expected)) ('Error lost context: '+$expected)}
Assert ((New-CenmErrorInfo -Message 'Không tìm thấy THUNG 137 trong Y:\').Title -eq 'Không truy cập được thư mục thùng') 'Folder error was not categorized'
Assert ((New-CenmErrorInfo -Message 'Không tìm thấy nút Đăng nhập').Title -eq 'Đăng nhập chưa hoàn tất') 'Login error was not categorized'
Assert ((New-CenmErrorInfo -Message 'Tên PDF không khớp Số CC').Title -eq 'Cần kiểm tra PDF hoặc hồ sơ') 'PDF mismatch was not categorized'
Assert ((New-CenmErrorInfo -Message '').Message.Length -gt 0) 'Empty error did not have a fallback'
$long=('Thông báo rất dài. '*500)
Assert ((New-CenmErrorInfo -Message $long).Message -eq $long) 'Long error was truncated'
'PASS: Vietnamese error categories, original messages, dossier/file/stage/log details, long messages, empty-error fallback.'

# Exercise the client error callback without opening any window.
$tokens=$null;$parseErrors=$null
$clientPath=Join-Path (Split-Path $PSScriptRoot -Parent) 'legacy/cenm/cenm_client.ps1'
$ast=[Management.Automation.Language.Parser]::ParseFile($clientPath,[ref]$tokens,[ref]$parseErrors)
$assignment=$ast.Find({param($node) $node -is [Management.Automation.Language.AssignmentStatementAst] -and $node.Left.Extent.Text -eq '$showErrorInfo'},$true)
$callback=$assignment.Right.Find({param($node) $node -is [Management.Automation.Language.ScriptBlockExpressionAst]},$true).ScriptBlock.GetScriptBlock()
$state=@{ErrorInfo=$null;ErrorKey=$null}
$timer=$null
$form=[pscustomobject]@{IsDisposed=$false}
$script:popupCount=0
function Show-CenmErrorDialog {param($Owner,$Info,[switch]$Simple) if(-not $Simple){throw 'Client did not request simple notice'}; $script:popupCount++}
$info=New-CenmErrorInfo -Message 'Repeated worker error' -BoxName '137'
& $callback $info
& $callback $info
Assert ($script:popupCount -eq 1) 'Same worker error repeatedly opened a popup'
$state.ErrorKey=$null
& $callback $info
Assert ($script:popupCount -eq 2) 'New run could not show the same error'
'PASS: simplified client error popup and duplicate suppression.'
