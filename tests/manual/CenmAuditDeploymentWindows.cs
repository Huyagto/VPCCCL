using System;
using System.Text;
using System.Collections.Generic;
using System.Runtime.InteropServices;
public static class CenmAuditDeploymentWindows {
 public sealed class Button {public long Handle;public string Name;public bool Enabled;}
 delegate bool Child(IntPtr h,IntPtr p);
 [DllImport("user32.dll")]static extern bool EnumChildWindows(IntPtr h,Child action,IntPtr p);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern int GetClassName(IntPtr h,StringBuilder s,int n);
 [DllImport("user32.dll",CharSet=CharSet.Unicode,EntryPoint="SendMessageTimeoutW")]static extern IntPtr TextMessage(IntPtr h,uint msg,IntPtr w,StringBuilder s,uint flags,uint timeout,out IntPtr result);
 [DllImport("user32.dll",EntryPoint="SendMessageTimeoutW")]static extern IntPtr ClickMessage(IntPtr h,uint msg,IntPtr w,IntPtr l,uint flags,uint timeout,out IntPtr result);
 [DllImport("user32.dll")]static extern bool IsWindowEnabled(IntPtr h);
 [DllImport("user32.dll")]static extern bool IsChild(IntPtr root,IntPtr child);
 public static Button[] Buttons(IntPtr root){var result=new List<Button>();EnumChildWindows(root,(h,p)=>{var c=new StringBuilder(256);GetClassName(h,c,256);if(c.ToString().IndexOf("BUTTON",StringComparison.OrdinalIgnoreCase)<0)return true;var s=new StringBuilder(256);IntPtr ignored;TextMessage(h,13,(IntPtr)256,s,2,1000,out ignored);result.Add(new Button{Handle=h.ToInt64(),Name=s.ToString(),Enabled=IsWindowEnabled(h)});return true;},IntPtr.Zero);return result.ToArray();}
 public static void ClickButton(IntPtr root,long handle,string expected){var h=new IntPtr(handle);if(!IsChild(root,h))throw new InvalidOperationException("Button is outside the intended Audit window");Button found=null;foreach(var b in Buttons(root))if(b.Handle==handle)found=b;if(found==null||!found.Enabled||found.Name!=expected)throw new InvalidOperationException("Audit button changed");IntPtr ignored;if(ClickMessage(h,245,IntPtr.Zero,IntPtr.Zero,3,3000,out ignored)==IntPtr.Zero)throw new InvalidOperationException("Audit button did not acknowledge the command");}
 public static string[] Labels(IntPtr root){var result=new List<string>();EnumChildWindows(root,(h,p)=>{var c=new StringBuilder(256);GetClassName(h,c,256);if(c.ToString().IndexOf("STATIC",StringComparison.OrdinalIgnoreCase)<0)return true;var s=new StringBuilder(2048);IntPtr ignored;TextMessage(h,13,(IntPtr)2048,s,2,1000,out ignored);if(s.Length>0)result.Add(s.ToString());return true;},IntPtr.Zero);return result.ToArray();}
}
