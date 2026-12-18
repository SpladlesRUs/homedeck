# Safe Native launch focus regression. Global keys + real UIA peers only.
# Fresh isolated profile restored in finally; only harmless per-target counters.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe')
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
using System.Collections.Generic;
using System.Diagnostics;
using System.Threading;
public static class HdPage {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  [DllImport("kernel32.dll", CharSet=CharSet.Unicode, SetLastError=true)] static extern uint GetLongPathName(string p, StringBuilder b, uint n);
  public static string LongPath(string path) {
    var b = new StringBuilder(32768);
    uint n = GetLongPathName(path, b, (uint)b.Capacity);
    if (n == 0 || n >= b.Capacity) throw new System.ComponentModel.Win32Exception(Marshal.GetLastWin32Error());
    return b.ToString();
  }
  static volatile bool probing;
  static Thread probe;
  static readonly List<string> samples = new List<string>();
  public static void StartProbe(IntPtr h) {
    probing = true;
    probe = new Thread(() => {
      while (probing) {
        var clock = Stopwatch.StartNew(); IntPtr r;
        bool ok = SendMessageTimeout(h, 0, IntPtr.Zero, IntPtr.Zero, 2, 1000, out r) != IntPtr.Zero;
        lock(samples) { samples.Add(DateTime.UtcNow.ToString("o") + "," + ok + "," + clock.ElapsedMilliseconds); }
        Thread.Sleep(250);
      }
    });
    probe.IsBackground = true; probe.Start();
  }
  public static string[] StopProbe() {
    probing = false;
    if (probe != null) probe.Join(2000);
    lock(samples) { return samples.ToArray(); }
  }
  public static string Children(IntPtr p) {
    var sb = new StringBuilder();
    EnumChildWindows(p, (h, l) => { var c = new StringBuilder(256); GetClassName(h, c, 256); sb.AppendFormat("[{0}|v={1}] ", c, IsWindowVisible(h)); return true; }, IntPtr.Zero);
    return sb.ToString();
  }
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$lib = Join-Path $env:APPDATA 'Horton Press\HomeDeck\library.json'
$failures = New-Object System.Collections.Generic.List[string]
function Log($m) { Write-Host ("[{0}] {1}" -f (Get-Date).ToString('HH:mm:ss.fff'), $m) }
function Check($name, [bool]$ok, $detail) {
  if (-not $ok) { $failures.Add($name) }
  Log ("CHECK {0}: {1} -- {2}" -f $name, $(if ($ok) { 'PASS' } else { 'FAIL' }), $detail)
}
function AppCount() {
  if (-not (Test-Path $lib)) { return 0 }
  try { return @((Get-Content $lib -Raw | ConvertFrom-Json).apps).Count } catch { return 0 }
}
# Finished bare-key imports (lib/core/scan_trace.dart). library.json has the
# apps before the import returns, and its completion focuses the first game
# (opening that folder if the Library is up), so navigate after this moves.
function ScanEnds([string]$label) {
  $t = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
  if (-not (Test-Path $t)) { return 0 }
  return @(Select-String -Path $t -SimpleMatch "scan_end $label ").Count
}
function WaitFor([scriptblock]$cond, [int]$timeoutSec) {
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    if (& $cond) { return $true }
    Start-Sleep -Milliseconds 200
  }
  return [bool](& $cond)
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero
function Focus-HomeDeck() {
  for ($i = 0; $i -lt 5; $i++) {
    [void][HdPage]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdPage]::GetForegroundWindow() -eq $hwnd) { return }
  }
  Log 'warn: HomeDeck is not foreground'
}
function Send-Keys([string]$keys) {
  if ([HdPage]::GetForegroundWindow() -ne $hwnd) { throw 'Foreground lost before global input' }
  $shell.SendKeys($keys)
}

