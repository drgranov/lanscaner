using System;
using System.Collections.Generic;
using System.Linq;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
namespace Lanscaner {
  public sealed class Profile {
    public string Name = "", Alias = "", LastIP = "", Note="", Home="", Link="", Group="";
    public DateTime LastSeen;
    internal Profile Copy(){return (Profile)MemberwiseClone();}
    public int Observations;
  }

  public class Device {
    public string IP {get;set;}
    public string MAC {get;set;}
    public string Vendor {get;set;}
    public string Name {get;set;}
    public string Ping {get;set;}
    public string Source {get;set;}
    public string Kind {get;set;}
    public int Observations {get;set;}
    public string LastSeen {get;set;}
    public string Note {get;set;}
    public string Group {get;set;}
    public string Mdns,NetBios,Ssdp;
    public string DNS {get;set;}
    public string Identity {get{return String.IsNullOrEmpty(MAC)?IP:MAC;}}
    public string[] Values() {
      return new[]{IP, Name, MAC, Vendor, Ping, Kind, Source, Observations.ToString(), LastSeen, DNS, Group, Note, Mdns, NetBios, Ssdp};
    }
  }

  sealed class Lan {
    internal int Index;
    internal uint IP, Mask;
    internal string Id, Label, Mac, Gateway;
    internal uint First { get { return (IP & Mask) + 1; } }
    internal uint Last { get { return (IP | ~Mask) - 1; } }
    internal bool Contains(uint n) { return n >= First && n <= Last; }
    internal static bool Eligible(uint n, uint mask) {
      uint host = ~mask;
      return host >= 3 && host <= 255 && (host & (host + 1)) == 0 &&
        (n >> 24 == 10 || n >> 20 == 0xAC1 || n >> 16 == 0xC0A8) &&
        (n & host) != 0 && (n & host) != host;
    }
    public override string ToString() { return Label + "  ·  " + Text(IP); }
    internal static uint Number(IPAddress ip) {
      byte[] b = ip.GetAddressBytes();
      return ((uint)b[0]<<24) | ((uint)b[1]<<16) | ((uint)b[2]<<8) | b[3];
    }
    internal static string Text(uint n) {
      return new IPAddress(new byte[]{(byte)(n>>24),(byte)(n>>16),(byte)(n>>8),(byte)n}).ToString();
    }
    internal static IEnumerable<Lan> All() {
      foreach(var nic in NetworkInterface.GetAllNetworkInterfaces()) {
        if(nic.OperationalStatus!=OperationalStatus.Up ||
          (nic.NetworkInterfaceType!=NetworkInterfaceType.Ethernet &&
           nic.NetworkInterfaceType!=NetworkInterfaceType.Wireless80211)) continue;
        var props=nic.GetIPProperties();
        foreach(var ua in props.UnicastAddresses) {
          if(ua.Address.AddressFamily!=AddressFamily.InterNetwork || ua.IPv4Mask==null) continue;
          uint n=Number(ua.Address), mask=Number(ua.IPv4Mask);
          if(!Eligible(n,mask)) continue;
          yield return new Lan { IP=n,Mask=mask,Index=props.GetIPv4Properties().Index,
            Gateway=props.GatewayAddresses.Select(g=>g.Address).Where(a=>a.AddressFamily==AddressFamily.InterNetwork).Select(a=>a.ToString()).FirstOrDefault(),
            Id=nic.Id+"/"+Text(n & mask)+"/"+Text(mask),Label=nic.Name,
            Mac=Engine.Mac(nic.GetPhysicalAddress().GetAddressBytes()) };
        }
      }
    }
    internal bool Active() { return All().Any(l=>l.Index==Index && l.IP==IP && l.Id==Id && l.Gateway==Gateway); }
  }

  static partial class Engine {
    internal static string Mac(byte[] bytes) {
      if(bytes.Length!=6 || (bytes[0]&1)!=0 || bytes.All(b=>b==0)) return "";
      return BitConverter.ToString(bytes).Replace('-',':');
    }
    internal static bool Local(string mac) { return mac.Length==17 && (Convert.ToByte(mac.Substring(0,2),16)&2)!=0; }
  }
  public class Snapshot {
    public string Id;
    public DateTime At;
    public List<Device> Items;
    public override string ToString(){return At.ToLocalTime().ToString("yyyy-MM-dd HH:mm:ss")+" · "+Items.Count;}
    internal Dictionary<string,Device> Responses(){
      return Items.Where(d=>d.Ping=="Ответил").GroupBy(d=>d.Identity).ToDictionary(g=>g.Key,g=>g.First());
    }
    internal IEnumerable<string> Changes(Snapshot earlier) {
      var current=Responses();var previous=earlier.Responses();
      foreach(var id in previous.Keys.Union(current.Keys)) {
        Device old,now;
        previous.TryGetValue(id,out old);current.TryGetValue(id,out now);
        if(now==null)yield return "−  "+old.IP+"  "+id+"  "+old.Name;
        else if(old==null)yield return "+  "+now.IP+"  "+id+"  "+now.Name;
        else if(old.IP!=now.IP || old.Name!=now.Name)yield return id+"  "+old.IP+" "+old.Name+" → "+now.IP+" "+now.Name;
      }
    }
  }
  sealed partial class MainWindow {
    internal static byte[] Packet(string mac) {
      var bytes=mac.Split(':').Select(x=>Convert.ToByte(x,16)).ToArray();
      if(Engine.Mac(bytes)!=mac || mac=="")throw new ArgumentException("MAC");
      return Enumerable.Repeat((byte)255,6).Concat(Enumerable.Repeat(bytes,16).SelectMany(x=>x)).ToArray();
    }
  }
  sealed partial class MainWindow {
    internal static Dictionary<string,string> ParseLeases(string text,Lan lan){
      var result=new Dictionary<string,string>();
      foreach(var line in text.Split('\n')){
        var fields=line.Split(new[]{' ','\t'},StringSplitOptions.RemoveEmptyEntries);
        IPAddress ip;long expires;
        if(fields.Length<4 || !long.TryParse(fields[0],out expires) ||
           (expires!=0 && expires<DateTimeOffset.UtcNow.ToUnixTimeSeconds()) ||
           !IPAddress.TryParse(fields[2],out ip) || ip.AddressFamily!=System.Net.Sockets.AddressFamily.InterNetwork ||
           !lan.Contains(Lan.Number(ip)) || fields[3]=="*" || fields[3].Length>253 ||
           fields[3].Any(c=>!char.IsLetterOrDigit(c) && "-._".IndexOf(c)<0))continue;
        var mac=fields[1].ToUpperInvariant();
        if(mac.Length!=17 || mac.Split(':').Length!=6 || mac.Split(':').Any(x=>x.Length!=2 || !x.All(Uri.IsHexDigit)))continue;
        result[mac]=fields[3];
      }
      return result;
    }
  }
  sealed partial class MainWindow {
    internal static bool ValidRange(Lan lan,string start,string end,out uint a,out uint b) {
      IPAddress x,y;a=b=0;
      if(!IPAddress.TryParse(start,out x)||!IPAddress.TryParse(end,out y)||
         x.AddressFamily!=System.Net.Sockets.AddressFamily.InterNetwork || y.AddressFamily!=x.AddressFamily)return false;
      a=Lan.Number(x);b=Lan.Number(y);
      return Lan.Text(a)==start && Lan.Text(b)==end && lan.Contains(a)&&lan.Contains(b)&&a<=b;
    }
  }
}
