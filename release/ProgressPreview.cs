using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading.Tasks;
using System.Windows.Forms;

internal sealed partial class AuditLauncher {
 readonly Timer previewTimer=new Timer{Interval=350};bool suggestSavedSections;
 void InitializeProgressPreview(){
  Action<bool> queue=infer=>{if(running||historyRetryBusy)return;suggestSavedSections|=infer;previewTimer.Stop();previewTimer.Start();};
  fromYear.ValueChanged+=delegate{queue(true);};toYear.ValueChanged+=delegate{queue(true);};username.TextChanged+=delegate{queue(true);};sessionCount.ValueChanged+=delegate{queue(false);};
  previewTimer.Tick+=async delegate{previewTimer.Stop();bool infer=suggestSavedSections;suggestSavedSections=false;try{await LoadProgressPreview(infer);}catch(Exception error){if(!IsDisposed)status.Text="Chưa tải được tiến độ: "+error.Message;}};
  Shown+=delegate{queue(true);};Disposed+=delegate{previewTimer.Dispose();};
 }
 sealed class SavedPart {internal int FY,LY,FM,LM;internal string Path;internal Dictionary<string,object> State;}
 internal async Task LoadProgressPreview(bool infer){
  if(running||historyRetryBusy||String.IsNullOrWhiteSpace(username.Text))return;
  string account=username.Text.Trim();int fy=(int)fromYear.Value,ly=(int)toYear.Value;if(fy>ly)return;
  int sections=(int)sessionCount.Value;
  var saved=await Task.Run(()=>{
   var result=new List<SavedPart>();string directory=Path.Combine(appData,"progress",AuditResumeStore.AccountKey(account),"sign");
   if(!Directory.Exists(directory))return result;
   foreach(string folder in Directory.GetDirectories(directory)){
    var match=Regex.Match(Path.GetFileName(folder),@"^(\d{4})-(\d{2})-(\d{4})-(\d{2})$");if(!match.Success)continue;
    int first=Int32.Parse(match.Groups[1].Value),last=Int32.Parse(match.Groups[3].Value);if(first<fy||last>ly)continue;
    string path=Directory.GetFiles(folder,"*.csv").OrderByDescending(File.GetLastWriteTimeUtc).FirstOrDefault();if(path==null)continue;
    result.Add(new SavedPart{FY=first,LY=last,FM=Int32.Parse(match.Groups[2].Value),LM=Int32.Parse(match.Groups[4].Value),Path=path,State=AuditResumeStore.Latest(path)});
   }return result;
  });
  if(IsDisposed||running||historyRetryBusy||username.Text.Trim()!=account||fromYear.Value!=fy||toYear.Value!=ly)return;
  if(infer&&fy==ly&&saved.Count==2&&saved.All(p=>p.FY==fy&&p.LY==fy)&&saved.Any(p=>p.FM==1&&p.LM==6)&&saved.Any(p=>p.FM==7&&p.LM==12)){sections=2;sessionCount.Value=2;}
  foreach(Control control in sessionsTable.Controls.Cast<Control>().ToArray())control.Dispose();sessionsTable.RowStyles.Clear();sessionsTable.RowCount=0;signingSessions.Clear();selectedSession=null;retrySigning.Visible=false;
  int months=(ly-fy+1)*12,jobs=sections==12?months:sections;
  for(int i=0;i<Math.Min(jobs,48);i++){
   int first=i*months/jobs,last=(i+1)*months/jobs-1;int firstYear=fy+first/12,lastYear=fy+last/12,firstMonth=first%12+1,lastMonth=last%12+1;
   string range=first==last?String.Format("{0:D2}/{1}",firstMonth,firstYear):String.Format("{0:D2}/{1}–{2:D2}/{3}",firstMonth,firstYear,lastMonth,lastYear);
   var view=AddSigningSession(range);view.FirstYear=firstYear;view.LastYear=lastYear;view.FirstMonth=firstMonth;view.LastMonth=lastMonth;
   var part=saved.FirstOrDefault(p=>p.FY==firstYear&&p.LY==lastYear&&p.FM==firstMonth&&p.LM==lastMonth);
   if(part==null||part.State==null){view.Counts.Text="Chưa có tiến độ";continue;}
   if(AuditResumeStore.Completed(part.Path,new ImmediateProgress(line=>ShowSigningSessionProgress(view,line)))){ShowSigningSessionProgress(view,"DONE");continue;}
   var state=part.State;var totals=state.ContainsKey("Totals")?state["Totals"] as Dictionary<string,object>:null;
   Func<string,int> number=key=>totals!=null&&totals.ContainsKey(key)?Convert.ToInt32(totals[key]):0;
   int page=state.ContainsKey("Page")?Convert.ToInt32(state["Page"]):0,total=state.ContainsKey("Total")?Convert.ToInt32(state["Total"]):1,count=state.ContainsKey("Count")?Convert.ToInt32(state["Count"]):0;
   ShowSigningSessionProgress(view,"CENMAUDIT|METER|"+page+"|"+Math.Max(1,total)+"|"+count+"|"+number("SignedFiles")+"|"+number("AlreadySigned")+"|"+number("FailedFiles")+"|"+number("NO_FILE"));
   view.Finished=true;view.RetryNeeded=true;view.Counts.Text="Đang dở · Trang "+page+"/"+total+" · "+view.Summary;
  }
  UpdateSigningLayout(true);status.Text="Tiến độ đã lưu của "+account+"; bấm Bắt đầu ký để tiếp tục.";
 }
}
