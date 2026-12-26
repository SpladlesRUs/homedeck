param([switch]$IncludePositiveNone)
$ErrorActionPreference='Stop'
& (Join-Path $PSScriptRoot 'test_early_lifetime.ps1')
. (Join-Path $PSScriptRoot 'lifecycle.ps1')
. (Join-Path $PSScriptRoot 'guard-receipts.ps1')
Add-Type -Path (Join-Path $PSScriptRoot 'OwnedClient.cs')
$out=Join-Path $env:RUNNER_TEMP 'resize-admission/entry-probes';New-Item -ItemType Directory $out|Out-Null
& (Join-Path $PSScriptRoot 'test_finish_drain.ps1') -OutputDirectory $out
$info=New-Object Diagnostics.ProcessStartInfo;Set-IsolatedChildEnvironment $info
$exe=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
$script=Join-Path $PSScriptRoot 'entry-probe.ps1'
$envBlock=(@($info.EnvironmentVariables.Keys|Sort-Object|ForEach-Object{$_+'='+$info.EnvironmentVariables[$_]}) -join "`0")+"`0`0"
$sourceIdentities=@{}
foreach($name in @('run-entry-probes.ps1','entry-probe.ps1','lifecycle.ps1','guard-receipts.ps1','OwnedClient.cs','OwnedWaits.cs','LookupHooks.cs','ProbeHandles.cs')){
 $sourceIdentities[$name]=(Get-FileHash (Join-Path $PSScriptRoot $name)).Hash.ToLowerInvariant()
}
Write-GuardResult (Join-Path $out 'bootstrap-observations.json') @{
 trust='same-host-observations-not-approved-image-or-transitive-closure';
 image_os=$env:ImageOS;image_version=$env:ImageVersion;
 os_version=[Environment]::OSVersion.VersionString;clr=[Environment]::Version.ToString();
 architecture=$env:PROCESSOR_ARCHITECTURE;engine_sha256=(Get-FileHash $exe).Hash;
 sources=$sourceIdentities;pixels='none';clearance=$false
}
# Independent .NET Framework compiler, never PS7-produced assembly for PS5.1.
$csc=Join-Path $env:SystemRoot 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
$source=Join-Path $PSScriptRoot 'ProbeHandles.cs';$dll=Join-Path $out 'ProbeHandles.dll'
$build=[ordered]@{status='failed-closed';compiler_sha256=(Get-FileHash $csc).Hash;source_sha256=(Get-FileHash $source).Hash;wait_ms=20000;drain_ms=5000;pixels='none'}
Write-GuardResult (Join-Path $out 'independent-compiler.json') $build
$compiler=$null
try{
 $compiler=[OwnedClient]::Start($csc,('/nologo /target:library /out:"'+$dll+'" "'+$source+'"'),$envBlock)
 $build.pid=$compiler.Pid;$build.exited=$compiler.Wait(20000)
 if($build.exited){$build.exit_code=$compiler.ExitCode}
}finally{
 if($compiler){try{$build.job_empty=$compiler.StopAndDrain(5000)}finally{$compiler.Dispose();$build.disposed=$true}}
 if($build.exited -and $build.exit_code -eq 0 -and $build.job_empty -and $build.disposed -and (Test-Path $dll)){$build.status='compiled';$build.dll_sha256=(Get-FileHash $dll).Hash.ToLowerInvariant()}
 Write-GuardResult (Join-Path $out 'independent-compiler.json') $build
}
# Independent read-only sampler executable; compiled for Windows Framework.
$waitExe=Join-Path $out 'OwnedWaits.exe';$waitSource=Join-Path $PSScriptRoot 'OwnedWaits.cs'
$waitBuild=$null;$waitReady=$false
try{
 $waitBuild=[OwnedClient]::Start($csc,('/nologo /target:exe /out:"'+$waitExe+'" "'+$waitSource+'"'),$envBlock)
 $waitReady=$waitBuild.Wait(20000) -and $waitBuild.ExitCode -eq 0
}finally{
 if($waitBuild){try{$waitEmpty=$waitBuild.StopAndDrain(5000)}finally{$waitBuild.Dispose()}}
 Write-GuardResult (Join-Path $out 'wait-compiler.json') @{ready=$waitReady;job_empty=$waitEmpty;source_sha256=(Get-FileHash $waitSource).Hash;pixels='none'}
}
$waitReady=$waitReady -and $waitEmpty
$hooks=Join-Path $out 'LookupHooks.dll';$hookCompiler=$null;$hooksReady=$false
try{
 $hookCompiler=[OwnedClient]::Start($csc,('/nologo /target:library /r:System.Core.dll /out:"'+$hooks+'" "'+(Join-Path $PSScriptRoot 'LookupHooks.cs')+'"'),$envBlock)
 $hooksReady=$hookCompiler.Wait(20000) -and $hookCompiler.ExitCode -eq 0
}finally{if($hookCompiler){try{$hookEmpty=$hookCompiler.StopAndDrain(5000)}finally{$hookCompiler.Dispose()}}}
Write-GuardResult (Join-Path $out 'hook-compiler.json') @{ready=$hooksReady;job_empty=$hookEmpty;source_sha256=$sourceIdentities['LookupHooks.cs'];output_sha256=$(if(Test-Path $hooks){(Get-FileHash $hooks).Hash}else{'missing'});compiler_sha256=(Get-FileHash $csc).Hash;pixels='none'}
$hooksReady=$hooksReady -and $hookEmpty
$failed=($build.status -ne 'compiled' -or -not $waitReady -or -not $hooksReady)
$order=0
$modes=@('raw','resolve-addtype','compile-tiny','compile-tiny-modules','streams','load-only','precompiled','bad-assembly','lookup-qualified','lookup-api','lookup-imported','lookup-missing','resolve-after-direct','helpers','autoload','failure','blocked')
# Matched work in fresh processes, complementary ABBA order across pairs.
$modes+=@('pair-compile-q','pair-compile-u','pair-compile-u2','pair-compile-q2',
 'pair-json-u','pair-json-q','pair-json-q2','pair-json-u2',
 'pair-path-q','pair-path-u','pair-path-u2','pair-path-q2','pair-json-shadow')
