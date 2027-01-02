using System;
using System.Collections.Generic;
using System.Drawing;
using System.Linq;
using System.Windows.Forms;
namespace Lanscaner {
  sealed partial class MainWindow {
    void DrawMap(List<Device> devices) {
      map.SuspendLayout();
      try {
        var scroll=map.AutoScrollPosition;
        map.AutoScrollPosition=Point.Empty;
        while(map.Controls.Count>0)map.Controls[0].Dispose();
        if(Network==null)return;
        var layout=CardLayout.Arrange(Scope,rows,map.ClientSize.Width,key=>db==null?null:db.Get(key));
        foreach(var d in devices) {
          var item=d;
          string key=CardLayout.Key(Scope,d);
          var card=new Label{Location=layout[d],Size=new Size(CardLayout.Width,CardLayout.Height),BackColor=grid.DefaultCellStyle.BackColor,
            Cursor=Cursors.Hand,UseMnemonic=false,Padding=new Padding(8),AutoEllipsis=true,
            Text=(d.Name==""?T("Без имени"):d.Name)+"\n"+d.IP+"   ·   "+T(d.Ping)+"\n"+d.MAC+"\n"+Badge(d),Tag=d};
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
            if(moved){
              var offset=map.AutoScrollPosition;
              var dest=new Point(card.Left-offset.X,card.Top-offset.Y);
              if(CardLayout.Free(dest,layout.Where(pair=>pair.Key!=item).Select(pair=>pair.Value))){
                if(db!=null)Guard(()=>db.Put(key,dest.X+","+dest.Y));
                layout[item]=dest;
              }else card.Location=new Point(layout[item].X+offset.X,layout[item].Y+offset.Y);
              map.Invalidate();return;
            }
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
