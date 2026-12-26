using System;using System.Diagnostics;using System.IO;using System.Runtime.InteropServices;
// Read-only WCT flags=0: no out-of-process traversal. Never output lock names,
// foreign identities, handles, memory, environment, input or command lines.
public static class OwnedWaits {
 [StructLayout(LayoutKind.Explicit,Size=280)]public struct Node {
  [FieldOffset(0)]public int Type;[FieldOffset(4)]public int Status;
  [FieldOffset(8)]public uint Pid;[FieldOffset(12)]public uint Tid;
 }
 [DllImport("advapi32.dll",SetLastError=true)]static extern IntPtr OpenThreadWaitChainSession(uint flags,IntPtr callback);
 [DllImport("advapi32.dll",SetLastError=true)]static extern bool GetThreadWaitChain(IntPtr session,IntPtr context,uint flags,uint tid,ref uint count,[In,Out]Node[] nodes,out bool cycle);
 [DllImport("advapi32.dll")]static extern void CloseThreadWaitChainSession(IntPtr session);
 [DllImport("kernel32.dll")]static extern IntPtr OpenThread(uint access,bool inherit,uint tid);
 [DllImport("kernel32.dll")]static extern uint GetProcessIdOfThread(IntPtr thread);
 [DllImport("kernel32.dll")]static extern bool CloseHandle(IntPtr handle);
 [StructLayout(LayoutKind.Sequential)]struct IoCounters{public ulong ReadOps,WriteOps,OtherOps,ReadBytes,WriteBytes,OtherBytes;}
 [DllImport("kernel32.dll")]static extern IntPtr OpenProcess(uint access,bool inherit,int pid);
 [DllImport("kernel32.dll")]static extern bool GetProcessIoCounters(IntPtr process,out IoCounters counters);
 // Item 492 observation only: aggregate counters of the owned target, no names or contents.
 static void Counters(Process p,int pid){
  IntPtr h=OpenProcess(0x1000,false,pid);
  if(h==IntPtr.Zero){Log("process-io unavailable");}
  else{try{IoCounters c;if(GetProcessIoCounters(h,out c))Log("process-io read_ops="+c.ReadOps+" write_ops="+c.WriteOps+" other_ops="+c.OtherOps+" read_bytes="+c.ReadBytes+" write_bytes="+c.WriteBytes+" other_bytes="+c.OtherBytes);else Log("process-io unavailable");}finally{CloseHandle(h);}}
  try{Log("process-cpu total_ms="+(long)p.TotalProcessorTime.TotalMilliseconds+" user_ms="+(long)p.UserProcessorTime.TotalMilliseconds);}catch{Log("process-cpu unavailable");}
 }
 public static string Describe(Node node,int pid){
  if(node.Type==8)return node.Pid==(uint)pid?"owned-thread="+node.Tid+" status="+node.Status:"foreign-thread-redacted";
  return "wait-object type="+node.Type+" status="+node.Status;
 }
 static string output;static void Log(string text){using(var f=new FileStream(output,FileMode.Append,FileAccess.Write,FileShare.ReadWrite,4096,FileOptions.WriteThrough))using(var w=new StreamWriter(f)){w.WriteLine("qpc="+Stopwatch.GetTimestamp()+" "+text);w.Flush();f.Flush(true);}}
 static void Own(Process p,long ticks,string exe){p.Refresh();if(p.HasExited||p.StartTime.ToUniversalTime().Ticks!=ticks||!String.Equals(p.MainModule.FileName,exe,StringComparison.OrdinalIgnoreCase))throw new Exception("ownership");}
 public static int Main(string[] a){
  try{
   int pid=int.Parse(a[0]);long ticks=long.Parse(a[1]);string exe=a[2];output=a[3];
   Log("collector-enter target="+pid+" nonce="+a[4]);
   using(var p=Process.GetProcessById(pid)){
    Own(p,ticks,exe);Log("identity-verified");
    // Wait for an owned process to exit, not a timing gate or success heuristic.
    if(p.WaitForExit(5000)){Log("target-exited-before-sample");Log("collector-complete reason=target-exited");return 0;}
    for(int round=1;round<=3;round++){
    Own(p,ticks,exe);Log("round="+round);Counters(p,pid);
    IntPtr s=OpenThreadWaitChainSession(0,IntPtr.Zero);
    if(s==IntPtr.Zero){Log("unsupported-wct error="+Marshal.GetLastWin32Error());return 2;}
    try{
     int n=0;foreach(ProcessThread t in p.Threads){
      if(++n>32){Log("thread-bound-32");break;}Own(p,ticks,exe);
      string state="unavailable";try{state=t.ThreadState.ToString();if(t.ThreadState==System.Diagnostics.ThreadState.Wait)state+="/"+t.WaitReason;}catch{}
      Log("thread="+t.Id+" state="+state+" before-wct");
      try{Log("thread="+t.Id+" cpu_ms="+(long)t.TotalProcessorTime.TotalMilliseconds+" start_utc_ticks="+t.StartTime.ToUniversalTime().Ticks);}catch{Log("thread="+t.Id+" cpu-unavailable");}
      IntPtr pinned=OpenThread(0x0800,false,(uint)t.Id);
      if(pinned==IntPtr.Zero){Log("thread-lifetime-unavailable");continue;}
      try{
      if(GetProcessIdOfThread(pinned)!=(uint)pid){Log("thread-owner-rejected");continue;}
      uint count=16;var nodes=new Node[16];bool cycle;
      bool ok=GetThreadWaitChain(s,IntPtr.Zero,0,(uint)t.Id,ref count,nodes,out cycle);
      Log("thread="+t.Id+" after-wct ok="+ok+" error="+(ok?0:Marshal.GetLastWin32Error())+" count="+count+" cycle="+cycle);
      if(ok)for(int i=0;i<Math.Min(count,16);i++){
       Log(Describe(nodes[i],pid));
      }
      }finally{CloseHandle(pinned);}
     }
    }finally{CloseThreadWaitChainSession(s);}
    if(round<3 && p.WaitForExit(5000)){Log("target-exited-between-rounds");break;}
    }
   }
   Log("collector-complete");return 0;
  }catch{if(output!=null)Log("collector-failed-or-unsupported");return 3;}
 }
}
