using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;

[assembly: AssemblyTitle("CENMAudit")]
[assembly: AssemblyProduct("CENMAudit")]
[assembly: AssemblyDescription("Ký Token TC hồ sơ công chứng trên CENM")]
[assembly: AssemblyVersion("1.10.14.0")]
[assembly: AssemblyFileVersion("1.10.14.0")]

internal sealed partial class AuditLauncher : Form
{
    private static readonly Color Ink = Color.FromArgb(30, 41, 59);
    private static readonly Color Muted = Color.FromArgb(100, 116, 139);
    private static readonly Color Blue = Color.FromArgb(29, 78, 216);
    private static readonly Color Border = Color.FromArgb(203, 213, 225);
    private readonly NumericUpDown fromYear = new NumericUpDown();
    private readonly NumericUpDown toYear = new NumericUpDown();
    private readonly NumericUpDown sessionCount = new NumericUpDown { Minimum = 1, Maximum = 12, Value = 12, Width = 48, AccessibleName = "Số phần ký" };
    private readonly TextBox reportPath = new TextBox();
    private readonly TextBox username = new TextBox { Dock = DockStyle.Fill, AccessibleName = "Tài khoản CENM" };
    private bool officeIdentity;

    internal void UseOfficeIdentity(string account, string secret)
    {
        if (String.IsNullOrWhiteSpace(account) || String.IsNullOrEmpty(secret)) throw new ArgumentException("Missing Office login.");
        officeIdentity = true;
        username.Text = account;
        password.Text = secret;
        remember.Checked = true;
        loginCard.Visible = false;
        var parent = loginCard.Parent as TableLayoutPanel;
        if (parent != null) parent.RowStyles[parent.GetRow(loginCard)] = new RowStyle(SizeType.Absolute, 0);
        ActiveControl = fromDate;
        FormClosed += delegate { password.Clear(); username.Clear(); };
    }
    private readonly TextBox password = new TextBox { Dock = DockStyle.Fill, AccessibleName = "Mật khẩu CENM", UseSystemPasswordChar = true };
    private readonly CheckBox remember = new CheckBox { Text = "Ghi nhớ đăng nhập", AutoSize = true, Anchor = AnchorStyles.Left };
    private readonly RadioButton sign = new RadioButton { Text = "Ký Token (TC) · Bỏ qua tệp đã ký", Checked = true, AutoSize = true };
    private readonly TextBox tokenPin = new TextBox { Dock = DockStyle.Fill, AccessibleName = "PIN USB Token Viettel", UseSystemPasswordChar = true, Enabled = false };
    private readonly CheckBox rememberPin = new CheckBox { Text = "Ghi nhớ PIN", AutoSize = true, Anchor = AnchorStyles.Left };
    private readonly Button fillPin = new Button { Text = "Điền PIN", Enabled = false, AutoSize = true };
    private readonly Button browse = new Button { Text = "Chọn nơi lưu", AutoSize = true };
    private readonly Button start = new Button { Text = "Bắt đầu ký", AutoSize = true };
    private readonly Button cancel = new Button { Text = "Dừng", Enabled = false, AutoSize = true };
    private readonly Button showChrome = new Button { Text = "Xem trình duyệt", Enabled = false, AutoSize = true };
    private readonly Button openReport = new Button { Text = "Mở báo cáo", Enabled = false, AutoSize = true };
    private readonly Button history = new Button { Text = "Lịch sử ký", AutoSize = true };
    private readonly Button retrySigning = new Button { Text = "Chạy lại phần này", AutoSize = true, Visible = false };
    private readonly Button olderLog = new Button { Text = "100 dòng trước", AutoSize = true, Visible = false };
    private readonly Button newestLog = new Button { Text = "Mới nhất", AutoSize = true, Visible = false };
    private int logPageEnd;
    private readonly Label status = new Label { AutoEllipsis = true, Dock = DockStyle.Fill, Height = 30, Text = "Sẵn sàng" };
    private readonly RichTextBox log = new RichTextBox { ReadOnly = true, ScrollBars = RichTextBoxScrollBars.Vertical, Dock = DockStyle.Fill,
        BorderStyle = BorderStyle.None, BackColor = Color.White, DetectUrls = false };
    private readonly System.Windows.Forms.Timer chromeTimer = new System.Windows.Forms.Timer { Interval = 400 };
    private readonly Panel sessionsPanel = new Panel { Dock = DockStyle.Fill, AutoScroll = true, Visible = false };
    private readonly TableLayoutPanel sessionsTable = new TableLayoutPanel { Dock = DockStyle.Top, AutoSize = true, ColumnCount = 4 };
    private readonly List<SigningSession> signingSessions = new List<SigningSession>();
    private SigningSession selectedSession;
    private AuditHistoryDialog runningHistory;
    private FlowLayoutPanel headerPanel;
    private TableLayoutPanel loginCard;
    private TableLayoutPanel scopeCard;
    private TableLayoutPanel resultsCard;
    private FlowLayoutPanel pinActions;
    private FlowLayoutPanel runActions;

    private sealed class SigningSession
    {
        public readonly ProgressBar Bar = new ProgressBar { Dock = DockStyle.Fill, Height = 16 };
        public readonly Label Counts = new Label { Dock = DockStyle.Fill, AutoSize = true, TextAlign = ContentAlignment.MiddleLeft };
        public readonly Button Details = new Button { Text = "Xem", Size = new Size(66, 23), Margin = new Padding(3, 1, 3, 1) };
        public readonly List<KeyValuePair<string, bool>> Messages = new List<KeyValuePair<string, bool>>();
        public string Summary = "Đang chờ";
        public int ProcessId;
        public long StartedAt;
        public bool Visible;
        public bool Finished;
        public bool RetryNeeded;
        public string FailureReason;
        public int FirstYear, LastYear, FirstMonth, LastMonth;
        public string Range;
    }
    private string cancelFile;
    private string pinRequestFile;
    private bool pinShortcutRegistered;
    private const int PinShortcutId = 0x5049;
    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool RegisterHotKey(IntPtr window, int id, uint modifiers, uint key);
    [DllImport("user32.dll")]
    private static extern bool UnregisterHotKey(IntPtr window, int id);
    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();
    private string completedReport;
    private bool running;
    private int chromeProcess;
    private long chromeStartedAt;
    private bool chromeVisible;
    private string appData { get { return historyStore.Root; } }
    private string CredentialFile { get { return Path.Combine(appData, "login.dat"); } }
    private string TokenPinFile { get { return Path.Combine(appData, "token-pin.dat"); } }
    private readonly AuditHistoryStore historyStore = new AuditHistoryStore(Assembly.GetExecutingAssembly().Location);

    [STAThread]
    private static int Main()
    {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        using (var mutex = new Mutex(false, @"Local\CENMAudit"))
        {
            try { if (!mutex.WaitOne(0)) { MessageBox.Show("CENMAudit đang mở.", "CENMAudit"); return 2; } }
            catch (AbandonedMutexException) { }
            try { Application.Run(new AuditLauncher()); }
            catch (Exception error) { MessageBox.Show("Không mở được CENMAudit:\r\n" + error.Message, "CENMAudit", MessageBoxButtons.OK, MessageBoxIcon.Error); return 1; }
            finally { mutex.ReleaseMutex(); }
        }
        return 0;
    }

