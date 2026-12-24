$ErrorActionPreference='Stop'
$root=Split-Path $PSScriptRoot -Parent
$a=[Reflection.Assembly]::LoadFile((Join-Path $root 'dist/CENMAudit-v1.8.2.exe'))
Add-Type @'
using System;using System.Reflection;using System.Collections.Generic;using System.Threading.Tasks;using System.Threading;using System.IO;
public static class RetrySequenceFixture {
 public static void VerifyBoundary(Type type,object form,string path){
  var method=type.GetMethod("StopForHistoryRetry",BindingFlags.Instance|BindingFlags.NonPublic);
  if(Convert.ToString(method.GetParameters()[2].DefaultValue)!="Local\\CENMAudit-Viettel-Token")throw new Exception("Priority stop uses the wrong signing mutex");
  string name="Local\\CENM-HistoryRetryFixture-"+Guid.NewGuid().ToString("N");
  using(var ready=new ManualResetEventSlim())using(var release=new ManualResetEventSlim()){
   var thread=new Thread(()=>{using(var mutex=new Mutex(false,name)){mutex.WaitOne();ready.Set();release.Wait();mutex.ReleaseMutex();}});thread.Start();
   try{
    if(!ready.Wait(5000))throw new Exception("Fixture boundary did not start");
    var active=new TaskCompletionSource<int>();
    var stop=(Task)method.Invoke(form,new object[]{active.Task,path,name});Thread.Sleep(100);
    if(File.Exists(path))throw new Exception("Signing cancelled inside the active dossier");
    release.Set();if(!stop.Wait(5000))throw new Exception("Boundary stop did not finish");stop.GetAwaiter().GetResult();
    if(!File.Exists(path))throw new Exception("Safe stop did not signal the owned worker");
   }finally{release.Set();thread.Join(5000);}
  }
 }
 public static void Verify(Type type){
  var method=type.GetMethod("Run",BindingFlags.Static|BindingFlags.NonPublic);
  var trace=new List<string>();var active=new TaskCompletionSource<int>();bool cancelled=false;
  Func<Task> stop=()=>{trace.Add("stop");active.SetResult(0);return Task.FromResult(0);};
  Func<Task> retry=()=>{if(!active.Task.IsCompleted)throw new Exception("Second signing worker overlapped main");trace.Add("retry");return Task.FromResult(0);};
  Func<Task> resume=()=>{trace.Add("resume");return Task.FromResult(0);};
  Func<bool> cancel=()=>cancelled;
  ((Task)method.Invoke(null,new object[]{active.Task,stop,retry,resume,cancel})).GetAwaiter().GetResult();
  if(String.Join(",",trace)!="stop,retry,resume")throw new Exception("Wrong priority sequence");
  trace.Clear();cancelled=true;
  ((Task)method.Invoke(null,new object[]{Task.FromResult(0),stop,retry,resume,cancel})).GetAwaiter().GetResult();
  if(trace.Count!=0)throw new Exception("Cancelled priority operation signed or resumed");
  cancelled=false;trace.Clear();
  Func<Task> userStop=()=>{trace.Add("retry");cancelled=true;return Task.FromResult(0);};
  ((Task)method.Invoke(null,new object[]{Task.FromResult(0),stop,userStop,resume,cancel})).GetAwaiter().GetResult();
  if(String.Join(",",trace)!="retry")throw new Exception("User Stop automatically resumed original batch");
  cancelled=false;trace.Clear();
  Func<Task> failed=()=>{trace.Add("retry");var failure=new TaskCompletionSource<int>();failure.SetException(new InvalidOperationException("fixture"));return failure.Task;};
  bool caught=false;try{((Task)method.Invoke(null,new object[]{Task.FromResult(0),stop,failed,resume,cancel})).GetAwaiter().GetResult();}catch(InvalidOperationException){caught=true;}
  if(!caught||String.Join(",",trace)!="retry,resume")throw new Exception("Retry exception lost original continuation");
 }
}
'@
[RetrySequenceFixture]::Verify($a.GetType('HistoryRetryCoordinator'))
Add-Type -AssemblyName System.Windows.Forms,System.Drawing
$env:CENM_AUDIT_DATA_DIR=Join-Path $PSScriptRoot ('results/retry-coordinator-'+[guid]::NewGuid().ToString('N'))
$flags=[Reflection.BindingFlags]'Static,Instance,Public,NonPublic';$t=$a.GetType('AuditLauncher');$form=[Activator]::CreateInstance($t,$true)
try{
 [RetrySequenceFixture]::VerifyBoundary($t,$form,(Join-Path $env:CENM_AUDIT_DATA_DIR 'fixture-cancel'))
 $null=$t.GetMethod('KeepActiveHistoryInput',$flags).Invoke($form,@('fixture-account','fixture-secret','fixture-pin'))
 $data=[byte[]]$t.GetField('activeHistoryInput',$flags).GetValue($form).Clone()
 $null=$t.GetMethod('ClearActiveHistoryInput',$flags).Invoke($form,@())
 $args=[object[]]::new(1);$args[0]=$data;$null=$t.GetMethod('RestoreHistoryInput',$flags).Invoke($form,$args)
 foreach($field in @(@('username','fixture-account'),@('password','fixture-secret'),@('tokenPin','fixture-pin'))){if($t.GetField($field[0],$flags).GetValue($form).Text -ne $field[1]){throw 'Non-remembered in-memory session was lost during retry transition'}}
 'PASS: main stops before isolated retry; resumes after retry; user Stop prevents automatic resume; failure preserves continuation; non-remembered credentials/PIN survive in encrypted memory. No login or signing.'
}finally{$form.Dispose()}
