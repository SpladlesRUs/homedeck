# CI smoke for M72 "launch off the UI thread".
# A fake HKCU `steam:` protocol handler (a compiled GUI exe) logs each URI,
# sleeps 2s, then starts a fixture game window. The runner's CI knob
# HOMEDECK_LAUNCH_DELAY_MS=2000 makes ShellExecuteExW itself take 2s,
# as Steam's handler IPC does on the Ally (a plain command handler returns
# from ShellExecuteExW as soon as CreateProcess does).
#   1. Control: HOMEDECK_LAUNCH_SYNC=1 runs ShellExecuteExW on the UI thread
#      as before M72. UIA `game-detail-play` must stall the window: at least
#      one WM_NULL probe (250ms timeout, every 100ms) times out. This proves
#      the probe sees the stall the worker thread removes.
#   2. Worker (HomeDeck already fullscreen via F11, so the probes measure the
#      launch, not the fullscreen-on-launch resize): tile Enter on the Steam
#      fixture, a second Enter 500ms later
#      (in flight). Zero WM_NULL probe timeouts over the whole launch; trace
#      `launch_dispatch path=uri thread=worker` once, `launch_result ok=true
#      ms>=1900` once, `launch_dropped in_flight`; one URI logged, exactly
#      one fixture process, and the fixture window becomes the foreground
#      window; recents-state count=1.
#   3. Worker, Dart path: UIA `game-detail-play` with the same delay: zero
#      probe timeouts, one more URI, one fixture process, foreground.
#   4. Local .exe (.lnk fixture, 1s delay): Enter launches it on the worker
#      (`path=exe thread=worker`), zero probe timeouts while it is in
#      ShellExecute, HomeDeck enters fullscreen for the launch, and when the
#      fixture exits the watch restores HomeDeck (windowed chrome,
#      foreground, recents endedAt).
#   5. Redelivered Enter (two local tiles with different exes, no delay):
#      hook Enter launches A; once it reports, Right moves the mirror to B
#      and a posted WM_KEYDOWN Enter (skips the hook, like a hook-timeout
#      redelivery) inside 1.5s is dropped (`launch_focused_guard_dropped`,
#      A only). The same post after 1.5s launches B.
# Screenshots land in smoke-launch\.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [switch]$FastExitOnly
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
. (Join-Path $PSScriptRoot 'windows_launch_chrome.ps1')
$env:HOMEDECK_SKIP_FIRST_RUN = '1'
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdLaunch {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern int GetWindowLong(IntPtr h, int i);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  public static uint ForegroundPid() { uint pid; GetWindowThreadProcessId(GetForegroundWindow(), out pid); return pid; }
  public static bool IsPopup(IntPtr h) { return (GetWindowLong(h, -16) & unchecked((int)0x80000000)) != 0; }
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$recentsFile = Join-Path $profileDir 'recents.json'
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
$shots = Join-Path $PWD 'smoke-launch'
New-Item -ItemType Directory -Force -Path $shots | Out-Null
$failures = New-Object System.Collections.Generic.List[string]
$script:steamKeyCreated = $false
function Log($m) { Write-Host ("[{0}] {1}" -f (Get-Date).ToString('HH:mm:ss.fff'), $m) }
function Check($name, [bool]$ok, $detail) {
  $line = "CHECK {0}: {1} -- {2}" -f $name, $(if ($ok) { 'PASS' } else { 'FAIL' }), $detail
  Log $line
  if ($FastExitOnly) { Add-Content (Join-Path $shots 'fast_exit_checks.txt') $line }
  if (-not $ok) { $failures.Add($name) }
}
function AppCount() {
  if (-not (Test-Path $lib)) { return 0 }
  try { return @((Get-Content $lib -Raw | ConvertFrom-Json).apps).Count } catch { return 0 }
}
# Finished bare-key imports (lib/core/scan_trace.dart). library.json has the
# apps before the import returns, and its completion focuses the first game
# (opening that folder if the Library is up), so navigate after this moves.
function ScanEnds([string]$label) {
  if (-not (Test-Path $trace)) { return 0 }
  return @(Select-String -Path $trace -SimpleMatch "scan_end $label ").Count
}
function RecentsJson() {
  if (-not (Test-Path $recentsFile)) { return $null }
  try { return (Get-Content $recentsFile -Raw | ConvertFrom-Json) } catch { return $null }
}
function FullscreenSaved() {
  if (-not (Test-Path $lib)) { return $null }
  try { return (Get-Content $lib -Raw | ConvertFrom-Json).window.fullscreen } catch { return $null }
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
    [void][HdLaunch]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdLaunch]::GetForegroundWindow() -eq $hwnd) { return }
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
function Wait-Name([string]$label, [string]$automationId, [string]$expected, [int]$timeoutSec = 10) {
  $ok = WaitFor { (UiaName $automationId).Contains($expected) } $timeoutSec
  Check $label $ok ("{0}='{1}' expected~'{2}'" -f $automationId, (UiaName $automationId), $expected)
  if (-not $ok) { Dump-Diag $label }
  return $ok
}
function Shot([string]$label) {
  try {
    $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
    [Drawing.Graphics]::FromImage($bmp).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
    $bmp.Save((Join-Path $shots "launch_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 40 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
  } catch { Log "  uia dump failed: $_" }
  if (Test-Path $trace) {
    Get-Content $trace | Select-Object -Last 30 | ForEach-Object { Log "  trace: $_" }
  }
  Shot "diag_$label"
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
}
function Write-LaunchChromeEvidence([string]$phase, $state) {
  $details = @("chrome phase=$phase state=$($state | ConvertTo-Json -Compress)")
  $details += 'Available fullscreen/session trace history (may include prior fixture processes):'
  $details += @(TraceLines 0 | Where-Object { $_ -match '^(fullscreen_|launch_session_)' } | Select-Object -Last 30)
  foreach ($line in $details) { Log $line }
  try { $details | Add-Content (Join-Path $shots 'launch_enter_chrome.txt') } catch { Log "chrome evidence save failed: $_" }
}
function Start-HomeDeck([hashtable]$envs) {
  foreach ($k in $envs.Keys) { Set-Item -Path "Env:$k" -Value $envs[$k] }
  $script:hwnd = [IntPtr]::Zero
  $script:proc = Start-Process $Exe -PassThru
  foreach ($k in $envs.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  $deadline = (Get-Date).AddSeconds(60)
  while ((Get-Date) -lt $deadline -and $script:hwnd -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 250
    $script:proc.Refresh()
    $script:hwnd = $script:proc.MainWindowHandle
  }
  if ($script:hwnd -eq [IntPtr]::Zero) { throw 'HomeDeck window never appeared' }
}
function Stop-HomeDeck() {
  if ($script:proc) { Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $script:proc.Id -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Seconds 1
}
function TraceLines($skip) {
  return @((Get-HdTraceSince -Lines @(Get-HdCompleteTrace -Path $trace -Window $hwnd) -Mark $skip) | ForEach-Object { ($_ -split ' ', 2)[1] })
}
function TraceCount() { return New-HdTraceMark -Lines @(Get-HdCompleteTrace -Path $trace -Window $hwnd) }
function FixtureStarts() {
  if (-not (Test-Path $fixtureLog)) { return 0 }
  return @(Get-Content $fixtureLog | Where-Object { $_ -match '^started' }).Count
}
function FixtureProcs() { return @(Get-Process LaunchFixture, LaunchFixtureB -ErrorAction SilentlyContinue) }
function Stop-Fixtures() {
  FixtureProcs | Stop-Process -Force -ErrorAction SilentlyContinue
  [void](WaitFor { (FixtureProcs).Count -eq 0 } 5)
}
function UrisLogged() {
  if (-not (Test-Path $uriLog)) { return 0 }
  return @(Get-Content $uriLog | Where-Object { $_ -match 'rungameid/9300001' }).Count
}

# Force the local process handle to be signaled before the worker returns.
# Both launch paths must record the new Recents session before its end.
function Test-FastExitSessions() {
  foreach ($source in 'native_windowed', 'native_fullscreen', 'dart_windowed', 'dart_fullscreen') {
    $native = $source.StartsWith('native')
    $fullscreen = $source.EndsWith('fullscreen')
    Stop-HomeDeck
    Remove-Item -Force $fixtureLog -ErrorAction SilentlyContinue
    Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
    $envs = @{ HOMEDECK_START_MENU_ROOT = $fastPrograms; HOMEDECK_LAUNCH_WAIT_FOR_EXIT_TEST = '1' }
    # Like the standard local launch gate, probe the worker operation
    # before fullscreen-on-launch resizes the window. The 250ms timeout
    # and 1800ms probe window are unchanged.
    if (-not $fullscreen) { $envs.HOMEDECK_LAUNCH_DELAY_MS = '2000' }
    Start-HomeDeck $envs
    [void](Wait-Uia 'library-open' 30)
    Focus-HomeDeck
    $ends0 = ScanEnds 'start_menu'
    $shell.SendKeys('p')
    Check "launch_fast_${source}_import" (WaitFor { (AppCount) -eq 2 -and (ScanEnds 'start_menu') -gt $ends0 } 60) ("apps={0}" -f (AppCount))
    [void](Invoke-Id 'library-open')
    [void](Invoke-Id 'library-folder-open')
    [void](Wait-Name "launch_fast_${source}_focused" 'library-folder-page' 'focused Launch Fast Exit Fixture' 15)
    if ($native) {
      # The folder peer can show logical focus before its FocusNode attaches.
      # Move across mounted tiles so the nudge path synchronizes the native
      # launch mirror; this case must exercise the native callback.
      [void][HdLaunch]::PostMessage($hwnd, 0x8024, [IntPtr]0x27, [IntPtr]::Zero)
      [void](Wait-Name "launch_fast_${source}_focus_other" 'library-folder-page' 'focused Launch Fast Exit Other' 15)
      [void][HdLaunch]::PostMessage($hwnd, 0x8024, [IntPtr]0x25, [IntPtr]::Zero)
      [void](Wait-Name "launch_fast_${source}_focus_ready" 'library-folder-page' 'focused Launch Fast Exit Fixture' 15)
    }
    # Establish each starting state explicitly through the real HWND
    # handler; do not assume a new process has completed initial chrome.
    # The standard smoke separately covers global SendKeys F11.
    Log ("  fast {0} initial fullscreen: native={1} saved={2}" -f $source, [HdLaunch]::IsPopup($hwnd), (FullscreenSaved))
    if ([HdLaunch]::IsPopup($hwnd) -ne $fullscreen) {
      [void][HdLaunch]::PostMessage($hwnd, 0x0100, [IntPtr]0x7A, [IntPtr]0x00570001)
    }
    Check "launch_fast_${source}_chrome_before" (WaitFor { $saved = FullscreenSaved; [HdLaunch]::IsPopup($hwnd) -eq $fullscreen -and $null -ne $saved -and $saved -eq $fullscreen } 5) ("native and persisted fullscreen={0} before launch" -f $fullscreen)
    if (-not $native) {
      Check 'launch_fast_dart_detail' (Invoke-Id 'game-detail-open') 'Dart launch from detail Play'
      [void](Wait-Uia 'game-detail-play' 10)
    }
    Focus-HomeDeck
    $mark = TraceCount
    if ($native) { $shell.SendKeys('{ENTER}') } else { [void](Invoke-Id 'game-detail-play') }
    $p = Probe-Launch 1800
    Check "launch_fast_${source}_responsive" ($p.Timeouts -eq 0) ("timeouts={0} max={1}ms" -f $p.Timeouts, $p.MaxMs)
    $ended = WaitFor {
      $j = RecentsJson
      # Diagnostic appends are asynchronous; require their completion in
      # the same existing session-end deadline before inspecting order.
      $null -ne $j -and @($j.entries).Count -eq 1 -and $j.entries[0].name -eq 'Launch Fast Exit Fixture' -and $j.entries[0].launches -eq 1 -and $null -ne $j.entries[0].endedAt -and @(TraceLines $mark | Where-Object { $_ -like 'recents_end *' }).Count -eq 1
    } 10
    Check "launch_fast_${source}_ended" $ended ("recents.json={0}" -f $(if (Test-Path $recentsFile) { Get-Content $recentsFile -Raw } else { '<none>' }))
    $lines = @(TraceLines $mark)
    $notified = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($line) $line -like 'launch_session_notified *' })
    $exit = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($line) $line -like 'launch_session_end *' })
    $recorded = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($line) $line -like 'recents_launch *' })
    $endedEvent = [Array]::FindIndex([string[]]$lines, [Predicate[string]]{ param($line) $line -like 'recents_end *' })
    Check "launch_fast_${source}_already_exited" (@($lines | Where-Object { $_ -eq 'launch_test_wait_for_exit signaled=true' }).Count -eq 1) 'process exited on worker before completion was reported'
    Check "launch_fast_${source}_event_order" ($notified -ge 0 -and $exit -gt $notified -and $recorded -ge 0 -and $endedEvent -gt $recorded) (($lines | Where-Object { $_ -match '^(launch_|recents_)' }) -join ' | ')
    Check "launch_fast_${source}_one_launch" ((FixtureStarts) -eq 1 -and @($lines | Where-Object { $_ -like 'launch_dispatch *' }).Count -eq 1) ("fixture starts={0}" -f (FixtureStarts))
    $route = if ($native) { 'native' } else { 'channel' }
    Check "launch_fast_${source}_route" (@($lines | Where-Object { $_ -match ("^launch_dispatch .* source={0} " -f $route) }).Count -eq 1) ("actual launch source must be {0}" -f $route)
    $chromeOk = if ($fullscreen) { [HdLaunch]::IsPopup($hwnd) } else { WaitFor { -not [HdLaunch]::IsPopup($hwnd) } 10 }
    Check "launch_fast_${source}_chrome_after" $chromeOk ("expected fullscreen={0} actual native={1} saved={2}; restore launch chrome, preserve prior F11" -f $fullscreen, [HdLaunch]::IsPopup($hwnd), (FullscreenSaved))
    if (-not $chromeOk) { Dump-Diag "fast_exit_${source}_chrome" }
    $lines = @(TraceLines $mark)
    if ($native -and -not $fullscreen) {
      Check 'launch_fast_native_windowed_entered_for_launch' ($lines -contains 'fullscreen_applied value=true entered=true') 'launch marked its own fullscreen chrome for exit restoration'
    }
    $lines | Set-Content (Join-Path $shots "fast_exit_${source}_trace.txt")
    if (Test-Path $recentsFile) { Copy-Item $recentsFile (Join-Path $shots "fast_exit_${source}_recents.json") -Force }
    if (-not $ended) { Dump-Diag "fast_exit_$source" }
  }
}

