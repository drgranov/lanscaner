using System;
using System.IO;
using System.Linq;
using System.Collections.Generic;
using System.Net;
using System.Windows.Forms;
namespace Lanscaner {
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
        Check(window.Visible && window.Controls.Count>=3,"start UI");
        window.Close();
      }
    }
    [STAThread] static int Main(string[] args) {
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
