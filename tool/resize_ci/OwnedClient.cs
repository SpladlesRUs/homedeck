using System;using System.Text;using System.Diagnostics;using System.Runtime.InteropServices;using System.Threading;
public sealed class OwnedClient : IDisposable {
 [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]struct SI{public uint cb;public string reserved,desktop,title;public uint x,y,xs,ys,xc,yc,fill,flags;public ushort show,reserved2;public IntPtr reservedPtr,input,output,error;}
 [StructLayout(LayoutKind.Sequential)]struct PI{public IntPtr process,thread;public uint pid,tid;}
 [StructLayout(LayoutKind.Sequential)]struct Basic{public long processTime,jobTime;public uint flags;public UIntPtr min,max;public uint active;public UIntPtr affinity;public uint priority,scheduling;}
 [StructLayout(LayoutKind.Sequential)]struct IO{public ulong a,b,c,d,e,f;}
 [StructLayout(LayoutKind.Sequential)]struct Extended{public Basic basic;public IO io;public UIntPtr processMemory,jobMemory,peakProcess,peakJob;}
 [StructLayout(LayoutKind.Sequential)]struct Accounting{public long a,b,c,d;public uint faults,total,active,terminated;}
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]static extern IntPtr CreateJobObject(IntPtr attrs,string name);
 [DllImport("kernel32.dll",SetLastError=true)]static extern bool SetInformationJobObject(IntPtr job,int type,ref Extended value,uint length);
 [DllImport("kernel32.dll",CharSet=CharSet.Unicode,SetLastError=true)]static extern bool CreateProcess(string app,StringBuilder command,IntPtr pa,IntPtr ta,bool inherit,uint flags,IntPtr environment,string cwd,ref SI si,out PI pi);
 [DllImport("kernel32.dll",SetLastError=true)]static extern bool AssignProcessToJobObject(IntPtr job,IntPtr process);
 [DllImport("kernel32.dll")]static extern uint ResumeThread(IntPtr thread);
 [DllImport("kernel32.dll")]static extern bool TerminateProcess(IntPtr process,uint code);
 [DllImport("kernel32.dll")]static extern bool TerminateJobObject(IntPtr job,uint code);
 [DllImport("kernel32.dll")]static extern uint WaitForSingleObject(IntPtr process,uint ms);
 [DllImport("kernel32.dll")]static extern bool GetExitCodeProcess(IntPtr process,out uint code);
 [DllImport("kernel32.dll")]static extern bool QueryInformationJobObject(IntPtr job,int type,out Accounting data,uint length,IntPtr returned);
 [DllImport("kernel32.dll")]static extern bool CloseHandle(IntPtr handle);
 IntPtr job,process;public uint Pid{get;private set;}
 public static OwnedClient Start(string exe,string args,string environment){
  var owner=new OwnedClient();PI pi=new PI();IntPtr env=IntPtr.Zero;
  try{
   owner.job=CreateJobObject(IntPtr.Zero,null);if(owner.job==IntPtr.Zero)throw new InvalidOperationException("job-create");
   var limits=new Extended();limits.basic.flags=0x2000;
   if(!SetInformationJobObject(owner.job,9,ref limits,(uint)Marshal.SizeOf(typeof(Extended))))throw new InvalidOperationException("job-limit");
   env=Marshal.StringToHGlobalUni(environment);var si=new SI{cb=(uint)Marshal.SizeOf(typeof(SI))};
   if(!CreateProcess(exe,new StringBuilder("\""+exe+"\" "+args),IntPtr.Zero,IntPtr.Zero,false,0x08000404,env,null,ref si,out pi))throw new InvalidOperationException("client-create");
   owner.process=pi.process;owner.Pid=pi.pid;
   if(!AssignProcessToJobObject(owner.job,pi.process))throw new InvalidOperationException("job-assign");
   if(ResumeThread(pi.thread)==0xffffffff)throw new InvalidOperationException("client-resume");
   return owner;
  }catch{if(pi.process!=IntPtr.Zero)TerminateProcess(pi.process,3);owner.Dispose();throw;}
  finally{if(pi.thread!=IntPtr.Zero)CloseHandle(pi.thread);if(env!=IntPtr.Zero)Marshal.FreeHGlobal(env);}
 }
 public bool Wait(int ms){if(ms<0||ms>90000)throw new ArgumentOutOfRangeException();var result=WaitForSingleObject(process,(uint)ms);if(result==0)return true;if(result==258)return false;throw new InvalidOperationException("client-wait");}
 public int ExitCode{get{uint code;if(!GetExitCodeProcess(process,out code)||code==259)throw new InvalidOperationException("client-live");return (int)code;}}
 public bool NaturalExitObserved{get;private set;}
 public int ObservedExitCode{get;private set;}
 public bool FinishAndDrain(int ms){return Drain(ms,true);}
 public bool StopAndDrain(int ms){return Drain(ms,false);}
 bool Drain(int ms,bool finish){
  if(ms<1||ms>5000)throw new ArgumentOutOfRangeException("ms");
  if(job==IntPtr.Zero)return false;
  var clock=Stopwatch.StartNew();
  if(finish && WaitForSingleObject(process,(uint)(ms/2))==0){
   uint code;if(GetExitCodeProcess(process,out code)){NaturalExitObserved=true;ObservedExitCode=(int)code;}
  }
  if(!TerminateJobObject(job,3))return false;
  do{Accounting state;if(!QueryInformationJobObject(job,1,out state,(uint)Marshal.SizeOf(typeof(Accounting)),IntPtr.Zero))return false;if(state.active==0)return true;Thread.Sleep(20);}while(clock.ElapsedMilliseconds<ms);return false;
 }
 public void Dispose(){if(job!=IntPtr.Zero){CloseHandle(job);job=IntPtr.Zero;}if(process!=IntPtr.Zero){CloseHandle(process);process=IntPtr.Zero;}}
}
