using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using System.Windows.Forms;
[assembly:AssemblyTitle("lanscaner")]
[assembly:AssemblyVersion("0.6.8.0")]

namespace Lanscaner {
  public sealed class Profile {
    public string Name = "", Alias = "", LastIP = "";
    public DateTime LastSeen;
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
    public string[] Values() {
      return new[]{IP, Name, MAC, Vendor, Ping, Kind, Source, Observations.ToString(), LastSeen};
    }
  }

  sealed class Lan {
    internal int Index;
    internal uint IP, Mask;
    internal string Id, Label, Mac;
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
            Id=nic.Id+"/"+Text(n & mask)+"/"+Text(mask),Label=nic.Name,
            Mac=Engine.Mac(nic.GetPhysicalAddress().GetAddressBytes()) };
        }
      }
    }
    internal bool Active() { return All().Any(l=>l.Index==Index && l.IP==IP && l.Id==Id); }
  }

  static class Engine {
    internal static readonly Dictionary<string,string> Vendors=new Dictionary<string,string>();
    internal static JavaScriptSerializer Json() { return new JavaScriptSerializer{MaxJsonLength=16000000}; }
    internal static void Load() {
      foreach(string name in new[]{"vendors","MA-M","MA-S","IAB"})
        using(var input=new StreamReader(Assembly.GetExecutingAssembly().GetManifestResourceStream(name)))
          foreach(var row in Json().Deserialize<Dictionary<string,string>>(input.ReadToEnd()))
            Vendors[row.Key]=row.Value;
    }
    internal static string Mac(byte[] bytes) {
      if(bytes.Length!=6 || (bytes[0]&1)!=0 || bytes.All(b=>b==0)) return "";
      return BitConverter.ToString(bytes).Replace('-',':');
    }
    internal static bool Local(string mac) { return mac.Length==17 && (Convert.ToByte(mac.Substring(0,2),16)&2)!=0; }
    internal static string Lookup(string mac) {
      if(mac.Length!=17 || Local(mac)) return "";
      var key=mac.Replace(":","");
      foreach(int width in new[]{9,7,6}) {
        string value;
        if(Vendors.TryGetValue(key.Substring(0,width),out value)) return value;
      }
      return "";
    }
    internal static string Cell(string raw) {
      string s=raw??"";
      string clean=s.TrimStart();
      if(clean.Length>0 && "=+-@".IndexOf(clean[0])>=0) s="'"+s;
      return "\""+s.Replace("\"","\"\"")+"\"";
    }
    [DllImport("iphlpapi.dll")]
    static extern int GetIpNetTable(IntPtr table, ref int size, bool sorted);

    internal static Dictionary<uint,string> Neighbors(Lan lan) {
      var result=new Dictionary<uint,string>();
      result[lan.IP]=lan.Mac;
      int size=0;
      for(int attempt=0;attempt<4;attempt++) {
        int capacity=size;
        IntPtr ptr=capacity==0?IntPtr.Zero:Marshal.AllocHGlobal(capacity);
        try {
          int code=GetIpNetTable(ptr,ref size,false);
          if(code==232) return result;
          if(code==122) continue;
          if(code!=0) throw new System.ComponentModel.Win32Exception(code);
          if(capacity<4) throw new InvalidDataException();
          int count=Marshal.ReadInt32(ptr);
          // MIB_IPNETROW stores a fixed 8-byte physical address field, even on x64.
          if(count<0 || count>(capacity-4)/24) throw new InvalidDataException();
          for(int i=0;i<count;i++) {
            IntPtr row=IntPtr.Add(ptr,4+i*24);
            if(Marshal.ReadInt32(row)!=lan.Index || Marshal.ReadInt32(row,4)!=6 ||
               Marshal.ReadInt32(row,20)<3) continue;
            byte[] addr=new byte[4], bytes=new byte[6];
            Marshal.Copy(IntPtr.Add(row,16),addr,0,4);
            uint n=Lan.Number(new IPAddress(addr));
            if(!lan.Contains(n) || n==lan.IP) continue;
            Marshal.Copy(IntPtr.Add(row,8),bytes,0,6);
            string mac=Mac(bytes);
            if(mac!="") result[n]=mac;
          }
          return result;
        } finally { if(ptr!=IntPtr.Zero) Marshal.FreeHGlobal(ptr); }
      }
      throw new IOException("Список соседей изменился. Повторите обновление.");
    }

    internal static async Task<bool> Echo(uint n) {
      using(var ping=new Ping()) {
        try {
          var result=await ping.SendPingAsync(IPAddress.Parse(Lan.Text(n)),650,new byte[16],new PingOptions(1,false));
          return result.Status==IPStatus.Success && result.Address.ToString()==Lan.Text(n);
        } catch(PingException) { return false; }
      }
    }
    internal static async Task<string> Resolve(string ip) {
      try {
        var task=Dns.GetHostEntryAsync(IPAddress.Parse(ip));
        if(await Task.WhenAny(task,Task.Delay(1200))==task) {
          var name=(await task).HostName;
          if(name!=ip && !name.Any(char.IsControl)) return name;
        }
      } catch(SocketException) {}
      return "";
    }
    internal static void Save(string path, Dictionary<string,Profile> book) {
      Directory.CreateDirectory(Path.GetDirectoryName(path));
      string temp=path+"."+Guid.NewGuid().ToString("N");
      try {
        File.WriteAllText(temp,Json().Serialize(book),Encoding.UTF8);
        if(File.Exists(path)) File.Replace(temp,path,null); else File.Move(temp,path);
      } finally { if(File.Exists(temp)) File.Delete(temp); }
    }
  }
  sealed class MainWindow : Form {
    readonly ComboBox lanBox=new ComboBox{DropDownStyle=ComboBoxStyle.DropDownList, Width=246};
    readonly TextBox query=new TextBox{Width=170};
    readonly CheckBox local=new CheckBox{Text="Приватные MAC",AutoSize=true};
    readonly Label info=new Label{AutoSize=true};
    readonly DataGridView grid=new DataGridView();
    readonly Button scan=new Button{Text="Сканировать"};
    readonly Button refresh=new Button{Text="Обновить"};
    readonly Button rename=new Button{Text="Имя"};
    readonly Button folders=new Button{Text="Общие папки"};
    readonly Button csv=new Button{Text="Экспорт CSV"};
    readonly string path=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"lanscaner","history.json");
    Dictionary<string,Profile> book=new Dictionary<string,Profile>();
    List<Device> rows=new List<Device>();
    readonly string[] titles={"IPv4","Имя","MAC","Производитель","Ping","Тип MAC","Источник","Проверок","Последний ответ"};
    bool writable=true;
    int sort=0;
    bool ascending=true;
    CancellationTokenSource activity;
    Lan Network { get {return lanBox.SelectedItem as Lan;} }
    Device Selected { get { return grid.CurrentRow==null ? null : grid.CurrentRow.Tag as Device; } }

    internal MainWindow(bool offline) {
      Text="lanscaner   ·   0.6.8";
      Icon=System.Drawing.Icon.ExtractAssociatedIcon(Application.ExecutablePath);
      Font=new Font("Segoe UI",10);
      StartPosition=FormStartPosition.CenterScreen;
      Size=new Size(1220,700); MinimumSize=new Size(960,480);
      var dark=Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize","AppsUseLightTheme",1);
      bool night=dark is int && (int)dark==0;
      BackColor=night?Color.FromArgb(25,32,42):Color.FromArgb(246,249,252);
      ForeColor=night?Color.WhiteSmoke:Color.FromArgb(27,47,65);
      var bar=new FlowLayoutPanel{Dock=DockStyle.Top,AutoSize=true,Padding=new Padding(10)};
      var bottom=new FlowLayoutPanel{Dock=DockStyle.Bottom,AutoSize=true,Padding=new Padding(10)};
      var caption=new Label{Text="Устройства сети",Font=new Font(Font,FontStyle.Bold),AutoSize=true};
      bar.Controls.AddRange(new Control[]{caption,lanBox,new Label{Text="Поиск",AutoSize=true},query,local,refresh,scan});
      bottom.Controls.AddRange(new Control[]{rename,folders,csv,info});
      foreach(var pane in new[]{bar,bottom}) foreach(Control c in pane.Controls) {
        c.Margin=new Padding(5,c is Label || c is CheckBox ? 8 : 4,5,4);
        var b=c as Button;
        if(b!=null) {
          b.AutoSize=true; b.FlatStyle=FlatStyle.Flat; b.FlatAppearance.BorderSize=0;
          b.BackColor=b==scan?Color.FromArgb(0,112,123):Color.FromArgb(58,84,108);
          b.ForeColor=Color.White;
          b.Padding=new Padding(7,1,7,1);
        }
      }
      grid.Dock=DockStyle.Fill;
      grid.ReadOnly=true; grid.RowHeadersVisible=false; grid.MultiSelect=false;
      grid.SelectionMode=DataGridViewSelectionMode.FullRowSelect;
      grid.AllowUserToAddRows=false; grid.AllowUserToDeleteRows=false; grid.AllowUserToOrderColumns=true;
      grid.BorderStyle=BorderStyle.None; grid.BackgroundColor=BackColor; grid.GridColor=BackColor;
      grid.DefaultCellStyle.BackColor=night?Color.FromArgb(34,44,55):Color.White;
      grid.DefaultCellStyle.ForeColor=ForeColor;
      grid.DefaultCellStyle.SelectionBackColor=Color.FromArgb(0,111,128);
      grid.DefaultCellStyle.SelectionForeColor=Color.White;
      grid.AlternatingRowsDefaultCellStyle.BackColor=night?Color.FromArgb(40,52,66):Color.FromArgb(235,242,248);
      grid.EnableHeadersVisualStyles=false;
      grid.ColumnHeadersDefaultCellStyle.BackColor=Color.FromArgb(36,58,78);
      grid.ColumnHeadersDefaultCellStyle.ForeColor=Color.White;
      grid.ColumnHeadersHeight=36; grid.RowTemplate.Height=32;
      int[] widths={142,210,174,225,125,140,136,105,177};
      for(int i=0;i<titles.Length;i++) {
        var col=new DataGridViewTextBoxColumn{HeaderText=titles[i],Width=widths[i],SortMode=DataGridViewColumnSortMode.Programmatic};
        grid.Columns.Add(col);
      }
      Controls.Add(grid); Controls.Add(bar); Controls.Add(bottom);
      grid.ColumnHeaderMouseClick+=(s,e)=>{ascending=sort!=e.ColumnIndex || !ascending;sort=e.ColumnIndex;Render();};
      local.CheckedChanged+=(s,e)=>Render(); query.TextChanged+=(s,e)=>Render();
      refresh.Click+=async (s,e)=>await Run(false);
      scan.Click+=async (s,e)=>{if(activity!=null) activity.Cancel(); else await Run(true);};
      rename.Click+=(s,e)=>Rename();
      csv.Click+=(s,e)=>Export();
      folders.Click+=(s,e)=>{
        var row=Selected;
        if(row==null || Network==null || !Network.Active() || !Network.Contains(Lan.Number(IPAddress.Parse(row.IP)))) return;
        if(MessageBox.Show("Открыть общие папки "+row.IP+" в Проводнике? Windows может использовать текущую учётную запись.","SMB",MessageBoxButtons.OKCancel)==DialogResult.OK)
          Process.Start("explorer.exe",@"\\"+row.IP);
      };
      FormClosing+=(s,e)=>{if(activity!=null)activity.Cancel();};
      if(offline) return;
      try { if(File.Exists(path)) book=Engine.Json().Deserialize<Dictionary<string,Profile>>(File.ReadAllText(path)) ?? new Dictionary<string,Profile>(); }
      catch(Exception) {writable=false; MessageBox.Show("Историю не удалось прочитать. Запись отключена для сохранности файла.");}
      foreach(var lan in Lan.All()) lanBox.Items.Add(lan);
      if(lanBox.Items.Count==0) {info.Text="Нет подходящей частной сети Ethernet или Wi-Fi (/24…/30).";scan.Enabled=refresh.Enabled=false;return;}
      lanBox.SelectedIndex=0;
      lanBox.SelectedIndexChanged+=async (s,e)=>{rows.Clear();Render();await Run(false);};
      Shown+=async (s,e)=>await Run(false);
    }
    string Key(Device d) { return Network.Id+"|"+d.MAC; }
    void Render() {
      var selected=Selected;
      grid.Rows.Clear();
      var list=rows.Where(d=>(!local.Checked || Engine.Local(d.MAC)) &&
        d.Values().Any(v=>(v??"").IndexOf(query.Text,StringComparison.OrdinalIgnoreCase)>=0)).ToList();
      list.Sort((a,b)=>{
        int cmp=sort==0 ? Lan.Number(IPAddress.Parse(a.IP)).CompareTo(Lan.Number(IPAddress.Parse(b.IP))) :
          sort==7 ? a.Observations.CompareTo(b.Observations) :
          String.Compare(a.Values()[sort],b.Values()[sort],StringComparison.CurrentCultureIgnoreCase);
        return ascending?cmp:-cmp;
      });
      foreach(var col in grid.Columns.Cast<DataGridViewColumn>()) col.HeaderCell.SortGlyphDirection=SortOrder.None;
      grid.Columns[sort].HeaderCell.SortGlyphDirection=ascending?SortOrder.Ascending:SortOrder.Descending;
      foreach(var d in list) {
        var r=grid.Rows[grid.Rows.Add(d.Values())]; r.Tag=d;
        if(selected!=null && d.IP==selected.IP && d.MAC==selected.MAC) grid.CurrentCell=r.Cells[0];
      }
      info.Text=String.Format("В списке {0} из {1}    ·    IEEE {2:N0}    ·    Ответили {3}",list.Count,rows.Count,Engine.Vendors.Count,rows.Count(d=>d.Ping=="Ответил"));
    }

    async Task Run(bool full) {
      var lan=Network;
      if(lan==null || activity!=null) return;
      var timer=Stopwatch.StartNew();
      activity=new CancellationTokenSource();
      var token=activity.Token;
      scan.Text="Остановить";
      lanBox.Enabled=refresh.Enabled=rename.Enabled=folders.Enabled=csv.Enabled=false;
      try {
        if(!lan.Active()) throw new IOException("Сеть изменилась. Откройте приложение заново.");
        var hits=new HashSet<uint>();
        var targets=Enumerable.Range(0,(int)(lan.Last-lan.First+1)).Select(i=>lan.First+(uint)i).Where(n=>n!=lan.IP).ToList();
        if(full) for(int pos=0;pos<targets.Count;pos+=16) {
          token.ThrowIfCancellationRequested();
          if(!lan.Active()) throw new IOException("Сеть изменилась. Проверка отменена.");
          var batch=targets.Skip(pos).Take(16).ToArray();
          bool[] ok=await Task.WhenAll(batch.Select(Engine.Echo));
          for(int i=0;i<ok.Length;i++) if(ok[i]) hits.Add(batch[i]);
          if(!IsDisposed) info.Text="Проверено "+(pos+ok.Length)+" из "+targets.Count;
        }
        token.ThrowIfCancellationRequested();
        var table=Engine.Neighbors(lan);
        foreach(var ip in hits) if(!table.ContainsKey(ip)) table[ip]="";
        info.Text="Определение имён…";
        var output=table.Select(x=>new Device{IP=Lan.Text(x.Key),MAC=x.Value,Vendor=Engine.Lookup(x.Value),
          Kind=x.Value==""?"—":Engine.Local(x.Value)?"Локальный":"Глобальный",
          Ping=x.Key==lan.IP?"Этот ПК":!full?"Кэш":hits.Contains(x.Key)?"Ответил":"Нет ответа"}).ToList();
        foreach(var d in output) { d.Name="";d.Source="";d.LastSeen=""; }
        var jobs=output.Select(async d=>{
          var name=d.Ping=="Этот ПК"?Environment.MachineName:await Engine.Resolve(d.IP);
          if(name!=""){d.Name=name;d.Source=d.Ping=="Этот ПК"?"Windows":"DNS";}
        });
        await Task.WhenAll(jobs);
        token.ThrowIfCancellationRequested();
        if(!lan.Active()) throw new IOException("Сеть изменилась. Результаты отброшены.");
        foreach(var d in output.Where(d=>d.MAC!="")) {
          Profile p;
          if(!book.TryGetValue(Key(d),out p) || p==null) p=new Profile();
          if(full) {
            p.Observations++;
            if(d.Ping=="Ответил" || d.Ping=="Этот ПК") p.LastSeen=DateTime.Now;
            if(d.Name!="") p.Name=d.Name;
            p.LastIP=d.IP;
            book[Key(d)]=p;
          }
          if(!String.IsNullOrWhiteSpace(p.Alias)) {d.Name=p.Alias;d.Source="Вручную";}
          else if(d.Name=="" && p.Name!="") {d.Name=p.Name;d.Source="История";}
          d.Observations=p.Observations; d.LastSeen=p.LastSeen==DateTime.MinValue?"":p.LastSeen.ToString("yyyy-MM-dd HH:mm");
        }
        rows=output;
        Render();
        info.Text+="    ·    "+timer.Elapsed.TotalSeconds.ToString("N1")+" с";
        if(full && writable) Engine.Save(path,book);
      } catch(OperationCanceledException) { if(!IsDisposed)info.Text="Остановлено"; }
        catch(Exception e) {if(!IsDisposed)info.Text=e.Message;}
      finally {
        activity.Dispose(); activity=null;
        if(!IsDisposed){scan.Text="Сканировать";lanBox.Enabled=refresh.Enabled=folders.Enabled=csv.Enabled=true;rename.Enabled=writable;}
      }
    }

    void Rename() {
      var row=Selected;
      if(row==null || row.MAC=="" || !writable) return;
      Profile profile;
      if(!book.TryGetValue(Key(row),out profile)) profile=new Profile();
      string name=Microsoft.VisualBasic.Interaction.InputBox("Своё имя для "+row.MAC+" (пустое поле сбросит имя)", "Имя устройства",profile.Alias,-1,-1).Trim();
      if(name=="" && MessageBox.Show("Сбросить имя?","Имя",MessageBoxButtons.YesNo)!=DialogResult.Yes) return;
      profile.Alias=name;
      book[Key(row)]=profile;
      try{Engine.Save(path,book);} catch(Exception e){MessageBox.Show(e.Message);return;}
      row.Name=name!=""?name:profile.Name;
      row.Source=name!=""?"Вручную":profile.Name!=""?"История":"";
      Render();
    }
    void Export() {
      using(var dialog=new SaveFileDialog{Filter="CSV|*.csv",FileName="lanscaner.csv"}) {
        if(dialog.ShowDialog()!=DialogResult.OK) return;
        try {
          using(var stream=new StreamWriter(dialog.FileName,false,new UTF8Encoding(true))) {
            stream.WriteLine(String.Join(";",titles.Select(Engine.Cell)));
            foreach(DataGridViewRow r in grid.Rows) stream.WriteLine(String.Join(";",((Device)r.Tag).Values().Select(Engine.Cell)));
          }
        } catch(Exception e) {MessageBox.Show(e.Message);}
      }
    }
  }
}
