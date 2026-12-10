using System;
using System.Collections.Generic;
using System.Drawing;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using System.Windows.Forms;
using Microsoft.VisualBasic.FileIO;

internal sealed class AuditHistoryRow
{
    public string DossierId { get; set; }
    public string DossierNumber { get; set; }
    public string DossierDate { get; set; }
    public string Period { get; set; }

    internal string Attachments;
    internal string NotaryNumber;
    internal string Issue;
    internal string Category;

    internal int Year { get { return Int32.Parse(Period.Substring(Period.Length - 4), CultureInfo.InvariantCulture); } }
}

internal sealed class AuditHistoryDialog : Form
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
    private readonly Button retry = new Button { Text = "Chạy lại hồ sơ đã chọn", Enabled = false, AutoSize = true };
    private List<AuditHistoryRow> data = new List<AuditHistoryRow>();
    private bool updating;
    private string loadError;
    internal AuditHistoryRow[] SelectedDossiers { get; private set; }
    internal string SourcePath { get; private set; }

    internal AuditHistoryDialog(IEnumerable<string> recentReports, bool allowRetry = true)
    {
        Text = "Lịch sử kiểm tra CENMAudit";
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

        var browse = new Button { Text = "Chọn CSV cũ…", AutoSize = true };
        layout.Controls.Add(reports, 0, 0);
        layout.Controls.Add(browse, 1, 0);
        var filters = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, WrapContents = false };
        filter.Items.AddRange(new object[] { "Cần chạy lại", "Chưa có tệp đính kèm", "Chưa đọc được PDF", "Chưa kiểm tra xong", "Chưa đối chiếu PDF", "Tất cả hồ sơ" });
        filter.SelectedIndex = 0;
        filters.Controls.AddRange(new Control[] { filter, count });
        layout.Controls.Add(filters, 0, 1);
        layout.SetColumnSpan(filters, 2);

        rows.Columns.Add(new DataGridViewCheckBoxColumn { HeaderText = "Chọn", AutoSizeMode = DataGridViewAutoSizeColumnMode.None, Width = 55, Visible = allowRetry });
        AddColumn("Ngày / tháng", 15);
        AddColumn("Số hồ sơ", 22);
        AddColumn("Số CC", 12);
        AddColumn("Tệp đính kèm", 25);
        AddColumn("Kết quả kiểm tra", 26);
        layout.Controls.Add(rows, 0, 2);
        layout.SetColumnSpan(rows, 2);

        var actions = new FlowLayoutPanel { AutoSize = true, Dock = DockStyle.Fill, WrapContents = false };
        var selectAll = new Button { Text = "Chọn tất cả trong bộ lọc", AutoSize = true };
        var clear = new Button { Text = "Bỏ chọn", AutoSize = true };
        var close = new Button { Text = "Đóng", DialogResult = DialogResult.Cancel, AutoSize = true };
        if (allowRetry) actions.Controls.AddRange(new Control[] { selectAll, clear, retry });
        actions.Controls.Add(close);
        close.Click += delegate { Close(); };
        layout.Controls.Add(actions, 0, 3);
        layout.SetColumnSpan(actions, 2);
        CancelButton = close;

        browse.Click += delegate {
            using (var chooser = new OpenFileDialog { Filter = "Báo cáo CSV (*.csv)|*.csv", CheckFileExists = true })
            {
                if (chooser.ShowDialog(this) != DialogResult.OK) return;
                if (!reports.Items.Contains(chooser.FileName)) reports.Items.Insert(0, chooser.FileName);
                reports.SelectedItem = chooser.FileName;
            }
        };
        reports.SelectedIndexChanged += delegate { LoadReport((string)reports.SelectedItem); };
        filter.SelectedIndexChanged += delegate { ApplyFilter(); };
        selectAll.Click += delegate { SetSelection(true); };
        clear.Click += delegate { SetSelection(false); };
        rows.CurrentCellDirtyStateChanged += delegate { if (rows.IsCurrentCellDirty) rows.CommitEdit(DataGridViewDataErrorContexts.Commit); };
        rows.CellValueChanged += delegate { UpdateSelection(); };
        retry.Click += delegate {
            SelectedDossiers = CheckedRows().ToArray();
            if (SelectedDossiers.Length > 0) DialogResult = DialogResult.OK;
        };
        foreach (string path in recentReports.Where(File.Exists)) reports.Items.Add(path);
        if (reports.Items.Count > 0) reports.SelectedIndex = 0;
        else { loadError = "Chọn CSV để xem hồ sơ đã kiểm tra."; ApplyFilter(); }
    }

    private void AddColumn(string title, int weight)
    {
        rows.Columns.Add(new DataGridViewTextBoxColumn { HeaderText = title, FillWeight = weight, ReadOnly = true });
    }

    private void LoadReport(string path)
    {
        loadError = null;
        SourcePath = path;
        try { data = ReadReport(path); }
        catch (Exception error)
        {
            data.Clear();
            loadError = "Không mở được báo cáo. " + error.Message;
        }
        ApplyFilter();
    }

    private void ApplyFilter()
    {
        updating = true;
        try
        {
            rows.Rows.Clear();
            foreach (AuditHistoryRow item in data)
            {
                if (filter.SelectedIndex == 0 && item.Category == null) continue;
                if (filter.SelectedIndex >= 1 && filter.SelectedIndex < filter.Items.Count - 1 &&
                    item.Category != (string)filter.SelectedItem) continue;
                int index = rows.Rows.Add(false, String.IsNullOrEmpty(item.DossierDate) ? item.Period : item.DossierDate,
                    item.DossierNumber, String.IsNullOrEmpty(item.NotaryNumber) ? "—" : item.NotaryNumber, item.Attachments, item.Issue);
                rows.Rows[index].Tag = item;
            }
        }
        finally { updating = false; }
        UpdateSelection();
    }

    private IEnumerable<AuditHistoryRow> CheckedRows()
    {
        return rows.Rows.Cast<DataGridViewRow>().Where(row => Object.Equals(row.Cells[0].Value, true))
            .Select(row => (AuditHistoryRow)row.Tag);
    }

    private void SetSelection(bool selected)
    {
        updating = true;
        try { foreach (DataGridViewRow row in rows.Rows) row.Cells[0].Value = selected; }
        finally { updating = false; }
        UpdateSelection();
    }

    private void UpdateSelection()
    {
        if (updating) return;
        int selected = CheckedRows().Count();
        retry.Enabled = selected > 0;
        count.Text = loadError ?? String.Format("{0} hồ sơ · Đã chọn {1}", rows.Rows.Count, selected);
    }

    private static string Field(string[] fields, Dictionary<string, int> header, string name)
    {
        int index;
        return header.TryGetValue(name, out index) && index < fields.Length ? fields[index] : "";
    }

    internal static List<AuditHistoryRow> ReadReport(string path)
    {
        var result = new List<AuditHistoryRow>();
        var included = new HashSet<string>(StringComparer.Ordinal);
        var json = new JavaScriptSerializer();
        using (var input = new TextFieldParser(path, Encoding.UTF8, true))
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
                string[] fields = input.ReadFields();
                string period = Field(fields, header, "Period");
                string id = Field(fields, header, "DossierId");
                DateTime month;
                if (!Regex.IsMatch(id, @"\A[1-9][0-9]{0,31}\z") ||
                    !DateTime.TryParseExact(period, new[] { "MM/yyyy", "yyyy" }, CultureInfo.InvariantCulture, DateTimeStyles.None, out month) ||
                    month.Year < 1900 || !included.Add(period + "|" + id)) continue;
                string upload = Field(fields, header, "UploadStatus");
                string content = Field(fields, header, "ContentStatus");
                string category = null;
                string issue = content;
                if (upload == "NOT_UPLOADED" || content == "NO_FILE") category = "Chưa có tệp đính kèm";
                else if (upload == "RETRY_PENDING" || upload == "ERROR" || content == "NOT_CHECKED" ||
                    Field(fields, header, "SignatureStatus") == "TOKEN_PERMISSION_DENIED") category = "Chưa kiểm tra xong";
                else if (content == "REVIEW_DEFERRED") category = "Chưa đối chiếu PDF";
                else if (ReadFailures.Contains(content) || HasAttachmentReadFailure(json, Field(fields, header, "AttachmentChecks")))
                    category = "Chưa đọc được PDF";
                if (category != null) issue = category;
                else if (content == "MATCH") issue = "Khớp số công chứng";
                else if (content == "MISMATCH") issue = "Sai số công chứng";
                else if (content == "SKIPPED_SIGNED") issue = "Đã có chữ ký TC";
                else if (content == "REVIEW_REQUIRED") issue = "Cần xem lại";
                result.Add(new AuditHistoryRow {
                    DossierId = id, Period = period, DossierNumber = Field(fields, header, "DossierNumber"),
                    DossierDate = Field(fields, header, "DossierDate"), Attachments = Field(fields, header, "AttachmentNames"),
                    NotaryNumber = Field(fields, header, "NotaryNumber"),
                    Issue = issue, Category = category
                });
            }
        }
        return result;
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
