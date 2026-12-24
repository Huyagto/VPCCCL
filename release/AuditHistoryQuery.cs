using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text.RegularExpressions;
using System.Threading;
using System.Web.Script.Serialization;
using System.Windows.Forms;

internal sealed partial class AuditHistoryDialog {
 const string AllHistory="Tất cả lịch sử và tiến độ";
 string[] allPaths=new string[0];
 internal Func<IEnumerable<string>> RefreshReports;
 readonly HistoryIndex historyIndex=new HistoryIndex();
 sealed class HistoryIndex {
  readonly object gate=new object();string stamp;AuditHistoryRow[] data;
  internal IEnumerable<AuditHistoryRow> Read(string[] paths,CancellationToken cancellation){
   string current=HistoryStamp(paths);
   lock(gate){if(current==stamp&&data!=null)return data;}
   var rows=ReadUnifiedRows(paths,cancellation).ToArray();cancellation.ThrowIfCancellationRequested();
   lock(gate){stamp=current;data=rows;}return rows;
  }
  internal void Invalidate(){lock(gate){stamp=null;data=null;}}
 }
 static string HistoryStamp(string[] paths){
  return String.Join("|",paths.Where(File.Exists).Select(p=>{
   var f=new FileInfo(p);string directory=Path.GetDirectoryName(p);
   string checkpoint=Directory.EnumerateFiles(directory,Path.GetFileName(p)+".progress.s*.json").OrderByDescending(s=>s).FirstOrDefault();
   string state=checkpoint==null?"":checkpoint+":"+new FileInfo(checkpoint).Length+":"+File.GetLastWriteTimeUtc(checkpoint).Ticks;
   return p+":"+f.Length+":"+f.LastWriteTimeUtc.Ticks+":"+state;
  }));
 }
 readonly ComboBox yearFilter=new ComboBox{Width=115,DropDownStyle=ComboBoxStyle.DropDownList,AccessibleName="Lọc theo năm"};
 readonly ComboBox monthFilter=new ComboBox{Width=110,DropDownStyle=ComboBoxStyle.DropDownList,AccessibleName="Lọc theo tháng"};
 readonly ComboBox progressFilter=new ComboBox{Width=170,DropDownStyle=ComboBoxStyle.DropDownList,AccessibleName="Lọc tiến độ"};
 readonly TextBox search=new TextBox{Width=220,AccessibleName="Tìm số hồ sơ, số công chứng, tên tệp hoặc lỗi"};
 readonly System.Windows.Forms.Timer searchTimer=new System.Windows.Forms.Timer{Interval=300};
 readonly System.Windows.Forms.Timer liveHistoryTimer=new System.Windows.Forms.Timer{Interval=5000};
 string liveHistoryStamp;
 void ConfigureHistoryFilters(FlowLayoutPanel panel){
  panel.WrapContents=true;
  yearFilter.Items.Add("Tất cả năm");for(int y=DateTime.Today.Year+1;y>=1900;y--)yearFilter.Items.Add(y.ToString());yearFilter.SelectedIndex=0;
  monthFilter.Items.Add("Tất cả tháng");for(int m=1;m<=12;m++)monthFilter.Items.Add(m.ToString("D2"));monthFilter.SelectedIndex=0;
  progressFilter.Items.AddRange(new object[]{"Mọi nguồn / tiến độ","Tiến độ đang dở","Tiến độ hoàn tất","Chỉ báo cáo"});progressFilter.SelectedIndex=0;
  filter.Items.Add("Chưa ký (chưa thử)");
  filter.Items.Add("Đã ký (mọi nguồn)");filter.DropDownWidth=310;
  var refresh=new Button{Text="Làm mới",AutoSize=true};
  var searchGroup=new FlowLayoutPanel{AutoSize=true,WrapContents=false,Margin=new Padding(0)};searchGroup.Controls.AddRange(new Control[]{new Label{Text="Tìm:",AutoSize=true,Margin=new Padding(5,7,0,0)},search});
  var clearFilters=new Button{Text="Bỏ lọc",AutoSize=true};
  panel.Controls.AddRange(new Control[]{yearFilter,monthFilter,progressFilter,searchGroup,refresh,clearFilters});
  clearFilters.Click+=delegate{yearFilter.SelectedIndex=0;monthFilter.SelectedIndex=0;progressFilter.SelectedIndex=0;filter.SelectedIndex=3;search.Clear();searchTimer.Stop();ApplyFilter();};
  yearFilter.SelectedIndexChanged+=delegate{ApplyFilter();};monthFilter.SelectedIndexChanged+=delegate{ApplyFilter();};progressFilter.SelectedIndexChanged+=delegate{ApplyFilter();};
  search.TextChanged+=delegate{searchTimer.Stop();searchTimer.Start();};searchTimer.Tick+=delegate{searchTimer.Stop();ApplyFilter();};
  refresh.Click+=delegate{
   historyIndex.Invalidate();
   if(RefreshReports!=null){allPaths=RefreshReports().Where(File.Exists).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();if(reportFiles!=null)reportFiles.Dispose();reportFiles=allPaths.AsEnumerable().GetEnumerator();reports.Items.Clear();reports.Items.Add(AllHistory);LoadReportChoices();reports.SelectedIndex=0;}
   else ApplyFilter();
  };
  liveHistoryTimer.Tick+=delegate{
   try{
   if(!Visible||IsLoading)return;
   string[] paths=RefreshReports==null?allPaths:RefreshReports().Where(File.Exists).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
   string stamp=HistoryStamp(paths);
   if(liveHistoryStamp==null){liveHistoryStamp=stamp;return;}
   if(liveHistoryStamp==stamp)return;
   if(rows.Rows.Count<=50&&chosen.Count==0&&!search.Focused){allPaths=paths;liveHistoryStamp=stamp;refresh.Text="Làm mới";ApplyFilter();}
   else refresh.Text="Làm mới · có cập nhật";
   }catch(IOException){refresh.Text="Làm mới";}catch(UnauthorizedAccessException){refresh.Text="Làm mới";}
  };
  Shown+=delegate{liveHistoryTimer.Start();};
  Disposed+=delegate{searchTimer.Dispose();liveHistoryTimer.Dispose();};
 }
 sealed class HistoryCriteria {
  internal int Year,Month,Progress;internal string Search;
  internal bool Matches(AuditHistoryRow row,int state){
   if(Year>0&&row.Year!=Year)return false;
   DateTime date;int month=0;
   if(DateTime.TryParseExact(row.DossierDate??"","dd/MM/yyyy",CultureInfo.InvariantCulture,DateTimeStyles.None,out date))month=date.Month;
   else if(row.Period.Length==7)Int32.TryParse(row.Period.Substring(0,2),out month);
   if(Month>0&&month!=Month)return false;
   if(Progress==1&&row.ProgressState!="running"||Progress==2&&row.ProgressState!="completed"||Progress==3&&row.ProgressState!="report")return false;
   if(!String.IsNullOrWhiteSpace(Search)&&String.Join(" ",new[]{row.DossierNumber,row.NotaryNumber,row.Attachments,row.Error,row.Issue,row.DossierDate}).IndexOf(Search,StringComparison.OrdinalIgnoreCase)<0)return false;
   if(state==0)return row.CanRetry;
   if(state==1)return row.Category=="Chưa có tệp đính kèm";
   if(state==2)return row.CanRetry&&row.Category!="Chưa có tệp đính kèm";
   if(state==4)return row.Signature=="SIGNED";
   if(state==5)return row.Signature=="ALREADY_SIGNED";
   if(state==6)return row.Signature=="SIGN_UNCONFIRMED"||row.Signature=="SIGNATURE_STATE_UNKNOWN"||row.Signature=="TOKEN_ERROR"||(row.CanRetry&&!String.IsNullOrWhiteSpace(row.Error));
   if(state==7)return row.Signature=="TOKEN_PERMISSION_DENIED";
   if(state==8)return !String.IsNullOrWhiteSpace(row.Error);
   if(state==9)return row.Signature=="NOT_REQUESTED"||row.Signature=="SIGN_NOT_STARTED"||row.Signature=="NOT_CHECKED";
   if(state==10)return row.Signature=="SIGNED"||row.Signature=="ALREADY_SIGNED";
   return true;
  }
 }
 HistoryCriteria GetHistoryCriteria(){int year;Int32.TryParse(Convert.ToString(yearFilter.SelectedItem),out year);return new HistoryCriteria{Year=year,Month=monthFilter.SelectedIndex,Progress=progressFilter.SelectedIndex,Search=search.Text.Trim()};}
 static string Value(Dictionary<string,object> item,string name){object result;return item!=null&&item.TryGetValue(name,out result)?Convert.ToString(result):"";}
 static IEnumerable<AuditHistoryRow> ExpandFiles(AuditHistoryRow row){
  var files=new List<Dictionary<string,object>>();
  try{var data=new JavaScriptSerializer{MaxJsonLength=Int32.MaxValue}.DeserializeObject(row.RawChecks??"[]") as object[];if(data!=null)files.AddRange(data.OfType<Dictionary<string,object>>().Where(f=>!String.IsNullOrWhiteSpace(Value(f,"Name"))));}catch{}
  if(files.Count==0&&!String.IsNullOrWhiteSpace(row.Attachments))foreach(string name in row.Attachments.Split(new[]{" | "},StringSplitOptions.RemoveEmptyEntries))files.Add(new Dictionary<string,object>{{"Name",name},{"SignatureStatus",row.Signature}});
  if(files.Count==0)files.Add(new Dictionary<string,object>());
  foreach(var file in files){
   string name=Value(file,"Name"),signature=Value(file,"SignatureStatus");if(String.IsNullOrEmpty(signature))signature=row.Signature;
   bool noFile=row.Category=="Chưa có tệp đính kèm";bool signed=signature=="SIGNED"||signature=="ALREADY_SIGNED";
   string error=Value(file,"Error");if(error.Length==0&&!signed)error=row.Error;
   string issue=noFile?"Chưa có tệp đính kèm":signature=="SIGNED"?"Đã ký TC":signature=="ALREADY_SIGNED"?"Đã có chữ ký TC":signature=="SOURCE_FILE_EMPTY"?"Bỏ qua: nguồn PDF rỗng hoặc không có":signature=="TOKEN_PERMISSION_DENIED"?"Token bị từ chối":signature=="SIGN_UNCONFIRMED"?"Chữ ký chưa xác nhận":"Chưa ký";
   yield return new AuditHistoryRow{DossierId=row.DossierId,DossierNumber=row.DossierNumber,DossierDate=row.DossierDate,Period=row.Period,
    Attachments=name,RetryAttachmentNames=String.IsNullOrEmpty(name)?null:new[]{name},AccountKey=row.AccountKey,NotaryNumber=row.NotaryNumber,
    Signature=signature,Category=noFile?"Chưa có tệp đính kèm":signature=="SOURCE_FILE_EMPTY"?"Bỏ qua: nguồn PDF rỗng hoặc không có":signed?null:"Chưa ký xong",CanRetry=!signed&&signature!="SOURCE_FILE_EMPTY",Error=error,Issue=issue,
    Origin=row.Origin,ProgressState=row.ProgressState};
  }
 }
 static IEnumerable<AuditHistoryRow> ReadUnifiedRows(string[] paths,CancellationToken cancellation){
  var merged=new Dictionary<string,AuditHistoryRow>(StringComparer.OrdinalIgnoreCase);
  var fullSeen=new HashSet<string>();
  var progressByDossier=new Dictionary<string,Tuple<string,string>>();
  foreach(string path in paths.Where(File.Exists).Distinct(StringComparer.OrdinalIgnoreCase).OrderByDescending(File.GetLastWriteTimeUtc)){
   cancellation.ThrowIfCancellationRequested();
   var state=AuditResumeStore.Latest(path);
   string progress=state==null?path.IndexOf(Path.DirectorySeparatorChar+"progress"+Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase)>=0?"running":"report":Convert.ToString(state["State"]);
   if(progress=="completed"&&!AuditCompletion.IsVerified(path,state))progress="running";
   var match=Regex.Match(path,@"[\\/]progress[\\/]([A-Fa-f0-9]{32})[\\/]");
   var latest=new Dictionary<string,AuditHistoryRow>();
   foreach(var row in ReadReportRows(path,cancellation))latest[row.DossierId]=row;
   foreach(var row in latest.Values){
    if(match.Success&&!progressByDossier.ContainsKey(row.DossierId))progressByDossier.Add(row.DossierId,Tuple.Create(progress,match.Groups[1].Value.ToUpperInvariant()));
    if(fullSeen.Contains(row.DossierId))continue;
    row.AccountKey=match.Success?match.Groups[1].Value.ToUpperInvariant():null;row.ProgressState=progress;
    foreach(var file in ExpandFiles(row)){string key=Key(file);if(!merged.ContainsKey(key))merged.Add(key,file);}
    bool partial=Regex.IsMatch(Path.GetFileName(path),"KyRieng|ChayLai",RegexOptions.IgnoreCase);
    try{var checks=new JavaScriptSerializer().DeserializeObject(row.RawChecks??"[]") as object[];if(checks!=null)partial|=checks.OfType<Dictionary<string,object>>().Any(c=>Value(c,"TargetedRetry").Equals("True",StringComparison.OrdinalIgnoreCase));}catch{}
    if(!partial)fullSeen.Add(row.DossierId);
   }
  }
  foreach(var item in merged.Values.OrderByDescending(r=>r.Year).ThenBy(r=>r.Period).ThenBy(r=>r.DossierId)) {
   cancellation.ThrowIfCancellationRequested();Tuple<string,string> saved;
   if(progressByDossier.TryGetValue(item.DossierId,out saved)){item.ProgressState=saved.Item1;if(String.IsNullOrEmpty(item.AccountKey))item.AccountKey=saved.Item2;}
   yield return item;
  }
 }
 internal static AuditHistoryRow[] BuildRetrySelection(IEnumerable<AuditHistoryRow> selected){
  return selected.Where(r=>r.CanRetry).GroupBy(r=>r.DossierId).Select(group=>{
   var first=group.First();string period=first.Period;DateTime date;
   if(period.Length==4&&DateTime.TryParseExact(first.DossierDate,"dd/MM/yyyy",CultureInfo.InvariantCulture,DateTimeStyles.None,out date)&&date.Year==first.Year)period=date.ToString("MM/yyyy",CultureInfo.InvariantCulture);
   return new AuditHistoryRow{DossierId=first.DossierId,DossierNumber=first.DossierNumber,DossierDate=first.DossierDate,Period=period,AccountKey=first.AccountKey,
    RetryAttachmentNames=group.Any(r=>r.RetryAttachmentNames==null)?null:group.SelectMany(r=>r.RetryAttachmentNames).Distinct(StringComparer.OrdinalIgnoreCase).ToArray()};
  }).ToArray();
 }
}