    private AuditLauncher()
    {
        historyStore.ImportBundledReports(Assembly.GetExecutingAssembly());
        Text = "CENMAudit — Kiểm tra hồ sơ công chứng";
        StartPosition = FormStartPosition.CenterScreen;
        AutoScaleMode = AutoScaleMode.Font;
        Font = new Font("Segoe UI", 10);
        MinimumSize = new Size(780, 700);
        Rectangle desktop = Screen.PrimaryScreen.WorkingArea;
        Size = new Size(Math.Min(1050, desktop.Width), Math.Min(780, desktop.Height));
        BackColor = Color.FromArgb(243, 246, 250);
        ForeColor = Ink;

        fromYear.Minimum = toYear.Minimum = 1900;
        fromYear.Maximum = toYear.Maximum = 9999;
        fromYear.Value = toYear.Value = DateTime.Today.Year;
        fromYear.Width = toYear.Width = 88;
        fromYear.AccessibleName = "Từ năm";
        toYear.AccessibleName = "Đến năm";
        reportPath.Dock = DockStyle.Fill;
        reportPath.AccessibleName = "Nơi lưu báo cáo CSV";
        reportPath.Text = NewReportPath(DefaultReportDirectory(), "CENMAudit-");

        Controls.Add(BuildLayout());
        olderLog.Click += delegate { RenderSessionLog(Math.Max(0, logPageEnd - 100)); };
        newestLog.Click += delegate { if (selectedSession != null) RenderSessionLog(selectedSession.Messages.Count); };
        sign.CheckedChanged += delegate
        {
            tokenPin.Enabled = sign.Checked && !running;
            start.Text = sign.Checked ? "Bắt đầu ký" : "Bắt đầu kiểm tra";
            if (!sign.Checked && !rememberPin.Checked) tokenPin.Clear();
        };
        showChrome.Click += delegate { ToggleChrome(); };
        chromeTimer.Tick += delegate
        {
            foreach(var readerService in configuredReaderServices)readerService.HideWindows();
            if (chromeProcess != 0 && !chromeVisible) CenmChromeWindows.SetOwnedVisible(chromeProcess, chromeStartedAt, false, false);
            foreach (SigningSession session in signingSessions)
                if (session.ProcessId != 0 && !session.Visible)
                    CenmChromeWindows.SetOwnedVisible(session.ProcessId, session.StartedAt, false, false);
        };
        Disposed += delegate { chromeTimer.Dispose(); };
        LoadCredentials();
        LoadTokenPin();
        rememberPin.CheckedChanged += delegate
        {
            if (rememberPin.Checked) return;
            try { File.Delete(TokenPinFile); }
            catch (Exception)
            {
                rememberPin.Checked = true;
                status.Text = "Không xóa được PIN Viettel đã lưu.";
            }
        };
        remember.CheckedChanged += delegate
        {
            if (remember.Checked) return;
            try { File.Delete(CredentialFile); }
            catch (Exception error)
            {
                remember.Checked = true;
                status.Text = "Không xóa được thông tin đăng nhập đã lưu.";
                AppendLog(error.Message);
            }
        };
        ActiveControl = username;
        browse.Click += ChooseReport;
        start.Click += delegate { RunAudit(null); };
        retrySigning.Click += delegate
        {
            if (!running && selectedSession != null && selectedSession.RetryNeeded)
                RunAudit(null, NewReportPath(Path.GetDirectoryName(completedReport ?? reportPath.Text), "CENMAudit-ChayLai-"), selectedSession);
        };
        history.Click += OpenHistory;
        cancel.Click += delegate { RequestCancellation(); };
        fillPin.Click += delegate { RequestPinEntry(IntPtr.Zero); };
        openReport.Click += delegate
        {
            try { Process.Start(new ProcessStartInfo(completedReport) { UseShellExecute = true }); }
            catch (Exception error) { status.Text = "Không mở được báo cáo."; AppendLog(error.Message); }
        };
        FormClosing += delegate(object sender, FormClosingEventArgs args)
        {
            if (!running) return;
            args.Cancel = true;
            RequestCancellation();
        };
        BuildUnifiedTabs();
        InitializeProgressPreview();
        InitializeRetryControls();
    }

