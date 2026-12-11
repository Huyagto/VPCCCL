using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Windows.Forms;

internal sealed partial class ParallelLauncher {
 sealed class SessionView {
  public readonly ProgressBar Bar=new ProgressBar{Dock=DockStyle.Fill,Style=ProgressBarStyle.Marquee,Height=18};
  public readonly Label ProgressCaption=new Label{Dock=DockStyle.Bottom,Height=23,Text="Đang chuẩn bị…",AutoEllipsis=true};
  public readonly Label Counts=new Label{Dock=DockStyle.Fill,AutoSize=true,Text="Hồ sơ: 0 | Ký: 0 | Bỏ qua: 0 | Lỗi: 0"};
  public readonly Label State=new Label{Dock=DockStyle.Fill,AutoEllipsis=true,Text="Đang chờ",ForeColor=Color.DimGray};
  public readonly Button Browser=new Button{Text="Xem Chrome",AutoSize=true,Enabled=false};
  public readonly List<string> Messages=new List<string>();
  public int Pid,DonePages,TotalPages,Files,Signed,Skipped,Failed,Empty;
  public long Started;
  public bool Visible,Finished,Incomplete;
 }
 readonly List<SessionView> sessions=new List<SessionView>();
 readonly TableLayoutPanel rows=new TableLayoutPanel{Dock=DockStyle.Top,AutoSize=true,ColumnCount=6,Padding=new Padding(8)};
 readonly Label overall=new Label{Dock=DockStyle.Fill,AutoEllipsis=true,Text="Sẵn sàng — mở Audit và đăng nhập trước.",Padding=new Padding(12),ForeColor=Color.FromArgb(29,78,216)};
 readonly Label totals=new Label{Dock=DockStyle.Fill,AutoSize=true,Padding=new Padding(12),Text="Hồ sơ: 0 | Đã ký: 0 | Đã ký sẵn: 0 | Lỗi: 0"};
 readonly Button older=new Button{Text="100 dòng trước",AutoSize=true,Enabled=false};
 readonly Button newest=new Button{Text="Mới nhất",AutoSize=true,Enabled=false};
 readonly Label detailTitle=new Label{AutoSize=true,Text="Chọn Chi tiết ở một dòng để xem nhật ký."};
 readonly System.Windows.Forms.Timer browserTimer=new System.Windows.Forms.Timer{Interval=400};
 SessionView selected;int pageEnd;
 readonly CheckBox continueRun=new CheckBox{Text="Tiếp tục lượt trước",Checked=true,AutoSize=true};
 void OnUi(Action action){if(IsDisposed||Disposing)return;if(InvokeRequired){if(IsHandleCreated)BeginInvoke(action);return;}action();}
 void BuildDashboard(){
  Text="CENMParallel 1.0.4 — Ký TC nhiều Chrome";Size=new Size(1150,800);MinimumSize=new Size(940,650);Font=new Font("Segoe UI",10);StartPosition=FormStartPosition.CenterScreen;BackColor=Color.FromArgb(243,246,250);
  var layout=new TableLayoutPanel{Dock=DockStyle.Fill,ColumnCount=1,RowCount=5,Padding=new Padding(16)};
  layout.RowStyles.Add(new RowStyle(SizeType.Absolute,110));layout.RowStyles.Add(new RowStyle(SizeType.Absolute,48));layout.RowStyles.Add(new RowStyle(SizeType.Absolute,230));layout.RowStyles.Add(new RowStyle(SizeType.Absolute,48));layout.RowStyles.Add(new RowStyle(SizeType.Percent,100));Controls.Add(layout);
  var head=new FlowLayoutPanel{Dock=DockStyle.Fill,BackColor=Color.White,Padding=new Padding(12)};
  var title=new Label{Text="CENMParallel · Ký Token TC",Font=new Font(Font,FontStyle.Bold),AutoSize=true,Margin=new Padding(0,0,30,12)};
  head.Controls.Add(title);head.SetFlowBreak(title,true);
  head.Controls.AddRange(new Control[]{new Label{Text="Năm",AutoSize=true},year,new Label{Text="Số Chrome",AutoSize=true,Margin=new Padding(16,3,3,3)},count,new Label{Text="Phiên Audit: tự động",AutoSize=true,Margin=new Padding(16,3,12,3)},continueRun,readOnly,start,stop});layout.Controls.Add(head,0,0);
  layout.Controls.Add(overall,0,1);
  var card=new Panel{Dock=DockStyle.Fill,AutoScroll=true,BackColor=Color.White};card.Controls.Add(rows);layout.Controls.Add(card,0,2);
  foreach(float width in new float[]{18,20,27,17,10,8})rows.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,width));
  layout.Controls.Add(totals,0,3);
  var details=new Panel{Dock=DockStyle.Fill,BackColor=Color.White};var tools=new FlowLayoutPanel{Dock=DockStyle.Top,Height=40,Padding=new Padding(5)};
  var history=new Button{Text="Lịch sử / báo cáo",AutoSize=true};tools.Controls.AddRange(new Control[]{detailTitle,older,newest,history});log.BackColor=Color.White;log.BorderStyle=BorderStyle.None;details.Controls.Add(log);details.Controls.Add(tools);layout.Controls.Add(details,0,4);
  history.Click+=delegate{Directory.CreateDirectory(root);System.Diagnostics.Process.Start("explorer.exe",root);};
  older.Click+=delegate{RenderLog(Math.Max(0,pageEnd-100));};newest.Click+=delegate{if(selected!=null)RenderLog(selected.Messages.Count);};
  start.Click+=async delegate{await Run();};stop.Click+=delegate{RequestStop();};
  FormClosing+=delegate(object sender,FormClosingEventArgs e){if(running){e.Cancel=true;RequestStop();overall.Text="Đang dừng; chờ Chrome kết thúc thao tác trước khi đóng app.";}};

  browserTimer.Tick+=delegate{foreach(var session in sessions)if(session.Pid>0&&!session.Visible)CenmChromeWindows.SetOwnedVisible(session.Pid,session.Started,false,false);};browserTimer.Start();
  FormClosed+=delegate{browserTimer.Stop();browserTimer.Dispose();};
  ResetDashboard();
 }
 void RequestStop(){if(!running||cancelFile==null)return;try{File.WriteAllText(cancelFile,"");if(preparingSource&&ReleaseSource!=null)ReleaseSource();stop.Enabled=false;overall.Text="Đang dừng các Chrome…";}catch(Exception e){overall.Text=e.Message;}}
 void ResetDashboard(){sessions.Clear();selected=null;rows.SuspendLayout();while(rows.Controls.Count>0)rows.Controls[0].Dispose();rows.RowStyles.Clear();rows.RowStyles.Add(new RowStyle(SizeType.Absolute,38));rows.RowCount=1;
  int column=0;foreach(var title in new[]{"Phạm vi","Tiến độ trang","Số liệu","Trạng thái","Chrome","Chi tiết"})rows.Controls.Add(new Label{Text=title,AutoSize=true,Font=new Font(Font,FontStyle.Bold),Padding=new Padding(0,5,0,10)},column++,0);
  rows.ResumeLayout();log.Clear();older.Enabled=newest.Enabled=false;UpdateTotals();
 }
 SessionView AddSession(int index,int first,int last,int y){var s=new SessionView();sessions.Add(s);int row=rows.RowCount++;rows.RowStyles.Add(new RowStyle(SizeType.Absolute,75));
  rows.Controls.Add(new Label{Text="Chrome "+index+Environment.NewLine+"Tháng "+first+"–"+last+"/"+y,Dock=DockStyle.Fill,AutoSize=true},0,row);
  var progress=new Panel{Dock=DockStyle.Fill,Padding=new Padding(3,8,8,8)};progress.Controls.Add(s.Bar);progress.Controls.Add(s.ProgressCaption);rows.Controls.Add(progress,1,row);rows.Controls.Add(s.Counts,2,row);rows.Controls.Add(s.State,3,row);rows.Controls.Add(s.Browser,4,row);
  var detail=new Button{Text="Chi tiết",AutoSize=true};rows.Controls.Add(detail,5,row);detail.Click+=delegate{selected=s;detailTitle.Text="Chrome "+index+" · 100 dòng mỗi lần";RenderLog(s.Messages.Count);};
  s.Browser.Click+=delegate{bool show=!s.Visible;if(CenmChromeWindows.SetOwnedVisible(s.Pid,s.Started,show,show)){s.Visible=show;s.Browser.Text=show?"Ẩn Chrome":"Xem Chrome";}};
  if(selected==null){selected=s;detailTitle.Text="Chrome "+index+" · 100 dòng mỗi lần";}
  return s;
 }
 void Receive(SessionView s,string line){OnUi(delegate{
  string[] parts=line.Split(new[]{'|'},3);string kind=parts.Length==3&&parts[0]=="CENMAUDIT"?parts[1]:"EVENT";string text=kind=="EVENT"&&parts.Length!=3?line:parts[parts.Length-1];
  if(kind=="BROWSER") {var pair=text.Split('|');int pid;long ticks;if(pair.Length==2&&Int32.TryParse(pair[0],out pid)&&Int64.TryParse(pair[1],out ticks)&&pid>0&&ticks>0){s.Pid=pid;s.Started=ticks;s.Browser.Enabled=true;CenmChromeWindows.SetOwnedVisible(pid,ticks,false,false);}else if(text=="CLOSED"){s.Pid=0;s.Browser.Enabled=false;}return;}
  if(kind=="METER") {var values=text.Split('|');int[] n=new int[7];if(values.Length!=7)return;for(int i=0;i<7;i++)if(!Int32.TryParse(values[i],out n[i])||n[i]<0)return;
   s.DonePages=n[0];s.TotalPages=n[1];s.Files=n[2];s.Signed=n[3];s.Skipped=n[4];s.Failed=n[5];s.Empty=n[6];
   s.Bar.Style=s.TotalPages>0?ProgressBarStyle.Continuous:ProgressBarStyle.Marquee;s.Bar.Value=s.TotalPages>0?(int)Math.Min(100,100L*s.DonePages/s.TotalPages):0;
   s.ProgressCaption.Text=s.TotalPages>0?s.Bar.Value+"% · "+s.DonePages+"/"+s.TotalPages+" trang":"Đang tải danh sách…";
   s.Counts.Text="Hồ sơ: "+s.Files+" | Ký: "+s.Signed+Environment.NewLine+"Đã ký sẵn: "+s.Skipped+" | Lỗi: "+s.Failed+Environment.NewLine+"Không tệp: "+s.Empty;
   s.State.Text="Trang "+s.DonePages+"/"+s.TotalPages;UpdateTotals();return;
  }
  if(kind=="INCOMPLETE")s.Incomplete=true;
  if(kind=="STATUS"||kind=="ATTENTION"||kind=="ERROR"||kind=="INCOMPLETE"){s.State.Text=text;s.State.ForeColor=(kind=="ERROR"||kind=="INCOMPLETE")?Color.Firebrick:(kind=="ATTENTION"?Color.DarkOrange:Color.FromArgb(29,78,216));}
  bool atEnd=selected==s&&pageEnd>=s.Messages.Count;
  s.Messages.Add(text);if(s.Messages.Count>1000){s.Messages.RemoveRange(0,100);if(selected==s)pageEnd=Math.Max(0,pageEnd-100);}
  if(atEnd)RenderLog(s.Messages.Count);else if(selected==s)newest.Enabled=true;
 });}
 void Finish(SessionView s,int code){OnUi(delegate{s.Finished=true;s.Pid=0;s.Browser.Enabled=false;s.Bar.Style=ProgressBarStyle.Continuous;
  bool complete=code==0&&!s.Incomplete;s.State.Text=complete?"Hoàn tất":(File.Exists(cancelFile??"")?"Đã dừng":"Có lỗi · xem chi tiết");s.State.ForeColor=complete?Color.SeaGreen:Color.Firebrick;if(complete){s.Bar.Value=100;s.ProgressCaption.Text="100% · Hoàn tất";}UpdateTotals();});}
 void UpdateTotals(){int docs=0,signed=0,skipped=0,failed=0,finished=0;foreach(var s in sessions){docs+=s.Files;signed+=s.Signed;skipped+=s.Skipped;failed+=s.Failed;if(s.Finished)finished++;}totals.Text="Hồ sơ: "+docs+"   |   Đã ký: "+signed+"   |   Đã ký sẵn: "+skipped+"   |   Tệp lỗi: "+failed+"   |   Chrome kết thúc: "+finished+"/"+sessions.Count;}
 void RenderLog(int end){if(selected==null)return;pageEnd=Math.Min(end,selected.Messages.Count);int first=Math.Max(0,pageEnd-100);log.Lines=selected.Messages.GetRange(first,pageEnd-first).ToArray();older.Enabled=first>0;newest.Enabled=pageEnd<selected.Messages.Count;}
}
