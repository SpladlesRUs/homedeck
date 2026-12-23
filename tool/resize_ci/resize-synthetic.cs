using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;
public static class ResizeSynthetic {
 [StructLayout(LayoutKind.Sequential)] public struct R { public int l,t,r,b; }
 [StructLayout(LayoutKind.Sequential)] public struct P { public int x,y; }
 [StructLayout(LayoutKind.Sequential)] public struct G { public int size,flags; public IntPtr active,focus,capture,menu,move,caret; public R caretRect; }
 [DllImport("user32.dll")] static extern bool GetClientRect(IntPtr h,out R r);
 [DllImport("user32.dll")] static extern bool GetWindowRect(IntPtr h,out R r);
 [DllImport("user32.dll")] static extern bool ClientToScreen(IntPtr h,ref P p);
 [DllImport("user32.dll")] static extern uint GetDpiForWindow(IntPtr h);
 [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
 [DllImport("user32.dll")] static extern bool GetGUIThreadInfo(uint tid,ref G g);
 [DllImport("user32.dll")] static extern bool IsChild(IntPtr parent,IntPtr child);
 [DllImport("user32.dll")] static extern IntPtr SetThreadDpiAwarenessContext(IntPtr value);
 [DllImport("user32.dll", SetLastError=true)] static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int w,int height,uint flags);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)] static extern IntPtr FindWindowEx(IntPtr p,IntPtr after,string cls,string name);
 static string State(IntPtr h) {
  R c,w; P o=new P(); if(!GetClientRect(h,out c)||!GetWindowRect(h,out w)||!ClientToScreen(h,ref o)) throw new Exception("Bounds unavailable");
  IntPtr ch=FindWindowEx(h,IntPtr.Zero,"FLUTTERVIEW",null); R cr=new R(); bool childOk=ch!=IntPtr.Zero && GetWindowRect(ch,out cr);
  uint pid; uint tid=GetWindowThreadProcessId(h,out pid); G g=new G();g.size=Marshal.SizeOf(typeof(G));bool focusOk=GetGUIThreadInfo(tid,ref g);
  return "qpc="+Stopwatch.GetTimestamp()+" utc_ticks="+DateTime.UtcNow.Ticks+" client="+(c.r-c.l)+","+(c.b-c.t)+" origin="+o.x+","+o.y+" dpi="+GetDpiForWindow(h)+" child="+ch+" child_ok="+childOk+" child_rect="+cr.l+","+cr.t+","+cr.r+","+cr.b+" foreground="+GetForegroundWindow()+" focus_ok="+focusOk+" focus="+g.focus;
 }
 static void Guard(IntPtr h) {
  uint pid;uint tid=GetWindowThreadProcessId(h,out pid);G g=new G();g.size=Marshal.SizeOf(typeof(G));
  if(GetForegroundWindow()!=h||!GetGUIThreadInfo(tid,ref g)||(g.focus!=h&&!IsChild(h,g.focus))) throw new Exception("Foreground/focus guard failed; stop without input");
 }
 public static void Run(IntPtr h,string dir,int rounds) {
  var old=SetThreadDpiAwarenessContext(new IntPtr(-4));
  try {
   Guard(h);Directory.CreateDirectory(dir);
   File.WriteAllText(Path.Combine(dir,"manifest.txt"),"synthetic geometry only; no forced DPI messages; qpf="+Stopwatch.Frequency+"\n"+State(h));
   for(int turn=0;turn<rounds*2;turn++) {
    Guard(h);int width=turn%2==0?1280:944,height=turn%2==0?800:561;
    var lines=new List<string>();var pictures=new List<Bitmap>();var names=new List<string>();
    var armed=new ManualResetEventSlim(false);var go=new ManualResetEventSlim(false);
    long begin=0;
    var capture=Task.Run(()=>{
     var prior=SetThreadDpiAwarenessContext(new IntPtr(-4));
     try {armed.Set();go.Wait();
      foreach(int deadline in new[]{0,16,32,48,64,96,112,144,200,300,421,448,512,800,1400}) {
       double elapsed=(Stopwatch.GetTimestamp()-begin)*1000.0/Stopwatch.Frequency;
       if(deadline>elapsed) Task.Delay(TimeSpan.FromMilliseconds(deadline-elapsed)).GetAwaiter().GetResult();
       string pre=State(h);R c;P o=new P();if(!GetClientRect(h,out c)||!ClientToScreen(h,ref o))throw new Exception("Capture bounds unavailable");
       var bitmap=new Bitmap(c.r-c.l,c.b-c.t);using(var graphics=Graphics.FromImage(bitmap)) graphics.CopyFromScreen(o.x,o.y,0,0,bitmap.Size,CopyPixelOperation.SourceCopy);
       lines.Add("sample="+deadline+" before "+pre+" after "+State(h));pictures.Add(bitmap);names.Add("turn-"+turn+"-"+deadline+".png");
      }
     } finally {SetThreadDpiAwarenessContext(prior);}
    });
    armed.Wait();R outer,client;GetWindowRect(h,out outer);GetClientRect(h,out client);
    string before=State(h);begin=Stopwatch.GetTimestamp();go.Set();
    bool ok=SetWindowPos(h,IntPtr.Zero,outer.l,outer.t,width+(outer.r-outer.l)-(client.r-client.l),height+(outer.b-outer.t)-(client.b-client.t),0x14);
    int error=Marshal.GetLastWin32Error();string after=State(h);capture.GetAwaiter().GetResult();
    lines.Insert(0,"resize turn="+turn+" target="+width+","+height+" ok="+ok+" last_error="+error+" before "+before+" after "+after);
    File.WriteAllLines(Path.Combine(dir,"turn-"+turn+".txt"),lines);
    for(int i=0;i<pictures.Count;i++){pictures[i].Save(Path.Combine(dir,names[i]),ImageFormat.Png);pictures[i].Dispose();}
    Guard(h);if(!ok)throw new Exception("SetWindowPos failed");
   }
  } finally {SetThreadDpiAwarenessContext(old);}
 }
}