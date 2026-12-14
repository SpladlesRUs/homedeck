# CI stress for the Ally X FAIL @ 59b3611: Settings opened from a focused
# Library folder game sometimes lost `settings-clear-recents`, and a UIA tree
# query hit E_UNEXPECTED with two ~1s WM_NULL stalls.
#   1. Fresh profile, Steam fixture imported with bare `s`.
#   2. Library → folder (game focused): $Iterations × Settings open (Invoke
#      `settings-open`) / close ({ESC}).
#   3. Bare `h` pins the focused game (returns to Home, game focused):
#      $Iterations × the same open / close.
# Every poll during a transition is a cached FindAll of the window's
# Children (the Settings peers are direct child HWNDs of the top-level
# window) followed by a cached FindAll of the whole tree.
# Asserts: Settings opens and closes each time; no snapshot lacks both
# `settings-open` and `settings-clear-recents` (whenever Settings is open the
# clear peer is findable); the folder and focused game survive each close;
# every Children FindAll under 200 ms (500 ms while the runner CPU is
# saturated and HomeDeck's window thread is mostly idle); every whole-tree
# FindAll under 1000 ms; zero UIA COM errors in either query; zero hung
# WM_NULL probes from a background prober (250 ms cadence, 1000 ms timeout).
# Why Children carries the 200 ms gate: docs/DECISIONS.md, "Settings stress
# gates the scoped Children FindAll".
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$Iterations = 20
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Text;
using System.Threading;
using System.Runtime.InteropServices;
public static class HdSettingsStress {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("kernel32.dll")] static extern IntPtr OpenThread(uint access, bool inherit, uint tid);
  [DllImport("kernel32.dll")] static extern bool GetThreadTimes(IntPtr h, out long c, out long e, out long k, out long u);
  [DllImport("kernel32.dll")] static extern IntPtr GetCurrentThread();
  [DllImport("kernel32.dll")] static extern IntPtr OpenProcess(uint access, bool inherit, uint pid);
  [DllImport("kernel32.dll")] static extern bool GetProcessTimes(IntPtr h, out long c, out long e, out long k, out long u);
  [DllImport("kernel32.dll")] static extern bool GetSystemTimes(out long idle, out long k, out long u);
  static IntPtr uiThread = IntPtr.Zero;
  static IntPtr appProcess = IntPtr.Zero;
  // CPU time (kernel + user, ms) of HomeDeck's window thread, all of its
  // threads, and the calling harness thread, to attribute a slow FindAll.
  public static void OpenUiThread(IntPtr hwnd) {
    uint pid; uint tid = GetWindowThreadProcessId(hwnd, out pid);
    uiThread = OpenThread(0x0800, false, tid);
    appProcess = OpenProcess(0x1000, false, pid);
  }
  public static long AppCpuMs() {
    long c, e, k, u;
    if (appProcess == IntPtr.Zero || !GetProcessTimes(appProcess, out c, out e, out k, out u)) return -1;
    return (k + u) / 10000;
  }
  // [busy, total] CPU ms summed over all cores (kernel time includes idle).
  public static long[] SysCpuMs() {
    long idle, k, u;
    if (!GetSystemTimes(out idle, out k, out u)) return new long[] { -1, -1 };
    return new long[] { (k + u - idle) / 10000, (k + u) / 10000 };
  }
  static long CpuMs(IntPtr h) {
    long c, e, k, u;
    if (h == IntPtr.Zero || !GetThreadTimes(h, out c, out e, out k, out u)) return -1;
    return (k + u) / 10000;
  }
  public static long UiCpuMs() { return CpuMs(uiThread); }
  public static long SelfCpuMs() { return CpuMs(GetCurrentThread()); }
  public static string Children(IntPtr p) {
    var sb = new StringBuilder();
    EnumChildWindows(p, (h, l) => { var c = new StringBuilder(256); GetClassName(h, c, 256); sb.AppendFormat("[{0}|v={1}] ", c, IsWindowVisible(h)); return true; }, IntPtr.Zero);
    return sb.ToString();
  }

  static volatile bool stop;
  static Thread prober;
  public static int Probes;
  public static int Hung;
  public static readonly List<string> HungLog = new List<string>();
  public static void StartProbes(IntPtr hwnd, int cadenceMs, uint timeoutMs) {
    stop = false;
    prober = new Thread(() => {
      while (!stop) {
        var sw = Stopwatch.StartNew();
        IntPtr r;
        bool ok = SendMessageTimeout(hwnd, 0, IntPtr.Zero, IntPtr.Zero, 2, timeoutMs, out r) != IntPtr.Zero;
        Interlocked.Increment(ref Probes);
        if (!ok) {
          Interlocked.Increment(ref Hung);
          lock (HungLog) { HungLog.Add(DateTime.Now.ToString("HH:mm:ss.fff") + " " + sw.ElapsedMilliseconds + "ms"); }
        }
        Thread.Sleep(cadenceMs);
      }
    });
    prober.IsBackground = true;
    prober.Start();
    StartSampler(hwnd);
  }
  public static void StopProbes() {
    stop = true;
    if (prober != null) { prober.Join(3000); }
    if (sampler != null) { sampler.Join(3000); }
  }

  // UI-thread reply latency: WM_NULL every 10ms, each probe kept as
  // (start, end) in Stopwatch ms. MaxLatency(t0, t1) is the slowest reply
  // among probes that overlap [t0, t1], so a slow FindAll can be split into
  // "the window thread was slow to answer" vs "UIA itself took the time".
  static Thread sampler;
  static readonly Stopwatch clock = Stopwatch.StartNew();
  static readonly long[] latStart = new long[4096];
  static readonly long[] latEnd = new long[4096];
  static int latCount;
  public static long Now() { return clock.ElapsedMilliseconds; }
  public static void StartSampler(IntPtr hwnd) {
    sampler = new Thread(() => {
      while (!stop) {
        long t0 = clock.ElapsedMilliseconds;
        IntPtr r;
        SendMessageTimeout(hwnd, 0, IntPtr.Zero, IntPtr.Zero, 0, 2000, out r);
        long t1 = clock.ElapsedMilliseconds;
        lock (latStart) { int i = latCount % 4096; latStart[i] = t0; latEnd[i] = t1; latCount++; }
        Thread.Sleep(10);
      }
    });
    sampler.IsBackground = true;
    sampler.Start();
  }
  // [max reply ms, probes] for probes overlapping [t0, t1].
  public static long[] MaxLatency(long t0, long t1) {
    long max = 0; long n = 0;
    lock (latStart) {
      int from = Math.Max(0, latCount - 4096);
      for (int k = from; k < latCount; k++) {
        int i = k % 4096;
        if (latEnd[i] >= t0 && latStart[i] <= t1) { max = Math.Max(max, latEnd[i] - latStart[i]); n++; }
      }
    }
    return new long[] { max, n };
  }
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$shots = Join-Path $PWD 'smoke-settings-stress'
New-Item -ItemType Directory -Force -Path $shots | Out-Null
$failures = New-Object System.Collections.Generic.List[string]
$script:uiaErrors = 0
$script:snapshots = 0
function Log($m) { Write-Host ("[{0}] {1}" -f (Get-Date).ToString('HH:mm:ss.fff'), $m) }
Log ("UIA client apartment={0}; logical CPUs={1}" -f [Threading.Thread]::CurrentThread.GetApartmentState(), [Environment]::ProcessorCount)
function Check($name, [bool]$ok, $detail) {
  Log ("CHECK {0}: {1} -- {2}" -f $name, $(if ($ok) { 'PASS' } else { 'FAIL' }), $detail)
  if (-not $ok) { $failures.Add($name) }
}
function LibJson() {
  if (-not (Test-Path $lib)) { return $null }
  try { return (Get-Content $lib -Raw | ConvertFrom-Json) } catch { return $null }
}
function AppCount() { $j = LibJson; if ($null -eq $j) { return 0 }; return @($j.apps).Count }
# Finished bare-key imports (lib/core/scan_trace.dart). library.json has the
# apps before the import returns, and its completion focuses the first game
# (opening that folder if the Library is up), so navigate after this moves.
function ScanEnds([string]$label) {
  $t = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
  if (-not (Test-Path $t)) { return 0 }
  return @(Select-String -Path $t -SimpleMatch "scan_end $label ").Count
}
function HomePins() {
  $j = LibJson
  if ($null -eq $j -or $null -eq $j.home) { return 0 }
  return @($j.home.slots | Where-Object { $_ }).Count
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function WaitFor([scriptblock]$cond, [int]$timeoutSec) {
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    if (& $cond) { return $true }
    Start-Sleep -Milliseconds 200
  }
  return [bool](& $cond)
}
function Focus-HomeDeck() {
  for ($i = 0; $i -lt 5; $i++) {
    [void][HdSettingsStress]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdSettingsStress]::GetForegroundWindow() -eq $hwnd) { return }
  }
  Log 'warn: HomeDeck is not foreground'
}
function Find-Uia([string]$automationId) {
  $root = [Windows.Automation.AutomationElement]::FromHandle($hwnd)
  $cond = New-Object Windows.Automation.PropertyCondition(
    [Windows.Automation.AutomationElement]::AutomationIdProperty, $automationId)
  try { return $root.FindFirst([Windows.Automation.TreeScope]::Descendants, $cond) } catch { return $null }
}
function Wait-Uia([string]$automationId, [int]$timeoutSec) {
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    $el = Find-Uia $automationId
    if ($null -ne $el) { return $el }
    Start-Sleep -Milliseconds 200
  }
  return $null
}
function UiaName([string]$automationId) {
  $el = Find-Uia $automationId
  if ($null -eq $el) { return '' }
  try { return [string]$el.Current.Name } catch { return '' }
}
function Invoke-Id([string]$automationId, [int]$timeoutSec = 15) {
  $el = Wait-Uia $automationId $timeoutSec
  $pattern = $null
  if ($el -and $el.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
    $pattern.Invoke()
    return $true
  }
  return $false
}
function Shot([string]$label) {
  try {
    $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
    [Drawing.Graphics]::FromImage($bmp).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
    $bmp.Save((Join-Path $shots "settings_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdSettingsStress]::Children($hwnd))
  Shot "diag_$label"
}

# Whole-tree FindAll with AutomationId cached in the same call, so no
# per-element round-trips follow. Any exception counts as a UIA COM error.
$cache = New-Object Windows.Automation.CacheRequest
$cache.Add([Windows.Automation.AutomationElement]::AutomationIdProperty)
$cache.Add([Windows.Automation.AutomationElement]::ClassNameProperty)
$cache.Add([Windows.Automation.AutomationElement]::ControlTypeProperty)
$script:stats = @{ Children = New-Object System.Collections.ArrayList; Descendants = New-Object System.Collections.ArrayList }
$script:dumped = New-Object 'System.Collections.Generic.HashSet[string]'
$script:childMax = 0
$script:childMaxWhere = ''
$script:childMaxStarved = 0
$script:childMaxStarvedWhere = ''
$script:treeMax = 0
$script:treeMaxWhere = ''
$script:light = $false
$script:snapMaxMs = 0
$script:snapMaxCount = 0
function Snapshot([string]$where) {
  $script:snapshots++
  if ($script:light) {
    $ids = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($id in 'settings-open', 'settings-clear-recents') {
      if ($null -ne (Find-Uia $id)) { [void]$ids.Add($id) }
    }
    return , $ids
  }
  $activation = $cache.Activate()
  try {
    $root = [Windows.Automation.AutomationElement]::FromHandle($hwnd)
    # Scoped query: the native peers (settings-open, settings-clear-recents
    # and the rest) are direct child HWNDs of the top-level window, so the
    # Children FindAll answers presence and carries the 200ms gate. The
    # whole-tree query additionally asks every child for its own children
    # (one more cross-process round trip each), so on a CPU-saturated
    # runner it measures scheduling, not HomeDeck; it keeps the UIA error
    # gate and a 1000ms bound. The order alternates so neither runs warm.
    $first = if ($script:snapshots % 2 -eq 0) { 'Children' } else { 'Descendants' }
    $res = @{}
    foreach ($scope in @($first, $(if ($first -eq 'Children') { 'Descendants' } else { 'Children' }))) {
      $gc0 = @(0..2 | ForEach-Object { [GC]::CollectionCount($_) })
      $self0 = [HdSettingsStress]::SelfCpuMs()
      $ui0 = [HdSettingsStress]::UiCpuMs()
      $app0 = [HdSettingsStress]::AppCpuMs()
      $sys0 = [HdSettingsStress]::SysCpuMs()
      $t0 = [HdSettingsStress]::Now()
      $sw = [Diagnostics.Stopwatch]::StartNew()
      $found = $root.FindAll([Windows.Automation.TreeScope]::$scope, [Windows.Automation.Condition]::TrueCondition)
      $ms = $sw.ElapsedMilliseconds
      $lat = [HdSettingsStress]::MaxLatency($t0, [HdSettingsStress]::Now())
      $sys1 = [HdSettingsStress]::SysCpuMs()
      $sysPct = if ($sys1[1] -gt $sys0[1]) { [int](100 * ($sys1[0] - $sys0[0]) / ($sys1[1] - $sys0[1])) } else { -1 }
      $uiCpu = [HdSettingsStress]::UiCpuMs() - $ui0
      $appCpu = [HdSettingsStress]::AppCpuMs() - $app0
      # Starved: HomeDeck's window thread was mostly idle while the runner's
      # CPU was saturated, either system-wide or by HomeDeck's other threads
      # (WARP rasterizing the transition). See "Settings stress gates the
      # scoped Children FindAll" in docs/DECISIONS.md.
      $starved = $uiCpu * 2 -lt $ms -and ($sysPct -ge 90 -or ($appCpu - $uiCpu) -ge 2 * $ms)
      if ($ms -ge 150) {
        $gc = (0..2 | ForEach-Object { [GC]::CollectionCount($_) - $gc0[$_] }) -join '/'
        Log ("  slow FindAll[{0}] {1}ms/{2} els at {3}: uiReplyMax={4}ms/{5} probes harnessCpu={6}ms homedeckUiCpu={7}ms homedeckAllCpu={8}ms systemBusy={9}% starved={10} harnessGc0/1/2={11}" -f `
            $scope, $ms, $found.Count, $where, $lat[0], $lat[1], ([HdSettingsStress]::SelfCpuMs() - $self0), $uiCpu,
            $appCpu, $sysPct, $starved, $gc)
      }
      [void]$script:stats[$scope].Add(@($ms, $found.Count, $lat[0]))
      $res[$scope] = $found
      if ($scope -eq 'Descendants') {
        if ($ms -gt $script:snapMaxMs) { $script:snapMaxMs = $ms; $script:snapMaxCount = $found.Count }
        if ($ms -gt $script:treeMax) { $script:treeMax = $ms; $script:treeMaxWhere = $where }
      } elseif ($starved) {
        if ($ms -gt $script:childMaxStarved) { $script:childMaxStarved = $ms; $script:childMaxStarvedWhere = $where }
      } elseif ($ms -gt $script:childMax) { $script:childMax = $ms; $script:childMaxWhere = $where }
    }
    if (-not $script:dumped.Contains($where.Split('#')[0])) {
      [void]$script:dumped.Add($where.Split('#')[0])
      foreach ($scope in 'Children', 'Descendants') {
        $parts = foreach ($e in $res[$scope]) { '{0}|{1}|{2}' -f $e.Cached.AutomationId, $e.Cached.ClassName, $e.Cached.ControlType.ProgrammaticName }
        Log ("  tree[{0}] at {1}: {2} els: {3}" -f $scope, $where, $res[$scope].Count, ($parts -join ' '))
      }
    }
    $all = $res['Children']
    $ids = New-Object 'System.Collections.Generic.HashSet[string]'
    foreach ($e in $all) { [void]$ids.Add([string]$e.Cached.AutomationId) }
    return , $ids
  } catch {
    $script:uiaErrors++
    $ex = $_.Exception
    while ($null -ne $ex.InnerException) { $ex = $ex.InnerException }
    Log ("  UIA ERROR at {0}: {1} 0x{2:X8} {3}" -f $where, $ex.GetType().FullName, $ex.HResult, $ex.Message)
    return $null
  } finally {
    $activation.Dispose()
  }
}

# One open / close. Returns $true when both transitions completed and every
# snapshot had the open peer or the clear peer.
function Cycle([string]$label, [int]$i) {
  $where = "$label#$i"
  $neither = 0
  $t = [Diagnostics.Stopwatch]::StartNew()
  $hung0 = [HdSettingsStress]::Hung
  $script:snapMaxMs = 0
  $tOpened = -1
  $tEsc = -1
  $tClosed = -1
  $open = Wait-Uia 'settings-open' 10
  $pattern = $null
  if ($null -eq $open -or -not $open.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
    Log "  $where settings-open not found"
    return $false
  }
  $tInvoke = $t.ElapsedMilliseconds
  $i0 = [HdSettingsStress]::Now()
  $pattern.Invoke()
  $tInvoked = $t.ElapsedMilliseconds
  $invLat = [HdSettingsStress]::MaxLatency($i0, [HdSettingsStress]::Now())
  if ($tInvoked - $tInvoke -ge 500) { Log ("  slow Invoke {0}ms at {1}: uiReplyMax={2}ms/{3} probes" -f ($tInvoked - $tInvoke), $where, $invLat[0], $invLat[1]) }
  $opened = $false
  $openSnaps = 0
  $deadline = (Get-Date).AddSeconds(10)
  while ((Get-Date) -lt $deadline) {
    $ids = Snapshot "$where open"
    if ($null -eq $ids) { continue }
    $hasOpen = $ids.Contains('settings-open')
    $hasClear = $ids.Contains('settings-clear-recents')
    if (-not $hasOpen -and -not $hasClear) { $neither++ }
    if (-not $hasOpen -and $hasClear) {
      if ($tOpened -lt 0) { $tOpened = $t.ElapsedMilliseconds }
      $openSnaps++
      if ($openSnaps -ge 3) { $opened = $true; break }
    }
  }
  if (-not $opened) {
    Log "  $where Settings did not open (clear peer findable with settings-open hidden in $openSnaps snapshots)"
    Dump-Diag "${label}_${i}_open"
  }
  Focus-HomeDeck
  $tEsc = $t.ElapsedMilliseconds
  $shell.SendKeys('{ESC}')
  $closed = $false
  $deadline = (Get-Date).AddSeconds(10)
  while ((Get-Date) -lt $deadline) {
    $ids = Snapshot "$where close"
    if ($null -eq $ids) { continue }
    $hasOpen = $ids.Contains('settings-open')
    $hasClear = $ids.Contains('settings-clear-recents')
    if (-not $hasOpen -and -not $hasClear) { $neither++ }
    if ($hasOpen -and -not $hasClear) { $closed = $true; $tClosed = $t.ElapsedMilliseconds; break }
  }
  $hungNow = [HdSettingsStress]::Hung
  $recent = ''
  if ($hungNow -gt $hung0) {
    $recent = (@([HdSettingsStress]::HungLog) | Select-Object -Last ($hungNow - $hung0)) -join ', '
  }
  Log ("  {0}: invoke {1}->{2}ms opened {3}ms esc {4}ms closed {5}ms total {6}ms; maxFindAll {7}ms/{8} els; hung {9} [{10}]" -f `
      $where, $tInvoke, $tInvoked, $tOpened, $tEsc, $tClosed, $t.ElapsedMilliseconds, $script:snapMaxMs, $script:snapMaxCount, ($hungNow - $hung0), $recent)
  if (-not $closed) {
    Log "  $where Settings did not close"
    Dump-Diag "${label}_${i}_close"
  }
  if ($neither -gt 0) {
    Log "  $where $neither snapshot(s) had neither settings-open nor settings-clear-recents"
    Dump-Diag "${label}_${i}_neither"
  }
  return ($opened -and $closed -and $neither -eq 0)
}

function Run-Cycles([string]$label, [bool]$inFolder) {
  $ok = 0
  $lost = 0
  $errorsBefore = $script:uiaErrors
  $hungBefore = [HdSettingsStress]::Hung
  foreach ($i in 1..$Iterations) {
    if (Cycle $label $i) { $ok++ }
    $kept = WaitFor { (UiaName 'game-art-state') -match 'game=' -and ((-not $inFolder) -or $null -ne (Find-Uia 'library-folder-page')) } 5
    if (-not $kept) {
      $lost++
      Log ("  $label#$i focus lost after close: art='{0}'" -f (UiaName 'game-art-state'))
      if ($inFolder -and $null -eq (Find-Uia 'library-folder-page')) { [void](Invoke-Id 'library-folder-open' 5) }
    }
  }
  Check "settings_${label}_open_close" ($ok -eq $Iterations) ("{0}/{1} cycles: Settings opened, settings-clear-recents findable while open, closed" -f $ok, $Iterations)
  Check "settings_${label}_focus_kept" ($lost -eq 0) ("{0} cycle(s) lost the focused game{1}" -f $lost, $(if ($inFolder) { ' or folder' } else { '' }))
  Check "settings_${label}_no_uia_errors" ($script:uiaErrors -eq $errorsBefore) ("{0} UIA error(s)" -f ($script:uiaErrors - $errorsBefore))
  Check "settings_${label}_no_hung_probes" ([HdSettingsStress]::Hung -eq $hungBefore) ("{0} hung WM_NULL probe(s)" -f ([HdSettingsStress]::Hung - $hungBefore))
}

function Write-Manifest([string]$steamapps, [string]$appId, [string]$name) {
  [IO.File]::WriteAllText((Join-Path $steamapps "appmanifest_$appId.acf"),
    ("`"AppState`"`n{{`n`t`"appid`"`t`t`"{0}`"`n`t`"name`"`t`t`"{1}`"`n`t`"StateFlags`"`t`t`"4`"`n}}`n" -f $appId, $name))
}

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-settings-stress'
try {
  # 1: fixture + fresh profile, imported with bare `s`.
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
  $steam = Join-Path $fixtureRoot 'Steam'
  $steamapps = Join-Path $steam 'steamapps'
  New-Item -ItemType Directory -Force -Path $steamapps | Out-Null
  $games = 6
  foreach ($n in 1..$games) { Write-Manifest $steamapps ("92000{0:D2}" -f $n) ("Settings Stress Game {0:D2}" -f $n) }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  $env:HOMEDECK_STEAM_ROOT = $steam
  $proc = Start-Process $Exe -PassThru
  Remove-Item Env:HOMEDECK_STEAM_ROOT
  $deadline = (Get-Date).AddSeconds(60)
  while ((Get-Date) -lt $deadline -and $hwnd -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 250
    $proc.Refresh()
    $hwnd = $proc.MainWindowHandle
  }
  if ($hwnd -eq [IntPtr]::Zero) { throw 'HomeDeck window never appeared' }
  [HdSettingsStress]::OpenUiThread($hwnd)
  [void](Wait-Uia 'library-open' 30)
  Focus-HomeDeck
  $ends0 = ScanEnds 'steam'
  $shell.SendKeys('s')
  Check 'settings_stress_imported' (WaitFor { (AppCount) -ge $games -and (ScanEnds 'steam') -gt $ends0 } 60) ("apps={0}" -f (AppCount))

  [HdSettingsStress]::StartProbes($hwnd, 250, 1000)

  # 2: from a focused Library folder game.
  Check 'settings_stress_library_open' (Invoke-Id 'library-open') 'InvokePattern'
  Check 'settings_stress_folder_open' (Invoke-Id 'library-folder-open') 'InvokePattern'
  $inFolder = WaitFor { $null -ne (Find-Uia 'library-folder-page') -and (UiaName 'game-art-state') -match 'game=' } 15
  Check 'settings_stress_folder_game_focused' $inFolder ("art='{0}' page='{1}'" -f (UiaName 'game-art-state'), (UiaName 'library-folder-page'))
  Start-Sleep -Milliseconds 500
  $idleApp0 = [HdSettingsStress]::AppCpuMs(); $idleUi0 = [HdSettingsStress]::UiCpuMs(); $idleSys0 = [HdSettingsStress]::SysCpuMs()
  Start-Sleep -Seconds 2
  $idleSys1 = [HdSettingsStress]::SysCpuMs()
  Log ("  idle focused game, 2s: homedeckAllCpu={0}ms homedeckUiCpu={1}ms systemBusy={2}%" -f `
      ([HdSettingsStress]::AppCpuMs() - $idleApp0), ([HdSettingsStress]::UiCpuMs() - $idleUi0),
      [int](100 * ($idleSys1[0] - $idleSys0[0]) / [Math]::Max(1, $idleSys1[1] - $idleSys0[1])))
  Shot 'library_folder'
  # Diagnostic only: FindFirst polls instead of whole-tree FindAll.
  $script:light = $true
  $hungLight = [HdSettingsStress]::Hung
  foreach ($i in 1..5) { [void](Cycle 'library_light' $i) }
  Log ("  light pass: {0} hung probe(s) in 5 cycles (FindFirst polls only)" -f ([HdSettingsStress]::Hung - $hungLight))
  $script:light = $false
  Run-Cycles 'library' $true

  # 3: pin the focused game (the first pin returns to Home with it focused).
  # Probes cover the Settings transitions only, not this navigation.
  [HdSettingsStress]::StopProbes()
  Focus-HomeDeck
  $shell.SendKeys('h')
  Check 'settings_stress_pinned' (WaitFor { (HomePins) -ge 1 } 10) ("home pins={0}" -f (HomePins))
  $onHome = WaitFor { $null -eq (Find-Uia 'library-folder-page') -and (UiaName 'game-art-state') -match 'game=' } 10
  Check 'settings_stress_home_game_focused' $onHome ("art='{0}'" -f (UiaName 'game-art-state'))
  Shot 'home'
  Start-Sleep -Milliseconds 500
  [HdSettingsStress]::StartProbes($hwnd, 250, 1000)
  Run-Cycles 'home' $false

  [HdSettingsStress]::StopProbes()
  $hungLog = @([HdSettingsStress]::HungLog) -join ', '
  Check 'settings_stress_no_hung_probes' ([HdSettingsStress]::Hung -eq 0) ("hung={0} of {1} probes (250ms cadence, 1000ms timeout) {2}" -f [HdSettingsStress]::Hung, [HdSettingsStress]::Probes, $hungLog)
  Check 'settings_stress_findall_fast' ($script:childMax -lt 200) ("slowest Children FindAll {0}ms at {1} (limit 200ms)" -f $script:childMax, $script:childMaxWhere)
  Check 'settings_stress_findall_fast_starved' ($script:childMaxStarved -lt 500) ("slowest Children FindAll while the CPU was saturated and the window thread mostly idle {0}ms at {1} (limit 500ms)" -f $script:childMaxStarved, $script:childMaxStarvedWhere)
  Check 'settings_stress_tree_findall_bounded' ($script:treeMax -lt 1000) ("slowest whole-tree FindAll {0}ms at {1} (limit 1000ms, the hung-probe timeout)" -f $script:treeMax, $script:treeMaxWhere)
  foreach ($scope in 'Children', 'Descendants') {
    $rows = @($script:stats[$scope])
    if ($rows.Count -eq 0) { continue }
    $ms = @($rows | ForEach-Object { $_[0] } | Sort-Object)
    $lat = @($rows | ForEach-Object { $_[2] } | Sort-Object)
    $els = @($rows | ForEach-Object { $_[1] } | Sort-Object)
    Log ("  FindAll[{0}] n={1} ms p50={2} p90={3} p99={4} max={5}; els p50={6} max={7}; uiReplyMax p50={8} p99={9} max={10}" -f `
        $scope, $rows.Count, $ms[[int]($ms.Count * 0.5)], $ms[[int]($ms.Count * 0.9)], $ms[[Math]::Min($ms.Count - 1, [int]($ms.Count * 0.99))], $ms[-1],
        $els[[int]($els.Count * 0.5)], $els[-1], $lat[[int]($lat.Count * 0.5)], $lat[[Math]::Min($lat.Count - 1, [int]($lat.Count * 0.99))], $lat[-1])
  }
  Check 'settings_stress_no_uia_errors' ($script:uiaErrors -eq 0) ("{0} UIA error(s) in {1} whole-tree snapshots" -f $script:uiaErrors, $script:snapshots)
} finally {
  [HdSettingsStress]::StopProbes()
  if ($proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  Remove-Item Env:HOMEDECK_STEAM_ROOT -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 500
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("SETTINGS_STRESS FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'SETTINGS_STRESS PASS'
exit 0
