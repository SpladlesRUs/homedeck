"""PE/CLR metadata only: no loader, IL body decoding or assembly execution."""
from pathlib import Path
import struct,sys,hashlib,uuid,xml.etree.ElementTree as X
p=Path(sys.argv[1]);out=Path(sys.argv[2]);b=p.read_bytes()
u16=lambda o:struct.unpack_from('<H',b,o)[0]
u32=lambda o:struct.unpack_from('<I',b,o)[0]
pe=u32(0x3c)
if b[pe:pe+4]!=b'PE\0\0':raise ValueError('PE signature')
opt=pe+24;magic=u16(opt);dd=opt+(96 if magic==0x10b else 112 if magic==0x20b else -1000000)
sections=[]
for n in range(u16(pe+6)):
 o=opt+u16(pe+20)+n*40;sections.append((u32(o+12),max(u32(o+8),u32(o+16)),u32(o+20)))
def offset(rva):
 for va,size,raw in sections:
  if va<=rva<va+size:return raw+rva-va
 raise ValueError('RVA outside sections')
cli=offset(u32(dd+14*8));md=offset(u32(cli+8))
if b[md:md+4]!=b'BSJB':raise ValueError('CLR metadata signature')
cursor=(md+16+u32(md+12)+3)&~3;streamcount=u16(cursor+2);cursor+=4;streams={}
for n in range(streamcount):
 rel,size=u32(cursor),u32(cursor+4);end=b.index(0,cursor+8);name=b[cursor+8:end].decode('ascii');streams[name]=(md+rel,size);cursor=(end+4)&~3
tables=streams.get('#~',streams.get('#-'))[0];heap=b[tables+6];valid=struct.unpack_from('<Q',b,tables+8)[0];cursor=tables+24;counts={}
for n in range(64):
 if valid&(1<<n):counts[n]=u32(cursor);cursor+=4
codes={'ResolutionScope':(2,[0,26,35,1]),'TypeDefOrRef':(2,[2,1,27]),'MemberRefParent':(3,[2,1,26,6,27]),'HasConstant':(2,[4,8,23]),'HasCustomAttribute':(5,[6,4,1,2,8,9,10,0,14,23,20,17,26,27,32,35,38,39,40,42,44,43]),'CustomAttributeType':(3,[6,10]),'HasFieldMarshal':(1,[4,8]),'HasDeclSecurity':(2,[2,6,32]),'HasSemantics':(1,[20,23]),'MethodDefOrRef':(1,[6,10]),'MemberForwarded':(1,[4,6]),'Implementation':(2,[38,35,39]),'TypeOrMethodDef':(1,[2,6])}
# ECMA metadata table field widths only; no method bodies are read.
S={0:[2,'s','g','g','g'],1:['ResolutionScope','s','s'],2:[4,'s','s','TypeDefOrRef',('t',4),('t',6)],3:[('t',4)],4:[2,'s','b'],5:[('t',6)],6:[4,2,2,'s','b',('t',8)],7:[('t',8)],8:[2,2,'s'],9:[('t',2),'TypeDefOrRef'],10:['MemberRefParent','s','b'],11:[2,'HasConstant','b'],12:['HasCustomAttribute','CustomAttributeType','b'],13:['HasFieldMarshal','b'],14:[2,'HasDeclSecurity','b'],15:[2,4,('t',2)],16:[4,('t',4)],17:['b'],18:[('t',2),('t',20)],19:[('t',20)],20:[2,'s','TypeDefOrRef'],21:[('t',2),('t',23)],22:[('t',23)],23:[2,'s','b'],24:[2,('t',6),'HasSemantics'],25:[('t',2),'MethodDefOrRef','MethodDefOrRef'],26:['s'],27:['b'],28:[2,'MemberForwarded','s',('t',26)],29:[4,('t',4)],30:[4,4],31:[4],32:[4,2,2,2,2,4,'b','s','s'],33:[4],34:[4,4,4],35:[2,2,2,2,4,'b','s','s','b'],36:[4,('t',35)],37:[4,4,4,('t',35)],38:[4,'s','b'],39:[4,4,'s','s','Implementation'],40:[4,4,'s','Implementation'],41:[('t',2),('t',2)],42:[2,2,'TypeOrMethodDef','s'],43:['MethodDefOrRef','b'],44:[('t',42),'TypeDefOrRef']}
def width(x):
 if isinstance(x,int):return x
 if isinstance(x,tuple):return 4 if counts.get(x[1],0)>=65536 else 2
 if x in ['s','g','b']:return 4 if heap&{'s':1,'g':2,'b':4}[x] else 2
 bits,refs=codes[x];return 4 if max([counts.get(n,0) for n in refs])>=1<<(16-bits) else 2
