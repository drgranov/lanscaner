using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;

namespace Lanscaner {
  // A profile follows the hardware. A command or a map card addresses a single endpoint.
  internal static class DeviceRows {
    internal static string RowId(string network, Device d) {
      return network+"|"+(String.IsNullOrEmpty(d.MAC)?"-":d.MAC)+"|"+d.IP;
    }
    internal static Device Resolve(string network,IEnumerable<Device> visible,string id) {
      var matches=visible.Where(d=>RowId(network,d)==id).Take(2).ToArray();
      if(matches.Length!=1)throw new ArgumentException("Refresh list_devices and use its current id.");
      return matches[0];
    }
    internal static string ProfileKey(string network,string mac) {
      if(String.IsNullOrEmpty(mac))throw new ArgumentException("MAC");
      return network+"|"+mac;
    }
    internal static void Observe(string network,List<Device> output,Dictionary<string,Profile> book,bool full,DateTime at,Action<Device,Profile> apply) {
      foreach(var group in output.Where(d=>!String.IsNullOrEmpty(d.MAC)).GroupBy(d=>d.MAC)){
        var key=ProfileKey(network,group.Key);
        Profile p;
        if(!book.TryGetValue(key,out p)||p==null)p=new Profile();
        if(full){
          p.Observations++;
          var reply=group.FirstOrDefault(d=>d.Ping=="Ответил"||d.Ping=="Этот ПК");
          if(reply!=null)p.LastSeen=at;
          var named=group.FirstOrDefault(d=>!String.IsNullOrEmpty(d.Name));
          if(named!=null)p.Name=named.Name;
          p.LastIP=(reply??group.First()).IP;
          book[key]=p;
        }
        foreach(var d in group){
          d.Group=p.Group;d.Note=p.Note;
          d.Observations=p.Observations;
          d.LastSeen=p.LastSeen==DateTime.MinValue?"":p.LastSeen.ToString("yyyy-MM-dd HH:mm");
          apply(d,p);
        }
      }
    }
  }

  internal static class CardLayout {
    internal const int Width=208, Height=102;
    internal static string Key(string scope,Device d){return "map2:"+DeviceRows.RowId(scope,d);}
    static bool Parse(string text,out Point point){
      point=Point.Empty;
      if(text==null)return false;
      int x,y;var parts=text.Split(',');
      if(parts.Length!=2 || !Int32.TryParse(parts[0],out x) || !Int32.TryParse(parts[1],out y)
         || x<0 || y<0 || x>32000 || y>32000)return false;
      point=new Point(x,y);return true;
    }
    internal static bool Free(Point p,IEnumerable<Point> occupied){
      return !occupied.Any(q=>Math.Abs(p.X-q.X)<Width && Math.Abs(p.Y-q.Y)<Height);
    }
    internal static Dictionary<Device,Point> Arrange(string scope,List<Device> rows,int width,Func<string,string> read){
      var result=new Dictionary<Device,Point>();
      var ordered=rows.OrderBy(d=>d.IP,StringComparer.Ordinal).ToList();
      // Reserve explicit positions before considering the old shared position or the grid.
      foreach(var d in ordered){
        Point p;
        if(Parse(read(Key(scope,d)),out p)&&Free(p,result.Values))result.Add(d,p);
      }
      foreach(var group in ordered.GroupBy(d=>d.Identity)){
        Point p;
        if(!group.Any(d=>result.ContainsKey(d)) && Parse(read("map:"+scope+"|"+group.Key),out p) && Free(p,result.Values))
          result.Add(group.First(),p);
      }
      int cols=Math.Max(1,(width-24)/222),index=0;
      foreach(var d in ordered.Where(d=>!result.ContainsKey(d))){
        Point p;
        do{p=new Point(14+index%cols*222,22+index/cols*110);index++;}while(!Free(p,result.Values));
        result.Add(d,p);
      }
      return result;
    }
  }
}