# Probe HomeDeck with WM_NULL (SMTO_ABORTIFHUNG, 250ms timeout) every 100ms
# for $durationMs. Optionally send a second {ENTER} at $secondEnterAtMs, and
# note when the foreground window first belongs to a LaunchFixture process.
function Probe-Launch([int]$durationMs, [int]$secondEnterAtMs = -1) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $n = 0; $timeouts = 0; $maxMs = 0; $sent = $false; $fgAtMs = -1
  while ($sw.ElapsedMilliseconds -lt $durationMs) {
    $t0 = $sw.ElapsedMilliseconds
    $r = [IntPtr]::Zero
    $ok = [HdLaunch]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 250, [ref]$r) -ne [IntPtr]::Zero
    $lat = $sw.ElapsedMilliseconds - $t0
    $n++
    if ($lat -gt $maxMs) { $maxMs = $lat }
    if (-not $ok) { $timeouts++; Log ("  WM_NULL probe #{0} timed out at {1}ms" -f $n, $t0) }
    if ($secondEnterAtMs -ge 0 -and -not $sent -and $sw.ElapsedMilliseconds -ge $secondEnterAtMs) {
      $shell.SendKeys('{ENTER}')
      $sent = $true
      Log ("  second Enter at {0}ms" -f $sw.ElapsedMilliseconds)
    }
    if ($fgAtMs -lt 0) {
      $fgPid = [HdLaunch]::ForegroundPid()
      if (@(FixtureProcs | Where-Object { $_.Id -eq $fgPid }).Count -gt 0) { $fgAtMs = [int]$sw.ElapsedMilliseconds }
    }
    $rest = 100 - ($sw.ElapsedMilliseconds - $t0)
    if ($rest -gt 0) { Start-Sleep -Milliseconds $rest }
  }
  $result = [pscustomobject]@{ Probes = $n; Timeouts = $timeouts; MaxMs = $maxMs; FgAtMs = $fgAtMs }
  Log ("  probes={0} timeouts={1} max={2}ms fixtureForegroundAt={3}ms" -f $n, $timeouts, $maxMs, $fgAtMs)
  return $result
}
function Wait-FixtureForeground([int]$timeoutSec) {
  return (WaitFor {
      $fgPid = [HdLaunch]::ForegroundPid()
      @(FixtureProcs | Where-Object { $_.Id -eq $fgPid }).Count -gt 0
    } $timeoutSec)
}

