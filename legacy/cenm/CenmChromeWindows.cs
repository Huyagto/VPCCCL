using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Diagnostics;
using System.Text;
public static class CenmChromeWindows {
    private delegate bool EnumProc(IntPtr window, IntPtr param);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc callback, IntPtr param);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr window, StringBuilder name, int length);
    [DllImport("user32.dll")] private static extern bool ShowWindowAsync(IntPtr window, int command);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr window);
    public static bool SetOwnedVisible(int processId, long startedAt, bool visible, bool activate) {
        if (processId <= 0 || startedAt <= 0) return false;
        try {
            using (Process process = Process.GetProcessById(processId)) {
                string name=process.ProcessName.ToLowerInvariant();
                if ((name!="chrome"&&name!="brave"&&name!="msedge"&&name!="opera"&&name!="firefox") || process.StartTime.ToUniversalTime().Ticks != startedAt)
                    return false;
                return SetVisible(processId, visible, activate) > 0;
            }
        } catch (ArgumentException) { return false; }
        catch (InvalidOperationException) { return false; }
        catch (System.ComponentModel.Win32Exception) { return false; }
    }
    private static int SetVisible(int processId, bool visible, bool activate) {
        var windows = new List<IntPtr>();
        EnumWindows(delegate(IntPtr window, IntPtr param) {
            uint owner;
            GetWindowThreadProcessId(window, out owner);
            if (owner == (uint)processId) {
                var name = new StringBuilder(256);
                GetClassName(window, name, name.Capacity);
                if (name.ToString() == "Chrome_WidgetWin_1" || name.ToString() == "MozillaWindowClass") windows.Add(window);
            }
            return true;
        }, IntPtr.Zero);
        IntPtr foreground = IntPtr.Zero;
        if (visible && activate && windows.Count > 0) {
            foreground = windows[0];
            windows.Reverse();
        }
        foreach (var window in windows) {
            if (visible) {
                if (!IsWindowVisible(window) || activate) ShowWindowAsync(window, activate ? 9 : 4);
            } else if (IsWindowVisible(window)) ShowWindowAsync(window, 0);
        }
        if (foreground != IntPtr.Zero) SetForegroundWindow(foreground);
        return windows.Count;
    }
}
