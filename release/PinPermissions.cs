using System;
using System.Diagnostics;
using System.Runtime.InteropServices;
internal static class PinPermissions {
 [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access,bool inherit,int process);
 [DllImport("kernel32.dll")] static extern bool CloseHandle(IntPtr handle);
 [DllImport("advapi32.dll")] static extern bool OpenProcessToken(IntPtr process,uint access,out IntPtr token);
 [DllImport("advapi32.dll")] static extern bool GetTokenInformation(IntPtr token,int kind,out int value,int length,out int needed);
 internal static int Elevation(int process){
  IntPtr handle=OpenProcess(0x1000,false,process),token=IntPtr.Zero;if(handle==IntPtr.Zero)return -1;
  try{if(!OpenProcessToken(handle,8,out token))return -1;int value,needed;return GetTokenInformation(token,20,out value,4,out needed)?value:-1;}
  finally{if(token!=IntPtr.Zero)CloseHandle(token);CloseHandle(handle);}
 }
 internal static bool IsBlocked(int appElevation,int pluginElevation){return appElevation==0&&pluginElevation==1;}
 internal static bool YtsBlocksPinInput(){
  using(var current=Process.GetCurrentProcess()){
   int elevation=Elevation(current.Id),session=current.SessionId;
   foreach(var process in Process.GetProcessesByName("YTS.Plugin"))using(process){
    try{if(process.SessionId==session&&IsBlocked(elevation,Elevation(process.Id)))return true;}catch(InvalidOperationException){}
   }
  }
  return false;
 }
}
