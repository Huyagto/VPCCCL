using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Drawing;
using System.Diagnostics;
using System.Security.Cryptography;
using System.Windows.Forms;
using System.Xml.Serialization;
using System.Collections.Generic;
using PdfSharp.Pdf;
using PdfSharp.Pdf.IO;
using PdfSharp.Drawing;

namespace VPCCOffice {
 public class Account { public string Name; public string Salt; public string Hash; public string Role; public bool Disabled; }
 public class Accounts { public List<Account> Users = new List<Account>(); }
 public sealed class Store {
  public readonly string Root; public Accounts Data; public Account Current;
  string AccountFile { get { return Path.Combine(Root,"accounts.dat"); } }
  public Store(string root) {
   Root=root; Directory.CreateDirectory(root); Directory.CreateDirectory(Path.Combine(root,"documents")); Directory.CreateDirectory(Path.Combine(root,"trash"));
   Data=new Accounts();
   if(File.Exists(AccountFile)) using(var ms=new MemoryStream(ProtectedData.Unprotect(File.ReadAllBytes(AccountFile),null,DataProtectionScope.CurrentUser))) Data=(Accounts)new XmlSerializer(typeof(Accounts)).Deserialize(ms);
  }
  public void Require(params string[] roles) { if(Current==null || Current.Disabled || !roles.Contains(Current.Role)) throw new UnauthorizedAccessException("Tài khoản không có quyền thực hiện thao tác này."); }
  public static string Hash(string password,byte[] salt) { using(var k=new Rfc2898DeriveBytes(password,salt,150000)) return Convert.ToBase64String(k.GetBytes(32)); }
  public bool Login(string name,string password) {
   var u=Data.Users.FirstOrDefault(x=>!x.Disabled && string.Equals(x.Name,name,StringComparison.OrdinalIgnoreCase));
   if(u==null) return false; var a=Convert.FromBase64String(u.Hash); var b=Convert.FromBase64String(Hash(password,Convert.FromBase64String(u.Salt))); int diff=0; for(int i=0;i<a.Length;i++) diff|=a[i]^b[i]; if(diff!=0)return false; Current=u; return true;
  }
  public void Add(string name,string password,string role) {
   if(Data.Users.Count>0) Require("Quản trị");
   name=name.Trim(); if(name.Length<3 || name.Length>60 || Data.Users.Any(x=>string.Equals(x.Name,name,StringComparison.OrdinalIgnoreCase))) throw new Exception("Tên từ 3–60 ký tự và không được trùng.");
   if(password.Length<6) throw new Exception("Mật khẩu cần ít nhất 6 ký tự.");
   if(!new[]{"Quản trị","Nhân viên","Chỉ xem"}.Contains(role))throw new Exception("Vai trò không hợp lệ.");
   byte[] salt=new byte[24]; using(var rng=RandomNumberGenerator.Create())rng.GetBytes(salt);
   Data.Users.Add(new Account{Name=name,Salt=Convert.ToBase64String(salt),Hash=Hash(password,salt),Role=role}); Save();
  }
  public void Save() { using(var ms=new MemoryStream()) { new XmlSerializer(typeof(Accounts)).Serialize(ms,Data); byte[] bytes=ProtectedData.Protect(ms.ToArray(),null,DataProtectionScope.CurrentUser); string tmp=AccountFile+".tmp"; File.WriteAllBytes(tmp,bytes); if(File.Exists(AccountFile))File.Replace(tmp,AccountFile,AccountFile+".bak"); else File.Move(tmp,AccountFile); } }
  public string Document(string path) { string full=Path.GetFullPath(path); if(!string.Equals(Path.GetDirectoryName(full),Path.Combine(Root,"documents"),StringComparison.OrdinalIgnoreCase) || !string.Equals(Path.GetExtension(full),".pdf",StringComparison.OrdinalIgnoreCase) || (File.GetAttributes(full)&FileAttributes.ReparsePoint)!=0) throw new Exception("Tệp không thuộc kho tài liệu."); return full; }
  public string Import(string source) {
   Require("Quản trị","Nhân viên"); using(var pdf=PdfReader.Open(source,PdfDocumentOpenMode.Import)) { if(pdf.PageCount==0)throw new Exception("PDF không có trang."); }
   string dest=Path.Combine(Root,"documents",Path.GetFileNameWithoutExtension(source)+"_"+Guid.NewGuid().ToString("N").Substring(0,8)+".pdf"); File.Copy(source,dest); return dest;
  }
  public string Edit(string source,string operation,int[] pages,string text,string second) {
   Require("Quản trị","Nhân viên"); source=Document(source);
   string dest=Path.Combine(Root,"documents",Path.GetFileNameWithoutExtension(source)+"_"+DateTime.Now.ToString("yyyyMMdd-HHmmss")+"_"+Guid.NewGuid().ToString("N").Substring(0,6)+".pdf");
   using(var input=PdfReader.Open(source,PdfDocumentOpenMode.Import)) using(var output=new PdfDocument()) {
    if(pages.Any(p=>p<1 || p>input.PageCount))throw new Exception("Số trang nằm ngoài tài liệu.");
    for(int i=0;i<input.PageCount;i++) {
     bool selected=pages.Contains(i+1); if(operation=="Xóa trang" && selected)continue; if(operation=="Trích trang" && !selected)continue;
     var page=output.AddPage(input.Pages[i]);
     if(operation=="Xoay trang" && selected) page.Rotate=(page.Rotate+90)%360;
     if(operation=="Thêm ghi chú" && selected) { var note=new PdfSharp.Pdf.Annotations.PdfTextAnnotation(); note.Title=Current.Name; note.Contents=text; note.Rectangle=new PdfRectangle(new XPoint(30,30),new XPoint(55,55)); page.Annotations.Add(note); }
    }
    if(operation=="Ghép PDF") using(var extra=PdfReader.Open(second,PdfDocumentOpenMode.Import))for(int i=0;i<extra.PageCount;i++)output.AddPage(extra.Pages[i]);
    if(output.PageCount==0)throw new Exception("Không thể tạo tài liệu không có trang."); output.Save(dest);
   } return dest;
  }
  public void Trash(string path) { Require("Quản trị","Nhân viên"); path=Document(path); File.Move(path,Path.Combine(Root,"trash",Guid.NewGuid().ToString("N")+"_"+Path.GetFileName(path))); }
 }
 public static class UI {
  public static Button Button(string text,Action action) { var b=new Button{Text=text,AutoSize=true,Height=36,Padding=new Padding(9),FlatStyle=FlatStyle.Flat,BackColor=Color.White}; b.Click+=(s,e)=>{try{action();}catch(Exception ex){MessageBox.Show(ex.Message,"Không hoàn tất",MessageBoxButtons.OK,MessageBoxIcon.Warning);}}; return b; }
  public static string Ask(string title,bool password) { using(var f=new Form{Text=title,Width=430,Height=155,StartPosition=FormStartPosition.CenterParent,Font=new Font("Segoe UI",10),FormBorderStyle=FormBorderStyle.FixedDialog,MaximizeBox=false,MinimizeBox=false}) { var t=new TextBox{Left=20,Top=15,Width=370,UseSystemPasswordChar=password}; var b=new Button{Text="Tiếp tục",Left=270,Top=55,Width=120,DialogResult=DialogResult.OK}; f.Controls.AddRange(new Control[]{t,b});f.AcceptButton=b;return f.ShowDialog()==DialogResult.OK?t.Text:null; } }
 }
 public class MainForm:Form {
  Store store; ListView list; Label status; string root;
  public MainForm(Store s,string appRoot) {
   store=s;root=appRoot;Text="VPCC Office • "+s.Current.Name+" • "+s.Current.Role;Width=1200;Height=780;MinimumSize=new Size(900,600);StartPosition=FormStartPosition.CenterScreen;Font=new Font("Segoe UI",10);BackColor=Color.FromArgb(242,245,250);
   var title=new Label{Text="VPCC OFFICE  /  Không gian làm việc",Dock=DockStyle.Top,Height=65,Padding=new Padding(20),ForeColor=Color.White,BackColor=Color.FromArgb(24,48,80),Font=new Font("Segoe UI",17,FontStyle.Bold)};
   var bar=new FlowLayoutPanel{Dock=DockStyle.Top,Height=110,Padding=new Padding(12),AutoScroll=true};
   list=new ListView{Dock=DockStyle.Fill,View=View.Details,FullRowSelect=true,MultiSelect=false,HideSelection=false};list.Columns.Add("Tài liệu PDF",650);list.Columns.Add("Dung lượng (KB)",160);list.Columns.Add("Cập nhật",200);list.DoubleClick+=(a,b)=>{try{Open();}catch(Exception ex){MessageBox.Show(ex.Message);}};
   status=new Label{Dock=DockStyle.Bottom,Height=50,Padding=new Padding(12),Text="Chọn PDF để xem. Các thao tác sửa tạo bản mới; bản gốc được giữ nguyên."};
   bar.Controls.Add(UI.Button("Xem PDF",Open));bar.Controls.Add(UI.Button("Làm mới",RefreshFiles));
   if(s.Current.Role!="Chỉ xem") {
    bar.Controls.Add(UI.Button("Nhập PDF",()=>{using(var d=new OpenFileDialog{Filter="PDF|*.pdf",Multiselect=true})if(d.ShowDialog()==DialogResult.OK){foreach(string p in d.FileNames)store.Import(p);RefreshFiles();}}));
    foreach(string op in new[]{"Xóa trang","Xoay trang","Trích trang","Ghép PDF","Thêm ghi chú"}) { string action=op;bar.Controls.Add(UI.Button(op,()=>Edit(action))); }
    bar.Controls.Add(UI.Button("Chuyển vào thùng rác",()=>{string p=Selected();if(MessageBox.Show("Chuyển tài liệu vào thùng rác?","Xác nhận",MessageBoxButtons.YesNo)==DialogResult.Yes){store.Trash(p);RefreshFiles();}}));
    bar.Controls.Add(UI.Button("Tải scan CENM",()=>Launch("CENMScan-v")));bar.Controls.Add(UI.Button("Ký số CENM",()=>Launch("CENMAudit-v")));
    bar.Controls.Add(UI.Button("Khôi phục PDF",()=>{store.Require("Quản trị","Nhân viên");using(var d=new OpenFileDialog{InitialDirectory=Path.Combine(store.Root,"trash"),Filter="PDF|*.pdf"})if(d.ShowDialog()==DialogResult.OK){if(!string.Equals(Path.GetDirectoryName(Path.GetFullPath(d.FileName)),Path.Combine(store.Root,"trash"),StringComparison.OrdinalIgnoreCase))throw new Exception("Chọn tệp trong thùng rác.");store.Import(d.FileName);RefreshFiles();}}));
   }
   if(s.Current.Role=="Quản trị")bar.Controls.Add(UI.Button("Tài khoản",AccountsDialog));
   bar.Controls.Add(UI.Button("Đăng xuất",()=>Close()));Controls.Add(list);Controls.Add(bar);Controls.Add(title);Controls.Add(status);RefreshFiles();
  }
  string Selected(){if(list.SelectedItems.Count==0)throw new Exception("Hãy chọn một tài liệu.");return store.Document((string)list.SelectedItems[0].Tag);}
  void Open(){Process.Start(new ProcessStartInfo(Selected()){UseShellExecute=true});}
  void RefreshFiles(){list.Items.Clear();foreach(string p in Directory.GetFiles(Path.Combine(store.Root,"documents"),"*.pdf").OrderByDescending(File.GetLastWriteTime)){var f=new FileInfo(p);var item=new ListViewItem(new[]{f.Name,Math.Ceiling(f.Length/1024.0).ToString(),f.LastWriteTime.ToString("dd/MM/yyyy HH:mm")});item.Tag=p;list.Items.Add(item);}status.Text=list.Items.Count+" tài liệu • "+store.Root+" • Sửa PDF luôn lưu thành bản mới.";}
  void Edit(string op){if(MessageBox.Show("Thao tác tạo bản PDF mới. Bản mới không giữ giá trị chữ ký số của bản gốc. Tiếp tục?","Chỉnh sửa PDF",MessageBoxButtons.YesNo)!=DialogResult.Yes)return;string p=Selected(),text="",second=null;int[] pages=new int[0];if(op=="Ghép PDF"){using(var d=new OpenFileDialog{Filter="PDF|*.pdf"}){if(d.ShowDialog()!=DialogResult.OK)return;second=d.FileName;}}else{string input=UI.Ask(op+" — nhập trang, ví dụ 1,2,5",false);if(input==null)return;pages=input.Split(',').Select(x=>int.Parse(x.Trim())).Distinct().ToArray();if(op=="Thêm ghi chú"){text=UI.Ask("Nội dung ghi chú",false);if(string.IsNullOrWhiteSpace(text))return;}}store.Edit(p,op,pages,text,second);RefreshFiles();}
  void Launch(string prefix){store.Require("Quản trị","Nhân viên");var files=Directory.GetFiles(Path.Combine(root,"dist"),prefix+"*.exe").Where(p=>System.Text.RegularExpressions.Regex.IsMatch(Path.GetFileName(p),"^"+prefix+@"\d+\.\d+\.\d+\.exe$")).OrderByDescending(p=>new Version(Path.GetFileNameWithoutExtension(p).Substring(prefix.Length))).ToArray();if(files.Length==0)throw new Exception("Không tìm thấy công cụ CENM trong dist.");Process.Start(new ProcessStartInfo(files[0]){UseShellExecute=true,WorkingDirectory=root});}
  void AccountsDialog(){store.Require("Quản trị");using(var f=new Form{Text="Quản lý tài khoản",Width=620,Height=440,StartPosition=FormStartPosition.CenterParent,Font=Font}){var users=new ListBox{Dock=DockStyle.Fill};Action refresh=()=>{users.Items.Clear();foreach(var u in store.Data.Users)users.Items.Add(u.Name+" | "+u.Role+(u.Disabled?" | Đã khóa":""));};refresh();var bar=new FlowLayoutPanel{Dock=DockStyle.Bottom,Height=100};bar.Controls.Add(UI.Button("Tạo tài khoản",()=>{string n=UI.Ask("Tên đăng nhập",false);if(n==null)return;string pw=UI.Ask("Mật khẩu (ít nhất 6 ký tự)",true);if(pw==null)return;string role=UI.Ask("Vai trò: Quản trị / Nhân viên / Chỉ xem",false);if(role==null)return;store.Add(n,pw,role);refresh();}));bar.Controls.Add(UI.Button("Khóa / mở khóa",()=>{if(users.SelectedIndex<0)return;var u=store.Data.Users[users.SelectedIndex];if(u==store.Current)throw new Exception("Không thể khóa tài khoản đang đăng nhập.");u.Disabled=!u.Disabled;store.Save();refresh();}));f.Controls.Add(users);f.Controls.Add(bar);f.ShowDialog(this);}}
 }
 public static class Program {
  [STAThread] public static void Main(){Run(null,null);} public static void Run(string appRoot,string dataRoot){Application.EnableVisualStyles();Application.SetCompatibleTextRenderingDefault(false);try{string root=appRoot ?? Directory.GetParent(AppDomain.CurrentDomain.BaseDirectory.TrimEnd(Path.DirectorySeparatorChar)).FullName;string data=dataRoot ?? Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"VPCCOffice");var s=new Store(data);if(s.Data.Users.Count==0){MessageBox.Show("Tạo tài khoản quản trị đầu tiên. Mật khẩu cần ít nhất 6 ký tự.","Thiết lập VPCC Office");string name=UI.Ask("Tên quản trị",false);if(name==null)return;string pw=UI.Ask("Mật khẩu quản trị",true);if(pw==null)return;s.Add(name,pw,"Quản trị");}while(true){string user=UI.Ask("Đăng nhập VPCC Office — tài khoản",false);if(user==null)return;string pass=UI.Ask("Mật khẩu",true);if(pass==null)return;if(!s.Login(user,pass)){MessageBox.Show("Sai tài khoản, mật khẩu hoặc tài khoản đã khóa.");continue;}Application.Run(new MainForm(s,root));s.Current=null;}}catch(Exception ex){MessageBox.Show(ex.Message,"VPCC Office",MessageBoxButtons.OK,MessageBoxIcon.Error);}}
 }
}
