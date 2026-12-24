using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.VisualBasic.FileIO;

internal sealed class AuditHistoryRow
{
    public string DossierId { get; set; }
    public string DossierNumber { get; set; }
    public string DossierDate { get; set; }
    public string Period { get; set; }
    public string[] RetryAttachmentNames { get; set; }
    public string AccountKey { get; set; }
    internal string Signature, ProgressState, Origin, RawChecks;
    internal bool CanRetry;

    internal string Attachments;
    internal string NotaryNumber;
    internal string Issue;
    internal string Category;
    internal string Error;

    internal int Year { get { return Int32.Parse(Period.Substring(Period.Length - 4), CultureInfo.InvariantCulture); } }
}

internal sealed partial class AuditHistoryDialog : Form
{
    private static readonly HashSet<string> ReadFailures = new HashSet<string>(StringComparer.Ordinal) {
        "NUMBER_NOT_FOUND", "AMBIGUOUS_NUMBER", "OCR_ERROR", "VIEW_UNAVAILABLE", "NOT_PDF", "EXPECTED_NUMBER_UNAVAILABLE"
    };
    private readonly ComboBox reports = new ComboBox { Dock = DockStyle.Fill, DropDownStyle = ComboBoxStyle.DropDownList, AccessibleName = "Báo cáo lịch sử" };
    private readonly ComboBox filter = new ComboBox { Width = 210, DropDownStyle = ComboBoxStyle.DropDownList, AccessibleName = "Lọc kết quả kiểm tra" };
    private readonly Label count = new Label { AutoSize = true, Margin = new Padding(12, 7, 0, 0) };
    private readonly DataGridView rows = new DataGridView {
        Dock = DockStyle.Fill, AllowUserToAddRows = false, AllowUserToDeleteRows = false,
        RowHeadersVisible = false, AutoSizeColumnsMode = DataGridViewAutoSizeColumnsMode.Fill,
        SelectionMode = DataGridViewSelectionMode.FullRowSelect, AccessibleName = "Hồ sơ trong báo cáo"
    };
    private readonly Button retry = new Button { Text = "Ký riêng các tệp đã chọn", Enabled = false, AutoSize = true };
    private readonly Button moreRows = new Button { Text = "Xem thêm 50 hồ sơ", AutoSize = true, Enabled = false };
    private readonly Button moreReports = new Button { Text = "Thêm báo cáo", AutoSize = true };
    private readonly Dictionary<string, AuditHistoryRow> chosen = new Dictionary<string, AuditHistoryRow>(StringComparer.Ordinal);
    private IEnumerator<string> reportFiles;
    private LoadSession session;
    private bool updating;
    private string loadError;
    internal bool IsLoading { get { return session != null && session.Busy; } }
    internal AuditHistoryRow[] SelectedDossiers { get; private set; }
    internal string SourcePath { get; private set; }

    private sealed class LoadSession : IDisposable
    {
        internal readonly CancellationTokenSource Cancellation = new CancellationTokenSource();
        internal readonly string Path, Category;
        internal readonly int Filter;
        internal string[] Paths;
        internal HistoryCriteria Criteria;
        internal HistoryIndex Index;
        internal bool Busy, Ended, Rendered;
        internal int Scanned;
        private IEnumerator<AuditHistoryRow> input;

        internal LoadSession(string path, int filter, string category) { Path = path; Filter = filter; Category = category; }
        internal List<AuditHistoryRow> ReadNext()
        {
            if (input == null) input = Index.Read(Paths, Cancellation.Token).GetEnumerator();
            var page = new List<AuditHistoryRow>();
            while (page.Count < 50)
            {
                Cancellation.Token.ThrowIfCancellationRequested();
                if (!input.MoveNext()) { Ended = true; break; }
                AuditHistoryRow item = input.Current;
                Scanned++;
                if (!Criteria.Matches(item,Filter)) continue;
                page.Add(item);
            }
            return page;
        }
        public void Dispose() { if (input != null) input.Dispose(); Cancellation.Dispose(); }
    }

