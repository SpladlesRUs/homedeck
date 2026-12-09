# CI stress for M66 "empty-rescan kick reliability" (M60 flake).
# Runs the M60 empty-rescan Invoke $Iterations times, relaunching HomeDeck on
# a fresh profile each time. The %TEMP% breadcrumb file is NOT reset between
# iterations, so stale dart_empty_rescan lines are present like after a long
# Ally smoke session. Each iteration first runs a noise process:
#   - Settings open (UIA settings-open) and close (Esc);
#   - a launch and return: an external app takes the foreground, exits, and
#     HomeDeck is brought back and must answer WM_NULL;
#   - Rescan all through the same library-empty-rescan Invoke (a full
#     request/ack cycle; HOMEDECK_STORES_FIXTURE_ONLY=1 keeps real stores
#     out, so it finds nothing).
# Then it relaunches on a fresh empty profile with a 2-game Epic fixture,
# repeats Settings and launch-and-return, and Invokes library-empty-rescan:
# library.json must have apps within 90s with path=rescan (dart_empty_rescan
# then dart_epic_fixture_sync added>0 in this Invoke's breadcrumbs). Every
# third iteration makes no UIA calls after Invoke (no busy poll), so the kick
# cannot come from a UIA client's WM_GETOBJECT. Any miss logs the chain.
# M67: the same process then removes both games (bare Delete + Enter) and
# Invokes library-empty-rescan again: it must also populate via path=rescan,
# with a higher kick_session_begin seq, and both acks must be via=channel.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$Iterations = 10,
  [int]$PopulateTimeoutSec = 90
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdStress {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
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
  public static string Children(IntPtr p) {
    var sb = new StringBuilder();
    EnumChildWindows(p, (h, l) => { var c = new StringBuilder(256); GetClassName(h, c, 256); sb.AppendFormat("[{0}|v={1}] ", c, IsWindowVisible(h)); return true; }, IntPtr.Zero);
    return sb.ToString();
  }
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$crumb = Join-Path $env:TEMP 'homedeck-m60-ally-breadcrumb.txt'
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
$failures = New-Object System.Collections.Generic.List[string]
function Log($m) { Write-Host ("[{0}] {1}" -f (Get-Date).ToString('HH:mm:ss.fff'), $m) }
function Check($name, [bool]$ok, $detail) {
  Log ("CHECK {0}: {1} -- {2}" -f $name, $(if ($ok) { 'PASS' } else { 'FAIL' }), $detail)
  if (-not $ok) { $failures.Add($name) }
}
function AppCount() {
  if (-not (Test-Path $lib)) { return 0 }
  try { return @((Get-Content $lib -Raw | ConvertFrom-Json).apps).Count } catch { return 0 }
}
function WaitFor([scriptblock]$cond, [int]$timeoutSec) {
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    if (& $cond) { return $true }
    Start-Sleep -Milliseconds 200
  }
  return [bool](& $cond)
}
function CrumbLines() {
  if (-not (Test-Path $crumb)) { return @() }
  return @(Get-Content $crumb | ForEach-Object { ($_ -split ' ', 2)[1] })
}
function Wait-Trace([string]$token, [int]$timeoutSec) {
  return (WaitFor { (Test-Path $trace) -and (Select-String -Path $trace -SimpleMatch $token -Quiet) } $timeoutSec)
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero
function Start-HomeDeck() {
  $script:proc = Start-Process $Exe -PassThru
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
function Focus-HomeDeck() {
  for ($i = 0; $i -lt 5; $i++) {
    [void][HdStress]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdStress]::GetForegroundWindow() -eq $hwnd) { return $true }
  }
  return $false
}
function Responsive() {
  $r = [IntPtr]::Zero
  return [HdStress]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -ne [IntPtr]::Zero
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
function Invoke-El($el) {
  $pattern = $null
  if ($el -and $el.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
    $pattern.Invoke(); return $true
  }
  return $false
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdStress]::Children($hwnd))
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