$moduleRoot=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/Modules'
$utilityManifest=Join-Path $moduleRoot 'Microsoft.PowerShell.Utility/Microsoft.PowerShell.Utility.psd1'
$managementManifest=Join-Path $moduleRoot 'Microsoft.PowerShell.Management/Microsoft.PowerShell.Management.psd1'
$utilityHash=(Get-FileHash $utilityManifest).Hash.ToLowerInvariant();$managementHash=(Get-FileHash $managementManifest).Hash.ToLowerInvariant()
Write-GuardResult (Join-Path $out 'trusted-manifests.json') @{utility=$utilityManifest;utility_sha256=$utilityHash;management=$managementManifest;management_sha256=$managementHash;trust='same-host-comparison-anchors-not-independent-origin';pixels='none'}
$cases=@()
foreach($item in $modes){
 $cases+=@{mode=$item;setup='Baseline'}
 if($item -in @('resolve-addtype','lookup-missing','pair-compile-u','pair-compile-u2','pair-json-u','pair-json-u2','pair-path-u','pair-path-u2','pair-json-shadow')){$cases+=@{mode=$item;setup='Trusted'}}
}
$cases+=@{mode='raw';setup='TrustedBadHash'}
foreach($missing in @('lookup-missing-qualified','lookup-missing-ignore','lookup-missing-api','lookup-missing-target')){$cases+=@{mode=$missing;setup='Trusted'}}
foreach($missing in @('lookup-missing','lookup-missing-qualified','lookup-missing-ignore','lookup-missing-api','lookup-missing-target','pair-json-shadow')){$cases+=@{mode=$missing;setup='Trusted';policy='None'}}
$cases+=@{mode='lookup-missing';setup='Trusted';policy='ModuleQualified'}
if($IncludePositiveNone){
 # Supplemental fresh-process positive workloads. Never replace or renumber 1–51.
 foreach($positive in @('raw','resolve-addtype','compile-tiny','streams','lookup-qualified','lookup-api','lookup-imported','resolve-after-direct','helpers','autoload',
  'pair-compile-q','pair-compile-u','pair-compile-u2','pair-compile-q2',
  'pair-json-u','pair-json-q','pair-json-q2','pair-json-u2',
  'pair-path-q','pair-path-u','pair-path-u2','pair-path-q2')){
  $cases+=@{mode=$positive;setup='Trusted';policy='None'}
 }
}
# Item 492 supplemental use-bound identity cases. Non-binding, after every other case,
# numbered after them; they never set the binding failure flag.
foreach($used in @('pair-json-u','pair-path-u','pair-compile-u','compile-tiny')){$cases+=@{mode=$used;setup='Trusted';identity=$true}}
# Item 492 observation: metadata of the PowerShell per-user cache directory (stat only,
# never opened or read, so the OS file cache is not warmed). Taken outside every wait.
function Get-AnalysisCacheStat{
 try{
  $root=[IO.Path]::Combine($env:LOCALAPPDATA,'Microsoft','Windows','PowerShell')
  if(-not [IO.Directory]::Exists($root)){return @{root_exists=$false}}
  $entries=@([IO.DirectoryInfo]::new($root).GetFiles()|Select-Object -First 8|ForEach-Object{@{name=$_.Name;length=$_.Length;last_write_utc_ticks=$_.LastWriteTimeUtc.Ticks}})
  return @{root_exists=$true;files=$entries}
 }catch{return @{error=$_.Exception.GetType().Name}}
}
$identityDll=Join-Path $out 'UseIdentity.dll';$identityState=$null
foreach($spec in $cases){
 $mode=$spec.mode;$setup=$spec.setup;$caseName=if($setup -eq 'Baseline'){$mode}else{$setup+'-'+$mode}
 if($spec.identity){
  $caseName='UseIdentity-'+$mode
  if($null -eq $identityState){
   $identityState=@{ready=$false}
   $identityCompiler=$null
   try{
    $identityCompiler=[OwnedClient]::Start($csc,('/nologo /target:library /r:System.Core.dll /out:"'+$identityDll+'" "'+(Join-Path $PSScriptRoot 'UseIdentity.cs')+'"'),$envBlock)
    $identityState.ready=$identityCompiler.Wait(20000) -and $identityCompiler.ExitCode -eq 0
   }catch{$identityState.ready=$false;$identityState.error=$_.Exception.GetType().Name}
   finally{if($identityCompiler){try{$identityState.job_empty=$identityCompiler.StopAndDrain(5000)}finally{$identityCompiler.Dispose()}}}
   $identityState.ready=$identityState.ready -and $identityState.job_empty
   if($identityState.ready){$identityState.output_sha256=(Get-FileHash $identityDll).Hash.ToLowerInvariant()}
   Write-GuardResult (Join-Path $out 'use-identity-compiler.json') @{ready=$identityState.ready;job_empty=$identityState.job_empty;error=$identityState.error;source_sha256=(Get-FileHash (Join-Path $PSScriptRoot 'UseIdentity.cs')).Hash.ToLowerInvariant();output_sha256=$identityState.output_sha256;compiler_sha256=(Get-FileHash $csc).Hash;binding=$false;pixels='none'}
  }
 }
 $policy=if($spec.policy){$spec.policy}else{'Default'}
 if($policy -ne 'Default'){$caseName+='-'+$policy}
 $order++
 $dir=Join-Path $out $caseName;New-Item -ItemType Directory $dir|Out-Null;$nonce=[guid]::NewGuid().ToString('N')
 foreach($path in @($script,$dir)){if($path.Contains('"')){throw 'Unsupported quote'}}
 $sampler=$null;$client=$null;$scriptPin=$null;$receipt=[ordered]@{mode=$mode;setup=$setup;autoload=$policy;status='failed-closed';nonce=$nonce;wait_ms=20000;drain_ms=5000;job_empty=$false;disposed=$false;pixels='none'}
 Write-GuardResult (Join-Path $dir 'supervisor.json') $receipt
 $phase='arguments';$events=Join-Path $dir 'parent-stages.jsonl'
 try{
  $argsText='-NoProfile -NonInteractive -STA -File "'+$script+'" -Directory "'+$dir+'" -Mode '+$mode+' -Nonce '+$nonce
  if($setup -ne 'Baseline'){
   $u=if($setup -eq 'TrustedBadHash'){'0'*64}else{$utilityHash}
   $argsText+=' -Setup '+$setup+' -UtilityHash '+$u+' -ManagementHash '+$managementHash
  }
  if($policy -ne 'Default'){$argsText+=' -AutoLoad '+$policy}
  $block=$envBlock
  if($mode -eq 'compile-tiny-modules'){
   $modules=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/Modules'
   $info.EnvironmentVariables['PSModulePath']=$modules
   $block=(@($info.EnvironmentVariables.Keys|Sort-Object|ForEach-Object{$_+'='+$info.EnvironmentVariables[$_]}) -join "`0")+"`0`0"
   $info.EnvironmentVariables.Remove('PSModulePath')
   $receipt.environment='same-allowlist-plus-system-modules'
  }else{$receipt.environment='original-allowlist'}
  if($mode -in @('load-only','precompiled','bad-assembly')){
   if($build.status -ne 'compiled'){throw 'Independent compiler unqualified'}
   $expected=if($mode -eq 'bad-assembly'){'0'*64}else{$build.dll_sha256}
   $argsText+=' -Assembly "'+$dll+'" -AssemblyHash '+$expected
  }
  if($mode -eq 'resolve-addtype' -or $mode.StartsWith('lookup-missing')){
   if(-not $hooksReady){throw 'Lookup hooks unqualified'}
   $argsText+=' -LookupHooks "'+$hooks+'" -LookupHash '+(Get-FileHash $hooks).Hash.ToLowerInvariant()
  }
  if($spec.identity){
   if(-not $identityState.ready){throw 'Use-identity recorder unqualified'}
   $argsText+=' -UseIdentity "'+$identityDll+'" -UseIdentityHash '+$identityState.output_sha256
   $receipt.use_identity=$true;$receipt.binding=$false
  }
  $receipt.analysis_cache_before=Get-AnalysisCacheStat
  $phase='target-start';Write-GuardReceipt $events $phase
  $scriptPin=[IO.File]::Open($script,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
  $hasher=[Security.Cryptography.SHA256]::Create()
  try{$receipt.script_sha256=[BitConverter]::ToString($hasher.ComputeHash($scriptPin)).Replace('-','').ToLowerInvariant()}finally{$hasher.Dispose()}
  $receipt.script_identity='parent-observed-read-handle-held-through-target-use-not-origin-proof'
  $receipt.start_entered_qpc=[Diagnostics.Stopwatch]::GetTimestamp()
  $client=[OwnedClient]::Start($exe,$argsText,$block);$receipt.pid=$client.Pid
  $receipt.start_returned_qpc=[Diagnostics.Stopwatch]::GetTimestamp()
  Write-GuardReceipt $events $phase 'returned'
  if(($mode -eq 'resolve-addtype' -or $mode.StartsWith('lookup-missing')) -and $waitReady){
   $phase='target-process-lookup';Write-GuardReceipt $events $phase
   $target=[Diagnostics.Process]::GetProcessById($client.Pid)
   Write-GuardReceipt $events $phase 'returned'
   try{
    $phase='target-start-time';Write-GuardReceipt $events $phase
    $receipt.already_exited=$target.HasExited
    $ticks=$target.StartTime.ToUniversalTime().Ticks
    Write-GuardReceipt $events $phase 'returned'
    $phase='target-image';Write-GuardReceipt $events $phase
    if(-not [string]::Equals($target.MainModule.FileName,$exe,[StringComparison]::OrdinalIgnoreCase)){throw 'Sampler target mismatch'}
    Write-GuardReceipt $events $phase 'returned'
    $phase='sampler-arguments';Write-GuardReceipt $events $phase
    $sampleFile=Join-Path $dir 'owned-waits.txt'
    $sampleArgs=([string]$client.Pid)+' '+$ticks+' "'+$exe+'" "'+$sampleFile+'" '+$nonce
    Write-GuardReceipt $events $phase 'returned'
    $phase='sampler-start';Write-GuardReceipt $events $phase
    $sampler=[OwnedClient]::Start($waitExe,$sampleArgs,$envBlock)
    $receipt.sampler_pid=$sampler.Pid;Write-GuardReceipt $events $phase 'returned'
    $phase='sampler-hash';Write-GuardReceipt $events $phase
    $receipt.sampler_sha256=(Get-FileHash $waitExe).Hash
   }finally{$target.Dispose()}
  }
 }catch{$receipt.setup_error=Get-GuardError $_ $phase}
 finally{
  if($client){Wait-GuardTarget $client $receipt $events}
  if($client){Stop-GuardClient $client $receipt ''}
  $receipt.analysis_cache_after=Get-AnalysisCacheStat
  if($scriptPin){$scriptPin.Dispose()}
  if($sampler){
   try{
    $receipt.sampler_job_empty=$sampler.FinishAndDrain(5000)
    $receipt.sampler_natural_exit=$sampler.NaturalExitObserved
    if($sampler.NaturalExitObserved){$receipt.sampler_exit_code=$sampler.ObservedExitCode}
   }catch{$receipt.sampler_drain_error=Get-GuardError $_ 'sampler-finish'}
   finally{try{$sampler.Dispose();$receipt.sampler_disposed=$true}catch{$receipt.sampler_dispose_error=Get-GuardError $_ 'sampler-dispose'}}
  }
  Write-GuardResult (Join-Path $dir 'supervisor.json') $receipt
  try{
   $path=Join-Path $dir 'raw.jsonl'
   if(-not (Test-Path $path) -or (Get-Item $path).Length -gt 8192){throw 'Missing/bounded raw evidence'}
   $rows=@(Get-Content $path|ForEach-Object{$_|ConvertFrom-Json})
   foreach($row in $rows){if($row.pid -ne $receipt.pid -or $row.nonce -ne $nonce){throw 'Foreign raw writer'}}
   $receipt.stages=@($rows|ForEach-Object{$_.stage})
   $receipt.order_index=$order
   $good=if($setup -eq 'TrustedBadHash'){$receipt.exited -and $receipt.exit_code -eq 7 -and $receipt.stages -contains 'manifest-hash-rejected'}elseif($mode -eq 'blocked'){-not $receipt.exited -and $rows[-1].stage -eq 'injected-block'}elseif($mode -eq 'bad-assembly'){$receipt.exited -and $receipt.exit_code -eq 9 -and $rows[-1].stage -eq 'assembly-hash-rejected'}elseif($mode -in @('failure','pair-json-shadow')){$receipt.exited -and $receipt.exit_code -eq 7 -and $rows[-1].stage -eq 'failed'}else{$receipt.exited -and $receipt.exit_code -eq 0 -and $rows[-1].stage -eq 'complete'}
   if($good -and -not $receipt.setup_error -and -not $receipt.wait_error -and $receipt.job_empty -and $receipt.disposed -and (-not $sampler -or ($receipt.sampler_job_empty -and $receipt.sampler_disposed))){$receipt.status='control-passed'}
  }catch{$receipt.evidence_error=Get-GuardError $_ 'raw-evidence'}
  Write-GuardResult (Join-Path $dir 'supervisor.json') $receipt
 }
 if($receipt.status -ne 'control-passed' -and -not $spec.identity){$failed=$true}
}
# Item 492, after all probes: Authenticode records for every file a use-identity case
# recorded, plus module-path breadth. Both run outside every target wait and never
# decide the binding result; a failure here is recorded, not thrown.
try{
foreach($caseDir in @(Get-ChildItem $out -Directory -Filter 'UseIdentity-*')){
 $usePath=Join-Path $caseDir.FullName 'use-identities.jsonl'
 if(-not (Test-Path $usePath)){continue}
 $paths=@(Get-Content $usePath|ForEach-Object{$r=$_|ConvertFrom-Json;$r.location;$r.module_path}|Where-Object{$_}|Sort-Object -Unique)
 $signatureFile=Join-Path $caseDir.FullName 'signatures.jsonl'
 foreach($path in $paths){
  try{
   $sig=Get-AuthenticodeSignature -LiteralPath $path
   $record=[ordered]@{path=$path;sha256=(Get-FileHash -LiteralPath $path).Hash.ToLowerInvariant();status=[string]$sig.Status;signer=$(if($sig.SignerCertificate){$sig.SignerCertificate.Subject}else{''});signature_type=[string]$sig.SignatureType;is_os_binary=[bool]$sig.IsOSBinary}
  }catch{$record=[ordered]@{path=$path;status='error';error=$_.Exception.GetType().Name}}
  Add-Content -LiteralPath $signatureFile -Value ($record|ConvertTo-Json -Compress)
 }
}
$breadth=[ordered]@{taken='after-all-probes';pixels='none';roots=@()}
foreach($root in @((Join-Path $env:USERPROFILE 'Documents/WindowsPowerShell/Modules'),(Join-Path $env:ProgramFiles 'WindowsPowerShell/Modules'),(Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/Modules'))){
 $entry=[ordered]@{root=$root;exists=(Test-Path $root)}
 if($entry.exists){
  $entry.top_level_modules=@(Get-ChildItem $root -Directory -ErrorAction SilentlyContinue).Count
  $files=@(Get-ChildItem $root -Recurse -File -ErrorAction SilentlyContinue)
  $entry.psd1=@($files|Where-Object Extension -eq '.psd1').Count;$entry.psm1=@($files|Where-Object Extension -eq '.psm1').Count
  $entry.dll=@($files|Where-Object Extension -eq '.dll').Count;$entry.files=$files.Count
 }
 $breadth.roots+=$entry
}
Write-GuardResult (Join-Path $out 'module-path-breadth.json') $breadth
}catch{Write-GuardResult (Join-Path $out 'item492-post-probe-error.json') @{error=$_.Exception.GetType().Name;message=$_.Exception.Message;pixels='none'}}
if($failed){throw 'Entry interval controls failed; independent receipts retained'}
'PASS independent raw, helper, autoload, failure and externally bounded block controls'
