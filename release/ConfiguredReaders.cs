using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
internal sealed class ConfiguredReaders:IDisposable {
 readonly BrowserLane[] lanes;readonly string runRoot,signerId,auditRoot,account,cancelFile;readonly Action<string,string> receive;
 readonly object gate=new object();readonly List<Task> tasks=new List<Task>();readonly Dictionary<string,Process> processes=new Dictionary<string,Process>();
 readonly Dictionary<string,Tuple<int,long>> browserIdentities=new Dictionary<string,Tuple<int,long>>();
 bool stopped;int sourcePort,generation;string sourceSession,workerRoot,stopFile;
 internal int PrimaryPid;internal string Root,Run;
 internal ConfiguredReaders(BrowserLane[] lanes,string runRoot,string signerId,string auditRoot,string account,string cancelFile,Action<string,string> receive){
  this.lanes=lanes;this.runRoot=runRoot;this.signerId=signerId;this.auditRoot=auditRoot;this.account=account;this.cancelFile=cancelFile;this.receive=receive;Root=Path.Combine(runRoot,"prefetch-"+signerId);Run=Guid.NewGuid().ToString("N");Directory.CreateDirectory(Root);
 }
 internal void Configure(ProcessStartInfo info,string root){workerRoot=root;info.EnvironmentVariables["CENM_PREFETCH_ROOT"]=Root;info.EnvironmentVariables["CENM_PREFETCH_RUN"]=Run;info.EnvironmentVariables["CENM_ACCOUNT_KEY"]=AuditResumeStore.AccountKey(account);info.EnvironmentVariables["CENM_READER_COUNT"]=lanes.Length.ToString();}
 internal bool Observe(string line){
  if(!line.StartsWith("CENMAUDIT|READER_SOURCE|",StringComparison.Ordinal))return false;string[] f=line.Split('|');int port;
  if(f.Length!=4||!Int32.TryParse(f[2],out port)||port<1||port>65535)return true;
  lock(gate){if(stopped)return true;if(port==sourcePort&&f[3]==sourceSession)return true;sourcePort=port;sourceSession=f[3];generation++;if(stopFile!=null)File.WriteAllText(stopFile,"");stopFile=Path.Combine(Root,"generation-"+generation+".stop");if(tasks.Count==0)for(int i=0;i<lanes.Length;i++){int ordinal=i+1;tasks.Add(Task.Run(()=>RunLane(lanes[ordinal-1],ordinal)));}}
  return true;
 }
 void RunLane(BrowserLane lane,int ordinal){
  for(int attempt=0;;attempt++){
   int port,version;string session,stop;
   lock(gate){if(stopped||File.Exists(cancelFile))return;port=sourcePort;version=generation;session=sourceSession;stop=stopFile;}
   try{
    var info=new ProcessStartInfo{FileName=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe"),Arguments="-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File \""+Path.Combine(workerRoot,"CENMReader.ps1")+"\" -SourceDriverPort "+port+" -Lane "+ordinal,WorkingDirectory=workerRoot,UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true,StandardOutputEncoding=Encoding.UTF8,StandardErrorEncoding=Encoding.UTF8};
    foreach(string name in new[]{"CENM_YTS_PIN_HASH","CENM_PIN_REQUEST_FILE","CENM_RUN_LOG","CENM_LOG_DIR","CENM_SIGNING_JOURNAL_ROOT","CENM_SHARED_SESSION_LEASE","CENM_MULTI_BROWSER_RUN","CENM_CANCEL_FILE"})info.EnvironmentVariables.Remove(name);
    info.EnvironmentVariables["CENM_CANCEL_FILE"]=cancelFile;info.EnvironmentVariables["CENM_PREFETCH_ROOT"]=Root;info.EnvironmentVariables["CENM_PREFETCH_RUN"]=Run;info.EnvironmentVariables["CENM_ACCOUNT_KEY"]=AuditResumeStore.AccountKey(account);info.EnvironmentVariables["CENM_AUDIT_DATA_DIR"]=auditRoot;
    info.EnvironmentVariables["CENM_SOURCE_SESSION"]=session;info.EnvironmentVariables["CENM_PRIMARY_PID"]=PrimaryPid.ToString();info.EnvironmentVariables["CENM_READER_STOP"]=stop;info.EnvironmentVariables["CENM_READER_CONFIGURED"]="1";info.EnvironmentVariables["CENM_READER_COUNT"]=lanes.Length.ToString();
    info.EnvironmentVariables["CENM_MULTI_BROWSER_KIND"]=lane.Browser;info.EnvironmentVariables["CENM_MULTI_LANE_ID"]=lane.Id;info.EnvironmentVariables["CENM_MULTI_PRIMARY"]="0";info.EnvironmentVariables["CENM_MULTI_SOURCE"]=Path.Combine(runRoot,signerId+"-source.json");info.EnvironmentVariables["CENM_READER_ACCOUNT"]=account;info.EnvironmentVariables["CENM_BROWSER_HEADLESS"]=lane.Headless?"1":"0";info.EnvironmentVariables["CENM_LANE_PAUSE_FILE"]=Path.Combine(runRoot,lane.Id+".pause");
    using(var job=new ReaderProcessJob())using(var process=new Process{StartInfo=info}){
     process.OutputDataReceived+=delegate(object s,DataReceivedEventArgs e){if(e.Data==null)return;string[] fields=e.Data.Split('|');int browserPid;long ticks;if(fields.Length==4&&fields[0]=="CENMREADER"&&fields[1]=="BROWSER"&&Int32.TryParse(fields[2],out browserPid)&&Int64.TryParse(fields[3],out ticks))lock(gate){browserIdentities[lane.Id]=Tuple.Create(browserPid,ticks);}if(e.Data.StartsWith("CENMREADER|",StringComparison.Ordinal)||e.Data.StartsWith("CENMAUDIT|PAUSED|",StringComparison.Ordinal))receive(lane.Id,e.Data);};
     process.ErrorDataReceived+=delegate(object s,DataReceivedEventArgs e){if(e.Data!=null)receive(lane.Id,"CENMREADER|STATE|Đọc trước đang gặp lỗi; tiến trình ký vẫn tự đọc tiếp.");};
     lock(gate){if(stopped)return;process.Start();job.Assign(process);processes[lane.Id]=process;}process.BeginOutputReadLine();process.BeginErrorReadLine();process.WaitForExit();int code=process.ExitCode;lock(gate){processes.Remove(lane.Id);if(stopped||File.Exists(cancelFile)||File.Exists(Path.Combine(Root,"readers.stop")))return;if(version!=generation){attempt=-1;continue;}if(code==0)return;}
    }
   }catch(Exception){lock(gate){processes.Remove(lane.Id);if(stopped)return;}receive(lane.Id,"CENMREADER|STATE|Đang lấy lại phiên đọc trước…");}
   for(int wait=0;wait<Math.Min(120,4*(attempt+1));wait++){lock(gate){if(stopped||File.Exists(cancelFile)||File.Exists(Path.Combine(Root,"readers.stop")))return;if(version!=generation){attempt=-1;break;}}Thread.Sleep(250);}
  }
 }
 internal void HideWindows(){lock(gate)foreach(var identity in browserIdentities.Values)CenmChromeWindows.SetOwnedVisible(identity.Item1,identity.Item2,false,false);}
 public void Dispose(){Task[] pending;lock(gate){if(stopped)return;stopped=true;File.WriteAllText(Path.Combine(Root,"readers.stop"),"");if(stopFile!=null)File.WriteAllText(stopFile,"");pending=tasks.ToArray();}try{if(!Task.WaitAll(pending,12000)){lock(gate){foreach(var process in processes.Values)try{if(!process.HasExited)process.Kill();}catch(InvalidOperationException){}}Task.WaitAll(pending,5000);}}catch(AggregateException){}}
}
