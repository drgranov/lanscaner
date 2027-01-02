using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Net;
using System.Reflection;
using System.Windows.Forms;
namespace Lanscaner {
  sealed partial class MainWindow {
    readonly List<Button> actions=new List<Button>();
    Store db;
    uint first,last;
    bool fast=true,night,offlineMode;
    int slots=12;
    readonly FlowLayoutPanel tools=new FlowLayoutPanel{AutoSizeMode=AutoSizeMode.GrowAndShrink,AutoSize=true,Dock=DockStyle.Top,Padding=new Padding(10,0,10,4)};
    readonly Panel map=new Panel{Dock=DockStyle.Fill,AutoScroll=true,Visible=false};
    readonly CheckBox unnamed=new CheckBox{Text="Без имени",AutoSize=true};
    ComboBox mode;
    readonly Timer monitor=new Timer();
    readonly NotifyIcon tray=new NotifyIcon();
    readonly Dictionary<Control,string> labels=new Dictionary<Control,string>();
    Dictionary<string,Dictionary<string,string>> strings;
    string language="ru";
    string Scope {get{return Network.Id+"|"+first+"-"+last;}}
    string T(string key) {
      if(String.IsNullOrEmpty(key))return "";
      Dictionary<string,string> forms;string value;
      return strings.TryGetValue(key,out forms)&&forms.TryGetValue(language,out value)?value:key;
    }
    void Guard(Action action) {
      try { action(); } catch(Exception ex) {MessageBox.Show(this,ex.Message,"lanscaner");}
    }
    GlassButton Add(FlowLayoutPanel panel,string title,Action action) {
      var b=new GlassButton{Text=T(title),Night=night,BackColor=BackColor,ForeColor=ForeColor};
      b.Click+=(s,e)=>Guard(action);
      panel.Controls.Add(b);
      labels[b]=title;
      return b;
    }
    ComboBox Choice(params object[] options) {
      var c=new ComboBox{DropDownStyle=ComboBoxStyle.DropDownList,Width=126};
      c.Items.AddRange(options);
      if(options.Length>0)c.SelectedIndex=0;
      return c;
    }
    void Translate() {
      if(grid.Columns.Count>titles.Length)foreach(int i in new[]{titles.Length,titles.Length+1})grid.Columns[i].ToolTipText=T("Скопировать адрес");
      foreach(var pair in labels)pair.Key.Text=T(pair.Value);
      for(int i=0;i<titles.Length;i++)grid.Columns[i].HeaderText=T(titles[i]);
      Render();
    }
    void Setup(FlowLayoutPanel top,FlowLayoutPanel bottom,bool dark,bool offline) {
      night=dark;offlineMode=offline;
      using(var file=new StreamReader(Assembly.GetExecutingAssembly().GetManifestResourceStream("Languages")))
        strings=Engine.Json().Deserialize<Dictionary<string,Dictionary<string,string>>>(file.ReadToEnd());
      ExtraLabels();
      if(!offline) try {
        Directory.CreateDirectory(Path.GetDirectoryName(path));
        db=new Store(Path.ChangeExtension(path,"sqlite3"));
        var raw=db.Get("profiles");
        if(raw==null && File.Exists(path))raw=File.ReadAllText(path);
        if(raw!=null)book=Engine.Json().Deserialize<Dictionary<string,Profile>>(raw)??new Dictionary<string,Profile>();
        if(db.Get("profiles")==null)db.Put("profiles",Engine.Json().Serialize(book));
        language=db.Get("lang")??"ru";
        Guard(LoadUpdates);
      } catch(Exception ex) {writable=false;MessageBox.Show("История только для чтения. "+ex.Message);}
      rename.Text="Свойства";
      top.Controls.Add(unnamed);
      foreach(var panel in new[]{top,bottom})foreach(Control c in panel.Controls)
        if(c!=info && !(c is TextBox || c is ComboBox))labels[c]=c.Text;
      var lang=Choice("RU","EN","DE","FR");lang.Width=62;lang.SelectedItem=language.ToUpperInvariant();
      lang.SelectedIndexChanged+=(s,e)=>Guard(()=>{language=lang.Text.ToLowerInvariant();Translate();if(db!=null)db.Put("lang",language);});
      tools.Controls.Add(lang);
      Add(tools,"Таблица",()=>{map.Hide();grid.Show();});
      Add(tools,"Карта",()=>{grid.Hide();map.Show();Render();});
      Add(tools,"Диапазон",RangeDialog);
      Add(tools,"Столбцы",ColumnDialog);
      Add(tools,"История",HistoryDialog);
      Add(tools,"Базы",Registries);
      Add(tools,"Умный дом",Import);
      Add(tools,"OpenWrt",Router);Add(tools,"OpenAI API",Assistant);
      share=Add(tools,"MCP · OFF",ToggleSharing);
      Add(tools,"Очистить",()=>{rows.Clear();Render();});
      mode=Choice("Off","ARP · 30 s","Ping · 1 min","Ping · 5 min","Ping · 15 min");
      mode.SelectedIndexChanged+=(s,e)=>{
        remoteTimer=false;monitor.Stop();
        if(mode.SelectedIndex>0 && Network!=null) {
          monitor.Interval=new[]{0,30,60,300,900}[mode.SelectedIndex]*1000;
          monitor.Start();
        }
      };
      stopWatchButton=Add(bottom,"TCP",StopWatch);stopWatchButton.Visible=false;
      labels.Remove(stopWatchButton);
      SetupWatch();
      tools.Controls.Add(mode);
      tools.Controls.Add(notifications);labels[notifications]=notifications.Text;
      map.Paint+=(s,e)=>{
        using(var pen=new Pen(Color.SlateGray)){
          int y=map.AutoScrollPosition.Y+10;
          foreach(Control card in map.Controls){
            int x=card.Left+card.Width/2;
            e.Graphics.DrawLine(pen,map.AutoScrollPosition.X+14,y,x,y);
            e.Graphics.DrawLine(pen,x,y,x,card.Top);
          }
        }
      };
      monitor.Tick+=async (s,e)=>{
        if(activity!=null || !Enabled)return;
        try{
          if(Network==null || !Network.Active()){mode.SelectedIndex=0;info.Text=T("Сеть изменилась");return;}
        }catch(Exception ex){mode.SelectedIndex=0;info.Text=ex.Message;return;}
        await Run(mode.SelectedIndex>1);
      };
      lanBox.SelectedIndexChanged+=(s,e)=>mode.SelectedIndex=0;
      tray.Icon=Icon;tray.Text="lanscaner";
      Disposed+=(s,e)=>{if(discovery!=null)discovery.Dispose();if(connector!=null)connector.Dispose();monitor.Dispose();tray.Dispose();if(db!=null)db.Dispose();};
      actions.Add(Add(bottom,"Wake-on-LAN",Wake));
      actions.Add(Add(bottom,"Порты",Ports));
      bottom.Controls.SetChildIndex(info,bottom.Controls.Count-1);
      Controls.Add(map);map.BringToFront();Controls.Add(tools);
      Controls.SetChildIndex(tools,Controls.GetChildIndex(top));
      unnamed.CheckedChanged+=(s,e)=>Render();
      grid.CellDoubleClick+=(s,e)=>{if(e.RowIndex>=0 && e.ColumnIndex<titles.Length)Guard(Details);};
      foreach(int i in new[]{0,2}) {
        var button=new DataGridViewButtonColumn{HeaderText="",Text="⧉",UseColumnTextForButtonValue=true,Width=38,ToolTipText=T("Скопировать адрес")};
        grid.Columns.Add(button);button.DisplayIndex=grid.Columns[i].DisplayIndex+1;
      }
      grid.CellContentClick+=(s,e)=>{
        if(e.RowIndex<0 || e.ColumnIndex<titles.Length)return;
        var d=(Device)grid.Rows[e.RowIndex].Tag;
        var text=e.ColumnIndex==titles.Length?d.IP:d.MAC;
        if(!String.IsNullOrEmpty(text))Guard(()=>{Clipboard.SetText(text);info.Text=T("Скопировано")+" · "+text;});
      };
      if(db!=null)Guard(()=>{
        var hidden=(db.Get("hidden")??"").Split('|');
        for(int i=1;i<titles.Length;i++)SetColumn(i,!hidden.Contains(titles[i]));
      });
      Translate();
    }
    void SetColumn(int i,bool show){
      grid.Columns[i].Visible=show;
      if(i==2)grid.Columns[titles.Length+1].Visible=show;
    }
    void ColumnDialog(){
      FlowLayoutPanel body;
      using(var f=Dialog("Столбцы",415,425,out body)){
        var list=new CheckedListBox{Width=360,Height=315,CheckOnClick=true};
        for(int i=1;i<titles.Length;i++)list.Items.Add(T(titles[i]),grid.Columns[i].Visible);
        body.Controls.Add(list);
        Add(body,"Сохранить",()=>{
          for(int i=1;i<titles.Length;i++)SetColumn(i,list.GetItemChecked(i-1));
          if(db!=null)db.Put("hidden",String.Join("|",titles.Where((t,i)=>!grid.Columns[i].Visible)));
          f.Close();
        });
        f.ShowDialog(this);
      }
    }
    void ResetNetwork() {
      if(connector!=null)StopSharing();
      if(discovery!=null)discovery.Dispose();
      if(!offlineMode)discovery=new Discovery(Network);
      StopWatch();serviceBadges.Clear();leases.Clear();fast=true;slots=12;
      first=Network.First;last=Network.Last;
      if(db==null)return;
      Guard(()=>{
        var saved=db.Get("range:"+Network.Id);
        if(saved==null)return;
        var parts=saved.Split('|');
        uint a,b;
        if(parts.Length==4 && ValidRange(parts[0],parts[1],out a,out b)) {
          first=a;last=b;fast=parts[2]=="1";
          if(new[]{"4","8","12","16"}.Contains(parts[3]))slots=int.Parse(parts[3]);
        }
      });
    }
    bool ValidRange(string start,string end,out uint a,out uint b) {
      return ValidRange(Network,start,end,out a,out b);
    }
    Form Dialog(string title,int width,int height,out FlowLayoutPanel body) {
      var f=new Form{Text=T(title),Font=Font,BackColor=BackColor,ForeColor=ForeColor,StartPosition=FormStartPosition.CenterParent,
        ClientSize=new Size(width,height),MinimizeBox=false,MaximizeBox=false,FormBorderStyle=FormBorderStyle.FixedDialog};
      body=new FlowLayoutPanel{Dock=DockStyle.Fill,AutoScroll=true,Padding=new Padding(14)};
      f.Controls.Add(body);return f;
    }
    void LabelFor(FlowLayoutPanel body,string text) {
      body.Controls.Add(new Label{Text=T(text),AutoSize=true,Padding=new Padding(0,6,0,0),UseMnemonic=false});
    }
    TextBox Field(FlowLayoutPanel body,string title,string value) {
      LabelFor(body,title);
      var box=new TextBox{Text=value,Width=335,MaxLength=512};
      body.Controls.Add(box);body.SetFlowBreak(box,true);return box;
    }
    void RangeDialog() {
      if(Network==null)return;
      FlowLayoutPanel body;
      using(var f=Dialog("Диапазон",540,295,out body)) {
        LabelFor(body,Network+" · "+Lan.Text(Network.Mask)+"\n"+Network.Mac+" · "+T("Шлюз")+" "+Network.Gateway);
        body.SetFlowBreak(body.Controls[0],true);
        var a=Field(body,"От",Lan.Text(first));var b=Field(body,"До",Lan.Text(last));
        var quick=Choice("350 ms","1000 ms");quick.SelectedIndex=fast?0:1;
        body.Controls.Add(quick); LabelFor(body,"×");
        var parallel=Choice(4,8,12,16);parallel.SelectedItem=slots;
        body.Controls.Add(parallel);body.SetFlowBreak(parallel,true);
        Add(body,"Сбросить",()=>{a.Text=Lan.Text(Network.First);b.Text=Lan.Text(Network.Last);});
        Add(body,"Сохранить",()=>{
          uint x,y;
          if(!ValidRange(a.Text,b.Text,out x,out y))throw new ArgumentException(Lan.Text(Network.First)+" … "+Lan.Text(Network.Last));
          if(db!=null)db.Put("range:"+Network.Id,String.Join("|",a.Text,b.Text,quick.SelectedIndex==0?"1":"0",parallel.Text));
          StopWatch();mode.SelectedIndex=0;first=x;last=y;fast=quick.SelectedIndex==0;slots=(int)parallel.SelectedItem;
          rows.Clear();Render();f.DialogResult=DialogResult.OK;
        });
        if(f.ShowDialog(this)==DialogResult.OK)refresh.PerformClick();
      }
    }
  }
}
