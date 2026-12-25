# Standalone baseline diagnostic probe; never invoke/modify the #116 smoke.
[CmdletBinding()]
param(
 [string]$Exe,
 [ValidateSet('Chrome','Edit','Strip')][string]$Surface='Chrome',
 [ValidateSet('OriginalUp','SetFocusNowPlaying','SetFocusGame','Tab','ShiftTab')][string]$Action='OriginalUp',
 [string]$OutputRoot,
 [switch]$ValidateOnly,
 [switch]$QualifyOnly,
 [switch]$ThroughEnter
)
$ErrorActionPreference='Stop'
if($ThroughEnter -and ($Surface -ne 'Chrome' -or $Action -ne 'OriginalUp' -or $QualifyOnly)){throw 'ThroughEnter requires original Chrome route and no qualification switch'}
$script:Result=[ordered]@{surface=$Surface;action=$Action;platform='unsupported';startup='not-run';original_up='not-run';instrumentation='unknown';capability='unknown';action_result='not-run';dispatches_before=$null;dispatches_after=$null}
$ids=@('focus-fixture-alpha','focus-fixture-bravo','focus-fixture-charlie')
$apps=@(for($i=0;$i -lt 3;$i++){[ordered]@{id=$ids[$i];displayName=@('Focus Game Alpha','Focus Game Bravo','Focus Game Charlie')[$i];position=$i;kind='native';targets=@{}}})
$fixture=[ordered]@{version=1;apps=$apps;layout=@{orderedIds=$ids};home=@{slots=$ids};startPage='home';layoutSelection='standard';showJumpBack=$true;window=@{startAtSignIn=$false;fullscreen=$false;borderless=$false;fullscreenOnLaunch=$false;restoreOnExit=$false};audio=@{musicEnabled=$false;uiClicksEnabled=$false}}
if($ValidateOnly){
 [ordered]@{schema='homedeck-focus-harness-v1';surface=$Surface;action=$Action;fixture=$fixture;recents_seeded=($Surface -eq 'Strip');launch_targets=0;startup_requires='instrumented isolated profile';inputs=@(if($QualifyOnly){}elseif($Action -eq 'OriginalUp'){'UP';if($ThroughEnter){'ENTER'}}elseif($Surface -eq 'Edit'){'UP';'ENTER';'UP';$Action}else{'UP';$Action})}|ConvertTo-Json -Depth 12
 return
}
if([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT){$script:Result.capability='UnsupportedPlatform';$script:Result|ConvertTo-Json;exit 3}
if($PSVersionTable.PSEdition -ne 'Desktop' -or [Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA'){$script:Result.capability='UnsupportedDriverRuntime: use Windows PowerShell 5.1 STA';$script:Result|ConvertTo-Json;exit 3}
if(-not $Exe){throw 'Provide the locally built diagnostic executable'}
$Exe=(Resolve-Path $Exe).Path
# Refuse an unpatched binary before it can read a real profile. AOT marker is
# structural evidence only: missing markers are unsupported, not focus FAIL.
$appSo=Join-Path (Split-Path $Exe) 'data\app.so'
if(-not(Test-Path $appSo)){$script:Result.instrumentation='UnsupportedInstrumentation';$script:Result.capability='UnsupportedBuild';$script:Result.error_code='MissingAot';$script:Result|ConvertTo-Json;exit 3}
$aotText=[Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($appSo))
$nativeText=[Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($Exe))
if(-not $aotText.Contains('homedeck-focus-fixture-v1') -or -not $aotText.Contains('Isolated focus fixture profile required') -or -not $nativeText.Contains('focusDiagnosticEvent')){$script:Result.instrumentation='UnsupportedInstrumentation';$script:Result.capability='UnsupportedBuild';$script:Result.error_code='MissingIsolationBootstrap';$script:Result|ConvertTo-Json;exit 3}
$aotText=$null;$nativeText=$null
if(-not $OutputRoot){$OutputRoot=Join-Path ([IO.Path]::GetTempPath()) ('hd-focus-probe-'+[guid]::NewGuid().ToString('N'))}
$OutputRoot=[IO.Path]::GetFullPath($OutputRoot)
if(Test-Path $OutputRoot){throw 'OutputRoot must be new; existing profiles are never reused'}
New-Item -ItemType Directory -Path $OutputRoot|Out-Null
$profile=Join-Path $OutputRoot 'profile';$temp=Join-Path $OutputRoot 'temp'
New-Item -ItemType Directory -Path $profile,$temp|Out-Null
[IO.File]::WriteAllText((Join-Path $profile '.homedeck-focus-fixture'),'homedeck-focus-fixture-v1')
[IO.File]::WriteAllText((Join-Path $profile 'library.json'),($fixture|ConvertTo-Json -Depth 12))
$recentEntries=@()
if($Surface -eq 'Strip'){$recentEntries=@(@{id=$ids[0];name='Focus Game Alpha';launchedAt=[DateTime]::UtcNow.AddMinutes(-1).ToString('o');endedAt=[DateTime]::UtcNow.ToString('o');launches=1})}
[IO.File]::WriteAllText((Join-Path $profile 'recents.json'),(@{version=1;entries=$recentEntries}|ConvertTo-Json -Depth 6))
try {
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Windows.Forms
Add-Type -ReferencedAssemblies @('System.dll','UIAutomationClient.dll','UIAutomationTypes.dll') -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Threading;
using System.Windows.Automation;
public static class HdFocusProbe {
 [DllImport("user32.dll")]public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")]public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")]public static extern short GetAsyncKeyState(int key);
 public static AutoResetEvent Changed=new AutoResetEvent(false);
 public static AutomationPropertyChangedEventHandler Handler=(s,e)=>Changed.Set();
 public static StructureChangedEventHandler Structure=(s,e)=>Changed.Set();
 public static void Watch(AutomationElement root){Automation.AddStructureChangedEventHandler(root,TreeScope.Subtree,Structure);Automation.AddAutomationPropertyChangedEventHandler(root,TreeScope.Subtree,Handler,AutomationElement.NameProperty,AutomationElement.HasKeyboardFocusProperty);}
 public static void Unwatch(AutomationElement root){Automation.RemoveStructureChangedEventHandler(root,Structure);Automation.RemoveAutomationPropertyChangedEventHandler(root,Handler);}
}
'@
. (Join-Path $PSScriptRoot 'focus_trace_acceptance.ps1')
}catch{$script:Result.capability='UnsupportedDriverRuntime';$script:Result.error_code='DriverCompilationOrAssembly';$script:Result|ConvertTo-Json -Depth 8|Set-Content -Encoding UTF8 (Join-Path $OutputRoot 'result.json');$script:Result|ConvertTo-Json;exit 3}
$proc=$null;$root=$null;$watched=$false;$terminal=$null
try{
 $psi=New-Object Diagnostics.ProcessStartInfo
 $psi.FileName=$Exe;$psi.UseShellExecute=$false;$psi.WorkingDirectory=(Split-Path $Exe)
 foreach($name in @($psi.EnvironmentVariables.Keys)){if($name.StartsWith('HOMEDECK_',[StringComparison]::OrdinalIgnoreCase)){$psi.EnvironmentVariables.Remove($name)}}
 foreach($kv in @{HOMEDECK_FOCUS_DIAG='1';HOMEDECK_FOCUS_DIAG_ROOT=$profile;TEMP=$temp;TMP=$temp;HOMEDECK_SKIP_FIRST_RUN='1';HOMEDECK_STORES_FIXTURE_ONLY='1'}.GetEnumerator()){$psi.EnvironmentVariables[$kv.Key]=$kv.Value}
 $proc=[Diagnostics.Process]::Start($psi)
 @{pid=$proc.Id;start_ticks=$proc.StartTime.ToUniversalTime().Ticks;exe=$Exe}|ConvertTo-Json|Set-Content -Encoding UTF8 (Join-Path $OutputRoot 'owned-process.json')
 if(-not $proc.WaitForInputIdle(10000)){throw 'UnsupportedStartup: no input-idle event'}
 $proc.Refresh();$hwnd=$proc.MainWindowHandle
 if($hwnd -eq [IntPtr]::Zero){throw 'UnsupportedStartup: no top-level HWND'}
 $root=[Windows.Automation.AutomationElement]::FromHandle($hwnd)
 if($root.Current.ProcessId -ne $proc.Id){throw 'BlockedRootOwnership'}
 $script:Result.root_ownership='VERIFIED'
 [HdFocusProbe]::Watch($root);$watched=$true
 [void][HdFocusProbe]::SetForegroundWindow($hwnd)
 function OwnForeground {return [HdFocusProbe]::GetForegroundWindow() -eq $hwnd}
 function FindId([string]$id){$condition=New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::AutomationIdProperty,$id);return $root.FindFirst([Windows.Automation.TreeScope]::Descendants,$condition)}
 function PeerName([string]$id){$el=FindId $id;if($null -eq $el){return ''};return [string]$el.Current.Name}
 function WaitCondition([scriptblock]$predicate,[int]$milliseconds){
  $timer=[Diagnostics.Stopwatch]::StartNew()
  do{if(-not(OwnForeground)){throw 'BlockedForeground'};if(& $predicate){return $true};$remaining=$milliseconds-[int]$timer.ElapsedMilliseconds;if($remaining -le 0){return $false};[void][HdFocusProbe]::Changed.WaitOne($remaining)}while($true)
 }
 function SendNav([string]$key){if(-not(OwnForeground)){throw 'BlockedForeground: no input sent'};foreach($modifier in @(16,17,18,91,92)){if(([HdFocusProbe]::GetAsyncKeyState($modifier) -band 0x8000) -ne 0){throw 'BlockedModifiers: no input sent'}};[Windows.Forms.SendKeys]::SendWait($key)}
 function LaunchCount {$state=PeerName 'native-trace-state';if($state -match 'dispatches=(\d+)'){return [int]$Matches[1]};throw 'UnsupportedInstrumentation: missing native dispatch counter'}
 if(-not(OwnForeground)){throw 'BlockedForeground: no input sent'}
 $script:Result.platform='windows';$script:Result.startup=if(WaitCondition {(PeerName 'home-edit-state') -match '^edit=off picked=none focus=__homedeck_nowplaying__ page=0 pages=2 layout=standard home=0:focus-fixture-alpha\|1:focus-fixture-bravo\|2:focus-fixture-charlie$'} 15000){'PASS'}else{'FAIL'}
 if($script:Result.startup -ne 'PASS'){throw 'StartupPreconditionFailed'}
 $peerInventory=[ordered]@{}
 foreach($id in @('home-edit-state','home-edit-button','jump-back-state','native-trace-state')){$peer=FindId $id;$peerInventory[$id]=@{present=($null -ne $peer);focusable=if($peer){$peer.Current.IsKeyboardFocusable}else{$false}}}
 $script:Result.native_peers=$peerInventory
 $script:Result.pencil_peer=if($peerInventory['home-edit-button'].present){'PASS'}else{'FAIL'}
 if($script:Result.pencil_peer -ne 'PASS'){throw 'ExpectedPencilPeerMissing'}
 if($Surface -eq 'Strip' -and -not(WaitCondition {(PeerName 'jump-back-state') -eq 'count=1 focus=none order=Focus Game Alpha'} 15000)){throw 'SeededStripPreconditionFailed'}
 $script:Result.dispatches_before=LaunchCount
 if($QualifyOnly){
  $script:Result.capability='QualificationNoInput'
  $script:Result.action_result='NO_INPUT'
  $script:Result.final_state=PeerName 'home-edit-state'
 }else{
 SendNav '{UP}' # Exactly one tested Up: do not retry or heal a failure.
 # Match the existing smoke Key helper's 400ms post-key gate, using event
 # observation rather than a sleep. A transient Pencil before this is no PASS.
 $keyGate=[Diagnostics.Stopwatch]::StartNew()
 while($keyGate.ElapsedMilliseconds -lt 400){[void][HdFocusProbe]::Changed.WaitOne([Math]::Max(1,400-[int]$keyGate.ElapsedMilliseconds))}
 $wanted=if($Surface -eq 'Strip'){'focus=strip:focus-fixture-alpha '}else{'focus=pencil '}
 $reached=WaitCondition {(PeerName 'home-edit-state').Contains($wanted)} 5000
 $script:Result.original_up=if($reached){'PASS'}else{'FAIL'}
 if(-not $reached){throw 'OriginalSingleUpFailed: downstream action not attempted'}
 if($ThroughEnter){
  SendNav '{ENTER}'
  $enterGate=[Diagnostics.Stopwatch]::StartNew()
  while($enterGate.ElapsedMilliseconds -lt 400){[void][HdFocusProbe]::Changed.WaitOne([Math]::Max(1,400-[int]$enterGate.ElapsedMilliseconds))}
  $script:Result.original_enter=if(WaitCondition {(PeerName 'home-edit-state') -match '^edit=on '} 5000){'PASS'}else{'FAIL'}
  if($script:Result.original_enter -ne 'PASS'){throw 'OriginalSingleEnterFailed'}
  $script:Result.edit_bar_peers=if((FindId 'home-edit-done') -and (FindId 'home-edit-remove')){'PASS'}else{'FAIL'}
  if($script:Result.edit_bar_peers -ne 'PASS'){throw 'OriginalEditBarPeersMissing'}
 }
 if($Surface -eq 'Edit' -and $Action -ne 'OriginalUp'){
  SendNav '{ENTER}'
  if(-not(WaitCondition {(PeerName 'home-edit-state') -match '^edit=on '} 5000)){throw 'EditEntryFailed'}
  SendNav '{UP}'
  if(-not(WaitCondition {(PeerName 'home-edit-state').Contains('focus=bar:done ')} 5000)){throw 'EditBarEntryFailed'}
 }
 $before=PeerName 'home-edit-state'
 $all=$root.FindAll([Windows.Automation.TreeScope]::Descendants,[Windows.Automation.Condition]::TrueCondition)
 $np=@();$game=@()
 foreach($el in $all){
  $current=$el.Current
  if($current.ProcessId -ne $proc.Id){continue}
  if($current.Name -like 'Now playing *' -and $current.ControlType -eq [Windows.Automation.ControlType]::Button){$np+=,$el}
  if($current.Name -eq 'Focus Game Alpha' -and $current.ControlType -eq [Windows.Automation.ControlType]::Button){$game+=,$el}
 }
 $inventory=[ordered]@{now_playing_count=$np.Count;game_count=$game.Count;now_playing=@($np|Select-Object -First 8|ForEach-Object{@{focusable=$_.Current.IsKeyboardFocusable;enabled=$_.Current.IsEnabled;offscreen=$_.Current.IsOffscreen}});game=@($game|Select-Object -First 8|ForEach-Object{@{focusable=$_.Current.IsKeyboardFocusable;enabled=$_.Current.IsEnabled;offscreen=$_.Current.IsOffscreen}})}
 $inventory|ConvertTo-Json -Depth 8|Set-Content -Encoding UTF8 (Join-Path $OutputRoot 'target-capabilities.json')
 if((PeerName 'home-edit-state') -ne $before){$script:Result.action_result='FAIL';throw 'OwnerLostBeforeAction'}
 if($Action -like 'SetFocus*'){
  $candidates=if($Action -eq 'SetFocusGame'){@($game)}else{@($np)}
  if($candidates.Count -ne 1){$script:Result.capability='UnsupportedTarget: absent or ambiguous Flutter node'}
  elseif(-not $candidates[0].Current.IsKeyboardFocusable -or -not $candidates[0].Current.IsEnabled -or $candidates[0].Current.IsOffscreen){$script:Result.capability='UnsupportedSetFocusCapability'}
  else{
   if(-not(OwnForeground)){throw 'BlockedForeground: no SetFocus sent'}
   $script:Result.request_utc=[DateTime]::UtcNow.ToString('o')
   try{$candidates[0].SetFocus();$script:Result.capability='SetFocusAccepted'}catch [Windows.Automation.ElementNotAvailableException]{$script:Result.capability='UnsupportedStaleProvider'}catch [InvalidOperationException]{$script:Result.capability='UnsupportedSetFocusProvider'}catch [Runtime.InteropServices.COMException]{$script:Result.capability='UnsupportedSetFocusProviderError';$script:Result.provider_hresult=$_.Exception.HResult}
   if($script:Result.capability -eq 'SetFocusAccepted'){
    $expected=if($Action -eq 'SetFocusGame'){'focus=focus-fixture-alpha '}else{'focus=__homedeck_nowplaying__ '}
    $script:Result.uia_has_keyboard_focus_immediate=$candidates[0].Current.HasKeyboardFocus
    $script:Result.action_result=if(WaitCondition {(PeerName 'home-edit-state').Contains($expected)} 5000){'PASS'}else{'FAIL'}
   }
  }
 }elseif($Action -eq 'Tab' -or $Action -eq 'ShiftTab'){
  $script:Result.request_utc=[DateTime]::UtcNow.ToString('o')
  SendNav $(if($Action -eq 'Tab'){'{TAB}'}else{'+{TAB}'})
  # Observe one real traversal, never force a requested destination with extra keys.
  $expected=if($Action -eq 'Tab'){if($Surface -eq 'Edit'){'focus=__homedeck_nowplaying__ '}else{'focus=focus-fixture-alpha '}}else{if($Surface -eq 'Chrome'){'focus=pencil '}elseif($Surface -eq 'Edit'){'focus=bar:done '}else{'focus=strip:focus-fixture-alpha '}}
  $script:Result.capability='TraversalSent'
  $script:Result.action_result=if(WaitCondition {(PeerName 'home-edit-state').Contains($expected)} 5000){'PASS'}else{'FAIL'}
 }else{$script:Result.capability='OriginalRouteOnly';$script:Result.action_result='OBSERVED'}
 $script:Result.dispatches_after=LaunchCount
 if($script:Result.dispatches_after -ne $script:Result.dispatches_before){throw 'UnexpectedLaunchDispatch'}
 $script:Result.final_state=PeerName 'home-edit-state'
 if(OwnForeground){
  $focused=[Windows.Automation.AutomationElement]::FocusedElement
  if($focused -and $focused.Current.ProcessId -eq $proc.Id){
   $script:Result.physical_focus=if($focused.Current.Name -like 'Now playing *'){'now-playing'}elseif($focused.Current.Name -eq 'Focus Game Alpha'){'game'}else{'home-other'}
  }else{$script:Result.physical_focus='unavailable'}
 }
 }
}catch{$script:Result.error_code=if($_.Exception.Message -match '^[A-Za-z]+'){$Matches[0]}else{'ProbeException'};if($null -eq $script:Result.final_state -and $root){try{if(-not(OwnForeground)){throw 'BlockedForeground'};$script:Result.final_state=PeerName 'home-edit-state'}catch{}}}
finally{
 if($root){
  try{
   if(-not(OwnForeground)){throw 'BlockedForeground'}
   $script:Result.dispatches_after=LaunchCount
   $trace=Join-Path $temp 'homedeck-m63-scan-trace.txt'
   $complete=@(Get-HdCompleteTrace -Path $trace -Window $hwnd)
   $terminal=Open-HdTerminalTrace -Path $trace -Window $hwnd
   $script:Result.trace_completeness='VERIFIED'
   $script:FocusVerifiedTraceReceipt|ConvertTo-Json|Set-Content -Encoding UTF8 (Join-Path $OutputRoot 'trace-status.json')
   $committed=New-Object System.Collections.Generic.List[string]
   for($i=0;$i -lt $complete.Count-1;$i++){if($complete[$i] -match '^\d+ focus_diag '){$committed.Add($complete[$i]);if($complete[$i+1] -match '^\d+ native_trace_commit '){$committed.Add($complete[$i+1])}}}
   $committed|Set-Content -Encoding UTF8 (Join-Path $OutputRoot 'focus-diag-commits.log')
   $lines=@($complete|Where-Object{$_ -match '^\d+ focus_diag '})
   $lines|Set-Content -Encoding UTF8 (Join-Path $OutputRoot 'focus-diag.log')
   $hasNative=@($lines|Where-Object{$_ -match 'source=native_nudge '}).Count -gt 0
   $hasDart=@($lines|Where-Object{$_ -match 'source=dart event=(nudge|frame) '}).Count -gt 0
   $script:Result.child_observer=if(@($lines|Where-Object{$_ -match ' child_observer=1$'}).Count -gt 0){'ATTACHED'}else{'UNVERIFIED'}
   $script:Result.child_observer_errors=@($lines|Where-Object{$_ -match ' child_errors=1 '}).Count
   $script:Result.child_message_records=@($lines|Where-Object{$_ -match 'source=child_window '}).Count
   $script:Result.instrumentation=if(($hasNative -or $QualifyOnly) -and $hasDart){'AVAILABLE'}else{'UnsupportedInstrumentation'}
   if(@($lines|Where-Object{$_ -match 'focus_diag seq=2048 |dseq=1024 '}).Count -gt 0){$script:Result.instrumentation='SATURATED'}
  }catch{
   $script:Result.trace_completeness='UNVERIFIED';$script:Result.instrumentation='UnsupportedInstrumentation';$script:Result.dispatches_after=$null
   $partial=Join-Path $temp 'homedeck-m63-scan-trace.txt'
   if(Test-Path $partial){try{@(Get-Content $partial|Where-Object{$_ -match '^\d+ focus_diag '})|Set-Content -Encoding UTF8 (Join-Path $OutputRoot 'focus-diag-partial.log')}catch{}}
  }
 }
 if($watched){try{[HdFocusProbe]::Unwatch($root);$script:Result.unwatch='VERIFIED'}catch{$script:Result.cleanup_unwatch='FAILED'}}
 if($proc){try{
  $owned=Get-Content (Join-Path $OutputRoot 'owned-process.json') -Raw|ConvertFrom-Json
  if(-not $proc.HasExited){
   if($proc.Id -ne [int]$owned.pid -or $proc.StartTime.ToUniversalTime().Ticks -ne [long]$owned.start_ticks -or -not [string]::Equals($proc.MainModule.FileName,$Exe,[StringComparison]::OrdinalIgnoreCase)){throw 'OwnedIdentityMismatch'}
   $proc.Kill()
   if(-not $proc.WaitForExit(5000)){throw 'OwnedChildStillRunning'}
  }
  $script:Result.process_exit='VERIFIED'
  if($terminal){
   $final=@(Complete-HdTerminalTrace -Path $trace -Terminal $terminal)
   $status=Read-HdTerminalStatus $terminal
   $script:Result.terminal_dispatches=$status.Dispatches
   $script:Result.terminal_trace='VERIFIED'
   $status|ConvertTo-Json|Set-Content -Encoding UTF8 (Join-Path $OutputRoot 'terminal-status.json')
   @($final|Where-Object{$_ -match '^\d+ focus_diag '})|Set-Content -Encoding UTF8 (Join-Path $OutputRoot 'focus-diag.log')
  }else{throw 'TerminalReceiptMissing'}
 }catch{$script:Result.cleanup_process='FAILED';$script:Result.terminal_trace='UNVERIFIED';$script:Result.dispatches_after=$null}}
 Close-HdTerminalTrace $terminal
 if(Test-Path $temp){try{Remove-Item -LiteralPath $temp -Recurse -Force;$script:Result.temp_removed='VERIFIED'}catch{$script:Result.cleanup_temp='FAILED'}}
 $script:Result|ConvertTo-Json -Depth 8|Set-Content -Encoding UTF8 (Join-Path $OutputRoot 'result.json')
 $script:Result|ConvertTo-Json -Depth 8
}
if($script:Result.pencil_peer -eq 'FAIL' -or $script:Result.original_up -eq 'FAIL' -or $script:Result.original_enter -eq 'FAIL' -or $script:Result.edit_bar_peers -eq 'FAIL' -or $script:Result.action_result -eq 'FAIL' -or ($null -ne $script:Result.dispatches_after -and $script:Result.dispatches_after -ne $script:Result.dispatches_before)){exit 1}
if($script:Result.cleanup_unwatch -or $script:Result.cleanup_process -or $script:Result.cleanup_temp){exit 3}
if($script:Result.instrumentation -ne 'AVAILABLE' -or $script:Result.capability -like 'Unsupported*' -or $script:Result.error_code){exit 3}
