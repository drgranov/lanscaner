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
[assembly:AssemblyVersion("0.7.7.0")]

namespace Lanscaner {
  static partial class Engine {
    internal static readonly Dictionary<string,string> Vendors=new Dictionary<string,string>();
    internal static JavaScriptSerializer Json() { return new JavaScriptSerializer{MaxJsonLength=16000000}; }
    internal static void Load() {
      foreach(string name in new[]{"vendors","MA-M","MA-S","IAB"})
        using(var input=new StreamReader(Assembly.GetExecutingAssembly().GetManifestResourceStream(name)))
          foreach(var row in Json().Deserialize<Dictionary<string,string>>(input.ReadToEnd()))
            Vendors[row.Key]=row.Value;
    }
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

    internal static async Task<bool> Echo(uint n,int timeout) {
      using(var ping=new Ping()) {
        try {
          var result=await ping.SendPingAsync(IPAddress.Parse(Lan.Text(n)),timeout,new byte[16],new PingOptions(1,false));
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
  sealed partial class MainWindow : Form {
    readonly ComboBox lanBox=new ComboBox{DropDownStyle=ComboBoxStyle.DropDownList, Width=246};
    readonly TextBox query=new TextBox{Width=170};
    readonly CheckBox local=new CheckBox{Text="Приватные MAC",AutoSize=true};
    readonly Label info=new Label{AutoSize=true};
    readonly DataGridView grid=new DataGridView();
    readonly Button scan=new GlassButton{Text="Сканировать"};
    readonly Button refresh=new GlassButton{Text="Обновить"};
    readonly Button rename=new GlassButton{Text="Имя"};
    readonly Button folders=new GlassButton{Text="Общие папки"};
    readonly Button csv=new GlassButton{Text="Экспорт CSV"};
    readonly string path=Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),"lanscaner","history.json");
    Dictionary<string,Profile> book=new Dictionary<string,Profile>();
    List<Device> rows=new List<Device>();
    readonly string[] titles={"IPv4","Имя","MAC","Производитель","Ping","Тип MAC","Источник","Проверок","Последний ответ","DNS","Группа","Заметка","mDNS","NetBIOS","SSDP"};
    Discovery discovery;
    bool writable=true;
    int sort=0;
    bool ascending=true;
    CancellationTokenSource activity;
    Lan Network { get {return lanBox.SelectedItem as Lan;} }
    Device Selected { get { return grid.CurrentRow==null ? null : grid.CurrentRow.Tag as Device; } }

    static bool SystemDark(){
      var dark=Microsoft.Win32.Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize","AppsUseLightTheme",1);
      return dark is int && (int)dark==0;
    }
    void SystemThemeChanged(object sender,Microsoft.Win32.UserPreferenceChangedEventArgs args){
      if(IsDisposed || !IsHandleCreated)return;
      if(InvokeRequired){try{BeginInvoke(new Action(()=>SystemThemeChanged(sender,args)));}catch(InvalidOperationException){}return;}
      bool dark=SystemDark();
      if(dark==night)return;
      night=dark;
      BackColor=night?Color.FromArgb(25,32,42):Color.FromArgb(246,249,252);
      ForeColor=night?Color.WhiteSmoke:Color.FromArgb(27,47,65);
      grid.BackgroundColor=BackColor;grid.GridColor=BackColor;
      grid.DefaultCellStyle.BackColor=night?Color.FromArgb(34,44,55):Color.White;
      grid.DefaultCellStyle.ForeColor=ForeColor;
      grid.AlternatingRowsDefaultCellStyle.BackColor=night?Color.FromArgb(40,52,66):Color.FromArgb(235,242,248);
      foreach(var bar in Controls.OfType<FlowLayoutPanel>())
        foreach(var button in bar.Controls.OfType<GlassButton>()){
          button.Night=night;button.BackColor=BackColor;button.ForeColor=ForeColor;button.Invalidate();
        }
      Render();
    }
    internal MainWindow(bool offline) {
      Text="lanscaner   ·   0.7.7";
      Icon=System.Drawing.Icon.ExtractAssociatedIcon(Application.ExecutablePath);
      Font=new Font("Segoe UI",10);
      StartPosition=FormStartPosition.CenterScreen;
      Size=new Size(1220,700); MinimumSize=new Size(960,480);
      bool night=SystemDark();
      BackColor=night?Color.FromArgb(25,32,42):Color.FromArgb(246,249,252);
      ForeColor=night?Color.WhiteSmoke:Color.FromArgb(27,47,65);
      var bar=new FlowLayoutPanel{Dock=DockStyle.Top,AutoSizeMode=AutoSizeMode.GrowAndShrink,AutoSize=true,Padding=new Padding(10)};
      var bottom=new FlowLayoutPanel{Dock=DockStyle.Bottom,AutoSizeMode=AutoSizeMode.GrowAndShrink,AutoSize=true,Padding=new Padding(10)};
      var caption=new Label{Text="Устройства сети",Font=new Font(Font,FontStyle.Bold),AutoSize=true};
      bar.Controls.AddRange(new Control[]{caption,lanBox,new Label{Text="Поиск",AutoSize=true},query,local,refresh,scan});
      bottom.Controls.AddRange(new Control[]{rename,folders,csv,info});
      foreach(var pane in new[]{bar,bottom}) foreach(Control c in pane.Controls) {
        c.Margin=new Padding(5,c is Label || c is CheckBox ? 8 : 4,5,4);
        var b=c as GlassButton;
        if(b!=null) {
          b.Night=night;
          b.Primary=b==scan;
          b.BackColor=BackColor;
          b.ForeColor=ForeColor;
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
      int[] widths={142,210,174,225,125,140,136,105,177,195,140,245,180,154,240};
      for(int i=0;i<titles.Length;i++) {
        var col=new DataGridViewTextBoxColumn{HeaderText=titles[i],Width=widths[i],SortMode=DataGridViewColumnSortMode.Programmatic};
        grid.Columns.Add(col);
      }
      Controls.Add(grid); Controls.Add(bar); Controls.Add(bottom);
      Setup(bar,bottom,night,offline);
      grid.ColumnHeaderMouseClick+=(s,e)=>{if(e.ColumnIndex<0 || e.ColumnIndex>=titles.Length)return;ascending=sort!=e.ColumnIndex || !ascending;sort=e.ColumnIndex;Render();};
      local.CheckedChanged+=(s,e)=>Render(); query.TextChanged+=(s,e)=>Render();
      refresh.Click+=async (s,e)=>await Run(false);
      scan.Click+=async (s,e)=>{if(activity!=null) activity.Cancel(); else await Run(true);};
      rename.Click+=(s,e)=>Guard(Details);
      csv.Click+=(s,e)=>Export();
      folders.Click+=(s,e)=>Guard(()=>OpenShare(Selected));
      FormClosing+=(s,e)=>{if(activity!=null)activity.Cancel();};
      if(offline) return;
      Microsoft.Win32.SystemEvents.UserPreferenceChanged+=SystemThemeChanged;
      Disposed+=(s,e)=>Microsoft.Win32.SystemEvents.UserPreferenceChanged-=SystemThemeChanged;
      foreach(var lan in Lan.All()) lanBox.Items.Add(lan);
      if(lanBox.Items.Count==0) {info.Text=T("Нет подходящей частной сети Ethernet или Wi-Fi (/24…/30).");scan.Enabled=refresh.Enabled=false;return;}
      lanBox.SelectedIndex=0; ResetNetwork();
      lanBox.SelectedIndexChanged+=async (s,e)=>{ResetNetwork();rows.Clear();Render();await Run(false);};
      Shown+=async (s,e)=>await Run(false);
    }
    string Key(Device d) { return Network.Id+"|"+d.MAC; }
    void Render() {
      var selected=Selected;
      grid.Rows.Clear();
      var list=rows.Where(d=>(!unnamed.Checked || String.IsNullOrEmpty(d.Name)) && (!local.Checked || Engine.Local(d.MAC)) &&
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
        var values=d.Values(); foreach(int index in new[]{4,5,6}) values[index]=T(values[index]);
        var r=grid.Rows[grid.Rows.Add(values)]; r.Tag=d;
        if(selected!=null && d.IP==selected.IP && d.MAC==selected.MAC) grid.CurrentCell=r.Cells[0];
      }
      if(grid.CurrentCell==null && grid.Rows.Count>0)grid.CurrentCell=grid.Rows[0].Cells[0];
      if(map.Visible) DrawMap(list);
      
      info.Text=String.Format(T("В списке ")+ "{0} / {1}    ·    IEEE {2:N0}    ·    Ping {3}",list.Count,rows.Count,Engine.Vendors.Count,rows.Count(d=>d.Ping=="Ответил"));
    }

    async Task Run(bool full) {
      var lan=Network;
      if(lan==null || activity!=null) return;
      var timer=Stopwatch.StartNew();
      activity=new CancellationTokenSource();
      var token=activity.Token;
      scan.Text=T("Остановить"); tools.Enabled=false;actions.ForEach(button=>button.Enabled=false);
      lanBox.Enabled=refresh.Enabled=rename.Enabled=folders.Enabled=csv.Enabled=false;
      try {
        if(!lan.Active()) throw new IOException(T("Сеть изменилась"));
        var hits=new HashSet<uint>();
        var targets=Enumerable.Range(0,(int)(last-first+1)).Select(i=>first+(uint)i).Where(n=>n!=lan.IP).ToList();
        if(full) for(int pos=0;pos<targets.Count;pos+=slots) {
          token.ThrowIfCancellationRequested();
          if(!lan.Active()) throw new IOException(T("Сеть изменилась"));
          var batch=targets.Skip(pos).Take(slots).ToArray();
          bool[] ok=await Task.WhenAll(batch.Select(n=>Engine.Echo(n,fast?350:1000)));
          for(int i=0;i<ok.Length;i++) if(ok[i]) hits.Add(batch[i]);
          if(!IsDisposed) info.Text="Ping "+(pos+ok.Length)+" / "+targets.Count;
        }
        token.ThrowIfCancellationRequested();
        var table=Engine.Neighbors(lan);
        foreach(var ip in hits) if(!table.ContainsKey(ip)) table[ip]="";
        info.Text=T("Определение имён…");
        var output=table.Where(x=>x.Key>=first && x.Key<=last).Select(x=>new Device{IP=Lan.Text(x.Key),MAC=x.Value,Vendor=Engine.Lookup(x.Value),
          Kind=x.Value==""?"—":Engine.Local(x.Value)?"Локальный":"Глобальный",
          Ping=x.Key==lan.IP?"Этот ПК":!full?"Кэш":hits.Contains(x.Key)?"Ответил":"Нет ответа"}).ToList();
        foreach(var d in output) { d.Name="";d.Source="";d.LastSeen=""; }
        var bios=Discovery.Cached(lan);
        var jobs=output.Select(async d=>{
          var name=d.Ping=="Этот ПК"?Environment.MachineName:await Engine.Resolve(d.IP);
          d.DNS=name; if(name!=""){d.Name=name;d.Source=d.Ping=="Этот ПК"?"Windows":"DNS";}
        });
        await Task.WhenAll(jobs);
        var cached=await bios;
        foreach(var d in output){
          string name;d.NetBios=cached.TryGetValue(d.IP,out name)?name:"";
          d.Mdns=discovery.Get(d.IP,5353);d.Ssdp=discovery.Get(d.IP,1900);
          if(d.MAC=="")ApplyName(d,new Profile());
        }
        token.ThrowIfCancellationRequested();
        if(!lan.Active()) throw new IOException(T("Сеть изменилась"));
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
          d.Group=p.Group; d.Note=p.Note;
          ApplyName(d,p); d.Observations=p.Observations; d.LastSeen=p.LastSeen==DateTime.MinValue?"":p.LastSeen.ToString("yyyy-MM-dd HH:mm");
        }
        rows=output;
        Render();
        info.Text+="    ·    "+timer.Elapsed.TotalSeconds.ToString("N1")+T(" с");
        if(full && writable) RecordScan();
      } catch(OperationCanceledException) { if(!IsDisposed)info.Text=T("Остановлено"); }
        catch(Exception e) {if(!IsDisposed){info.Text=e.Message;mode.SelectedIndex=0;}}
      finally {
        activity.Dispose(); activity=null;
        if(!IsDisposed){scan.Text=T("Сканировать");tools.Enabled=true;actions.ForEach(button=>button.Enabled=true);lanBox.Enabled=refresh.Enabled=folders.Enabled=csv.Enabled=true;rename.Enabled=writable;}
      }
    }

    void ApplyName(Device d,Profile p){
      d.Name=d.DNS??"";d.Source=d.Name==""?"":d.Ping=="Этот ПК"?"Windows":"DNS";
      if(d.Name==""&&!String.IsNullOrEmpty(d.Mdns)){d.Name=d.Mdns;d.Source="mDNS";}
      if(d.Name==""&&!String.IsNullOrEmpty(d.NetBios)){d.Name=d.NetBios;d.Source="NetBIOS";}
      string lease;
      if(leases.TryGetValue(d.MAC,out lease)){d.Name=lease;d.Source="OpenWrt";}
      if(!String.IsNullOrWhiteSpace(p.Alias)){d.Name=p.Alias;d.Source="Вручную";}
      else if(d.Name==""&&!String.IsNullOrEmpty(p.Name)){d.Name=p.Name;d.Source="История";}
      ApplyHome(d,p);
    }
    void Export() {
      using(var dialog=new SaveFileDialog{Filter="CSV|*.csv",FileName="lanscaner.csv"}) {
        if(dialog.ShowDialog()!=DialogResult.OK) return;
        try {
          using(var stream=new StreamWriter(dialog.FileName,false,new UTF8Encoding(true))) {
            stream.WriteLine(String.Join(";",titles.Select(T).Select(Engine.Cell)));
            foreach(DataGridViewRow r in grid.Rows) stream.WriteLine(String.Join(";",r.Cells.Cast<DataGridViewCell>().Take(titles.Length).Select(c=>Engine.Cell(Convert.ToString(c.Value)))));
          }
        } catch(Exception e) {MessageBox.Show(e.Message);}
      }
    }
  }
}
