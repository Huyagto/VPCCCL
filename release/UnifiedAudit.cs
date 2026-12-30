using System;
using System.Drawing;
using System.Linq;
using System.IO;
using System.Diagnostics;
using System.Text;
using System.Web.Script.Serialization;
using System.Windows.Forms;
internal sealed partial class AuditLauncher {
 readonly CheckBox resumeProgress=new CheckBox{Text="Tiếp tục lượt đang dở",Checked=true,AutoSize=true};
 readonly CheckBox dateRange=new CheckBox{Text="Ký theo khoảng ngày",AutoSize=true,AccessibleName="Ký theo khoảng ngày"};
 readonly DateTimePicker fromDate=new DateTimePicker{Format=DateTimePickerFormat.Custom,CustomFormat="dd/MM/yyyy",Width=125,MinDate=new DateTime(1900,1,1),AccessibleName="Từ ngày"};
 readonly DateTimePicker toDate=new DateTimePicker{Format=DateTimePickerFormat.Custom,CustomFormat="dd/MM/yyyy",Width=125,MinDate=new DateTime(1900,1,1),AccessibleName="Đến ngày"};
 bool resumeCurrentRun;
 readonly ProgressBar[] readerBars={new ProgressBar{Dock=DockStyle.Fill,Height=16},new ProgressBar{Dock=DockStyle.Fill,Height=16}};
 readonly Label[] readerStates={new Label{Dock=DockStyle.Fill,AutoSize=true,Text="Chờ lượt Audit"},new Label{Dock=DockStyle.Fill,AutoSize=true,Text="Chờ lượt Audit"}};
 readonly Label readerBenefit=new Label{AutoSize=true,Text="Một trình duyệt ký lần lượt; tiến độ và lịch sử được giữ tự động.",ForeColor=Color.FromArgb(29,78,216)};
 int readAheadUsed;
 void BuildUnifiedTabs(){
  runActions.Controls.Add(resumeProgress);
  dateRange.CheckedChanged+=delegate{UpdateDateMode();};
  BuildMultiBrowserControls();LoadRunSettings();UpdateDateMode();
  resumeProgress.CheckedChanged+=delegate{if(!running)status.Text=resumeProgress.Checked?"Sẽ tiếp tục các kỳ/hồ sơ đã lưu của tài khoản này.":"Sẽ bắt đầu lượt mới; báo cáo và tiến độ cũ vẫn được giữ.";};
  Control statusBar=resultsCard.GetControlFromPosition(0,1);resultsCard.Controls.Remove(statusBar);
  var pipeline=new TableLayoutPanel{Dock=DockStyle.Fill,AutoSize=true,ColumnCount=1,RowCount=4,Margin=new Padding(0,0,0,8)};
  pipeline.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
  pipeline.Controls.Add(statusBar,0,0);
  var readers=new TableLayoutPanel{Dock=DockStyle.Fill,AutoSize=true,ColumnCount=3,RowCount=2,Margin=new Padding(0,4,0,4)};
  readers.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,115));readers.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,180));readers.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
  for(int i=0;i<2;i++){
   readerNames[i].Text=i==0?"Brave":"Edge";readers.Controls.Add(readerNames[i],0,i);
   readers.Controls.Add(readerBars[i],1,i);readers.Controls.Add(readerStates[i],2,i);
  }
  var lanePanel=new FlowLayoutPanel{Dock=DockStyle.Fill,AutoSize=true,AutoScroll=true,MaximumSize=new Size(0,200),FlowDirection=FlowDirection.TopDown,WrapContents=false};lanePanel.Controls.Add(readers);lanePanel.Controls.Add(configuredLanes);lanePanel.Visible=false;readers.Visible=false;configuredLanes.Visible=false;
  multiBrowser.CheckedChanged+=delegate{readers.Visible=!multiBrowser.Checked;configuredLanes.Visible=multiBrowser.Checked;};
  pipeline.Controls.Add(lanePanel,0,1);pipeline.Controls.Add(readerBenefit,0,2);resultsCard.Controls.Add(pipeline,0,1);
  Text="CENM Audit v"+System.Reflection.Assembly.GetExecutingAssembly().GetName().Version.ToString(3)+" · Ký TC một trình duyệt";
  MinimumSize=new Size(1000,730);Width=Math.Max(Width,1180);
 }
 void UpdateDateMode(){fromDate.Enabled=dateRange.Enabled=!running;toDate.Enabled=dateRange.Checked&&!running;fromYear.Enabled=toYear.Enabled=sessionCount.Enabled=false;}
 void ResetReaders(bool enabled){
  if(multiBrowser.Checked){readerBenefit.Text="Mỗi tiến trình có năm/phạm vi/nhiệm vụ riêng. Bấm Cấu hình tiến trình để thay đổi.";BuildLaneViews(browserPlan);return;}
  for(int i=0;i<2;i++)readerNames[i].Text="Đọc trước "+(i+1);
  readAheadUsed=0;readerBenefit.Text="Một trình duyệt ký lần lượt; không mở phiên phụ hoặc đọc trước. Giữ Tiếp tục lượt đang dở để dùng lịch sử đã lưu.";
  for(int i=0;i<2;i++){readerBars[i].Value=0;readerStates[i].Text=enabled?"Chờ Audit đăng nhập…":"Không sử dụng trong chế độ này";}
 }
 void ReceiveReader(int lane,string line){
  if(IsDisposed||Disposing)return;
  if(InvokeRequired){if(IsHandleCreated)BeginInvoke(new Action(()=>ReceiveReader(lane,line)));return;}
  if(lane<1||lane>2)return;int i=lane-1;
  string[] fields=line.Split('|');if(fields.Length<2||fields[0]!="CENMREADER")return;
  if(fields[1]=="STATE"&&fields.Length>=3){readerStates[i].Text=String.Join("|",fields.Skip(2));return;}
  if(fields[1]=="METER"&&(fields.Length==8||fields.Length==9)){
   int page,total,read,signed,empty,pending;
   if(!Int32.TryParse(fields[2],out page)||!Int32.TryParse(fields[3],out total)||!Int32.TryParse(fields[4],out read)||!Int32.TryParse(fields[5],out signed)||!Int32.TryParse(fields[6],out empty)||!Int32.TryParse(fields[7],out pending)||total<1||page<0||read<0||signed<0||empty<0||pending<0)return;
   int percent;if(fields.Length==9){if(!Int32.TryParse(fields[8],out percent))return;}else{percent=page*100/total;}
   readerBars[i].Value=Math.Max(0,Math.Min(100,percent));
   readerStates[i].Text=String.Format("Trang {0}/{1} · Đọc {2} · Đã ký {3} · Trống {4} · Cần kiểm tra/ký {5}",page,total,read,signed,empty,pending);
  }
 }
 void ReceiveReadAheadUsed(){
  if(IsDisposed||Disposing)return;
  if(InvokeRequired){if(IsHandleCreated)BeginInvoke(new Action(ReceiveReadAheadUsed));return;}
  readAheadUsed++;readerBenefit.Text="Đọc trước đã giúp Audit bỏ qua mở "+readAheadUsed+" hồ sơ đã ký hoặc chưa có tệp.";
 }
 void LoadRunSettings(){
  string directory=Path.Combine(appData,"preferences");if(!Directory.Exists(directory))return;
  foreach(string file in Directory.GetFiles(directory,"settings-*.json").OrderByDescending(p=>p))try{
   var values=new JavaScriptSerializer().Deserialize<System.Collections.Generic.Dictionary<string,object>>(File.ReadAllText(file,Encoding.UTF8));
   int first=Convert.ToInt32(values["FirstYear"]),last=Convert.ToInt32(values["LastYear"]),parts=Convert.ToInt32(values["Sections"]);
   if(first<1900||last>9999||first>last||parts<1||parts>12)continue;
   string browser=values.ContainsKey("Browser")?Convert.ToString(values["Browser"]):"Chrome";if(!singleBrowser.Items.Contains(browser))browser="Chrome";singleBrowser.SelectedItem=browser;standaloneBrowser=browser;
   DateTime startDate,endDate;bool savedRange;
   if(values.ContainsKey("StartDate")){
    if(!DateTime.TryParseExact(Convert.ToString(values["StartDate"]),"yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture,System.Globalization.DateTimeStyles.None,out startDate)||!values.ContainsKey("EndDate")||!DateTime.TryParseExact(Convert.ToString(values["EndDate"]),"yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture,System.Globalization.DateTimeStyles.None,out endDate))continue;
    savedRange=values.ContainsKey("DateRange")&&Convert.ToBoolean(values["DateRange"]);
   }else if(values.ContainsKey("SingleDay")&&Convert.ToBoolean(values["SingleDay"])){
    if(!values.ContainsKey("ExactDate")||!DateTime.TryParseExact(Convert.ToString(values["ExactDate"]),"yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture,System.Globalization.DateTimeStyles.None,out startDate))continue;
    endDate=startDate;savedRange=false;
   }else{if(last>9998)continue;startDate=new DateTime(first,1,1);endDate=new DateTime(last,12,31);savedRange=true;}
   if(startDate<fromDate.MinDate||endDate>toDate.MaxDate||startDate>endDate)continue;
   fromYear.Value=first;toYear.Value=last;sessionCount.Value=parts;sign.Checked=true;resumeProgress.Checked=Convert.ToBoolean(values["Resume"]);multiBrowser.Checked=false;fromDate.Value=startDate;toDate.Value=endDate;dateRange.Checked=savedRange;UpdateDateMode();return;
  }catch{}
 }
 void SaveRunSettings(){try{
  string directory=Path.Combine(appData,"preferences");Directory.CreateDirectory(directory);
  string path=Path.Combine(directory,"settings-"+DateTime.UtcNow.ToString("yyyyMMddHHmmssfffffff")+"-"+Guid.NewGuid().ToString("N")+".json");
  DateTime end=dateRange.Checked?toDate.Value.Date:fromDate.Value.Date;
  File.WriteAllText(path,new JavaScriptSerializer().Serialize(new {FirstYear=fromDate.Value.Year,LastYear=end.Year,Sections=(int)sessionCount.Value,SignOnly=sign.Checked,Resume=resumeProgress.Checked,MultiBrowser=false,Browser=standaloneBrowser,DateRange=dateRange.Checked,StartDate=fromDate.Value.ToString("yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture),EndDate=end.ToString("yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture),SingleDay=!dateRange.Checked,ExactDate=fromDate.Value.ToString("yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture)}),new UTF8Encoding(true));
  foreach(string old in Directory.GetFiles(directory,"settings-*.json").OrderByDescending(p=>p).Skip(3))try{File.Delete(old);}catch(IOException){}
 }catch(Exception error){AppendLog("Chưa lưu được lựa chọn lượt chạy: "+error.Message);}}
}
