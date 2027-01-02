using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.IO;
using System.Linq;
using System.Net;
using System.Net.Sockets;
using System.Threading.Tasks;
using System.Windows.Forms;
namespace Lanscaner {
  sealed partial class MainWindow {
    bool Current(Device d) {
      if(d==null || Network==null || !rows.Contains(d))return false;
      uint ip=Lan.Number(IPAddress.Parse(d.IP));
      if(ip<first || ip>last || !Network.Active())throw new IOException(T("Сеть изменилась"));
      return true;
    }
    void OpenShare(Device row) {
      if(!Current(row))return;
      if(MessageBox.Show(T("Общие папки")+" · "+row.IP+"? "+T("Windows может использовать текущую учётную запись."),"SMB",MessageBoxButtons.OKCancel)==DialogResult.OK && Current(row))
        Process.Start(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.Windows),"explorer.exe"),@"\\"
          +row.IP);
    }
    void Wake(){WakeDevice(Selected);}
    void WakeDevice(Device d){
      if(!Current(d) || d.MAC=="")return;
      if(MessageBox.Show(this,T("Отправить пакет")+" · "+d.MAC+"?","Wake-on-LAN",MessageBoxButtons.OKCancel)!=DialogResult.OK || !Current(d))return;
      var bytes=Packet(d.MAC);
      using(var udp=new UdpClient(new IPEndPoint(IPAddress.Parse(Lan.Text(Network.IP)),0))){
        udp.EnableBroadcast=true;
        udp.Send(bytes,bytes.Length,new IPEndPoint(IPAddress.Parse(Lan.Text(Network.Last+1)),9));
      }
      info.Text="Wake-on-LAN · "+d.MAC+" ✓";
    }
    readonly Timer serviceTimer=new Timer();
    readonly Dictionary<string,string> serviceBadges=new Dictionary<string,string>();
    int serviceRevision;
    string watchKey,watchProfile,busyKey;
    GlassButton stopWatchButton;
    string ServiceKey(Device d){return "services|"+Scope+"|"+d.Identity+"|"+d.IP;}
    string Badge(Device d){
      string label;
      return serviceBadges.TryGetValue(ServiceKey(d),out label)?label:"";
    }
    void StopWatch(){
      serviceTimer.Stop();watchKey=null;watchProfile=null;
      if(stopWatchButton!=null)stopWatchButton.Visible=false;
    }
    void SetupWatch(){
      Disposed+=(s,e)=>serviceTimer.Dispose();
      serviceTimer.Tick+=async(s,e)=>{
        if(busyKey!=null || activity!=null || watchKey==null)return;
        try{
          var d=rows.FirstOrDefault(x=>ServiceKey(x)==watchKey);
          if(d==null || !Current(d))throw new IOException(T("Сеть изменилась"));
          string current;
          if(!Engine.Neighbors(Network).TryGetValue(Lan.Number(IPAddress.Parse(d.IP)),out current) || current!=d.MAC)
            throw new IOException(T("Сеть изменилась"));
          await CheckServices(d,watchProfile);
        }catch(Exception ex){StopWatch();if(!IsDisposed)info.Text=ex.Message;}
      };
    }
    List<ServiceRun> Log(string key){
      if(db==null)throw new IOException("SQLite");
      return Engine.Json().Deserialize<List<ServiceRun>>(db.Get(key)??"[]");
    }
    static async Task<ServiceSample> Measure(IPAddress source,IPAddress ip,int port){
      var sample=new ServiceSample{port=port,state="Нет ответа"};
      var clock=Stopwatch.StartNew();
      using(var client=new TcpClient(new IPEndPoint(source,0))){
        try{
          var connect=client.ConnectAsync(ip,port);
          if(await Task.WhenAny(connect,Task.Delay(1000))==connect){
            await connect;sample.state="Доступен";
          }else{
            client.Close();
            try{await connect;}catch(SocketException){}catch(ObjectDisposedException){}
          }
        }catch(SocketException ex){
          sample.state=ex.SocketErrorCode==SocketError.ConnectionRefused?"Отказ":
            ex.SocketErrorCode==SocketError.TimedOut?"Нет ответа":"Недоступен";
        }
      }
      sample.ms=Math.Round(clock.Elapsed.TotalMilliseconds,1);return sample;
    }
    async Task CheckServices(Device d,string profile){
      if(busyKey!=null || !Current(d) || d.Ping=="Этот ПК")throw new InvalidOperationException();
      var key=ServiceKey(d);
      var lan=Network;
      busyKey=key;
      try{
        var samples=new List<ServiceSample>();
        foreach(int port in ServiceRun.Ports(profile)){
          if(IsDisposed || Network!=lan || ServiceKey(d)!=key || !lan.Active())return;
          samples.Add(await Measure(IPAddress.Parse(Lan.Text(lan.IP)),IPAddress.Parse(d.IP),port));
        }
        if(IsDisposed || Network!=lan || ServiceKey(d)!=key || !lan.Active())return;
        var log=Log(key);
        var run=new ServiceRun{address=d.IP,date=DateTime.UtcNow.ToString("o"),profile=profile,samples=samples.ToArray()};
        run.AppendTo(log);db.Put(key,Engine.Json().Serialize(log));serviceRevision++;
        var open=samples.Where(x=>x.state=="Доступен").Select(x=>x.port).ToArray();
        serviceBadges[key]=open.Length==0?"TCP —":"TCP "+String.Join(", ",open);
        if(map.Visible)Render();
        if(watchKey==key){
          var lost=samples.Where(x=>x.Lost && ServiceRun.Ports(watchProfile).Contains(x.port)).Select(x=>x.port).ToArray();
          if(lost.Length>0){
            info.Text=T("Служба недоступна")+" · "+d.IP+" · TCP "+String.Join(", ",lost);
            if(notifications.Checked){tray.Visible=true;tray.ShowBalloonTip(5000,"lanscaner",info.Text,ToolTipIcon.Warning);}
          }
        }
      }finally{busyKey=null;}
    }
    async void RequestCheck(Device d,string profile){
      try{await CheckServices(d,profile);}catch(Exception ex){if(!IsDisposed)info.Text=ex.Message;}
    }
    void OpenPort(Device d,int port){
      if(!Current(d))return;
      if(port==445)OpenShare(d);
      else if(port==22){
        var ssh=Path.Combine(Environment.SystemDirectory,"OpenSSH","ssh.exe");
        if(!File.Exists(ssh))throw new FileNotFoundException("Windows OpenSSH Client");
        Process.Start(new ProcessStartInfo(ssh,d.IP){UseShellExecute=true});
      }else Process.Start((port==443||port==8443?"https://":"http://")+d.IP+":"+port+"/");
    }
    void Ports(){
      var d=Selected;
      if(!Current(d)||d.Ping=="Этот ПК")return;
      var key=ServiceKey(d);
      FlowLayoutPanel body;
      using(var f=Dialog(T("Порты")+" · "+d.IP,730,565,out body))
      using(var tick=new Timer{Interval=300}){
        var profiles=Choice(ServiceRun.Titles.Select(T).Cast<object>().ToArray());profiles.Width=190;
        if(watchKey==key)profiles.SelectedIndex=Array.IndexOf(ServiceRun.Keys,watchProfile);
        body.Controls.Add(profiles);
        var repeat=Choice(T("Выкл"),"1 min","5 min","15 min");repeat.Width=100;
        LabelFor(body,T("Мониторинг"));body.Controls.Add(repeat);
        var notify=new CheckBox{Text=T("Уведомления"),AutoSize=true,Checked=notifications.Checked};
        notify.CheckedChanged+=(s,e)=>notifications.Checked=notify.Checked;
        body.Controls.Add(notify);body.SetFlowBreak(notify,true);
        if(watchKey==key)repeat.SelectedIndex=Array.IndexOf(new[]{0,1,5,15},serviceTimer.Interval/60000);
        var panel=new Panel{Width=670,Height=340,AutoScroll=true};
        body.Controls.Add(panel);
        var history=new TextBox{ReadOnly=true,Multiline=true,ScrollBars=ScrollBars.Both,WordWrap=false,Visible=false,Width=670,Height=340};
        body.Controls.Add(history);
        var status=new Label{Width=665,Height=30};body.Controls.Add(status);
        Func<string> choice=()=>ServiceRun.Keys[profiles.SelectedIndex];
        var run=Add(body,"Проверить порты",()=>{history.Hide();panel.Show();RequestCheck(d,choice());});
        Add(body,"История",()=>{history.Visible=!history.Visible;panel.Visible=!history.Visible;});
        Add(body,"Экспорт CSV",()=>{
          using(var save=new SaveFileDialog{Filter="CSV|*.csv",FileName="services-"+d.IP+".csv"}){
            if(save.ShowDialog(f)==DialogResult.OK)File.WriteAllText(save.FileName,ServiceRun.Csv(Log(key)),new System.Text.UTF8Encoding(true));
          }
        });
        var stop=Add(body,"Остановить мониторинг",()=>{StopWatch();repeat.SelectedIndex=0;});
        Action draw=()=>{
          var log=Log(key);var last=log.FirstOrDefault();
          while(panel.Controls.Count>0)panel.Controls[0].Dispose();
          int y=0;
          foreach(var p in ServiceRun.Ports(choice())){
            var port=p;var row=last==null?null:last.samples.FirstOrDefault(r=>r.port==port);
            var before=row!=null&&row.previous!=null&&row.previous!=row.state?T(row.previous)+" →":"";
            panel.Controls.Add(new Label{Left=8,Top=y+10,Width=395,Height=28,Text=port+"   "+ServiceRun.Labels[port]+
              (row==null?"":"     "+row.ms.ToString("F1")+" ms     "+before)});
            var b=new GlassButton{Left=405,Top=y,Night=night,BackColor=BackColor,Text=row==null?"—":T(row.state),
              ForeColor=night?Color.SpringGreen:Color.DarkGreen,Enabled=row!=null&&row.state=="Доступен"};
            b.Click+=(s,e)=>Guard(()=>OpenPort(d,port));panel.Controls.Add(b);y+=45;
          }
          history.Lines=log.SelectMany(r=>r.samples.Select(x=>r.date+"   "+r.profile+"   "+x.port+"   "+x.ms+" ms   "+
            (x.previous==null || x.previous==x.state?"":T(x.previous)+" → ")+T(x.state))).ToArray();
          status.Text=(last==null?"":last.date)+"   "+(watchKey==null?"":T("Мониторинг")+" · "+watchKey.Split('|').Last()+" · "+watchProfile);
        };
        profiles.SelectedIndexChanged+=(s,e)=>Guard(draw);
        repeat.SelectedIndexChanged+=(s,e)=>{
          if(repeat.SelectedIndex==0){if(watchKey==key)StopWatch();return;}
          StopWatch();watchKey=key;watchProfile=choice();
          stopWatchButton.Text="■  TCP · "+d.IP;stopWatchButton.Visible=true;
          serviceTimer.Interval=new[]{0,1,5,15}[repeat.SelectedIndex]*60000;serviceTimer.Start();
          RequestCheck(d,watchProfile);
        };
        string previous="";
        tick.Tick+=(s,e)=>{
          var state=serviceRevision+"/"+busyKey+"/"+watchKey+"/"+watchProfile;
          if(previous!=state){previous=state;Guard(draw);}
          if(watchKey==null && repeat.SelectedIndex>0)repeat.SelectedIndex=0;
          profiles.Enabled=busyKey==null&&watchKey!=key;
          repeat.Enabled=busyKey==null && d.MAC!="" && (watchKey==null||watchKey==key);
          run.Enabled=busyKey==null;stop.Enabled=watchKey!=null;
          if(busyKey==key)status.Text=T("Обновление…");
        };
        draw();tick.Start();
        f.Shown+=(s,e)=>{if(watchKey!=key && busyKey==null)RequestCheck(d,choice());};
        try{f.ShowDialog(this);}
        finally{foreach(Control control in body.Controls)labels.Remove(control);}
      }
    }
  }
}
