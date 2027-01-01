using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;
using System.Diagnostics;

namespace Lanscaner {
  sealed partial class MainWindow {
    readonly CheckBox notifications=new CheckBox{Text="Уведомления",AutoSize=true};
    List<Snapshot> Recent(int limit=100) {
      if(db==null || Network==null)return new List<Snapshot>();
      return db.History(Scope,limit).Select(s=>Engine.Json().Deserialize<Snapshot>(s)).ToList();
    }
    void RecordScan() {
      var now=new Snapshot{Id=Guid.NewGuid().ToString(),At=DateTime.UtcNow,Items=rows};
      var recent=notifications.Checked?Recent():new List<Snapshot>();
      db.Record(Scope,Engine.Json().Serialize(now),Engine.Json().Serialize(book));
      if(recent.Count==0)return;
      var known=new HashSet<string>(recent.SelectMany(x=>x.Responses().Keys));
      var added=now.Responses().Where(p=>!known.Contains(p.Key)).Select(p=>p.Value).ToList();
      if(added.Count==0)return;
      tray.Visible=true;
      tray.ShowBalloonTip(5000,"lanscaner · +"+added.Count,String.Join(", ",added.Take(4).Select(d=>d.IP+" "+d.Name)),ToolTipIcon.Info);
    }
    void HistoryDialog() {
      var data=Recent();
      if(data.Count==0){MessageBox.Show(T("Нет записей"));return;}
      FlowLayoutPanel body;
      using(var f=Dialog("История",790,525,out body)){
        var start=Choice(data.Cast<object>().ToArray());var end=Choice(data.Cast<object>().ToArray());
        start.Width=end.Width=235;start.SelectedIndex=Math.Min(1,data.Count-1);
        body.Controls.Add(start);LabelFor(body,"→");body.Controls.Add(end);
        body.SetFlowBreak(end,true);
        var box=new TextBox{Multiline=true,ReadOnly=true,ScrollBars=ScrollBars.Both,WordWrap=false,Width=745,Height=355};
        Action compare=()=>{
          var lines=((Snapshot)end.SelectedItem).Changes((Snapshot)start.SelectedItem).ToArray();
          box.Lines=lines.Length==0?new[]{T("Изменений нет")}:lines;
        };
        start.SelectedIndexChanged+=(s,e)=>compare();end.SelectedIndexChanged+=(s,e)=>compare();
        Add(body,"Сравнение",compare);
        Add(body,"Снимок",()=>box.Lines=((Snapshot)end.SelectedItem).Items.Select(d=>d.IP+"   "+d.MAC+"   "+d.Name+"   "+T(d.Ping)).ToArray());
        Add(body,"Доступность",()=>box.Lines=data.SelectMany(x=>x.Responses().Keys).GroupBy(x=>x)
          .Select(g=>g.Key+"    "+g.Count()+" / "+data.Count+"    "+((double)g.Count()/data.Count).ToString("P0")).ToArray());
        body.Controls.Add(box);compare();f.ShowDialog(this);
      }
    }
    void Details() {
      var d=Selected;
      if(d==null || Network==null)return;
      Profile p;
      if(!book.TryGetValue(Key(d),out p)||p==null)p=new Profile();
      FlowLayoutPanel body;
      using(var f=Dialog(d.IP,585,460,out body)) {
        LabelFor(body,d.IP+"   "+d.MAC+"   "+T(d.Ping)+"\n"+d.Vendor+"   "+d.DNS+"\n"+T("Последний ответ")+"  "+d.LastSeen);
        body.SetFlowBreak(body.Controls[0],true);
        var name=Field(body,"Своё имя",p.Alias);var group=Field(body,"Группа",p.Group);
        var note=Field(body,"Заметка",p.Note);var link=Field(body,"URL",p.Link);
        Func<string> url=()=>{
          Uri u;
          if(!Uri.TryCreate(link.Text,UriKind.Absolute,out u) || (u.Scheme!="http" && u.Scheme!="https") || u.UserInfo!="")
            throw new ArgumentException("HTTP / HTTPS");
          return u.AbsoluteUri;
        };
        Add(body,"Открыть ссылку",()=>Process.Start(url()));
        Add(body,"Сохранить",()=>{
          var updated=new Profile{Home=p.Home,Name=p.Name,LastIP=d.IP,Observations=p.Observations,LastSeen=p.LastSeen,
            Alias=name.Text.Trim(),Group=group.Text.Trim(),Note=note.Text.Trim(),Link=link.Text.Trim()==""?"":url()};
          var copy=new Dictionary<string,Profile>(book);copy[Key(d)]=updated;
          db.Put("profiles",Engine.Json().Serialize(copy));book=copy;
          d.Note=updated.Note;d.Group=updated.Group;
          ApplyName(d,updated);Render();f.Close();
        }).Enabled=d.MAC!="" && writable && activity==null && db!=null;
        f.ShowDialog(this);
      }
    }
    void DrawMap(List<Device> devices) {
      map.SuspendLayout();
      try {
        var scroll=map.AutoScrollPosition;
        map.AutoScrollPosition=Point.Empty;
        while(map.Controls.Count>0)map.Controls[0].Dispose();
        if(Network==null)return;
        int cols=Math.Max(1,(map.ClientSize.Width-24)/222);
        int index=0;
        foreach(var d in devices) {
          var item=d;
          string key="map:"+Scope+"|"+d.Identity;
          int x=14+index%cols*222,y=22+index/cols*110;index++;
          if(db!=null) {
            var saved=db.Get(key);
            if(saved!=null){var pair=saved.Split(',');int a,b;
              if(pair.Length==2&&int.TryParse(pair[0],out a)&&int.TryParse(pair[1],out b)){x=a;y=b;}}
          }
          var card=new Label{Location=new Point(x,y),Size=new Size(208,94),BackColor=grid.DefaultCellStyle.BackColor,
            Cursor=Cursors.Hand,UseMnemonic=false,Padding=new Padding(8),AutoEllipsis=true,
            Text=(d.Name==""?T("Без имени"):d.Name)+"\n"+d.IP+"   ·   "+T(d.Ping)+"\n"+d.MAC,Tag=d};
          card.Paint+=(s,e)=>{using(var pen=new Pen(item.Ping=="Ответил"?Color.MediumSeaGreen:Color.SlateGray,3))
            e.Graphics.DrawLine(pen,1,0,1,card.Height);};
          Point anchor=Point.Empty;bool moved=false;
          card.MouseDown+=(s,e)=>{anchor=e.Location;moved=false;card.Capture=true;card.BringToFront();};
          card.MouseMove+=(s,e)=>{
            if(!card.Capture||e.Button!=MouseButtons.Left)return;
            if(!moved && Math.Abs(e.X-anchor.X)+Math.Abs(e.Y-anchor.Y)<6)return;
            moved=true;
            card.Location=new Point(Math.Max(0,card.Left+e.X-anchor.X),Math.Max(0,card.Top+e.Y-anchor.Y));map.Invalidate();
          };
          card.MouseUp+=(s,e)=>{
            card.Capture=false;
            if(moved){if(db!=null)Guard(()=>db.Put(key,(card.Left-map.AutoScrollPosition.X)+","+(card.Top-map.AutoScrollPosition.Y)));return;}
            foreach(DataGridViewRow r in grid.Rows)if(r.Tag==item){
              grid.CurrentCell=r.Cells[0];Guard(Details);break;
            }
          };
          map.Controls.Add(card);
        }
        map.AutoScrollPosition=new Point(-scroll.X,-scroll.Y);
      } finally {map.ResumeLayout(true);map.Invalidate();}
    }
  }
}
