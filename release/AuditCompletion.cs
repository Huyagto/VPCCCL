using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Text;
using System.Text.RegularExpressions;
using System.Web.Script.Serialization;
using Microsoft.VisualBasic.FileIO;
internal static class AuditCompletion {
 static readonly object gate=new object();static readonly Dictionary<string,Tuple<string,bool>> cache=new Dictionary<string,Tuple<string,bool>>();
 static string Field(string[] row,Dictionary<string,int> header,string key){int index;return header.TryGetValue(key,out index)&&row!=null&&index<row.Length?row[index]:"";}
 static string Name(string value){value=(value??"").Normalize(NormalizationForm.FormKC).Trim();return value.EndsWith(".pdf",StringComparison.OrdinalIgnoreCase)?value.Substring(0,value.Length-4):value;}
 internal static bool RowVerified(string[] row,Dictionary<string,int> header){
  if(!String.IsNullOrWhiteSpace(Field(row,header,"Error")))return false;
  string status=Field(row,header,"SignatureStatus");
  if(status=="NO_FILE")return Field(row,header,"ContentStatus")=="NO_FILE"&&Field(row,header,"UploadStatus")=="NOT_UPLOADED";
  if(status!="SIGNED"&&status!="ALREADY_SIGNED"&&status!="SEE_ATTACHMENT_CHECKS"&&status!="SOURCE_FILE_EMPTY")return false;
  try{
   var checks=new JavaScriptSerializer{MaxJsonLength=Int32.MaxValue}.DeserializeObject(Field(row,header,"AttachmentChecks")) as object[];
   string[] expected=Field(row,header,"AttachmentNames").Split(new[]{" | "},StringSplitOptions.RemoveEmptyEntries);
   if(checks==null||checks.Length==0||checks.Length!=expected.Length)return false;
   var names=new HashSet<string>(StringComparer.OrdinalIgnoreCase);
   foreach(var item in checks){var check=item as Dictionary<string,object>;object signature,name;if(check==null||!check.TryGetValue("SignatureStatus",out signature)||!check.TryGetValue("Name",out name)||String.IsNullOrWhiteSpace(Convert.ToString(name)))return false;
    string sig=Convert.ToString(signature);object source,error;
    if(check.TryGetValue("Error",out error)&&!String.IsNullOrWhiteSpace(Convert.ToString(error)))return false;
    if(sig!="SIGNED"&&sig!="ALREADY_SIGNED"&&(sig!="SOURCE_FILE_EMPTY"||!check.TryGetValue("Source",out source)||Convert.ToString(source)!="EMPTY_SIGNING_SOURCE"))return false;names.Add(Name(Convert.ToString(name)));
   }return names.SetEquals(expected.Select(Name));
  }catch{return false;}
 }
 internal static bool IsVerified(string report,Dictionary<string,object> state){
  if(state==null||!File.Exists(report)||!state.ContainsKey("Count"))return false;
  if(state.ContainsKey("PendingDossiers")&&Convert.ToInt32(state["PendingDossiers"])>0)return false;
  var info=new FileInfo(report);
  if(state.ContainsKey("CompletionVersion")&&Convert.ToInt32(state["CompletionVersion"])==2&&state.ContainsKey("ReportLength")&&Convert.ToInt64(state["ReportLength"])==info.Length)return true;
  string stamp=info.Length+":"+info.LastWriteTimeUtc.Ticks+":"+Convert.ToString(state["Count"]);
  lock(gate){Tuple<string,bool> previous;if(cache.TryGetValue(report,out previous)&&previous.Item1==stamp)return previous.Item2;}
  bool valid=false;
  try{
   using(var stream=new FileStream(report,FileMode.Open,FileAccess.Read,FileShare.ReadWrite|FileShare.Delete))using(var csv=new TextFieldParser(stream,Encoding.UTF8)){
    csv.SetDelimiters(",");csv.HasFieldsEnclosedInQuotes=true;string[] fields=csv.ReadFields();if(fields==null)return false;
    var header=new Dictionary<string,int>(StringComparer.OrdinalIgnoreCase);for(int i=0;i<fields.Length;i++)header[fields[i]]=i;
    var latest=new Dictionary<string,string[]>();while(!csv.EndOfData){string[] row=csv.ReadFields();string id=Field(row,header,"DossierId");if(Regex.IsMatch(id,@"^[1-9][0-9]{0,31}$"))latest[id]=row;}
    valid=latest.Count==Convert.ToInt32(state["Count"])&&latest.Values.All(row=>RowVerified(row,header));
   }
  }catch{valid=false;}
  lock(gate){cache[report]=Tuple.Create(stamp,valid);}return valid;
 }
}
