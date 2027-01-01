using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Text.RegularExpressions;
using System.Threading.Tasks;

namespace Lanscaner {
  // Passive hints only. Do not request the URLs in advertisements.
  internal sealed class Discovery : IDisposable {
    readonly Lan lan;
    readonly List<UdpClient> clients=new List<UdpClient>();
    readonly Dictionary<string,Tuple<DateTime,string>> names=new Dictionary<string,Tuple<DateTime,string>>();
    volatile bool closed;
    internal Discovery(Lan selected){
      lan=selected;
      Join("224.0.0.251",5353);
      Join("239.255.255.250",1900);
    }
    void Join(string group,int port){
      var client=new UdpClient(AddressFamily.InterNetwork);
      try{
        client.Client.SetSocketOption(SocketOptionLevel.Socket,SocketOptionName.ReuseAddress,true);
        client.Client.Bind(new IPEndPoint(IPAddress.Any,port));
        client.JoinMulticastGroup(IPAddress.Parse(group),IPAddress.Parse(Lan.Text(lan.IP)));
        clients.Add(client);
        Listen(client,port);
      }catch(SocketException){client.Close();}
    }
    async void Listen(UdpClient client,int port){
      try{
        while(!closed){
          var packet=await client.ReceiveAsync().ConfigureAwait(false);
          var source=packet.RemoteEndPoint.Address;
          if(packet.Buffer.Length>9000 || !lan.Contains(Lan.Number(source)))continue;
          string value=port==5353?Mdns(packet.Buffer,source):Ssdp(Encoding.ASCII.GetString(packet.Buffer));
          if(value.Length>0)lock(names)names[port+"/"+source]=Tuple.Create(DateTime.UtcNow,value);
        }
      }catch(ObjectDisposedException){}catch(SocketException){}
    }
    internal string Get(string ip,int port){
      Tuple<DateTime,string> value;
      lock(names)return names.TryGetValue(port+"/"+ip,out value)&&DateTime.UtcNow-value.Item1<TimeSpan.FromMinutes(3)?value.Item2:"";
    }
    public void Dispose(){closed=true;foreach(var c in clients)c.Close();}
    static int Word(byte[] b,int p){if(p<0||p+2>b.Length)throw new InvalidDataException();return (b[p]<<8)+b[p+1];}
    static string Label(byte[] b,ref int cursor){
      int pos=cursor,end=-1;
      var parts=new List<string>();
      for(int i=0;i<64 && pos<b.Length;i++){
        int n=b[pos++];
        if(n==0){cursor=end<0?pos:end;return String.Join(".",parts);}
        if((n&192)==192){
          int dest=Word(b,pos-1)&16383;
          if(dest>=pos-1)throw new InvalidDataException();
          if(end<0)end=pos+1;
          pos=dest;continue;
        }
        if(n>63 || pos+n>b.Length)throw new InvalidDataException();
        parts.Add(Encoding.UTF8.GetString(b,pos,n));pos+=n;
      }
      throw new InvalidDataException();
    }
    internal static string Mdns(byte[] b,IPAddress source){
      try{
        if(b.Length<12 || (b[2]&128)==0)return "";
        int p=12;
        int total=Word(b,6)+Word(b,8)+Word(b,10);
        if(total>256 || Word(b,4)>64)return "";
        for(int q=0;q<Word(b,4);q++){Label(b,ref p);p+=4;}
        for(int i=0;i<total;i++){
          var name=Label(b,ref p);
          int size=Word(b,p+8);
          if(p+10+size>b.Length)return "";
          if(Word(b,p)==1 && (Word(b,p+2)&32767)==1 && (Word(b,p+4)!=0 || Word(b,p+6)!=0) &&
             size==4 && source.GetAddressBytes().SequenceEqual(b.Skip(p+10).Take(4)) &&
             name.Length<=253 && !name.Any(char.IsControl) && name.EndsWith(".local",StringComparison.OrdinalIgnoreCase))return name;
          p+=10+size;
        }
      }catch(InvalidDataException){}
      return "";
    }
    internal static string Ssdp(string message){
      if(!message.StartsWith("NOTIFY * HTTP/1.1\r\n",StringComparison.OrdinalIgnoreCase))return "";
      foreach(var line in message.Split('\n')){
        if(!line.StartsWith("SERVER:",StringComparison.OrdinalIgnoreCase))continue;
        string value=line.Substring(7).Trim();
        if(value.Length<=180 && !value.Any(char.IsControl))return value;
      }
      return "";
    }
    internal static Dictionary<string,string> NetBios(string text,Lan network){
      var result=new Dictionary<string,string>();
      foreach(var line in text.Split('\n')){
        var match=Regex.Match(line,@"^\s*(\S{1,15})\s+<(?:00|20)>\s+\S+\s+([0-9.]+)\s+");
        IPAddress ip;
        if(match.Success && IPAddress.TryParse(match.Groups[2].Value,out ip) && network.Contains(Lan.Number(ip)))
          result[ip.ToString()]=match.Groups[1].Value;
      }
      return result;
    }
    internal static async Task<Dictionary<string,string>> Cached(Lan lan){
      try{
        var start=new ProcessStartInfo(Path.Combine(Environment.SystemDirectory,"nbtstat.exe"),"-c"){
          CreateNoWindow=true,UseShellExecute=false,RedirectStandardOutput=true
        };
        using(var proc=Process.Start(start)){
          var read=proc.StandardOutput.ReadToEndAsync();
          if(await Task.WhenAny(read,Task.Delay(1200))==read)return NetBios(await read,lan);
          proc.Kill();
        }
      }catch(System.ComponentModel.Win32Exception){}catch(IOException){}catch(InvalidOperationException){}
      return new Dictionary<string,string>();
    }
  }
}
