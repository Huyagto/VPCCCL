using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

public sealed class CenmHistoryRecord
{
    public int Version { get; set; }
    public string Id { get; set; }
    public string BoxNumber { get; set; }
    public string Name { get; set; }
    public string Folder { get; set; }
    public string Started { get; set; }
    public string Finished { get; set; }
    public string State { get; set; }
    public int Uploaded { get; set; }
    public int Total { get; set; }
    public string Error { get; set; }
    public string LogPath { get; set; }
    public int WorkerProcessId { get; set; }
    public string WorkerStartedAt { get; set; }
}

public sealed class CenmHistoryPage
{
    public readonly List<CenmHistoryRecord> Records = new List<CenmHistoryRecord>();
    public bool HasMore { get; internal set; }
    public int Scanned { get; internal set; }
    public int TotalFiles { get; internal set; }
    public int Errors { get; internal set; }
}

public sealed class CenmHistoryCursor
{
    private readonly string directory, state;
    private readonly string[] words;
    private readonly DateTime? from, to;
    private readonly CancellationTokenSource cancellation = new CancellationTokenSource();
    private FileInfo[][] files;
    private int offset, errors;

    public CenmHistoryCursor(string directory, string query, string state, DateTime? from, DateTime? to)
    {
        if (from.HasValue && to.HasValue && from.Value.Date > to.Value.Date)
            throw new ArgumentException("Ngày bắt đầu không được lớn hơn ngày kết thúc.");
        this.directory = directory;
        this.state = state;
        this.from = from;
        this.to = to;
        words = Plain(query).Split((char[])null, StringSplitOptions.RemoveEmptyEntries);
    }

    private static string Plain(string text)
    {
        var result = new StringBuilder();
        foreach (char letter in (text ?? "").Normalize(NormalizationForm.FormD))
            if (CharUnicodeInfo.GetUnicodeCategory(letter) != UnicodeCategory.NonSpacingMark)
                result.Append(letter == 'đ' || letter == 'Đ' ? 'd' : Char.ToLowerInvariant(letter));
        return result.ToString();
    }

    public void Cancel() { cancellation.Cancel(); }

    public Task<CenmHistoryPage> ReadNextAsync(int size)
    {
        if (size < 1 || size > 200) throw new ArgumentOutOfRangeException("size");
        return Task.Run(() => ReadNext(size), cancellation.Token);
    }

    private CenmHistoryPage ReadNext(int size)
    {
        cancellation.Token.ThrowIfCancellationRequested();
        if (files == null)
            files = Directory.Exists(directory) ? new DirectoryInfo(directory).GetFiles("*.json")
                .GroupBy(file => Regex.Replace(file.Name, @"\.r\d{12,}\.json$", ".json", RegexOptions.IgnoreCase), StringComparer.OrdinalIgnoreCase)
                .Select(group => group.OrderByDescending(Revision).ThenByDescending(file => file.LastWriteTimeUtc).ToArray())
                .OrderByDescending(group => group[0].LastWriteTimeUtc).ThenBy(group => group[0].Name, StringComparer.Ordinal).ToArray()
                : new FileInfo[0][];
        var page = new CenmHistoryPage();
        var json = new JavaScriptSerializer { MaxJsonLength = Int32.MaxValue };
        while (offset < files.Length && page.Records.Count < size)
        {
            cancellation.Token.ThrowIfCancellationRequested();
            FileInfo[] snapshots = files[offset++];
            CenmHistoryRecord record = null;
            DateTimeOffset started = DateTimeOffset.MinValue;
            foreach (FileInfo file in snapshots) {
            try
            {
                using (var stream = new FileStream(file.FullName, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete))
                using (var reader = new StreamReader(stream)) record = json.Deserialize<CenmHistoryRecord>(reader.ReadToEnd());
                if (record == null || record.Version != 1 || String.IsNullOrEmpty(record.Id) ||
                    !DateTimeOffset.TryParse(record.Started, out started)) throw new InvalidDataException();
                if (!String.IsNullOrEmpty(record.Finished)) DateTimeOffset.Parse(record.Finished);
                if (record.State == "running")
                {
                    try
                    {
                        using (var worker = Process.GetProcessById(record.WorkerProcessId))
                            if (worker.StartTime.ToUniversalTime().Ticks.ToString() != record.WorkerStartedAt) record.State = "interrupted";
                    }
                    catch { record.State = "interrupted"; }
                }
            }
            catch { errors++; record = null; continue; }
            break;
            }
            if (record == null) continue;
            if (state != "all" && record.State != state) continue;
            DateTime day = started.LocalDateTime.Date;
            if (from.HasValue && day < from.Value.Date || to.HasValue && day > to.Value.Date) continue;
            string text = Plain(record.BoxNumber + " " + record.Name + " " + record.Folder);
            if (words.Any(word => text.IndexOf(word, StringComparison.Ordinal) < 0)) continue;
            page.Records.Add(record);
        }
        page.HasMore = offset < files.Length;
        page.Scanned = offset;
        page.TotalFiles = files.Length;
        page.Errors = errors;
        return page;
    }

    private static long Revision(FileInfo file)
    {
        Match match = Regex.Match(file.Name, @"\.r(\d{12,})\.json$", RegexOptions.IgnoreCase);
        long value;
        return match.Success && Int64.TryParse(match.Groups[1].Value, out value) ? value : 0;
    }
}
