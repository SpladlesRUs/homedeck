# Definitions only; no runtime activity on import.
function T-Need($v,[string]$why){if($v -isnot [bool] -or -not $v){throw ('TRANSPORT_REFUSAL: '+$why)}}
function T-Text($v,$s){return ($v -is [string] -and [string]::Equals($v,$s,[StringComparison]::Ordinal))}
function T-Digest($v){return ($v -is [string] -and $v -cmatch '\A[0-9a-f]{64}\z')}
function T-Int($v,$n){return (($v -is [int] -or $v -is [long]) -and $v -eq $n)}
function T-Fields($o,$names){
 if($o -isnot [pscustomobject] -or $o -is [array]){return $false}
 $set=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
 foreach($p in $o.PSObject.Properties){if($p -isnot [Management.Automation.PSNoteProperty] -or -not $set.Add($p.Name)){return $false}}
 return ($set.Count -eq $names.Count -and $set.SetEquals([string[]]$names))
}
function T-Object([string]$s){T-Need ($s.TrimStart().StartsWith('{',[StringComparison]::Ordinal) -and $s.TrimEnd().EndsWith('}',[StringComparison]::Ordinal)) 'raw object root';return (ConvertFrom-Json -InputObject $s -ErrorAction Stop)}
function T-Hash([string]$p){return (Get-FileHash -LiteralPath $p -Algorithm SHA256 -ErrorAction Stop).Hash.ToLowerInvariant()}
function T-Failure($r){
 $f=[ordered]@{type=$null;message=$null;text=$null;formatErrors=@()};$err=[Collections.Generic.List[string]]::new()
 try{$f.type=$r.Exception.GetType().FullName}catch{[void]$err.Add('type read failed')}
 try{$f.message=$r.Exception.Message}catch{[void]$err.Add('message read failed')}
 try{$f.text=$r.Exception.ToString()}catch{[void]$err.Add('formatting failed')}
 $f.formatErrors=$err.ToArray();return [pscustomobject]$f
}
function T-Bytes([string]$p,[byte[]]$bytes){$s=[IO.File]::Open($p,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read);try{$s.Write($bytes,0,$bytes.Length);$s.Flush($true)}finally{$s.Dispose()}}
function T-Save([string]$p,$v){$text=ConvertTo-Json -InputObject $v -Depth 100 -Compress -ErrorAction Stop;T-Bytes $p ([Text.UTF8Encoding]::new($false).GetBytes($text))}
function T-Decode($text,$hash){
 T-Need ($text -is [string] -and $text.Length -gt 0 -and (T-Digest $hash)) 'external base64/hash scalars'
 $b=[Convert]::FromBase64String($text);T-Need (T-Text ([Convert]::ToBase64String($b)) $text) 'canonical base64'
 $h=[Security.Cryptography.SHA256]::Create();try{$actual=([BitConverter]::ToString($h.ComputeHash($b))).Replace('-','').ToLowerInvariant()}finally{$h.Dispose()}
 T-Need (T-Text $actual $hash) 'external bytes digest';return ,$b
}
function T-Plan($a){
 T-Need (T-Fields $a @('schemaVersion','scope','sourceManifest','reviewPath','reviewSha256','nonce','sourceRoot')) 'exact seven-field assignment'
 T-Need ((T-Int $a.schemaVersion 1) -and (T-Text $a.scope 'MANAGED_OBSERVABLE_PAIR_ONLY') -and (T-Text $a.sourceManifest '841a3926c6f590bcf8e386616b01f36ac7e734420c87a928b8de9a8ea45ffc71') -and (T-Text $a.reviewSha256 '6c4ea58c0b603331fc3984f7434adbc1f53bdc9162e0a45f9f64a5bc820b1e27') -and $a.nonce -is [string] -and $a.nonce -cmatch '\A[0-9a-f]{32}\z') 'assignment types/source/review/nonce'
 $p=[pscustomobject]@{source=('C:\m60-pair-source-'+$a.nonce);external=('C:\m60-pair-external-'+$a.nonce);host=('C:\m60-pair-host-'+$a.nonce);inner=('C:\m60-pair-inner-'+$a.nonce);output=('C:\m60-pair-output-'+$a.nonce)}
 T-Need ((T-Text $a.sourceRoot $p.source) -and (T-Text $a.reviewPath ($p.external+'\ACCEPTED-SOURCE-REVIEW.md'))) 'literal canonical assigned roots'
 return $p
}
function T-Authorization($a,$assignmentHash,$treeHash,$reviewHash,$reviewPinsHash,$commit,$workflowHash){
 T-Need (T-Fields $a @('schemaVersion','scope','assignmentId','assignmentSha256','sourceZipSha256','sourceManifestSha256','sourceReviewSha256','sourceReviewPinsSha256','transportManifestSha256','transportReviewSha256','transportReviewPinsSha256','transportCommit','workflowSha256')) 'external authorization fields'
 T-Need ((T-Int $a.schemaVersion 1) -and (T-Text $a.scope 'EXPLICIT_COORDINATOR_PAIR_ONCE') -and $a.assignmentId -is [string] -and $a.assignmentId -cmatch '\A[A-Za-z0-9_:-]{1,128}\z') 'explicit assignment identity'
 foreach($v in @($assignmentHash,$treeHash,$reviewHash,$reviewPinsHash,$workflowHash)){T-Need (T-Digest $v) 'external expected digest'}
 T-Need ($commit -is [string] -and $commit -cmatch '\A[0-9a-f]{40}\z') 'external transport commit'
 foreach($pair in @(@('assignmentSha256',$assignmentHash),@('sourceZipSha256','38073b5bf404cd091df8daeaa1aa336f39daf2f94d0bd3034c1eb59a7dc77928'),@('sourceManifestSha256','841a3926c6f590bcf8e386616b01f36ac7e734420c87a928b8de9a8ea45ffc71'),@('sourceReviewSha256','6c4ea58c0b603331fc3984f7434adbc1f53bdc9162e0a45f9f64a5bc820b1e27'),@('sourceReviewPinsSha256','bf1f0005690c6e10eb84e66b2a630da3a8b10ff25fceca11b50ca6cf284022a9'),@('transportManifestSha256',$treeHash),@('transportReviewSha256',$reviewHash),@('transportReviewPinsSha256',$reviewPinsHash),@('transportCommit',$commit),@('workflowSha256',$workflowHash))){T-Need (T-Text $a.($pair[0]) $pair[1]) ('external approval binding '+$pair[0])}
}
function T-Physical([string]$p){
 T-Need ([IO.Path]::IsPathRooted($p)) 'absolute physical path'
 $f=Get-Item -LiteralPath $p -Force -ErrorAction Stop;T-Need ([string]::Equals($f.FullName,$p,[StringComparison]::OrdinalIgnoreCase)) 'canonical path'
 while($null -ne $f){T-Need (($f.Attributes -band [IO.FileAttributes]::ReparsePoint) -eq 0) 'reparse path';$f=if($f -is [IO.DirectoryInfo]){$f.Parent}else{$f.Directory}}
}
function T-Nonnested([string[]]$paths){
 for($i=0;$i -lt $paths.Count;$i++){for($j=$i+1;$j -lt $paths.Count;$j++){
  $a=$paths[$i].TrimEnd([char]92);$b=$paths[$j].TrimEnd([char]92)
  T-Need (-not [string]::Equals($a,$b,[StringComparison]::OrdinalIgnoreCase) -and -not $a.StartsWith($b+'\',[StringComparison]::OrdinalIgnoreCase) -and -not $b.StartsWith($a+'\',[StringComparison]::OrdinalIgnoreCase)) 'distinct nonnested roots'
 }}
}
function T-Files([string]$root,[switch]$GitCheckout){
 T-Physical $root;$list=[Collections.Generic.List[object]]::new();$queue=[Collections.Generic.Queue[string]]::new();$queue.Enqueue($root)
 while($queue.Count){foreach($p in Get-ChildItem -LiteralPath $queue.Dequeue() -Force -ErrorAction Stop){
  $rel=$p.FullName.Substring($root.Length+1).Replace('\','/');if($GitCheckout -and ($rel -ceq '.git' -or $rel.StartsWith('.git/',[StringComparison]::Ordinal))){continue}
  T-Physical $p.FullName
  if($p -is [IO.DirectoryInfo]){$queue.Enqueue($p.FullName)}else{[void]$list.Add([pscustomobject]@{path=$rel;bytes=$p.Length;sha256=(T-Hash $p.FullName);readOnly=$p.IsReadOnly})}
 }}
 $keys=[string[]]@($list|ForEach-Object {$_.path});[Array]::Sort($keys,[StringComparer]::Ordinal);$map=@{};foreach($v in $list){T-Need (-not $map.ContainsKey($v.path)) 'case-aliased inventory';$map[$v.path]=$v};return @($keys|ForEach-Object {$map[$_]})
}
function T-Tree([string]$root,[string]$expected){
 $manifest=Join-Path $root 'TRANSPORT-MANIFEST.json';T-Need (T-Text (T-Hash $manifest) $expected) 'externally pinned transport manifest'
 $m=T-Object ([IO.File]::ReadAllText($manifest));$files=@(T-Files $root -GitCheckout|Where-Object {$_.path -cne 'TRANSPORT-MANIFEST.json'})
 T-Need ($files.Count -eq $m.files.Count) 'complete transport tree count'
 for($i=0;$i -lt $files.Count;$i++){T-Need ((T-Text $files[$i].path $m.files[$i].path) -and $files[$i].bytes -eq $m.files[$i].bytes -and (T-Text $files[$i].sha256 $m.files[$i].sha256)) 'complete transport tree bytes'}
 return $files
}
function T-Source([string]$source){
 T-Need (T-Text (T-Hash (Join-Path $source 'MANIFEST.json')) '841a3926c6f590bcf8e386616b01f36ac7e734420c87a928b8de9a8ea45ffc71') 'source external manifest'
 T-Need (T-Text (T-Hash (Join-Path $source 'SOURCE.zip')) '38073b5bf404cd091df8daeaa1aa336f39daf2f94d0bd3034c1eb59a7dc77928') 'unchanged source archive copy'
 $m=T-Object ([IO.File]::ReadAllText((Join-Path $source 'MANIFEST.json')));$all=@(T-Files $source)
 T-Need ($all.Count -eq 141 -and $m.files.Count -eq 139) 'complete 141-file source root'
 $payload=@($all|Where-Object {$_.path -cne 'MANIFEST.json' -and $_.path -cne 'SOURCE.zip'})
 for($i=0;$i -lt $payload.Count;$i++){T-Need ((T-Text $payload[$i].path $m.files[$i].path) -and $payload[$i].bytes -eq $m.files[$i].size -and (T-Text $payload[$i].sha256 $m.files[$i].sha256)) 'exact source payload bytes'}
 foreach($f in $all){T-Need ($f.readOnly -is [bool] -and $f.readOnly) 'source read-only attribute'};return $all
}
function T-ZipName($name){
 T-Need ($name -is [string] -and $name.Length -gt 0 -and -not $name.StartsWith('/') -and -not $name.Contains('\') -and -not $name.Contains(':') -and -not $name.Contains([char]0)) 'ZIP relative slash name'
 foreach($part in $name.Split('/')){T-Need ($part.Length -gt 0 -and $part -cne '.' -and $part -cne '..' -and $part.TrimEnd([char[]]@([char]32,[char]46)) -ceq $part) 'ZIP canonical path component'}
}
function T-Zip([string]$zip,[string]$manifestFile){
 T-Need (T-Text (T-Hash $zip) '38073b5bf404cd091df8daeaa1aa336f39daf2f94d0bd3034c1eb59a7dc77928') 'accepted source ZIP before'
 T-Need (T-Text (T-Hash $manifestFile) '841a3926c6f590bcf8e386616b01f36ac7e734420c87a928b8de9a8ea45ffc71') 'accepted source manifest'
 $m=T-Object ([IO.File]::ReadAllText($manifestFile));$wanted=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
 foreach($f in $m.files){T-ZipName $f.path;$wanted.Add($f.path,[pscustomobject]@{bytes=$f.size;sha256=$f.sha256})}
 $wanted.Add('MANIFEST.json',[pscustomobject]@{bytes=(Get-Item -LiteralPath $manifestFile -ErrorAction Stop).Length;sha256=(T-Hash $manifestFile)})
 $z=[IO.Compression.ZipFile]::OpenRead($zip);$rows=[Collections.Generic.List[object]]::new()
 try{
  T-Need ($z.Entries.Count -eq 140 -and $wanted.Count -eq 140) 'exact ZIP membership count'
  $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach($f in $z.Entries){T-ZipName $f.FullName;T-Need ($seen.Add($f.FullName) -and $wanted.ContainsKey($f.FullName)) 'duplicate/foreign ZIP name'
   $stream=$f.Open();$hash=[Security.Cryptography.SHA256]::Create();try{$digest=([BitConverter]::ToString($hash.ComputeHash($stream))).Replace('-','').ToLowerInvariant()}finally{$hash.Dispose();$stream.Dispose()}
   T-Need ($f.Length -eq $wanted[$f.FullName].bytes -and (T-Text $digest $wanted[$f.FullName].sha256)) 'ZIP full member bytes'
   [void]$rows.Add([pscustomobject]@{path=$f.FullName;bytes=$f.Length;sha256=$digest;externalAttributes=$f.ExternalAttributes})
  }
 }finally{$z.Dispose()}
 T-Need (T-Text (T-Hash $zip) '38073b5bf404cd091df8daeaa1aa336f39daf2f94d0bd3034c1eb59a7dc77928') 'accepted source ZIP after';return $rows.ToArray()
}
function T-CaptureClosed($r){
 if(-not (T-Fields $r @('StartAttempted','Started','DisposeAttempted','Disposed','StartError','DisposeError','Image','ImageSha256','Entry','EntrySha256','Before','After','Pid','Exit','Stdout','Stderr'))){return $false}
 foreach($n in @('StartAttempted','Started','DisposeAttempted','Disposed')){if($r.$n -isnot [bool] -or -not $r.$n){return $false}}
 if($null -ne $r.StartError -or $null -ne $r.DisposeError -or -not (T-Fields $r.Exit @('WaitReturned','Joined','ExitCaptured','Exit','WaitError','ExitError'))){return $false}
 foreach($n in @('WaitReturned','Joined','ExitCaptured')){if($r.Exit.$n -isnot [bool] -or -not $r.Exit.$n){return $false}}
 if(-not (T-Int $r.Exit.Exit 1) -or $null -ne $r.Exit.WaitError -or $null -ne $r.Exit.ExitError){return $false}
 foreach($n in @('Stdout','Stderr')){$s=$r.$n;if(-not (T-Fields $s @('Path','Error','Bytes','Eof','Closed')) -or $s.Eof -isnot [bool] -or -not $s.Eof -or $s.Closed -isnot [bool] -or -not $s.Closed -or $null -ne $s.Error -or $s.Path -isnot [string] -or -not $s.Path.Length -or ($s.Bytes -isnot [int] -and $s.Bytes -isnot [long]) -or $s.Bytes -lt 0){return $false}}
 return $true
}
function T-Availability($outer,$hostRecord,$innerRecord,$normalGate,[bool]$refusalFile,$entryCalls){
 $r=[ordered]@{refusal='UNKNOWN_LIFETIME_OR_MISSING_CAPTURE';handbackRequired=$true;allInterpreterCapturesClosed=$false;authority=$false}
 if((T-Int $entryCalls 0) -and $null -eq $outer){$r.refusal='NOT_RUN_ENTRY_CALL_NOT_REACHED';return [pscustomobject]$r}
 if(-not (T-Int $entryCalls 1)){return [pscustomobject]$r}
 if((T-Fields $outer @('StartAttempted','Started','DisposeAttempted','Disposed','StartError','DisposeError','Image','ImageSha256','Entry','EntrySha256','Before','After','Pid','Exit','Stdout','Stderr')) -and $outer.Started -is [bool] -and -not $outer.Started -and $outer.StartAttempted -is [bool] -and $null -eq $outer.Pid -and (T-Fields $outer.Exit @('WaitReturned','Joined','ExitCaptured','Exit','WaitError','ExitError')) -and $outer.Exit.WaitReturned -is [bool] -and -not $outer.Exit.WaitReturned -and $outer.Exit.Joined -is [bool] -and -not $outer.Exit.Joined -and $outer.Exit.ExitCaptured -is [bool] -and -not $outer.Exit.ExitCaptured -and $null -eq $outer.Exit.Exit){$r.refusal='NOT_RUN_ENTRY_NOT_STARTED';return [pscustomobject]$r}
 if(-not (T-CaptureClosed $outer) -or $null -eq $hostRecord -or $null -eq $innerRecord){return [pscustomobject]$r}
 foreach($c in @($hostRecord,$innerRecord)){if($null -ne $c.primaryError -or $null -ne $c.exportError -or -not (T-CaptureClosed $c.capture)){return [pscustomobject]$r}}
 $r.allInterpreterCapturesClosed=$true
 if(-not (T-Fields $normalGate @('role','usable','originalDomainClean','hadErrors','payload','instance','domain','runspaceApartment','error','authority')) -or -not (T-Text $normalGate.role 'normal') -or $normalGate.usable -isnot [bool] -or $normalGate.authority -isnot [bool] -or $normalGate.authority){return [pscustomobject]$r}
 if((T-Fields $normalGate @('role','usable','originalDomainClean','hadErrors','payload','instance','domain','runspaceApartment','error','authority')) -and (T-Text $normalGate.role 'normal') -and $normalGate.usable -is [bool] -and -not $normalGate.usable){$r.refusal=if($refusalFile){'CONTRADICTORY_REFUSAL_AFTER_NORMAL_FAILURE'}else{'NOT_RUN_NORMAL_FAILURE'};return [pscustomobject]$r}
 if($normalGate.originalDomainClean -isnot [bool] -or -not $normalGate.originalDomainClean -or $normalGate.hadErrors -isnot [bool] -or $normalGate.hadErrors -or $null -ne $normalGate.error){return [pscustomobject]$r}
 if($refusalFile){$r.refusal='RECORD_PRESENT_UNASSESSED'}else{$r.refusal='NO_REFUSAL_RECORD_RETAINED'}
 return [pscustomobject]$r
}
