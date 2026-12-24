$ErrorActionPreference='Stop'
$root=Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$directory=Join-Path $root 'CENMAudit/browsers';$url=[IO.File]::ReadAllText((Join-Path $directory 'opera-download-url.txt'))
$source=Join-Path $directory 'opera-setup.exe';$length=(Get-Item $source).Length
$prefix=Join-Path $directory 'opera-prefix.bin'
$inputStream=[IO.File]::Open($source,'Open','Read','ReadWrite');$output=[IO.File]::Create($prefix)
try{$buffer=[byte[]]::new(65536);$remaining=$length;while($remaining -gt 0){$n=$inputStream.Read($buffer,0,[int][math]::Min($remaining,$buffer.Length));if($n -le 0){throw 'Incomplete Opera prefix'};$output.Write($buffer,0,$n);$remaining-=$n}}finally{$inputStream.Dispose();$output.Dispose()}
Add-Type @'
using System;using System.IO;using System.Net;using System.Threading.Tasks;using System.Collections.Generic;
public static class OperaRangeDownload {
 public static void Complete(string url,string directory,long prefix,long total){ServicePointManager.DefaultConnectionLimit=12;var tasks=new List<Task>();for(int i=0;i<8;i++){int part=i;long first=prefix+(total-prefix)*i/8,last=prefix+(total-prefix)*(i+1)/8-1;tasks.Add(Task.Run(()=>{string file=Path.Combine(directory,"opera-part-"+part+".bin");Exception failure=null;for(int attempt=0;attempt<3;attempt++)try{var request=(HttpWebRequest)WebRequest.Create(url);request.AddRange(first,last);request.Timeout=90000;request.ReadWriteTimeout=90000;using(var response=(HttpWebResponse)request.GetResponse()){if(response.StatusCode!=HttpStatusCode.PartialContent)throw new IOException("Server refused a bounded range");using(var output=File.Create(file))using(var input=response.GetResponseStream())input.CopyTo(output);}if(new FileInfo(file).Length!=last-first+1)throw new IOException("Incomplete Opera range");return;}catch(Exception error){failure=error;}throw failure;}));}Task.WaitAll(tasks.ToArray());using(var output=File.Create(Path.Combine(directory,"opera-complete.exe"))){using(var prefixInput=File.OpenRead(Path.Combine(directory,"opera-prefix.bin")))prefixInput.CopyTo(output);for(int i=0;i<8;i++)using(var input=File.OpenRead(Path.Combine(directory,"opera-part-"+i+".bin")))input.CopyTo(output);}if(new FileInfo(Path.Combine(directory,"opera-complete.exe")).Length!=total)throw new IOException("Opera output length mismatch");}
}
'@
$request=[Net.HttpWebRequest]::Create($url);$request.Method='HEAD';$response=$request.GetResponse();try{$total=$response.ContentLength}finally{$response.Dispose()}
if($length -le 0 -or $length -ge $total){throw 'Unexpected partial download size'}
[OperaRangeDownload]::Complete($url,$directory,$length,$total)
$signature=Get-AuthenticodeSignature (Join-Path $directory 'opera-complete.exe')
if($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'Opera'){throw 'Opera publisher verification failed'}
& (Join-Path $directory 'tools/7za.exe') x (Join-Path $directory 'opera-complete.exe') ('-o'+(Join-Path $directory 'opera-extracted')) -y|Select-Object -Last 4
'Opera official installer completed and publisher verified.'
