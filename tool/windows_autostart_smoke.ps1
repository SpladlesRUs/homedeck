# CI smoke for M62 "Start HomeDeck at sign-in".
# Drives the release build only through UIA (same as the Ally harness):
#   1. Invoke AutomationId settings-open → AutomationId settings-autostart
#      appears (Settings reachability).
#   2. Toggle settings-autostart on → HKCU\...\Run\HomeDeck is
#      "<exe>" --autostart and library.json startAtSignIn=true.
#   3. Toggle off → the Run value is removed and startAtSignIn=false.
#   4. Toggle on, plant a stale exe path, relaunch → the Run value is
#      re-synced to the current exe (redeploy).
#   5. Launch with --autostart → foreground, fullscreen, Home (Settings
#      closed: settings-open present) without the harness focusing it.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe')
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdAuto {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  public static string Children(IntPtr p) {
    var sb = new StringBuilder();
    EnumChildWindows(p, (h, l) => { var c = new StringBuilder(256); GetClassName(h, c, 256); sb.AppendFormat("[{0}|v={1}] ", c, IsWindowVisible(h)); return true; }, IntPtr.Zero);
    return sb.ToString();
  }
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetWindowText(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern IntPtr GetShellWindow();
  [DllImport("user32.dll")] public static extern IntPtr GetDesktopWindow();
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool ShowWindowAsync(IntPtr h, int command);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll", SetLastError=true)] public static extern bool SystemParametersInfo(uint action, uint param, ref uint value, uint flags);
  [DllImport("user32.dll", EntryPoint="SystemParametersInfoW", SetLastError=true)] public static extern bool SetForegroundTimeout(uint action, uint param, UIntPtr value, uint flags);
  [DllImport("user32.dll", SetLastError=true)] public static extern bool AllowSetForegroundWindow(uint pid);
  [DllImport("user32.dll")] public static extern void keybd_event(byte key, byte scan, uint flags, UIntPtr extra);
  [DllImport("user32.dll")] public static extern bool IsWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr GetAncestor(IntPtr h, uint flags);
  public static bool GhostForeground(IntPtr foreground) {
    // A message-only HWND is not a desktop application. Verify that neither
    // it nor its root is a visible top-level app before accepting this state.
    bool realApp = false;
    bool enumerated = false;
    IntPtr root = GetAncestor(foreground, 2); // GA_ROOT
    EnumWindows((h, l) => {
      if (h == foreground || h == root) {
        enumerated = true;
        RECT r;
        if (IsWindowVisible(h) && GetWindowRect(h, out r) && r.R > r.L && r.B > r.T)
          realApp = true;
      }
      return true;
    }, IntPtr.Zero);
    if (realApp) return false;
    bool csrssMessage = false;
    try {
      using (var process = System.Diagnostics.Process.GetProcessById((int)ProcessId(foreground))) {
        csrssMessage = ClassName(foreground) == "Message" &&
          String.Equals(process.ProcessName, "csrss", StringComparison.OrdinalIgnoreCase);
      }
    } catch (ArgumentException) { } catch (System.ComponentModel.Win32Exception) { }
    // Re-read: do not bless a ghost if a real app took foreground during enumeration.
    return GetForegroundWindow() == foreground &&
      (csrssMessage || !IsWindow(foreground) || !enumerated || !IsWindowVisible(foreground));
  }
  public static IntPtr[] TerminalWindows() {
    var windows = new System.Collections.Generic.List<IntPtr>();
    EnumWindows((h, l) => {
      bool terminal = ClassName(h) == "CASCADIA_HOSTING_WINDOW_CLASS";
      try {
        using (var process = System.Diagnostics.Process.GetProcessById((int)ProcessId(h))) {
          terminal |= String.Equals(process.ProcessName, "WindowsTerminal", StringComparison.OrdinalIgnoreCase);
        }
      } catch (ArgumentException) { } catch (System.ComponentModel.Win32Exception) { }
      if (terminal) windows.Add(h);
      return true;
    }, IntPtr.Zero);
    return windows.ToArray();
  }
  public static string ClassName(IntPtr h) { var s = new StringBuilder(256); GetClassName(h, s, s.Capacity); return s.ToString(); }
  public static string Title(IntPtr h) { var s = new StringBuilder(512); GetWindowText(h, s, s.Capacity); return s.ToString(); }
  public static uint ProcessId(IntPtr h) { uint pid; GetWindowThreadProcessId(h, out pid); return pid; }
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$expected = '"{0}" --autostart' -f $Exe
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$runName = 'HomeDeck'
$lib = Join-Path $env:APPDATA 'Horton Press\HomeDeck\library.json'

$failures = New-Object System.Collections.Generic.List[string]
function Log($m) { Write-Host ("[{0}] {1}" -f (Get-Date).ToString('HH:mm:ss.fff'), $m) }
function Check($name, [bool]$ok, $detail) {
  Log ("CHECK {0}: {1} -- {2}" -f $name, $(if ($ok) { 'PASS' } else { 'FAIL' }), $detail)
  if (-not $ok) { $failures.Add($name) }
}

function RunValue() {
  $item = Get-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue
  if ($null -eq $item) { return $null }
  return [string]$item.$runName
}
function StartAtSignInPref() {
  if (-not (Test-Path $lib)) { return $null }
  try { return [bool](Get-Content $lib -Raw | ConvertFrom-Json).window.startAtSignIn } catch { return $null }
}
function WaitFor([scriptblock]$cond, [int]$timeoutSec) {
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    if (& $cond) { return $true }
    Start-Sleep -Milliseconds 250
  }
  return [bool](& $cond)
}

function Foreground-Diag() {
  $foreground = [HdAuto]::GetForegroundWindow()
  $ownerId = [HdAuto]::ProcessId($foreground)
  $owner = Get-Process -Id $ownerId -ErrorAction SilentlyContinue
  return ("fg=0x{0:X} title='{1}' class='{2}' pid={3} process='{4}' hwnd=0x{5:X}" -f [int64]$foreground, [HdAuto]::Title($foreground), [HdAuto]::ClassName($foreground), $ownerId, $owner.ProcessName, [int64]$script:hwnd)
}
function Test-ShellForeground() {
  $foreground = [HdAuto]::GetForegroundWindow()
  return ($foreground -eq [IntPtr]::Zero -or $foreground -eq [HdAuto]::GetShellWindow() -or
    $foreground -eq [HdAuto]::GetDesktopWindow() -or
    [HdAuto]::ClassName($foreground) -in @('Progman', 'WorkerW', 'Shell_TrayWnd', 'Shell_SecondaryTrayWnd') -or
    [HdAuto]::GhostForeground($foreground))
}
function Unlock-Foreground([string]$stage) {
  # Supply a harmless last-input event from this harness before shell activation
  # or process creation; never activate or send input to HomeDeck after launch.
  [HdAuto]::keybd_event(0x87, 0, 0, [UIntPtr]::Zero) # F24 down
  [HdAuto]::keybd_event(0x87, 0, 2, [UIntPtr]::Zero) # F24 up
  $allowed = [HdAuto]::AllowSetForegroundWindow([uint32]::MaxValue) # ASFW_ANY
  Log ("foreground unlock stage={0} ASFW_ANY={1} F24=injected: {2}" -f $stage, $allowed, (Foreground-Diag))
}
function Prepare-DesktopForeground() {
  Log ("before desktop preparation: {0}" -f (Foreground-Diag))
  $foreground = [HdAuto]::GetForegroundWindow()
  if (-not (Test-ShellForeground) -and $foreground -ne [IntPtr]::Zero) {
    [void][HdAuto]::ShowWindowAsync($foreground, 6) # SW_MINIMIZE
  }
  # Shell.Application.MinimizeAll alone leaves the hosted agent terminal up.
  # Enumerate afresh on every attempt, including newly created terminal windows.
  foreach ($terminal in [HdAuto]::TerminalWindows()) {
    Log ("minimizing terminal hwnd=0x{0:X} title='{1}' class='{2}' pid={3}" -f [int64]$terminal, [HdAuto]::Title($terminal), [HdAuto]::ClassName($terminal), [HdAuto]::ProcessId($terminal))
    [void][HdAuto]::ShowWindowAsync($terminal, 6)
  }
  (New-Object -ComObject Shell.Application).MinimizeAll()
  if (WaitFor { Test-ShellForeground } 5) {
    Log ("desktop ready ghostForeground={0}: {1}" -f [HdAuto]::GhostForeground([HdAuto]::GetForegroundWindow()), (Foreground-Diag))
    return $true
  }
  # Only activate the shell, before HomeDeck exists. The native claim must
  # still acquire HomeDeck's foreground and retain it without harness help.
  $shellWindow = [HdAuto]::GetShellWindow()
  $activated = $false
  if ($shellWindow -ne [IntPtr]::Zero) {
    Unlock-Foreground 'shell fallback'
    $activated = [HdAuto]::SetForegroundWindow($shellWindow)
  }
  Log ("shell foreground fallback hwnd=0x{0:X} accepted={1}: {2}" -f [int64]$shellWindow, $activated, (Foreground-Diag))
  return (WaitFor { Test-ShellForeground } 10)
}

$proc = $null
$hwnd = [IntPtr]::Zero
function Start-HomeDeck([string[]]$arguments) {
  Unlock-Foreground 'before launch'
  if ($arguments) { $script:proc = Start-Process $Exe -ArgumentList $arguments -PassThru }
  else { $script:proc = Start-Process $Exe -PassThru }
  $script:hwnd = [IntPtr]::Zero
  $deadline = (Get-Date).AddSeconds(60)
  while ((Get-Date) -lt $deadline -and $script:hwnd -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 250
    $script:proc.Refresh()
    $script:hwnd = $script:proc.MainWindowHandle
  }
  if ($script:hwnd -eq [IntPtr]::Zero) { throw 'HomeDeck window never appeared' }
}
function Stop-HomeDeck() {
  if ($script:proc) { Stop-Process -Id $script:proc.Id -Force -ErrorAction SilentlyContinue; Start-Sleep 2 }
  $script:proc = $null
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
    Start-Sleep -Milliseconds 250
  }
  return $null
}
function ToggleState($el) {
  $pattern = $null
  if ($el -and $el.TryGetCurrentPattern([Windows.Automation.TogglePattern]::Pattern, [ref]$pattern)) {
    return [string]$pattern.Current.ToggleState
  }
  return 'none'
}
function Toggle-Uia($el) {
  $pattern = $null
  if ($el -and $el.TryGetCurrentPattern([Windows.Automation.TogglePattern]::Pattern, [ref]$pattern)) {
    $pattern.Toggle(); return $true
  }
  return $false
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdAuto]::Children($hwnd))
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
    $bmp.Save((Join-Path $PWD "smoke-diag\$label.png"))
  } catch { Log "  screenshot failed: $_" }
}

