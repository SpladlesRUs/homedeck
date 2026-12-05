# CI smoke for the runner WH_KEYBOARD_LL bare-key path (M61).
# Launches the release build, then checks with WScript.Shell.SendKeys (same as
# the Ally harness): bare `a` opens a visible window titled exactly `Open`,
# bare `p` imports Start Menu apps into library.json, `a` still opens Open
# after the scan, and HomeDeck is idle (not spinning / hung) between steps.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$OpenTimeoutSec = 8
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdWin {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool IsHungAppWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  public static string Title(IntPtr h) { var s = new StringBuilder(512); GetWindowText(h, s, 512); return s.ToString(); }
  public static IntPtr FindTitle(string t) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, l) => { if (IsWindowVisible(h) && Title(h) == t) { found = h; return false; } return true; }, IntPtr.Zero);
    return found;
  }
}
"@

$failures = New-Object System.Collections.Generic.List[string]
function Log($m) { Write-Host ("[{0}] {1}" -f (Get-Date).ToString('HH:mm:ss.fff'), $m) }
function Check($name, [bool]$ok, $detail) {
  Log ("CHECK {0}: {1} -- {2}" -f $name, $(if ($ok) { 'PASS' } else { 'FAIL' }), $detail)
  if (-not $ok) { $failures.Add($name) }
}

$lib = Join-Path $env:APPDATA 'Horton Press\HomeDeck\library.json'
function AppCount() {
  if (-not (Test-Path $lib)) { return 0 }
  try { return @((Get-Content $lib -Raw | ConvertFrom-Json).apps).Count } catch { return 0 }
}

$proc = Start-Process $Exe -PassThru
$hwnd = [IntPtr]::Zero
$deadline = (Get-Date).AddSeconds(60)
while ((Get-Date) -lt $deadline -and $hwnd -eq [IntPtr]::Zero) {
  Start-Sleep -Milliseconds 500
  $proc.Refresh()
  $hwnd = $proc.MainWindowHandle
}
if ($hwnd -eq [IntPtr]::Zero) { throw 'HomeDeck window never appeared' }
Start-Sleep 10
$shell = New-Object -ComObject WScript.Shell

function Focus-HomeDeck() {
  for ($i = 0; $i -lt 5; $i++) {
    [void][HdWin]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdWin]::GetForegroundWindow() -eq $hwnd) { return }
  }
  Log ("warn: foreground is '{0}'" -f [HdWin]::Title([HdWin]::GetForegroundWindow()))
}

$uiPid = 0
$uiTid = [HdWin]::GetWindowThreadProcessId($hwnd, [ref]$uiPid)
function UiThreadCpuMs() {
  $proc.Refresh()
  $t = $proc.Threads | Where-Object { $_.Id -eq $uiTid } | Select-Object -First 1
  if ($null -eq $t) { return 0 }
  return $t.TotalProcessorTime.TotalMilliseconds
}

function Wait-Idle($label, [int]$timeoutSec = 30) {
  # Idle = UI thread answers WM_NULL within 2s and uses < 1s CPU over 2s
  # (main @723aa66 spun the UI thread: hung=true). Shell file-dialog worker
  # threads may stay busy after Open closes; they are not the UI thread.
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  $cpu = 0; $answered = $false
  while ((Get-Date) -lt $deadline) {
    $c0 = UiThreadCpuMs
    Start-Sleep 2
    $cpu = (UiThreadCpuMs) - $c0
    $r = [IntPtr]::Zero
    $answered = [HdWin]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -ne [IntPtr]::Zero
    if ($answered -and $cpu -lt 1000) { break }
  }
  Check "idle_$label" ($answered -and $cpu -lt 1000) ("uiThreadCpuMs/2s={0:N0} answered={1}" -f $cpu, $answered)
  $proc.Refresh(); $before = @{}
  foreach ($t in $proc.Threads) { $before[$t.Id] = $t.TotalProcessorTime.TotalMilliseconds }
  Start-Sleep 2
  $proc.Refresh()
  $top = $proc.Threads | ForEach-Object {
    [pscustomobject]@{ Id = $_.Id; Ms = $_.TotalProcessorTime.TotalMilliseconds - [double]$before[$_.Id] }
  } | Sort-Object Ms -Descending | Select-Object -First 3
  Log ("  busiest threads/2s: {0} (ui={1})" -f (($top | ForEach-Object { '{0}:{1:N0}' -f $_.Id, $_.Ms }) -join ' '), $uiTid)
}

function Test-OpenDialog($label) {
  Focus-HomeDeck
  $shell.SendKeys('a')
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $dlg = [IntPtr]::Zero
  while ($sw.Elapsed.TotalSeconds -lt $OpenTimeoutSec) {
    $dlg = [HdWin]::FindTitle('Open')
    if ($dlg -ne [IntPtr]::Zero) { break }
    Start-Sleep -Milliseconds 200
  }
  $ok = $dlg -ne [IntPtr]::Zero
  Check "open_$label" $ok ("Open window after {0:N0}ms" -f $sw.ElapsedMilliseconds)
  if ($ok) {
    [void][HdWin]::SetForegroundWindow($dlg)
    Start-Sleep -Milliseconds 300
    $shell.SendKeys('{ESC}')
    $gone = (Get-Date).AddSeconds(5)
    while ((Get-Date) -lt $gone -and [HdWin]::FindTitle('Open') -ne [IntPtr]::Zero) { Start-Sleep -Milliseconds 200 }
  }
}

try {
  Wait-Idle 'cold'
  Test-OpenDialog 'cold'
  Wait-Idle 'after_open_cancel'

  Focus-HomeDeck
  $before = AppCount
  $shell.SendKeys('p')
  $deadline = (Get-Date).AddSeconds(45)
  while ((Get-Date) -lt $deadline -and (AppCount) -le $before) { Start-Sleep 1 }
  # Let the import finish (count unchanged for 5s) before timing the next A.
  $after = AppCount; $stableSince = Get-Date
  while ((Get-Date) -lt $deadline -and ((Get-Date) - $stableSince).TotalSeconds -lt 5) {
    Start-Sleep 1
    $now = AppCount
    if ($now -ne $after) { $after = $now; $stableSince = Get-Date }
  }
  Check 'scan_p' ($after -gt $before) ("apps {0}->{1}" -f $before, $after)
  Wait-Idle 'after_scan' 60

  Focus-HomeDeck
  $shell.SendKeys('{ESC}')
  Start-Sleep -Milliseconds 300
  Test-OpenDialog 'after_scan'
} finally {
  Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("KEY_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'KEY_SMOKE PASS'
exit 0
