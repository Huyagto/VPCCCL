using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Reflection;
using System.Security.Cryptography;

internal sealed class AuditHistoryStore
{
    internal string Root { get; private set; }
    internal string ReportDirectory { get { return Path.Combine(Root, "BaoCao"); } }

    internal AuditHistoryStore(string executablePath)
    {
        Root = GetDataDirectory(executablePath);
        Directory.CreateDirectory(ReportDirectory);
    }

    internal static string GetDataDirectory(string executablePath)
    {
        string configured = Environment.GetEnvironmentVariable("CENM_AUDIT_DATA_DIR");
        if (!String.IsNullOrWhiteSpace(configured)) return Path.GetFullPath(configured);
        string root = Path.GetDirectoryName(Path.GetFullPath(executablePath));
        if (String.Equals(Path.GetFileName(root), "dist", StringComparison.OrdinalIgnoreCase))
            root = Path.GetDirectoryName(root);
        return Path.Combine(root, "CENMAudit");
    }

    internal IEnumerable<string> RecentReports()
    {
        var progress=Path.Combine(Root,"progress");
        return Directory.EnumerateFiles(ReportDirectory, "*.csv").Concat(Directory.Exists(progress)?Directory.EnumerateFiles(progress,"*.csv",SearchOption.AllDirectories):Enumerable.Empty<string>())
            .OrderByDescending(File.GetLastWriteTimeUtc).ThenBy(path => path, StringComparer.OrdinalIgnoreCase);
    }

    private static string Fingerprint(string path)
    {
        using (var hash = SHA256.Create())
        using (var stream = File.OpenRead(path))
            return BitConverter.ToString(hash.ComputeHash(stream));
    }

    internal string ImportReport(string source)
    {
        source = Path.GetFullPath(source);
        // Validate the report before adding it to the application's history.
        AuditHistoryDialog.ValidateReport(source);
        string name = Path.GetFileNameWithoutExtension(source);
        string destination = Path.Combine(ReportDirectory, name + ".csv");
        string fingerprint = null;
        for (int suffix = 2; ; suffix++)
        {
            if (String.Equals(source, destination, StringComparison.OrdinalIgnoreCase)) return destination;
            if (File.Exists(destination))
            {
                if (fingerprint == null) fingerprint = Fingerprint(source);
                if (fingerprint == Fingerprint(destination)) return destination;
            }
            else
            {
                try { File.Copy(source, destination, false); return destination; }
                catch (IOException) { if (!File.Exists(destination)) throw; }
            }
            destination = Path.Combine(ReportDirectory, name + "-" + suffix + ".csv");
        }
    }

    internal void ImportBundledReports(Assembly assembly)
    {
        const string prefix = "audit-history.";
        foreach (string resource in assembly.GetManifestResourceNames().Where(name => name.StartsWith(prefix, StringComparison.Ordinal)))
        {
            string destination = Path.Combine(ReportDirectory, Path.GetFileName(resource.Substring(prefix.Length)));
            if (File.Exists(destination)) continue;
            string temporary = destination + "." + Guid.NewGuid().ToString("N") + ".tmp";
            try
            {
                using (Stream source = assembly.GetManifestResourceStream(resource))
                using (Stream target = File.Create(temporary)) source.CopyTo(target);
                AuditHistoryDialog.ValidateReport(temporary);
                try { File.Move(temporary, destination); }
                catch (IOException) { if (!File.Exists(destination)) throw; }
            }
            finally { File.Delete(temporary); }
        }
    }
}
