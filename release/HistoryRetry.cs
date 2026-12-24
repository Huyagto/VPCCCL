using System;
using System.IO;
using System.Linq;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using System.Security.Cryptography;
using System.Text;

internal static class HistoryRetryCoordinator {
 internal static async Task Run(Task active,Func<Task> stop,Func<Task> retry,Func<Task> resume,Func<bool> cancelled){
  if(active!=null&&!active.IsCompleted){await stop();await active;}
  if(cancelled())return;
  Exception failure=null;try{await retry();}catch(Exception error){failure=error;}
  if(resume!=null&&!cancelled())await resume();
  if(failure!=null)System.Runtime.ExceptionServices.ExceptionDispatchInfo.Capture(failure).Throw();
 }
}
internal sealed partial class AuditLauncher {
 Task activeAuditTask;
 bool historyRetryBusy;volatile bool historyRetryCancelled;
 byte[] activeHistoryInput;
 void KeepActiveHistoryInput(string account,string secret,string pin){
  ClearActiveHistoryInput();byte[] plain=Encoding.UTF8.GetBytes(new JavaScriptSerializer().Serialize(new[]{account,secret,pin}));
  try{activeHistoryInput=ProtectedData.Protect(plain,null,DataProtectionScope.CurrentUser);}catch(CryptographicException){AppendLog("Chưa giữ được phiên trong bộ nhớ để chuyển lượt ký riêng.");}finally{Array.Clear(plain,0,plain.Length);}
 }
 void ClearActiveHistoryInput(){if(activeHistoryInput!=null){Array.Clear(activeHistoryInput,0,activeHistoryInput.Length);activeHistoryInput=null;}}
 void RestoreHistoryInput(byte[] data){
  if(data==null)return;byte[] plain=ProtectedData.Unprotect(data,null,DataProtectionScope.CurrentUser);
  try{var values=new JavaScriptSerializer().Deserialize<string[]>(Encoding.UTF8.GetString(plain));username.Text=values[0];password.Text=values[1];tokenPin.Text=values[2];}finally{Array.Clear(plain,0,plain.Length);}
 }
 private async void RunAudit(AuditHistoryRow[] selection,string retryReport=null,SigningSession retry=null){
  if(historyRetryBusy)return;
  activeAuditTask=RunAuditAsync(selection,retryReport,retry);await activeAuditTask;
 }
 void SetHistoryTransitionControls(bool enabled){
  foreach(Control control in new Control[]{start,username,password,fromYear,toYear,sessionCount,tokenPin,rememberPin,remember,browse,reportPath,resumeProgress})control.Enabled=enabled&&!running;
 }
 async Task StopForHistoryRetry(Task active,string cancellation,string mutexName="Local\\CENMAudit-Viettel-Token"){
  await Task.Run(()=>{
   using(var mutex=new Mutex(false,mutexName)){
    bool owned=false;DateTime deadline=DateTime.UtcNow.AddMinutes(2);
    try{
     while(!owned&&!active.IsCompleted&&!historyRetryCancelled&&DateTime.UtcNow<deadline)try{owned=mutex.WaitOne(200);}catch(AbandonedMutexException){owned=true;}
     if(historyRetryCancelled||active.IsCompleted)return;
     if(!owned)throw new IOException("Chưa tới điểm dừng an toàn. Lượt hiện tại vẫn được giữ; chưa bắt đầu ký riêng.");
     File.WriteAllText(cancellation,"");
    }finally{if(owned)mutex.ReleaseMutex();}
   }
  }).ConfigureAwait(false);
 }
 async void StartHistoryRetry(AuditHistoryRow[] selected){
  if(selected==null||selected.Length==0||historyRetryBusy)return;
  string account=username.Text.Trim(),accountKey=AuditResumeStore.AccountKey(account);
  if(selected.Any(r=>!String.IsNullOrEmpty(r.AccountKey)&&!String.Equals(r.AccountKey,accountKey,StringComparison.OrdinalIgnoreCase))){MessageBox.Show(this,"Các tệp đã chọn thuộc lịch sử tài khoản khác. Đăng nhập đúng tài khoản trước khi ký riêng.","CENMAudit");return;}
  bool restore=running;int first=(int)fromYear.Value,last=(int)toYear.Value,sections=(int)sessionCount.Value;
  byte[] carry=restore&&activeHistoryInput!=null?(byte[])activeHistoryInput.Clone():null;
  if(restore&&carry==null){status.Text="Chưa lấy được phiên đang chạy để chuyển sang ký riêng; lượt hiện tại vẫn tiếp tục.";return;}
  if(restore&&MessageBox.Show(this,"Tạm dừng lượt hiện tại giữa hai hồ sơ, ký riêng các tệp đã chọn rồi tiếp tục lượt đang dở?\r\n\r\nChỉ tệp được chọn và chưa có dấu TC mới được ký. Báo cáo ký riêng được lưu riêng.","Ký riêng từ lịch sử",MessageBoxButtons.YesNo,MessageBoxIcon.Question,MessageBoxDefaultButton.Button2)!=DialogResult.Yes){if(carry!=null)Array.Clear(carry,0,carry.Length);return;}
  historyRetryBusy=true;historyRetryCancelled=false;
  string output=null,job=null;
  Action<string> save=state=>{if(job!=null)File.WriteAllText(job,new JavaScriptSerializer{MaxJsonLength=Int32.MaxValue}.Serialize(new{State=state,Account=accountKey,Selection=selected,Report=output,ResumeYear=restore?first:0,UpdatedUtc=DateTime.UtcNow.ToString("o")}));};
  Task previous=restore?activeAuditTask:null;string cancellation=cancelFile;
  try{
   output=NewReportPath(DefaultReportDirectory(),"CENMAudit-KyRieng-");string folder=Path.Combine(appData,"retry-jobs");Directory.CreateDirectory(folder);job=Path.Combine(folder,Guid.NewGuid().ToString("N")+".json");
   save("pending");status.Text=restore?"Đang chờ kết thúc hồ sơ hiện tại để ký riêng…":"Đang mở lượt ký riêng…";
   await HistoryRetryCoordinator.Run(previous,()=>StopForHistoryRetry(previous,cancellation),async ()=>{
    if(historyRetryCancelled)return;
    RestoreHistoryInput(carry);save("running");activeAuditTask=RunAuditAsync(selected,output,null,restore);await activeAuditTask;
    save(historyRetryCancelled?"paused":File.Exists(output)?"finished":"not-started");
   },restore?(Func<Task>)(()=>{
    fromYear.Value=first;toYear.Value=last;sessionCount.Value=sections;resumeProgress.Checked=true;
    RestoreHistoryInput(carry);
    reportPath.Text=NewReportPath(DefaultReportDirectory(),"CENMAudit-");
    activeAuditTask=RunAuditAsync(null,null,null,true);return Task.FromResult(0);
   }):null,()=>historyRetryCancelled);
  }catch(Exception error){try{save("attention");}catch(IOException){}catch(UnauthorizedAccessException){}AppendLog("Ký riêng: "+error.Message,true);}
  finally{if(carry!=null)Array.Clear(carry,0,carry.Length);historyRetryBusy=false;SetHistoryTransitionControls(true);}
 }
}
