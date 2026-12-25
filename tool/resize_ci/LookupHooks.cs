using System;using System.IO;using System.Diagnostics;using System.Reflection;using System.Linq.Expressions;
public static class LookupHooks {
 static string path;static int count;
 public static void Record(object e,bool before){
  if(++count>128)return;
  var p=e.GetType().GetProperty("CommandName");string name=p==null?"unavailable":Convert.ToString(p.GetValue(e,null));
  if(name.StartsWith("OwnedMissing_")||name.StartsWith("Microsoft.PowerShell.Utility\\OwnedMissing_"))name="owned-missing-name";
  // Only fixed built-in dependency operations; never emit arbitrary lookup names.
  if(name!="owned-missing-name"&&Array.IndexOf(new[]{"Get-Command","Add-Type","Microsoft.PowerShell.Core\\Get-Command","Import-Module","Microsoft.PowerShell.Core\\Import-Module","Get-Module","Microsoft.PowerShell.Core\\Get-Module","Join-Path","ConvertTo-Json","Get-ChildItem","Test-Path","Get-Item","Get-Content","Get-Command","Microsoft.PowerShell.Utility\\Add-Type","Microsoft.PowerShell.Management\\Join-Path","Microsoft.PowerShell.Utility\\ConvertTo-Json"},name)<0)name="redacted-command";
  var resolved=e.GetType().GetProperty("Command");string outcome=before?"entry":(resolved==null?"unavailable":(resolved.GetValue(e,null)==null?"none":"present"));
  var line=(before?"pre":"post")+" command="+name+" result="+outcome+" qpc="+Stopwatch.GetTimestamp()+" qpf="+Stopwatch.Frequency+" thread="+System.Threading.Thread.CurrentThread.ManagedThreadId+"\n";
  using(var f=new FileStream(path,FileMode.Append,FileAccess.Write,FileShare.ReadWrite,4096,FileOptions.WriteThrough))using(var w=new StreamWriter(f)){w.Write(line);w.Flush();f.Flush(true);}
 }
 public static void Install(object invoker,string output){
  path=output;
  foreach(string name in new[]{"PreCommandLookupAction","PostCommandLookupAction"}){
   var prop=invoker.GetType().GetProperty(name);
   if(prop==null||!prop.CanWrite||prop.GetValue(invoker,null)!=null)throw new Exception("unsupported-hook");
  }
  foreach(string name in new[]{"PreCommandLookupAction","PostCommandLookupAction"}){
   var prop=invoker.GetType().GetProperty(name);var signature=prop.PropertyType.GetMethod("Invoke").GetParameters();var args=new ParameterExpression[signature.Length];for(int i=0;i<args.Length;i++)args[i]=Expression.Parameter(signature[i].ParameterType,"p"+i);var arg=args[args.Length-1];
   var call=Expression.Call(typeof(LookupHooks).GetMethod("Record"),Expression.Convert(arg,typeof(object)),Expression.Constant(name.StartsWith("Pre")));
   prop.SetValue(invoker,Expression.Lambda(prop.PropertyType,call,args).Compile(),null);
  }
 }
}