$fixRoot = Join-Path $env:TEMP 'homedeck-smoke-launch'
$bin = Join-Path $fixRoot 'bin'
$fixtureExe = Join-Path $bin 'LaunchFixture.exe'
$fixtureBExe = Join-Path $bin 'LaunchFixtureB.exe'
$handlerExe = Join-Path $bin 'SlowSteamHandler.exe'
$fixtureLog = Join-Path $bin 'fixture-starts.txt'
$uriLog = Join-Path $bin 'handler-uris.txt'
$steamRoot = Join-Path $fixRoot 'Steam'
$programs = Join-Path $fixRoot 'Programs'
$guardPrograms = Join-Path $fixRoot 'GuardPrograms'
$fastPrograms = Join-Path $fixRoot 'FastPrograms'
$steamEnv = @{ HOMEDECK_STEAM_ROOT = $steamRoot; HOMEDECK_LAUNCH_DELAY_MS = '2000' }
try {
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  New-Item -ItemType Directory -Force -Path $bin, (Join-Path $steamRoot 'steamapps'), $programs, $guardPrograms, $fastPrograms | Out-Null

  # Fixture game: a window that activates itself when shown (like a game),
  # logs its start, and closes after argv[0] ms.
  Add-Type -OutputAssembly $fixtureExe -OutputType WindowsApplication -ReferencedAssemblies ([Windows.Forms.Form].Assembly.Location), ([Drawing.Point].Assembly.Location) -TypeDefinition @"
using System;
using System.IO;
using System.Diagnostics;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public static class LaunchFixtureMain {
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [STAThread] public static void Main(string[] args) {
    int hold = 8000;
    if (args.Length > 0) { int.TryParse(args[0], out hold); }
    string dir = AppDomain.CurrentDomain.BaseDirectory;
    File.AppendAllText(Path.Combine(dir, "fixture-starts.txt"), "started pid=" + Process.GetCurrentProcess().Id + Environment.NewLine);
    var form = new Form();
    form.Text = "HomeDeck Launch Fixture";
    form.Width = 640; form.Height = 360;
    form.StartPosition = FormStartPosition.CenterScreen;
    form.Shown += (s, e) => { form.Activate(); SetForegroundWindow(form.Handle); };
    var timer = new Timer();
    timer.Interval = Math.Max(500, hold);
    timer.Tick += (s, e) => { timer.Stop(); form.Close(); };
    timer.Start();
    Application.Run(form);
  }
}
"@
  # Slow protocol handler: log the URI, sleep 2s, start the fixture.
  Add-Type -OutputAssembly $handlerExe -OutputType WindowsApplication -TypeDefinition @"
using System;
using System.IO;
using System.Diagnostics;
public static class SlowSteamHandlerMain {
  public static void Main(string[] args) {
    string dir = AppDomain.CurrentDomain.BaseDirectory;
    File.AppendAllText(Path.Combine(dir, "handler-uris.txt"), (args.Length > 0 ? args[0] : "") + Environment.NewLine);
    System.Threading.Thread.Sleep(2000);
    var info = new ProcessStartInfo(Path.Combine(dir, "LaunchFixture.exe"), "10000");
    info.UseShellExecute = false;
    Process.Start(info);
  }
}
"@
  [IO.File]::WriteAllText((Join-Path $steamRoot 'steamapps\appmanifest_9300001.acf'),
    "`"AppState`"`n{`n`t`"appid`"`t`t`"9300001`"`n`t`"name`"`t`t`"Launch Steam Slow`"`n`t`"StateFlags`"`t`t`"4`"`n}`n")
  $lnk = $shell.CreateShortcut((Join-Path $programs 'Launch Local Fixture.lnk'))
  $lnk.TargetPath = $fixtureExe
  $lnk.Arguments = '3000'
  $lnk.WorkingDirectory = $bin
  $lnk.Save()
  $lnk = $shell.CreateShortcut((Join-Path $fastPrograms 'Launch Fast Exit Fixture.lnk'))
  $lnk.TargetPath = $fixtureExe
  $lnk.Arguments = '500'
  $lnk.WorkingDirectory = $bin
  $lnk.Save()
  # B gets its own copy of the fixture so its path differs from A's (the
  # same-path dedupe must not be what drops the redelivered Enter).
  Copy-Item $fixtureExe $fixtureBExe
  $lnk = $shell.CreateShortcut((Join-Path $fastPrograms 'Launch Fast Exit Other.lnk'))
  $lnk.TargetPath = $fixtureBExe
  $lnk.Arguments = '500'
  $lnk.WorkingDirectory = $bin
  $lnk.Save()
  foreach ($pair in @(@('Guard Fixture A', $fixtureExe), @('Guard Fixture B', $fixtureBExe))) {
    $lnk = $shell.CreateShortcut((Join-Path $guardPrograms "$($pair[0]).lnk"))
    $lnk.TargetPath = $pair[1]
    $lnk.Arguments = '6000'
    $lnk.WorkingDirectory = $bin
    $lnk.Save()
  }

  $script:steamKeyCreated = -not (Test-Path 'HKCU:\Software\Classes\steam')
  if ($script:steamKeyCreated) {
    New-Item -Force -Path 'HKCU:\Software\Classes\steam\shell\open\command' | Out-Null
    Set-ItemProperty -Path 'HKCU:\Software\Classes\steam' -Name '(default)' -Value 'URL:Steam Protocol'
    Set-ItemProperty -Path 'HKCU:\Software\Classes\steam' -Name 'URL Protocol' -Value ''
    Set-ItemProperty -Path 'HKCU:\Software\Classes\steam\shell\open\command' -Name '(default)' -Value ("`"{0}`" `"%1`"" -f $handlerExe)
  } else {
    Log 'warn: HKCU steam: protocol already registered; leaving it alone'
  }

  if ($FastExitOnly) {
    Remove-Item -Force (Join-Path $shots 'fast_exit_checks.txt') -ErrorAction SilentlyContinue
    Test-FastExitSessions
    if ($failures.Count -gt 0) { throw ("FAST_EXIT_SMOKE FAIL: {0}" -f ($failures -join ', ')) }
    Log 'FAST_EXIT_SMOKE PASS'
    return
  }
  # Fresh profile with the Steam fixture imported (bare `s`), the folder
  # open and the game focused.
  function Open-SteamGame([string]$label, [hashtable]$envs) {
    Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
    Start-HomeDeck $envs
    [void](Wait-Uia 'library-open' 30)
    Focus-HomeDeck
    $ends0 = ScanEnds 'steam'
    $shell.SendKeys('s')
    Check "${label}_steam_scan" (WaitFor { (AppCount) -ge 1 -and (ScanEnds 'steam') -gt $ends0 } 60) ("apps={0}" -f (AppCount))
    [void](Invoke-Id 'library-open')
    [void](Invoke-Id 'library-folder-open')
    [void](Wait-Name "${label}_steam_focused" 'library-folder-page' 'focused Launch Steam Slow' 15)
  }

  # 1: control — the pre-M72 UI-thread ShellExecute stalls the window.
  $controlEnv = $steamEnv.Clone()
  $controlEnv.HOMEDECK_LAUNCH_SYNC = '1'
  Open-SteamGame 'launch_control' $controlEnv
  Check 'launch_control_detail_open' (Invoke-Id 'game-detail-open') 'InvokePattern'
  [void](Wait-Name 'launch_control_detail_state' 'game-detail-state' 'game=Launch Steam Slow')
  Focus-HomeDeck
  $mark = TraceCount
  Check 'launch_control_play_invoked' (Invoke-Id 'game-detail-play') 'InvokePattern'
  $p = Probe-Launch 3500
  Check 'launch_control_stalls' ($p.Timeouts -ge 1) ("timeouts={0} of {1} (UI-thread ShellExecute must stall)" -f $p.Timeouts, $p.Probes)
  $lines = TraceLines $mark
  Check 'launch_control_trace_ui_thread' (@($lines | Where-Object { $_ -match '^launch_dispatch path=uri thread=ui ' }).Count -eq 1) (($lines | Where-Object { $_ -match '^launch_' }) -join ' | ')
  [void](WaitFor { (FixtureStarts) -ge 1 } 10)
  Stop-HomeDeck
  Stop-Fixtures
  Remove-Item -Force $fixtureLog, $uriLog -ErrorAction SilentlyContinue

  # 2: worker — tile Enter plus a second Enter in flight. HomeDeck goes
  # fullscreen first (F11): the fullscreen-on-launch resize is a separate
  # UI-thread step (up to ~250ms on this runner) after the result, not the
  # ShellExecute stall this measures. Step 4 covers fullscreen on launch.
  Open-SteamGame 'launch_enter' $steamEnv
  $chrome = Test-LaunchFullscreenPrecondition -ReadState {
    [pscustomobject]@{
      Native = [HdLaunch]::IsPopup($hwnd); Saved = FullscreenSaved
      Foreground = [HdLaunch]::GetForegroundWindow() -eq $hwnd
      Hwnd = $hwnd.ToInt64(); Pid = $proc.Id
      ForegroundHwnd = [HdLaunch]::GetForegroundWindow().ToInt64()
      ForegroundPid = [HdLaunch]::ForegroundPid()
    }
  } -ReadNative { [HdLaunch]::IsPopup($hwnd) } -SetWindowed {
    # Normalize only the fixture through its real HWND handler. The
    # transition under test still comes from one global SendKeys F11.
    [void][HdLaunch]::PostMessage($hwnd, 0x0100, [IntPtr]0x7A, [IntPtr]0x00570001)
  } -Focus { Focus-HomeDeck } -SendGlobalF11 { Key '{F11}' } -Wait {
    param($condition, $seconds) WaitFor $condition $seconds
  } -Record { param($phase, $state) Write-LaunchChromeEvidence $phase $state } -Diagnose {
    param($label)
    try { Dump-Diag $label } catch { Log "chrome failure diagnostic failed: $_" }
  }
  Check 'launch_enter_windowed_foreground_setup' $chrome.SetupOk 'native and saved windowed, HomeDeck foreground before global F11'
  Check 'launch_enter_fullscreen_first' $chrome.TransitionOk 'one global F11 before the Steam launches (5s)'
  Focus-HomeDeck
  Start-Sleep -Milliseconds 800
  $mark = TraceCount
  $shell.SendKeys('{ENTER}')
  $p = Probe-Launch 7000 500
  Shot 'steam_enter'
  Check 'launch_enter_no_probe_timeouts' ($p.Timeouts -eq 0) ("timeouts={0} of {1} probes, max={2}ms" -f $p.Timeouts, $p.Probes, $p.MaxMs)
  $lines = TraceLines $mark
  $traceText = ($lines | Where-Object { $_ -match '^launch_' }) -join ' | '
  $dispatch = @($lines | Where-Object { $_ -match '^launch_dispatch path=uri thread=worker ms=(\d+)' })
  Check 'launch_enter_trace_dispatch_worker' ($dispatch.Count -eq 1) $traceText
  $dispatchMs = if ($dispatch.Count -ge 1 -and $dispatch[0] -match 'ms=(\d+)') { [int]$Matches[1] } else { -1 }
  Check 'launch_enter_dispatch_fast' ($dispatchMs -ge 0 -and $dispatchMs -lt 100) ("dispatch ms={0}" -f $dispatchMs)
  $results = @($lines | Where-Object { $_ -match '^launch_result ok=true ms=(\d+)' })
  $resultMs = if ($results.Count -ge 1 -and $results[0] -match 'ms=(\d+)') { [int]$Matches[1] } else { -1 }
  Check 'launch_enter_trace_result' ($results.Count -eq 1 -and $resultMs -ge 1900) ("results={0} ms={1}" -f $results.Count, $resultMs)
  Check 'launch_enter_second_dropped' (@($lines | Where-Object { $_ -match '^launch_dropped in_flight' }).Count -ge 1) $traceText
  [void](WaitFor { (FixtureStarts) -ge 1 } 10)
  Start-Sleep -Milliseconds 1000
  Check 'launch_enter_one_uri' ((UrisLogged) -eq 1) ("uris={0}" -f (UrisLogged))
  Check 'launch_enter_one_fixture' ((FixtureStarts) -eq 1 -and (FixtureProcs).Count -eq 1) ("starts={0} procs={1}" -f (FixtureStarts), (FixtureProcs).Count)
  $fg = ($p.FgAtMs -ge 0) -or (Wait-FixtureForeground 5)
  Check 'launch_enter_fixture_foreground' $fg ("foreground pid={0} fixture={1}" -f [HdLaunch]::ForegroundPid(), ((FixtureProcs | ForEach-Object { $_.Id }) -join ','))
  Shot 'steam_enter_fixture'
  Stop-Fixtures
  Focus-HomeDeck
  [void](Wait-Name 'launch_enter_recents_once' 'recents-state' 'count=1 first=Launch Steam Slow' 15)

  # 3: worker — UIA detail Play (Dart launch path).
  Remove-Item -Force $fixtureLog, $uriLog -ErrorAction SilentlyContinue
  [void](Wait-Name 'launch_play_back_on_game' 'library-folder-page' 'focused Launch Steam Slow' 15)
  Check 'launch_play_detail_open' (Invoke-Id 'game-detail-open') 'InvokePattern'
  [void](Wait-Name 'launch_play_detail_state' 'game-detail-state' 'game=Launch Steam Slow')
  Focus-HomeDeck
  $mark = TraceCount
  Check 'launch_play_invoked' (Invoke-Id 'game-detail-play') 'InvokePattern'
  $p = Probe-Launch 7000
  Check 'launch_play_no_probe_timeouts' ($p.Timeouts -eq 0) ("timeouts={0} of {1} probes, max={2}ms" -f $p.Timeouts, $p.Probes, $p.MaxMs)
  $lines = TraceLines $mark
  $traceText = ($lines | Where-Object { $_ -match '^launch_' }) -join ' | '
  Check 'launch_play_trace' (@($lines | Where-Object { $_ -match '^launch_dispatch path=uri thread=worker ' }).Count -eq 1 -and @($lines | Where-Object { $_ -match '^launch_result ok=true ' }).Count -eq 1) $traceText
  [void](WaitFor { (FixtureStarts) -ge 1 } 10)
  Start-Sleep -Milliseconds 1000
  Check 'launch_play_one_fixture' ((UrisLogged) -eq 1 -and (FixtureStarts) -eq 1 -and (FixtureProcs).Count -eq 1) ("uris={0} starts={1} procs={2}" -f (UrisLogged), (FixtureStarts), (FixtureProcs).Count)
  $fg = ($p.FgAtMs -ge 0) -or (Wait-FixtureForeground 5)
  Check 'launch_play_fixture_foreground' $fg ("foreground pid={0}" -f [HdLaunch]::ForegroundPid())
  Check 'launch_play_page_closed' ($null -eq (Find-Uia 'game-detail-state')) 'detail page closed after the launch returned'
  Stop-Fixtures
  Stop-HomeDeck

  # 4: local .exe through a .lnk — worker launch, watch, restore on exit.
  Remove-Item -Force $fixtureLog -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  # The 1s delay is the window the probes measure: they stop before the
  # result, so the fullscreen-on-launch resize after it (~250ms on CI) is
  # not counted as a launch stall.
  Start-HomeDeck @{ HOMEDECK_START_MENU_ROOT = $programs; HOMEDECK_LAUNCH_DELAY_MS = '1000' }
  [void](Wait-Uia 'library-open' 30)
  Focus-HomeDeck
  $ends0 = ScanEnds 'start_menu'
  $shell.SendKeys('p')
  Check 'launch_local_scan_p' (WaitFor { (AppCount) -ge 1 -and (ScanEnds 'start_menu') -gt $ends0 } 60) ("apps={0}" -f (AppCount))
  [void](Invoke-Id 'library-open')
  [void](Invoke-Id 'library-folder-open')
  [void](Wait-Name 'launch_local_focused' 'library-folder-page' 'focused Launch Local Fixture' 15)
  Focus-HomeDeck
  Start-Sleep -Milliseconds 500
  Check 'launch_local_windowed_before' (-not [HdLaunch]::IsPopup($hwnd)) 'HomeDeck windowed before the launch'
  $mark = TraceCount
  $shell.SendKeys('{ENTER}')
  $p = Probe-Launch 800
  Check 'launch_local_no_probe_timeouts' ($p.Timeouts -eq 0) ("timeouts={0} of {1} probes, max={2}ms" -f $p.Timeouts, $p.Probes, $p.MaxMs)
  [void](WaitFor { @(TraceLines $mark | Where-Object { $_ -match '^launch_result ' }).Count -ge 1 } 10)
  $lines = TraceLines $mark
  Check 'launch_local_trace' (@($lines | Where-Object { $_ -match '^launch_dispatch path=exe thread=worker ' }).Count -eq 1 -and @($lines | Where-Object { $_ -match '^launch_result ok=true ' }).Count -eq 1) (($lines | Where-Object { $_ -match '^launch_' }) -join ' | ')
  Check 'launch_local_one_fixture' (WaitFor { (FixtureStarts) -eq 1 } 10) ("starts={0}" -f (FixtureStarts))
  Check 'launch_local_fullscreen_for_launch' (WaitFor { [HdLaunch]::IsPopup($hwnd) } 5) 'fullscreen on launch entered'
  Log ("  local fixture foreground: {0}" -f ((Wait-FixtureForeground 3)))
  Shot 'local_running'
  $exited = WaitFor { (FixtureProcs).Count -eq 0 } 15
  Check 'launch_local_fixture_exited' $exited 'fixture closed itself'
  $restored = WaitFor { (-not [HdLaunch]::IsPopup($hwnd)) -and [HdLaunch]::GetForegroundWindow() -eq $hwnd } 10
  Check 'launch_local_restored_on_exit' $restored ("popup={0} foreground={1}" -f [HdLaunch]::IsPopup($hwnd), ([HdLaunch]::GetForegroundWindow() -eq $hwnd))
  $ended = WaitFor { $j = RecentsJson; $null -ne $j -and @($j.entries).Count -eq 1 -and $null -ne $j.entries[0].endedAt } 10
  Check 'launch_local_watch_ended_session' $ended ("recents.json={0}" -f $(if (Test-Path $recentsFile) { Get-Content $recentsFile -Raw } else { '<none>' }))
  Shot 'local_restored'
  Stop-HomeDeck

  # 5: a hook-timeout redelivery of Enter, after a fast launch reported and
  # the mirror moved to another tile. The posted WM_KEYDOWN skips the hook,
  # as the redelivered key does, and reaches the window-procedure Enter.
  # Within 1.5s of the dispatch it is dropped (the in-flight drop and the
  # same-path dedupe both miss it); after 1.5s the same post launches B.
  Remove-Item -Force $fixtureLog -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Start-HomeDeck @{ HOMEDECK_START_MENU_ROOT = $guardPrograms }
  [void](Wait-Uia 'library-open' 30)
  Focus-HomeDeck
  $ends0 = ScanEnds 'start_menu'
  $shell.SendKeys('p')
  Check 'launch_guard_scan_p' (WaitFor { (AppCount) -ge 2 -and (ScanEnds 'start_menu') -gt $ends0 } 60) ("apps={0}" -f (AppCount))
  [void](Invoke-Id 'library-open')
  [void](Invoke-Id 'library-folder-open')
  [void](Wait-Name 'launch_guard_focused_a' 'library-folder-page' 'focused Guard Fixture A' 15)
  Focus-HomeDeck
  Start-Sleep -Milliseconds 500
  $mark = TraceCount
  $shell.SendKeys('{ENTER}')
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $reported = WaitFor { @(TraceLines $mark | Where-Object { $_ -match '^launch_result ok=true ' }).Count -ge 1 } 5
  Check 'launch_guard_a_reported' $reported (((TraceLines $mark) | Where-Object { $_ -match '^launch_' }) -join ' | ')
  # Bare Right, as the hook posts it (WM_HOMEDECK_NUDGE = WM_APP + 0x24).
  [void][HdLaunch]::PostMessage($hwnd, 0x8024, [IntPtr]0x27, [IntPtr]::Zero)
  $moved = WaitFor { (UiaName 'library-folder-page').Contains('focused Guard Fixture B') } 2
  Start-Sleep -Milliseconds 150
  $postedAt = $sw.ElapsedMilliseconds
  Check 'launch_guard_focus_moved' ($moved -and $postedAt -lt 1300) ("focus on B={0} redelivered Enter at {1}ms after the press (must be under 1300)" -f $moved, $postedAt)
  # WM_KEYDOWN VK_RETURN, scan code 0x1C.
  [void][HdLaunch]::PostMessage($hwnd, 0x0100, [IntPtr]0x0D, [IntPtr]0x001C0001)
  [void](WaitFor { @(TraceLines $mark | Where-Object { $_ -match '^launch_focused_guard_dropped' }).Count -ge 1 } 2)
  Start-Sleep -Milliseconds 500
  $lines = TraceLines $mark
  Check 'launch_guard_redelivery_dropped' (@($lines | Where-Object { $_ -match '^launch_focused_guard_dropped' }).Count -eq 1 -and @($lines | Where-Object { $_ -match '^launch_dispatch ' }).Count -eq 1 -and (FixtureStarts) -eq 1) ("starts={0} | {1}" -f (FixtureStarts), (($lines | Where-Object { $_ -match '^launch_' }) -join ' | '))
  while ($sw.ElapsedMilliseconds -lt 1800) { Start-Sleep -Milliseconds 50 }
  [void][HdLaunch]::PostMessage($hwnd, 0x0100, [IntPtr]0x0D, [IntPtr]0x001C0001)
  $launchedB = WaitFor { (FixtureStarts) -eq 2 } 10
  $lines = TraceLines $mark
  Check 'launch_guard_expires' ($launchedB -and @($lines | Where-Object { $_ -match '^launch_dispatch .*LaunchFixtureB\.exe' }).Count -eq 1 -and @($lines | Where-Object { $_ -match '^launch_dispatch path=exe thread=worker ' }).Count -eq 2 -and @($lines | Where-Object { $_ -match '^launch_focused_guard_dropped' }).Count -eq 1) ("starts={0} | {1}" -f (FixtureStarts), (($lines | Where-Object { $_ -match '^launch_' }) -join ' | '))
  Stop-Fixtures
} finally {
  if ($proc) { Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  Get-Process LaunchFixture, LaunchFixtureB, SlowSteamHandler -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  if ($script:steamKeyCreated) { Remove-Item -Recurse -Force 'HKCU:\Software\Classes\steam' -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 500
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("LAUNCH_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Log 'LAUNCH_SMOKE PASS'
exit 0
