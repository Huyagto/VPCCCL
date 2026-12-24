if (-not ('CenmRowButtonCell' -as [type])) {
    Add-Type -ReferencedAssemblies System.Windows.Forms,System.Drawing -TypeDefinition @'
using System;
using System.Drawing;
using System.Windows.Forms;
using System.Windows.Forms.VisualStyles;
public sealed class CenmRowButtonCell : DataGridViewButtonCell {
    public bool Enabled { get; set; }
    public override object Clone() { var cell = (CenmRowButtonCell)base.Clone(); cell.Enabled = Enabled; return cell; }
    protected override void Paint(Graphics graphics, Rectangle clip, Rectangle bounds, int rowIndex,
        DataGridViewElementStates state, object value, object formatted, string error,
        DataGridViewCellStyle style, DataGridViewAdvancedBorderStyle border, DataGridViewPaintParts parts) {
        if (Enabled) { base.Paint(graphics, clip, bounds, rowIndex, state, value, formatted, error, style, border, parts); return; }
        base.Paint(graphics, clip, bounds, rowIndex, state, value, formatted, error, style, border, parts & ~(DataGridViewPaintParts.ContentForeground | DataGridViewPaintParts.ContentBackground));
        if ((parts & DataGridViewPaintParts.ContentForeground) == 0) return;
        bounds.Inflate(-4, -6);
        ButtonRenderer.DrawButton(graphics, bounds, PushButtonState.Disabled);
        TextRenderer.DrawText(graphics, Convert.ToString(formatted), style.Font, bounds, SystemColors.GrayText,
            TextFormatFlags.HorizontalCenter | TextFormatFlags.VerticalCenter | TextFormatFlags.EndEllipsis);
    }
}
'@
}

function Test-CenmClientRowReady {
    param($Row,[string]$UserName,[string]$Password)
    return ($null -ne $Row.Tag -and $Row.Cells['Uploaded'].Tag -gt 0 -and
        [string]$Row.Cells['Status'].Value -in @('Sẵn sàng','Lỗi','Đã hủy') -and
        -not [string]::IsNullOrWhiteSpace($UserName) -and -not [string]::IsNullOrEmpty($Password))
}

function Show-CenmBoxChecklist {
    param($Owner,[string]$FolderRoot,[scriptblock]$OnReady,[switch]$ReturnPaths)
    $folders=@(Get-CenmBoxDirectories -Root $FolderRoot | Sort-Object FullName)
    if($folders.Count -eq 0){throw 'Không tìm thấy thư mục THÙNG trong thư mục đã chọn.'}
    $dialog=New-Object Windows.Forms.Form
    $dialog.Text='Tích chọn các thư mục THÙNG';$dialog.Size=New-Object Drawing.Size(780,560)
    $dialog.MinimumSize=New-Object Drawing.Size(580,400);$dialog.StartPosition='CenterParent'
    $dialog.Font=New-Object Drawing.Font('Segoe UI',10)
    $layout=New-Object Windows.Forms.TableLayoutPanel
    $layout.Dock='Fill';$layout.Padding=New-Object Windows.Forms.Padding(12);$layout.ColumnCount=1;$layout.RowCount=3
    $null=$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',55)))
    $null=$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Percent',100)))
    $null=$layout.RowStyles.Add((New-Object Windows.Forms.RowStyle('Absolute',48)))
    $label=New-Object Windows.Forms.Label
    $label.Text="Tích vào thư mục muốn thêm (tối đa 200 thùng):`r`n$FolderRoot";$label.Dock='Fill';$label.AutoEllipsis=$true
    $list=New-Object Windows.Forms.CheckedListBox
    $list.Dock='Fill';$list.CheckOnClick=$true;$list.HorizontalScrollbar=$true;$list.IntegralHeight=$false
    $prefix=$FolderRoot.TrimEnd('\','/')+'\'
    foreach($folder in $folders){
        $display=if($folder.FullName.StartsWith($prefix,[StringComparison]::OrdinalIgnoreCase)){$folder.FullName.Substring($prefix.Length)}else{$folder.FullName}
        $null=$list.Items.Add($display)
    }
    $buttons=New-Object Windows.Forms.FlowLayoutPanel;$buttons.Dock='Fill'
    $all=New-Object Windows.Forms.Button;$all.Text='Chọn tất cả';$all.AutoSize=$true
    $none=New-Object Windows.Forms.Button;$none.Text='Bỏ chọn';$none.AutoSize=$true
    $ok=New-Object Windows.Forms.Button;$ok.Text='Thêm thùng';$ok.AutoSize=$true;$ok.Enabled=$false
    $cancel=New-Object Windows.Forms.Button;$cancel.Text='Hủy';$cancel.AutoSize=$true;$cancel.DialogResult='Cancel'
    $list.Add_ItemCheck({param($sender,$e)
        $count=$list.CheckedItems.Count
        if($e.NewValue -eq [Windows.Forms.CheckState]::Checked){$count++}else{$count--}
        $ok.Enabled=$count -gt 0 -and $count -le 200
        $ok.Text="Thêm thùng ($count)"
    })
    $all.Add_Click({for($i=0;$i -lt $list.Items.Count;$i++){$list.SetItemChecked($i,$true)}})
    $none.Add_Click({for($i=0;$i -lt $list.Items.Count;$i++){$list.SetItemChecked($i,$false)}})
    $ok.Add_Click({$dialog.DialogResult='OK';$dialog.Close()})
    $buttons.Controls.AddRange(@($all,$none,$ok,$cancel))
    $layout.Controls.Add($label,0,0);$layout.Controls.Add($list,0,1);$layout.Controls.Add($buttons,0,2)
    $dialog.Controls.Add($layout);$dialog.AcceptButton=$ok;$dialog.CancelButton=$cancel
    if($OnReady){$dialog.Add_Shown({& $OnReady $dialog $list $ok $all $none})}
    try{
        if($dialog.ShowDialog($Owner) -ne 'OK'){return ''}
        if($ReturnPaths){foreach($index in $list.CheckedIndices){$folders[$index].FullName};return}
        $numbers=foreach($index in $list.CheckedIndices){
            $plain=$folders[$index].Name.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}',''
            if($plain -match '^THUNG\s+(\d+)'){$Matches[1]}
        }
        return ($numbers -join ',')
    }finally{$dialog.Dispose()}
}

