"""Actual verifier subprocess controls; PE inputs are read, never executed.
Derived malformed copies/metadata are SYNTHETIC NEGATIVE INPUTS, not build proofs.
"""
from pathlib import Path
import ast,json,hashlib,subprocess,sys,os,tempfile,shutil,struct
import argparse
parser=argparse.ArgumentParser();parser.add_argument('--packet',type=Path,required=True);parser.add_argument('--old-compile',type=Path,required=True);parser.add_argument('--output',type=Path,required=True);parser.add_argument('--scratch',type=Path,required=True);binding=parser.parse_args()
r=binding.packet.resolve();out=binding.output.resolve()/'verifier';out.mkdir();verifier=r/'Verify-PeManifests.py';kit=r/'host-kit';old=binding.old_compile.resolve()
expected={'actual-old-proof':'Compile proof source/status differs','synthetic-source-status':'Compile proof source/status differs','synthetic-flag-zero':'Missing/malformed/true compile scope flag','synthetic-flag-array':'Missing/malformed/true compile scope flag','synthetic-duplicate-output':'Output paths missing/duplicate/unexpected','synthetic-output-hash':'Compiled output digest differs','synthetic-managed-source':'Managed source digest differs','old-pe-guid-missing':'Embedded manifest policy failed','bad-dos':'DOS signature differs','bad-pe-signature':'AMD64 PE required','bad-optional-magic':'PE32+ optional header required','bad-resource-directory':'Unmapped/unbacked resource RVA','resource-cycle':'Resource cycle/depth invalid','truncated-resource':'Resource-relative bounds invalid','bad-manifest-xml':'Malformed manifest XML'}
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
pin=sha(kit/'MANIFEST.json');base=json.loads((old/'COMPILE-PROOF.json').read_text(encoding='utf-8-sig'))
if any(isinstance(node,ast.Assert) for node in ast.walk(ast.parse(verifier.read_text()))):raise RuntimeError('Assert-dependent acceptance remains')
rows=[]
modes=[('normal',[],None),('optimized',['-O'],None),('double-optimized',['-OO'],None),('environment-optimized',[],'1')]
with tempfile.TemporaryDirectory(prefix='SYNTHETIC-m60-verifier-negative-',dir=str(binding.scratch.resolve())) as tmp:
 root=Path(tmp)
 for scenario in ['actual-old-proof','synthetic-source-status','synthetic-flag-zero','synthetic-flag-array','synthetic-duplicate-output','synthetic-output-hash','synthetic-managed-source','old-pe-guid-missing','bad-dos','bad-pe-signature','bad-optional-magic','bad-resource-directory','resource-cycle','truncated-resource','bad-manifest-xml']:
  build=root/scenario;build.mkdir();proof=json.loads(json.dumps(base))
  for item in base['files']:
   dst=build/item['path'];dst.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(old/item['path'],dst)
  if scenario!='actual-old-proof':proof['packetManifestSha256']=pin
  if scenario=='synthetic-source-status':proof['status']=[]
  if scenario=='synthetic-flag-zero':proof['hostStarted']=0
  if scenario=='synthetic-flag-array':proof['hostStarted']=[False]
  if scenario=='synthetic-duplicate-output':proof['files'][-1]=proof['files'][-2]
  if scenario=='synthetic-output-hash':proof['files'][0]['sha256']='0'*64
  if scenario=='synthetic-managed-source':proof['files'][0]['sourceSha256']='0'*64
  if scenario in ['bad-dos','bad-pe-signature','bad-optional-magic','bad-resource-directory','resource-cycle','truncated-resource','bad-manifest-xml']:
   item=next(x for x in proof['files'] if x['path']=='build/Release/m60_main_exact.exe');file=build/item['path'];data=bytearray(file.read_bytes())
   u32=lambda pos:struct.unpack_from('<I',data,pos)[0]
   u16=lambda pos:struct.unpack_from('<H',data,pos)[0]
   pe=u32(0x3c);opt=pe+24;table=opt+u16(pe+20)
   def offset(rva):
    for i in range(u16(pe+6)):
     q=table+i*40;va=u32(q+12);size=u32(q+16)
     if va<=rva<va+size:return u32(q+20)+rva-va
    raise RuntimeError('Fixture RVA missing')
   resource=offset(u32(opt+128))
   if scenario=='bad-dos':data[0:2]=b'NO'
   if scenario=='bad-pe-signature':data[pe:pe+4]=b'NOPE'
   if scenario=='bad-optional-magic':struct.pack_into('<H',data,opt,0x10b)
   if scenario=='bad-resource-directory':struct.pack_into('<I',data,opt+128,0xfffffff0)
   if scenario=='resource-cycle':struct.pack_into('<I',data,resource+20,0x80000000)
   if scenario=='truncated-resource':struct.pack_into('<I',data,opt+132,16)
   if scenario=='bad-manifest-xml':
    start=data.index(b'<?xml');data[start]=ord('!')
   file.write_bytes(data);item['sha256']=sha(file)
  (build/'COMPILE-PROOF.json').write_text(json.dumps(proof))
  for mode,args,optimize in modes:
   label=scenario+'-'+mode;output=root/(label+'.json');env=dict(os.environ);env.pop('PYTHONOPTIMIZE',None)
   if optimize is not None:env['PYTHONOPTIMIZE']=optimize
   command=[sys.executable,'-B',*args,str(verifier),'--kit',str(kit),'--compile-root',str(build),'--expected-source-manifest',pin,'--output',str(output)]
   result=subprocess.run(command,capture_output=True,timeout=10,env=env)
   (out/(label+'.stdout')).write_bytes(result.stdout);(out/(label+'.stderr')).write_bytes(result.stderr)
   if result.returncode==0 or output.exists() or b'VALIDATION_ERROR:' not in result.stderr:raise RuntimeError('Verifier failed-open/missing explicit refusal: '+label)
   
   if expected[scenario].encode() not in result.stderr or b'Symlink boundary refused' in result.stderr or b'Reparse boundary refused' in result.stderr:raise RuntimeError('Unrelated early refusal cannot cover intended check: '+label)
   rows.append({'expectedReason':expected[scenario],'case':scenario,'mode':mode,'exit':result.returncode,'verificationRecordExists':output.exists(),'stderrSha256':hashlib.sha256(result.stderr).hexdigest(),'passed':True,'inputKind':'GENUINE_OLD_PROOF' if scenario=='actual-old-proof' else 'SYNTHETIC_NEGATIVE_METADATA_OR_MALFORMED_PE_NEVER_EXECUTED'})
 # Check policy positive and malformed XML through the real parser under each mode.
 for mode,args,optimize in modes:
  env=dict(os.environ);env.pop('PYTHONOPTIMIZE',None)
  if optimize is not None:env['PYTHONOPTIMIZE']=optimize
  script="import runpy;v=runpy.run_path("+repr(str(verifier))+");p=v['policy'](open("+repr(str(kit/'src/OwnedHost.manifest'))+",'rb').read());v['require'](p['requiredGuidExactlyOnce'] and p['asInvokerUiAccessFalse'],'source policy');print('SOURCE_XML_POLICY_ONLY_NOT_A_NEW_PE_PROOF')"
  result=subprocess.run([sys.executable,'-B',*args,'-c',script],capture_output=True,timeout=10,env=env)
  if result.returncode!=0:raise RuntimeError('Actual source-XML policy positive failed')
  rows.append({'case':'new-source-xml-policy-only','mode':mode,'exit':0,'passed':True,'newPeProof':False})
(binding.output.resolve()/'VERIFIER-CONTROLS.json').write_text(json.dumps({'scope':'ACTUAL_VERIFIER_NORMAL_OPTIMIZED_AND_ENVIRONMENT_STATIC_NEGATIVE_CONTROLS','cases':rows,'assertNodesInVerifier':0,'nativeOrHostExecuted':False,'genuineNewCompileOrVerificationProofCreated':False},indent=2)+'\n')
print(json.dumps({'controls':len(rows),'normalAndOptimizedOldProofRejected':True,'nativeOrHostExecuted':False}))