# Every store root points at an empty fixture so Rescan all finds nothing
# until the Epic fixture is filled for the real Invoke.
$fixRoot = Join-Path $env:TEMP 'homedeck-m66-stress'
$epicManifests = Join-Path $fixRoot 'epic\Manifests'
$roots = [ordered]@{
  HOMEDECK_EPIC_ROOT       = (Join-Path $fixRoot 'epic')
  HOMEDECK_STEAM_ROOT      = (Join-Path $fixRoot 'steam')
  HOMEDECK_START_MENU_ROOT = (Join-Path $fixRoot 'startmenu')
  HOMEDECK_ROM_ROOT        = (Join-Path $fixRoot 'roms')
  HOMEDECK_GOG_ROOT        = (Join-Path $fixRoot 'gog')
  HOMEDECK_UBISOFT_ROOT    = (Join-Path $fixRoot 'ubisoft')
  HOMEDECK_EA_ROOT         = (Join-Path $fixRoot 'ea')
  HOMEDECK_BATTLENET_ROOT  = (Join-Path $fixRoot 'battlenet')
  HOMEDECK_XBOX_ROOT       = (Join-Path $fixRoot 'xbox')
  # M67: no real store discovery (Xbox AppX, Start menu, registry), so
  # Rescan all and removals can leave the library empty.
  HOMEDECK_STORES_FIXTURE_ONLY = '1'
}

function Open-EmptyLibrary([string]$label) {
  $peer = Find-Uia 'library-empty-rescan'
  if ($null -ne $peer) { return $peer }
  $tab = Wait-Uia 'library-open' 15
  if ($null -ne $tab) { [void](Invoke-El $tab) }
  $peer = Wait-Uia 'library-empty-rescan' 10
  # Fallback: Empty Home's "Open Library" CTA (~59% down), as in the key smoke.
  foreach ($fy in 0.59, 0.57, 0.61, 0.55, 0.63) {
    if ($null -ne $peer) { break }
    [void](Focus-HomeDeck)
    [HdStress]::ClickClient($hwnd, 0.5, $fy)
    Start-Sleep 2
    $peer = Find-Uia 'library-empty-rescan'
  }
  if ($null -eq $peer) { Dump-Diag "stress_${label}_no_peer" }
  return $peer
}

function Noise-Settings([string]$label) {
  $open = Wait-Uia 'settings-open' 20
  $opened = $false
  if ($null -ne $open -and (Invoke-El $open)) {
    # settings-open hides once Dart has Settings open (the peer swap overlaps).
    $opened = WaitFor { $null -ne (Find-Uia 'settings-autostart') -and $null -eq (Find-Uia 'settings-open') } 15
  }
  [void](Focus-HomeDeck)
  $shell.SendKeys('{ESC}')
  $closed = WaitFor { $null -ne (Find-Uia 'settings-open') -and $null -eq (Find-Uia 'settings-autostart') } 15
  Check "stress_${label}_noise_settings" ($opened -and $closed) ("opened={0} closed={1}" -f $opened, $closed)
}

function Noise-LaunchReturn([string]$label) {
  $app = $null
  try { $app = Start-Process notepad.exe -PassThru } catch { $app = Start-Process cmd.exe -ArgumentList '/k' -PassThru }
  $appHwnd = [IntPtr]::Zero
  $deadline = (Get-Date).AddSeconds(10)
  while ((Get-Date) -lt $deadline -and $appHwnd -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 250
    $app.Refresh()
    $appHwnd = $app.MainWindowHandle
  }
  if ($appHwnd -ne [IntPtr]::Zero) { [void][HdStress]::SetForegroundWindow($appHwnd) }
  Start-Sleep 1
  $away = [HdStress]::GetForegroundWindow() -ne $hwnd
  Stop-Process -Id $app.Id -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 500
  $back = Focus-HomeDeck
  $answered = Responsive
  Check "stress_${label}_noise_launch_return" ($back -and $answered) ("away={0} back={1} answered={2}" -f $away, $back, $answered)
}

