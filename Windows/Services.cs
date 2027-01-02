using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Text;
namespace Lanscaner {
  public sealed class ServiceSample {
    public int port;
    public double ms;
    public string state,previous;
    internal bool Lost {get{return previous=="Доступен" && state!="Доступен";}}
  }
  public sealed class ServiceRun {
    public string date,profile,address;
    public ServiceSample[] samples;
    internal static readonly string[] Keys={"quick","extended","router","nas","printer","server","camera"};
    internal static readonly string[] Titles={"Быстрый","Расширенный","Роутер","NAS","Принтер","Сервер","IP-камера"};
    internal static readonly Dictionary<int,string> Labels=new Dictionary<int,string>{
      {80,"HTTP"},{443,"HTTPS"},{445,"SMB"},{631,"IPP"},{22,"SSH"},{8080,"HTTP"},{8443,"HTTPS"}};
    internal static int[] Ports(string key){
      switch(key){
        case "quick":return new[]{80,443,445,631,22};
        case "extended":return new[]{80,443,445,631,22,8080,8443};
        case "router":return new[]{80,443};
        case "nas":return new[]{445,80,443};
        case "printer":return new[]{631,80,443};
        case "server":return new[]{22,80,443,445};
        case "camera":return new[]{80,443,8080,8443};
        default:throw new ArgumentException("profile");
      }
    }
    internal void AppendTo(List<ServiceRun> history){
      foreach(var sample in samples){
        var old=history.SelectMany(r=>r.samples).FirstOrDefault(item=>item.port==sample.port);
        sample.previous=old==null?null:old.state;
      }
      history.Insert(0,this);
      if(history.Count>100)history.RemoveRange(100,history.Count-100);
    }
    internal static string Csv(IEnumerable<ServiceRun> history){
      var text=new StringBuilder("utc,ipv4,profile,port,state,ms,previous\r\n");
      foreach(var r in history)foreach(var row in r.samples)
        text.Append(String.Join(",",r.date,r.address,r.profile,row.port.ToString(),row.state,row.ms.ToString("F1",CultureInfo.InvariantCulture),row.previous)+"\r\n");
      return text.ToString();
    }
  }
}
