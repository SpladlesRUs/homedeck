// Use-bound dependency identity recorder (item 492). C# 5 only: Framework64 csc v4.0.30319.
// Not wired into entry-probe.ps1. Intended for supplemental fresh-process cases only, so
// binding ordinals 1-51 and their 20s/5s budgets are untouched.
//
// Binding: the PostCommandLookupAction hands us the CommandInfo the engine resolved for
// execution. After the workload has run and validated, Write() records, for that exact
// object, the implementing type, its module manifest and its loaded assembly. Each file
// is opened read-only (FileShare.Read, held until Release) and its SHA-256 and metadata
// MVID are computed from the same bytes. The MVID read from the loaded assembly must equal
// the MVID parsed from those bytes, tying the code that ran to the bytes that were hashed.
// (The CLR only binds an NGEN image whose recorded MVID matches the IL assembly.)
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Linq.Expressions;
using System.Reflection;
using System.Security.Cryptography;
using System.Text;

public static class UseIdentity {
 static readonly List<object> commands=new List<object>();
 static readonly List<FileStream> pins=new List<FileStream>();
 static readonly string[] watched={"Add-Type","ConvertTo-Json","Join-Path","Get-Command","Import-Module",
  "Microsoft.PowerShell.Utility\\Add-Type","Microsoft.PowerShell.Utility\\ConvertTo-Json",
  "Microsoft.PowerShell.Management\\Join-Path","Microsoft.PowerShell.Core\\Get-Command","Microsoft.PowerShell.Core\\Import-Module"};

 public static void Install(object invoker){
  var prop=invoker.GetType().GetProperty("PostCommandLookupAction");
  if(prop==null||!prop.CanWrite||prop.GetValue(invoker,null)!=null)throw new Exception("unsupported-hook");
  var signature=prop.PropertyType.GetMethod("Invoke").GetParameters();
  var args=new ParameterExpression[signature.Length];
  for(int i=0;i<args.Length;i++)args[i]=Expression.Parameter(signature[i].ParameterType,"p"+i);
  var call=Expression.Call(typeof(UseIdentity).GetMethod("Observe"),Expression.Convert(args[args.Length-1],typeof(object)));
  prop.SetValue(invoker,Expression.Lambda(prop.PropertyType,call,args).Compile(),null);
 }

 public static void Observe(object lookupArgs){
  if(lookupArgs==null||commands.Count>=32)return;
  string name=Convert.ToString(Get(lookupArgs,"CommandName"));
  if(Array.IndexOf(watched,name)<0)return;
  object command=Get(lookupArgs,"Command");
  if(command!=null&&!commands.Contains(command))commands.Add(command);
 }

 public static int Write(string path,int pid,string nonce,string stage){
  var lines=new StringBuilder();int count=0;
  var seen=new HashSet<Assembly>();
  foreach(object command in commands){
   var sb=Begin("command",pid,nonce,stage);
   Field(sb,"name",Convert.ToString(Get(command,"Name")));
   Field(sb,"command_type",Convert.ToString(Get(command,"CommandType")));
   Type implementing=Get(command,"ImplementingType") as Type;
   Field(sb,"implementing_type",implementing==null?"":implementing.FullName);
   object module=Get(command,"Module");
   string modulePath=module==null?"":Convert.ToString(Get(module,"Path"));
   Field(sb,"module_name",module==null?"":Convert.ToString(Get(module,"Name")));
   Field(sb,"module_path",modulePath);
   if(modulePath.Length>0){byte[] m=ReadPinned(modulePath);Field(sb,"module_sha256",m==null?"unreadable":Sha(m));}
   if(implementing!=null){Describe(sb,implementing.Assembly);seen.Add(implementing.Assembly);}
   lines.Append(End(sb));count++;
  }
  foreach(Assembly a in AppDomain.CurrentDomain.GetAssemblies()){
   var sb=Begin("loaded-assembly",pid,nonce,stage);
   Describe(sb,a);
   Field(sb,"used_by_command",seen.Contains(a)?"true":"false");
   lines.Append(End(sb));count++;
  }
  var bytes=new UTF8Encoding(false).GetBytes(lines.ToString());
  using(var f=new FileStream(path,FileMode.Append,FileAccess.Write,FileShare.ReadWrite,4096,FileOptions.WriteThrough)){f.Write(bytes,0,bytes.Length);f.Flush(true);}
  return count;
 }

 public static void Release(){foreach(var p in pins)p.Dispose();pins.Clear();}

 static void Describe(StringBuilder sb,Assembly a){
  bool dynamic=a.IsDynamic;string location=dynamic?"":a.Location;
  byte[] token=a.GetName().GetPublicKeyToken();
  Field(sb,"full_name",a.FullName);
  Field(sb,"public_key_token",token==null?"":BitConverter.ToString(token).Replace("-","").ToLowerInvariant());
  Field(sb,"dynamic",dynamic?"true":"false");
  Field(sb,"gac",a.GlobalAssemblyCache?"true":"false");
  Field(sb,"location",location);
  Field(sb,"loaded_mvid",a.ManifestModule.ModuleVersionId.ToString());
  if(location.Length>0){
   byte[] data=ReadPinned(location);
   Field(sb,"file_sha256",data==null?"unreadable":Sha(data));
   string mvid;try{mvid=data==null?"unreadable":FileMvid(data);}catch(Exception){mvid="unparseable";}
   Field(sb,"file_mvid",mvid);
  }else if(!dynamic){
   // In-memory (e.g. Add-Type) assembly: name a bounded set of defined types.
   var names=new List<string>();
   try{foreach(Type t in a.GetTypes()){if(names.Count>=8)break;if(t.IsPublic)names.Add(t.FullName);}}catch(Exception){names.Add("unavailable");}
   Field(sb,"defined_types",string.Join(",",names.ToArray()));
  }
 }

