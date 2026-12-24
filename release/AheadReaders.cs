using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

// Lifecycle of two read-only assistants belongs to the primary Audit worker.
internal sealed class AheadReaders : IDisposable {
 readonly object gate=new object();
 readonly string workerRoot,auditRoot,cancelFile,accountKey;
 readonly Action<int,string> receive;
 readonly List<Task> tasks=new List<Task>();
 readonly Dictionary<int,Task> laneTasks=new Dictionary<int,Task>();
 readonly Dictionary<int,Process> processes=new Dictionary<int,Process>();
 readonly Dictionary<int,string> stops=new Dictionary<int,string>();
 readonly Dictionary<int,List<Tuple<int,long>>> owned=new Dictionary<int,List<Tuple<int,long>>>();
 bool stopped;int sourcePort,generation;string sourceSession;
 internal readonly string Root,Run;
 internal int PrimaryPid;
 internal AheadReaders(string workerRoot,string auditRoot,string accountKey,string cancelFile,Action<int,string> receive){
  this.workerRoot=workerRoot;this.auditRoot=auditRoot;this.accountKey=accountKey;this.cancelFile=cancelFile;this.receive=receive;
  Run=Guid.NewGuid().ToString("N");Root=Path.Combine(auditRoot,"DocTruoc","run-"+Run);Directory.CreateDirectory(Root);
  File.WriteAllText(Path.Combine(Root,"run.json"),new JavaScriptSerializer().Serialize(new {Version=1,Run=Run,Account=accountKey,StartedUtc=DateTime.UtcNow.ToString("o")}),new UTF8Encoding(false));
 }
 internal void Configure(ProcessStartInfo info){
  info.EnvironmentVariables["CENM_PREFETCH_ROOT"]=Root;info.EnvironmentVariables["CENM_PREFETCH_RUN"]=Run;
  info.EnvironmentVariables["CENM_ACCOUNT_KEY"]=accountKey;
 }
 internal bool Observe(string line){
  const string prefix="CENMAUDIT|READER_SOURCE|";
  if(!line.StartsWith(prefix,StringComparison.Ordinal))return false;
  string[] parts=line.Substring(prefix.Length).Split('|');int port;
  if(parts.Length!=2||!Int32.TryParse(parts[0],out port)||port<1||port>65535||!Regex.IsMatch(parts[1],"^[a-zA-Z0-9_-]{1,128}$"))return true;
  lock(gate){
   if(stopped)return true;
   if(sourcePort==port&&sourceSession==parts[1])return true;
   sourcePort=port;sourceSession=parts[1];generation++;
   foreach(string stop in stops.Values)TrySignal(stop);
   for(int lane=1;lane<=2;lane++)if(!laneTasks.ContainsKey(lane)||laneTasks[lane].IsCompleted){int captured=lane;var task=Task.Run(()=>RunLane(captured));laneTasks[lane]=task;tasks.Add(task);}
  }
  return true;
 }
 void RunLane(int lane){
  for(int attempt=0;;attempt++){
   int port,version,pid;string session,stop;
   lock(gate){if(stopped||File.Exists(cancelFile))return;port=sourcePort;session=sourceSession;version=generation;pid=PrimaryPid;stop=Path.Combine(Root,"lane-"+lane+"-g"+version+"-"+attempt+"-"+Guid.NewGuid().ToString("N").Substring(0,8)+".stop");stops[lane]=stop;}
   if(attempt>0)receive(lane,"CENMREADER|STATE|Đang khôi phục phiên đọc trước…");
   try{
    var info=new ProcessStartInfo{
     FileName=Path.Combine(Environment.SystemDirectory,@"WindowsPowerShell\v1.0\powershell.exe"),
     Arguments="-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File \""+Path.Combine(workerRoot,"CENMReader.ps1")+"\" -SourceDriverPort "+port+" -Lane "+lane,
     WorkingDirectory=workerRoot,UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,RedirectStandardError=true,RedirectStandardInput=true,
     StandardOutputEncoding=Encoding.UTF8,StandardErrorEncoding=Encoding.UTF8
    };
    info.EnvironmentVariables["CENM_PREFETCH_ROOT"]=Root;info.EnvironmentVariables["CENM_PREFETCH_RUN"]=Run;info.EnvironmentVariables["CENM_ACCOUNT_KEY"]=accountKey;
    info.EnvironmentVariables["CENM_SOURCE_SESSION"]=session;info.EnvironmentVariables["CENM_PRIMARY_PID"]=pid.ToString();
    info.EnvironmentVariables["CENM_AUDIT_DATA_DIR"]=auditRoot;info.EnvironmentVariables["CENM_CANCEL_FILE"]=cancelFile;info.EnvironmentVariables["CENM_READER_STOP"]=stop;
    info.EnvironmentVariables["TEMP"]=Path.Combine(Root,"temp");info.EnvironmentVariables["TMP"]=Path.Combine(Root,"temp");Directory.CreateDirectory(info.EnvironmentVariables["TEMP"]);
    foreach(string name in new[]{"CENM_YTS_PIN_HASH","CENM_PIN_REQUEST_FILE","CENM_RUN_LOG","CENM_LOG_DIR","CENM_SHARED_SESSION_LEASE","CENM_RESUME_REPORT","CENM_SIGNING_JOURNAL_ROOT","CENM_AUDIT_RETRY_FILE"})info.EnvironmentVariables.Remove(name);
    int code;
    using(var job=new ReaderProcessJob())using(var process=new Process{StartInfo=info}){
     process.OutputDataReceived+=delegate(object sender,DataReceivedEventArgs args){
      if(args.Data==null||!args.Data.StartsWith("CENMREADER|",StringComparison.Ordinal))return;
      string[] fields=args.Data.Split('|');int child;long ticks;
      if(fields.Length==4&&(fields[1]=="BROWSER"||fields[1]=="DRIVER")&&Int32.TryParse(fields[2],out child)&&Int64.TryParse(fields[3],out ticks))lock(gate){if(!owned.ContainsKey(lane))owned[lane]=new List<Tuple<int,long>>();owned[lane].Add(Tuple.Create(child,ticks));}
      receive(lane,args.Data);
     };
     process.ErrorDataReceived+=delegate(object sender,DataReceivedEventArgs args){if(args.Data!=null)receive(lane,"CENMREADER|STATE|Đọc trước gặp lỗi thực thi; Audit chính tự đọc tiếp.");};
     lock(gate){if(stopped)return;process.Start();process.StandardInput.Close();processes[lane]=process;job.Assign(process);}
     process.BeginOutputReadLine();process.BeginErrorReadLine();process.WaitForExit();code=process.ExitCode;
     lock(gate){processes.Remove(lane);KillOwned(lane);}
    }
    lock(gate){if(stopped||File.Exists(cancelFile)||File.Exists(Path.Combine(Root,"readers.stop")))return;if(version!=generation){attempt=-1;continue;}if(code==0)return;}
   }catch(Exception){lock(gate){processes.Remove(lane);if(stopped)return;}receive(lane,"CENMREADER|STATE|Không mở được cửa sổ đọc trước; Audit chính tự đọc tiếp.");}
   for(int wait=0;wait<(attempt==0?2:Math.Min(480,120*(attempt>3?4:attempt)));wait++){ lock(gate){if(stopped||File.Exists(cancelFile)||File.Exists(Path.Combine(Root,"readers.stop")))return;if(version!=generation){attempt=-1;break;}} Thread.Sleep(250); }
  }
 }
 static void TrySignal(string path){try{File.WriteAllText(path,"");}catch(IOException){}catch(UnauthorizedAccessException){}}
 void KillOwned(int lane){
  List<Tuple<int,long>> identities;if(!owned.TryGetValue(lane,out identities))return;
  foreach(var identity in identities)try{using(var process=Process.GetProcessById(identity.Item1)){if(process.StartTime.ToUniversalTime().Ticks==identity.Item2&&!process.HasExited)process.Kill();}}catch(ArgumentException){}catch(InvalidOperationException){}catch(System.ComponentModel.Win32Exception){}
  owned.Remove(lane);
 }
 public void Dispose(){
  Task[] pending;
  lock(gate){if(stopped)return;stopped=true;TrySignal(Path.Combine(Root,"readers.stop"));foreach(string path in stops.Values)TrySignal(path);pending=tasks.ToArray();}
  try{if(pending.Length>0&&!Task.WaitAll(pending,15000)){
   lock(gate){foreach(int lane in owned.Keys.ToArray())KillOwned(lane);foreach(var process in processes.Values)try{if(!process.HasExited)process.Kill();}catch(InvalidOperationException){}}
   Task.WaitAll(pending,10000);
  }}catch(AggregateException){}
  if(pending.All(t=>t.IsCompleted))foreach(string directory in Directory.GetDirectories(Root,"reader-*")){
   if(!Regex.IsMatch(Path.GetFileName(directory),"^reader-[12]-[a-f0-9]{32}$"))continue;
   string profile=Path.GetFullPath(Path.Combine(directory,"browser"));
   if(!profile.StartsWith(Path.GetFullPath(Root).TrimEnd(Path.DirectorySeparatorChar)+Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase))continue;
   try{if(Directory.Exists(profile))Directory.Delete(profile,true);}catch(IOException){}catch(UnauthorizedAccessException){}
  }
  try{File.WriteAllText(Path.Combine(Root,"finished.json"),new JavaScriptSerializer().Serialize(new {Version=1,Run=Run,FinishedUtc=DateTime.UtcNow.ToString("o"),ReadersStopped=pending.All(t=>t.IsCompleted)}),new UTF8Encoding(false));}catch(IOException){}catch(UnauthorizedAccessException){}
 }
}

