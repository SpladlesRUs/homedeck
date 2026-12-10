using System;using System.IO;using System.Text;using System.Diagnostics;using System.Security.Cryptography;using System.Threading.Tasks;
namespace PairTransport {
 public sealed class ExitObservation {public bool WaitReturned,Joined,ExitCaptured;public int? Exit;public string WaitError,ExitError;}
 public sealed class StreamCapture {public string Path,Error;public long Bytes;public bool Eof,Closed;}
 public sealed class ValidationCaptureResult {
  public bool StartAttempted,Started,DisposeAttempted,Disposed;public string StartError,DisposeError,Image,ImageSha256,Entry,EntrySha256;public long Before,After;public int? Pid;
  public ExitObservation Exit=new ExitObservation();public StreamCapture Stdout=new StreamCapture(),Stderr=new StreamCapture();
 }
 public static class ValidationCapture {
  static string Hash(string path){using(var f=File.OpenRead(path))using(var h=SHA256.Create())return BitConverter.ToString(h.ComputeHash(f)).Replace("-","").ToLowerInvariant();}
  public static string Quote(string value){if(value==null||value.IndexOf('\0')>=0||value.IndexOf('\r')>=0||value.IndexOf('\n')>=0)throw new ArgumentException("Scalar literal command argument");var b=new StringBuilder("\"");int slash=0;foreach(char c in value){if(c=='\\'){slash++;continue;}if(c=='\"'){b.Append('\\',slash*2+1);b.Append(c);slash=0;continue;}b.Append('\\',slash);slash=0;b.Append(c);}b.Append('\\',slash*2);return b.Append('"').ToString();}
  // Shared actual observation path. Managed controls inject delegates here only;
  // the production Run below binds them to its one original Process instance.
  public static ExitObservation ObserveExit(Func<bool> wait,Func<int> getter){var r=new ExitObservation();try{r.Joined=wait();r.WaitReturned=true;}catch(Exception x){r.WaitError=x.ToString();}if(r.WaitReturned&&r.Joined)try{r.Exit=getter();r.ExitCaptured=true;}catch(Exception x){r.ExitError=x.ToString();}return r;}
  static void Drain(Stream input,StreamCapture e){try{using(var output=new FileStream(e.Path,FileMode.CreateNew,FileAccess.Write,FileShare.Read)){byte[] b=new byte[65536];int n;while((n=input.Read(b,0,b.Length))>0){output.Write(b,0,n);e.Bytes+=n;}e.Eof=true;output.Flush(true);}e.Closed=true;}catch(Exception x){e.Error=x.ToString();}finally{try{input.Dispose();}catch(Exception x){e.Error=(e.Error??"")+x.ToString();}}}
  public static ValidationCaptureResult Run(string image,string expectedImageHash,string entry,string expectedEntryHash,string[] arguments,string stdout,string stderr){
   var r=new ValidationCaptureResult{Image=image,Entry=entry,Before=Stopwatch.GetTimestamp()};r.Stdout.Path=stdout;r.Stderr.Path=stderr;Process process=null;Task a=null,b=null;
   try{
    if(image==null||entry==null||arguments==null||String.IsNullOrEmpty(stdout)||String.IsNullOrEmpty(stderr)||String.Equals(stdout,stderr,StringComparison.OrdinalIgnoreCase))throw new InvalidDataException("Exact separate validation-host input/streams required");
    r.ImageSha256=Hash(image);r.EntrySha256=Hash(entry);if(r.ImageSha256!=expectedImageHash||r.EntrySha256!=expectedEntryHash)throw new InvalidDataException("Original interpreter/entry hash differs");
    if(!String.Equals(Path.GetFileName(image),"powershell.exe",StringComparison.OrdinalIgnoreCase))throw new InvalidDataException("Validation interpreter only");
    if(!String.Equals(Path.GetFileName(entry),"Capture-HostEntry.ps1",StringComparison.Ordinal))throw new InvalidDataException("Exact no-target entry kind required");
    var text=new StringBuilder();foreach(string s in new[]{"-NoLogo","-NoProfile","-NonInteractive","-STA","-File",entry}){if(text.Length>0)text.Append(' ');text.Append(Quote(s));}foreach(string s in arguments){text.Append(' ');text.Append(Quote(s));}
    process=new Process{StartInfo=new ProcessStartInfo(image,text.ToString()){UseShellExecute=false,RedirectStandardOutput=true,RedirectStandardError=true}};
    r.StartAttempted=true;r.Started=process.Start();if(!r.Started)throw new InvalidOperationException("Validation interpreter Start returned false");r.Pid=process.Id;
    a=Task.Run(()=>Drain(process.StandardOutput.BaseStream,r.Stdout));b=Task.Run(()=>Drain(process.StandardError.BaseStream,r.Stderr));
    r.Exit=ObserveExit(()=>process.WaitForExit(600000),()=>process.ExitCode);
    if(r.Exit.Joined){if(!Task.WaitAll(new[]{a,b},10000)){if(r.Stdout.Error==null)r.Stdout.Error="Raw drain join not observed";if(r.Stderr.Error==null)r.Stderr.Error="Raw drain join not observed";}}
   }catch(Exception x){r.StartError=x.ToString();}
   finally{if(process!=null){r.DisposeAttempted=true;try{process.Dispose();r.Disposed=true;}catch(Exception x){r.DisposeError=x.ToString();}}r.After=Stopwatch.GetTimestamp();}
   return r;
  }
  public static bool Complete(ValidationCaptureResult r){return r!=null&&r.StartAttempted&&r.Started&&r.StartError==null&&r.Exit!=null&&r.Exit.WaitReturned&&r.Exit.Joined&&r.Exit.ExitCaptured&&r.Exit.Exit.HasValue&&r.Exit.WaitError==null&&r.Exit.ExitError==null&&r.Stdout!=null&&r.Stderr!=null&&r.Stdout.Eof&&r.Stderr.Eof&&r.Stdout.Closed&&r.Stderr.Closed&&r.Stdout.Error==null&&r.Stderr.Error==null&&r.DisposeAttempted&&r.Disposed&&r.DisposeError==null;}
 }
}