    private TableLayoutPanel BuildLayout()
    {
        var layout = new TableLayoutPanel { Dock = DockStyle.Fill, Padding = new Padding(24, 16, 24, 16), ColumnCount = 1, RowCount = 5 };
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        for (int row = 0; row < 4; row++) layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));

        var header = headerPanel = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, Margin = new Padding(0, 0, 0, 8), FlowDirection = FlowDirection.TopDown, WrapContents = false };
        header.Controls.Add(new Label { Text = "Kiểm tra hồ sơ CENM", AutoSize = true, Font = new Font(Font.FontFamily, 22, FontStyle.Bold), Margin = new Padding(0, 0, 0, 3) });
        header.Controls.Add(new Label { Text = "Ký tệp chưa có chữ ký TC, lưu tiến độ và xác nhận chữ ký trên CENM.", AutoSize = true, ForeColor = Muted, Margin = new Padding(1, 0, 0, 0) });
        layout.Controls.Add(header, 0, 0);

        var login = loginCard = CreateCard(3, 3);
        login.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 39));
        login.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 38));
        login.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 23));
        login.RowStyles[2] = new RowStyle(SizeType.Absolute, 32);
        var loginTitle = SectionTitle("Thông tin đăng nhập");
        login.Controls.Add(loginTitle, 0, 0);
        login.SetColumnSpan(loginTitle, 3);
        login.Controls.Add(FieldLabel("Tài khoản"), 0, 1);
        login.Controls.Add(FieldLabel("Mật khẩu"), 1, 1);
        username.Margin = password.Margin = new Padding(0, 2, 14, 0);
        login.Controls.Add(username, 0, 2);
        login.Controls.Add(password, 1, 2);
        login.Controls.Add(remember, 2, 2);
        layout.Controls.Add(login, 0, 1);

        var scope = scopeCard = CreateCard(1, 3);
        scope.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        var years = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, Margin = new Padding(0, 0, 0, 6) };
        Label scopeTitle = SectionTitle("Thiết lập kiểm tra");
        scopeTitle.Margin = new Padding(0, 4, 18, 0);
        years.Controls.AddRange(new Control[] {
            scopeTitle,
            new Label { Text = "Từ ngày", AutoSize = true, Margin = new Padding(0, 6, 8, 0) }, fromDate,
            dateRange,
            new Label { Text = "Đến ngày", AutoSize = true, Margin = new Padding(12, 6, 8, 0) }, toDate
        });
        scope.Controls.Add(years, 0, 0);

        var token = new TableLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, ColumnCount = 3, RowCount = 2, Margin = new Padding(0, 0, 0, 7) };
        token.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        token.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        token.ColumnStyles.Add(new ColumnStyle(SizeType.Absolute, 155));
        var modes = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, WrapContents = false, Margin = new Padding(0, 0, 0, 5) };
        sign.Margin = new Padding(0, 3, 0, 3);
        modes.Controls.AddRange(new Control[] { sign });
        token.Controls.Add(modes, 0, 0);
        token.SetColumnSpan(modes, 3);
        pinActions = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, WrapContents = false, Margin = new Padding(0) };
        pinActions.Controls.AddRange(new Control[] { rememberPin, fillPin });
        token.Controls.Add(pinActions, 0, 1);
        token.Controls.Add(FieldLabel("PIN Viettel (tùy chọn)"), 1, 1);
        token.Controls.Add(tokenPin, 2, 1);
        scope.Controls.Add(token, 0, 1);

        var report = new TableLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, ColumnCount = 3, Margin = new Padding(0) };
        report.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        report.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        report.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        report.Controls.Add(FieldLabel("Báo cáo CSV"), 0, 0);
        report.Controls.Add(reportPath, 1, 0);
        StyleButton(browse, 105, false);
        browse.Margin = new Padding(8, 0, 0, 0);
        report.Controls.Add(browse, 2, 0);
        scope.Controls.Add(report, 0, 2);
        layout.Controls.Add(scope, 0, 2);

        var actions = runActions = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, Margin = new Padding(0, 0, 0, 12) };
        StyleButton(start, 151, true);
        StyleButton(cancel, 86, false);
        StyleButton(showChrome, 123, false);
        StyleButton(openReport, 126, false);
        StyleButton(history, 139, false);
        StyleButton(retrySigning, 145, false);
        actions.Controls.AddRange(new Control[] { start, cancel, showChrome, openReport, history, retrySigning });
        layout.Controls.Add(actions, 0, 3);

        var results = resultsCard = CreateCard(1, 4);
        results.AutoSize = false;
        results.Margin = new Padding(0);
        results.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        results.RowStyles[2] = new RowStyle(SizeType.Absolute, 0);
        results.RowStyles[3] = new RowStyle(SizeType.Percent, 100);
        results.Controls.Add(SectionTitle("Tiến độ và kết quả"), 0, 0);
        status.BackColor = Color.FromArgb(239, 246, 255);
        status.ForeColor = Blue;
        status.TextAlign = ContentAlignment.MiddleLeft;
        status.Padding = new Padding(9, 0, 9, 0);
        status.Margin = new Padding(0, 0, 0, 8);
        var statusBar = new TableLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, ColumnCount = 3, Margin = new Padding(0) };
        statusBar.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        statusBar.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        statusBar.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        statusBar.Controls.Add(status, 0, 0);
        statusBar.Controls.Add(olderLog, 1, 0);
        statusBar.Controls.Add(newestLog, 2, 0);
        results.Controls.Add(statusBar, 0, 1);
        log.Margin = new Padding(3, 0, 0, 0);
        log.ForeColor = Ink;
        sessionsTable.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        sessionsTable.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 30));
        sessionsTable.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 70));
        sessionsTable.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        sessionsPanel.Controls.Add(sessionsTable);
        results.Controls.Add(sessionsPanel, 0, 2);
        results.Controls.Add(log, 0, 3);
        layout.Controls.Add(results, 0, 4);
        return layout;
    }

    private void UpdateSigningLayout(bool showMonths)
    {
        bool compact = running && showMonths;
        headerPanel.Visible = loginCard.Visible = scopeCard.Visible = !compact;
        if (officeIdentity) loginCard.Visible = false;
        Control pinActionsParent = compact ? runActions : pinActions;
        if (fillPin.Parent != pinActionsParent) pinActionsParent.Controls.Add(fillPin);
        sessionsPanel.Visible = showMonths;
        resultsCard.RowStyles[2].SizeType = showMonths ? SizeType.Percent : SizeType.Absolute;
        resultsCard.RowStyles[2].Height = showMonths ? 100 : 0;
        resultsCard.RowStyles[3].SizeType = showMonths ? SizeType.Absolute : SizeType.Percent;
        resultsCard.RowStyles[3].Height = showMonths ? (selectedSession == null ? 0 : 110) : 100;
    }

    private static TableLayoutPanel CreateCard(int columns, int rows)
    {
        var card = new TableLayoutPanel { Dock = DockStyle.Fill, AutoSize = true, ColumnCount = columns, RowCount = rows,
            BackColor = Color.White, Margin = new Padding(0, 0, 0, 10), Padding = new Padding(16, 8, 16, 8) };
        for (int row = 0; row < rows; row++) card.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        return card;
    }

    private Label SectionTitle(string text)
    {
        return new Label { Text = text, Font = new Font(Font.FontFamily, 12, FontStyle.Bold), AutoSize = true, Margin = new Padding(0, 0, 0, 8) };
    }

    private static Label FieldLabel(string text)
    {
        return new Label { Text = text, AutoSize = true, Anchor = AnchorStyles.Left, Margin = new Padding(0, 0, 8, 0) };
    }

    private static void StyleButton(Button button, int width, bool primary)
    {
        button.AutoSize = false;
        button.Size = new Size(width, 34);
        button.Margin = new Padding(0, 0, 8, 0);
        button.FlatStyle = FlatStyle.Flat;
        button.FlatAppearance.BorderColor = primary ? Blue : Border;
        button.FlatAppearance.MouseOverBackColor = primary ? Color.FromArgb(30, 64, 175) : Color.FromArgb(239, 246, 255);
        button.BackColor = primary ? Blue : Color.White;
        button.ForeColor = primary ? Color.White : Ink;
        button.UseVisualStyleBackColor = false;
    }

    private void LoadCredentials()
    {
        if (!File.Exists(CredentialFile)) return;
        byte[] clear = null;
        try
        {
            clear = ProtectedData.Unprotect(File.ReadAllBytes(CredentialFile), null, DataProtectionScope.CurrentUser);
            string[] fields = Encoding.UTF8.GetString(clear).Split(new[] { '\n' }, 2);
            if (fields.Length != 2 || fields[0].Length == 0 || fields[1].Length == 0)
                throw new InvalidDataException("Thông tin đăng nhập đã lưu không hợp lệ.");
            username.Text = fields[0];
            password.Text = fields[1];
            remember.Checked = true;
        }
        catch (Exception error)
        {
            status.Text = "Không đọc được mật khẩu đã lưu. Hãy nhập lại.";
            AppendLog(error.Message);
        }
        finally { if (clear != null) Array.Clear(clear, 0, clear.Length); }
    }

    private void SaveCredentials(string account, string secret)
    {
        if (officeIdentity) return;
        if (!remember.Checked) { File.Delete(CredentialFile); return; }
        SaveProtectedText(CredentialFile, account + "\n" + secret);
    }

    private void LoadTokenPin()
    {
        if (!File.Exists(TokenPinFile)) return;
        rememberPin.Checked = true;
        byte[] clear = null;
        try
        {
            clear = ProtectedData.Unprotect(File.ReadAllBytes(TokenPinFile), null, DataProtectionScope.CurrentUser);
            string pin = Encoding.UTF8.GetString(clear);
            if (pin.Length == 0 || pin.IndexOfAny(new[] { '\r', '\n' }) >= 0)
                throw new InvalidDataException();
            tokenPin.Text = pin;
        }
        catch (Exception) { status.Text = "Không đọc được PIN Viettel đã lưu. Hãy nhập lại."; }
        finally { if (clear != null) Array.Clear(clear, 0, clear.Length); }
    }

    private static void SaveProtectedText(string path, string text)
    {
        byte[] clear = Encoding.UTF8.GetBytes(text);
        string temporary = path + "." + Guid.NewGuid().ToString("N");
        try
        {
            File.WriteAllBytes(temporary, ProtectedData.Protect(clear, null, DataProtectionScope.CurrentUser));
            if (File.Exists(path)) File.Replace(temporary, path, null);
            else File.Move(temporary, path);
        }
        finally
        {
            Array.Clear(clear, 0, clear.Length);
            File.Delete(temporary);
        }
    }

    private string DefaultReportDirectory()
    {
        return historyStore.ReportDirectory;
    }

    private static string NewReportPath(string directory, string prefix)
    {
        string name = prefix + DateTime.Now.ToString("yyyyMMdd-HHmmss");
        string path = Path.Combine(directory, name + ".csv");
        for (int suffix = 2; File.Exists(path); suffix++)
            path = Path.Combine(directory, name + "-" + suffix + ".csv");
        return path;
    }

    private void ChooseReport(object sender, EventArgs args)
    {
        using (var dialog = new SaveFileDialog {
            Filter = "Báo cáo CSV (*.csv)|*.csv", DefaultExt = "csv",
            InitialDirectory = Path.GetDirectoryName(reportPath.Text), FileName = Path.GetFileName(reportPath.Text)
        })
        {
            if (dialog.ShowDialog(this) == DialogResult.OK) reportPath.Text = dialog.FileName;
        }
    }

    private string[] RecentReports()
    {
        return historyStore.RecentReports().ToArray();
    }

    private string RememberReport(string path)
    {
        return historyStore.ImportReport(path);
    }

    private void OpenHistory(object sender, EventArgs args)
    {
        if (runningHistory != null) { runningHistory.Activate(); return; }
        try
        {
            var reports = RecentReports();
            if (running)
            {
                runningHistory = new AuditHistoryDialog(reports, true, RememberReport){RefreshReports=RecentReports};
                var window=runningHistory;
                runningHistory.FormClosed += delegate { runningHistory = null;if(window.DialogResult==DialogResult.OK)StartHistoryRetry(window.SelectedDossiers); };
                runningHistory.Show(this);
                return;
            }
            using (var dialog = new AuditHistoryDialog(reports, true, RememberReport){RefreshReports=RecentReports})
            {
                if (dialog.ShowDialog(this) != DialogResult.OK) return;
                try { if(File.Exists(dialog.SourcePath))RememberReport(dialog.SourcePath); }
                catch (Exception error) { AppendLog("Không cập nhật được lịch sử báo cáo. " + error.Message); }
                StartHistoryRetry(dialog.SelectedDossiers);
            }
        }
        catch (Exception error) { status.Text = error.Message; AppendLog(error.Message); }
    }

    private async Task RunAuditAsync(AuditHistoryRow[] selection, string retryReport = null, SigningSession retry = null,bool confirmed=false)
    {
        string output;
        string account = username.Text.Trim();
        string secret = password.Text;
        bool signFiles = true;
        resumeCurrentRun=resumeProgress.Checked && selection==null;
        string pin = signFiles ? tokenPin.Text : "";
        try
        {
            if (String.IsNullOrWhiteSpace(account) || String.IsNullOrEmpty(secret))
                throw new ArgumentException("Hãy nhập tài khoản và mật khẩu CENM.");
            if(selection!=null&&selection.Any(row=>!String.IsNullOrEmpty(row.AccountKey)&&!String.Equals(row.AccountKey,AuditResumeStore.AccountKey(account),StringComparison.OrdinalIgnoreCase)))throw new ArgumentException("Lịch sử đã chọn thuộc tài khoản khác; chưa mở lượt ký.");
            if (account.IndexOfAny(new[] { '\r', '\n' }) >= 0 || secret.IndexOfAny(new[] { '\r', '\n' }) >= 0)
                throw new ArgumentException("Tài khoản và mật khẩu phải nằm trên một dòng.");
            if (pin.IndexOfAny(new[] { '\r', '\n' }) >= 0)
                throw new ArgumentException("PIN USB Token phải nằm trên một dòng.");
            if (signFiles && pin.Length > 0 && PinPermissions.YtsBlocksPinInput())
                throw new ArgumentException("YTS.Plugin vẫn chạy quyền Administrator. Thoát hẳn YTS ở khay hệ thống, mở lại YTS.Plugin bình thường rồi bấm Bắt đầu ký. Audit giữ quyền thường.");
            if (retry == null && selection == null && dateRange.Checked && fromDate.Value.Date>toDate.Value.Date) throw new ArgumentException("Từ ngày phải nhỏ hơn hoặc bằng Đến ngày.");
            string destination = retryReport ?? reportPath.Text;
            if (String.IsNullOrWhiteSpace(destination)) throw new ArgumentException("Hãy chọn nơi lưu báo cáo.");
            output = Path.GetFullPath(destination.Trim());
            if (!String.Equals(Path.GetExtension(output), ".csv", StringComparison.OrdinalIgnoreCase))
                throw new ArgumentException("Tên báo cáo phải có đuôi .csv.");
            if (!Directory.Exists(Path.GetDirectoryName(output))) throw new ArgumentException("Thư mục lưu báo cáo chưa có.");
            if (File.Exists(output)) throw new ArgumentException("Báo cáo đã tồn tại. Hãy chọn tên mới.");
        }
        catch (Exception error) {
            status.Text = error.Message;AppendLog(error.Message,true);
            if(Visible&&error.Message.StartsWith("YTS.Plugin",StringComparison.Ordinal))MessageBox.Show(this,
                "YTS.Plugin còn chạy quyền Administrator nên Windows chặn tự nhập PIN.\r\n\r\n"+
                "1. Tìm biểu tượng YTS ở khay cạnh đồng hồ (có thể trong dấu ^), chọn Thoát/Exit. Đóng hộp PIN chưa phải thoát YTS.\r\n"+
                "2. Mở lại YTS.Plugin bình thường.\r\n3. Giữ Audit chạy quyền thường rồi bấm Bắt đầu ký.\r\n\r\nLượt ký chưa được mở, tiến độ đã lưu vẫn giữ nguyên.",
                "Cần mở lại YTS cùng mức quyền",MessageBoxButtons.OK,MessageBoxIcon.Information);
            return;
        }

        SaveRunSettings();
        ResetReaders(signFiles && selection==null);
        cancelFile = Path.Combine(appData, "cancel-" + Guid.NewGuid().ToString("N"));
        retryRequestFile=cancelFile+".retry";
        pinRequestFile = cancelFile + ".pin-request";
        bool customDateScope=retry==null&&selection==null;
        DateTime scopeEnd=dateRange.Checked?toDate.Value.Date:fromDate.Value.Date;
        string exactDateForRun=customDateScope&&fromDate.Value.Date==scopeEnd?fromDate.Value.ToString("yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture):null;
        string fromDateForRun=customDateScope&&exactDateForRun==null?fromDate.Value.ToString("yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture):null;
        string toDateForRun=fromDateForRun!=null?scopeEnd.ToString("yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture):null;
        int firstYear = customDateScope?fromDate.Value.Year:retry != null ? retry.FirstYear : selection.Min(row => row.Year);
        int lastYear = retry != null ? retry.LastYear : selection == null ? (int)toYear.Value : selection.Max(row => row.Year);
        int sessions = retry == null && signFiles && selection == null ? (int)sessionCount.Value : 1;
        if(customDateScope){lastYear=scopeEnd.Year;sessions=1;}
        string signingScope = retry != null ? "các tệp đính kèm trong kỳ " + retry.Range : selection == null
            ? String.Format("các tệp đính kèm trong khoảng {0}–{1}", firstYear, lastYear)
            : String.Format("các tệp đính kèm của {0} hồ sơ đã chọn", selection.Length);
        if(multiBrowser.Checked&&retry==null&&selection==null)signingScope=String.Join("; ",browserPlan.Where(l=>l.Enabled&&l.Role=="Ký TC").Select(l=>l.Label+String.Format(" (tháng {0}–{1})",l.FirstMonth,l.LastMonth)));
        if(customDateScope)signingScope=exactDateForRun!=null?"hồ sơ trong ngày "+fromDate.Value.ToString("dd/MM/yyyy",System.Globalization.CultureInfo.InvariantCulture):"hồ sơ từ "+fromDate.Value.ToString("dd/MM/yyyy",System.Globalization.CultureInfo.InvariantCulture)+" đến "+scopeEnd.ToString("dd/MM/yyyy",System.Globalization.CultureInfo.InvariantCulture);
        if (signFiles && !confirmed && MessageBox.Show(this,
            "Ký Token (TC) trên CENM cho " + signingScope + "?\r\n\r\n" +
            "Lượt này ký Token TC cho tệp chưa ký và xác nhận kết quả đã lưu trên CENM.\r\n" +
            (multiBrowser.Checked ? "Mỗi tiến trình chạy phạm vi và nhiệm vụ đã cấu hình; cùng lưu tiến độ trong Audit.\r\n" : sessions > 1 ? "Audit sẽ chạy lần lượt các phần hồ sơ qua một trình duyệt tại một thời điểm.\r\n" : "") +
            "Trong lượt này, Trình duyệt của Audit sẽ cho phép hcm.cenm.vn kết nối với phần mềm USB Token trên máy.",
            "Xác nhận ký số", MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes) return;
        running = true;
        UpdateDateMode();
        multiBrowser.Enabled=false;
        resumeProgress.Enabled=false;
        retrySigning.Enabled = false;
        singleBrowser.Enabled=false;
        chromeVisible = false;
        ClearBrowser();
        chromeTimer.Start();
        sessionCount.Enabled = fromYear.Enabled = toYear.Enabled = reportPath.Enabled = browse.Enabled = start.Enabled = openReport.Enabled =
            username.Enabled = password.Enabled = remember.Enabled = sign.Enabled = tokenPin.Enabled = rememberPin.Enabled = false;
        KeepActiveHistoryInput(account,secret,pin);
        if (!rememberPin.Checked) tokenPin.Clear();
        if (!remember.Checked) password.Clear();
        cancel.Enabled = false;
        log.Clear();
        olderLog.Visible = newestLog.Visible = false;
        logPageEnd = 0;
        if (retry == null)
        {
            foreach (Control control in sessionsTable.Controls.Cast<Control>().ToArray()) control.Dispose();
            sessionsTable.RowStyles.Clear();
            sessionsTable.RowCount = 0;
            signingSessions.Clear();
            selectedSession = null;
            retrySigning.Visible = false;
        }
        else
        {
            retry.Messages.Clear();
            retry.Summary = retry.Counts.Text = "Đang mở trình duyệt";
            retry.Counts.ForeColor = Ink;
            retry.Bar.Value = 0;
            retry.FailureReason = null;
            retry.Finished = retry.RetryNeeded = false;
        }
        UpdateSigningLayout(retry != null || sessions > 1 || multiBrowser.Checked);
        showChrome.Visible = !sessionsPanel.Visible;
        status.Text = "Đang mở trình duyệt và đăng nhập CENM…";
        try
        {
            Directory.CreateDirectory(appData);
            try { SaveCredentials(account, secret); }
            catch (Exception error) { AppendLog("Không cập nhật được thông tin đăng nhập đã lưu. " + error.Message); }
            if (signFiles && rememberPin.Checked)
            {
                try
                {
                    if (pin.Length == 0) File.Delete(TokenPinFile);
                    else SaveProtectedText(TokenPinFile, pin);
                }
                catch (Exception) { AppendLog("Không cập nhật được PIN Viettel đã lưu."); }
            }
            cancel.Enabled = true;
            fillPin.Enabled = signFiles && pin.Length > 0;
            if (fillPin.Enabled)
            {
                pinShortcutRegistered = RegisterHotKey(Handle, PinShortcutId, 0x4006, (uint)Keys.F8);
                if (pinShortcutRegistered)
                    AppendLog("Nếu ô PIN Viettel còn trống, chọn ô PIN trong hộp thoại và nhấn Ctrl+Shift+F8.");
                else
                    AppendLog("Không đăng ký được phím Ctrl+Shift+F8. Có thể bấm Điền PIN trong CENMAudit.");
            }
            string ytsPinHash = signFiles && pin.Length > 0 ? ApproveYtsPinPlugin() : "";
            IProgress<string> progress = new Progress<string>(ShowProgress);
            int exitCode;
            if (retry != null)
            {
                IProgress<string> sessionProgress = new Progress<string>(line => ShowSigningSessionProgress(retry, line));
                exitCode = await Task.Run(() => RunWorker(appData, firstYear, lastYear, output, account, secret, signFiles, pin,
                    ytsPinHash, null, sessionProgress, retry.FirstMonth, retry.LastMonth, true));
                ShowSigningSessionProgress(retry, File.Exists(cancelFile) ? "STOPPED" : exitCode == 0 ? "DONE" : "FAILED");
            }
            else if (multiBrowser.Checked && selection==null && !customDateScope)
                exitCode = await RunMultiBrowserQueue(firstYear,lastYear,output,account,secret,pin,ytsPinHash);
            else if (sessions == 1)
                exitCode = await Task.Run(() => RunWorker(appData, firstYear, lastYear, output, account, secret, signFiles, pin, ytsPinHash, selection, progress, exactDate:exactDateForRun,dateFrom:fromDateForRun,dateTo:toDateForRun));
            else
                exitCode = await RunSigningQueue(firstYear, lastYear, sessions, output, account, secret, pin, ytsPinHash);
            status.Text = File.Exists(cancelFile) ? "Đã dừng kiểm tra." :
                signingSessions.Any(item => item.RetryNeeded) ? "Có phần chưa hoàn tất. Bấm Xem ở dòng đỏ rồi chọn Chạy lại phần này." :
                exitCode == 0 && File.Exists(output)
                    ? (signFiles ? "Đã chạy xong lượt ký. Có thể mở báo cáo CSV." : "Đã kiểm tra xong. Có thể mở báo cáo CSV.")
                    : "Lượt chạy dừng do lỗi. Xem nhật ký bên dưới.";
        }
        catch (Exception error)
        {
            if (retry != null)
            {
                ShowSigningSessionProgress(retry, "CENMAUDIT|INCOMPLETE|" + error.Message);
                ShowSigningSessionProgress(retry, "FAILED");
            }
            status.Text = "Không hoàn tất kiểm tra.";
            AppendLog(error.Message, true);
        }
        finally
        {
            chromeTimer.Stop();
            ClearBrowser();
            showChrome.Visible = !sessionsPanel.Visible;
            try { File.Delete(cancelFile); } catch (IOException error) { AppendLog(error.Message); }
            catch (UnauthorizedAccessException error) { AppendLog(error.Message); }
            try { File.Delete(pinRequestFile); } catch (IOException error) { AppendLog(error.Message); }
            catch (UnauthorizedAccessException error) { AppendLog(error.Message); }
            fillPin.Enabled = false;
            if (pinShortcutRegistered)
            {
                UnregisterHotKey(Handle, PinShortcutId);
                pinShortcutRegistered = false;
            }
            completedReport = output;
            openReport.Enabled = File.Exists(output);
            if (openReport.Enabled)
            {
                try { completedReport = RememberReport(output); }
                catch (Exception error) { AppendLog("Không cập nhật được lịch sử báo cáo. " + error.Message); }
                if (selection == null) reportPath.Text = NewReportPath(DefaultReportDirectory(), "CENMAudit-");
            }
            running = cancel.Enabled = false;
            resumeProgress.Enabled=true;
            multiBrowser.Enabled=false;singleBrowser.Enabled=true;
            UpdateSigningLayout(signingSessions.Count > 0);
            UpdateRetrySigningButton();
            sessionCount.Enabled = fromYear.Enabled = toYear.Enabled = reportPath.Enabled = browse.Enabled = start.Enabled =
                username.Enabled = password.Enabled = remember.Enabled = sign.Enabled = rememberPin.Enabled = true;
            tokenPin.Enabled = sign.Checked;
            sessionCount.Enabled=!multiBrowser.Checked;
            fromYear.Enabled=toYear.Enabled=!multiBrowser.Checked;
            UpdateDateMode();
            ClearActiveHistoryInput();
            ClearRetryControls();
            if(historyRetryBusy)SetHistoryTransitionControls(false);
        }
    }

    private string ApproveYtsPinPlugin()
    {
        string executable = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ProgramFilesX86), @"YTS.Plugin\YTS.Plugin.exe");
        if (!File.Exists(executable)) return "";
        string approval = Path.Combine(appData, "yts-pin-approval.dat");
        try
        {
            string hash;
            using (var sha = SHA256.Create())
            using (var stream = File.OpenRead(executable))
                hash = BitConverter.ToString(sha.ComputeHash(stream)).Replace("-", "");
            if (File.Exists(approval))
            {
                try
                {
                    byte[] data = ProtectedData.Unprotect(File.ReadAllBytes(approval), null, DataProtectionScope.CurrentUser);
                    if (Encoding.UTF8.GetString(data) == hash) return hash;
                }
                catch (CryptographicException) { }
            }
            if (MessageBox.Show(this,
                "Hộp PIN của CENM có thể do YTS.Plugin mở. Bản cài trên máy cần được xác nhận trước khi nhận PIN đã lưu.\r\n\r\n" +
                executable + "\r\n\r\nCho phép đúng bản cài này nhận PIN trong lúc ký CENM?",
                "Xác nhận plugin nhập PIN", MessageBoxButtons.YesNo, MessageBoxIcon.Question, MessageBoxDefaultButton.Button2) != DialogResult.Yes)
                return "";
            SaveProtectedText(approval, hash);
            return hash;
        }
        catch (Exception error)
        {
            AppendLog("Không xác nhận được bản cài YTS để tự nhập PIN. " + error.Message);
            return "";
        }
    }

    private sealed class ImmediateProgress : IProgress<string> {
        readonly Action<string> action; public ImmediateProgress(Action<string> action){this.action=action;} public void Report(string line){action(line);}
    }
    private async Task<int> RunSigningQueue(int firstYear,int lastYear,int sections,string output,
        string account,string secret,string pin,string ytsPinHash)
    {
        int months=(lastYear-firstYear+1)*12,totalJobs=sections==12?months:sections;
        var parts=new string[totalJobs];var views=new SigningSession[totalJobs];
        var pending=new List<Dictionary<string,object>>();var finished=new HashSet<int>();
        for(int i=0;i<totalJobs;i++){
            int first=i*months/totalJobs,last=(i+1)*months/totalJobs-1;
            int fy=firstYear+first/12,ly=firstYear+last/12,fm=first%12+1,lm=last%12+1;
            string range=first==last?String.Format("{0:D2}/{1}",fm,fy):String.Format("{0:D2}/{1}–{2:D2}/{3}",fm,fy,lm,ly);
            var session=views[i]=AddSigningSession(range);session.FirstYear=fy;session.LastYear=ly;session.FirstMonth=fm;session.LastMonth=lm;
            parts[i]=AuditResumeStore.Part(appData,account,true,fy,ly,fm,lm,resumeCurrentRun);
            if(resumeCurrentRun&&AuditResumeStore.Completed(parts[i],new ImmediateProgress(line=>ShowSigningSessionProgress(session,line)))){
                ShowSigningSessionProgress(session,"DONE");finished.Add(i);continue;
            }
            pending.Add(new Dictionary<string,object>{{"Index",i},{"FirstYear",fy},{"LastYear",ly},{"FirstMonth",fm},{"LastMonth",lm},{"ReportPath",parts[i]}});
        }
        int code=0;
        if(pending.Count>0){
            int active=Convert.ToInt32(pending[0]["Index"]);string browserLine=null;
            string queueFile=Path.Combine(appData,"queue-resume-"+Guid.NewGuid().ToString("N")+".json");
            File.WriteAllText(queueFile,new JavaScriptSerializer().Serialize(pending),new UTF8Encoding(true));
            IProgress<string> progress=new Progress<string>(line=>{
                if(line.StartsWith("CENMQUEUE|",StringComparison.Ordinal)){
                    string[] fields=line.Split('|');int index;
                    if(fields.Length!=3||!Int32.TryParse(fields[2],out index)||index<0||index>=views.Length)return;
                    if(fields[1]=="START"){
                        active=index;status.Text="Đang xử lý "+views[index].Range+" | Tiến độ được lưu tự động.";
                        if(browserLine!=null)ShowSigningSessionProgress(views[index],browserLine);
                    }else if(fields[1]=="DONE"){finished.Add(index);ShowSigningSessionProgress(views[index],"DONE");}
                    else if(fields[1]=="FAILED"){finished.Add(index);ShowSigningSessionProgress(views[index],"FAILED");}
                    return;
                }
                if(line.StartsWith("CENMAUDIT|BROWSER|",StringComparison.Ordinal))browserLine=line;
                ShowSigningSessionProgress(views[active],line);
            });
            try{
                status.Text="Đang tiếp tục các tháng còn lại qua một phiên CENM…";
                code=await Task.Run(()=>RunWorker(appData,firstYear,lastYear,parts[active],account,secret,true,pin,ytsPinHash,null,progress,1,12,true,true,queueFile));
            }finally{try{File.Delete(queueFile);}catch(IOException){}}
            foreach(var item in pending){int index=Convert.ToInt32(item["Index"]);if(!finished.Contains(index))ShowSigningSessionProgress(views[index],File.Exists(cancelFile)?"STOPPED":"FAILED");}
        }
        string[] reports=parts.Where(File.Exists).ToArray();
        if(reports.Length>0){
            using(var writer=new StreamWriter(new FileStream(output,FileMode.CreateNew,FileAccess.Write),new UTF8Encoding(true))){
                string header=null;var buffer=new char[8192];
                foreach(string report in reports)using(var reader=new StreamReader(report)){
                    string current=reader.ReadLine();if(current==null)continue;
                    if(header==null){header=current;writer.WriteLine(header);}else if(header!=current)throw new InvalidDataException("Các báo cáo có cột khác nhau.");
                    int read;while((read=reader.Read(buffer,0,buffer.Length))>0)writer.Write(buffer,0,read);
                }
            }
        }
        return code==0&&!File.Exists(cancelFile)&&reports.Length==totalJobs&&!views.Any(s=>s.RetryNeeded)?0:1;
    }
    private SigningSession AddSigningSession(string range)
    {
        var session = new SigningSession { Range = range };
        signingSessions.Add(session);
        int row = sessionsTable.RowCount++;
        sessionsTable.Controls.Add(new Label { Text = range, AutoSize = true, Anchor = AnchorStyles.Left }, 0, row);
        sessionsTable.Controls.Add(session.Bar, 1, row);
        sessionsTable.Controls.Add(session.Counts, 2, row);
        sessionsTable.Controls.Add(session.Details, 3, row);
        session.Counts.Text = session.Summary;
        session.Details.Click += delegate
        {
            if (selectedSession != null)
            {
                selectedSession.Details.Text = "Xem";
                selectedSession.Visible = false;
                if (selectedSession.ProcessId != 0)
                    CenmChromeWindows.SetOwnedVisible(selectedSession.ProcessId, selectedSession.StartedAt, false, false);
            }
            selectedSession = selectedSession == session ? null : session;
            UpdateSigningLayout(true);
            UpdateRetrySigningButton();
            log.Clear();
            olderLog.Visible = newestLog.Visible = selectedSession != null;
            if (selectedSession == null) return;
            session.Details.Text = "Ẩn";
            session.Visible = true;
            if (session.ProcessId != 0)
                CenmChromeWindows.SetOwnedVisible(session.ProcessId, session.StartedAt, true, true);
            RenderSessionLog(session.Messages.Count);
        };
        return session;
    }

    private void UpdateRetrySigningButton()
    {
        retrySigning.Visible = selectedSession != null && selectedSession.RetryNeeded;
        retrySigning.Enabled = retrySigning.Visible && !running;
    }

    private void ShowSigningSessionProgress(SigningSession session, string line)
    {
        if(HandleAuditRetryLine(line,session))return;
        const string browser = "CENMAUDIT|BROWSER|";
        const string meter = "CENMAUDIT|METER|";
        if (line.StartsWith(browser, StringComparison.Ordinal))
        {
            string[] fields = line.Substring(browser.Length).Split('|');
            int process;
            long startedAt;
            if (fields.Length == 2 && Int32.TryParse(fields[0], out process) && Int64.TryParse(fields[1], out startedAt))
            {
                session.ProcessId = process;
                session.StartedAt = startedAt;
                if (session.Visible) CenmChromeWindows.SetOwnedVisible(process, startedAt, true, false);
            }
            else
            {
                session.ProcessId = 0;
            }
            return;
        }
        if (line.StartsWith(meter, StringComparison.Ordinal))
        {
            string[] fields = line.Substring(meter.Length).Split('|');
            int page, pages;
            if (fields.Length == 7 && Int32.TryParse(fields[0], out page) && Int32.TryParse(fields[1], out pages) && pages > 0)
            {
                session.Bar.Value = Math.Max(0, Math.Min(100, page * 100 / pages));
                session.Summary = String.Format("{0} hồ sơ · {1} tệp ký mới · {2} tệp đã ký · {3} tệp lỗi", fields[2], fields[3], fields[4], fields[5]);
                if (fields[6] != "0") session.Summary += " · " + fields[6] + " hồ sơ chưa có tệp";
                session.Counts.Text = session.Summary;
                session.RetryNeeded = fields[5] != "0";
            }
            return;
        }
        if (line == "DONE" || line == "FAILED" || line == "STOPPED")
        {
            session.Finished = true;
            session.ProcessId = 0;
            if (line == "DONE") session.Bar.Value = 100;
            session.RetryNeeded = line != "DONE";
            string result = line == "STOPPED" ? "Đã dừng" : line == "FAILED" ? (session.FailureReason ?? "Chưa hoàn tất") :
                session.RetryNeeded ? "Xong, có tệp chưa ký" : "Xong";
            session.Counts.Text = result +
                (session.Summary == "Đang mở trình duyệt" ? "" : " · " + session.Summary);
            if (session.RetryNeeded) session.Counts.ForeColor = Color.FromArgb(185, 28, 28);
            UpdateRetrySigningButton();
            if (running && cancel.Enabled)
                status.Text = String.Format("Đã xử lý xong {0}/{1} phần trong hàng đợi.", signingSessions.Count(item => item.Finished), signingSessions.Count);
            return;
        }
        if (line.StartsWith("CENMAUDIT|STATUS|", StringComparison.Ordinal))
        {
            if (session.Bar.Value == 0 && session.Summary == "Đang mở trình duyệt")
                session.Counts.Text = line.Substring("CENMAUDIT|STATUS|".Length);
            return;
        }
        bool incomplete = line.StartsWith("CENMAUDIT|INCOMPLETE|", StringComparison.Ordinal);
        bool error = incomplete || line.StartsWith("CENMAUDIT|ERROR|", StringComparison.Ordinal);
        if (line.StartsWith("CENMAUDIT|", StringComparison.Ordinal))
            line = line.Substring(line.IndexOf('|', "CENMAUDIT|".Length) + 1);
        if (incomplete)
        {
            session.FailureReason = line.Contains("từ chối serial") ? "Token bị từ chối" :
                line.Contains("Mất kết nối") ? "Mất kết nối CENM" : "Chưa hoàn tất";
            session.RetryNeeded = true;
        }
        if (String.IsNullOrWhiteSpace(line) || line.StartsWith("Phạm vi ", StringComparison.Ordinal)) return;
        session.Messages.Add(new KeyValuePair<string, bool>(line, error));
        if (selectedSession == session)
        {
            olderLog.Visible = newestLog.Visible = true;
            if (logPageEnd >= session.Messages.Count - 1) { logPageEnd = session.Messages.Count; AppendLog(line, error); }
            olderLog.Enabled = logPageEnd > 100;
            newestLog.Enabled = logPageEnd < session.Messages.Count;
        }
    }

    private int RunWorker(string appData, int firstYear, int lastYear, string output, string account, string secret, bool signFiles,
        string pin, string ytsPinHash, AuditHistoryRow[] selection, IProgress<string> progress,
        int firstMonth = 1, int lastMonth = 12, bool sessionProgress = false,bool persistentPart=false,string queuePath=null,bool sessionHost=false,
        string multiManifest=null,string browserKind="Chrome",string multiSource=null,string sharedLease=null,
        string laneId=null,bool headless=false,bool sourcePrimary=false,string lanePause=null,ConfiguredReaders configuredReaders=null,string exactDate=null,string dateFrom=null,string dateTo=null)
    {
        if(exactDate!=null){DateTime day=DateTime.ParseExact(exactDate,"yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture);firstMonth=lastMonth=day.Month;if(firstYear!=day.Year||lastYear!=day.Year||selection!=null||queuePath!=null||sessionHost)throw new InvalidOperationException("Phạm vi ký trong ngày không hợp lệ.");}
        if(dateFrom!=null||dateTo!=null){DateTime first=DateTime.ParseExact(dateFrom,"yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture),last=DateTime.ParseExact(dateTo,"yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture);if(exactDate!=null||first>last||firstYear!=first.Year||lastYear!=last.Year||selection!=null||queuePath!=null||sessionHost)throw new InvalidOperationException("Khoảng ngày ký không hợp lệ.");firstMonth=first.Month;lastMonth=last.Month;}
        string workerReport=exactDate!=null?AuditResumeStore.DayPart(appData,account,exactDate,resumeCurrentRun):dateFrom!=null?AuditResumeStore.RangePart(appData,account,dateFrom,dateTo,resumeCurrentRun):selection==null&&!persistentPart?AuditResumeStore.Part(appData,account,signFiles,firstYear,lastYear,firstMonth,lastMonth,resumeCurrentRun):output;
        if(!sessionHost && queuePath==null && selection==null && resumeCurrentRun && AuditResumeStore.Completed(workerReport,progress,exactDate,dateFrom,dateTo)){
            if(!String.Equals(workerReport,output,StringComparison.OrdinalIgnoreCase))File.Copy(workerReport,output);
            return 0;
        }
        string workerRoot = Path.Combine(appData, "worker", Guid.NewGuid().ToString("N"));
        AheadReaders readers=null;
        try
        {
            Assembly assembly = Assembly.GetExecutingAssembly();
            string driverBuild;
            using (var reader = new StreamReader(assembly.GetManifestResourceStream("driver-build.txt"))) driverBuild = reader.ReadToEnd().Trim();
            foreach (string name in assembly.GetManifestResourceNames())
            {
                if (name == "driver-build.txt" || name.StartsWith("audit-history.", StringComparison.Ordinal)) continue;
                string target = name == "chromedriver.exe"
                    ? Path.Combine(workerRoot, ".cenm-driver", driverBuild, "chromedriver-win64", name)
                    : Path.Combine(workerRoot, name);
                Directory.CreateDirectory(Path.GetDirectoryName(target));
                using (Stream source = assembly.GetManifestResourceStream(name))
                using (FileStream destination = File.Create(target)) source.CopyTo(destination);
            }
            var info = new ProcessStartInfo
            {
                FileName = Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe"),
                Arguments = "-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File \"" + Path.Combine(workerRoot, "CENMAudit.ps1") +
                    "\" -FromYear " + firstYear + " -ToYear " + lastYear + " -ReportPath \"" + workerReport + "\" -ReadCredentialFromStdin" +
                    " -ControlChromeWindow" +
                    (selection==null?" -Resume"+(resumeCurrentRun&&exactDate==null&&dateFrom==null?" -ImportLegacy":""):"")+(queuePath!=null?" -ResumeQueuePath \""+queuePath+"\"":"")+
                    (exactDate!=null?" -ExactDate "+exactDate:"")+
                    (dateFrom!=null?" -FromDate "+dateFrom+" -ToDate "+dateTo:"")+
                    (sessionHost?" -SessionHost":"")+
                    (signFiles ? " -SignOnly" : "") + (selection != null ? " -ReadRetrySelectionFromStdin" : "") +
                    (firstMonth != 1 || lastMonth != 12 ? " -FirstMonth " + firstMonth + " -LastMonth " + lastMonth : ""),
                WorkingDirectory = workerRoot,
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardInput = true,
                RedirectStandardOutput = true,
                RedirectStandardError = true,
                StandardOutputEncoding = Encoding.UTF8,
                StandardErrorEncoding = Encoding.UTF8
        };
            info.EnvironmentVariables["CENM_DATA_DIR"] = historyStore.Root;
            info.EnvironmentVariables["CENM_AUDIT_DATA_DIR"] = historyStore.Root;
            string temporary = Directory.CreateDirectory(Path.Combine(historyStore.Root, "temp")).FullName;
            info.EnvironmentVariables["TEMP"] = temporary;
            info.EnvironmentVariables["TMP"] = temporary;
            info.EnvironmentVariables["CENM_CANCEL_FILE"] = cancelFile;
            info.EnvironmentVariables.Remove("CENM_SHARED_SESSION_LEASE");
            info.EnvironmentVariables.Remove("CENM_PREFETCH_ROOT");
            info.EnvironmentVariables.Remove("CENM_PREFETCH_RUN");
            info.EnvironmentVariables["CENM_PIN_REQUEST_FILE"] = pinRequestFile;
            info.EnvironmentVariables["CENM_AUDIT_RETRY_FILE"]=retryRequestFile;
            if(multiManifest!=null || configuredReaders!=null || sessionHost)
                throw new NotSupportedException("Phiên phụ đã bị vô hiệu hóa; chưa mở trình duyệt.");
            foreach(string variable in new[]{"CENM_PARALLEL_SIGNING","CENM_MULTI_BROWSER_RUN","CENM_MULTI_BROWSER_KIND","CENM_MULTI_SOURCE","CENM_SHARED_SESSION_LEASE","CENM_MULTI_LANE_ID","CENM_MULTI_PRIMARY","CENM_LANE_PAUSE_FILE","CENM_LANE_SOURCE","CENM_PREFETCH_ROOT","CENM_PREFETCH_RUN","CENM_READER_COUNT","CENM_SOURCE_SESSION"})info.EnvironmentVariables.Remove(variable);
            info.EnvironmentVariables["CENM_BROWSER_HEADLESS"]="1";
            info.EnvironmentVariables["CENM_SINGLE_BROWSER_KIND"]=standaloneBrowser;
            info.EnvironmentVariables.Remove("CENM_AUDIT_SESSION_PROGRESS");
            if (sessionProgress) info.EnvironmentVariables["CENM_AUDIT_SESSION_PROGRESS"] = "1";
            info.EnvironmentVariables["CENM_YTS_PIN_HASH"] = ytsPinHash;
            info.EnvironmentVariables.Remove("CENM_RUN_LOG");
            info.EnvironmentVariables.Remove("CENM_LOG_DIR");
            using (var process = new Process { StartInfo = info })
            {
                process.OutputDataReceived += delegate(object sender, DataReceivedEventArgs args) {
                    if(args.Data==null)return;
                    if(readers!=null&&readers.Observe(args.Data))return;
                    if(configuredReaders!=null&&configuredReaders.Observe(args.Data))return;
                    if(args.Data.StartsWith("CENMAUDIT|READ_AHEAD_USED|",StringComparison.Ordinal)){ReceiveReadAheadUsed();return;}
                    progress.Report(args.Data);
                };
                process.ErrorDataReceived += delegate(object sender, DataReceivedEventArgs args) { if (args.Data != null) progress.Report(args.Data); };
                process.Start();
                if(readers!=null)readers.PrimaryPid=process.Id;
                if(configuredReaders!=null)configuredReaders.PrimaryPid=process.Id;
                process.BeginOutputReadLine();
                process.BeginErrorReadLine();
                using (var input = new StreamWriter(process.StandardInput.BaseStream, new UTF8Encoding(false)))
                {
                    input.WriteLine(account);
                    input.WriteLine(secret);
                    if (signFiles) input.WriteLine(pin);
                    if (selection != null) input.WriteLine(new JavaScriptSerializer { MaxJsonLength = Int32.MaxValue }.Serialize(selection));
                }
                process.WaitForExit();
                if(File.Exists(workerReport)&&!String.Equals(workerReport,output,StringComparison.OrdinalIgnoreCase))File.Copy(workerReport,output);
                return process.ExitCode;
            }
        }
        finally
        {
            if(readers!=null)readers.Dispose();
            if(configuredReaders!=null)configuredReaders.Dispose();
            if (Directory.Exists(workerRoot))
            {
                try { Directory.Delete(workerRoot, true); }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
        }
    }

    protected override void WndProc(ref Message message)
    {
        if (message.Msg == 0x0312 && message.WParam.ToInt64() == PinShortcutId)
        {
            IntPtr foreground = GetForegroundWindow();
            if (foreground != IntPtr.Zero && foreground != Handle) RequestPinEntry(foreground);
            return;
        }
        base.WndProc(ref message);
    }

    private void RequestPinEntry(IntPtr foreground)
    {
        if (!fillPin.Enabled) return;
        try
        {
            string request = foreground == IntPtr.Zero ? "" : foreground.ToInt64().ToString(System.Globalization.CultureInfo.InvariantCulture);
            File.WriteAllText(pinRequestFile, request);
            AppendLog("Đã yêu cầu điền PIN vào hộp thoại Viettel đang chờ.");
        }
        catch (Exception error) { AppendLog(error.Message); }
    }

    private void RequestCancellation()
    {
        if(historyRetryBusy)historyRetryCancelled=true;
        if (!cancel.Enabled) return;
        try
        {
            File.WriteAllText(cancelFile, "");
            cancel.Enabled = false;
            fillPin.Enabled = false;
            status.Text = "Đang dừng và đóng trình duyệt…";
        }
        catch (Exception error) { AppendLog(error.Message); }
    }

    private void RenderSessionLog(int end)
    {
        if (selectedSession == null) return;
        logPageEnd = Math.Min(end, selectedSession.Messages.Count);
        int start = Math.Max(0, logPageEnd - 100);
        log.Clear();
        for (int index = start; index < logPageEnd; index++) {
            var entry = selectedSession.Messages[index];
            AppendLog(entry.Key, entry.Value);
        }
        olderLog.Enabled = start > 0;
        newestLog.Enabled = logPageEnd < selectedSession.Messages.Count;
    }

    private void AppendLog(string line, bool isError = false)
    {
        if (log.TextLength > 40000)
        {
            int firstLine = log.Text.IndexOf('\n', 20000);
            if (firstLine >= 0)
            {
                log.Select(0, firstLine + 1);
                log.SelectedText = "";
            }
        }
        log.Select(log.TextLength, 0);
        log.SelectionColor = isError || line.Contains("chưa kiểm tra hết") ? Color.FromArgb(185, 28, 28) : Ink;
        log.SelectedText = line + Environment.NewLine;
        log.Select(log.TextLength, 0);
        log.ScrollToCaret();
    }

    private void ClearBrowser()
    {
        chromeProcess = 0;
        chromeStartedAt = 0;
        showChrome.Enabled = false;
        showChrome.Text = "Xem trình duyệt";
    }

    private void ToggleChrome()
    {
        bool visible = !chromeVisible;
        if (!CenmChromeWindows.SetOwnedVisible(chromeProcess, chromeStartedAt, visible, visible))
        {
            AppendLog("Cửa sổ Chrome của lượt kiểm tra chưa sẵn sàng.");
            return;
        }
        chromeVisible = visible;
        showChrome.Text = visible ? "Ẩn trình duyệt" : "Xem trình duyệt";
    }

    private void UpdateBrowser(string message)
    {
        if (message == "CLOSED") { ClearBrowser(); return; }
        if (!running) return;
        string[] identity = message.Split('|');
        int process;
        long startedAt;
        if (identity.Length != 2 || !Int32.TryParse(identity[0], out process) ||
            !Int64.TryParse(identity[1], out startedAt) || process <= 0 || startedAt <= 0) return;
        chromeProcess = process;
        chromeStartedAt = startedAt;
        CenmChromeWindows.SetOwnedVisible(chromeProcess, chromeStartedAt, chromeVisible, false);
        showChrome.Text = chromeVisible ? "Ẩn trình duyệt" : "Xem trình duyệt";
        showChrome.Enabled = true;
    }

    private void ShowProgress(string line)
    {
        if(HandleAuditRetryLine(line))return;
        const string statusPrefix = "CENMAUDIT|STATUS|";
        const string eventPrefix = "CENMAUDIT|EVENT|";
        const string errorPrefix = "CENMAUDIT|ERROR|";
        const string incompletePrefix = "CENMAUDIT|INCOMPLETE|";
        const string browserPrefix = "CENMAUDIT|BROWSER|";
        const string attentionPrefix = "CENMAUDIT|ATTENTION|";
        if (line.StartsWith(browserPrefix, StringComparison.Ordinal))
        {
            UpdateBrowser(line.Substring(browserPrefix.Length));
            return;
        }
        if (line.StartsWith(attentionPrefix, StringComparison.Ordinal))
        {
            string message = line.Substring(attentionPrefix.Length);
            if (running && cancel.Enabled)
            {
                status.Text = message;
                chromeVisible = true;
                if (CenmChromeWindows.SetOwnedVisible(chromeProcess, chromeStartedAt, true, true)) showChrome.Text = "Ẩn trình duyệt";
            }
            AppendLog(message);
            return;
        }
        if (line.StartsWith(statusPrefix, StringComparison.Ordinal))
        {
            if (running && cancel.Enabled) status.Text = line.Substring(statusPrefix.Length);
            return;
        }
        if (line.StartsWith(eventPrefix, StringComparison.Ordinal))
        {
            string message = line.Substring(eventPrefix.Length);
            if (running && cancel.Enabled) status.Text = message;
            AppendLog(message);
            return;
        }
        if (line.StartsWith(errorPrefix, StringComparison.Ordinal) || line.StartsWith(incompletePrefix, StringComparison.Ordinal))
        {
            string message = line.Substring(line.IndexOf('|', "CENMAUDIT|".Length) + 1);
            if (running && cancel.Enabled) status.Text = message;
            AppendLog(message, true);
            return;
        }
        if (line.StartsWith("Da dien Tu ngay ", StringComparison.Ordinal) ||
            line.StartsWith("Da xac nhan che do Tat ca", StringComparison.Ordinal) ||
            line.StartsWith("Dang cho hai input", StringComparison.Ordinal) ||
            line.StartsWith("Dang cho span#barG_pcchs_hs_st", StringComparison.Ordinal) ||
            line.StartsWith("Van dang cho ban dang nhap va menu", StringComparison.Ordinal) ||
            line.StartsWith("Da nhan span#barG_pcchs_hs_st", StringComparison.Ordinal) ||
            line.StartsWith("Da chuyen sang cua so Ho so cong chung", StringComparison.Ordinal)) return;
        AppendLog(line);
    }
}
