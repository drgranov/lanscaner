using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Threading.Tasks;
using System.Windows.Forms;
using Microsoft.VisualBasic.FileIO;
namespace Lanscaner {
  sealed partial class MainWindow {
    static readonly string[] urls={"oui/oui.csv","oui28/mam.csv","oui36/oui36.csv","iab/iab.csv"};
    void Merge(Dictionary<string,string> source) {
      foreach(var p in source)Engine.Vendors[p.Key]=p.Value;
    }
    void LoadUpdates(){
      foreach(var path in urls){
        var json=db.Get(path);
        if(json!=null)Merge(Engine.Json().Deserialize<Dictionary<string,string>>(json));
      }
    }
    static Dictionary<string,string> Fetch(int index){
      var req=(HttpWebRequest)WebRequest.Create("https://standards-oui.ieee.org/"+urls[index]);
      req.Timeout=req.ReadWriteTimeout=18000;req.AllowAutoRedirect=false;
      using(var response=(HttpWebResponse)req.GetResponse())
      using(var stream=response.GetResponseStream())
      using(var buffer=new MemoryStream()){
        if(response.StatusCode!=HttpStatusCode.OK)throw new IOException(response.StatusCode.ToString());
        byte[] bytes=new byte[16384];int n;
        while((n=stream.Read(bytes,0,bytes.Length))>0){
          if(buffer.Length+n>24000000)throw new InvalidDataException();
          buffer.Write(bytes,0,n);
        }
        buffer.Position=0;
        return ParseRegistry(buffer,new[]{6,7,9,9}[index],new[]{35000,3000,3000,4000}[index]);
      }
    }
    readonly string[] registryStatus={"—","—","—","—"};
    static readonly string[] registryNames={"MA-L","MA-M","MA-S","IAB"};
    async void StartUpdate(){
      if(updatingDb || db==null)return;
      updatingDb=true;
      try {
        for(int i=0;i<4;i++){
          int index=i;registryStatus[i]="…";
          try {
            var entries=await Task.Run(()=>Fetch(index));
            if(IsDisposed)return;
            db.Put(urls[i],Engine.Json().Serialize(entries));Merge(entries);
            registryStatus[i]="✓ "+entries.Count;
          }catch(Exception err){registryStatus[i]="✗ "+err.Message;}
        }
        if(!IsDisposed) {
          foreach(var item in rows)item.Vendor=Engine.Lookup(item.MAC);
          Render();
        }
      }catch(Exception err){if(!IsDisposed)info.Text=err.Message;}
      finally{updatingDb=false;}
    }
    void Registries(){
      if(db==null)return;
      FlowLayoutPanel body;
      using(var f=Dialog("Базы",535,310,out body))
      using(var tick=new Timer{Interval=200}){
        var lines=registryNames.Select(name=>new Label{Width=475,Height=44}).ToArray();
        body.Controls.AddRange(lines);
        var run=Add(body,"Обновить",StartUpdate);
        Action draw=()=>{
          run.Enabled=!updatingDb;
          for(int i=0;i<4;i++){
            string status=registryStatus[i];lines[i].Text=registryNames[i]+" · "+status;
            lines[i].ForeColor=status.StartsWith("✗")?System.Drawing.Color.IndianRed:status.StartsWith("✓")?
              (night?System.Drawing.Color.SpringGreen:System.Drawing.Color.DarkGreen):ForeColor;
          }
        };
        tick.Tick+=(s,e)=>draw();draw();tick.Start();f.ShowDialog(this);
      }
    }
    public class Home {
      public string mac{get;set;}
      public string name{get;set;}
      public string name_by_user{get;set;}
      public string disabled_by{get;set;}
      public string[][] connections{get;set;}
    }
    public class RegistryFile {public RegistryData data{get;set;}}
    public class RegistryData {public Home[] devices{get;set;}}
    internal static Dictionary<string,string> HomeNames(string raw){
      var json=Engine.Json();
      Home[] items;
      if(raw.TrimStart().StartsWith("["))items=json.Deserialize<Home[]>(raw);
      else {
        var root=json.Deserialize<RegistryFile>(raw);
        if(root==null || root.data==null)throw new InvalidDataException();
        items=root.data.devices;
      }
      var names=new Dictionary<string,string>();
      foreach(var item in items??new Home[0]){
        if(item==null || item.disabled_by!=null)continue;
        string name=(String.IsNullOrWhiteSpace(item.name_by_user)?item.name:item.name_by_user);
        if(String.IsNullOrWhiteSpace(name)||name.Length>255||name.Any(char.IsControl))continue;
        var macs=(item.connections??new string[0][]).Where(pair=>pair!=null&&pair.Length==2&&pair[0]=="mac").Select(pair=>pair[1]).Concat(new[]{item.mac});
        foreach(var address in macs) {
          string hex=(address??"").Replace(":","").Replace("-","");
          if(hex.Length!=12 || !hex.All(Uri.IsHexDigit))continue;
          string mac=Engine.Mac(Enumerable.Range(0,6).Select(i=>Convert.ToByte(hex.Substring(i*2,2),16)).ToArray());
          if(mac=="")continue;
          string old;
          names[mac]=names.TryGetValue(mac,out old)&&old!=name.Trim()?"":name.Trim();
        }
      }
      return names.Where(k=>k.Value!="").ToDictionary(k=>k.Key,k=>k.Value);
    }
    void Import(){
      if(Network==null || !writable || db==null)return;
      using(var pick=new OpenFileDialog{Filter="Home Assistant / JSON|core.device_registry;*.json|*.*|*.*"}){
        if(pick.ShowDialog(this)!=DialogResult.OK)return;
        if(new FileInfo(pick.FileName).Length>8000000)throw new InvalidDataException();
        var list=HomeNames(File.ReadAllText(pick.FileName));
        if(list.Count==0)throw new InvalidDataException();
        var updated=new Dictionary<string,Profile>(book);int count=0;
        foreach(var item in list) {
          string mac=item.Key;
          string key=Network.Id+"|"+mac;
          Profile p;if(!updated.TryGetValue(key,out p))p=new Profile();
          updated[key]=new Profile{Alias=p.Alias,Note=p.Note,Group=p.Group,Link=p.Link,LastIP=p.LastIP,
            LastSeen=p.LastSeen,Observations=p.Observations,Name=p.Name,Home=item.Value};
          count++;
        }
        db.Put("profiles",Engine.Json().Serialize(updated));book=updated;
        foreach(var d in rows){Profile p;if(!String.IsNullOrEmpty(d.MAC) && book.TryGetValue(Key(d),out p))ApplyHome(d,p);}
        Render();MessageBox.Show(T("Умный дом")+" · "+count);
      }
    }
    void ApplyHome(Device d,Profile p){
      if(String.IsNullOrWhiteSpace(p.Alias) && !String.IsNullOrEmpty(p.Home)){d.Name=p.Home;d.Source="Умный дом";}
    }
  }
}