function Open-SettingsAutostart() {
  $open = Wait-Uia 'settings-open' 30
  Check 'settings_open_found' ($null -ne $open) 'AutomationId settings-open'
  if ($null -eq $open) { return $null }
  $pattern = $null
  $invoked = $open.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)
  if ($invoked) { $pattern.Invoke() }
  Check 'settings_open_invoked' $invoked 'InvokePattern'
  $toggle = Wait-Uia 'settings-autostart' 15
  Check 'autostart_found' ($null -ne $toggle) ("AutomationId settings-autostart name='{0}'" -f $(if ($toggle) { $toggle.Current.Name } else { '' }))
  if ($null -eq $toggle) { Dump-Diag 'autostart_miss' }
  return $toggle
}

$savedForegroundTimeout = [uint32]0
$restoreForegroundTimeout = $false
try {
  $readTimeout = [HdAuto]::SystemParametersInfo(0x2000, 0, [ref]$savedForegroundTimeout, 0)
  if ($readTimeout) {
    $restoreForegroundTimeout = [HdAuto]::SetForegroundTimeout(0x2001, 0, [UIntPtr]::Zero, 0)
    $observedTimeout = [uint32]0
    $readBack = [HdAuto]::SystemParametersInfo(0x2000, 0, [ref]$observedTimeout, 0)
    Log ("foreground timeout original={0} setZero={1} readBack={2} effective={3}" -f $savedForegroundTimeout, $restoreForegroundTimeout, $readBack, $observedTimeout)
  } else { Log 'foreground timeout read failed; retaining setting, using ASFW_ANY and F24' }
  Remove-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force (Join-Path $env:APPDATA 'Horton Press\HomeDeck') -ErrorAction SilentlyContinue

  # 1-3: toggle on/off through UIA.
  Start-HomeDeck @()
  $toggle = Open-SettingsAutostart
  if ($null -ne $toggle) {
    Check 'autostart_default_off' ((ToggleState $toggle) -eq 'Off' -and $null -eq (RunValue)) ("state={0} run='{1}'" -f (ToggleState $toggle), (RunValue))

    Check 'autostart_toggle_on' (Toggle-Uia $toggle) 'TogglePattern.Toggle'
    $on = WaitFor { (RunValue) -ieq $expected } 10
    Check 'run_key_present' $on ("run='{0}' expected='{1}'" -f (RunValue), $expected)
    Check 'toggle_state_on' ((ToggleState $toggle) -eq 'On') ("state={0}" -f (ToggleState $toggle))
    Check 'pref_persisted_on' (WaitFor { (StartAtSignInPref) -eq $true } 10) ("startAtSignIn={0}" -f (StartAtSignInPref))

    Check 'autostart_toggle_off' (Toggle-Uia $toggle) 'TogglePattern.Toggle'
    $off = WaitFor { $null -eq (RunValue) } 10
    Check 'run_key_removed' $off ("run='{0}'" -f (RunValue))
    Check 'pref_persisted_off' (WaitFor { (StartAtSignInPref) -eq $false } 10) ("startAtSignIn={0}" -f (StartAtSignInPref))

    # 4: on again, then plant a stale path to simulate a redeploy.
    [void](Toggle-Uia $toggle)
    [void](WaitFor { (StartAtSignInPref) -eq $true -and (RunValue) -ieq $expected } 10)
  }
  Stop-HomeDeck
  Set-ItemProperty -Path $runKey -Name $runName -Value '"C:\old-homedeck\homedeck.exe" --autostart'
  Start-HomeDeck @()
  $resynced = WaitFor { (RunValue) -ieq $expected } 30
  Check 'run_key_resynced' $resynced ("run='{0}'" -f (RunValue))
  Stop-HomeDeck

  # 5: Native autostart claims only from the shell, never another app.
  # Killing the preceding process can foreground an unrelated runner window.
  # Establish the sign-in desktop precondition; never focus HomeDeck ourselves.
  $fg = $false
  $stable = $false
  for ($attempt = 1; $attempt -le 3; $attempt++) {
    $desktopReady = Prepare-DesktopForeground
    Log ("autostart attempt={0} desktopReady={1} {2}" -f $attempt, $desktopReady, (Foreground-Diag))
    if (-not $desktopReady) {
      if ($attempt -lt 3) { continue }
      throw ("Autostart desktop precondition not met: {0}" -f (Foreground-Diag))
    }
    Start-HomeDeck @('--autostart')
    $fg = WaitFor { [HdAuto]::GetForegroundWindow() -eq $hwnd } 15
    Log ("autostart attempt={0} acquired={1} {2}" -f $attempt, $fg, (Foreground-Diag))
    $stable = $fg
    if ($fg) {
      # Sample throughout the native 3-second retry window, not only its end.
      $until = (Get-Date).AddSeconds(4)
      while ((Get-Date) -lt $until) {
        if ([HdAuto]::GetForegroundWindow() -ne $hwnd) { $stable = $false; break }
        Start-Sleep -Milliseconds 250
      }
    }
    if ($stable) { break }
    Log ("autostart attempt={0} lost/not acquired: {1}" -f $attempt, (Foreground-Diag))
    Dump-Diag ("autostart_attempt_{0}" -f $attempt)
    if ($attempt -lt 3) { Stop-HomeDeck }
  }
  Check 'autostart_foreground' $fg (Foreground-Diag)
  Check 'autostart_foreground_stable' $stable (Foreground-Diag)
  $screen = [Windows.Forms.Screen]::FromHandle($hwnd).Bounds
  $full = WaitFor {
    $r = New-Object HdAuto+RECT
    [void][HdAuto]::GetWindowRect($hwnd, [ref]$r)
    ($r.L -le $screen.Left) -and ($r.T -le $screen.Top) -and ($r.R -ge $screen.Right) -and ($r.B -ge $screen.Bottom)
  } 15
  Check 'autostart_fullscreen' $full ("screen={0}" -f $screen)
  Check 'autostart_home' ($null -ne (Wait-Uia 'settings-open' 15) -and $null -eq (Find-Uia 'settings-autostart')) 'Home (Settings closed)'
  Check 'autostart_foreground_after_uia' ([HdAuto]::GetForegroundWindow() -eq $hwnd) (Foreground-Diag)
} finally {
  if ($restoreForegroundTimeout) {
    $restored = [HdAuto]::SetForegroundTimeout(0x2001, 0, [UIntPtr]::new($savedForegroundTimeout), 0)
    Log ("foreground timeout restored={0} value={1}" -f $restored, $savedForegroundTimeout)
  }
  Stop-HomeDeck
  Remove-ItemProperty -Path $runKey -Name $runName -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("AUTOSTART_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'AUTOSTART_SMOKE PASS'
exit 0