# Full Rescan all through the same peer (real stores on the runner, e.g.
# Xbox AppX, import here). It is a complete request/ack cycle in the noise
# process and leaves dart_empty_rescan in the breadcrumb file.
function Noise-RescanAll([string]$label) {
  $peer = Open-EmptyLibrary "${label}_noise"
  if ($null -eq $peer) { Check "stress_${label}_noise_rescan" $false 'library-empty-rescan not found'; return }
  Remove-Item -Force $trace -ErrorAction SilentlyContinue
  $invoked = Invoke-El $peer
  $done = Wait-Trace 'scan_end rescan_all' 120
  $restClear = WaitFor { $null -eq (Find-Uia 'library-rescanning') } 15
  Check "stress_${label}_noise_rescan" ($invoked -and $done -and $restClear) ("invoked={0} done={1} apps={2} busyGone={3}" -f $invoked, $done, (AppCount), $restClear)
}

function Reset-Profile() {
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
}
function Launch-WithRoots() {
  foreach ($k in $roots.Keys) { Set-Item -Path "Env:$k" -Value $roots[$k] }
  Start-HomeDeck
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  [void](Wait-Uia 'settings-open' 30)
  Start-Sleep 2
}

# One M60 Invoke: populate within the timeout via path=rescan. Returns the
# request seq (kick_session_begin) and the ack line of this Invoke.
# $minApps: library.json keeps its last non-empty apps after the library is
# emptied in-process, so a second Invoke must reach the fixture count.
function Invoke-EmptyRescan([string]$label, $peer, [bool]$silent, [int]$minApps = 1) {
  $before = @(CrumbLines).Count
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $invoked = Invoke-El $peer
  # Populate and busy are independent observations. A fixture import can
  # write library.json before UIA's first lookup sees the published peer.
  # Keep the Ally's immediate + 50ms / 12s busy poll even after populate,
  # while recording populate against its original 90s deadline.
  $sawBusy = $false; $busyMs = -1; $apps = 0; $ms = -1
  while ($sw.Elapsed.TotalSeconds -lt $PopulateTimeoutSec) {
    if (-not $silent -and -not $sawBusy -and $sw.Elapsed.TotalSeconds -lt 12 -and $null -ne (Find-Uia 'library-rescanning')) { $sawBusy = $true; $busyMs = $sw.ElapsedMilliseconds }
    if ($ms -lt 0) {
      $count = AppCount
      if ($count -ge $minApps) { $apps = $count; $ms = $sw.ElapsedMilliseconds }
    }
    if ($ms -ge 0 -and ($silent -or $minApps -gt 1 -or $sawBusy -or $sw.Elapsed.TotalSeconds -ge 12)) { break }
    Start-Sleep -Milliseconds 50
  }
  if ($ms -lt 0) { $ms = $sw.ElapsedMilliseconds }
  # library.json can land mid-import (apps=1) before Dart appends
  # dart_epic_fixture_sync; give the breadcrumbs a moment to settle.
  if ($apps -gt 0) {
    [void](WaitFor { @(CrumbLines | Select-Object -Skip $before | Where-Object { $_ -match '^dart_epic_fixture_sync ' }).Count -gt 0 } 5)
    [void](WaitFor { @(CrumbLines | Select-Object -Skip $before | Where-Object { $_ -like 'dart_empty_rescan_acked*' }).Count -gt 0 } 5)
  }
  $all = @(CrumbLines)
  $chain = if ($all.Count -gt $before) { @($all[$before..($all.Count - 1)]) } else { @() }
  $iRescan = [Array]::FindIndex([string[]]$chain, [Predicate[string]]{ param($c) $c -eq 'dart_empty_rescan' })
  $iSync = [Array]::FindIndex([string[]]$chain, [Predicate[string]]{ param($c) $c -match '^dart_epic_fixture_sync added=[1-9]' })
  $pathRescan = $iRescan -ge 0 -and $iSync -gt $iRescan
  $firstKick = ($chain | Where-Object { $_ -like 'kick_empty_rescan_invoke_method_*' } | Select-Object -First 1)
  $ack = ($chain | Where-Object { $_ -like 'dart_empty_rescan_acked*' } | Select-Object -First 1)
  $seq = 0
  $begin = ($chain | Where-Object { $_ -match '^kick_session_begin seq=\d+' } | Select-Object -First 1)
  if ($begin -match 'seq=(\d+)') { $seq = [int]$Matches[1] }
  $ok = $invoked -and $apps -ge $minApps -and $ms -le ($PopulateTimeoutSec * 1000) -and $pathRescan
  Check "stress_${label}_populate" $ok ("invoked={0} apps={1} after {2:N0}ms path={3} seq={4} firstKick='{5}' ack='{6}'" -f $invoked, $apps, $ms, $(if ($pathRescan) { 'rescan' } else { 'MISS' }), $seq, $firstKick, $ack)
  if ($silent) {
    # No UIA client touched HomeDeck after Invoke, so no GETOBJECT kick.
    Check "stress_${label}_kick_without_uia" ($null -ne $firstKick -and $firstKick -notlike '*_getobject*') ("firstKick='{0}'" -f $firstKick)
  } elseif ($minApps -gt 1) {
    # Same-process second Invoke: the native busy peer is not re-created
    # (busy_peer_invoke_confirmed_suppressed, see M66), so busy is info only.
    Log ("  info stress_${label}_saw_busy={0}" -f $sawBusy)
  } else {
    Check "stress_${label}_saw_busy" $sawBusy ("library-rescanning seen during Invoke at {0:N0}ms (populate at {1:N0}ms)" -f $busyMs, $ms)
  }
  if (-not $ok) {
    Log ("  MISS chain[{0}]: {1}" -f $label, ($chain -join ', '))
    Dump-Diag "stress_${label}_miss"
  } else {
    Log ("  chain[{0}]: {1}" -f $label, (($chain | Where-Object { $_ -match '^(kick_session_begin|empty_rescan_request|kick_empty_rescan_invoke|kick_empty_rescan_skipped|dart_|notify_|busy_peer_invoke)' }) -join ', '))
  }
  return @{ ok = $ok; ms = $ms; path = $(if ($pathRescan) { 'rescan' } else { 'MISS' }); seq = $seq; ack = [string]$ack }
}