function Find-Uia([string]$automationId) {
  $root = [Windows.Automation.AutomationElement]::FromHandle($hwnd)
  $cond = New-Object Windows.Automation.PropertyCondition(
    [Windows.Automation.AutomationElement]::AutomationIdProperty, $automationId)
  try { return $root.FindFirst([Windows.Automation.TreeScope]::Descendants, $cond) } catch { return $null }
}
function Wait-Uia([string]$automationId, [int]$timeoutSec) {
  $el = $null
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    $el = Find-Uia $automationId
    if ($null -ne $el) { return $el }
    Start-Sleep -Milliseconds 200
  }
  return $null
}
function Wait-Gone([string]$automationId, [int]$timeoutSec) {
  return (WaitFor { $null -eq (Find-Uia $automationId) } $timeoutSec)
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
function Invoke-Pattern([string]$automationId) {
  $el = Wait-Uia $automationId 15
  $pattern = $null
  if (-not $el -or -not $el.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) { throw "Invoke missing: $automationId" }
  return $pattern
}
# Polls the library-folder-page Name until it contains $expected.
function Wait-Page([string]$label, [string]$expected, [int]$timeoutSec = 10) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ok = WaitFor { (UiaName 'library-folder-page').Contains($expected) } $timeoutSec
  Check $label $ok ("after {0:N0}ms name='{1}' expected~'{2}'" -f $sw.ElapsedMilliseconds, (UiaName 'library-folder-page'), $expected)
  if (-not $ok) { Dump-Diag $label; throw "Page state mismatch: $label" }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdPage]::Children($hwnd))
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 40 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
  } catch { Log "  uia dump failed: $_" }
  try {
    $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
    [Drawing.Graphics]::FromImage($bmp).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
    New-Item -ItemType Directory -Force -Path smoke-diag | Out-Null
    $bmp.Save((Join-Path $PWD "smoke-diag\focus_$label.png"))
  } catch { Log "  screenshot failed: $_" }
}


