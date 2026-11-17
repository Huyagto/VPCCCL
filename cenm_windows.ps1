# Window visibility for Chrome instances created by this application only.
if (-not ('CenmChromeWindows' -as [type])) {
    Add-Type -TypeDefinition @"
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;
public static class CenmChromeWindows {
    private delegate bool EnumProc(IntPtr window, IntPtr param);
    [DllImport("user32.dll")] private static extern bool EnumWindows(EnumProc callback, IntPtr param);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out uint processId);
    [DllImport("user32.dll", CharSet=CharSet.Unicode)] private static extern int GetClassName(IntPtr window, StringBuilder name, int length);
    [DllImport("user32.dll")] private static extern bool ShowWindowAsync(IntPtr window, int command);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] private static extern bool SetForegroundWindow(IntPtr window);
    public static int SetVisible(int processId, bool visible, bool activate) {
        var windows = new List<IntPtr>();
        EnumWindows(delegate(IntPtr window, IntPtr param) {
            uint owner;
            GetWindowThreadProcessId(window, out owner);
            if (owner == (uint)processId) {
                var name = new StringBuilder(256);
                GetClassName(window, name, name.Capacity);
                if (name.ToString() == "Chrome_WidgetWin_1") windows.Add(window);
            }
            return true;
        }, IntPtr.Zero);
        foreach (var window in windows) {
            if (visible) {
                if (!IsWindowVisible(window) || activate) ShowWindowAsync(window, activate ? 9 : 4);
            } else if (IsWindowVisible(window)) ShowWindowAsync(window, 0);
        }
        if (visible && activate && windows.Count > 0) SetForegroundWindow(windows[windows.Count - 1]);
        return windows.Count;
    }
}
"@
}
function Set-CenmChromeVisible {
    param($Browser, [bool]$Visible, [switch]$Activate)
    if (-not $Browser -or -not $Browser.ProcessId) { return $false }
    try {
        $chromeProcess = Get-Process -Id ([int]$Browser.ProcessId) -ErrorAction Stop
        if ($chromeProcess.ProcessName -ne 'chrome' -or $chromeProcess.StartTime.ToUniversalTime().Ticks.ToString() -ne [string]$Browser.StartedAt) { return $false }
        return ([CenmChromeWindows]::SetVisible($chromeProcess.Id,$Visible,[bool]$Activate) -gt 0)
    } catch { return $false }
}