# Library → folder → bare Delete + Enter (Ally M9 remove confirm) until the
# library is empty again, so the same process shows library-empty-rescan.
function Remove-AllGames([string]$label) {
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
  $tab = Find-Uia 'library-open'
  if ($null -ne $tab) { [void](Invoke-El $tab) }
  # After an empty-library populate nothing is focused at the Library root,
  # so library-folder-open stays hidden until the D-pad focuses a folder.
  $folder = Wait-Uia 'library-folder-open' 3
  foreach ($k in '{RIGHT}', '{LEFT}', '{DOWN}', '{UP}') {
    if ($null -ne $folder) { break }
    [void](Focus-HomeDeck)
    $shell.SendKeys($k)
    $folder = Wait-Uia 'library-folder-open' 3
  }
  if ($null -ne $folder) { [void](Invoke-El $folder) }
  [void](Wait-Uia 'library-folder-page' 5)
  Start-Sleep 1
  # library.json never drops to apps=[] (saveSync keeps the last non-empty
  # apps, Ally @9800850), so count games from the folder page Name.
  for ($i = 0; $i -lt 6 -and (FolderGames) -ne 0; $i++) {
    [void](Focus-HomeDeck)
    $was = FolderGames
    # A remove leaves nothing focused in the folder; the D-pad refocuses.
    if ($i -gt 0) {
      $shell.SendKeys('{LEFT}')
      Start-Sleep -Milliseconds 500
    }
    $shell.SendKeys('{DELETE}')
    Start-Sleep -Milliseconds 700
    $shell.SendKeys('{ENTER}')
    [void](WaitFor { (FolderGames) -lt $was } 5)
    Log ("  remove #{0}: games {1} -> {2} page='{3}'" -f $i, $was, (FolderGames), (FolderPageName))
  }
  $empty = (FolderGames) -eq 0 -or $null -ne (Find-Uia 'library-empty-rescan')
  Check "stress_${label}_removed_all" $empty ("page='{0}'" -f (FolderPageName))
  if (-not $empty) { Dump-Diag "stress_${label}_remove_miss"; return $false }
  if ($null -eq (Wait-Uia 'library-empty-rescan' 5)) {
    [void](Focus-HomeDeck)
    $shell.SendKeys('{ESC}')
  }
  return $true
}
function FolderPageName() {
  $page = Find-Uia 'library-folder-page'
  if ($null -eq $page) { return '' }
  try { return [string]$page.Current.Name } catch { return '' }
}
# Games in the open folder per library-folder-page ("... of N"); -1 unknown.
function FolderGames() {
  if ((FolderPageName) -match 'of (\d+)$') { return [int]$Matches[1] }
  return -1
}