function ConvertFrom-CenmBoxSelection {
    param([Parameter(Mandatory)][string]$Text,[int]$Maximum=200)
    if([string]::IsNullOrWhiteSpace($Text)){throw 'Chưa nhập số thùng.'}
    $plain=(($Text.Normalize([Text.NormalizationForm]::FormD) -replace '\p{Mn}','') -replace '[đĐ]','d')
    $plain=$plain -replace '(?i)\bTHUNG\s*',''
    $plain=$plain -replace '\s*-\s*','-'
    $tokens=@($plain -split '[,;\s]+'|Where-Object{$_})
    $numbers=[Collections.Generic.List[string]]::new()
    $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach($token in $tokens){
        $first=0;$last=0
        if($token -match '^\d+$'){
            if(-not [int]::TryParse($token,[ref]$first)){throw "Số thùng quá lớn: $token"}
            $last=$first
        }elseif($token -match '^(\d+)-(\d+)$'){
            if(-not [int]::TryParse($Matches[1],[ref]$first) -or -not [int]::TryParse($Matches[2],[ref]$last)){throw "Khoảng thùng không hợp lệ: $token"}
            if($last -lt $first){throw "Khoảng thùng bị đảo ngược: $token"}
        }else{throw "Không hiểu số thùng '$token'. Ví dụ đúng: 37, 40, 42-45"}
        if(($last-$first+1) -gt $Maximum){throw "Khoảng $token vượt quá giới hạn $Maximum thùng."}
        for($number=$first;$number -le $last;$number++){
            $value=[string]$number
            if($seen.Add($value)){$numbers.Add($value)}
            if($numbers.Count -gt $Maximum){throw "Chỉ được chọn tối đa $Maximum thùng mỗi lần."}
        }
    }
    if($numbers.Count -eq 0){throw 'Chưa nhập số thùng.'}
    return $numbers.ToArray()
}

function Update-CenmStartCells {
    param($Grid,[string]$UserName,[string]$Password,[bool]$SessionBusy=$false)
    foreach($row in $Grid.Rows){
        $cell=$row.Cells['Start']
        $rowReady=Test-CenmClientRowReady $row $UserName $Password
        # Ready rows may be added to the queue while another row owns the only
        # CENM session. Dispatch still starts exactly one worker at a time.
        $cell.Enabled=$rowReady
        $cell.Value=switch([string]$row.Cells['Status'].Value){
            'Đang xử lý' {'Đang xử lý'}
            'Đang hoàn tất' {'Đang hoàn tất'}
            'Đang chờ' {'Đang chờ'}
            'Đang hủy' {'Đang hủy'}
            'Đã hủy' {'Đã hủy / Chạy lại'}
            'Đã hủy (chưa xác nhận)' {'Chưa xác nhận'}
            'Hoàn thành' {'Hoàn thành'}
            'Hoàn tất' {'Hoàn thành'}
            'Lỗi' {'Lỗi / Thử lại'}
            default {if($SessionBusy -and $rowReady){'Xếp hàng'}else{'Bắt đầu'}}
        }
        $cell.ToolTipText=([string]$row.Cells['Status'].Value+' '+[string]$row.Cells['Status'].ToolTipText).Trim()
        if($Grid.Columns.Contains('Cancel')){
            $cancel=$row.Cells['Cancel']
            $cancel.Enabled=[string]$row.Cells['Status'].Value -in @('Đang chờ','Đang xử lý','Đang hoàn tất')
            $cancel.Value=if($row.Cells['Status'].Value -eq 'Đang hủy'){'Đang hủy'}else{'Hủy'}
        }
        if($Grid.Columns.Contains('Browser')){
            $browser=$row.Cells['Browser']
            # A queued row has no Chrome of its own yet. Keep the button locked
            # until this row is the active worker and its browser is registered.
            $browser.Enabled=($null -ne $browser.Tag -and
                [string]$row.Cells['Status'].Value -in @('Đang xử lý','Đang hoàn tất','Đang hủy'))
        }
    }
    $Grid.InvalidateColumn($Grid.Columns['Start'].Index)
    if($Grid.Columns.Contains('Cancel')){$Grid.InvalidateColumn($Grid.Columns['Cancel'].Index)}
    if($Grid.Columns.Contains('Browser')){$Grid.InvalidateColumn($Grid.Columns['Browser'].Index)}
}