 static byte[] ReadPinned(string path){
  try{
   var f=new FileStream(path,FileMode.Open,FileAccess.Read,FileShare.Read);
   pins.Add(f);
   var data=new byte[f.Length];int read=0;
   while(read<data.Length){int n=f.Read(data,read,data.Length-read);if(n<=0)return null;read+=n;}
   return data;
  }catch(Exception){return null;}
 }

 static string Sha(byte[] data){using(var h=SHA256.Create())return BitConverter.ToString(h.ComputeHash(data)).Replace("-","").ToLowerInvariant();}

 // ECMA-335 II.24: PE -> CLI header -> metadata root -> #~ Module row 1 -> #GUID heap.
 public static string FileMvid(byte[] d){
  if(U16(d,0)!=0x5A4D)throw new FormatException("not MZ");
  int pe=(int)U32(d,0x3C);if(U32(d,pe)!=0x00004550)throw new FormatException("not PE");
  int coff=pe+4;int sections=U16(d,coff+2);int optSize=U16(d,coff+16);int opt=coff+20;
  int magic=U16(d,opt);int dirs=magic==0x10B?opt+96:magic==0x20B?opt+112:-1;
  if(dirs<0)throw new FormatException("bad optional header");
  if(U32(d,dirs-4)<15)throw new FormatException("no CLI directory");
  uint cliRva=U32(d,dirs+14*8);if(cliRva==0)throw new FormatException("not managed");
  int table=opt+optSize;
  int cli=Offset(d,table,sections,cliRva);
  int md=Offset(d,table,sections,U32(d,cli+8));
  if(U32(d,md)!=0x424A5342)throw new FormatException("bad metadata signature");
  int p=md+16+(int)U32(d,md+12);int streams=U16(d,p+2);p+=4;
  int tilde=-1,guid=-1;uint guidSize=0;
  for(int i=0;i<streams;i++){
   uint off=U32(d,p),size=U32(d,p+4);p+=8;int start=p;
   while(B(d,p)!=0)p++;
   string name=Encoding.ASCII.GetString(d,start,p-start);
   p=(p+4)&~3;
   if(name=="#~"||name=="#-")tilde=md+(int)off;else if(name=="#GUID"){guid=md+(int)off;guidSize=size;}
  }
  if(tilde<0||guid<0)throw new FormatException("missing stream");
  int heaps=B(d,tilde+6);ulong valid=U32(d,tilde+8)|((ulong)U32(d,tilde+12)<<32);
  if((valid&1)==0)throw new FormatException("no Module table");
  int present=0;for(int i=0;i<64;i++)if(((valid>>i)&1)!=0)present++;
  int row=tilde+24+4*present+((heaps&0x40)!=0?4:0);
  int stringSize=(heaps&1)!=0?4:2;int guidIndexSize=(heaps&2)!=0?4:2;
  int at=row+2+stringSize;
  uint index=guidIndexSize==4?U32(d,at):(uint)U16(d,at);
  if(index==0||index*16>guidSize)throw new FormatException("bad MVID index");
  int g=guid+(int)(index-1)*16;Need(d,g,16);
  var raw=new byte[16];Array.Copy(d,g,raw,0,16);
  return new Guid(raw).ToString();
 }

 static int Offset(byte[] d,int table,int count,uint rva){
  for(int i=0;i<count;i++){
   int s=table+40*i;uint vsize=U32(d,s+8),va=U32(d,s+12),rawSize=U32(d,s+16),raw=U32(d,s+20);
   uint span=Math.Max(vsize,rawSize);
   if(rva>=va&&rva<va+span){uint o=raw+(rva-va);if(o>=d.Length)break;return (int)o;}
  }
  throw new FormatException("unmapped RVA");
 }
 static void Need(byte[] d,int at,int n){if(at<0||n<0||at+n>d.Length)throw new FormatException("truncated");}
 static int B(byte[] d,int at){Need(d,at,1);return d[at];}
 static int U16(byte[] d,int at){Need(d,at,2);return d[at]|(d[at+1]<<8);}
 static uint U32(byte[] d,int at){Need(d,at,4);return (uint)(d[at]|(d[at+1]<<8)|(d[at+2]<<16)|(d[at+3]<<24));}

 static object Get(object o,string name){
  if(o==null)return null;var p=o.GetType().GetProperty(name);
  try{return p==null?null:p.GetValue(o,null);}catch(Exception){return null;}
 }
 static StringBuilder Begin(string kind,int pid,string nonce,string stage){
  var sb=new StringBuilder("{");
  Field(sb,"kind",kind);
  sb.Append("\"pid\":").Append(pid).Append(',');
  Field(sb,"nonce",nonce);Field(sb,"stage",stage);
  sb.Append("\"qpc\":").Append(Stopwatch.GetTimestamp()).Append(',');
  sb.Append("\"qpf\":").Append(Stopwatch.Frequency).Append(',');
  return sb;
 }
 static string End(StringBuilder sb){if(sb[sb.Length-1]==',')sb.Length--;return sb.Append("}\n").ToString();}
 static void Field(StringBuilder sb,string name,string value){
  sb.Append('"').Append(name).Append("\":\"");
  foreach(char c in value??""){
   if(c=='"'||c=='\\')sb.Append('\\').Append(c);
   else if(c<0x20)sb.Append("\\u").Append(((int)c).ToString("x4"));
   else sb.Append(c);
  }
  sb.Append("\",");
 }
}
