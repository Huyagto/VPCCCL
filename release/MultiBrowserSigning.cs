using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Text;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
internal sealed partial class AuditLauncher {
 readonly ComboBox singleBrowser=new ComboBox{DropDownStyle=ComboBoxStyle.DropDownList,Width=100};
 string standaloneBrowser="Chrome";
 readonly CheckBox multiBrowser=new CheckBox{Text="Dùng cấu hình từng tiến trình",Checked=false,AutoSize=true};
 readonly Button configureBrowsers=new Button{Text="Cấu hình tiến trình…",AutoSize=true};
 readonly Label[] readerNames={new Label{AutoSize=true},new Label{AutoSize=true}};
 readonly TableLayoutPanel configuredLanes=new TableLayoutPanel{Dock=DockStyle.Top,AutoSize=true,ColumnCount=4};
 List<BrowserLane> browserPlan;
 sealed class LaneView {
  internal readonly ProgressBar Bar=new ProgressBar{Dock=DockStyle.Fill,Height=16};
  internal readonly Label State=new Label{Dock=DockStyle.Fill,AutoSize=true,Text="Chờ bắt đầu"};
  internal readonly Button Pause=new Button{Text="Tạm dừng",AutoSize=true,Enabled=false};
  internal string PauseFile;
 }
 readonly Dictionary<string,LaneView> laneViews=new Dictionary<string,LaneView>();
 readonly List<ConfiguredReaders> configuredReaderServices=new List<ConfiguredReaders>();
 void BuildMultiBrowserControls(){
  singleBrowser.Items.AddRange(new object[]{"Chrome","Brave","Edge","Firefox","Opera"});singleBrowser.SelectedItem="Chrome";
  singleBrowser.SelectedIndexChanged+=delegate{if(!running)standaloneBrowser=Convert.ToString(singleBrowser.SelectedItem);};
  runActions.Controls.Add(new Label{Text="Trình duyệt ký:",AutoSize=true,Anchor=AnchorStyles.Left});runActions.Controls.Add(singleBrowser);
  try{browserPlan=BrowserPlan.Load(appData);}catch(Exception error){browserPlan=BrowserPlan.Defaults();multiBrowser.Checked=false;AppendLog("Chưa đọc được cấu hình tiến trình: "+error.Message,true);}
  multiBrowser.Checked=false;multiBrowser.Enabled=false;configureBrowsers.Enabled=false;sessionCount.Enabled=true;
  configureBrowsers.Click+=delegate{using(var dialog=new BrowserPlanDialog(browserPlan)){if(dialog.ShowDialog(this)==DialogResult.OK){browserPlan=dialog.Result;BrowserPlan.Save(appData,browserPlan);if(!running)BuildLaneViews(browserPlan);else AppendLog("Đã lưu cấu hình mới; áp dụng khi bắt đầu lượt tiếp theo.");}}};
  multiBrowser.CheckedChanged+=delegate{if(!running){sessionCount.Enabled=!multiBrowser.Checked;fromYear.Enabled=toYear.Enabled=!multiBrowser.Checked;ResetReaders(true);}};
  configuredLanes.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,230));configuredLanes.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,160));configuredLanes.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));configuredLanes.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute,95));
  BuildLaneViews(browserPlan);
  Shown+=delegate{if(!Environment.GetCommandLineArgs().Contains("--continue-saved-run"))return;BeginInvoke(new Action(()=>{if(running)return;multiBrowser.Checked=false;resumeProgress.Checked=true;activeAuditTask=RunAuditAsync(null,null,null,true);}));};
 }
 void BuildLaneViews(IEnumerable<BrowserLane> lanes){
  foreach(Control c in configuredLanes.Controls.Cast<Control>().ToArray())c.Dispose();configuredLanes.RowStyles.Clear();configuredLanes.RowCount=0;laneViews.Clear();
  foreach(var lane in lanes.Where(l=>l.Enabled)){
   var view=new LaneView();laneViews[lane.Id]=view;int row=configuredLanes.RowCount++;
   configuredLanes.Controls.Add(new Label{Text=lane.Label,AutoSize=true,Dock=DockStyle.Fill},0,row);configuredLanes.Controls.Add(view.Bar,1,row);configuredLanes.Controls.Add(view.State,2,row);configuredLanes.Controls.Add(view.Pause,3,row);
   view.Pause.Click+=delegate{try{if(view.PauseFile==null)return;if(File.Exists(view.PauseFile)){File.Delete(view.PauseFile);view.Pause.Text="Tạm dừng";}else{File.WriteAllText(view.PauseFile,"");view.Pause.Text="Tiếp tục";view.State.Text="Chờ hết hồ sơ hiện tại để tạm dừng…";}}catch(Exception error){AppendLog(error.Message,true);}};
  }
 }
 void ShowConfiguredLane(string id,string line){
  LaneView view;if(!laneViews.TryGetValue(id,out view))return;
  if(line.StartsWith("CENMAUDIT|STATUS|",StringComparison.Ordinal)){view.State.Text=line.Substring(17);return;}
  if(line.StartsWith("CENMAUDIT|PAUSED|",StringComparison.Ordinal)){view.State.Text="Đã tạm dừng giữa hai hồ sơ; tiến độ được giữ";return;}
  string[] f=line.Split('|');int page,total;
  if(f.Length>=9&&f[0]=="CENMAUDIT"&&f[1]=="METER"&&Int32.TryParse(f[2],out page)&&Int32.TryParse(f[3],out total)){
   view.Bar.Value=total>0?Math.Max(0,Math.Min(100,(int)(100L*page/total))):0;view.State.Text="Trang "+page+"/"+total+" · "+f[4]+" hồ sơ · "+f[5]+" ký mới · "+f[6]+" đã ký · "+f[7]+" lỗi";
  }else if(f.Length>=3&&f[0]=="CENMREADER"&&f[1]=="STATE")view.State.Text=String.Join("|",f.Skip(2));
  else if(f.Length>=8&&f[0]=="CENMREADER"&&f[1]=="METER"){
   int percent;if(f.Length>=9&&Int32.TryParse(f[8],out percent))view.Bar.Value=Math.Max(0,Math.Min(100,percent));
   view.State.Text="Đọc "+f[4]+" · Đã ký "+f[5]+" · Trống "+f[6]+" · Cần ký/kiểm tra "+f[7];
  }
 }
 Task<int> RunMultiBrowserQueue(int first,int last,string output,string account,string secret,string pin,string ytsPinHash){
  throw new NotSupportedException("Đã ngừng ký nhiều trình duyệt do phiên phụ không ổn định. Dùng một Chrome ký lần lượt.");
 }
}