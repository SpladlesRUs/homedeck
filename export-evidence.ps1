$ErrorActionPreference='Stop';$root=$PSScriptRoot;$output=Join-Path $root 'evidence';[void][IO.Directory]::CreateDirectory($output)
function Hash($p){return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Json($p,$v){ConvertTo-Json -InputObject $v -Depth 100|Set-Content -LiteralPath $p -Encoding UTF8}
$errors=[Collections.Generic.List[object]]::new();$reparse=[Collections.Generic.List[object]]::new();$unchanged=$false
try{
 $paths=Get-Content -LiteralPath (Join-Path $output 'PATHS.json') -Raw -Encoding UTF8|ConvertFrom-Json
 $source=$paths.source;$validation=$paths.validation
 try{
  if((Hash (Join-Path $source 'MANIFEST.json')) -cne 'e5798fc01aa5d3393db9b9e32e91fdf07c70d00ec75d79bfa16642a34ec04818'){throw 'Source manifest changed'}
  $manifest=Get-Content -LiteralPath (Join-Path $source 'MANIFEST.json') -Raw -Encoding UTF8|ConvertFrom-Json
  foreach($f in $manifest.files){$p=Join-Path $source $f.path;if((Get-Item -LiteralPath $p).Length -ne $f.bytes -or (Hash $p) -cne $f.sha256){throw 'Source payload changed'}}
  if(@(Get-ChildItem -LiteralPath $source -File -Recurse -Force).Count -ne ($manifest.files.Count+1)){throw 'Source file inventory changed'}
  $unchanged=$true
 }catch{$errors.Add(@{operation='source-after';error=$_.Exception.ToString()})}
 # Failure of source verification must not suppress independently attempted raw export.
 try{Json (Join-Path $output 'source-after.json') @((Get-ChildItem -LiteralPath $source -File -Recurse -Force)|ForEach-Object {@{path=$_.FullName.Substring($source.Length+1);bytes=$_.Length;sha256=(Hash $_.FullName)}})}catch{$errors.Add(@{operation='source index';error=$_.Exception.ToString()})}
 foreach($pair in @(@{source=$validation;name='validation'},@{source=$paths.inventory;name='inventory-controls'})){
 if(!$pair.source -or !(Test-Path -LiteralPath $pair.source -PathType Container)){$errors.Add(@{path=$pair.source;operation='required evidence root absent'});continue}
 $exportRoot=$pair.source;$dest=Join-Path $output $pair.name;[void][IO.Directory]::CreateDirectory($dest)
 $todo=[Collections.Generic.Stack[string]]::new();$todo.Push($exportRoot)
 while($todo.Count){$d=$todo.Pop();try{$items=@(Get-ChildItem -LiteralPath $d -Force)}catch{$errors.Add(@{path=$d;operation='enumerate';error=$_.Exception.ToString()});continue}
  foreach($i in $items){$relative=$i.FullName.Substring($exportRoot.Length+1);$target=Join-Path $dest $relative
   if($i.Attributes -band [IO.FileAttributes]::ReparsePoint){$reparse.Add(@{path=$relative;followed=$false});continue}
   try{if($i.PSIsContainer){[void][IO.Directory]::CreateDirectory($target);$todo.Push($i.FullName)}else{[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target));[IO.File]::Copy($i.FullName,$target,$false)}}catch{$errors.Add(@{path=$relative;operation='copy';error=$_.Exception.ToString()})}
  }
 }
 }
}catch{$errors.Add(@{operation='export setup/source';error=$_.Exception.ToString();stack=$_.ScriptStackTrace})}
foreach($n in 'payload.zip','SOURCE-ACCEPTANCE.md','TRANSPORT.json','TRANSPORT-SCOPE.json','hosted-validate.ps1','export-evidence.ps1','.github/workflows/owner-managed-validation.yml'){
 try{$p=Join-Path $root $n;$dest=Join-Path $output ('transport/'+$n);[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($dest));[IO.File]::Copy($p,$dest,$false)}catch{$errors.Add(@{path=$n;operation='copy transport';error=$_.Exception.ToString()})}
}
Json (Join-Path $output 'export-result.json') @{sourceUnchanged=$unchanged;errors=$errors.ToArray();reparse=$reparse.ToArray();fixtureCleanup='No delete, retain owned metadata fixture only';scope='No target or owner observation, no rerun; second host only exports bytes, not live receipt admission'}
Json (Join-Path $output 'EVIDENCE-SHA256.json') @((Get-ChildItem -LiteralPath $output -File -Recurse -Force)|ForEach-Object {@{path=$_.FullName.Substring($output.Length+1).Replace('\','/');bytes=$_.Length;sha256=(Hash $_.FullName)}})
if(!$unchanged -or $errors.Count -or $reparse.Count){exit 1}
