param(
  [string]$SourceScript = (Join-Path $PSScriptRoot '../windows_library_launch_focus_smoke.ps1'),
  [string]$Scenario = 'all'
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../native_trace_acceptance.ps1')
$tokens=$null; $errors=$null
$ast=[Management.Automation.Language.Parser]::ParseFile($SourceScript,[ref]$tokens,[ref]$errors)
if ($errors.Count) { throw 'Fixture failed parsing' }
$statement=@($ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.TryStatementAst] })[-1]
$extent=$statement.Finally.Extent.Text
$cleanup=[scriptblock]::Create($extent.Substring(1,$extent.Length-2))
foreach ($name in @('Check','Profile-State','Read-RunValue','Add-FocusCleanupFailure','Invoke-FocusCleanupStep','Test-FocusCleanupState','Assert-FocusSmokeResult')) {
  $node=$ast.Find({param($n) $n -is [Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq $name},$true)
  if ($node) { . ([scriptblock]::Create($node.Extent.Text)) }
}
$stateNode=$ast.EndBlock.Statements | Where-Object { $_ -is [Management.Automation.Language.AssignmentStatementAst] -and $_.Left.Extent.Text -eq '$cleanupState' }
Add-Type 'public static class HdPage { public static bool Fail; public static string[] StopProbe(){if(Fail)throw new System.Exception("injected probe stop");return new string[]{"now,True,1"};} }'
function Require($ok,$why) { if(-not $ok){throw $why} }
function Log($message) { if($script:mode -in @('logging-error','primary-and-diagnostics','assertion-and-diagnostics')){throw 'injected logger failure'} }
function Trace-New {
  # Completeness reads live native metadata. A post-kill read is invalid even
  # when the retained file is healthy; exercise the actual cleanup ordering.
  if($proc.HasExited){throw 'native completeness requires the live owned app'}
  if($script:mode -in @('trace-error','primary-and-diagnostics','assertion-and-diagnostics')){throw 'injected trace read'}
  if($script:mode -eq 'restart-evidence'){return '123 HWND missing - restarting'}
  $script:syntheticTrace.ToArray()
}
function Open-HdTerminalTrace([string]$Path,[IntPtr]$Window) {
  if($script:mode -eq 'terminal-open-error'){throw 'injected ledger open'}
  $lines=@(Trace-New)
  [IO.File]::WriteAllLines($Path,[string[]]$lines)
  # A file-backed mapping works on Mac: exercise the real retained-ledger reader
  # and final file reconciliation; only named-map acquisition is mocked.
  [IO.File]::WriteAllBytes(($Path+'.ledger'),[byte[]]::new(48))
  $mapping=[IO.MemoryMappedFiles.MemoryMappedFile]::CreateFromFile(($Path+'.ledger'))
  $script:ledgerView=$mapping.CreateViewAccessor()
  $script:ledgerView.Write(4,[uint32]0x48445431)
  return [pscustomobject]@{Mapping=$mapping;View=$script:ledgerView;Session='10-20';Prefix=(New-HdTraceMark $lines)}
}
function Dump-State { if($script:mode -eq 'dump-error'){throw 'injected dump read'}; @() }
function Get-WinEvent { [CmdletBinding()]param($FilterHashtable)
  if($script:mode -eq 'event-error'){throw 'injected event read denied'}
  throw 'No events were found'
}
function Get-ItemProperty { [CmdletBinding()]param($Path,$Name)
  Require ($Path -eq 'mock-run' -and ($null -eq $Name -or $Name -eq 'HomeDeck')) 'Unrelated registry read'
  $script:runReads++
  if($script:mode -eq 'run-read-error'){throw 'injected registry read'}
  if($script:mode -eq 'run-property-absent'){return [pscustomobject]@{Other='unrelated-value'}}
  [pscustomobject]@{HomeDeck=$script:registry.HomeDeck}
}
function Set-ItemProperty { [CmdletBinding()]param($Path,$Name,$Value)
  Require ($Path -eq 'mock-run' -and $Name -eq 'HomeDeck') 'Unrelated registry write'
  $script:runWrites++
  if($script:mode -eq 'run-write-error'){throw 'injected registry write'}
  $script:registry.HomeDeck=$Value
}
function Remove-ItemProperty { [CmdletBinding()]param($Path,$Name)
  Require ($Path -eq 'mock-run' -and $Name -eq 'HomeDeck') 'Unrelated registry removal'
  $script:runWrites++; $script:registry.HomeDeck=$null
}
function Stop-Process { [CmdletBinding()]param($Id,[switch]$Force)
  # Legacy source replay only. Current cleanup uses the owned object handle.
  $script:stopAttempts.Add([int]$Id);$script:stopped.Add([int]$Id)
}
function Stop-Transcript { $script:transcriptAttempts++; if($script:mode -eq 'transcript-error'){throw 'injected transcript stop'} }
function New-FakeProcess([int]$number) {
  $p=[pscustomobject]@{Id=$number;HasExited=$false;Handle=$number}
  $p | Add-Member ScriptMethod Kill {
    if($this.Id -eq 99){
      if($script:mode -eq 'late-restart'){[IO.File]::AppendAllText($trace,"124 HWND missing - restarting`n")}
      if($script:mode -eq 'late-dispatch'){[IO.File]::AppendAllText($trace,"124 launch_dispatch path=SYNTHETIC_ONLY`n")}
      if($script:mode -eq 'late-benign'){[IO.File]::AppendAllText($trace,"124 healthy Dart completion`n")}
      if($script:mode -eq 'late-loss'){[IO.File]::WriteAllText($trace,'')}
      if($script:mode -eq 'late-partial'){[IO.File]::AppendAllText($trace,'124 unfinished')}
      if($null -ne $script:ledgerView){
        if($script:mode -eq 'late-pending'){$script:ledgerView.Write(8,[long]1)}
        if($script:mode -eq 'late-failed'){$script:ledgerView.Write(24,[long]1)}
        if($script:mode -eq 'late-dropped'){$script:ledgerView.Write(32,[long]1)}
        if($script:mode -eq 'late-torn'){$script:ledgerView.Write(0,[int]1)}
        if($script:mode -eq 'late-unlogged-dispatch'){$script:ledgerView.Write(40,[long]1)}
        if($script:mode -eq 'late-committed-dispatch'){
          $line='124 launch_dispatch path=SYNTHETIC_ONLY'
          [IO.File]::AppendAllText($trace,"$line`n124 native_trace_commit session=10-20 seq=1 hash=$([HdTraceHash]::Line($line))`n")
          foreach($offset in 8,16,40){$script:ledgerView.Write($offset,[long]1)}
        }
      }
    }
    $script:stopAttempts.Add([int]$this.Id)
    if(($script:mode -eq 'app-stop-error' -and $this.Id -eq 99) -or ($script:mode -eq 'counter-kill-error' -and $this.Id -eq 101)){throw "injected kill $($this.Id)"}
    $script:stopped.Add([int]$this.Id)
    if(-not ($script:mode -eq 'counter-timeout' -and $this.Id -eq 101)){$this.HasExited=$true}
  }
  $p | Add-Member ScriptMethod WaitForExit {param($ms) $this.HasExited}
  return $p
}
function Owned-CounterProcesses {
  if($script:mode -eq 'unknown-image'){throw 'injected unreadable live image'}
  New-FakeProcess 101
  New-FakeProcess 102
}
function New-Item { [CmdletBinding()]param($Path,$ItemType,[switch]$Force)
  if($script:mode -eq 'diagnostic-directory-error' -and $Path -eq 'smoke-library-launch'){throw 'injected diagnostic directory'}
  Microsoft.PowerShell.Management\New-Item @PSBoundParameters
}
function Remove-Item { [CmdletBinding()]param($LiteralPath,$Path,[switch]$Recurse,[switch]$Force)
  $target=if($LiteralPath){$LiteralPath}else{$Path}
  if(($script:mode -eq 'profile-remove-error' -and $target -eq $profileDir) -or ($script:mode -eq 'backup-remove-error' -and $target -eq $backup) -or ($script:mode -eq 'fixture-remove-error' -and $target -eq $fixtureRoot)){throw "injected removal $target"}
  Microsoft.PowerShell.Management\Remove-Item @PSBoundParameters
}
function Copy-Item { [CmdletBinding()]param($LiteralPath,$Path,$Destination,[switch]$Recurse,[switch]$Force)
  $target=if($LiteralPath){$LiteralPath}else{$Path}
  if(($script:mode -eq 'profile-copy-error' -and $target -eq $backup) -or ($script:mode -eq 'counter-copy-error' -and $target -like '*fixture-starts.txt')){throw "injected copy $target"}
  if($script:mode -eq 'profile-partial-copy-error' -and $target -eq $backup){
    Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $profileDir > $null
    [IO.File]::WriteAllText((Join-Path $profileDir 'partial.txt'),'partial restoration')
    throw 'injected partial restore copy'
  }
  Microsoft.PowerShell.Management\Copy-Item @PSBoundParameters
  if($script:mode -eq 'profile-mismatch' -and $target -eq $backup){
    [IO.File]::WriteAllText((Join-Path $profileDir 'original.txt'),'wrong bytes')
  }
}
function Get-FileHash { [CmdletBinding()]param($LiteralPath,$Path,$Algorithm='SHA256')
  if($script:mode -eq 'profile-verify-error' -and $LiteralPath -like '*profile*original.txt'){throw 'injected profile verification read'}
  Microsoft.PowerShell.Utility\Get-FileHash @PSBoundParameters
}
function Set-Content {
  [CmdletBinding()]param([Parameter(Position=0)]$Path,[Parameter(ValueFromPipeline=$true)]$Value,$Encoding)
  begin{$values=New-Object 'System.Collections.Generic.List[object]'}
  process{$values.Add($Value)}
  end{
    if($script:mode -eq 'diagnostic-write-error'){throw 'injected diagnostic write'}
    $args_=@{};foreach($key in $PSBoundParameters.Keys){if($key -ne 'Value'){$args_[$key]=$PSBoundParameters[$key]}}
    Microsoft.PowerShell.Management\Set-Content @args_ -Value $values.ToArray()
  }
}
function Out-File {
  [CmdletBinding()]param([Parameter(Position=0)]$FilePath,[Parameter(ValueFromPipeline=$true)]$InputObject)
  process{ if($script:mode -eq 'crash-write-error'){throw 'injected crash evidence write'} }
  end{if($script:mode -eq 'crash-write-error'){throw 'injected crash evidence write'}; [IO.File]::WriteAllText((Join-Path $PWD $FilePath),'synthetic crash evidence')}
}
$cases=@('success','no-original-profile','environment-absent','run-property-absent','restart-evidence','trace-error','diagnostic-write-error','diagnostic-directory-error','probe-error','event-error','crash-write-error','dump-error','logging-error','unknown-image','counter-timeout','counter-kill-error','app-stop-error','profile-remove-error','profile-copy-error','profile-partial-copy-error','profile-mismatch','profile-verify-error','backup-remove-error','environment-error','run-read-error','run-write-error','run-drift','run-originally-absent','counter-copy-error','fixture-remove-error','transcript-error','primary-only','primary-and-diagnostics','assertion-and-diagnostics')
$cases+=@('late-restart','late-dispatch','late-loss','late-pending','late-failed','late-dropped','late-torn','late-partial','late-unlogged-dispatch','late-committed-dispatch','terminal-open-error','late-benign')
if($Scenario -ne 'all'){$cases=@($Scenario)}
$outer=Join-Path ([IO.Path]::GetTempPath()) ('hd-cleanup-contract-'+[guid]::NewGuid().ToString('N'))
Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $outer > $null
$results=New-Object 'System.Collections.Generic.List[string]'
$savedErrorWriter=[Console]::Error
$fallbackOutput=New-Object IO.StringWriter
[Console]::SetError($fallbackOutput)
try {
 foreach($script:mode in $cases) {
  $case=Join-Path $outer $mode
  Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $case > $null
  Push-Location $case
  $envA='HD_FOCUS_CLEANUP_'+[guid]::NewGuid().ToString('N')
  $envB=$envA+'_SECOND'
  try {
   $hwnd=[IntPtr]1
   $trace=Join-Path $case 'terminal.txt'
   $traceMark=New-HdTraceMark @()
   $script:ledgerView=$null
   $script:syntheticTrace=[Collections.Generic.List[string]]::new()
   $script:syntheticTrace.Add('123 healthy trace')
   $script:stopped=New-Object 'System.Collections.Generic.List[int]'
   $script:stopAttempts=New-Object 'System.Collections.Generic.List[int]'
   $script:transcriptAttempts=0;$script:runReads=0;$script:runWrites=0
   $script:registry=@{HomeDeck='old-run';Other='unrelated-value'}
   if($mode -eq 'run-property-absent'){$script:registry.HomeDeck=$null}
   if($mode -in @('run-drift','run-write-error','run-originally-absent')){$script:registry.HomeDeck='fixture-run'}
   $failures=New-Object 'System.Collections.Generic.List[string]'
   $profileDir=Join-Path $case 'profile';$backup=Join-Path $case 'backup'
   Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $profileDir,$backup > $null
   [IO.File]::WriteAllText((Join-Path $backup 'original.txt'),'original-profile')
   [IO.File]::WriteAllText((Join-Path $profileDir 'fixture.txt'),'temporary-profile')
   $saved=Microsoft.PowerShell.Utility\Get-FileHash (Join-Path $backup 'original.txt')
   $profileDirBefore=[IO.Path]::DirectorySeparatorChar+'original.txt:'+$saved.Hash
   $fixtureRoot=Join-Path $case 'owned-fixtures'
   $counterDir=Join-Path $fixtureRoot 'Fixture01'
   Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $counterDir > $null
   [IO.File]::WriteAllText((Join-Path $counterDir 'fixture-starts.txt'),'started pid=101')
   $canary=Join-Path $case 'unrelated.txt';[IO.File]::WriteAllText($canary,'preserve-unrelated')
   $profileDirOwned=$true;$profileDirMoved=$true;$proc=New-FakeProcess 99
   if($mode -eq 'no-original-profile'){
    Microsoft.PowerShell.Management\Remove-Item -LiteralPath $backup -Recurse -Force
    $profileDirMoved=$false;$profileDirBefore=''
   }
   $started=Get-Date;$dumpsBefore=@();$runPath='mock-run';$runBefore=if($mode -in @('run-originally-absent','run-property-absent')){$null}else{'old-run'}
   $envBefore=@{};$envBefore[$envA]='original-A';$envBefore[$envB]='original-B'
   if($mode -eq 'environment-absent'){$envBefore[$envB]=$null}
   [Environment]::SetEnvironmentVariable($envA,'fixture-A','Process');[Environment]::SetEnvironmentVariable($envB,'fixture-B','Process')
   if($mode -eq 'environment-error'){$envBefore['INVALID=ENV_NAME']='invalid'}
   [HdPage]::Fail=$mode -eq 'probe-error'
   $primaryFailure=$null
   if($mode -like 'primary-*'){
    try{throw 'injected ORIGINAL main failure'}catch{$primaryFailure=$_}
   }
   if($mode -eq 'assertion-and-diagnostics'){
    try{Check 'ORIGINAL assertion' $false 'bad counter'}catch{$primaryFailure=$_}
   }
   if($stateNode){. ([scriptblock]::Create($stateNode.Extent.Text))}
   $cleanupError=$null
   try{. $cleanup}catch{$cleanupError=$_}
   $restored=(Test-Path (Join-Path $profileDir 'original.txt')) -and -not (Test-Path (Join-Path $profileDir 'fixture.txt'))
   if($restored){$restored=[IO.File]::ReadAllText((Join-Path $profileDir 'original.txt')) -ceq 'original-profile'}
   if($mode -eq 'no-original-profile'){$restored=-not (Test-Path -LiteralPath $profileDir)}
   $shouldRetainBackup=$mode -in @('app-stop-error','profile-remove-error','profile-copy-error','profile-partial-copy-error','profile-mismatch','profile-verify-error','backup-remove-error')
   if($mode -in @('app-stop-error','profile-remove-error','profile-copy-error','profile-partial-copy-error','profile-mismatch')){
    Require (-not $restored -and (Test-Path (Join-Path $backup 'original.txt'))) "$mode did not retain original backup safely"
   }else{Require $restored "$mode did not restore profile"}
   if($shouldRetainBackup){Require ((Test-Path (Join-Path $backup 'original.txt')) -and [IO.File]::ReadAllText((Join-Path $backup 'original.txt')) -ceq 'original-profile') "$mode destroyed unverified backup"}
   Require ([Environment]::GetEnvironmentVariable($envA,'Process') -ceq $envBefore[$envA]) "$mode skipped first environment restoration"
   Require ([Environment]::GetEnvironmentVariable($envB,'Process') -ceq $envBefore[$envB]) "$mode skipped independent environment restoration"
   Require ($script:runReads -gt 0) "$mode skipped Run verification"
   if($mode -ne 'run-write-error'){Require ($registry.HomeDeck -ceq $runBefore) "$mode did not restore Run"}
   Require ($registry.Other -eq 'unrelated-value') "$mode touched unrelated registry value"
   Require ($stopAttempts.Contains(99)) "$mode skipped app stop"
   if($mode -ne 'unknown-image'){Require ($stopAttempts.Contains(101) -and $stopAttempts.Contains(102)) "$mode skipped independent owned counter stops"}
   Require (@($stopAttempts | Where-Object {$_ -notin @(99,101,102)}).Count -eq 0) 'Unrelated process stopped'
   Require ([IO.File]::ReadAllText($canary) -eq 'preserve-unrelated') 'Unrelated file changed'
   Require ($transcriptAttempts -eq 1) "$mode skipped transcript cleanup"
   Require (-not $cleanupError) "$mode escaped finally before independent attempts finished"
   $finalError=$null
   try{Assert-FocusSmokeResult $primaryFailure $cleanupState}catch{$finalError=$_}
   if($mode -eq 'late-loss'){
    Require ($cleanupState.TraceRead -and $cleanupState.Trace[0] -eq '123 healthy trace') 'Verified prior trace was discarded on terminal loss'
    Require ([IO.File]::ReadAllText((Join-Path $case 'smoke-library-launch/focus-trace.txt')).Contains('123 healthy trace')) 'Verified copy was not retained as evidence'
   }
   if($mode -eq 'late-restart'){
    Require ($cleanupState.TraceRead -and $failures.Contains('cleanup no restarts')) 'Late restart did not reach the original assertion'
   }
   if($mode -eq 'late-benign'){
    Require ($cleanupState.Trace[-1] -eq '124 healthy Dart completion') 'Healthy terminal tail was omitted'
   }
   if($mode -in @('success','no-original-profile','environment-absent','run-property-absent','late-benign')){
    Require (-not $finalError -and $failures.Count -eq 0) 'Success failed'
    Require (-not (Test-Path $fixtureRoot) -and -not (Test-Path $backup)) 'Successful owned cleanup incomplete'
   }else{
    Require ($null -ne $finalError) "$mode cleanup failure was hidden"
    if($mode -eq 'restart-evidence'){
     Require ($cleanupState.TraceRead -and $failures.Contains('cleanup no restarts')) 'Genuine restart evidence was not rejected'
    }
    if($primaryFailure){
     Require ([object]::ReferenceEquals($finalError.Exception.InnerExceptions[0],$primaryFailure.Exception)) 'Original exception not preserved'
     if($mode -eq 'assertion-and-diagnostics'){
      Require ($failures.Contains('ORIGINAL assertion') -and "$finalError" -match 'ORIGINAL assertion') 'Original assertion lost when logging failed'
     }else{Require ("$finalError" -match 'ORIGINAL main failure') 'Original failure masked'}
    }
    if($mode -eq 'primary-and-diagnostics'){
     Require ("$finalError" -match 'trace read' -and "$finalError" -match 'logging') 'Cleanup failures lost when logging failed'
     Require ($fallbackOutput.ToString() -match 'CLEANUP FAIL: cleanup logging') 'Fallback reporting missing when logger failed'
    }
   }
   $results.Add($mode)
   Write-Host "FOCUS_CLEANUP_CASE PASS $mode"
  } finally {
   [Environment]::SetEnvironmentVariable($envA,$null,'Process');[Environment]::SetEnvironmentVariable($envB,$null,'Process')
   Pop-Location
  }
 }
} finally {
 [Console]::SetError($savedErrorWriter)
 $fallbackOutput.Dispose()
 Microsoft.PowerShell.Management\Remove-Item -LiteralPath $outer -Recurse -Force
}
Write-Host ("FOCUS_CLEANUP_TEST PASS ({0} actual-cleanup fault scenarios; synthetic profiles and mocked processes/registry)" -f $results.Count)
