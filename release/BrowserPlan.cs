using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Text;
using System.Web.Script.Serialization;
using System.Windows.Forms;

internal sealed class BrowserLane {
 public string Id="lane-"+Guid.NewGuid().ToString("N").Substring(0,8);
 public bool Enabled=true,Headless=true;
 public string Browser="Chrome",Role="Ký TC",Follow="";
 public int FromYear=2024,ToYear=2024,FirstMonth=1,LastMonth=12;
 public string Label {get{return Browser+" · "+(FromYear==ToYear?FromYear.ToString():FromYear+"–"+ToYear)+" · "+Role;}}
}
internal static class BrowserPlan {
 internal static string PathFor(string root){return Path.Combine(root,"browser-plan.json");}
 internal static List<BrowserLane> Defaults(){return new List<BrowserLane>{new BrowserLane{Id="chrome-main",Browser="Chrome",FromYear=2024,ToYear=2024},new BrowserLane{Id="brave-sign",Browser="Brave",FromYear=2023,ToYear=2023},new BrowserLane{Id="edge-sign",Browser="Edge",FromYear=2022,ToYear=2022}};}
 internal static List<BrowserLane> Load(string root){try{var rows=new JavaScriptSerializer().Deserialize<List<BrowserLane>>(File.ReadAllText(PathFor(root),Encoding.UTF8));Validate(rows);return rows;}catch(FileNotFoundException){return Defaults();}catch(DirectoryNotFoundException){return Defaults();}}
 internal static void Save(string root,List<BrowserLane> rows){Validate(rows);Directory.CreateDirectory(root);File.WriteAllText(PathFor(root),new JavaScriptSerializer().Serialize(rows),new UTF8Encoding(true));}
 internal static void Validate(List<BrowserLane> rows){
  if(rows==null||rows.Count<1||rows.Count>12)throw new ArgumentException("Cần từ 1 đến 12 tiến trình.");
  var ids=new HashSet<string>();var months=new HashSet<int>();
  foreach(var lane in rows){
   if(String.IsNullOrWhiteSpace(lane.Id)||!System.Text.RegularExpressions.Regex.IsMatch(lane.Id,"^[a-zA-Z0-9_-]{1,64}$")||!ids.Add(lane.Id))throw new ArgumentException("Mã tiến trình bị trùng hoặc không hợp lệ.");
   if(!new[]{"Chrome","Brave","Edge","Opera","Firefox"}.Contains(lane.Browser)||!new[]{"Ký TC","Đọc trước"}.Contains(lane.Role))throw new ArgumentException("Trình duyệt hoặc nhiệm vụ không hợp lệ.");
   if(lane.FromYear<1900||lane.ToYear>9999||lane.FromYear>lane.ToYear||lane.FirstMonth<1||lane.LastMonth>12||lane.FirstMonth>lane.LastMonth)throw new ArgumentException("Khoảng năm/tháng không hợp lệ.");
   if(!lane.Enabled||lane.Role!="Ký TC")continue;
   for(int year=lane.FromYear;year<=lane.ToYear;year++)for(int month=lane.FirstMonth;month<=lane.LastMonth;month++)if(!months.Add(year*12+month-1))throw new ArgumentException("Hai tiến trình ký đang nhận cùng tháng/năm. Hãy chia phạm vi riêng để tránh ký trùng.");
  }
  var signers=rows.Where(r=>r.Enabled&&r.Role=="Ký TC").ToArray();if(signers.Length==0)throw new ArgumentException("Cần ít nhất một tiến trình ký.");
  foreach(var reader in rows.Where(r=>r.Enabled&&r.Role=="Đọc trước"))if(!signers.Any(s=>s.Id==reader.Follow))throw new ArgumentException("Tiến trình đọc trước cần chọn mã của một tiến trình ký đang bật ở cột Hỗ trợ.");
 }
}
internal sealed class BrowserPlanDialog:Form {
 readonly DataGridView grid=new DataGridView{Dock=DockStyle.Fill,AutoGenerateColumns=false,AllowUserToAddRows=false,AllowUserToDeleteRows=false,AutoSizeColumnsMode=DataGridViewAutoSizeColumnsMode.Fill};
 readonly List<BrowserLane> original;internal List<BrowserLane> Result;
 internal BrowserPlanDialog(List<BrowserLane> lanes){
  original=lanes;Text="Cấu hình từng tiến trình";Size=new Size(1180,560);MinimumSize=new Size(1000,450);Font=new Font("Segoe UI",9);StartPosition=FormStartPosition.CenterParent;
  grid.Columns.Add(new DataGridViewCheckBoxColumn{Name="Enabled",HeaderText="Bật",FillWeight=35});
  grid.Columns.Add(new DataGridViewTextBoxColumn{Name="Id",HeaderText="Mã tiến trình",FillWeight=110});
  grid.Columns.Add(new DataGridViewComboBoxColumn{Name="Browser",HeaderText="Trình duyệt",DataSource=new[]{"Chrome","Brave","Edge","Opera","Firefox"}});
  grid.Columns.Add(new DataGridViewComboBoxColumn{Name="Role",HeaderText="Nhiệm vụ",DataSource=new[]{"Ký TC","Đọc trước"}});
  foreach(string name in new[]{"FromYear","ToYear","FirstMonth","LastMonth"})grid.Columns.Add(new DataGridViewTextBoxColumn{Name=name,HeaderText=name=="FromYear"?"Từ năm":name=="ToYear"?"Đến năm":name=="FirstMonth"?"Từ tháng":"Đến tháng",FillWeight=65});
  grid.Columns.Add(new DataGridViewTextBoxColumn{Name="Follow",HeaderText="Hỗ trợ mã tiến trình",FillWeight=110});
  grid.Columns.Add(new DataGridViewCheckBoxColumn{Name="Headless",HeaderText="Không cửa sổ",FillWeight=85});
  foreach(var lane in lanes)Add(lane);
  var actions=new FlowLayoutPanel{Dock=DockStyle.Bottom,AutoSize=true,Padding=new Padding(8)};
  var add=new Button{Text="Thêm tiến trình",AutoSize=true};add.Click+=delegate{Add(new BrowserLane{Enabled=false});};
  var remove=new Button{Text="Bỏ dòng chọn",AutoSize=true};remove.Click+=delegate{foreach(DataGridViewRow row in grid.SelectedRows)grid.Rows.Remove(row);};
  var save=new Button{Text="Lưu cấu hình",AutoSize=true};save.Click+=delegate{try{grid.EndEdit();Result=Read();BrowserPlan.Validate(Result);DialogResult=DialogResult.OK;Close();}catch(Exception error){MessageBox.Show(this,error.Message,"Cấu hình tiến trình");}};
  var cancel=new Button{Text="Hủy",AutoSize=true,DialogResult=DialogResult.Cancel};actions.Controls.AddRange(new Control[]{add,remove,save,cancel});
  var note=new Label{Dock=DockStyle.Top,Height=65,Padding=new Padding(8),Text="Mỗi dòng là một tiến trình riêng. Chọn năm/tháng riêng cho từng tiến trình ký. Có thể dùng nhiều phiên cùng một loại trình duyệt.\r\nĐọc trước: nhập Mã tiến trình ký cần hỗ trợ; phạm vi đọc sẽ đi theo tiến trình đó. Không cửa sổ dùng chế độ headless, theo dõi qua thanh tiến độ trong Audit."};
  Controls.Add(grid);Controls.Add(note);Controls.Add(actions);
 }
 void Add(BrowserLane lane){grid.Rows.Add(lane.Enabled,lane.Id,lane.Browser,lane.Role,lane.FromYear,lane.ToYear,lane.FirstMonth,lane.LastMonth,lane.Follow,lane.Headless);}
 List<BrowserLane> Read(){return grid.Rows.Cast<DataGridViewRow>().Select(r=>new BrowserLane{Enabled=Convert.ToBoolean(r.Cells["Enabled"].Value),Id=Convert.ToString(r.Cells["Id"].Value),Browser=Convert.ToString(r.Cells["Browser"].Value),Role=Convert.ToString(r.Cells["Role"].Value),FromYear=Convert.ToInt32(r.Cells["FromYear"].Value),ToYear=Convert.ToInt32(r.Cells["ToYear"].Value),FirstMonth=Convert.ToInt32(r.Cells["FirstMonth"].Value),LastMonth=Convert.ToInt32(r.Cells["LastMonth"].Value),Follow=Convert.ToString(r.Cells["Follow"].Value),Headless=Convert.ToBoolean(r.Cells["Headless"].Value)}).ToList();}
}
