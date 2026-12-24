using System;
using System.IO;
using System.Linq;
using System.Windows.Forms;
internal sealed partial class AuditLauncher {
 readonly Button retryNow=new Button{Text="Thử lại ngay",AutoSize=true,Visible=false,Enabled=false};
 string retryRequestFile;
 void InitializeRetryControls(){
  runActions.Controls.Add(retryNow);
  retryNow.Click+=delegate{if(!running||String.IsNullOrEmpty(retryRequestFile))return;try{File.WriteAllText(retryRequestFile,DateTime.UtcNow.ToString("o"));retryNow.Enabled=false;status.Text="Đã yêu cầu đọc lại và thử phần còn thiếu.";}catch(Exception error){AppendLog(error.Message,true);}};
 }
 bool HandleAuditRetryLine(string line,SigningSession view=null){
  if(line.StartsWith("CENMAUDIT|RETRY_RUNNING|",StringComparison.Ordinal)){retryNow.Visible=retryNow.Enabled=false;return true;}
  if(!line.StartsWith("CENMAUDIT|RETRY_WAIT|",StringComparison.Ordinal))return false;
  string[] fields=line.Split('|');int seconds,attempt;
  if(fields.Length<6||!Int32.TryParse(fields[2],out seconds)||!Int32.TryParse(fields[3],out attempt))return true;
  string reason=String.Join("|",fields.Skip(5));
  retryNow.Visible=running;retryNow.Enabled=running&&fields[4]!="settle";
  status.Text=reason+(seconds>=0?" · Thử lại sau "+seconds+" giây":"");
  if(view!=null){view.Counts.Text="Chờ thử lại · "+view.Summary;view.Finished=false;}
  return true;
 }
 void ClearRetryControls(){
  retryNow.Visible=retryNow.Enabled=false;
  try{if(!String.IsNullOrEmpty(retryRequestFile))File.Delete(retryRequestFile);}catch(IOException){}catch(UnauthorizedAccessException){}
 }
}