    internal AuditHistoryDialog(IEnumerable<string> recentReports, bool allowRetry = true, Func<string, string> importReport = null)
    {
        Text = "Lịch sử ký và tiến độ CENM";
        StartPosition = FormStartPosition.CenterParent;
        Font = new Font("Segoe UI", 10);
        Size = new Size(950, 565);
        MinimumSize = new Size(690, 380);
        var layout = new TableLayoutPanel { Dock = DockStyle.Fill, ColumnCount = 2, RowCount = 4, Padding = new Padding(14) };
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 100));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        Controls.Add(layout);

        var browse = new Button { Text = "Nhập CSV vào lịch sử…", AutoSize = true };
        layout.Controls.Add(reports, 0, 0);
        var reportActions = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, WrapContents = false };
        reportActions.Controls.AddRange(new Control[] { moreReports, browse });
        layout.Controls.Add(reportActions, 1, 0);
        var filters = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, WrapContents = false };
        filter.Items.AddRange(new object[] { "Cần chạy lại", "Chưa có tệp đính kèm", "Chưa ký xong", "Tất cả hồ sơ" });
        filter.Items.AddRange(new object[]{"Đã ký mới","Đã ký từ trước","Ký chưa xác nhận / thất bại","Token bị từ chối","Có thông báo lỗi"});
        filter.SelectedIndex = 3;
        filters.Controls.AddRange(new Control[] { filter, count });
        ConfigureHistoryFilters(filters);
        layout.Controls.Add(filters, 0, 1);
        layout.SetColumnSpan(filters, 2);

        rows.Columns.Add(new DataGridViewCheckBoxColumn { HeaderText = "Chọn", AutoSizeMode = DataGridViewAutoSizeColumnMode.None, Width = 55, Visible = allowRetry });
        AddColumn("Ngày / tháng", 15);
        AddColumn("Số hồ sơ", 22);
        AddColumn("Số CC", 12);
        AddColumn("Tệp đính kèm", 25);
        AddColumn("Trạng thái ký", 26);
        layout.Controls.Add(rows, 0, 2);
        layout.SetColumnSpan(rows, 2);

        var actions = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, WrapContents = false };
        var selectAll = new Button { Text = "Chọn phần đã tải", AutoSize = true };
        var clear = new Button { Text = "Bỏ chọn", AutoSize = true };
        var close = new Button { Text = "Đóng", DialogResult = DialogResult.Cancel, AutoSize = true };
        if (allowRetry) actions.Controls.AddRange(new Control[] { selectAll, clear, retry });
        actions.Controls.AddRange(new Control[] { moreRows, close });
        close.Click += delegate { Close(); };
        layout.Controls.Add(actions, 0, 3);
        layout.SetColumnSpan(actions, 2);
        CancelButton = close;

        browse.Click += async delegate {
            using (var chooser = new OpenFileDialog { Filter = "Báo cáo CSV (*.csv)|*.csv", CheckFileExists = true })
            {
                if (chooser.ShowDialog(this) != DialogResult.OK) return;
                try
                {
                    browse.Enabled = false;
                    string source = chooser.FileName;
                    string path = await Task.Run(() => importReport == null ? source : importReport(source));
                    if (IsDisposed) return;
                    allPaths=allPaths.Concat(new[]{path}).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
                    if (!reports.Items.Contains(path)) reports.Items.Insert(0, path);
                    reports.SelectedItem = path;
                }
                catch (Exception error) { if (!IsDisposed) MessageBox.Show(this, "Không nhập được báo cáo. " + error.Message, "CENMAudit", MessageBoxButtons.OK, MessageBoxIcon.Error); }
                finally { if (!IsDisposed) browse.Enabled = true; }
            }
        };
        reports.SelectedIndexChanged += delegate { LoadReport((string)reports.SelectedItem); };
        filter.SelectedIndexChanged += delegate { ApplyFilter(); };
        selectAll.Click += delegate { SetSelection(true); };
        clear.Click += delegate { SetSelection(false); };
        rows.CurrentCellDirtyStateChanged += delegate { if (rows.IsCurrentCellDirty) rows.CommitEdit(DataGridViewDataErrorContexts.Commit); };
        rows.CellValueChanged += delegate(object sender, DataGridViewCellEventArgs args) {
            if (!updating && args.RowIndex >= 0 && args.ColumnIndex == 0) { RememberSelection(rows.Rows[args.RowIndex]); UpdateSelection(); }
        };
        moreRows.Click += delegate { LoadNextPage(); };
        moreReports.Click += delegate { LoadReportChoices(); };
        rows.Scroll += delegate(object sender, ScrollEventArgs args) {
            if (args.ScrollOrientation == ScrollOrientation.VerticalScroll && args.Type != ScrollEventType.EndScroll && rows.Rows.Count > 0 &&
                rows.FirstDisplayedScrollingRowIndex + rows.DisplayedRowCount(false) >= rows.Rows.Count - 2) LoadNextPage();
        };
        rows.CellToolTipTextNeeded += delegate(object sender, DataGridViewCellToolTipTextNeededEventArgs args) {
            if (args.RowIndex < 0) return;
            var item = rows.Rows[args.RowIndex].Tag as AuditHistoryRow;
            if (item != null && args.ColumnIndex == 4) args.ToolTipText = item.Attachments;
        };
        rows.CellDoubleClick += delegate(object sender, DataGridViewCellEventArgs args) {
            if (args.RowIndex >= 0) ShowDetails(rows.Rows[args.RowIndex].Tag as AuditHistoryRow);
        };
        retry.Click += delegate {
            SelectedDossiers = BuildRetrySelection(chosen.Values);
            if (SelectedDossiers.Length > 0) {DialogResult = DialogResult.OK;Close();}
        };
        allPaths = recentReports.Where(File.Exists).Distinct(StringComparer.OrdinalIgnoreCase).ToArray();
        reportFiles = allPaths.AsEnumerable().GetEnumerator();
        reports.Items.Add(AllHistory);
        // Install the WinForms synchronization context before starting background reads.
        IntPtr historyHandle=Handle;
        LoadReportChoices();
        if (reports.Items.Count > 0) reports.SelectedIndex = 0;
        else { loadError = "Chọn CSV để xem hồ sơ đã kiểm tra."; ApplyFilter(); }
        Disposed += delegate {
            if (reportFiles != null) reportFiles.Dispose();
            RetireSession();
        };
    }

    private void LoadReportChoices()
    {
        int added = 0;
        reports.BeginUpdate();
        try {
            while (added < 20 && reportFiles.MoveNext()) {
                string path = reportFiles.Current;
                if (!reports.Items.Contains(path)) { reports.Items.Add(path); added++; }
            }
        }
        finally { reports.EndUpdate(); }
        moreReports.Enabled = added == 20;
        moreReports.Text = moreReports.Enabled ? "Thêm 20 báo cáo" : "Đã hết báo cáo";
    }

    private void AddColumn(string title, int weight)
    {
        rows.Columns.Add(new DataGridViewTextBoxColumn { HeaderText = title, FillWeight = weight, ReadOnly = true });
    }

    private void LoadReport(string path)
    {
        if (SourcePath != path) chosen.Clear();
        loadError = null;
        SourcePath = path;
        ApplyFilter();
    }

    private void ApplyFilter()
    {
        RetireSession();
        updating = true;
        try { rows.Rows.Clear(); }
        finally { updating = false; }
        moreRows.Enabled = false;
        if (String.IsNullOrEmpty(SourcePath)) { UpdateSelection(); return; }
        loadError = null;
        session = new LoadSession(SourcePath, filter.SelectedIndex, (string)filter.SelectedItem){Paths=SourcePath==AllHistory?allPaths:new[]{SourcePath},Criteria=GetHistoryCriteria(),Index=historyIndex};
        LoadNextPage();
    }

    private void RetireSession()
    {
        if (session == null) return;
        session.Cancellation.Cancel();
        if (!session.Busy) session.Dispose();
        session = null;
    }

    private async void LoadNextPage()
    {
        LoadSession current = session;
        if (current == null || current.Busy || current.Ended) return;
        current.Busy = true;
        moreRows.Enabled = false;
        moreRows.Text = "Đang tải…";
        UpdateSelection();
        List<AuditHistoryRow> page=null;Exception failure=null;
        try{page=await Task.Run(() => current.ReadNext()).ConfigureAwait(false);}
        catch(OperationCanceledException){}
        catch(Exception error){failure=error;}
        if(IsDisposed){current.Busy=false;current.Dispose();return;}
        try{BeginInvoke(new Action(()=>FinishHistoryPage(current,page,failure)));}
        catch(InvalidOperationException){current.Busy=false;current.Dispose();}
    }

    private void FinishHistoryPage(LoadSession current,List<AuditHistoryRow> page,Exception failure)
    {
        try {
            if(IsDisposed||current!=session)return;
            if(failure!=null){loadError="Không mở được báo cáo. "+failure.Message;current.Ended=true;return;}
            if(page==null)return;
            updating = true;
            rows.SuspendLayout();
            try {
                if(!current.Rendered){rows.Rows.Clear();current.Rendered=true;}
                foreach (AuditHistoryRow item in page) {
                    if(current!=session||current.Cancellation.IsCancellationRequested)break;
                    if(!current.Criteria.Matches(item,current.Filter))continue;
                    int index = rows.Rows.Add(chosen.ContainsKey(Key(item)), String.IsNullOrEmpty(item.DossierDate) ? item.Period : item.DossierDate,
                        item.DossierNumber, String.IsNullOrEmpty(item.NotaryNumber) ? "—" : item.NotaryNumber, Preview(item.Attachments), Preview(item.Issue));
                    rows.Rows[index].Tag = item;
                    rows.Rows[index].Cells[0].ReadOnly=!item.CanRetry;
                }
            }
            finally { updating = false; rows.ResumeLayout(); }
        }
        catch (Exception error) {if(!IsDisposed&&current==session){loadError=error.Message;current.Ended=true;}}
        finally {
            current.Busy = false;
            if (IsDisposed || current != session) current.Dispose();
            else {
                moreRows.Enabled = !current.Ended;
                moreRows.Text = current.Ended ? "Đã tải hết kết quả" : "Xem thêm 50 hồ sơ";
                UpdateSelection();
            }
        }
    }

    private static string Key(AuditHistoryRow item) { string name=(item.Attachments??"").Normalize(NormalizationForm.FormKC).Trim().ToUpperInvariant();if(name.EndsWith(".PDF",StringComparison.Ordinal))name=name.Substring(0,name.Length-4);return item.DossierId + "|" + name; }
    private static string Preview(string text) { return text != null && text.Length > 160 ? text.Substring(0, 160) + "…" : text; }

    private void ShowDetails(AuditHistoryRow item)
    {
        if (item == null) return;
        using (var detail = new Form { Text = "Chi tiết hồ sơ " + item.DossierNumber, Size = new Size(720, 450), StartPosition = FormStartPosition.CenterParent, Font = Font })
        {
            detail.Controls.Add(new TextBox { Dock = DockStyle.Fill, Multiline = true, ReadOnly = true, ScrollBars = ScrollBars.Both,
                Text = "Hồ sơ: " + item.DossierNumber + Environment.NewLine + "Ngày / kỳ: " + (String.IsNullOrEmpty(item.DossierDate) ? item.Period : item.DossierDate) +
                    Environment.NewLine + "Số CC: " + item.NotaryNumber + Environment.NewLine + "Tệp: " + item.Attachments +
                    Environment.NewLine + "Kết quả: " + item.Issue + Environment.NewLine + item.Error });
            detail.ShowDialog(this);
        }
    }

    private void RememberSelection(DataGridViewRow row)
    {
        var item = row.Tag as AuditHistoryRow;
        if (item == null) return;
        if (Object.Equals(row.Cells[0].Value, true) && item.CanRetry) chosen[Key(item)] = item;
        else chosen.Remove(Key(item));
    }

    private void SetSelection(bool selected)
    {
        if (!selected) chosen.Clear();
        updating = true;
        try { foreach (DataGridViewRow row in rows.Rows) { var item=row.Tag as AuditHistoryRow;row.Cells[0].Value = selected&&item!=null&&item.CanRetry; RememberSelection(row); } }
        finally { updating = false; }
        UpdateSelection();
    }

    private void UpdateSelection()
    {
        if (updating) return;
        int selected = chosen.Count;
        retry.Enabled = selected > 0;
        count.Text = loadError ?? String.Format("Đã tải {0} dòng · Đã chọn {1}{2}", rows.Rows.Count, selected, IsLoading ? " · Đang tải…" : "");
    }

    private static string Field(string[] fields, Dictionary<string, int> header, string name)
    {
        int index;
        return header.TryGetValue(name, out index) && index < fields.Length ? fields[index] : "";
    }

    internal static List<AuditHistoryRow> ReadReport(string path)
    {
        return ReadReportRows(path, CancellationToken.None).GroupBy(r=>r.DossierId).Select(g=>g.Last()).ToList();
    }

    internal static void ValidateReport(string path)
    {
        using (var input = ReadReportRows(path, CancellationToken.None).GetEnumerator()) input.MoveNext();
    }

    private static IEnumerable<AuditHistoryRow> ReadReportRows(string path, CancellationToken cancellation)
    {
        var included = new HashSet<string>(StringComparer.Ordinal);
        var json = new JavaScriptSerializer();
        using (var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
        using (var input = new TextFieldParser(stream, Encoding.UTF8, true))
        {
            input.SetDelimiters(",");
            input.HasFieldsEnclosedInQuotes = true;
            input.TrimWhiteSpace = false;
            string[] names = input.ReadFields() ?? new string[0];
            var header = new Dictionary<string, int>(StringComparer.OrdinalIgnoreCase);
            for (int i = 0; i < names.Length; i++) header[names[i]] = i;
            if (!new[] { "Period", "DossierId", "DossierNumber", "UploadStatus", "ContentStatus" }.All(header.ContainsKey))
                throw new InvalidDataException("CSV phải là báo cáo CENMAudit.");
            while (!input.EndOfData)
            {
                cancellation.ThrowIfCancellationRequested();
                string[] fields;
                try{fields=input.ReadFields();}catch(MalformedLineException){if(input.EndOfData)break;throw;}
                if(fields==null)break;
                string period = Field(fields, header, "Period");
                string id = Field(fields, header, "DossierId");
                DateTime month;
                if (!Regex.IsMatch(id, @"\A[1-9][0-9]{0,31}\z") ||
                    !DateTime.TryParseExact(period, new[] { "MM/yyyy", "yyyy" }, CultureInfo.InvariantCulture, DateTimeStyles.None, out month) ||
                    month.Year < 1900) continue;
                string upload = Field(fields, header, "UploadStatus");
                string content = Field(fields, header, "ContentStatus");
                string category = null;
                string issue = content;
                if (upload == "NOT_UPLOADED" || content == "NO_FILE") category = "Chưa có tệp đính kèm";
                else {
                    string signature=Field(fields, header, "SignatureStatus");
                    bool complete=signature=="SIGNED"||signature=="ALREADY_SIGNED";
                    if(signature=="SEE_ATTACHMENT_CHECKS")try{
                        var checks=json.DeserializeObject(Field(fields,header,"AttachmentChecks")) as object[];
                        complete=checks!=null&&checks.Length>0&&checks.All(check=>{
                            var record=check as Dictionary<string,object>;object value;
                            return record!=null&&record.TryGetValue("SignatureStatus",out value)&&
                                (Convert.ToString(value)=="SIGNED"||Convert.ToString(value)=="ALREADY_SIGNED");
                        });
                    }catch{complete=false;}
                    if(!complete||upload=="RETRY_PENDING"||upload=="ERROR"||!String.IsNullOrWhiteSpace(Field(fields,header,"Error")))category="Chưa ký xong";
                    else issue=signature=="ALREADY_SIGNED"?"Đã có chữ ký TC":"Đã ký TC";
                }
                if (category != null) issue = category;
                yield return new AuditHistoryRow {
                    DossierId = id, Period = period, DossierNumber = Field(fields, header, "DossierNumber"),
                    DossierDate = Field(fields, header, "DossierDate"), Attachments = Field(fields, header, "AttachmentNames"),
                    NotaryNumber = Field(fields, header, "NotaryNumber"),
                    Issue = issue, Category = category, Error = Field(fields, header, "Error"),Signature=Field(fields,header,"SignatureStatus"),
                    RawChecks=Field(fields,header,"AttachmentChecks"),Origin=path
                };
            }
        }
    }

    private static bool HasAttachmentReadFailure(JavaScriptSerializer json, string details)
    {
        if (String.IsNullOrWhiteSpace(details)) return false;
        try
        {
            var attachments = json.Deserialize<Dictionary<string, object>[]>(details);
            return attachments != null && attachments.Any(item => item != null && item.ContainsKey("Status") &&
                ReadFailures.Contains(item["Status"] as string));
        }
        catch (ArgumentException) { return false; }
        catch (InvalidOperationException) { return false; }
    }
}
