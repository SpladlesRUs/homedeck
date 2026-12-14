# CI diagnostics only (never fails a step): watches every homedeck.exe main
# window for the whole job and logs each UI-thread stall, so a smoke's
# "hung probe" can be matched to a stall with a start time and duration.
#   - WM_NULL (SMTO_NORMAL) every 50ms; any reply slower than -LogMs is
#     logged as "stall pid=… tid=… start=HH:mm:ss.fff ms=…".
#   - When a probe is still unanswered after -CaptureMs and cdb.exe is
#     installed, cdb attaches non-invasively without suspending threads
#     (-pvr) and samples the window thread's stack three times 400ms apart
#     (smoke-diag\stall-<n>.txt). At most -MaxCaptures per job.
# Start: Start-Process powershell -ArgumentList '-File', this, '-Out', <dir>
# Stop:  create <dir>\watchdog.stop; the summary lands in <dir>\stalls.txt.
param(
  [string]$Out = (Join-Path $PWD 'smoke-diag'),
  [int]$LogMs = 250,
  [int]$CaptureMs = 700,
  [int]$MaxCaptures = 6
)
$ErrorActionPreference = 'Stop'
New-Item -ItemType Directory -Force -Path $Out | Out-Null
$log = Join-Path $Out 'stalls.txt'
$stop = Join-Path $Out 'watchdog.stop'
Remove-Item -Force $stop -ErrorAction SilentlyContinue

$cdb = @(
  "${env:ProgramFiles(x86)}\Windows Kits\10\Debuggers\x64\cdb.exe",
  "$env:ProgramFiles\Windows Kits\10\Debuggers\x64\cdb.exe"
) | Where-Object { Test-Path $_ } | Select-Object -First 1
$sym = 'srv*C:\sym*https://msdl.microsoft.com/download/symbols'

Add-Type @"
using System;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
public static class HdWatchdog {
  [DllImport("user32.dll")] static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  static string _log, _out, _cdb, _sym;
  static int _captures, _maxCaptures;
  public static int Stalls;
  static void Log(string m) {
    lock (typeof(HdWatchdog)) { File.AppendAllText(_log, DateTime.Now.ToString("HH:mm:ss.fff") + " " + m + Environment.NewLine); }
  }
  static void Capture(int pid, uint tid, string startedAt) {
    if (_cdb == null || Interlocked.Increment(ref _captures) > _maxCaptures) { return; }
    var file = Path.Combine(_out, string.Format("stall-{0}.txt", _captures));
    var cmd = string.Format("~~[0n{0}]kn 60; r; !handle 0 f File; .sleep 400; ~~[0n{0}]kn 60; .sleep 400; ~~[0n{0}]kn 60; ~*kn 8; qd", tid);
    var psi = new ProcessStartInfo(_cdb, string.Format("-pvr -p {0} -y \"{1}\" -logo \"{2}\" -c \"{3}\"", pid, _sym, file, cmd));
    psi.UseShellExecute = false; psi.CreateNoWindow = true;
    psi.RedirectStandardOutput = true; psi.RedirectStandardError = true;
    try {
      var p = Process.Start(psi);
      p.OutputDataReceived += (s, e) => { }; p.BeginOutputReadLine();
      p.ErrorDataReceived += (s, e) => { }; p.BeginErrorReadLine();
      Log(string.Format("capture #{0} pid={1} tid={2} stallStart={3} -> {4}", _captures, pid, tid, startedAt, Path.GetFileName(file)));
    } catch (Exception e) { Log("capture failed: " + e.Message); }
  }
  public static void Run(string log, string outDir, string cdb, string sym, string stop, int logMs, int captureMs, int maxCaptures) {
    _log = log; _out = outDir; _cdb = cdb; _sym = sym; _maxCaptures = maxCaptures;
    Log("watchdog start cdb=" + (cdb ?? "<none>") + " logMs=" + logMs + " captureMs=" + captureMs);
    while (!File.Exists(stop)) {
      Process[] procs;
      try { procs = Process.GetProcessesByName("homedeck"); } catch { procs = new Process[0]; }
      bool any = false;
      foreach (var p in procs) {
        IntPtr h;
        try { h = p.MainWindowHandle; } catch { continue; }
        if (h == IntPtr.Zero) { continue; }
        any = true;
        uint pid; uint tid = GetWindowThreadProcessId(h, out pid);
        var start = DateTime.Now;
        var sw = Stopwatch.StartNew();
        IntPtr r;
        bool ok = SendMessageTimeout(h, 0, IntPtr.Zero, IntPtr.Zero, 0, (uint)captureMs, out r) != IntPtr.Zero;
        if (!ok && !p.HasExited) {
          Capture((int)pid, tid, start.ToString("HH:mm:ss.fff"));
          // Keep waiting (unbounded per probe slice) so the duration is real.
          while (!ok && !File.Exists(stop)) {
            try { if (p.HasExited) { break; } } catch { break; }
            ok = SendMessageTimeout(h, 0, IntPtr.Zero, IntPtr.Zero, 0, 1000, out r) != IntPtr.Zero;
          }
        }
        long ms = sw.ElapsedMilliseconds;
        if (ms >= logMs) {
          Interlocked.Increment(ref Stalls);
          Log(string.Format("stall pid={0} tid={1} start={2} ms={3}{4}", pid, tid, start.ToString("HH:mm:ss.fff"), ms, ok ? "" : " (process gone)"));
        }
      }
      Thread.Sleep(any ? 50 : 250);
    }
    Log("watchdog stop stalls=" + Stalls + " captures=" + Math.Min(_captures, _maxCaptures));
  }
}
"@

if ($cdb) {
  # Pre-fetch symbols for the system DLLs a stalled window thread sits in, so
  # a capture resolves frames in well under the stall itself.
  Add-Type -AssemblyName UIAutomationClient
  [void][Windows.Automation.AutomationElement]::RootElement
  & $cdb -pvr -p $PID -y $sym -c '.reload /f ntdll.dll; .reload /f kernelbase.dll; .reload /f kernel32.dll; .reload /f user32.dll; .reload /f win32u.dll; .reload /f combase.dll; .reload /f rpcrt4.dll; .reload /f uiautomationcore.dll; .reload /f ole32.dll; qd' *> $null
}
[HdWatchdog]::Run($log, $Out, $cdb, $sym, $stop, $LogMs, $CaptureMs, $MaxCaptures)
