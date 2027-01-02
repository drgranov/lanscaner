using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Net;
using System.Windows.Forms;
namespace Lanscaner {
  sealed partial class MainWindow {
    internal void CheckViews(Action<bool,string> check){
      lanBox.Items.Add(new Lan{IP=0xc0a80110,Mask=0xffffff00,Id="test",Label="LAN"});
      lanBox.SelectedIndex=0;ResetNetwork();
      rows.Add(new Device{IP="192.168.1.20",MAC="02:01:02:03:04:05",Name="Lamp",Ping="Ответил"});
      rows.Add(new Device{IP="192.168.1.3",MAC="00:01:02:03:04:05",Name="",Ping="Кэш"});
      Render();
      check(grid.Rows.Count==2 && Selected.IP=="192.168.1.3","numeric IPv4 order");
      check(grid.Columns[titles.Length].DisplayIndex==1 && grid.Columns[titles.Length+1].DisplayIndex==grid.Columns[2].DisplayIndex+1,"copy buttons");
      unnamed.Checked=true;check(grid.Rows.Count==1 && Selected.Name=="","unnamed filter");
      unnamed.Checked=false;local.Checked=true;check(grid.Rows.Count==1 && Selected.Name=="Lamp","private filter");
      local.Checked=false;
      foreach(var code in new[]{"en","fr","de","ru"}){
        language=code;Translate();check(grid.Columns[1].HeaderText==T("Имя") && (code=="ru" || T("Имя")!="Имя"),"language "+code);
      }
      var args=new Dictionary<string,object>();
      var listed=Engine.Json().Serialize(Command("list_devices",args));
      check(listed.Contains("Lamp")&&!listed.Contains("Note"),"MCP inventory");
      bool denied=false;
      try{Command("refresh_devices",args);}catch(InvalidOperationException){denied=true;}
      check(denied,"read-only MCP");
      grid.Hide();map.Show();Render();
      check(map.Controls.Count==2,"map");
      query.Text="Lamp";check(map.Controls.Count==1,"filtered map");
      map.Hide();grid.Show();query.Clear();
      var peer=rows[0];
      var extra=new Device{IP="192.168.1.21",MAC=peer.MAC,Name="Lamp",Ping="Ответил"};
      rows.Add(extra);Render();
      var id=DeviceRows.RowId(Network.Id,extra);
      string inventory=Engine.Json().Serialize(Command("list_devices",args));
      check(inventory.Contains(id) && inventory.Contains(DeviceRows.RowId(Network.Id,peer)),"MCP distinct IDs");
      var detailArgs=new Dictionary<string,object>{{"id",id}};
      db=new Store(":memory:");
      db.Put(ServiceKey(extra),"[]");
      check(Engine.Json().Serialize(Command("service_history",detailArgs)).Contains("runs"),"MCP select second IP");
      query.Text=peer.IP;
      bool hidden=false;
      try{Command("service_history",detailArgs);}catch(ArgumentException){hidden=true;}
      check(hidden,"MCP rejects hidden peer");
      SaveProfile(peer,new Profile{Alias="Desk",Group="Lab",Note="shared"});
      check(extra.Name=="Desk" && extra.Group=="Lab" && extra.Note=="shared" && rows[1].Name=="","shared edits include hidden IP");
      query.Clear();grid.Hide();map.Show();Render();
      var cards=map.Controls.Cast<Control>().Where(c=>((Device)c.Tag).MAC==peer.MAC).ToArray();
      check(cards.Length==2 && !cards[0].Bounds.IntersectsWith(cards[1].Bounds),"distinct map cards");
      var loc=cards.Single(c=>c.Tag==extra).Location;
      query.Text=extra.IP;
      check(map.Controls.Count==1 && map.Controls[0].Location==loc,"filter retains card position");
      map.Hide();grid.Show();query.Clear();
    }
  }
  static class Program {
    static int tests;
    static void Check(bool ok, string name) {
      if(!ok) throw new InvalidOperationException(name);
      tests++;
    }
    static void Test() {
      Check(Engine.Vendors.Count>50000,"registry size");
      foreach(int n in new[]{6,7,9}) {
        var pair=Engine.Vendors.First(p=>p.Key.Length==n && (Convert.ToInt32(p.Key.Substring(0,2),16)&3)==0 &&
          !Engine.Vendors.Keys.Any(k=>k.Length>n && p.Key.PadRight(12,'0').StartsWith(k)));
        var mac=String.Join(":",Enumerable.Range(0,6).Select(i=>pair.Key.PadRight(12,'0').Substring(i*2,2)));
        Check(Engine.Lookup(mac)==pair.Value,"prefix "+n);
      }
      Check(Engine.Lookup("02:11:22:33:44:55")=="" && Engine.Local("02:11:22:33:44:55"),"private");
      Check(Engine.Mac(new byte[6])=="" && Engine.Mac(new byte[]{1,1,1,1,1,1})=="","invalid addresses");
      Check(Engine.Cell("=1+2").Contains("'="),"formula");
      Check(Engine.Cell("a\"b")=="\"a\"\"b\"","quote");
      Check(!Lan.Eligible(0xC0000201,0xffffff00) && !Lan.Eligible(0xC0A80101,0xffff0000),"scope");
      Check(Lan.Eligible(0xAC100002,0xfffffffc) && !Lan.Eligible(0xAC100003,0xfffffffc),"private hosts");
      Check(Lan.Text(Lan.Number(IPAddress.Parse("192.0.2.7")))=="192.0.2.7","ip format");
      string folder=Path.Combine(Path.GetTempPath(),Guid.NewGuid().ToString("N"));
      try {
        Directory.CreateDirectory(folder);
        ModelTests.Run(Check,Path.Combine(folder,"history.sqlite3"));
        var home=MainWindow.HomeNames(Engine.Json().Serialize(new{data=new{devices=new[]{
          new{name="test",name_by_user="Свет",connections=new[]{new[]{"mac","02-01-02-03-04-05"}}}
        }}}));
        Check(home["02:01:02:03:04:05"]=="Свет","HA registry");
        var duplicate=new[]{new{mac="02:01:02:03:04:05",name="one"},new{mac="020102030405",name="two"}};
        Check(MainWindow.HomeNames(Engine.Json().Serialize(duplicate)).Count==0,"skip ambiguous MAC");
        var router=new RouterProfile{Host="192.168.1.1",User="test",HTTPS=true};
        router.Protect("sample_only");
        var stored=Engine.Json().Serialize(router);
        Check(!stored.Contains("sample_only") && Engine.Json().Deserialize<RouterProfile>(stored).Reveal()=="sample_only","DPAPI roundtrip");
        Check(Connector.Names.Distinct().Count()==17,"MCP tool count");
        bool invalid=false;
        try{Connector.Validate("scan_network",new Dictionary<string,object>{{"target","x"}});}catch(ArgumentException){invalid=true;}
        Check(invalid,"no MCP target override");
        invalid=false;
        try{Connector.Validate("check_services",new Dictionary<string,object>{{"id","x"},{"profile","unknown"}});}catch(ArgumentException){invalid=true;}
        Check(invalid,"no custom profile");
        Connector.Validate("check_services",new Dictionary<string,object>{{"id","x"},{"profile","router"}});
        using(var connector=new Connector((name,args)=>"ready")){
          var msg=Engine.Json().Deserialize<Dictionary<string,object>>("{\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"status\"}}");
          Check(Engine.Json().Serialize(Connector.Reply(msg)).Contains("ready"),"MCP status");
        }
        string path=Path.Combine(folder,"test.json");
        var db=new Dictionary<string,Profile>{{"demo",new Profile{Alias="Лампа"}}};
        Engine.Save(path,db);
        db["demo"].Observations=2;
        Engine.Save(path,db);
        var p=Engine.Json().Deserialize<Dictionary<string,Profile>>(File.ReadAllText(path))["demo"];
        Check(p.Observations==2 && p.Alias=="Лампа","write and restore");
      } finally { if(Directory.Exists(folder)) Directory.Delete(folder,true); }
      using(var window=new MainWindow(true)) {
        window.Show();
        Application.DoEvents();
        window.CheckViews(Check);
        Check(window.Visible && window.Controls.Count>=3,"start UI");
        var buttons=window.Controls.OfType<FlowLayoutPanel>().SelectMany(p=>p.Controls.OfType<GlassButton>()).ToList();
        Check(buttons.Count>=12 && buttons.Count(b=>b.Primary)==1,"glass controls");
        foreach(var button in buttons) {
          using(var bitmap=new System.Drawing.Bitmap(button.Width,button.Height)) {
            foreach(bool night in new[]{false,true}) {
              button.Night=night;
              button.Enabled=true;
              button.DrawToBitmap(bitmap,button.ClientRectangle);
              button.Enabled=false;
              button.DrawToBitmap(bitmap,button.ClientRectangle);
            }
          }
        }
        Check(true,"render glass controls");
        window.Close();
      }
    }
    [STAThread] static int Main(string[] args) {
      if(args.Length==1 && args[0]=="--mcp")return Connector.Serve();
      bool test=args.Length==1 && args[0]=="--self-test";
      try {
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        Engine.Load();
        if(test) {Test();File.WriteAllText("test-result.txt","PASS "+tests+" Windows tests, "+Engine.Vendors.Count+" prefixes");}
        else Application.Run(new MainWindow(false));
        return 0;
      } catch(Exception e) {
        if(test) File.WriteAllText("test-result.txt",e.ToString());
        else MessageBox.Show(e.Message,"lanscaner");
        return 1;
      }
    }
  }
}