// Closing the job also closes only that reader's Chrome/driver descendants.
internal sealed class ReaderProcessJob : IDisposable {
 IntPtr handle;
 [StructLayout(LayoutKind.Sequential)]struct Basic {public long PerProcess,PerJob;public uint Flags;public UIntPtr Min,Max;public uint Active;public UIntPtr Affinity;public uint Priority,Scheduling;}
 [StructLayout(LayoutKind.Sequential)]struct Io {public ulong ReadOperations,WriteOperations,OtherOperations,ReadBytes,WriteBytes,OtherBytes;}
 [StructLayout(LayoutKind.Sequential)]struct Extended {public Basic Basic;public Io Io;public UIntPtr ProcessMemory,JobMemory,PeakProcess,PeakJob;}
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode)]static extern IntPtr CreateJobObject(IntPtr attributes,string name);
 [DllImport("kernel32.dll")]static extern bool SetInformationJobObject(IntPtr job,int kind,ref Extended data,uint length);
 [DllImport("kernel32.dll")]static extern bool AssignProcessToJobObject(IntPtr job,IntPtr process);
 [DllImport("kernel32.dll")]static extern bool CloseHandle(IntPtr handle);
 internal ReaderProcessJob(){handle=CreateJobObject(IntPtr.Zero,null);if(handle==IntPtr.Zero)return;var data=new Extended();data.Basic.Flags=0x2000;if(!SetInformationJobObject(handle,9,ref data,(uint)Marshal.SizeOf(typeof(Extended)))){CloseHandle(handle);handle=IntPtr.Zero;}}
 internal bool Assign(Process process){return handle!=IntPtr.Zero&&AssignProcessToJobObject(handle,process.Handle);}
 public void Dispose(){if(handle!=IntPtr.Zero){CloseHandle(handle);handle=IntPtr.Zero;}}
}