starts={}
for n in range(45):
 if n in counts:
  starts[n]=cursor;cursor+=sum(width(x) for x in S[n])*counts[n]
def row(n,index):
 o=starts[n]+(index-1)*sum(width(x) for x in S[n]);values=[]
 for x in S[n]:
  size=width(x);values.append(int.from_bytes(b[o:o+size],'little'));o+=size
 return values
def string(i):
 if not i:return ''
 o=streams['#Strings'][0]+i;end=b.index(0,o);return b[o:end].decode('utf-8')
def blob(i):
 if not i:return b''
 o=streams['#Blob'][0]+i;v=b[o]
 if v&0x80==0:length=v;o+=1
 elif v&0xc0==0x80:length=((v&0x3f)<<8)|b[o+1];o+=2
 else:length=((v&0x1f)<<24)|(b[o+1]<<16)|(b[o+2]<<8)|b[o+3];o+=4
 return b[o:o+length]
def identity(v,assembly=False):
 if assembly:versions=v[1:5];flags,key,name,culture=v[5],blob(v[6]),string(v[7]),string(v[8])
 else:versions=v[:4];flags,key,name,culture=v[4],blob(v[5]),string(v[6]),string(v[7])
 token=hashlib.sha1(key).digest()[-8:][::-1].hex() if key and flags&1 else key.hex()
 return {'name':name,'version':'.'.join(map(str,versions)),'culture':culture or 'neutral','publicKeyToken':token or 'null','flags':str(flags)}
root=X.Element('Metadata',{'scope':'PE_CLR_METADATA_ONLY_NO_IL_OR_LOADER','path':str(p),'bytes':str(len(b)),'sha256':hashlib.sha256(b).hexdigest()})
module=row(0,1);gi=module[2];mvid=uuid.UUID(bytes_le=b[streams['#GUID'][0]+(gi-1)*16:streams['#GUID'][0]+gi*16]) if gi else None
root.set('mvid',str(mvid));X.SubElement(root,'Assembly',identity(row(32,1),True))
refs={}
for i in range(1,counts.get(35,0)+1):refs[i]=identity(row(35,i));X.SubElement(root,'AssemblyRef',dict(refs[i],rid=str(i)))
def assembly_scope(rid,seen=None):
 seen=set() if seen is None else seen
 if rid in seen:raise ValueError('Cyclic TypeRef scope')
 seen.add(rid);scope=row(1,rid)[0];tag=scope&3;idx=scope>>2
 if tag==2:return idx
 if tag==3:return assembly_scope(idx,seen)
 return None
for i in range(1,counts.get(1,0)+1):
 v=row(1,i);name,ns=string(v[1]),string(v[2]);ref=assembly_scope(i)
 # Selection derives from actual metadata namespace/type references, never
 # presumed assembly filenames. General Framework references are recorded,
 # not recursively copied as a Windows image.
 json_ns=any('json' in part.lower() for part in ns.split('.'))
 serializer=name=='JavaScriptSerializer' and ns.endswith('.Script.Serialization')
 if json_ns or serializer:
  X.SubElement(root,'SerializerTypeRef',{'rid':str(i),'namespace':ns,'name':name,'assemblyRef':str(ref or ''),'selection':'actual_JSON_namespace_or_JavaScriptSerializer_TypeRef'})
for i in range(1,counts.get(2,0)+1):
 v=row(2,i);name,ns=string(v[1]),string(v[2])
 if 'json' in (ns+'.'+name).lower():X.SubElement(root,'JsonNamedTypeDef',{'rid':str(i),'namespace':ns,'name':name})
X.ElementTree(root).write(out,encoding='utf-8',xml_declaration=True)
