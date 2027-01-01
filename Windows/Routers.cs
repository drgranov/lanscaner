using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using System.Net;
using System.Security.Cryptography;
using System.Text;
using System.Threading.Tasks;
using System.Windows.Forms;

namespace Lanscaner {
  public class RouterProfile {
    public string Title,Host,User,Secret;
    public bool HTTPS;
    public override string ToString(){return Title+" · "+Host;}
    byte[] Entropy(){return Encoding.UTF8.GetBytes("lanscaner|"+Host+"|"+User);}
    public void Protect(string password){
      Secret=String.IsNullOrEmpty(password)?"":Convert.ToBase64String(ProtectedData.Protect(Encoding.UTF8.GetBytes(password),Entropy(),DataProtectionScope.CurrentUser));
    }
    public string Reveal(){
      return String.IsNullOrEmpty(Secret)?"":Encoding.UTF8.GetString(ProtectedData.Unprotect(Convert.FromBase64String(Secret),Entropy(),DataProtectionScope.CurrentUser));
    }
  }
  sealed partial class MainWindow {
    static async Task<string> Rpc(string host,string token,string service,string method,object fields,string key){
      var req=(HttpWebRequest)WebRequest.Create("https://"+host+"/ubus");
      req.AllowAutoRedirect=false;req.Proxy=null;req.Method="POST";req.ContentType="application/json";
      var data=Encoding.UTF8.GetBytes(Engine.Json().Serialize(new{jsonrpc="2.0",id=1,method="call",@params=new object[]{token,service,method,fields}}));
      using(var timeout=new System.Threading.Timer(state=>req.Abort(),null,10000,System.Threading.Timeout.Infinite)){
        using(var post=await req.GetRequestStreamAsync())await post.WriteAsync(data,0,data.Length);
        using(var res=(HttpWebResponse)await req.GetResponseAsync())
        using(var stream=res.GetResponseStream())
        using(var buffer=new MemoryStream()){
          if(res.StatusCode!=HttpStatusCode.OK)throw new IOException("HTTPS · ubus");
          byte[] bytes=new byte[8192];int n;
          while((n=await stream.ReadAsync(bytes,0,bytes.Length))>0){
            if(buffer.Length+n>1048576)throw new InvalidDataException();
            buffer.Write(bytes,0,n);
          }
          var reply=Engine.Json().Deserialize<Dictionary<string,object>>(Encoding.UTF8.GetString(buffer.ToArray()));
          var result=reply["result"] as System.Collections.IList;
          if(result==null || result.Count!=2 || !(result[0] is int) || (int)result[0]!=0)throw new IOException("OpenWrt · "+service);
          return (string)((Dictionary<string,object>)result[1])[key];
        }
      }
    }
    static async Task<string> Ubus(RouterProfile p,string password){
      var token=await Rpc(p.Host,new string('0',32),"session","login",new{username=p.User,password,timeout=30},"ubus_rpc_session");
      if(token==null||token.Length!=32 || !token.All(Uri.IsHexDigit))throw new IOException("OpenWrt · login");
      var text=await Rpc(p.Host,token,"file","read",new{path="/tmp/dhcp.leases"},"data");
      if(text==null || text.Length>524288)throw new InvalidDataException();
      return text;
    }
    void Router(){
      if(Network==null || db==null)return;
      string key="profiles.router:"+Network.Id;
      var profiles=Engine.Json().Deserialize<List<RouterProfile>>(db.Get(key)??"[]");
      var old=db.Get("router:"+Network.Id);
      if(profiles.Count==0 && db.Get(key)==null && old!=null){
        var parts=old.Split('|');
        if(parts.Length==2)profiles.Add(new RouterProfile{Title="OpenWrt",Host=parts[0],User=parts[1]});
      }
      FlowLayoutPanel body;
      using(var f=Dialog("OpenWrt",625,450,out body)){
        var pick=Choice();pick.Width=345;body.Controls.Add(pick);
        var transport=Choice("SSH","HTTPS · ubus");body.Controls.Add(transport);body.SetFlowBreak(transport,true);
        var title=Field(body,"Имя","OpenWrt");var ip=Field(body,"IPv4",Network.Gateway);
        var user=Field(body,"Login","root");var pass=Field(body,"Password","");pass.UseSystemPasswordChar=true;
        var savePass=new CheckBox{Text="Windows DPAPI",AutoSize=true};body.Controls.Add(savePass);body.SetFlowBreak(savePass,true);
        LabelFor(body,"OpenSSH · known_hosts / HTTPS · "+T("Шлюз")+" "+Network.Gateway);
        body.SetFlowBreak(body.Controls[body.Controls.Count-1],true);
        transport.SelectedIndexChanged+=(s,e)=>pass.Enabled=savePass.Enabled=transport.SelectedIndex==1;
        pick.SelectedIndexChanged+=(s,e)=>Guard(()=>{
          var current=pick.SelectedItem as RouterProfile??new RouterProfile{Title="OpenWrt",Host=Network.Gateway,User="root"};
          title.Text=current.Title;ip.Text=current.Host;user.Text=current.User;
          transport.SelectedIndex=current.HTTPS?1:0;pass.Enabled=savePass.Enabled=current.HTTPS;
          savePass.Checked=!String.IsNullOrEmpty(current.Secret);pass.Clear();
        });
        Action<int> reload=index=>{
          pick.Items.Clear();pick.Items.Add("+ OpenWrt");pick.Items.AddRange(profiles.Cast<object>().ToArray());pick.SelectedIndex=index;
        };
        reload(profiles.Count>0?1:0);
        Func<RouterProfile> read=()=>{
          var profile=new RouterProfile{Title=title.Text.Trim(),Host=ip.Text.Trim(),User=user.Text.Trim(),HTTPS=transport.SelectedIndex==1};
          uint a,b;
          if(profile.Title==""||!ValidRange(profile.Host,profile.Host,out a,out b) || !Network.Active() ||
            (profile.HTTPS && profile.Host!=Network.Gateway) ||
            !System.Text.RegularExpressions.Regex.IsMatch(profile.User,@"\A[A-Za-z_][A-Za-z0-9_-]{0,31}\z"))throw new ArgumentException("IPv4 / Login / "+T("Шлюз"));
          return profile;
        };
        Func<RouterProfile,string> secret=p=>{
          var saved=pick.SelectedItem as RouterProfile;
          if(pass.Text=="" && saved!=null && saved.Host==p.Host && saved.User==p.User && saved.HTTPS)return saved.Reveal();
          return pass.Text;
        };
        Add(body,"Сохранить",()=>{
          var p=read();if(p.HTTPS && savePass.Checked)p.Protect(secret(p));
          int index=pick.SelectedIndex;
          if(index==0){profiles.Add(p);index=profiles.Count;}else profiles[index-1]=p;
          db.Put(key,Engine.Json().Serialize(profiles));reload(index);
        });
        Add(body,"Удалить",()=>{
          if(pick.SelectedIndex==0 || MessageBox.Show(f,T("Удалить")+" "+pick.Text+"?","OpenWrt",MessageBoxButtons.YesNo)!=DialogResult.Yes)return;
          profiles.RemoveAt(pick.SelectedIndex-1);db.Put(key,Engine.Json().Serialize(profiles));reload(0);leases.Clear();
        });
        var test=new GlassButton{Text=T("Проверить подключение"),Night=night};
        var sync=new GlassButton{Text=T("Обновить"),Night=night};
        body.Controls.AddRange(new Control[]{test,sync});
        EventHandler connect=async(sender,e)=>{
          try{
            var p=read();body.Enabled=false;
            var text=p.HTTPS?await Ubus(p,secret(p)):await ReadRouter(p.Host,p.User);
            if(f.IsDisposed || !Network.Active())return;
            if(!String.IsNullOrWhiteSpace(text) && !text.Split('\n').Any(line=>line.Split(' ').Length>=5))throw new InvalidDataException();
            var names=ParseLeases(text,Network);
            MessageBox.Show(f,"OpenWrt · DHCP · "+names.Count);
            if(sender==sync){
              leases.Clear();foreach(var item in names)leases[item.Key]=item.Value;
              f.DialogResult=DialogResult.OK;
            }
          } catch(Exception ex){if(!f.IsDisposed)MessageBox.Show(f,ex.Message,"OpenWrt");}
          finally{if(!f.IsDisposed)body.Enabled=true;}
        };
        test.Click+=connect;sync.Click+=connect;
        if(f.ShowDialog(this)==DialogResult.OK)refresh.PerformClick();
      }
    }
  }
}
