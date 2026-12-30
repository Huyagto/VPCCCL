using System;
using System.IO;
using System.Linq;
using System.Text;
using System.Collections.Generic;
using System.Security.Cryptography;
using System.Web.Script.Serialization;
using Microsoft.VisualBasic.FileIO;
internal static class AuditResumeStore {
 internal static string AccountKey(string account){using(var sha=SHA256.Create())return BitConverter.ToString(sha.ComputeHash(Encoding.UTF8.GetBytes(account.Trim().ToLowerInvariant()))).Replace("-","").Substring(0,32);}
 internal static string SavedAccount(string root){byte[] clear=null;try{clear=ProtectedData.Unprotect(File.ReadAllBytes(Path.Combine(root,"login.dat")),null,DataProtectionScope.CurrentUser);return Encoding.UTF8.GetString(clear).Split('\n')[0].Trim();}catch{return "";}finally{if(clear!=null)Array.Clear(clear,0,clear.Length);}}
 internal static string Part(string root,string account,bool signing,int fy,int ly,int fm,int lm,bool resume){
  string directory=Path.Combine(root,"progress",AccountKey(account),signing?"sign":"review",String.Format("{0}-{1:D2}-{2}-{3:D2}",fy,fm,ly,lm));Directory.CreateDirectory(directory);
  string path=resume?Directory.GetFiles(directory,"*.csv").OrderByDescending(File.GetLastWriteTimeUtc).FirstOrDefault():null;
  return path??Path.Combine(directory,DateTime.UtcNow.ToString("yyyyMMddHHmmssfffffff")+"-"+Guid.NewGuid().ToString("N")+".csv");
 }
 internal static string DayPart(string root,string account,string day,bool resume){
  DateTime value=DateTime.ParseExact(day,"yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture);
  string directory=Path.Combine(root,"progress",AccountKey(account),"sign","day",value.ToString("yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture));Directory.CreateDirectory(directory);
  return (resume?Directory.GetFiles(directory,"*.csv").OrderByDescending(File.GetLastWriteTimeUtc).FirstOrDefault():null)??Path.Combine(directory,DateTime.UtcNow.ToString("yyyyMMddHHmmssfffffff")+"-"+Guid.NewGuid().ToString("N")+".csv");
 }
 internal static string RangePart(string root,string account,string start,string end,bool resume){
  DateTime first=DateTime.ParseExact(start,"yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture),last=DateTime.ParseExact(end,"yyyy-MM-dd",System.Globalization.CultureInfo.InvariantCulture);
  if(first>last)throw new ArgumentException("Invalid signing date range");
  string directory=Path.Combine(root,"progress",AccountKey(account),"sign","range",start+"--"+end);Directory.CreateDirectory(directory);
  return (resume?Directory.GetFiles(directory,"*.csv").OrderByDescending(File.GetLastWriteTimeUtc).FirstOrDefault():null)??Path.Combine(directory,DateTime.UtcNow.ToString("yyyyMMddHHmmssfffffff")+"-"+Guid.NewGuid().ToString("N")+".csv");
 }
 internal static Dictionary<string,object> Latest(string report){
  string directory=Path.GetDirectoryName(report);if(!Directory.Exists(directory))return null;
  foreach(string path in Directory.GetFiles(directory,Path.GetFileName(report)+".progress.s*.json").OrderByDescending(p=>p)){
   try{var state=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(File.ReadAllText(path,Encoding.UTF8));if(state!=null&&state.ContainsKey("State"))return state;}catch{}
  }return null;
 }
 internal static bool Completed(string report,IProgress<string> progress,string exactDate=null,string dateFrom=null,string dateTo=null){
  var state=Latest(report);if(state==null||!File.Exists(report)||Convert.ToString(state["State"])!="completed"||!AuditCompletion.IsVerified(report,state))return false;
  if(exactDate!=null&&(!state.ContainsKey("Scope")||!Convert.ToString(state["Scope"]).EndsWith("|day:"+exactDate,StringComparison.Ordinal)))return false;
  if(dateFrom!=null&&(!state.ContainsKey("Scope")||!Convert.ToString(state["Scope"]).EndsWith("|range:"+dateFrom+":"+dateTo,StringComparison.Ordinal)))return false;
  var totals=state.ContainsKey("Totals")?state["Totals"] as Dictionary<string,object>:null;
  if(totals!=null&&Number(totals,"AlreadySigned")==0&&Number(totals,"SignedFiles")==0&&Convert.ToInt32(state["Count"])>Number(totals,"NO_FILE")){
   try{var counts=ReadSignatureCounts(report);totals["AlreadySigned"]=counts[0];totals["SignedFiles"]=counts[1];}catch{}
  }
  Func<string,int> value=k=>totals!=null&&totals.ContainsKey(k)?Convert.ToInt32(totals[k]):0;
  int docs=state.ContainsKey("Count")?Convert.ToInt32(state["Count"]):0;
  progress.Report("CENMAUDIT|METER|1|1|"+docs+"|"+value("SignedFiles")+"|"+value("AlreadySigned")+"|"+value("FailedFiles")+"|"+value("NO_FILE"));
  progress.Report("CENMAUDIT|EVENT|Kỳ này đã hoàn tất trong lượt trước; đã lấy lại kết quả, không mở Chrome.");return true;
 }
 internal static bool IsComplete(string report){var state=Latest(report);return state!=null&&File.Exists(report)&&Convert.ToString(state["State"])=="completed"&&AuditCompletion.IsVerified(report,state);}
 static int Number(Dictionary<string,object> data,string key){return data.ContainsKey(key)?Convert.ToInt32(data[key]):0;}
 internal static int[] ReadSignatureCounts(string report){
  int already=0,signed=0;var json=new JavaScriptSerializer();
  using(var csv=new TextFieldParser(report,Encoding.UTF8)){
   csv.TextFieldType=FieldType.Delimited;csv.SetDelimiters(",");csv.HasFieldsEnclosedInQuotes=true;
   string[] header=csv.ReadFields();if(header==null)return new[]{0,0};int column=Array.IndexOf(header,"AttachmentChecks"),idColumn=Array.IndexOf(header,"DossierId");
   if(column<0)return new[]{0,0};
   var latest=new Dictionary<string,string[]>();
   while(!csv.EndOfData){string[] row=csv.ReadFields();if(row!=null&&idColumn>=0&&idColumn<row.Length&&!String.IsNullOrWhiteSpace(row[idColumn]))latest[row[idColumn]]=row;}
   foreach(string[] row in latest.Values){if(column>=row.Length||String.IsNullOrWhiteSpace(row[column]))continue;
    object[] checks=json.DeserializeObject(row[column]) as object[];if(checks==null)continue;
    foreach(object item in checks){var check=item as Dictionary<string,object>;if(check==null||!check.ContainsKey("SignatureStatus"))continue;string status=Convert.ToString(check["SignatureStatus"]);if(status=="ALREADY_SIGNED")already++;else if(status=="SIGNED")signed++;}
   }
  }return new[]{already,signed};
 }
}
