using System;
using System.Drawing;
using System.Linq;
using System.IO;
using System.Diagnostics;
using System.Text;
using System.Web.Script.Serialization;
using System.Threading.Tasks;
using System.Windows.Forms;
internal sealed partial class AuditLauncher {
 readonly CheckBox resumeProgress=new CheckBox{Text="Tiếp tục lượt đang dở",Checked=true,AutoSize=true};
 bool resumeCurrentRun;
 ParallelLauncher parallelPanel;
 readonly string sharedLeaseName="shared-session-"+Guid.NewGuid().ToString("N")+".lease";
 Task<int> sharedHostTask;string hostCancel;
 volatile bool auditSessionReady;
 void ObserveSharedSessionLine(string line){if(line=="CENMAUDIT|EVENT|SESSION_READY")auditSessionReady=true;else if(line=="CENMAUDIT|BROWSER|CLOSED")auditSessionReady=false;}
 void BuildUnifiedTabs(){
  runActions.Controls.Add(resumeProgress);
  LoadRunSettings();
  resumeProgress.CheckedChanged+=delegate{if(!running)status.Text=resumeProgress.Checked?"Sẽ tiếp tục các kỳ/hồ sơ đã lưu của tài khoản này.":"Sẽ bắt đầu lượt mới; báo cáo và tiến độ cũ vẫn được giữ.";};
  var existing=Controls.Cast<Control>().ToArray();Controls.Clear();
  var tabs=new TabControl{Dock=DockStyle.Fill};var audit=new TabPage("Audit · kiểm tra / ký TC");var parallel=new TabPage("Ký nhiều Chrome");
  audit.Controls.AddRange(existing);tabs.TabPages.Add(audit);tabs.TabPages.Add(parallel);Controls.Add(tabs);
  parallelPanel=new ParallelLauncher{TopLevel=false,FormBorderStyle=FormBorderStyle.None,Dock=DockStyle.Fill};
  parallelPanel.AccountProvider=delegate{return username.Text.Trim();};
  parallelPanel.LeasePath=Path.Combine(appData,sharedLeaseName);
  parallelPanel.AuditDataRoot=appData;
  parallelPanel.PrepareSource=PrepareSharedSource;
  parallelPanel.ReleaseSource=ReleaseSharedSource;
  parallel.Controls.Add(parallelPanel);parallelPanel.Show();
  Text="CENM — Audit và ký nhiều Chrome";MinimumSize=new Size(1000,730);Width=Math.Max(Width,1180);
  FormClosing+=delegate(object s,FormClosingEventArgs e){if(parallelPanel.IsRunning){e.Cancel=true;parallelPanel.StopFromHost();status.Text="Đang dừng phần ký nhiều Chrome…";}};
  FormClosing+=delegate(object s,FormClosingEventArgs e){if(sharedHostTask!=null&&!sharedHostTask.IsCompleted){e.Cancel=true;if(!parallelPanel.IsRunning)ReleaseSharedSource();}};
  FormClosed+=delegate{parallelPanel.Dispose();};
 }
 async Task<bool> PrepareSharedSource(){
  if(running){
   status.Text="Đang chờ phiên Audit đăng nhập xong…";
   var deadline=DateTime.UtcNow.AddSeconds(150);
   while(running&&!auditSessionReady&&DateTime.UtcNow<deadline&&!parallelPanel.StopRequested)await Task.Delay(200);
   if(parallelPanel.StopRequested)return false;
   if(running&&auditSessionReady)return true;
   if(running){status.Text="Audit chưa sẵn sàng; xem lỗi ở thẻ Audit trước khi chạy phần nhiều Chrome.";return false;}
  }
  if(sharedHostTask!=null&&!sharedHostTask.IsCompleted){status.Text="Phiên cũ đang đóng; chờ một chút rồi chạy lại.";return false;}
  string account=username.Text.Trim(),secret=password.Text;
  if(String.IsNullOrWhiteSpace(account)||String.IsNullOrEmpty(secret)){status.Text="Nhập tài khoản và mật khẩu trong thẻ Audit để mở phiên dùng chung.";return false;}
  hostCancel=Path.Combine(appData,"host-cancel-"+Guid.NewGuid().ToString("N"));cancelFile=hostCancel;pinRequestFile=hostCancel+".pin-request";
  var ready=new TaskCompletionSource<bool>();
  IProgress<string> progress=new Progress<string>(line=>{ShowProgress(line);if(line=="CENMAUDIT|EVENT|SESSION_READY")ready.TrySetResult(true);});
  string report=Path.Combine(appData,"host-"+Guid.NewGuid().ToString("N")+".csv");int y=(int)fromYear.Value;
  start.Enabled=false;chromeTimer.Start();status.Text="Đang mở phiên CENM dùng chung…";
  sharedHostTask=Task.Run(()=>{try{return RunWorker(appData,y,y,report,account,secret,false,"","",null,progress,1,12,false,true,null,true);}finally{ready.TrySetResult(false);}});
  var cleanup=sharedHostTask.ContinueWith(task=>{if(!IsDisposed&&IsHandleCreated)BeginInvoke(new Action(()=>{if(!running){start.Enabled=true;chromeTimer.Stop();ClearBrowser();}}));},TaskScheduler.Default);
  return await ready.Task;
 }
 void ReleaseSharedSource(){if(sharedHostTask!=null&&!sharedHostTask.IsCompleted&&hostCancel!=null)try{File.WriteAllText(hostCancel,"");}catch(IOException){}}
 void LoadRunSettings(){
  string directory=Path.Combine(appData,"preferences");if(!Directory.Exists(directory))return;
  foreach(string file in Directory.GetFiles(directory,"settings-*.json").OrderByDescending(p=>p))try{
   var values=new JavaScriptSerializer().Deserialize<System.Collections.Generic.Dictionary<string,object>>(File.ReadAllText(file,Encoding.UTF8));
   int first=Convert.ToInt32(values["FirstYear"]),last=Convert.ToInt32(values["LastYear"]),parts=Convert.ToInt32(values["Sections"]);
   if(first<1900||last>9999||first>last||parts<1||parts>12)continue;
   fromYear.Value=first;toYear.Value=last;sessionCount.Value=parts;sign.Checked=Convert.ToBoolean(values["SignOnly"]);review.Checked=!sign.Checked;resumeProgress.Checked=Convert.ToBoolean(values["Resume"]);return;
  }catch{}
 }
 void SaveRunSettings(){try{
  string directory=Path.Combine(appData,"preferences");Directory.CreateDirectory(directory);
  string path=Path.Combine(directory,"settings-"+DateTime.UtcNow.ToString("yyyyMMddHHmmssfffffff")+"-"+Guid.NewGuid().ToString("N")+".json");
  File.WriteAllText(path,new JavaScriptSerializer().Serialize(new {FirstYear=(int)fromYear.Value,LastYear=(int)toYear.Value,Sections=(int)sessionCount.Value,SignOnly=sign.Checked,Resume=resumeProgress.Checked}),new UTF8Encoding(true));
  foreach(string old in Directory.GetFiles(directory,"settings-*.json").OrderByDescending(p=>p).Skip(3))try{File.Delete(old);}catch(IOException){}
 }catch(Exception error){AppendLog("Chưa lưu được lựa chọn lượt chạy: "+error.Message);}}
}
