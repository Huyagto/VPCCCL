using System;
using System.IO;
using VPCCOffice;
using PdfSharp.Pdf;
using PdfSharp.Pdf.IO;
class OfficeIntegration {
 static void Check(bool ok,string name){if(!ok)throw new Exception(name);Console.WriteLine("PASS "+name);}
 static void Main(){string root=Path.Combine(Path.GetTempPath(),"VPCCOffice-test-"+Guid.NewGuid().ToString("N"));Directory.CreateDirectory(root);
 try{var s=new Store(root);s.Add("admin","test-password-123","Quản trị");Check(!s.Login("admin","wrong"),"wrong password rejected");Check(s.Login("admin","test-password-123"),"admin login");
 string source=Path.Combine(root,"fixture.pdf");using(var p=new PdfDocument()){p.AddPage();p.AddPage();p.AddPage();p.Save(source);}string doc=s.Import(source);
 string edited=s.Edit(doc,"Xóa trang",new[]{2},"",null);using(var p=PdfReader.Open(edited,PdfDocumentOpenMode.Import))Check(p.PageCount==2,"delete page output");using(var p=PdfReader.Open(doc,PdfDocumentOpenMode.Import))Check(p.PageCount==3,"original preserved");
 string rotated=s.Edit(doc,"Xoay trang",new[]{1},"",null);using(var p=PdfReader.Open(rotated,PdfDocumentOpenMode.Import))Check(p.Pages[0].Rotate==90,"rotation");
 string extracted=s.Edit(doc,"Trích trang",new[]{3},"",null);using(var p=PdfReader.Open(extracted,PdfDocumentOpenMode.Import))Check(p.PageCount==1,"extract");
 string merged=s.Edit(doc,"Ghép PDF",new int[0],"",source);using(var p=PdfReader.Open(merged,PdfDocumentOpenMode.Import))Check(p.PageCount==6,"merge");
 string note=s.Edit(doc,"Thêm ghi chú",new[]{1},"Ghi chú văn phòng",null);using(var p=PdfReader.Open(note,PdfDocumentOpenMode.Import))Check(p.Pages[0].Annotations.Count==1,"annotation");
 bool blocked=false;try{s.Edit(doc,"Xóa trang",new[]{1,2,3},"",null);}catch{blocked=true;}Check(blocked,"cannot remove every page");
 s.Add("viewer","viewer-password-123","Chỉ xem");s.Login("viewer","viewer-password-123");blocked=false;try{s.Trash(doc);}catch(UnauthorizedAccessException){blocked=true;}Check(blocked && File.Exists(doc),"viewer cannot delete");blocked=false;try{s.Import(source);}catch(UnauthorizedAccessException){blocked=true;}Check(blocked,"viewer cannot import");blocked=false;try{s.Edit(doc,"Xoay trang",new[]{1},"",null);}catch(UnauthorizedAccessException){blocked=true;}Check(blocked,"viewer cannot edit");blocked=false;try{s.Add("baduser","password-123","Quản trị");}catch(UnauthorizedAccessException){blocked=true;}Check(blocked,"viewer cannot create accounts");
 var reload=new Store(root);Check(reload.Login("admin","test-password-123"),"encrypted account persistence");reload.Trash(doc);Check(!File.Exists(doc)&&Directory.GetFiles(Path.Combine(root,"trash")).Length==1,"recoverable trash");
 }finally{Directory.Delete(root,true);}}
}