$results = New-Object System.Collections.Generic.List[string]
try {
  for ($n = 1; $n -le $Iterations; $n++) {
    $label = "it$n"
    $silent = ($n % 3) -eq 0
    Log ("=== iteration {0}/{1} ({2}) ===" -f $n, $Iterations, $(if ($silent) { 'no UIA after Invoke' } else { 'busy poll' }))
    Stop-HomeDeck
    Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
    foreach ($dir in $roots.Values) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    New-Item -ItemType Directory -Force -Path $epicManifests | Out-Null

    # Noise process: Settings, launch and return, Rescan all.
    Reset-Profile
    Launch-WithRoots
    Noise-Settings "${label}a"
    Noise-LaunchReturn "${label}a"
    Noise-RescanAll $label
    Stop-HomeDeck

    # Invoke process: fresh empty profile, more noise, then the M60 Invoke.
    foreach ($i in 1..2) {
      [IO.File]::WriteAllText((Join-Path $epicManifests "stress$i.item"),
        ('{{"AppName":"StressEpic{0}","DisplayName":"Stress Epic {0}","CatalogNamespace":"ns{0}","CatalogItemId":"item{0}"}}' -f $i))
    }
    Reset-Profile
    Launch-WithRoots
    Check "stress_${label}_zero_before" ((AppCount) -eq 0) ("apps={0}" -f (AppCount))
    Noise-Settings "${label}b"
    Noise-LaunchReturn "${label}b"
    $peer = Open-EmptyLibrary $label
    Check "stress_${label}_aid_found" ($null -ne $peer) 'AutomationId library-empty-rescan'
    if ($null -eq $peer) { $results.Add("$label=no_peer"); continue }

    Remove-Item -Force $trace -ErrorAction SilentlyContinue
    $first = Invoke-EmptyRescan $label $peer $silent
    $results.Add(("{0}={1}ms/{2}" -f $label, $first.ms, $first.path))
    if (-not $first.ok) { continue }

    # M67: same-process second Invoke. Fixture-only discovery keeps the
    # library empty after removing both games, so the peer comes back and
    # the runner must arm a new request seq that Dart acks on the channel.
    if (-not (Wait-Trace 'scan_end rescan_all' 60)) { Log '  warn: first Rescan all end not traced' }
    if (-not (Remove-AllGames "${label}r")) { $results.Add("${label}r=no_empty"); continue }
    $peer2 = Open-EmptyLibrary "${label}r"
    Check "stress_${label}r_aid_found" ($null -ne $peer2) 'library-empty-rescan after removing every game'
    if ($null -eq $peer2) { $results.Add("${label}r=no_peer"); continue }
    $second = Invoke-EmptyRescan "${label}r" $peer2 $silent 2
    Check "stress_${label}r_new_seq" ($second.seq -gt $first.seq -and $first.seq -gt 0) ("first seq={0} second seq={1}" -f $first.seq, $second.seq)
    Check "stress_${label}r_channel_ack" ($first.ack -like '*via=channel*' -and $second.ack -like '*via=channel*') ("first='{0}' second='{1}'" -f $first.ack, $second.ack)
    $results.Add(("{0}r={1}ms/{2}/seq{3}" -f $label, $second.ms, $second.path, $second.seq))
  }
} finally {
  Stop-HomeDeck
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
}

Log ("STRESS results: {0}" -f ($results -join ' '))
if ($failures.Count -gt 0) {
  Log ("EMPTY_RESCAN_STRESS FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'EMPTY_RESCAN_STRESS PASS'
exit 0
