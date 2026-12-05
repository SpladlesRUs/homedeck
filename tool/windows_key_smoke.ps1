# CI smoke for the runner WH_KEYBOARD_LL bare-key path (M61).
# Launches the release build, then checks with WScript.Shell.SendKeys (same as
# the Ally harness): bare `a` opens a visible window titled exactly `Open`,
# bare `p` imports Start Menu apps into library.json, `a` still opens Open
# after the scan, and HomeDeck is idle (not spinning / hung) between steps.
# Then, on a fresh profile with an Epic fixture, UIA Invoke of AutomationId
# library-empty-rescan must populate library.json within 90s (M60 gate
# shape) and `a` must still open Open afterwards.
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
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  public static string Children(IntPtr p) {
    var sb = new StringBuilder();
    EnumChildWindows(p, (h, l) => { var c = new StringBuilder(256); GetClassName(h, c, 256); sb.AppendFormat("[{0}|{1}|v={2}] ", c, Title(h), IsWindowVisible(h)); return true; }, IntPtr.Zero);
    return sb.ToString();
  }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint f, int x, int y, uint d, IntPtr e);
  public static void ClickClient(IntPtr h, double fx, double fy) {
    RECT r; GetClientRect(h, out r);
    var p = new POINT { X = (int)(r.R * fx), Y = (int)(r.B * fy) };
    ClientToScreen(h, ref p);
    SetCursorPos(p.X, p.Y);
    System.Threading.Thread.Sleep(100);
    mouse_event(0x0002, 0, 0, 0, IntPtr.Zero);
    mouse_event(0x0004, 0, 0, 0, IntPtr.Zero);
  }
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

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero
$uiTid = 0
function Start-HomeDeck() {
  $script:proc = Start-Process $Exe -PassThru
  $script:hwnd = [IntPtr]::Zero
  $deadline = (Get-Date).AddSeconds(60)
  while ((Get-Date) -lt $deadline -and $script:hwnd -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 500
    $script:proc.Refresh()
    $script:hwnd = $script:proc.MainWindowHandle
  }
  if ($script:hwnd -eq [IntPtr]::Zero) { throw 'HomeDeck window never appeared' }
  $uiPid = 0
  $script:uiTid = [HdWin]::GetWindowThreadProcessId($script:hwnd, [ref]$uiPid)
  Start-Sleep 10
}

function Focus-HomeDeck() {
  for ($i = 0; $i -lt 5; $i++) {
    [void][HdWin]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdWin]::GetForegroundWindow() -eq $hwnd) { return }
  }
  Log ("warn: foreground is '{0}'" -f [HdWin]::Title([HdWin]::GetForegroundWindow()))
}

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

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
function Find-Uia([string]$automationId, [string]$name) {
  $root = [Windows.Automation.AutomationElement]::FromHandle($hwnd)
  $prop = if ($automationId) { [Windows.Automation.AutomationElement]::AutomationIdProperty } else { [Windows.Automation.AutomationElement]::NameProperty }
  $value = if ($automationId) { $automationId } else { $name }
  $cond = New-Object Windows.Automation.PropertyCondition($prop, $value)
  try { return $root.FindFirst([Windows.Automation.TreeScope]::Descendants, $cond) } catch { return $null }
}
function Invoke-Uia($el) {
  $pattern = $null
  if ($el -and $el.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
    $pattern.Invoke(); return $true
  }
  return $false
}

# Empty-rescan populate (M60 gate shape): fresh profile + HOMEDECK_EPIC_ROOT
# fixture, UIA Invoke AutomationId library-empty-rescan, then poll UIA (as
# the Ally harness does) until library.json has apps — must land within 90s.
function Test-EmptyRescanPopulate() {
  $fixture = Join-Path $env:TEMP 'homedeck-smoke-epic\Manifests'
  New-Item -ItemType Directory -Force -Path $fixture | Out-Null
  foreach ($n in 1..2) {
    [IO.File]::WriteAllText((Join-Path $fixture "smoke$n.item"),
      ('{{"AppName":"SmokeEpic{0}","DisplayName":"Smoke Epic {0}","CatalogNamespace":"ns{0}","CatalogItemId":"item{0}"}}' -f $n))
  }
  Remove-Item -Recurse -Force (Join-Path $env:APPDATA 'Horton Press\HomeDeck') -ErrorAction SilentlyContinue
  Remove-Item -Force (Join-Path $env:TEMP 'homedeck-m60-ally-breadcrumb.txt') -ErrorAction SilentlyContinue
  $env:HOMEDECK_EPIC_ROOT = Split-Path $fixture
  Start-HomeDeck
  Remove-Item Env:HOMEDECK_EPIC_ROOT
  Check 'rescan_zero_before' ((AppCount) -eq 0) ("apps={0}" -f (AppCount))

  # Empty Home's centred "Open Library" CTA sits ~59% down the client area
  # (SendKeys `]` does not reach Dart tab shortcuts; the managed UIA client
  # sees no Flutter semantics). Scan a few rows; background clicks are no-ops.
  $peer = Find-Uia 'library-empty-rescan' $null
  foreach ($fy in 0.59, 0.57, 0.61, 0.55, 0.63, 0.53, 0.65) {
    if ($null -ne $peer) { break }
    Focus-HomeDeck
    [HdWin]::ClickClient($hwnd, 0.5, $fy)
    Start-Sleep 2
    $peer = Find-Uia 'library-empty-rescan' $null
  }
  Check 'rescan_aid_found' ($null -ne $peer) 'AutomationId library-empty-rescan'
  if ($null -eq $peer) {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  children: {0}" -f [HdWin]::Children($hwnd))
    try {
      Add-Type -AssemblyName System.Drawing, System.Windows.Forms
      $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
      $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
      [Drawing.Graphics]::FromImage($bmp).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
      New-Item -ItemType Directory -Force -Path smoke-diag | Out-Null
      $bmp.Save((Join-Path $PWD 'smoke-diag\rescan_miss.png'))
    } catch { Log "  screenshot failed: $_" }
    Log ("  uia: {0}" -f (($all | Select-Object -First 40 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
    return
  }

  $sw = [Diagnostics.Stopwatch]::StartNew()
  $invoked = Invoke-Uia $peer
  Check 'rescan_invoked' $invoked ("Invoke returned after {0:N0}ms" -f $sw.ElapsedMilliseconds)
  $sawBusy = $false; $apps = 0
  while ($sw.Elapsed.TotalSeconds -lt 90) {
    if (-not $sawBusy -and $null -ne (Find-Uia 'library-rescanning' $null)) { $sawBusy = $true }
    $apps = AppCount
    if ($apps -gt 0) { break }
    Start-Sleep -Milliseconds 100
  }
  Check 'rescan_populate_90s' ($apps -gt 0) ("apps={0} after {1:N0}ms sawBusy={2}" -f $apps, $sw.ElapsedMilliseconds, $sawBusy)
  $crumb = Join-Path $env:TEMP 'homedeck-m60-ally-breadcrumb.txt'
  if (Test-Path $crumb) { Log ("  breadcrumbs: {0}" -f ((Get-Content $crumb | ForEach-Object { ($_ -split ' ', 2)[1] }) -join ', ')) }
  Wait-Idle 'after_rescan' 60
  Test-OpenDialog 'after_rescan'
}

try {
  Start-HomeDeck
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
  Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue
  Start-Sleep 2

  Test-EmptyRescanPopulate
} finally {
  if ($proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
}

if ($failures.Count -gt 0) {
  Log ("KEY_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'KEY_SMOKE PASS'
exit 0
