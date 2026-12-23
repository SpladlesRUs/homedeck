"""Verify sealed bytes and controlled checkouts; never rewrite received input."""
import argparse, hashlib, json, os, subprocess, tempfile
from pathlib import Path
BASE='b5cb68d3124f1d43adb905c1d1e5e4cb156ed80b'
SEALED={'tool/resize_ci/resize-diagnostics.patch':'16bdfe391629463f48fb66b2d9e1f5a3c6e0bfd0cb2a245eb6edcf69ede720fe','tool/resize_ci/resize-synthetic.cs':'0dae3f2a532380d8de45d7d7232d1ed21707253362539177792ac6066cdfaffb'}
def git(repo,*args,input=None):
 return subprocess.run(['git',*args],cwd=repo,input=input,check=True,stdout=subprocess.PIPE,stderr=subprocess.PIPE).stdout

def digest(data):return hashlib.sha256(data).hexdigest()
def describe(data):return {'sha256':digest(data),'bytes':len(data),'crlf':data.count(b'\r\n'),'lf':data.count(b'\n'),'bare_cr':data.count(b'\r')-data.count(b'\r\n'),'utf8_bom':data.startswith(b'\xef\xbb\xbf')}
def accepted(path,data):return digest(data)==SEALED[path]
def checkout(blobs,attrs,autocrlf,eol):
 with tempfile.TemporaryDirectory(prefix='sealed-checkout-') as temp:
  repo=Path(temp);git(repo,'init','--quiet');git(repo,'config','core.autocrlf',autocrlf);git(repo,'config','core.eol',eol)
  for name,data in {'.gitattributes':attrs,**blobs}.items():
   oid=git(repo,'hash-object','-w','--stdin',input=data).decode().strip()
   git(repo,'update-index','--add','--cacheinfo',f'100644,{oid},{name}')
  git(repo,'checkout-index','--all','--force')
  return {name:(repo/name).read_bytes() for name in blobs}

def main():
 parser=argparse.ArgumentParser();parser.add_argument('--output',required=True);args=parser.parse_args()
 repo=Path(__file__).resolve().parents[2];out=Path(args.output);out.parent.mkdir(parents=True,exist_ok=True)
 receipt={'schema':1,'status':'started','platform':os.name,'git_version':git(repo,'--version').decode().strip(),'sealed':{},'controlled':[],'input_rewritten':False}
 try:
  # Persist independent worktree/blob observations before any hash rejection.
  for name,expected in SEALED.items():
   raw=(repo/name).read_bytes();blob=git(repo,'show',f'HEAD:{name}')
   receipt['sealed'][name]={'expected':expected,'worktree':describe(raw),'head_blob':describe(blob),'head_oid':git(repo,'rev-parse',f'HEAD:{name}').decode().strip()}
  if any(not accepted(name,(repo/name).read_bytes()) or not accepted(name,git(repo,'show',f'HEAD:{name}')) for name in SEALED):
   raise RuntimeError('Sealed worktree or HEAD blob mismatch; no normalization permitted')
  try:git(repo,'cat-file','-e',BASE+'^{commit}')
  except subprocess.CalledProcessError:git(repo,'fetch','--no-tags','--depth=1','origin',BASE)
  receipt['effective_attributes']=git(repo,'check-attr','text','eol','--',*SEALED).decode().splitlines()
  oldattrs=git(repo,'show',BASE+':.gitattributes');attrs=(repo/'.gitattributes').read_bytes()
  receipt['attribute_bytes']={'original':describe(oldattrs),'current_worktree':describe(attrs)}
  blobs={name:git(repo,'show',BASE+':'+name) for name in SEALED}
  for name,data in blobs.items():
   receipt['sealed'][name]['original_blob']=describe(data)
   receipt['sealed'][name]['original_oid']=git(repo,'rev-parse',BASE+':'+name).decode().strip()
   if not accepted(name,data):raise RuntimeError('Original independent Git blob differs from reviewed bytes')
  fixtures=git(repo,'ls-tree','-r','--name-only',BASE,'test/fixtures').decode().splitlines()
  fixture=next(name for name in fixtures if name.endswith('.vdf'))
  blobs[fixture]=git(repo,'show',BASE+':'+fixture)
  receipt['fixture_control']={'path':fixture,'blob':describe(blobs[fixture])}
  for policy,attr in [('original',oldattrs),('sealed',attrs)]:
   for auto,eol in [(a,e) for a in ['false','true','input'] for e in ['lf','crlf']]:
    result=checkout(blobs,attr,auto,eol)
    receipt['controlled'].append({'attributes':policy,'autocrlf':auto,'eol':eol,'files':{name:describe(data) for name,data in result.items()}})
    if result[fixture]!=blobs[fixture]:raise RuntimeError('Existing independently sealed fixture changed')
    for name in SEALED:
     original=blobs[name]
     if b'\r' in original:raise RuntimeError('LF-only model precondition not satisfied')
     # This is an explicit test oracle, never a repair or acceptance transform.
     predicted=original.replace(b'\n',b'\r\n') if policy=='original' and auto=='true' else original
     if result[name]!=predicted:raise RuntimeError('Checkout differs from the narrow tested line-ending model')
     if policy=='sealed' and not accepted(name,result[name]):raise RuntimeError('Sealed checkout did not preserve exact reviewed bytes')
  for name,data in list(blobs.items()):
   if name in SEALED:
    for mutation in [data+b'\0',b'\xef\xbb\xbf'+data,data.replace(b'\n',b'\r\n')]:
     if accepted(name,mutation):raise RuntimeError('Tamper or altered-line-ending input unexpectedly accepted')
  receipt['tamper_controls']='append-byte, BOM, CRLF all rejected for both inputs'
  receipt['status']='passed'
 except Exception as error:
  receipt['status']='failed';receipt['error_type']=type(error).__name__
  receipt['error']=str(error) if isinstance(error,RuntimeError) else 'Verification operation failed; see failing operation'
  raise
 finally:out.write_text(json.dumps(receipt,indent=2)+'\n')
if __name__=='__main__':main()
