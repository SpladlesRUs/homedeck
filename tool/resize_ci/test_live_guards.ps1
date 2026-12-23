param([Parameter(Mandatory)][string]$Report,[string]$DiscoverySetup='Baseline',[string]$UtilityHash,[string]$ManagementHash)
$ErrorActionPreference='Stop'
[IO.File]::WriteAllText($Report,('{"status":"entered","pid":'+$PID+',"pixels":"none","matched_trials":false}'))
# No cmdlets or JSON pipeline until checkpoints isolate the original interval.
$script:GuardBootstrapPath=[IO.Path]::Combine([IO.Path]::GetDirectoryName($Report),'child-bootstrap.txt')
function Boot([string]$stage){
 $bytes=[Text.Encoding]::UTF8.GetBytes($stage+' pid='+$PID+"`n")
 $f=[IO.FileStream]::new($script:GuardBootstrapPath,[IO.FileMode]::Append,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite,4096,[IO.FileOptions]::WriteThrough)
 try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
}
$setupApplied='Baseline'
if($DiscoverySetup -eq 'TrustedNone'){
 Boot 'before-trusted-setup'
 . ([IO.Path]::Combine($PSScriptRoot,'trusted-guard-setup.ps1'))
 $setupReceipt=Initialize-TrustedGuard $UtilityHash $ManagementHash
 if($setupReceipt.status -ne 'applied' -or $setupReceipt.policy -ne 'None'){throw 'Setup not applied'}
 [IO.File]::WriteAllText([IO.Path]::Combine([IO.Path]::GetDirectoryName($Report),'discovery-setup.json'),($setupReceipt|Microsoft.PowerShell.Utility\ConvertTo-Json -Depth 6))
 $setupApplied='TrustedNone';Boot 'after-trusted-setup'
}elseif($DiscoverySetup -ne 'Baseline'){throw 'Unsupported discovery setup'}
Boot 'before-helper-joinpath'
$helper=Join-Path $PSScriptRoot 'guard-receipts.ps1'
Boot 'after-helper-joinpath'
Boot 'before-helper-load'
. $helper
Boot 'after-helper-load'
Boot 'before-event-path'
$events=Join-Path (Split-Path $Report) 'child-stages.jsonl'
Boot 'after-event-path'
Boot 'before-first-event'
Write-GuardReceipt $events 'child-entry'
Boot 'after-first-event'
trap { Write-GuardReceipt $events 'child-error' $_.Exception.GetType().Name;Write-GuardResult $Report @{status='failed-or-unsupported';error_type=$_.Exception.GetType().FullName;pixels='none';matched_trials=$false};break }
Write-GuardReceipt $events 'compile-metadata'
Add-Type -Path (Join-Path $PSScriptRoot 'MetadataResize.cs')
Write-GuardReceipt $events 'compile-metadata' 'returned'
Write-GuardReceipt $events 'compile-window-interop'
Add-Type @'
using System;using System.Runtime.InteropServices;
public static class SyntheticGuards {
 [UnmanagedFunctionPointer(CallingConvention.Winapi)]public delegate IntPtr Proc(IntPtr h,uint m,IntPtr w,IntPtr l);
 [StructLayout(LayoutKind.Sequential,CharSet=CharSet.Unicode)]public struct WC{public uint style;public Proc proc;public int cls,win;public IntPtr instance,icon,cursor,brush;public string menu,name;}
 static Proc callback=DefWindowProc;
 [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern ushort RegisterClass(ref WC c);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern bool UnregisterClass(string name,IntPtr instance);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)]static extern IntPtr DefWindowProc(IntPtr h,uint m,IntPtr w,IntPtr l);
 [DllImport("user32.dll",CharSet=CharSet.Unicode)]public static extern IntPtr CreateWindowEx(int ex,string cls,string title,uint style,int x,int y,int w,int height,IntPtr parent,IntPtr menu,IntPtr instance,IntPtr param);
 [DllImport("user32.dll")]public static extern bool DestroyWindow(IntPtr h);
 [DllImport("user32.dll")]public static extern bool IsWindow(IntPtr h);
 [DllImport("user32.dll")]public static extern bool SetForegroundWindow(IntPtr h);
 [DllImport("user32.dll")]public static extern IntPtr GetForegroundWindow();
 [DllImport("user32.dll")]public static extern IntPtr SetFocus(IntPtr h);
 [DllImport("user32.dll")]public static extern IntPtr GetFocus();
 [DllImport("user32.dll")]public static extern IntPtr SetThreadDpiAwarenessContext(IntPtr c);
 [DllImport("user32.dll")]public static extern IntPtr GetThreadDpiAwarenessContext();
 [DllImport("user32.dll")]public static extern bool AreDpiAwarenessContextsEqual(IntPtr a,IntPtr b);
 public static void Register(){var c=new WC{proc=callback,name="FLUTTERVIEW"};if(RegisterClass(ref c)==0)throw new Exception("synthetic class unavailable");}
 public static bool Unregister(){return UnregisterClass("FLUTTERVIEW",IntPtr.Zero);}
}
'@
Write-GuardReceipt $events 'compile-window-interop' 'returned'
$root=[IntPtr]::Zero;$child=[IntPtr]::Zero;$probe=$null;$registered=$false
Write-GuardReceipt $events 'set-dpi'
$prior=[SyntheticGuards]::SetThreadDpiAwarenessContext([IntPtr](-4))
Write-GuardReceipt $events 'set-dpi' 'returned'
try{
 if($prior -eq [IntPtr]::Zero -or -not [SyntheticGuards]::AreDpiAwarenessContextsEqual([SyntheticGuards]::GetThreadDpiAwarenessContext(),[IntPtr](-4))){throw 'Unsupported PMv2 thread context'}
Write-GuardReceipt $events 'register-class'
 [SyntheticGuards]::Register();$registered=$true
Write-GuardReceipt $events 'register-class' 'returned'
Write-GuardReceipt $events 'create-root'
 $root=[SyntheticGuards]::CreateWindowEx(0,'STATIC','Owned guard control',([Convert]::ToUInt32('90000000',16)),40,40,200,100,[IntPtr]::Zero,[IntPtr]::Zero,[IntPtr]::Zero,[IntPtr]::Zero)
Write-GuardReceipt $events 'create-root' 'returned'
Write-GuardReceipt $events 'create-child'
 $child=[SyntheticGuards]::CreateWindowEx(0,'FLUTTERVIEW','',0x50000000,0,0,200,100,$root,[IntPtr]::Zero,[IntPtr]::Zero,[IntPtr]::Zero)
Write-GuardReceipt $events 'create-child' 'returned'
 if($root -eq [IntPtr]::Zero -or $child -eq [IntPtr]::Zero){throw 'Synthetic windows unavailable'}
Write-GuardReceipt $events 'foreground-and-focus'
 [void][SyntheticGuards]::SetForegroundWindow($root);[void][SyntheticGuards]::SetFocus($child)
Write-GuardReceipt $events 'foreground-and-focus' 'returned'
 $self=[Diagnostics.Process]::GetCurrentProcess()
Write-GuardReceipt $events 'create-probe'
 $probe=[ResizeMetadata.NativeSession]::new($PID,$self.StartTime.ToUniversalTime().Ticks,$self.MainModule.FileName,$root.ToInt64())
Write-GuardReceipt $events 'create-probe' 'returned'
Write-GuardReceipt $events 'read-positive'
 $a=$probe.Read();$b=$probe.Read()
Write-GuardReceipt $events 'read-positive' 'returned'
 if([ResizeMetadata.Qualification]::Reject($a,$b,$false) -ne 'coherent-metadata-only'){throw 'Synthetic positive guard unavailable'}
Write-GuardReceipt $events 'clear-focus'
 [void][SyntheticGuards]::SetFocus([IntPtr]::Zero)
Write-GuardReceipt $events 'clear-focus' 'returned'
 if([SyntheticGuards]::GetForegroundWindow() -ne $root -or [SyntheticGuards]::GetFocus() -ne [IntPtr]::Zero){throw 'Unsupported focus-only loss'}
Write-GuardReceipt $events 'read-focus-loss'
 $a=$probe.Read();$b=$probe.Read()
Write-GuardReceipt $events 'read-focus-loss' 'returned'
 if([ResizeMetadata.Qualification]::Reject($a,$b,$false) -ne 'foreign-focus'){throw 'Focus-only loss accepted'}
 'PASS live focus-only loss with unchanged foreground rejected per sample'
Write-GuardReceipt $events 'regain-focus'
 [void][SyntheticGuards]::SetFocus($child)
Write-GuardReceipt $events 'regain-focus' 'returned'
Write-GuardReceipt $events 'read-regain'
 if([ResizeMetadata.Qualification]::Reject($probe.Read(),$probe.Read(),$false) -ne 'coherent-metadata-only'){throw 'Synthetic regain failed'}
Write-GuardReceipt $events 'read-regain' 'returned'
Write-GuardReceipt $events 'destroy-child'
 if(-not [SyntheticGuards]::DestroyWindow($child)){throw 'Child destruction failed'};$child=[IntPtr]::Zero
Write-GuardReceipt $events 'destroy-child' 'returned'
 if($probe.Read().Nonce){throw 'Destroyed child nonce accepted'}
 'PASS destroyed same-PID child rejected; actual numeric HWND recycling UNSUPPORTED (not forced or claimed)'
 }finally{
 $cleanup=[ordered]@{}
 Invoke-GuardCleanupStep $events 'cleanup-probe' {if($probe){$probe.Dispose()}} $cleanup
 Invoke-GuardCleanupStep $events 'cleanup-child' {if($child -ne [IntPtr]::Zero){if(-not [SyntheticGuards]::DestroyWindow($child)){throw 'Child teardown failed'}}} $cleanup
 Invoke-GuardCleanupStep $events 'cleanup-root' {if($root -ne [IntPtr]::Zero){if(-not [SyntheticGuards]::DestroyWindow($root)){throw 'Root teardown failed'};if([SyntheticGuards]::IsWindow($root)){throw 'Root still live'}}} $cleanup
 Invoke-GuardCleanupStep $events 'cleanup-class' {if($registered -and -not [SyntheticGuards]::Unregister()){throw 'Class teardown failed'}} $cleanup
 Invoke-GuardCleanupStep $events 'cleanup-dpi' {if($prior -ne [IntPtr]::Zero){[void][SyntheticGuards]::SetThreadDpiAwarenessContext($prior);if(-not [SyntheticGuards]::AreDpiAwarenessContextsEqual([SyntheticGuards]::GetThreadDpiAwarenessContext(),$prior)){throw 'DPI restoration failed'}}} $cleanup
 Write-GuardResult (Join-Path (Split-Path $Report) 'child-cleanup.json') $cleanup
 if(@($cleanup.Values|Where-Object{$_ -ne 'returned'}).Count -ne 0){throw 'Child cleanup incomplete'}
}

'PASS PMv2 context set/verified/restored and owned windows/class removed; no real DPI transition'

Write-GuardReceipt $events 'child-complete' 'returned'
Write-GuardResult $Report @{status='synthetic-guards-qualified';discovery_setup=$setupApplied;focus_only_loss=$true;focus_regain=$true;destroyed_child_rejected=$true;dpi_context_restored=$true;owned_windows_removed=$true;actual_hwnd_reuse='unsupported-not-forced';real_dpi_transition='unobserved';matched_trials=$false;pixels='none'}
