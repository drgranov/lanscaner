using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
namespace Lanscaner {
  static class ModelTests {
#if PORTABLE_TEST
    static void Main(){
      var path=Path.Combine(Path.GetTempPath(),Guid.NewGuid()+".sqlite3");
      int count=0;
      try {
        Run((ok,test)=>{if(!ok)throw new Exception(test);Console.WriteLine("PASS "+test);count++;},path);
        Console.WriteLine("Passed "+count);
      } finally {File.Delete(path);}
    }
#endif
    static void CheckRows(Action<bool,string> check){
      string mac="02:00:00:00:00:01";
      var first=new Device{IP="192.0.2.5",MAC=mac,Ping="Нет ответа"};
      var second=new Device{IP="192.0.2.6",MAC=mac,Ping="Ответил"};
      var other=new Device{IP=first.IP,MAC="02:00:00:00:00:02"};
      var rows=new List<Device>{first,second};
      string id=DeviceRows.RowId("wifi",second);
      check(id!=DeviceRows.RowId("wifi",first) && DeviceRows.Resolve("wifi",rows,id)==second,"distinct targets for one MAC");
      check(id!=DeviceRows.RowId("lan",second),"adapter isolation");
      check(DeviceRows.RowId("wifi",other)!=DeviceRows.RowId("wifi",first),"reassigned IP cannot inherit id");
      bool rejected=false;
      try{DeviceRows.Resolve("wifi",new[]{first},id);}catch(ArgumentException){rejected=true;}
      check(rejected,"filtered target cannot select another IP");
      var missing=new Device{IP=first.IP,MAC=""};
      check(DeviceRows.RowId("wifi",missing)!=DeviceRows.RowId("wifi",first),"unknown MAC isolated");
      var book=new Dictionary<string,Profile>();
      var now=DateTime.UtcNow;
      DeviceRows.Observe("wifi",rows,book,true,now,(d,p)=>{});
      check(book.Count==1 && first.Observations==1 && second.Observations==1 && book.Values.Single().LastSeen==now,"one observation per MAC and scan");
      DeviceRows.Observe("wifi",rows,book,false,now.AddSeconds(5),(d,p)=>{});
      check(book.Values.Single().Observations==1,"cache does not add observations");
      using(var db=new Store(":memory:")){
        db.Put("map:demo|"+mac,"14,22");
        var old=CardLayout.Arrange("demo",rows,900,db.Get);
        check(old[first].X==14 && CardLayout.Free(old[second],new[]{old[first]}),"legacy card placement without overlap");
        db.Put(CardLayout.Key("demo",first),"120,85");
        db.Put(CardLayout.Key("demo",second),"450,85");
        rows.Reverse();
        var moved=CardLayout.Arrange("demo",rows,600,db.Get);
        check(moved[first].X==120 && moved[second].X==450,"per-address positions survive reorder");
        db.Put(CardLayout.Key("demo",second),"122,88");
        var conflict=CardLayout.Arrange("demo",rows,180,db.Get);
        check(CardLayout.Free(conflict[first],new[]{conflict[second]}),"resolve saved card collision");
      }
    }
    internal static void Run(Action<bool,string> check,string path){
      CheckRows(check);
      var csv="Registry,Assignment,Organization Name,Organization Address\r\nMA-L,ABCDEF,\"Lights, Inc\",X\r\n";
      var raw=System.Text.Encoding.UTF8.GetBytes(csv);
      check(MainWindow.ParseRegistry(new MemoryStream(raw),6,1)["ABCDEF"]=="Lights, Inc","IEEE quoted field");
      bool bad=false;
      try{MainWindow.ParseRegistry(new MemoryStream(raw),6,2);}catch(InvalidDataException){bad=true;}
      check(bad,"IEEE partial download rejected");
      check(ServiceRun.Ports("quick").Length==5 && ServiceRun.Ports("extended").Length==7,"service profiles");
      check(ServiceRun.Ports("router").SequenceEqual(new[]{80,443}),"web only router");
      var log=new List<ServiceRun>();
      foreach(string state in new[]{"Доступен","Отказ","Отказ"}){
        var item=new ServiceRun{profile="nas",address="192.168.1.2",date="2027",samples=new[]{new ServiceSample{port=445,state=state,ms=3.5}}};
        item.AppendTo(log);
      }
      check(log[1].samples[0].Lost && !log[0].samples[0].Lost,"service loss without repeats");
      check(ServiceRun.Csv(log).Contains("445,Отказ,3.5,Доступен"),"service CSV");
      for(int n=0;n<105;n++)new ServiceRun{samples=new ServiceSample[0]}.AppendTo(log);
      check(log.Count==100,"service retention");
      var lan=new Lan{IP=0xc0a80114,Mask=0xffffff00};
      var record=new byte[]{0,0,132,0,0,0,0,1,0,0,0,0,2,112,99,5,108,111,99,97,108,0,0,1,0,1,0,0,0,60,0,4,192,168,1,4};
      var sender=System.Net.IPAddress.Parse("192.168.1.4");
      check(Discovery.Mdns(record,sender)=="pc.local","mDNS local A");
      check(Discovery.Mdns(record,System.Net.IPAddress.Loopback)=="","mDNS mismatched sender");
      for(int i=0;i<record.Length;i++)if(Discovery.Mdns(record.Take(i).ToArray(),sender)!="")throw new Exception("short mDNS packet");
      record[12]=192;record[13]=12;
      check(Discovery.Mdns(record,sender)=="","mDNS circular pointer");
      check(Discovery.Ssdp("NOTIFY * HTTP/1.1\r\nServer: TV\r\nLOCATION: http://example.invalid/")=="TV","SSDP announcement");
      check(Discovery.NetBios("  NAS   <20>  UNIQUE   192.168.1.8    42\n PC  <00> UNIQUE 10.0.0.1  1",lan).Single().Value=="NAS","NetBIOS cache isolation");
      uint a,b;
      check(MainWindow.ValidRange(lan,"192.168.1.1","192.168.1.254",out a,out b)&&a==lan.First && b==lan.Last,"complete range");
      check(MainWindow.ValidRange(lan,"192.168.1.5","192.168.1.5",out a,out b),"single host");
      foreach(var ip in new[]{"192.168.1.0","192.168.1.255","192.168.2.1","127.1","localhost","::1","192.168.1.04"})
        check(!MainWindow.ValidRange(lan,ip,ip,out a,out b),"invalid "+ip);
      check(!MainWindow.ValidRange(lan,"192.168.1.7","192.168.1.6",out a,out b),"reversed range");
      var packet=MainWindow.Packet("02:01:02:03:04:05");
      check(packet.Length==102 && packet.Take(6).All(x=>x==255) &&
        Enumerable.Range(0,16).All(i=>packet.Skip(6+i*6).Take(6).SequenceEqual(new byte[]{2,1,2,3,4,5})),"magic packet");
      var leases=MainWindow.ParseLeases("0 aa:bb:cc:dd:ee:ff 192.168.1.5 lamp *\n1 00:bb:cc:dd:ee:ff 192.168.1.6 old *\n0 02:11:22:33:44:55 10.1.1.1 outside *",lan);
      check(leases.Count==1 && leases["AA:BB:CC:DD:EE:FF"]=="lamp","DHCP expiry and scope");
      var before=new Snapshot{Items=new List<Device>{new Device{MAC="aa",IP="1",Ping="Ответил"},new Device{IP="3",Ping="Ответил"}}};
      var after=new Snapshot{Items=new List<Device>{new Device{MAC="aa",IP="2",Ping="Ответил"},new Device{IP="3",Ping="Нет ответа"},new Device{IP="4",Ping="Ответил"},new Device{IP="5",Ping="Кэш"}}};
      var changes=after.Changes(before).ToList();
      check(changes.Count==3 && changes.Any(x=>x.Contains("→")) && changes.Any(x=>x.StartsWith("+"))&&changes.Any(x=>x.StartsWith("−")),"moved, new, missing");
      check(!after.Changes(after).Any()&&after.Responses().Count==2,"no cache as reply");
      using(var db=new Store(path)){
        db.Record("other","first","data");
        for(int i=0;i<103;i++)db.Record("a'б",i.ToString(),"Лампа 🔆");
        check(db.History("other").Single()=="first","network isolation");
        var data=db.History("a'б");
        check(data.Count==100 && data.First()=="102" && data.Last()=="3","100 snapshots per scope");
        bool failed=false;
        try{db.Record("other",null,"changed");}catch(IOException){failed=true;}
        check(failed && db.Get("profiles")=="Лампа 🔆","atomic rollback");
      }
      using(var db=new Store(path))check(db.Get("profiles")=="Лампа 🔆","SQLite reopen and Unicode");
    }
  }
}
