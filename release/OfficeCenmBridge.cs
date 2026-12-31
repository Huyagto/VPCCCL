using System;
using System.Drawing;
using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Web.Script.Serialization;
using System.Windows.Forms;

// Internal Office module. No executable entry point and no bundled user history.
public static class OfficeCenmBridge
{
    [DllImport("user32.dll")] static extern IntPtr SetParent(IntPtr child, IntPtr parent);
    [DllImport("user32.dll")] static extern bool IsWindow(IntPtr window);
    [DllImport("user32.dll")] static extern bool IsWindowEnabled(IntPtr window);
    [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr window, out RECT rect);
    [DllImport("user32.dll")] static extern bool MoveWindow(IntPtr window, int x, int y, int width, int height, bool repaint);
    [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
    [DllImport("user32.dll", EntryPoint="GetWindowLong")] static extern int GetWindowLong(IntPtr window, int index);
    [DllImport("user32.dll", EntryPoint="SetWindowLong")] static extern int SetWindowLong(IntPtr window, int index, int value);
    struct RECT { public int Left, Top, Right, Bottom; }

    public static Form CreateAudit()
    {
        return (Form)Activator.CreateInstance(typeof(AuditLauncher), true);
    }

    public static void UseOfficeIdentity(Form form, string account, string secret)
    {
        ((AuditLauncher)form).UseOfficeIdentity(account, secret);
    }

    public static void UseScanIdentity(TextBox accountBox, TextBox passwordBox, CheckBox remember, string account, string secret)
    {
        if (String.IsNullOrWhiteSpace(account) || String.IsNullOrEmpty(secret)) throw new ArgumentException("Missing Office login.");
        remember.Checked = false;
        accountBox.Text = account;
        passwordBox.Text = secret;
        Control login = accountBox.Parent;
        var layout = login.Parent as TableLayoutPanel;
        login.Visible = false;
        if (layout != null) layout.RowStyles[layout.GetRow(login)] = new RowStyle(SizeType.Absolute, 0);
    }

    public static bool AuditBusy(Form form)
    {
        foreach (string name in new [] { "running", "historyRetryBusy" })
        {
            FieldInfo field = typeof(AuditLauncher).GetField(name, BindingFlags.NonPublic | BindingFlags.Instance);
            if (field != null && (bool)field.GetValue(form)) return true;
        }
        return false;
    }

    public static void Attach(Form form, long parentHandle, int parentPid, string status, string command, Func<bool> busy)
    {
        IntPtr parent = new IntPtr(parentHandle);
        uint owner;
        GetWindowThreadProcessId(parent, out owner);
        if (!IsWindow(parent) || owner != parentPid) throw new InvalidOperationException("Office window is no longer available.");
        form.ShowInTaskbar = false;
        form.FormBorderStyle = FormBorderStyle.None;
        form.StartPosition = FormStartPosition.Manual;
        form.Location = Point.Empty;
        var timer = new Timer { Interval = 200 };
        bool attached = false, detached = false;
        Action tick = delegate {
            bool working = true; // A failed state read must never permit closing a signer.
            try { working = busy(); } catch { }
            bool dialog = false;
            foreach (Form child in form.OwnedForms) if (child.Visible) dialog = true;
            working = working || dialog || !IsWindowEnabled(form.Handle);
            GetWindowThreadProcessId(parent, out owner);
            if (!detached && (!IsWindow(parent) || owner != parentPid))
            {
                if (!working) { form.Close(); return; }
                SetParent(form.Handle, IntPtr.Zero);
                SetWindowLong(form.Handle, -16, (GetWindowLong(form.Handle, -16) & ~0x40000000) | unchecked((int)0x80000000));
                form.FormBorderStyle = FormBorderStyle.Sizable;
                form.ShowInTaskbar = true;
                form.Text = "VPCC Office — Khôi phục phiên CENM đang xử lý";
                form.Location = new Point(40, 40);
                detached = true;
                form.Show();
            }
            if (!detached)
            {
                if (!attached)
                {
                    SetWindowLong(form.Handle, -16, (GetWindowLong(form.Handle, -16) & ~unchecked((int)0x80000000)) | 0x40000000);
                    SetParent(form.Handle, parent);
                    attached = true;
                }
                RECT rect;
                if (GetClientRect(parent, out rect)) MoveWindow(form.Handle, 0, 0, rect.Right, rect.Bottom, true);
            }
            try
            {
                string json = new JavaScriptSerializer().Serialize(new {
                    pid = System.Diagnostics.Process.GetCurrentProcess().Id, hwnd = form.Handle.ToInt64(), busy = working,
                    detached = detached, utc = DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()
                });
                File.WriteAllText(status, json, new UTF8Encoding(false));
                if (File.Exists(command))
                {
                    string action = File.ReadAllText(command).Trim();
                    File.Delete(command);
                    if (action == "close" && !working) form.Close();
                }
            }
            catch (IOException) { }
        };
        form.Load += delegate { tick(); timer.Start(); };
        timer.Tick += delegate { tick(); };
        form.FormClosed += delegate { timer.Stop(); timer.Dispose(); };
    }
}
