param([Parameter(Mandatory)][string]$CaseFile)
$ErrorActionPreference='Stop'
$config=Get-Content $CaseFile -Raw|ConvertFrom-Json
$out=$config.output
trap { @{status='client-trap';error_type=$_.Exception.GetType().FullName;message=$_.Exception.Message;pixels='none';matched_trials=$false}|ConvertTo-Json|Set-Content (Join-Path $out 'client-error.json');break }
. (Join-Path $PSScriptRoot 'lifecycle.ps1')
. (Join-Path $PSScriptRoot '..\native_trace_acceptance.ps1')
Add-Type -AssemblyName UIAutomationClient,UIAutomationTypes,System.Windows.Forms
Add-Type -Path (Join-Path $PSScriptRoot 'MetadataResize.cs')
Add-Type @'
using System;using System.Runtime.InteropServices;
public static class QualificationWindow {
 [DllImport("user32.dll")]public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")]public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")]public static extern IntPtr SetFocus(IntPtr h);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)]public static extern IntPtr CreateWindowEx(int ex,string cls,string title,uint style,int x,int y,int w,int height,IntPtr parent,IntPtr menu,IntPtr instance,IntPtr param);
 [DllImport("user32.dll")]public static extern bool DestroyWindow(IntPtr h);
}
'@
$result=[ordered]@{status='started';revision=$config.revision;mode=$config.mode;recent=$config.recent;matched_resize_trials=$false;pixels='none';presentation='unobserved';checks=@()}
$process=$null;$record=$null;$terminal=$null;$session=$null;$helper=[IntPtr]::Zero;$created=$false
$profile=Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$nonce=$config.nonce;$marker=Join-Path $profile '.resize-qualification-owned'
$trace=Join-Path $out 'temp\homedeck-m63-scan-trace.txt'
try{
 if(Test-Path $profile){throw 'Existing support directory: isolation unavailable'}
 $key=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Run')
 try{if($key -and $null -ne $key.GetValue('HomeDeck',$null)){throw 'Existing HomeDeck autostart: isolation unavailable'}}finally{if($key){$key.Dispose()}}
 foreach($file in $config.bundle){if((Get-FileHash $file.path).Hash -ne $file.sha256){throw 'Frozen release bundle changed'}}
 $result.bundle_files_verified=@($config.bundle).Count
 $hash=(Get-FileHash $config.exe).Hash;if($hash -ne $config.exe_hash){throw 'Qualified build hash changed'}
 @{pid=$null;profile=$profile;nonce=$nonce}|ConvertTo-Json|Set-Content (Join-Path $out 'ownership.json')
 New-Item -ItemType Directory $profile|Out-Null;$created=$true;[IO.File]::WriteAllText($marker,$nonce)
 New-Item -ItemType Directory (Join-Path $out 'temp')|Out-Null
 $apps=@(foreach($i in 1..30){@{id="app-$i";displayName=('Resize Game {0:D2}' -f $i);position=$i-1;kind='native';targets=@{}}})
 $pins=@(1..24|ForEach-Object{"app-$_"})
 $library=@{version=1;apps=$apps;layout=@{orderedIds=@(1..30|ForEach-Object{"app-$_"})};home=@{slots=$pins};layoutSelection='standard';startPage='home';showJumpBack=$true;audio=@{musicEnabled=$false;uiClicksEnabled=$false};window=@{startAtSignIn=$false;fullscreenOnLaunch=$false;restoreOnExit=$false}}
 [IO.File]::WriteAllText((Join-Path $profile 'library.json'),($library|ConvertTo-Json -Depth 12))
 $entries=@();if($config.recent){$entries=@(@{id='app-15';name='Resize Game 15';launchedAt=[DateTime]::UtcNow.AddMinutes(-1).ToString('o');launches=1})}
 [IO.File]::WriteAllText((Join-Path $profile 'recents.json'),(@{version=1;entries=$entries}|ConvertTo-Json -Depth 6))
 $psi=New-Object Diagnostics.ProcessStartInfo;$psi.FileName=$config.exe;$psi.WorkingDirectory=Split-Path $config.exe;$psi.UseShellExecute=$false
 Set-IsolatedChildEnvironment $psi
 $psi.EnvironmentVariables['HOMEDECK_SKIP_FIRST_RUN']='1';$psi.EnvironmentVariables['HOMEDECK_STORES_FIXTURE_ONLY']='1'
 $psi.EnvironmentVariables['TEMP']=Join-Path $out 'temp';$psi.EnvironmentVariables['TMP']=Join-Path $out 'temp'
 if($config.mode -eq '1'){$psi.EnvironmentVariables['HOMEDECK_RESIZE_DIAGNOSTICS']='1'}
 $result.child_diagnostic_environment=if($psi.EnvironmentVariables.ContainsKey('HOMEDECK_RESIZE_DIAGNOSTICS')){'1'}else{'absent'}
 $process=[Diagnostics.Process]::Start($psi)
 $record=New-OwnedRecord $process $config.exe $hash
 # Persist ownership immediately for supervisor recovery, before UIA or any gate.
 @{pid=$record.Pid;ticks=$record.Ticks;exe=$record.Exe;hash=$record.Hash;profile=$profile;nonce=$nonce}|ConvertTo-Json|Set-Content (Join-Path $out 'ownership.json')
 if(-not $process.WaitForInputIdle(10000)){throw 'Input idle unavailable'}
 $deadline=[DateTime]::UtcNow.AddSeconds(15)
 do{$process.Refresh();$hwnd=$process.MainWindowHandle;if($hwnd -ne [IntPtr]::Zero){break};[Threading.Thread]::Sleep(20)}while([DateTime]::UtcNow -lt $deadline)
 if($hwnd -eq [IntPtr]::Zero){throw 'Owned HWND missing'}
 Assert-Owned $record
 [void][QualificationWindow]::SetForegroundWindow($hwnd)
 function Foreground {Assert-Owned $record;if([QualificationWindow]::GetForegroundWindow() -ne $hwnd){throw 'Foreign foreground'}}
 Foreground
 $root=[Windows.Automation.AutomationElement]::FromHandle($hwnd)
 if($root.Current.ProcessId -ne $record.Pid){throw 'Foreign UIA root'}
 function Peer([string]$id){Foreground;$cond=New-Object Windows.Automation.PropertyCondition([Windows.Automation.AutomationElement]::AutomationIdProperty,$id);$found=$root.FindFirst([Windows.Automation.TreeScope]::Descendants,$cond);if($found -and $found.Current.ProcessId -ne $record.Pid){throw 'Foreign peer'};return $found}
 function Name([string]$id){$el=Peer $id;if($el){return [string]$el.Current.Name};return ''}
 function WaitGate([scriptblock]$gate,[int]$ms=5000){$until=[DateTime]::UtcNow.AddMilliseconds($ms);do{Foreground;if(& $gate){return};[Threading.Thread]::Sleep(20)}while([DateTime]::UtcNow -lt $until);throw 'Live gate failed'}
 function InvokePeer([string]$id){$el=Peer $id;if(-not $el){throw 'Invoke peer unavailable'};$el.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()}
 $homeExpected=@(0..23|ForEach-Object{"${_}:app-$($_+1)"}) -join '|'
 WaitGate {(Name 'home-edit-state') -match '^edit=off picked=none focus=__homedeck_nowplaying__ page=0 .*layout=standard ' -and (Name 'home-edit-state').EndsWith('home='+$homeExpected)} 15000
 if(-not(Peer 'home-edit-button')){throw 'Original pencil peer missing'}
 WaitGate {if($config.recent){(Name 'jump-back-state') -eq 'count=1 focus=none order=Resize Game 15'}else{(Name 'recents-state') -eq 'count=0 first='}}
 $result.checks+='live Home 24 pins/NowPlaying and recents qualification'
 if(-not (Read-HdNativeTraceStatus $hwnd).Session.StartsWith(([string]$record.Pid)+'-')){throw 'Foreign trace session'}
 $terminal=Open-HdTerminalTrace -Path $trace -Window $hwnd
 $session=[ResizeMetadata.NativeSession]::new($record.Pid,$record.Ticks,$record.Exe,$hwnd.ToInt64())
 $readBegin=[Diagnostics.Stopwatch]::GetTimestamp();$a=$session.Read();$b=$session.Read();$result.guard_read_ticks=[Diagnostics.Stopwatch]::GetTimestamp()-$readBegin;$result.qpf=[Diagnostics.Stopwatch]::Frequency;$result.interop_before=$a;$result.interop_after=$b;if([ResizeMetadata.Qualification]::Reject($a,$b,$false) -ne 'coherent-metadata-only'){throw 'Native ownership/focus/bounds qualification failed'}
 $result.checks+='native positive ownership and unique child'
 foreach($wrong in @(@($record.Pid,0,$record.Exe,$hwnd.ToInt64()),@($record.Pid,$record.Ticks,$record.Exe,0),@($PID,0,$record.Exe,$hwnd.ToInt64()))){
  $rejected=$false;try{$bad=[ResizeMetadata.NativeSession]::new([int]$wrong[0],[long]$wrong[1],[string]$wrong[2],[long]$wrong[3]);$bad.Dispose()}catch{$rejected=$true};if(-not $rejected){throw 'Wrong ownership accepted'}
 }
 $session.Dispose();if($session.Read().Nonce){throw 'Missing nonce accepted'}
 $session=[ResizeMetadata.NativeSession]::new($record.Pid,$record.Ticks,$record.Exe,$hwnd.ToInt64())
 $result.checks+='wrong lifetime/PID/HWND and removed nonce rejected'
 $result.unexercised_capabilities=@('same-PID HWND recycling beyond removed nonce','focus-only loss with unchanged foreground','sampling/resize loop and DPI-awareness transition')
 # The original one-Up route, never retried or repaired. Keep the 400ms key boundary.
 Foreground;[Windows.Forms.SendKeys]::SendWait('{UP}');[Threading.Thread]::Sleep(400)
 $expected=if($config.recent){'focus=strip:app-15 '}else{'focus=pencil '}
 WaitGate {(Name 'home-edit-state').Contains($expected)}
 $result.checks+='original single Up gate'
 InvokePeer 'library-open';WaitGate {$null -ne (Peer 'library-folder-open')};InvokePeer 'library-folder-open'
 WaitGate {(Name 'library-folder-page') -match 'games \d+-\d+ of 30(?:,|$)'}
 $result.library=Name 'library-folder-page';$result.checks+='live UIA folder total 30'
 if((Read-HdNativeTraceStatus $hwnd).Dispatches -ne 0){throw 'Unexpected dispatch'}
 # A synthetic helper window is the only foreign-foreground control. No pixels.
 $helper=[QualificationWindow]::CreateWindowEx(0,'STATIC','Owned qualification helper',0x10CF0000,30,30,160,100,[IntPtr]::Zero,[IntPtr]::Zero,[IntPtr]::Zero,[IntPtr]::Zero)
 if($helper -eq [IntPtr]::Zero){throw 'Synthetic foreground helper unavailable'}
 [void][QualificationWindow]::SetForegroundWindow($helper);[void][QualificationWindow]::SetFocus($helper)
 if([QualificationWindow]::GetForegroundWindow() -ne $helper){throw 'Unsupported foreign-foreground negative control'}
 if($session.Read().Foreground){throw 'Foreign foreground accepted'}
 $result.checks+='real synthetic foreign-foreground rejected; no resume or focus repair'
 # Graceful exit first. Retained ledger proves final trace after exit, not cached UIA.
 Stop-Owned $record
 if($session.Read().Identity){throw 'Exited lifetime accepted'}
 $lines=@(Complete-HdTerminalTrace -Path $trace -Terminal $terminal)
 $finalLedger=Read-HdTerminalStatus $terminal
 if($finalLedger.Dispatches -ne 0 -or $finalLedger.Accepted -lt 1){throw 'Dispatch or unqualified native producer after exit'}
 $resize=@($lines|Where-Object{$_ -match ' resize_(native|dart|raster) '})
 $dart=@($lines|Where-Object{$_ -match ' resize_dart stage=post_frame '})
 if($config.mode -eq '1' -and $dart.Count -eq 0){throw 'Unsupported diagnostic-on runtime marker'}
 if($config.mode -eq '0' -and $resize.Count -ne 0){throw 'Diagnostic-off emitted resize records'}
 $result.trace_complete=$true;
 $result.resize_records=$resize.Count;$result.dart_postframes=$dart.Count;$result.terminal=Read-HdTerminalStatus $terminal
 $result.checks+='complete post-exit ledger, zero dispatch, actual child mode'
 $result.status='qualified-lifecycle-only'
}catch{$result.status='failed-closed';$result.error_type=$_.Exception.GetType().Name;$result.error=$_.Exception.Message;throw}
finally{
 if($session){$session.Dispose()}
 if($helper -ne [IntPtr]::Zero){[void][QualificationWindow]::DestroyWindow($helper)}
 try{if($record -and -not $record.Process.HasExited){if(-not $terminal -and $hwnd -ne [IntPtr]::Zero){try{$terminal=Open-HdTerminalTrace -Path $trace -Window $hwnd}catch{$result.trace_acquisition='unavailable'}};Stop-Owned $record};if($terminal -and $record.Process.HasExited -and -not $result.trace_complete){$null=Complete-HdTerminalTrace -Path $trace -Terminal $terminal;$result.trace_complete=$true}}catch{$result.cleanup_error='owned process cleanup failed'}
 if($terminal){Close-HdTerminalTrace $terminal}
 $key=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Run');try{if($key -and $null -ne $key.GetValue('HomeDeck',$null)){$result.status='failed-closed';$result.registry_cleanup='unexpected-value-not-deleted'}else{$result.registry_cleanup='unchanged-absent'}}finally{if($key){$key.Dispose()}}
 if($created -and (Test-Path $marker) -and (Get-Content $marker -Raw) -eq $nonce -and (-not $record -or $record.Process.HasExited)){Remove-Item -LiteralPath $profile -Recurse -Force;$result.profile_cleanup='verified-marker-owned'}else{$result.profile_cleanup='not-qualified';if($created){$result.status='failed-closed'}}
 $result|ConvertTo-Json -Depth 10|Set-Content (Join-Path $out 'result.json')
}

if($result.status -ne 'qualified-lifecycle-only' -or $result.cleanup_error -or -not $result.trace_complete){exit 1}
