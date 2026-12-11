using System;
using System.IO;
using System.Linq;
using System.Drawing;
using System.Diagnostics;
using System.Reflection;
using System.Threading.Tasks;
using System.Collections.Generic;
using System.Windows.Forms;
#if !CENM_UNIFIED
[assembly: AssemblyVersion("1.0.4.0")]
#endif
internal sealed partial class ParallelLauncher : Form {
 readonly NumericUpDown year=new NumericUpDown{Minimum=1900,Maximum=2100,Value=2022,Width=75};
 readonly NumericUpDown count=new NumericUpDown{Minimum=1,Maximum=4,Value=2,Width=50};
 readonly NumericUpDown port=new NumericUpDown{Minimum=0,Maximum=65535,Value=0,Width=80};
 readonly Button start=new Button{Text="Bắt đầu ký",AutoSize=true}, stop=new Button{Text="Dừng",Enabled=false,AutoSize=true};
 readonly RichTextBox log=new RichTextBox{Dock=DockStyle.Fill,ReadOnly=true};
 readonly CheckBox readOnly=new CheckBox{Text="Chạy thử chỉ đọc",AutoSize=true};
 readonly List<Process> processes=new List<Process>();
 readonly string root=Path.GetFullPath(Path.Combine(Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location),"..","CENMParallel"));
 string cancelFile; bool running;
#if !CENM_UNIFIED
 [STAThread] static void Main(){Application.EnableVisualStyles(); Application.Run(new ParallelLauncher());}
#endif
 internal Func<string> AccountProvider;
 internal string LeasePath;
 internal string AuditDataRoot;
 internal Func<Task<bool>> PrepareSource;
 internal Action ReleaseSource;
 bool preparingSource;
 internal bool IsRunning{get{return running;}}
 internal bool StopRequested{get{return cancelFile!=null&&File.Exists(cancelFile);}}
 internal void StopFromHost(){RequestStop();}
 internal ParallelLauncher(){BuildDashboard();}
 void Append(string line){OnUi(delegate{overall.Text=line;});}
 async Task Run(){
  if(running)return;int n=(int)count.Value,y=(int)year.Value,source=(int)port.Value;bool preview=readOnly.Checked,keep=continueRun.Checked;
  string auditRoot=AuditDataRoot??Path.Combine(Path.GetDirectoryName(root),"CENMAudit");
  string account=AccountProvider!=null?AccountProvider():AuditResumeStore.SavedAccount(auditRoot);
  if(String.IsNullOrWhiteSpace(account)){overall.Text="Nhập tài khoản ở phần Audit và mở phiên CENM trước.";return;}
  Directory.CreateDirectory(root);cancelFile=Path.Combine(root,"cancel-"+Guid.NewGuid().ToString("N"));
  running=true;start.Enabled=false;stop.Enabled=true;count.Enabled=year.Enabled=port.Enabled=readOnly.Enabled=false;
  overall.Text="Đang chạy "+n+" Chrome · năm "+y+(preview?" · chỉ đọc":" · ký TC");
  var reports=new string[n];bool needsSource=preview;
  try{
   if(!preview)for(int i=0;i<n;i++){reports[i]=AuditResumeStore.Part(auditRoot,account,true,y,y,1+i*12/n,(i+1)*12/n,keep);if(!keep||!AuditResumeStore.IsComplete(reports[i]))needsSource=true;}
   if(needsSource&&LeasePath!=null)File.WriteAllText(LeasePath,"");
   if(needsSource&&PrepareSource!=null){preparingSource=true;try{if(!await PrepareSource()){overall.Text="Chưa mở được phiên CENM; xem phần Audit.";return;}}finally{preparingSource=false;}}
   ResetDashboard();string worker=Extract();var tasks=new List<Task>();
   for(int i=0;i<n;i++){int first=1+i*12/n,last=(i+1)*12/n,index=i+1; var session=AddSession(index,first,last,y);
    string report=reports[i];
    tasks.Add(Task.Run(()=>{
     if(!preview&&keep&&AuditResumeStore.Completed(report,new ImmediateParallelProgress(line=>Receive(session,line)))){Finish(session,0);return;}
     var info=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe"),"-NoProfile -STA -ExecutionPolicy Bypass -File \""+Path.Combine(worker,"CENMParallel.ps1")+"\" -SourceDriverPort "+source+" -FromYear "+y+" -ToYear "+y+" -FirstMonth "+first+" -LastMonth "+last+(preview?" -ReadOnly":"")){UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true,StandardOutputEncoding=System.Text.Encoding.UTF8,StandardErrorEncoding=System.Text.Encoding.UTF8};
     info.EnvironmentVariables["CENM_DATA_DIR"]=root;info.EnvironmentVariables["CENM_PARALLEL_ROOT"]=root;info.EnvironmentVariables["CENM_CANCEL_FILE"]=cancelFile;
     info.EnvironmentVariables["CENM_AUDIT_DATA_DIR"]=auditRoot;info.EnvironmentVariables["CENM_ACCOUNT_KEY"]=AuditResumeStore.AccountKey(account);if(report!=null)info.EnvironmentVariables["CENM_RESUME_REPORT"]=report;
     info.EnvironmentVariables["CENM_IMPORT_LEGACY"]=keep?"1":"0";
     using(var p=new Process{StartInfo=info}){p.OutputDataReceived+=delegate(object s,DataReceivedEventArgs a){if(a.Data!=null)Receive(session,a.Data);};p.ErrorDataReceived+=delegate(object s,DataReceivedEventArgs a){if(a.Data!=null)Receive(session,"CENMAUDIT|ERROR|Lỗi thực thi; xem báo cáo.");};p.Start();lock(processes)processes.Add(p);p.BeginOutputReadLine();p.BeginErrorReadLine();p.WaitForExit();Finish(session,p.ExitCode);lock(processes)processes.Remove(p);}
    }));
   }await Task.WhenAll(tasks);Append("Đã kết thúc. Báo cáo lưu trong "+root);
  }catch(Exception ex){Append(ex.Message);}finally{if(ReleaseSource!=null)ReleaseSource();if(LeasePath!=null)try{File.Delete(LeasePath);}catch(IOException){}running=false;start.Enabled=true;stop.Enabled=false;count.Enabled=year.Enabled=port.Enabled=readOnly.Enabled=true;}
 }
 sealed class ImmediateParallelProgress:IProgress<string>{readonly Action<string> action;public ImmediateParallelProgress(Action<string> action){this.action=action;}public void Report(string line){action(line);}}
 string Extract(){var assembly=Assembly.GetExecutingAssembly();string target=Path.Combine(root,"worker",assembly.GetName().Version.ToString());Directory.CreateDirectory(target);foreach(string name in assembly.GetManifestResourceNames()){string path=name=="chromedriver.exe"?Path.Combine(target,@".cenm-driver\158.0.8127\chromedriver-win64",name):Path.Combine(target,name);Directory.CreateDirectory(Path.GetDirectoryName(path));if(!File.Exists(path))using(var input=assembly.GetManifestResourceStream(name))using(var output=File.Create(path))input.CopyTo(output);}return target;}
}
