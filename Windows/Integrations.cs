using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq;
using System.Net;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;
namespace Lanscaner {
  sealed partial class MainWindow {
    readonly Dictionary<string,string> leases=new Dictionary<string,string>();
    static async Task<string> ReadRouter(string host,string user){
      var file=Path.Combine(Environment.SystemDirectory,"OpenSSH","ssh.exe");
      if(!File.Exists(file))throw new FileNotFoundException("Windows OpenSSH Client");
      var psi=new ProcessStartInfo(file,"-T -o BatchMode=yes -o StrictHostKeyChecking=yes -o ForwardAgent=no -o ClearAllForwardings=yes -o ConnectTimeout=6 -l "+user+" "+host+" cat /tmp/dhcp.leases"){
        UseShellExecute=false,CreateNoWindow=true,RedirectStandardOutput=true,StandardOutputEncoding=Encoding.UTF8
      };
      using(var p=Process.Start(psi)){
        var read=p.StandardOutput.ReadToEndAsync();
        if(!await Task.Run(()=>p.WaitForExit(12000))){p.Kill();throw new TimeoutException("OpenWrt");}
        if(p.ExitCode!=0)throw new IOException("OpenWrt · SSH "+p.ExitCode+" · known_hosts / SSH key");
        return await read;
      }
    }
    public class Result {public Output[] output {get;set;}}
    public class Output {public Content[] content {get;set;}}
    public class Content {public string text {get;set;}}
    static async Task<string> Ask(string secret,string prompt){
      var req=(HttpWebRequest)WebRequest.Create("https://api.openai.com/v1/responses");
      req.AllowAutoRedirect=false;req.Method="POST";req.ContentType="application/json";
      req.Headers["Authorization"]="Bearer "+secret;
      var bytes=Encoding.UTF8.GetBytes(Engine.Json().Serialize(new{model="gpt-4.1-mini",store=false,input=prompt}));
      using(var stream=await req.GetRequestStreamAsync())await stream.WriteAsync(bytes,0,bytes.Length);
      using(var response=await req.GetResponseAsync())
      using(var reader=new StreamReader(response.GetResponseStream())){
        var result=Engine.Json().Deserialize<Result>(await reader.ReadToEndAsync());
        if(result==null || result.output==null)throw new InvalidDataException();
        return String.Join("\n",result.output.Where(item=>item.content!=null).SelectMany(item=>item.content).Select(c=>c.text));
      }
    }
    void Assistant(){
      FlowLayoutPanel body;
      var summary="IPv4 "+rows.Count+" · "+T("Приватные MAC")+" "+rows.Count(d=>Engine.Local(d.MAC))+
        " · Ping "+rows.Count(d=>d.Ping=="Ответил")+" / "+rows.Count(d=>d.Ping=="Ответил"||d.Ping=="Нет ответа");
      using(var f=Dialog("OpenAI API",620,440,out body)){
        LabelFor(body,summary);body.SetFlowBreak(body.Controls[0],true);
        var key=Field(body,"API key","");key.UseSystemPasswordChar=true;
        var send=new GlassButton{Text=T("Отправить сводку"),Night=night};body.Controls.Add(send);
        var answer=new TextBox{ReadOnly=true,Multiline=true,Width=565,Height=260,ScrollBars=ScrollBars.Vertical};
        body.Controls.Add(answer);
        send.Click+=async(s,e)=>{
          if(String.IsNullOrWhiteSpace(key.Text))return;
          send.Enabled=false;
          try{
            var task=Ask(key.Text.Trim(),"Explain this Windows LAN inventory briefly in "+language+". Ping is responses / attempts. Do not infer security. "+summary);
            key.Clear();
            if(await Task.WhenAny(task,Task.Delay(40000))!=task)throw new TimeoutException();
            var text=await task;
            if(!f.IsDisposed)answer.Text=text;
          }catch(Exception){if(!f.IsDisposed)answer.Text=T("Ошибка · ")+"OpenAI API";}
          finally{if(!f.IsDisposed)send.Enabled=true;}
        };
        f.ShowDialog(this);
      }
    }
  }
}
