using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

namespace Lanscaner {
  // Keep the native Button's focus, accessibility, keyboard and click handling.
  internal sealed class GlassButton : Button {
    internal bool Primary, Night;
    bool hot, pressed, space;
    internal GlassButton() {
      DoubleBuffered=true;
      AutoSize=true;
      FlatStyle=FlatStyle.Flat;
      FlatAppearance.BorderSize=0;
      Padding=new Padding(11,4,11,4);
    }
    protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); hot=true; Invalidate(); }
    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); hot=false; Invalidate(); }
    protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); pressed=e.Button==MouseButtons.Left; Invalidate(); }
    protected override void OnMouseUp(MouseEventArgs e) { pressed=false; base.OnMouseUp(e); Invalidate(); }
    protected override void OnMouseCaptureChanged(EventArgs e) { if(!Capture) pressed=false; base.OnMouseCaptureChanged(e); Invalidate(); }
    protected override void OnKeyDown(KeyEventArgs e) { if(e.KeyCode==Keys.Space) space=true; base.OnKeyDown(e); Invalidate(); }
    protected override void OnKeyUp(KeyEventArgs e) { space=false; base.OnKeyUp(e); Invalidate(); }
    protected override void OnLostFocus(EventArgs e) { space=false; base.OnLostFocus(e); Invalidate(); }

    static GraphicsPath Capsule(RectangleF r) {
      var path=new GraphicsPath();
      float h=r.Height;
      path.AddArc(r.Left,r.Top,h,h,90,180);
      path.AddArc(r.Right-h,r.Top,h,h,270,180);
      path.CloseFigure();
      return path;
    }

    protected override void OnPaint(PaintEventArgs e) {
      if(SystemInformation.HighContrast || Width<Height || Height<14) { base.OnPaint(e); return; }
      var g=e.Graphics;
      var state=g.Save();
      bool down=Enabled && (space || (pressed && hot));
      bool hover=Enabled && hot && !down;
      float scale=g.DpiX/96f;
      float inset=Math.Max(1.5f,1.5f*scale);
      var r=new RectangleF(inset,inset+(down?scale:0),Width-2*inset,Height-2*inset-scale);
      g.SmoothingMode=SmoothingMode.AntiAlias;
      Color top, bottom, label;
      if(!Enabled) {
        top=Night?Color.FromArgb(54,65,76):Color.FromArgb(237,242,245);
        bottom=BackColor;
        label=Night?Color.FromArgb(153,171,182):Color.FromArgb(100,117,128);
      } else if(Primary) {
        top=hover?Color.FromArgb(0,136,146):Color.FromArgb(0,121,132);
        bottom=Color.FromArgb(0,79,97);
        label=Color.White;
      } else {
        top=Night?Color.FromArgb(67,90,106):Color.White;
        bottom=Night?Color.FromArgb(34,51,67):Color.FromArgb(214,230,240);
        label=ForeColor;
      }
      using(var path=Capsule(r))
      using(var body=new LinearGradientBrush(r,down?bottom:top,down?top:bottom,90f))
      using(var rim=new Pen(hover?Color.FromArgb(20,174,183):Color.FromArgb(Night?90:65,Night?Color.White:Color.Teal),scale))
      using(var gloss=new LinearGradientBrush(r,Color.FromArgb(down?0:Primary?42:hover?85:48,Color.White),Color.Transparent,90f)) {
        g.FillPath(body,path);
        g.SetClip(path,CombineMode.Intersect);
        g.FillEllipse(gloss,r.Left-r.Width*0.15f,r.Top-r.Height*0.56f,r.Width*1.3f,r.Height*1.04f);
        g.Restore(state);
        state=g.Save();
        g.SmoothingMode=SmoothingMode.AntiAlias;
        g.DrawPath(rim,path);
        if(Focused && ShowFocusCues) {
          var focus=r;
          focus.Inflate(-3*scale,-3*scale);
          using(var ring=Capsule(focus))
          using(var pen=new Pen(label,scale)) { pen.DashStyle=DashStyle.Dot; g.DrawPath(pen,ring); }
        }
      }
      g.Restore(state);
      TextRenderer.DrawText(g,Text,Font,Rectangle.Round(r),label,
        TextFormatFlags.HorizontalCenter|TextFormatFlags.VerticalCenter|TextFormatFlags.SingleLine|TextFormatFlags.NoPrefix);
    }
  }
}