# Unlike the older paging fixture, preserve an existing profile for authorized
# local runs as well as isolated CI. Never scan an installed store or game.
$fixtureRoot = Join-Path $env:TEMP ('homedeck-focus-' + [Guid]::NewGuid().ToString('N'))
$profileDir = Split-Path $lib
$backup = $profileDir + '.focus-' + [Guid]::NewGuid().ToString('N')
$profileDirMoved = $false
$profileDirOwned = $false
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
$started = Get-Date
$dumpsPath = Join-Path $env:LOCALAPPDATA 'CrashDumps'
function Dump-State {
  return @((Get-ChildItem $dumpsPath -Filter 'homedeck.exe*.dmp' -ErrorAction SilentlyContinue) | ForEach-Object { $_.FullName + ':' + $_.LastWriteTimeUtc.Ticks })
}
$dumpsBefore = Dump-State
function Profile-State {
  if (-not (Test-Path $profileDir)) { return '' }
  return ((Get-ChildItem $profileDir -File -Recurse -Force | Sort-Object FullName | ForEach-Object { $_.FullName.Substring($profileDir.Length) + ':' + (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash }) -join "`n")
}
$profileDirBefore = Profile-State
$traceMark = New-HdTraceMark -Lines @(if (Test-Path $trace) { Get-Content $trace -Encoding UTF8 })
$runPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

function Read-RunValue {
  try {
    $properties = Get-ItemProperty $runPath -ErrorAction Stop
    $entry = $properties.PSObject.Properties['HomeDeck']
    if ($null -eq $entry) { return $null }
    return $entry.Value
  }
  catch {
    if ($_.FullyQualifiedErrorId -match 'PropertyNotFound|PathNotFound|ItemNotFound') { return $null }
    throw
  }
}
function Add-FocusCleanupFailure($State, [string]$Name, $Failure) {
  $message = "cleanup $Name -- $Failure"
  $State.Failures.Add("cleanup $Name")
  $State.Messages.Add($message)
  $exception = if ($Failure -is [Management.Automation.ErrorRecord]) { $Failure.Exception } else { [Exception]::new([string]$Failure) }
  $State.Errors.Add($exception)
  # Reporting cannot become a prerequisite for restoration or recording failure.
  try { [Console]::Error.WriteLine("CLEANUP FAIL: $message") } catch {}
}
function Invoke-FocusCleanupStep($State, [string]$Name, [scriptblock]$Action, [object[]]$Arguments = @()) {
  try { & $Action $State @Arguments | Out-Null; return $true }
  catch { Add-FocusCleanupFailure $State $Name $_; return $false }
}
function Test-FocusCleanupState($State, [string]$Name, [bool]$Ok, $Detail) {
  if (-not $Ok) { Add-FocusCleanupFailure $State $Name $Detail }
  try { Log ("CHECK {0}: {1} -- {2}" -f $Name, $(if ($Ok) { 'PASS' } else { 'FAIL' }), $Detail) }
  catch { Add-FocusCleanupFailure $State "logging $Name" $_ }
}
function Assert-FocusSmokeResult($Primary, $State) {
  if (-not $Primary -and $State.Failures.Count -eq 0) { return }
  $message = "LIBRARY_LAUNCH_SMOKE FAIL: " + ($State.Failures -join ', ')
  $errors = New-Object 'System.Collections.Generic.List[Exception]'
  if ($Primary) {
    $message += "; original failure: $Primary; " + $Primary.ScriptStackTrace
    $errors.Add($Primary.Exception)
  }
  foreach ($cleanupException in $State.Errors) { $errors.Add($cleanupException) }
  $message += "; " + ($State.Messages -join '; ')
  $message += "; backup (if retained): $backup; fixtures (if retained): $fixtureRoot"
  if ($errors.Count -gt 0) { throw [AggregateException]::new($message, [Exception[]]$errors.ToArray()) }
  throw $message
}

$runBefore = Read-RunValue
$envBefore = @{}
New-Item -ItemType Directory -Force -Path smoke-library-launch | Out-Null
Start-Transcript -Path 'smoke-library-launch/transcript.txt' -Force | Out-Null
. (Join-Path $PSScriptRoot 'windows_focus_counter.ps1')
$seenCounterPids = @{}
function Owned-CounterProcesses {
  $lines = @((Get-ChildItem $fixtureRoot -Filter fixture-starts.txt -Recurse -ErrorAction SilentlyContinue) | ForEach-Object { Get-Content -LiteralPath $_.FullName })
  foreach ($counterPid in @(Get-FocusCounterPids $lines)) {
    $counterProcess = Get-Process -Id $counterPid -ErrorAction SilentlyContinue
    if ($null -eq $counterProcess) { continue }
    try {
      [void]$counterProcess.Handle
      if ($counterProcess.HasExited) { continue }
      if (-not $counterProcess.Path) { throw "Counter PID $counterPid has no readable image" }
      $image = [HdPage]::LongPath($counterProcess.Path)
    } catch {
      if ($counterProcess.HasExited) { continue }
      throw
    }
    if (Test-FocusCounterImage ([HdPage]::LongPath($fixtureRoot)) $image) {
      if (-not $seenCounterPids.ContainsKey($counterPid)) {
        $seenCounterPids[$counterPid] = $true
        Log "COUNTER_PROCESS pid=$counterPid image=$image"
      }
      $counterProcess
    }
  }
}
function Counts {
  return [int[]]@(1..14 | ForEach-Object {
    $log = Join-Path $fixtureRoot ('Fixture{0:D2}\fixture-starts.txt' -f $_)
    if (Test-Path $log) { @(Get-Content $log).Count } else { 0 }
  })
}
function Trace-New {
  return @(Get-HdTraceSince -Lines @(Get-HdCompleteTrace -Path $trace -Window $hwnd) -Mark $traceMark)
}
function Counter-Check($label, [int[]]$before, [int]$expected = 0) {
  $after = Counts
  $ok = Test-FocusCounterDelta $before $after $expected
  Check $label $ok ("before={0} after={1} expected={2}" -f ($before -join ','), ($after -join ','), $expected)
  if (-not $ok) { Dump-Diag $label; throw "Counter mismatch: $label" }
}
function Need($ok, $message) { if (-not $ok) { Dump-Diag $message; throw $message } }
function Enter-Once([string]$label, [int]$expected, [scriptblock]$beforeEnter = {}, [string]$keys = '{ENTER}') {
  $before = Counts
  $dispatches = @((Trace-New) | Select-String -SimpleMatch 'launch_dispatch ').Count
  Need ([HdPage]::GetForegroundWindow() -eq $hwnd) "$label foreground"
  & $beforeEnter
  Send-Keys $keys
  Need (WaitFor { (Counts)[$expected - 1] -gt $before[$expected - 1] } 10) "$label launch missing"
  # Observe the harmless window until it exits; then catch extra deliveries.
  Need (WaitFor { @(Owned-CounterProcesses).Count -eq 0 } 10) "$label counter exit"
  Counter-Check $label $before $expected
  Check "$label dispatch" (@((Trace-New) | Select-String -SimpleMatch 'launch_dispatch ').Count -eq $dispatches + 1) 'exactly one native/Dart dispatch'
  Focus-HomeDeck
}
$primaryFailure = $null
$cleanupState = @{
  Failures=$failures; Errors=(New-Object 'System.Collections.Generic.List[Exception]')
  Messages=(New-Object 'System.Collections.Generic.List[string]')
  AppStopped=$false; CounterCleanupOk=$true; ProfileVerified=$false
  RunNeedsRestore=$true; Samples=@(); ProbesRead=$false; Trace=@()
  TraceRead=$false; Events=@(); EventsRead=$false; Terminal=$null
}
try {
  Need (@(Get-Process homedeck -ErrorAction SilentlyContinue).Count -eq 0) 'Stop existing HomeDeck before fixture'
  New-Item -ItemType Directory -Force -Path $fixtureRoot | Out-Null
  $programs = Join-Path $fixtureRoot 'Programs'
  New-Item -ItemType Directory -Path $programs | Out-Null
  $source = Get-Content (Join-Path $PSScriptRoot 'fixtures/FocusCounter.cs') -Raw
  $firstExe = $null
  foreach ($n in 1..14) {
    $dir = Join-Path $fixtureRoot ('Fixture{0:D2}' -f $n)
    New-Item -ItemType Directory -Path $dir | Out-Null
    $counterExe = Join-Path $dir 'FocusCounter.exe'
    if ($null -eq $firstExe) {
      Add-Type -OutputAssembly $counterExe -OutputType WindowsApplication -ReferencedAssemblies ([Windows.Forms.Form].Assembly.Location), ([Drawing.Point].Assembly.Location) -TypeDefinition $source
      $firstExe = $counterExe
    } else { Copy-Item -LiteralPath $firstExe -Destination $counterExe }
    $suffix = if ($n -eq 1) { 'First Pilot' } elseif ($n -eq 4) { 'Shared Pilot' } else { 'Counter' }
    $title = 'Fixture {0:D2} {1}' -f $n, $suffix
    $link = $shell.CreateShortcut((Join-Path $programs "$title.lnk"))
    $link.TargetPath = $counterExe
    $link.Arguments = '2500'
    $link.WorkingDirectory = $dir
    $link.Save()
  }
  if (Test-Path $profileDir) { Move-Item -LiteralPath $profileDir -Destination $backup; $profileDirMoved = $true }
  $profileDirOwned = $true
  $roots = @{
    HOMEDECK_SKIP_FIRST_RUN = '1'; HOMEDECK_START_MENU_ROOT = $programs
    HOMEDECK_STEAM_ROOT = (Join-Path $fixtureRoot 'empty-steam')
    HOMEDECK_EPIC_ROOT = (Join-Path $fixtureRoot 'empty-epic')
    HOMEDECK_GOG_ROOT = (Join-Path $fixtureRoot 'empty-gog')
    HOMEDECK_LAUNCH_SYNC = $null; HOMEDECK_LAUNCH_DELAY_MS = $null
    HOMEDECK_LAUNCH_WAIT_FOR_EXIT_TEST = $null
  }
  foreach ($key in $roots.Keys) {
    $envBefore[$key] = [Environment]::GetEnvironmentVariable($key, 'Process')
    [Environment]::SetEnvironmentVariable($key, $roots[$key], 'Process')
  }
  $proc = Start-Process $Exe -ArgumentList '--skip-first-run' -PassThru
  Need (WaitFor { $proc.Refresh(); $script:hwnd = $proc.MainWindowHandle; $hwnd -ne [IntPtr]::Zero } 60) 'HomeDeck window missing'
  [HdPage]::StartProbe($hwnd)
  Focus-HomeDeck
  Need ([HdPage]::GetForegroundWindow() -eq $hwnd) 'Import foreground'
  $ends0 = ScanEnds 'start_menu'
  Send-Keys 'p'
  Need (WaitFor { (AppCount) -eq 14 -and (ScanEnds 'start_menu') -gt $ends0 } 60) '14 safe Native fixtures not imported'
  Need (Invoke-Id 'library-open') 'Library open'
  Need (Invoke-Id 'library-folder-open') 'Native open'
  Wait-Page 'initial first' 'focused Fixture 01 First Pilot'
  foreach ($case in @('rapid', '1200ms', 'UIA back/open', 'Escape/UIA reopen', 'UIA Back immediate Enter')) {
    Focus-HomeDeck
    Need ([HdPage]::GetForegroundWindow() -eq $hwnd) "$case foreground"
    Send-Keys '{DOWN}'
    Wait-Page "$case fourth" 'focused Fixture 04 Shared Pilot'
    $before = Counts
    $dispatches = @((Trace-New) | Select-String -SimpleMatch 'launch_dispatch ').Count
    $inputClock = [Diagnostics.Stopwatch]::StartNew()
    if ($case -eq 'rapid') {
      # One global input sequence: no intervening poll, delay or callback.
      Send-Keys '{ESC}{ENTER}'
    } elseif ($case -eq '1200ms') {
      Send-Keys '{ESC}'
      Start-Sleep -Milliseconds 1200
      Send-Keys '{ENTER}'
    } elseif ($case -eq 'UIA back/open') {
      Need (Invoke-Id 'library-folder-back') 'UIA back'
      Need (Invoke-Id 'library-folder-open') 'UIA reopen'
    } elseif ($case -eq 'UIA Back immediate Enter') {
      $pattern = Invoke-Pattern 'library-folder-back'
      # Prepare the pattern first; no root/state poll or delay after Invoke.
      $pattern.Invoke()
      Send-Keys '{ENTER}'
    } else {
      Send-Keys '{ESC}'
      Need (Invoke-Id 'library-folder-open') 'Escape UIA reopen'
    }
    Log ("INPUT {0} sequence-return-ms={1}" -f $case, $inputClock.ElapsedMilliseconds)
    Wait-Page "$case reopened first" 'focused Fixture 01 First Pilot'
    # M80/native safety proof: wait measured from reopen, not from a later
    # foreground helper. No injected accessibility callback is involved.
    $reopened = [Diagnostics.Stopwatch]::StartNew()
    while ($reopened.ElapsedMilliseconds -lt 1850) { Start-Sleep -Milliseconds 10 }
    Counter-Check "$case reopen zero" $before
    Check "$case reopen dispatch zero" (@((Trace-New) | Select-String -SimpleMatch 'launch_dispatch ').Count -eq $dispatches) 'all targets unchanged'
    Log ("INPUT {0} deliberate-enter-after-reopen-ms={1}" -f $case, $reopened.ElapsedMilliseconds)
    Enter-Once "$case deliberate first" 1
  }
  # Fresh real Down is allowed to choose 04; it must launch once, not 01.
  Send-Keys '{DOWN}'
  Wait-Page 'fresh fourth' 'focused Fixture 04 Shared Pilot'
  Enter-Once 'fresh deliberate fourth' 4
  # Prev/Next preserve row: return to root and reopen first before paging.
  Need (Invoke-Id 'library-folder-back') 'paging back'
  Need (Invoke-Id 'library-folder-open') 'paging open'
  Wait-Page 'paging first' 'focused Fixture 01 First Pilot'
  Need (Invoke-Id 'library-folder-next-page') 'Next'
  Wait-Page 'paging tenth' 'focused Fixture 10 Counter'
  Enter-Once 'page2 deliberate tenth' 10
  Need (Invoke-Id 'library-folder-prev-page') 'Previous'
  Wait-Page 'paging previous first' 'focused Fixture 01 First Pilot'
  Enter-Once 'previous deliberate first' 1
  $nextPattern = Invoke-Pattern 'library-folder-next-page'
  Enter-Once 'UIA Next immediate Enter tenth' 10 { $nextPattern.Invoke() }
  Wait-Page 'immediate Next tenth' 'focused Fixture 10 Counter'
  foreach ($control in @(
    @{ Label='Down immediate Enter'; Keys='{DOWN}{ENTER}'; Target=4 },
    @{ Label='Repeated Down immediate Enter'; Keys='{DOWN}{DOWN}{ENTER}'; Target=7 },
    @{ Label='Boundary Up immediate Enter'; Keys='{UP}{ENTER}'; Target=1 }
  )) {
    Need (Invoke-Id 'library-folder-back') 'arrow control back'
    Need (Invoke-Id 'library-folder-open') 'arrow control open'
    Wait-Page 'arrow control first' 'focused Fixture 01 First Pilot'
    Enter-Once $control.Label $control.Target {} $control.Keys
  }
  $r = [IntPtr]::Zero
  Check 'responsive' ([HdPage]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 1000, [ref]$r) -ne [IntPtr]::Zero) 'WM_NULL <=1s'
  $null=Get-HdCompleteTrace -Path $trace -Window $hwnd
} catch {
  $primaryFailure = $_
} finally {
  # Each attempt is independent. Diagnostics never gate stopping/restoration.
  [void](Invoke-FocusCleanupStep $cleanupState 'stop probes' { param($s)
    $s.Samples = @([HdPage]::StopProbe()); $s.ProbesRead = $true
  })
  # Completeness includes live native counters, so capture before killing the
  # owned app. Failure is recorded independently and never prevents cleanup.
  [void](Invoke-FocusCleanupStep $cleanupState 'trace read' { param($s)
    $s.Terminal=Open-HdTerminalTrace -Path $trace -Window $hwnd
    $s.Trace = @(Get-HdTraceSince -Lines $s.Terminal.Prefix.Prefix -Mark $traceMark)
    $s.TraceRead = $true
  })
  $cleanupState.AppStopped = $null -eq $proc
  [void](Invoke-FocusCleanupStep $cleanupState 'stop HomeDeck' { param($s)
    if ($proc) {
      if (-not $proc.HasExited) { [void]$proc.Handle; $proc.Kill() }
      if (-not $proc.WaitForExit(5000)) { throw 'Owned HomeDeck did not exit; profile and backup retained' }
    }
    $s.AppStopped = $true
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'terminal trace read' { param($s)
    if(-not $s.AppStopped){throw 'Terminal trace requires confirmed owned app exit'}
    $terminalLines=@(Complete-HdTerminalTrace -Path $trace -Terminal $s.Terminal)
    $s.Trace=@(Get-HdTraceSince -Lines $terminalLines -Mark $traceMark)
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'terminal trace close' { param($s)
    Close-HdTerminalTrace $s.Terminal
  })
  if (-not (Invoke-FocusCleanupStep $cleanupState 'owned counter discovery' { param($s)
    Owned-CounterProcesses | ForEach-Object {
      $owned = $_
      if (-not (Invoke-FocusCleanupStep $s "stop owned counter $($owned.Id)" { param($state, $process)
        if (-not $process.HasExited) { [void]$process.Handle; $process.Kill() }
        if (-not $process.WaitForExit(5000)) { throw "Owned counter $($process.Id) did not exit" }
      } -Arguments @($owned))) { $s.CounterCleanupOk = $false }
    }
  })) { $cleanupState.CounterCleanupOk = $false }

  [void](Invoke-FocusCleanupStep $cleanupState 'remove test profile' { param($s)
    if (-not $s.AppStopped) { throw 'App may still use the test profile; profile and backup retained' }
    if ($profileDirMoved -and -not (Test-Path -LiteralPath $backup -PathType Container)) { throw 'Original backup missing; test profile retained' }
    if ($profileDirOwned -and (Test-Path -LiteralPath $profileDir)) {
      Remove-Item -LiteralPath $profileDir -Recurse -Force -ErrorAction Stop
    }
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'restore profile' { param($s)
    if (-not $s.AppStopped) { throw 'Cannot safely restore profile while app is alive; backup retained' }
    if ($profileDirMoved) {
      if (Test-Path -LiteralPath $profileDir) { throw 'Profile path still occupied; original backup retained, never merged/overwritten' }
      # Copy first; delete the original backup only after byte verification.
      Copy-Item -LiteralPath $backup -Destination $profileDir -Recurse -Force -ErrorAction Stop
    }
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'verify profile' { param($s)
    $s.ProfileVerified = (Profile-State) -ceq $profileDirBefore
    Test-FocusCleanupState $s 'profile byte-identical' $s.ProfileVerified 'original profile restored'
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'remove verified backup' { param($s)
    if ($profileDirMoved -and $s.ProfileVerified -and $s.AppStopped) {
      Remove-Item -LiteralPath $backup -Recurse -Force -ErrorAction Stop
    }
  })
  foreach ($key in $envBefore.Keys) {
    [void](Invoke-FocusCleanupStep $cleanupState "restore environment $key" { param($s, $name, $value)
      if ($null -eq $value) {
        $path = 'Env:\' + $name
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -ErrorAction Stop }
      } else { [Environment]::SetEnvironmentVariable($name, $value, 'Process') }
    } -Arguments @($key, $envBefore[$key]))
  }
  [void](Invoke-FocusCleanupStep $cleanupState 'read Run value' { param($s)
    $s.RunNeedsRestore = $runBefore -cne (Read-RunValue)
    Test-FocusCleanupState $s 'Run unchanged' (-not $s.RunNeedsRestore) 'original HKCU Run HomeDeck'
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'restore Run value' { param($s)
    if ($s.RunNeedsRestore -and $proc) {
      if ($null -eq $runBefore) {
        try { Remove-ItemProperty $runPath -Name HomeDeck -ErrorAction Stop }
        catch { if ($_.FullyQualifiedErrorId -notmatch 'PropertyNotFound|PathNotFound|ItemNotFound') { throw } }
      } else { Set-ItemProperty $runPath -Name HomeDeck -Value $runBefore -ErrorAction Stop }
    }
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'verify restored Run' { param($s)
    Test-FocusCleanupState $s 'Run restored' ($runBefore -ceq (Read-RunValue)) 'original HKCU Run HomeDeck'
  })

  # Collect every diagnostic independently after the essential restoration.
  [void](Invoke-FocusCleanupStep $cleanupState 'diagnostic directory' { param($s)
    New-Item -ItemType Directory -Force -Path smoke-library-launch -ErrorAction Stop
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'trace write' { param($s)
    if ($s.TraceRead) { $s.Trace | Set-Content -Encoding UTF8 'smoke-library-launch/focus-trace.txt' -ErrorAction Stop }
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'probe diagnostics' { param($s)
    if (-not $s.ProbesRead) { throw 'Probe evidence unavailable' }
    $hung = @($s.Samples | Where-Object { $_ -match ',False,' }).Count
    $max = ($s.Samples | ForEach-Object { [int]($_ -split ',')[-1] } | Measure-Object -Maximum).Maximum
    Test-FocusCleanupState $s 'probes' ($s.Samples.Count -gt 0 -and $hung -eq 0) ("count={0} hung={1} maxMs={2} slow={3}" -f $s.Samples.Count,$hung,$max,(@($s.Samples | Where-Object { [int]($_ -split ',')[-1] -ge 100 }) -join ';'))
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'probe write' { param($s)
    if ($s.ProbesRead) { @('utc,ok,ms') + $s.Samples | Set-Content 'smoke-library-launch/probes.csv' -ErrorAction Stop }
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'crash event read' { param($s)
    try {
      $s.Events = @(Get-WinEvent -FilterHashtable @{ LogName='Application'; Id=1000,1001; StartTime=$started } -ErrorAction Stop | Where-Object { $_.Message -match 'homedeck\.exe|FocusCounter\.exe' })
    } catch { if ("$_" -notmatch 'No events were found') { throw }; $s.Events = @() }
    $s.EventsRead = $true
    Test-FocusCleanupState $s 'no crash events' ($s.Events.Count -eq 0) 'Application Error 1000/WER 1001'
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'crash event write' { param($s)
    if ($s.EventsRead) { $s.Events | Format-List * | Out-File 'smoke-library-launch/crashes.txt' -ErrorAction Stop }
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'dump diagnostics' { param($s)
    Test-FocusCleanupState $s 'no new dumps' (((Dump-State) -join "`n") -ceq ($dumpsBefore -join "`n")) 'all dumps retained'
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'restart diagnostics' { param($s)
    Test-FocusCleanupState $s 'no restarts' ($s.TraceRead -and @($s.Trace | Select-String -SimpleMatch 'HWND missing - restarting').Count -eq 0) 'no app restart'
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'counter evidence copy' { param($s)
    if (Test-Path -LiteralPath $fixtureRoot) {
      Get-ChildItem -LiteralPath $fixtureRoot -Filter fixture-starts.txt -Recurse -ErrorAction Stop | ForEach-Object {
        Copy-Item -LiteralPath $_.FullName -Destination (Join-Path 'smoke-library-launch' ($_.Directory.Name + '-starts.txt')) -ErrorAction Stop
      }
    }
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'remove owned fixtures' { param($s)
    if ($s.CounterCleanupOk -and $s.Errors.Count -eq 0 -and (Test-Path -LiteralPath $fixtureRoot)) {
      Remove-Item -LiteralPath $fixtureRoot -Recurse -Force -ErrorAction Stop
    }
  })
  [void](Invoke-FocusCleanupStep $cleanupState 'stop transcript' { param($s) Stop-Transcript })
}
Assert-FocusSmokeResult $primaryFailure $cleanupState
Log 'LIBRARY_LAUNCH_SMOKE PASS'
