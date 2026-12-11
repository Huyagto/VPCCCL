using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Windows.Forms;

[assembly: AssemblyTitle("CENM Scan")]
[assembly: AssemblyProduct("CENM Scan")]
[assembly: AssemblyDescription("CENM scan workflow with CC matching and verification")]

internal static class Launcher
{
    private static string GetHistoryDirectory(string executablePath)
    {
        string root = Path.GetDirectoryName(Path.GetFullPath(executablePath));
        if (string.Equals(Path.GetFileName(root), "dist", StringComparison.OrdinalIgnoreCase))
            root = Path.GetDirectoryName(root);
        return Path.Combine(root, "CENMScan-backup", "history");
    }

    private static string GetDataDirectory(string executablePath)
    {
        return Path.GetDirectoryName(GetHistoryDirectory(executablePath));
    }

    [STAThread]
    private static int Main(string[] args)
    {
        bool owned;
        using (Mutex mutex = new Mutex(true, "Local\\CENMScanWorkflow", out owned))
        {
            if (!owned)
            {
                MessageBox.Show("Chương trình CENM đang chạy. Hãy dùng cửa sổ hiện tại.", "CENM");
                return 2;
            }
            string dataRoot = GetDataDirectory(Assembly.GetExecutingAssembly().Location);
            string logs = Path.Combine(dataRoot, "logs");
            Directory.CreateDirectory(logs);
            string transcript = Path.Combine(logs, "launcher-" + DateTime.Now.ToString("yyyyMMdd-HHmmss") + "-" + Guid.NewGuid().ToString("N").Substring(0, 6) + ".txt");
            try
            {
                Assembly assembly = Assembly.GetExecutingAssembly();
                string fingerprint;
                using (SHA256 hash = SHA256.Create())
                using (FileStream stream = File.OpenRead(assembly.Location))
                    fingerprint = BitConverter.ToString(hash.ComputeHash(stream)).Replace("-", "").Substring(0, 16);
                string runRoot = Path.Combine(dataRoot, "releases", fingerprint);
                Directory.CreateDirectory(runRoot);
                foreach (string resource in assembly.GetManifestResourceNames())
                {
                    string target;
                    if (resource == "driver-build.txt") continue;
                    if (resource == "chromedriver.exe")
                    {
                        string build;
                        using (StreamReader reader = new StreamReader(assembly.GetManifestResourceStream("driver-build.txt")))
                            build = reader.ReadToEnd().Trim();
                        target = Path.Combine(runRoot, ".cenm-driver", build, "chromedriver-win64", "chromedriver.exe");
                    }
                    else target = Path.Combine(runRoot, resource);
                    Directory.CreateDirectory(Path.GetDirectoryName(target));
                    // Restore the packaged source on every run; no dependencies beside this EXE.
                    using (Stream source = assembly.GetManifestResourceStream(resource))
                    using (FileStream destination = File.Create(target)) source.CopyTo(destination);
                }
                string common = "$ErrorActionPreference='Stop'; [Console]::OutputEncoding=[Text.UTF8Encoding]::new($false);\r\n";
                string entry = common + "& (Join-Path $PSScriptRoot 'click_login.ps1')\r\n";
                string entryFile = Path.Combine(runRoot, "launcher-entry.ps1");
                File.WriteAllText(entryFile, entry, new UTF8Encoding(true));
                ProcessStartInfo start = new ProcessStartInfo();
                start.FileName = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.System), "WindowsPowerShell", "v1.0", "powershell.exe");
                start.Arguments = "-NoLogo -NoProfile -STA -ExecutionPolicy Bypass -File \"" + entryFile + "\"";
                start.WorkingDirectory = runRoot;
                start.UseShellExecute = false;
                start.CreateNoWindow = true;
                start.RedirectStandardOutput = true;
                start.RedirectStandardError = true;
                start.StandardOutputEncoding = Encoding.UTF8;
                start.StandardErrorEncoding = Encoding.UTF8;
                start.EnvironmentVariables["CENM_DATA_DIR"] = dataRoot;
                string temporary = Directory.CreateDirectory(Path.Combine(dataRoot, "temp")).FullName;
                start.EnvironmentVariables["TEMP"] = temporary;
                start.EnvironmentVariables["TMP"] = temporary;
                string historyDirectory = Environment.GetEnvironmentVariable("CENM_HISTORY_DIR");
                start.EnvironmentVariables["CENM_HISTORY_DIR"] = string.IsNullOrWhiteSpace(historyDirectory)
                    ? GetHistoryDirectory(assembly.Location)
                    : historyDirectory;
                // Each launch owns its log, regardless of the calling shell's environment.
                start.EnvironmentVariables.Remove("CENM_RUN_LOG");
                using (Process process = Process.Start(start))
                {
                    Task<string> stdout = process.StandardOutput.ReadToEndAsync();
                    Task<string> stderr = process.StandardError.ReadToEndAsync();
                    process.WaitForExit();
                    Task.WaitAll(stdout, stderr);
                    File.WriteAllText(transcript, "ExitCode=" + process.ExitCode + Environment.NewLine + stdout.Result + Environment.NewLine + stderr.Result, new UTF8Encoding(true));
                    File.WriteAllText(Path.Combine(dataRoot, "last-launch.txt"), transcript, new UTF8Encoding(true));
                    if (process.ExitCode != 0 && !stdout.Result.Contains("CENM_ERROR_SHOWN"))
                        MessageBox.Show("Chương trình đã dừng. Xem log:\r\n" + transcript + "\r\n\r\n" + stderr.Result.Substring(0, Math.Min(1800, stderr.Result.Length)), "CENM - Lỗi", MessageBoxButtons.OK, MessageBoxIcon.Error);
                    return process.ExitCode;
                }
            }
            catch (Exception error)
            {
                File.WriteAllText(transcript, error.ToString(), new UTF8Encoding(true));
                MessageBox.Show("Không khởi động được CENM:\r\n" + error.Message + "\r\n\r\nLog: " + transcript, "CENM - Lỗi", MessageBoxButtons.OK, MessageBoxIcon.Error);
                return 1;
            }
            finally { mutex.ReleaseMutex(); }
        }
    }
}
