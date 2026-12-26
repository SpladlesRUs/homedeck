param([Parameter(Mandatory)][string]$Directory,[Parameter(Mandatory)][string]$Mode,[Parameter(Mandatory)][string]$Nonce,[string]$Assembly,[string]$AssemblyHash,[string]$LookupHooks,[string]$LookupHash,[string]$Setup='Baseline',[string]$UtilityHash,[string]$ManagementHash,[string]$AutoLoad='Default',[string]$UseIdentity,[string]$UseIdentityHash)
$ErrorActionPreference='Stop'
# Intentionally no cmdlet, module autoload, pipeline or JSON serializer in raw path.
function Raw([string]$stage){
 $path=[IO.Path]::Combine($Directory,'raw.jsonl')
 $policy=if($null -eq $global:PSModuleAutoLoadingPreference){'Default'}else{[string]$global:PSModuleAutoLoadingPreference}
 $line='{"stage":"'+$stage+'","pid":'+$PID+',"nonce":"'+$Nonce+'","qpc":'+[Diagnostics.Stopwatch]::GetTimestamp()+',"qpf":'+[Diagnostics.Stopwatch]::Frequency+',"thread":'+[Threading.Thread]::CurrentThread.ManagedThreadId+',"policy":"'+$policy+'","ps":"'+$PSVersionTable.PSVersion.ToString()+'"}'+"`n"
 $bytes=[Text.Encoding]::UTF8.GetBytes($line)
 $f=[IO.FileStream]::new($path,[IO.FileMode]::Append,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite,4096,[IO.FileOptions]::WriteThrough)
 try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
}
Raw 'entered'
$dependencyPins=[Collections.Generic.List[IO.FileStream]]::new()
function Pin-Dependency([string]$path,[string]$expected,[string]$label){
 $canonical=[IO.Path]::GetFullPath($path)
 if($canonical -ne $path){throw 'noncanonical dependency'}
 $part=$canonical
 while($part){
  if(([IO.File]::GetAttributes($part) -band [IO.FileAttributes]::ReparsePoint) -ne 0){throw 'redirected dependency'}
  $part=[IO.Path]::GetDirectoryName($part)
 }
 # Keep the read handle through imports and workload. This blocks replacement of
 # this file, but does not establish independent origin or full dependency closure.
 $file=[IO.File]::Open($canonical,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read)
 $dependencyPins.Add($file)
 $hash=[Security.Cryptography.SHA256]::Create()
 try{$actual=[BitConverter]::ToString($hash.ComputeHash($file)).Replace('-','').ToLowerInvariant()}finally{$hash.Dispose()}
 if($expected -and $actual -ne $expected){Raw 'manifest-hash-rejected';throw 'manifest mismatch'}
 $escaped=$canonical.Replace('\','\\').Replace('"','\"')
 $line='{"label":"'+$label+'","path":"'+$escaped+'","sha256":"'+$actual+'","pid":'+$PID+',"nonce":"'+$Nonce+'","trust":"observed-not-independently-approved","held_read_only":true}'+"`n"
 [IO.File]::AppendAllText([IO.Path]::Combine($Directory,'dependency-identities.jsonl'),$line,[Text.UTF8Encoding]::new($false))
}
try{
 if($LookupHooks){
  Raw 'before-hook-load'
  $f=[IO.File]::Open($LookupHooks,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read);$dependencyPins.Add($f);$hash=[Security.Cryptography.SHA256]::Create()
  try{$actual=[BitConverter]::ToString($hash.ComputeHash($f)).Replace('-','').ToLowerInvariant()}finally{$hash.Dispose()}
  if($actual -ne $LookupHash){throw 'hook hash mismatch'}
  $null=[Reflection.Assembly]::LoadFile($LookupHooks)
  [LookupHooks]::Install($ExecutionContext.InvokeCommand,[IO.Path]::Combine($Directory,'lookup-events.txt'))
  Raw 'after-hook-load'
 }
 if($Setup -ne 'Baseline'){
  if($Setup -ne 'Trusted' -and $Setup -ne 'TrustedBadHash'){throw 'unknown setup'}
  # Verify both manifests before the first import, even for a bad second hash.
  foreach($name in @('Microsoft.PowerShell.Utility','Microsoft.PowerShell.Management')){
   $manifest=[IO.Path]::Combine($PSHOME,'Modules',$name,($name+'.psd1'))
   $expected=if($name -eq 'Microsoft.PowerShell.Utility'){$UtilityHash}else{$ManagementHash}
   Raw ('before-manifest-hash-'+$name.Replace('.','-'))
   Pin-Dependency $manifest $expected $name
  }
  $import=$ExecutionContext.SessionState.InvokeCommand.GetCommand('Microsoft.PowerShell.Core\Import-Module',[Management.Automation.CommandTypes]::Cmdlet)
  if($null -eq $import -or $import.CommandType -ne 'Cmdlet' -or $import.ImplementingType.FullName -ne 'Microsoft.PowerShell.Commands.ImportModuleCommand'){throw 'unexpected Core importer'}
  Pin-Dependency $import.ImplementingType.Assembly.Location '' 'Core-importer-assembly'
  foreach($name in @('Microsoft.PowerShell.Utility','Microsoft.PowerShell.Management')){
   $manifest=[IO.Path]::Combine($PSHOME,'Modules',$name,($name+'.psd1'))
   Raw ('before-trusted-import-'+$name.Replace('.','-'))
   $loaded=Microsoft.PowerShell.Core\Import-Module -Name $manifest -PassThru -ErrorAction Stop
   Raw ('after-trusted-import-'+$name.Replace('.','-'))
   if($loaded.Name -ne $name -or -not [string]::Equals($loaded.Path,$manifest,[StringComparison]::OrdinalIgnoreCase)){throw 'foreign module'}
  }
  foreach($spec in @(@('Add-Type','Microsoft.PowerShell.Commands.AddTypeCommand','Microsoft.PowerShell.Utility'),@('ConvertTo-Json','Microsoft.PowerShell.Commands.ConvertToJsonCommand','Microsoft.PowerShell.Utility'),@('Join-Path','Microsoft.PowerShell.Commands.JoinPathCommand','Microsoft.PowerShell.Management'))){
   $command=$ExecutionContext.SessionState.InvokeCommand.GetCommand($spec[0],[Management.Automation.CommandTypes]::All)
   if($null -eq $command -or $command.CommandType -ne 'Cmdlet' -or $command.Source -ne $spec[2] -or $command.ModuleName -ne $spec[2] -or $command.ImplementingType.FullName -ne $spec[1]){throw 'unexpected workload implementation'}
   Pin-Dependency $command.ImplementingType.Assembly.Location '' ($spec[0]+'-implementation-assembly')
  }
  Raw 'trusted-setup-complete'
 }
 if($AutoLoad -ne 'Default'){
  if($Setup -ne 'Trusted' -or $AutoLoad -notin @('None','ModuleQualified')){throw 'unsupported autoload control'}
  $global:PSModuleAutoLoadingPreference=$AutoLoad
  Raw ('autoload-policy-'+$global:PSModuleAutoLoadingPreference)
 }
 if($UseIdentity){
  # Item 492 supplemental only: bind used commands to hashed bytes after the workload.
  if($Setup -ne 'Trusted' -or $AutoLoad -ne 'Default' -or $LookupHooks){throw 'unsupported use-identity case'}
  Raw 'before-use-identity-load'
  $f=[IO.File]::Open($UseIdentity,[IO.FileMode]::Open,[IO.FileAccess]::Read,[IO.FileShare]::Read);$dependencyPins.Add($f);$hash=[Security.Cryptography.SHA256]::Create()
  try{$actual=[BitConverter]::ToString($hash.ComputeHash($f)).Replace('-','').ToLowerInvariant()}finally{$hash.Dispose()}
  if($actual -ne $UseIdentityHash){throw 'use-identity hash mismatch'}
  $null=[Reflection.Assembly]::LoadFile($UseIdentity)
  [UseIdentity]::Install($ExecutionContext.InvokeCommand)
  Raw 'after-use-identity-load'
 }
 if($Mode.StartsWith('pair-')){
  $qualified=$Mode.EndsWith('-q') -or $Mode.EndsWith('-q2')
  if($Mode -eq 'pair-json-shadow'){function ConvertTo-Json {param([switch]$Compress) '{"answer":0}'}}
  if($Mode.StartsWith('pair-json')){
   Raw 'before-json-execution'
   if($qualified){$actual=@{answer=17}|Microsoft.PowerShell.Utility\ConvertTo-Json -Compress}
   else{$actual=@{answer=17}|ConvertTo-Json -Compress}
   Raw 'after-json-execution'
   if($actual -ne '{"answer":17}'){throw 'JSON execution validation failed'}
  }elseif($Mode.StartsWith('pair-path')){
   Raw 'before-path-execution'
   if($qualified){$actual=Microsoft.PowerShell.Management\Join-Path $Directory 'owned-fixture'}
   else{$actual=Join-Path $Directory 'owned-fixture'}
   Raw 'after-path-execution'
   if($actual -ne [IO.Path]::Combine($Directory,'owned-fixture')){throw 'Path execution validation failed'}
  }elseif($Mode.StartsWith('pair-compile')){
   $source='public static class PairedTiny {public static int Value(){return 17;}}'
   Raw 'before-compile-execution'
   if($qualified){Microsoft.PowerShell.Utility\Add-Type $source}else{Add-Type $source}
   Raw 'after-compile-execution'
   if([PairedTiny]::Value() -ne 17){throw 'Compiled execution validation failed'}
  }else{throw 'Unknown pair'}
  if($UseIdentity){$null=[UseIdentity]::Write([IO.Path]::Combine($Directory,'use-identities.jsonl'),$PID,$Nonce,'after-'+$Mode.Split('-')[1]+'-execution');Raw 'use-identity-recorded'}
  Raw 'complete';exit 0
 }
 if($Mode -eq 'lookup-qualified'){
  Raw 'before-qualified-lookup'
  $command=Microsoft.PowerShell.Core\Get-Command 'Microsoft.PowerShell.Utility\Add-Type' -CommandType Cmdlet
  Raw 'after-qualified-lookup'
  if($command.ImplementingType.FullName -ne 'Microsoft.PowerShell.Commands.AddTypeCommand'){throw 'wrong implementation'}
  Raw 'complete';exit 0
 }
 if($Mode -eq 'lookup-api'){
  Raw 'before-sessionstate-lookup'
  $command=$ExecutionContext.SessionState.InvokeCommand.GetCommand('Add-Type',[Management.Automation.CommandTypes]::Cmdlet)
  Raw 'after-sessionstate-lookup'
  if($null -eq $command -or $command.ImplementingType.FullName -ne 'Microsoft.PowerShell.Commands.AddTypeCommand'){throw 'wrong implementation'}
  Raw 'complete';exit 0
 }
 if($Mode -eq 'lookup-imported'){
  Raw 'before-qualified-invocation'
  Microsoft.PowerShell.Utility\Add-Type 'public static class ImportedProbe {public static int Value(){return 31;}}'
  Raw 'after-qualified-invocation'
  if([ImportedProbe]::Value() -ne 31){throw 'invocation failed'}
  Raw 'before-imported-lookup';$command=Get-Command Add-Type -CommandType Cmdlet -ListImported;Raw 'after-imported-lookup'
  if($command.ImplementingType.FullName -ne 'Microsoft.PowerShell.Commands.AddTypeCommand'){throw 'wrong implementation'}
  Raw 'complete';exit 0
 }
 if($Mode.StartsWith('lookup-missing')){
  $name='OwnedMissing_'+$Nonce;$beforeErrors=$Error.Count
  Raw 'before-missing-imported-lookup'
  if($Mode -eq 'lookup-missing-qualified'){
   $command=Microsoft.PowerShell.Core\Get-Command $name -CommandType Cmdlet -ListImported -ErrorAction SilentlyContinue
  }elseif($Mode -eq 'lookup-missing-ignore'){
   $command=Get-Command $name -CommandType Cmdlet -ListImported -ErrorAction Ignore
  }elseif($Mode -eq 'lookup-missing-api'){
   $command=$ExecutionContext.SessionState.InvokeCommand.GetCommand($name,[Management.Automation.CommandTypes]::Cmdlet)
  }elseif($Mode -eq 'lookup-missing-target'){
   $command=Microsoft.PowerShell.Core\Get-Command ('Microsoft.PowerShell.Utility\'+$name) -CommandType Cmdlet -ListImported -ErrorAction SilentlyContinue
  }elseif($Mode -eq 'lookup-missing'){
   $command=Get-Command $name -CommandType Cmdlet -ListImported -ErrorAction SilentlyContinue
  }else{throw 'Unknown missing control'}
  Raw 'after-missing-imported-lookup'
  Raw $(if($Error.Count -gt $beforeErrors){'error-record-added'}else{'no-error-record-added'})
  if($null -ne $command){throw 'missing command accepted'}
  # Absence alone cannot qualify Ignore/API: those forms must preserve Error.
  $expectedErrors=if($Mode -in @('lookup-missing-ignore','lookup-missing-api')){0}else{1}
  if(($Error.Count-$beforeErrors) -ne $expectedErrors){throw 'wrong missing-command error record count'}
  Raw 'complete';exit 0
 }
 if($Mode -in @('resolve-addtype','resolve-after-direct')){
  Raw 'before-command-resolution';$command=Get-Command Add-Type -CommandType Cmdlet;Raw 'after-command-resolution'
  if($command.ModuleName -ne 'Microsoft.PowerShell.Utility' -or $command.ImplementingType.FullName -ne 'Microsoft.PowerShell.Commands.AddTypeCommand'){throw 'unexpected compiler command'}
  Raw 'complete';exit 0
 }
 if($Mode -in @('compile-tiny','compile-tiny-modules')){
  Raw 'before-tiny-compile';Add-Type 'public static class TinyProbe {public static int Value(){return 17;}}';Raw 'after-tiny-compile'
  if([TinyProbe]::Value() -ne 17){throw 'compiled code failed'}
  if($UseIdentity){$null=[UseIdentity]::Write([IO.Path]::Combine($Directory,'use-identities.jsonl'),$PID,$Nonce,'after-tiny-compile');Raw 'use-identity-recorded'}
  Raw 'complete';exit 0
 }
 if($Mode -in @('streams','load-only','precompiled','bad-assembly')){
  if($Mode -eq 'streams'){
   Raw 'before-handle-interop'
   Add-Type 'using System;using System.Runtime.InteropServices;public static class ProbeHandles{[DllImport("kernel32.dll")]public static extern IntPtr GetStdHandle(int which);[DllImport("kernel32.dll")]public static extern uint GetFileType(IntPtr h);}'
   Raw 'after-handle-interop'
  }else{
   Raw 'before-assembly-hash'
   $stream=[IO.File]::OpenRead($Assembly);$hasher=[Security.Cryptography.SHA256]::Create()
   try{$actual=[BitConverter]::ToString($hasher.ComputeHash($stream)).Replace('-','').ToLowerInvariant()}finally{$stream.Dispose();$hasher.Dispose()}
   if($actual -ne $AssemblyHash){Raw 'assembly-hash-rejected';exit 9}
   Raw 'before-assembly-load';$null=[Reflection.Assembly]::LoadFile($Assembly);Raw 'after-assembly-load'
  }
  if($Mode -eq 'load-only'){Raw 'complete';exit 0}
  foreach($id in @(-10,-11,-12)){
   Raw ('before-handle-'+(-$id))
   $handle=[ProbeHandles]::GetStdHandle($id)
   if($handle -eq [IntPtr]::Zero){Raw ('handle-'+(-$id)+'-null')}
   elseif($handle -eq [IntPtr](-1)){Raw ('handle-'+(-$id)+'-invalid')}
   else{Raw ('handle-'+(-$id)+'-type-'+[ProbeHandles]::GetFileType($handle))}
  }
  Raw 'complete';exit 0
 }
 if($Mode -eq 'raw'){Raw 'complete';exit 0}
 if($Mode -eq 'failure'){Raw 'injected-failure';throw 'injected'}
 if($Mode -eq 'blocked'){Raw 'injected-block';$event=[Threading.ManualResetEvent]::new($false);try{$null=$event.WaitOne()}finally{$event.Dispose()};throw 'unexpected unblock'}
 if($Mode -eq 'autoload'){
  Raw 'before-joinpath';$helper=Join-Path $PSScriptRoot 'guard-receipts.ps1';Raw 'after-joinpath'
 }elseif($Mode -eq 'helpers'){$helper=[IO.Path]::Combine($PSScriptRoot,'guard-receipts.ps1')}
 else{throw 'unsupported mode'}
 Raw 'before-dot-source';. $helper;Raw 'after-dot-source'
 $events=[IO.Path]::Combine($Directory,'helper.jsonl')
 Raw 'before-json';$json=@{pid=$PID;stage='probe'}|ConvertTo-Json -Compress;Raw 'after-json'
 Raw 'before-helper';Write-GuardReceipt $events 'probe';Raw 'after-helper'
 Raw 'complete'
}catch{Raw 'failed';exit 7}
finally{if($UseIdentity -and ('UseIdentity' -as [type])){[UseIdentity]::Release()};foreach($pin in $dependencyPins){$pin.Dispose()}}
