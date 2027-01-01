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
    static async Task<bool> Available(IPAddress source,IPAddress ip,int port) {
      using(var client=new TcpClient(new IPEndPoint(source,0))) {
        try {
          var connect=client.ConnectAsync(ip,port);
          if(await Task.WhenAny(connect,Task.Delay(1000))!=connect)return false;
          await connect;return true;
        } catch(SocketException){return false;}
      }
    }
    void Ports() {
      var d=Selected;
      if(!Current(d))return;
      FlowLayoutPanel body;
      using(var f=Dialog(T("Порты")+" · "+d.IP,490,365,out body)){
        var services=new Dictionary<int,string>{{80,"HTTP"},{443,"HTTPS"},{445,"SMB"},{631,"IPP"},{22,"SSH"}};
        var results=new Dictionary<int,Button>();
        foreach(var entry in services){
          int port=entry.Key;
          LabelFor(body,port+"   ·   "+entry.Value);body.Controls[body.Controls.Count-1].Width=140;
          var b=Add(body,"…",()=>{
            if(!Current(d))return;
            if(port==445)OpenShare(d);
            else if(port==22) {
              var ssh=Path.Combine(Environment.SystemDirectory,"OpenSSH","ssh.exe");
              if(!File.Exists(ssh))throw new FileNotFoundException("Windows OpenSSH Client");
              Process.Start(new ProcessStartInfo(ssh,d.IP){UseShellExecute=true});
            } else Process.Start((port==443?"https://":"http://")+d.IP+":"+port+"/");
          });
          b.Enabled=false;body.SetFlowBreak(b,true);results[port]=b;
        }
        var retry=new GlassButton{Text=T("Повторить"),Night=night};
        body.Controls.Add(retry);
        retry.Click+=async (s,e)=>{
          retry.Enabled=false;
          try {
            if(!Current(d))return;
            var source=IPAddress.Parse(Lan.Text(Network.IP));
            await Task.WhenAll(results.Select(async pair=>{
              var b=pair.Value;b.Enabled=false;b.Text="…";
              var ok=await Available(source,IPAddress.Parse(d.IP),pair.Key);
              if(f.IsDisposed)return;
              b.Text=T(ok?"Доступен":"Нет ответа");
              b.ForeColor=night?Color.SpringGreen:Color.DarkGreen;b.Enabled=ok;
            }));
          } catch(Exception ex){if(!f.IsDisposed)MessageBox.Show(ex.Message);}
          finally {if(!f.IsDisposed)retry.Enabled=true;}
        };
        f.Shown+=(s,e)=>retry.PerformClick();f.ShowDialog(this);
      }
    }
  }
}
