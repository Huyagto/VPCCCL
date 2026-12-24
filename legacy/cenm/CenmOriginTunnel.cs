using System;
using System.IO;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Threading.Tasks;
public sealed class CenmOriginTunnel:IDisposable {
 readonly TcpListener listener;readonly IPAddress address;volatile bool stopped;
 public int Port {get;private set;}
 public CenmOriginTunnel(string ip){address=IPAddress.Parse(ip);listener=new TcpListener(IPAddress.Loopback,0);listener.Start();Port=((IPEndPoint)listener.LocalEndpoint).Port;Task.Run((Action)Accept);}
 void Accept(){while(!stopped)try{var client=listener.AcceptTcpClient();Task.Run(()=>Serve(client));}catch(SocketException){if(stopped)return;}catch(ObjectDisposedException){return;}}
 async Task Serve(TcpClient client){using(client){try{var input=client.GetStream();var header=new MemoryStream();int last=0;while(header.Length<16384){int b=input.ReadByte();if(b<0)return;header.WriteByte((byte)b);last=((last<<8)|b);if(last==0x0D0A0D0A)break;}string line=Encoding.ASCII.GetString(header.ToArray()).Split('\n')[0].Trim();if(!String.Equals(line,"CONNECT hcm.cenm.vn:443 HTTP/1.1",StringComparison.OrdinalIgnoreCase)&&!String.Equals(line,"CONNECT hcm.cenm.vn:443 HTTP/1.0",StringComparison.OrdinalIgnoreCase))return;using(var remote=new TcpClient()){await remote.ConnectAsync(address,443);byte[] ok=Encoding.ASCII.GetBytes("HTTP/1.1 200 Connection Established\r\n\r\n");await input.WriteAsync(ok,0,ok.Length);var output=remote.GetStream();await Task.WhenAny(input.CopyToAsync(output),output.CopyToAsync(input));}}catch(IOException){}catch(SocketException){}catch(ObjectDisposedException){}}}
 public void Dispose(){stopped=true;listener.Stop();}
}
