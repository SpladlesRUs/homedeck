using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using System.Threading.Tasks;

namespace ResizeMetadata {
 public sealed class Snapshot {
  public bool Identity,Window,Nonce,Child,Foreground,Focus,Bounds;
  public int Width,Height,ChildWidth,ChildHeight,X,Y,Dpi,ChildDpi,ChildX,ChildY;
  public long Qpc;
 }
 public static class Qualification {
  public static string Reject(Snapshot a,Snapshot b,bool inFlight) {
   if(!a.Identity||!b.Identity)return "identity";
   if(!a.Window||!b.Window||!a.Nonce||!b.Nonce)return "stale-window";
   if(!a.Child||!b.Child)return "ambiguous-child";
   if(!a.Foreground||!b.Foreground)return "foreign-foreground";
   if(!a.Focus||!b.Focus)return "foreign-focus";
   if(!a.Bounds||!b.Bounds||a.Width<=0||a.Height<=0||b.Width<=0||b.Height<=0||a.ChildWidth<=0||a.ChildHeight<=0||b.ChildWidth<=0||b.ChildHeight<=0||a.Dpi<=0||b.Dpi<=0||a.ChildDpi<=0||b.ChildDpi<=0)return "invalid-bounds";
   if(inFlight)return "in-flight-resize";
   if(a.Width!=b.Width||a.Height!=b.Height||a.X!=b.X||a.Y!=b.Y||a.Dpi!=b.Dpi||a.ChildWidth!=b.ChildWidth||a.ChildHeight!=b.ChildHeight||a.ChildDpi!=b.ChildDpi||a.ChildX!=b.ChildX||a.ChildY!=b.ChildY)return "unstable-bounds";
   if(a.Dpi!=a.ChildDpi)return "dpi-parent-child-mismatch";
   if(a.Width!=a.ChildWidth||a.Height!=a.ChildHeight||a.X!=a.ChildX||a.Y!=a.ChildY)return "child-parent-mismatch";
   return "coherent-metadata-only";
  }
  public static void RequireCaptureOff(string mode) {
   if(mode!="Off")throw new NotSupportedException("Window capture is unqualified; no fallback backend exists");
  }
 }
 public sealed class Sample {
  public int Turn,NominalMs;public double ActualMs,ReadCostMs;
  public string Qualification;public Snapshot Before,After;
  public string Pixels="none",Presentation="unobserved";
 }
 public sealed class Result {
  public string Status="not-started",Cleanup="not-started";
  public string Capture="Off",Presentation="unobserved",DpiExperiment="physical-size-only";
  public long Frequency=Stopwatch.Frequency;
  public List<Sample> Samples=new List<Sample>();
  public List<string> Resizes=new List<string>();
 }
 public sealed class NativeSession : IDisposable {
  [StructLayout(LayoutKind.Sequential)]struct R{public int L,T,Rt,B;}
  [StructLayout(LayoutKind.Sequential)]struct P{public int X,Y;}
  [StructLayout(LayoutKind.Sequential)]struct G{public int Size,Flags;public IntPtr Active,Focus,Capture,Menu,Move,Caret;public R CaretRect;}
  [DllImport("user32.dll")]static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")]static extern uint GetWindowThreadProcessId(IntPtr h,out uint pid);
  [DllImport("user32.dll")]static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")]static extern bool GetGUIThreadInfo(uint tid,ref G g);
  [DllImport("user32.dll")]static extern bool IsChild(IntPtr root,IntPtr child);
  [DllImport("user32.dll")]static extern bool GetClientRect(IntPtr h,out R r);
  [DllImport("user32.dll")]static extern bool GetWindowRect(IntPtr h,out R r);
  [DllImport("user32.dll")]static extern bool ClientToScreen(IntPtr h,ref P p);
  [DllImport("user32.dll")]static extern uint GetDpiForWindow(IntPtr h);
  [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern IntPtr FindWindowEx(IntPtr root,IntPtr after,string cls,string name);
  [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern bool SetProp(IntPtr h,string key,IntPtr value);
  [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern IntPtr GetProp(IntPtr h,string key);
  [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern IntPtr RemoveProp(IntPtr h,string key);
  [DllImport("user32.dll")]static extern IntPtr SetThreadDpiAwarenessContext(IntPtr context);
  [DllImport("user32.dll",SetLastError=true)]static extern bool SetWindowPos(IntPtr h,IntPtr after,int x,int y,int w,int height,uint flags);
  readonly int pid;readonly long start;readonly string exe,key;
  readonly IntPtr root,child;readonly uint tid;
  public string Cleanup="not-disposed";
  bool MatchesProcess(){try{using(var p=Process.GetProcessById(pid)){return p.StartTime.ToUniversalTime().Ticks==start&&String.Equals(p.MainModule.FileName,exe,StringComparison.OrdinalIgnoreCase);}}catch{return false;}}
  bool Own(IntPtr h){uint actual;return IsWindow(h)&&GetWindowThreadProcessId(h,out actual)!=0&&actual==(uint)pid;}
  public NativeSession(int expectedPid,long expectedStart,string expectedExe,long hwnd) {
   pid=expectedPid;start=expectedStart;exe=Path.GetFullPath(expectedExe);root=new IntPtr(hwnd);key="HomeDeck.MetadataProbe."+Guid.NewGuid().ToString("N");
   if(!MatchesProcess()||!Own(root))throw new InvalidOperationException("identity");
   uint actual;tid=GetWindowThreadProcessId(root,out actual);
   child=FindWindowEx(root,IntPtr.Zero,"FLUTTERVIEW",null);
   if(child==IntPtr.Zero||!Own(child)||!IsChild(root,child)||FindWindowEx(root,child,"FLUTTERVIEW",null)!=IntPtr.Zero)throw new InvalidOperationException("ambiguous-child");
   // Nonce properties disappear on HWND destruction, guarding same-PID reuse.
   if(!SetProp(root,key,new IntPtr(1)))throw new InvalidOperationException("nonce");
   if(!SetProp(child,key,new IntPtr(1))){RemoveProp(root,key);throw new InvalidOperationException("nonce");}
  }
  public Snapshot Read(){
   var s=new Snapshot{Qpc=Stopwatch.GetTimestamp()};
   s.Identity=MatchesProcess();if(!s.Identity)return s;
   s.Window=Own(root);if(!s.Window)return s;
   s.Nonce=GetProp(root,key)==new IntPtr(1)&&Own(child)&&GetProp(child,key)==new IntPtr(1);if(!s.Nonce)return s;
   s.Child=IsChild(root,child)&&FindWindowEx(root,IntPtr.Zero,"FLUTTERVIEW",null)==child&&FindWindowEx(root,child,"FLUTTERVIEW",null)==IntPtr.Zero;if(!s.Child)return s;
   s.Foreground=GetForegroundWindow()==root;if(!s.Foreground)return s;
   var g=new G{Size=Marshal.SizeOf(typeof(G))};
   s.Focus=GetGUIThreadInfo(tid,ref g)&&Own(g.Focus)&&(g.Focus==root||IsChild(root,g.Focus));if(!s.Focus)return s;
   R r=new R(),c=new R();var origin=new P();
   s.Bounds=GetClientRect(root,out r)&&ClientToScreen(root,ref origin)&&GetWindowRect(child,out c);
   if(s.Bounds){s.Width=r.Rt-r.L;s.Height=r.B-r.T;s.X=origin.X;s.Y=origin.Y;s.ChildX=c.L;s.ChildY=c.T;s.ChildWidth=c.Rt-c.L;s.ChildHeight=c.B-c.T;s.Dpi=(int)GetDpiForWindow(root);s.ChildDpi=(int)GetDpiForWindow(child);}
   return s;
  }
  public void Resize(int width,int height){
   var a=Read();var b=Read();if(Qualification.Reject(a,b,false)!="coherent-metadata-only")throw new InvalidOperationException("resize-precondition");
   R outer,client;if(!GetWindowRect(root,out outer)||!GetClientRect(root,out client))throw new InvalidOperationException("resize-bounds");
   // Same synthetic synchronous resize and no-activate/no-z-order flags as reviewed driver.
   if(!SetWindowPos(root,IntPtr.Zero,outer.L,outer.T,width+(outer.Rt-outer.L)-(client.Rt-client.L),height+(outer.B-outer.T)-(client.B-client.T),0x14))throw new InvalidOperationException("resize-api");
  }
  public Result Run(int rounds){
   if(rounds<1||rounds>4)throw new ArgumentOutOfRangeException("rounds");
   var result=new Result();var collected=new List<Sample>();int accepting=1;var cancel=new CancellationTokenSource();var old=SetThreadDpiAwarenessContext(new IntPtr(-4));
   try{
    for(int turn=0;turn<rounds*2;turn++){
     int flight=1,abort=0;long begin=0;var armed=new ManualResetEventSlim();var go=new ManualResetEventSlim();int current=turn;
     var sampler=Task.Run(()=>{
      var prior=SetThreadDpiAwarenessContext(new IntPtr(-4));
      try{armed.Set();if(!go.Wait(1000,cancel.Token))throw new TimeoutException();
       foreach(int deadline in new[]{0,16,32,48,64,96,112,144,200,300,421,448,512,800,1400}){
        cancel.Token.ThrowIfCancellationRequested();double elapsed=(Stopwatch.GetTimestamp()-begin)*1000.0/Stopwatch.Frequency;
        if(deadline>elapsed)Task.Delay(TimeSpan.FromMilliseconds(deadline-elapsed),cancel.Token).GetAwaiter().GetResult();
        long readStart=Stopwatch.GetTimestamp();bool moving=Volatile.Read(ref flight)!=0;var a=Read();var b=Read();moving|=Volatile.Read(ref flight)!=0;
        var q=Qualification.Reject(a,b,moving);
        lock(collected){if(Volatile.Read(ref accepting)!=0)collected.Add(new Sample{Turn=current,NominalMs=deadline,ActualMs=(readStart-begin)*1000.0/Stopwatch.Frequency,ReadCostMs=(Stopwatch.GetTimestamp()-readStart)*1000.0/Stopwatch.Frequency,Qualification=q,Before=a,After=b});}
        if(q!="coherent-metadata-only"&&q!="in-flight-resize"&&q!="unstable-bounds"&&q!="child-parent-mismatch"&&q!="dpi-parent-child-mismatch"){Interlocked.Exchange(ref abort,1);break;}
       }
      }finally{SetThreadDpiAwarenessContext(prior);}
     });
     try{
      if(!armed.Wait(1000))throw new TimeoutException();var initial=Read();begin=Stopwatch.GetTimestamp();go.Set();
      long enter=Stopwatch.GetTimestamp();Resize(turn%2==0?1280:944,turn%2==0?800:561);long exit=Stopwatch.GetTimestamp();Interlocked.Exchange(ref flight,0);
      result.Resizes.Add("turn="+turn+" target="+(turn%2==0?"1280,800":"944,561")+" from="+initial.Width+","+initial.Height+" enter_qpc="+enter+" exit_qpc="+exit);
      if(!sampler.Wait(3500))throw new TimeoutException();if(Volatile.Read(ref abort)!=0)throw new InvalidOperationException("sample-scope");
     }finally{cancel.Cancel();go.Set();if(sampler.IsCompleted){armed.Dispose();go.Dispose();}}
     cancel.Dispose();cancel=new CancellationTokenSource();
    }
    result.Status="completed-metadata-only";
   }catch(Exception e){result.Status=e is TimeoutException?"helper-timeout":"rejected-or-error";}
   finally{cancel.Cancel();lock(collected){Interlocked.Exchange(ref accepting,0);result.Samples=new List<Sample>(collected);}SetThreadDpiAwarenessContext(old);Dispose();result.Cleanup=Cleanup;}
   return result;
  }
  public void Dispose(){
   // Never remove properties from a reused/foreign window.
   if(MatchesProcess()){
    if(Own(child)&&GetProp(child,key)==new IntPtr(1))RemoveProp(child,key);
    if(Own(root)&&GetProp(root,key)==new IntPtr(1))RemoveProp(root,key);
    Cleanup="nonce-removal-attempted";
   }else Cleanup="identity-lost-no-window-operation";
  }
 }
}
