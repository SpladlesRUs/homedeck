param([Parameter(Mandatory)][string]$Report)
$ErrorActionPreference='Stop'
@{status='started';matched_trials=$false;pixels='none'}|ConvertTo-Json|Set-Content $Report
trap { @{status='failed-or-unsupported';error=$_.Exception.Message;matched_trials=$false;pixels='none'}|ConvertTo-Json|Set-Content $Report;break }
Add-Type -Path (Join-Path $PSScriptRoot 'MetadataResize.cs')
Add-Type @'
using System;using System.Runtime.InteropServices;
public static class SyntheticGuards {
 public delegate IntPtr Proc(IntPtr h,uint m,IntPtr w,IntPtr l);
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
$root=[IntPtr]::Zero;$child=[IntPtr]::Zero;$probe=$null;$registered=$false
$prior=[SyntheticGuards]::SetThreadDpiAwarenessContext([IntPtr](-4))
try{
 if($prior -eq [IntPtr]::Zero -or -not [SyntheticGuards]::AreDpiAwarenessContextsEqual([SyntheticGuards]::GetThreadDpiAwarenessContext(),[IntPtr](-4))){throw 'Unsupported PMv2 thread context'}
 [SyntheticGuards]::Register();$registered=$true
 $root=[SyntheticGuards]::CreateWindowEx(0,'STATIC','Owned guard control',0x90000000,40,40,200,100,[IntPtr]::Zero,[IntPtr]::Zero,[IntPtr]::Zero,[IntPtr]::Zero)
 $child=[SyntheticGuards]::CreateWindowEx(0,'FLUTTERVIEW','',0x50000000,0,0,200,100,$root,[IntPtr]::Zero,[IntPtr]::Zero,[IntPtr]::Zero)
 if($root -eq [IntPtr]::Zero -or $child -eq [IntPtr]::Zero){throw 'Synthetic windows unavailable'}
 [void][SyntheticGuards]::SetForegroundWindow($root);[void][SyntheticGuards]::SetFocus($child)
 $self=[Diagnostics.Process]::GetCurrentProcess()
 $probe=[ResizeMetadata.NativeSession]::new($PID,$self.StartTime.ToUniversalTime().Ticks,$self.MainModule.FileName,$root.ToInt64())
 $a=$probe.Read();$b=$probe.Read()
 if([ResizeMetadata.Qualification]::Reject($a,$b,$false) -ne 'coherent-metadata-only'){throw 'Synthetic positive guard unavailable'}
 [void][SyntheticGuards]::SetFocus([IntPtr]::Zero)
 if([SyntheticGuards]::GetForegroundWindow() -ne $root -or [SyntheticGuards]::GetFocus() -ne [IntPtr]::Zero){throw 'Unsupported focus-only loss'}
 $a=$probe.Read();$b=$probe.Read()
 if([ResizeMetadata.Qualification]::Reject($a,$b,$false) -ne 'foreign-focus'){throw 'Focus-only loss accepted'}
 'PASS live focus-only loss with unchanged foreground rejected per sample'
 [void][SyntheticGuards]::SetFocus($child)
 if([ResizeMetadata.Qualification]::Reject($probe.Read(),$probe.Read(),$false) -ne 'coherent-metadata-only'){throw 'Synthetic regain failed'}
 if(-not [SyntheticGuards]::DestroyWindow($child)){throw 'Child destruction failed'};$child=[IntPtr]::Zero
 if($probe.Read().Nonce){throw 'Destroyed child nonce accepted'}
 'PASS destroyed same-PID child rejected; actual numeric HWND recycling UNSUPPORTED (not forced or claimed)'
}finally{
 if($probe){$probe.Dispose()}
 if($child -ne [IntPtr]::Zero){[void][SyntheticGuards]::DestroyWindow($child)}
 if($root -ne [IntPtr]::Zero){if(-not [SyntheticGuards]::DestroyWindow($root)){throw 'Root teardown failed'};if([SyntheticGuards]::IsWindow($root)){throw 'Root still live'}}
 if($registered -and -not [SyntheticGuards]::Unregister()){throw 'Class teardown failed'}
 if($prior -ne [IntPtr]::Zero){[void][SyntheticGuards]::SetThreadDpiAwarenessContext($prior);if(-not [SyntheticGuards]::AreDpiAwarenessContextsEqual([SyntheticGuards]::GetThreadDpiAwarenessContext(),$prior)){throw 'DPI restoration failed'}}
}
'PASS PMv2 context set/verified/restored and owned windows/class removed; no real DPI transition'

@{status='synthetic-guards-qualified';focus_only_loss=$true;focus_regain=$true;destroyed_child_rejected=$true;dpi_context_restored=$true;owned_windows_removed=$true;actual_hwnd_reuse='unsupported-not-forced';real_dpi_transition='unobserved';matched_trials=$false;pixels='none'}|ConvertTo-Json|Set-Content $Report
