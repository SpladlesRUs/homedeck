# CI smoke for M85 "achievement-unlocked notifications" (offline snapshot
# diff). Drives the release build through UIA and the runner's bare-key hook
# on the M78 fixture Steam root, with the HOMEDECK_ACHIEVEMENTS_UNLOCKS test
# hook standing in for a real unlock:
#   1. Fresh profile, bare `s` imports three fixture Steam games. No
#      `achievement-notify-state` before any achievements read.
#   2. Bare `c` (first read) seeds silently: `snapshot=2 seeded=2 posted=0`,
#      two `achievement_notify_seed` lines, no achievement notification.
#   3. The overlay unlocks Alpha's hidden ACH_SECRET; bare `s` (rescan
#      refresh) posts exactly one: `posted=1 last=900001:1 why=rescan`,
#      `notifications-state ... first=achievement`, trace
#      `achievement_notify app=900001 new=1`. Another `s`: still one.
#   4. `notifications-open`, Enter: Alpha's Trophies section opens
#      (`game-achievements-state game=900001 unlocked=4 ... section=open`),
#      no launch_dispatch.
#   5. Kill + relaunch with the same overlay: `c` then `s` post nothing
#      (`posted=0`), the notification count is unchanged.
#   6. Zero hung WM_NULL probes.
# Screenshots land in smoke-achievement-notify\ (uploaded by CI).
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe')
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdAchN {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  public static string Children(IntPtr p) {
    var sb = new StringBuilder();
    EnumChildWindows(p, (h, l) => { var c = new StringBuilder(256); GetClassName(h, c, 256); sb.AppendFormat("[{0}|v={1}] ", c, IsWindowVisible(h)); return true; }, IntPtr.Zero);
    return sb.ToString();
  }
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
$shots = Join-Path $PWD 'smoke-achievement-notify'
New-Item -ItemType Directory -Force -Path $shots | Out-Null
$failures = New-Object System.Collections.Generic.List[string]
$script:probes = 0
$script:hung = 0
function Log($m) { Write-Host ("[{0}] {1}" -f (Get-Date).ToString('HH:mm:ss.fff'), $m) }
function Check($name, [bool]$ok, $detail) {
  Log ("CHECK {0}: {1} -- {2}" -f $name, $(if ($ok) { 'PASS' } else { 'FAIL' }), $detail)
  if (-not $ok) { $failures.Add($name) }
}
function LibJson() {
  if (-not (Test-Path $lib)) { return $null }
  try { return (Get-Content $lib -Raw | ConvertFrom-Json) } catch { return $null }
}
function AppCount() { $j = LibJson; if ($null -eq $j) { return 0 }; return @($j.apps).Count }
function Dispatches() {
  return @((Get-HdCompleteTrace -Path $trace -Window $hwnd) | Select-String -SimpleMatch 'launch_dispatch ').Count
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdAchN]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
    $script:hung++
    Log ("  HUNG WM_NULL probe #{0}" -f $script:probes)
  }
}
function WaitFor([scriptblock]$cond, [int]$timeoutSec) {
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    if (& $cond) { return $true }
    Probe
    Start-Sleep -Milliseconds 200
  }
  return [bool](& $cond)
}
function Focus-HomeDeck() {
  for ($i = 0; $i -lt 5; $i++) {
    [void][HdAchN]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdAchN]::GetForegroundWindow() -eq $hwnd) { return }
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
    Probe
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
    $bmp.Save((Join-Path $shots "achn_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdAchN]::Children($hwnd))
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 40 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
  } catch { Log "  uia dump failed: $_" }
  if (Test-Path $trace) {
    Get-Content $trace | Select-String -Pattern '(achievement|notification|enter_confirm|launch_dispatch|scan_)' | Select-Object -Last 40 | ForEach-Object { Log "  trace: $_" }
  }
  Shot "diag_$label"
}
# Polls a Text peer's Name until it contains $expected.
function Wait-Name([string]$label, [string]$automationId, [string]$expected, [int]$timeoutSec = 15) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ok = WaitFor { (UiaName $automationId).Contains($expected) } $timeoutSec
  Check $label $ok ("after {0:N0}ms {1}='{2}' expected~'{3}'" -f $sw.ElapsedMilliseconds, $automationId, (UiaName $automationId), $expected)
  if (-not $ok) { Dump-Diag $label }
  return $ok
}
function Wait-Hidden([string]$label, [string]$automationId, [int]$timeoutSec = 10) {
  $ok = WaitFor { $null -eq (Find-Uia $automationId) } $timeoutSec
  Check $label $ok ("{0} hidden (name='{1}')" -f $automationId, (UiaName $automationId))
  if (-not $ok) { Dump-Diag $label }
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 350
  Probe
}
function Start-HomeDeck() {
  $script:hwnd = [IntPtr]::Zero
  $script:proc = Start-Process $Exe -PassThru
  $deadline = (Get-Date).AddSeconds(60)
  while ((Get-Date) -lt $deadline -and $script:hwnd -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 250
    $script:proc.Refresh()
    $script:hwnd = $script:proc.MainWindowHandle
  }
  if ($script:hwnd -eq [IntPtr]::Zero) { throw 'HomeDeck window never appeared' }
}
function Write-Manifest([string]$steamapps, [string]$appId, [string]$name) {
  [IO.File]::WriteAllText((Join-Path $steamapps "appmanifest_$appId.acf"),
    ("`"AppState`"`n{{`n`t`"appid`"`t`t`"{0}`"`n`t`"name`"`t`t`"{1}`"`n`t`"StateFlags`"`t`t`"4`"`n}}`n" -f $appId, $name))
}
function TraceCount([string]$text) {
  return @((Get-HdCompleteTrace -Path $trace -Window $hwnd) | Select-String -SimpleMatch $text).Count
}
function NotifCount() {
  $m = [regex]::Match((UiaName 'notifications-state'), 'count=(\d+)')
  if ($m.Success) { return [int]$m.Groups[1].Value }
  return -1
}
# Waits for one more `achievements_refresh why=<why>` and the read's
# `achievements_read_done`, then for the notify peer to say why=<why>.
function Await-Refresh([string]$label, [string]$why, [int]$before) {
  $ok = WaitFor { (TraceCount "achievements_refresh why=$why") -gt $before } 60
  Check "${label}_refresh" $ok ("achievements_refresh why={0} count={1} (before {2})" -f $why, (TraceCount "achievements_refresh why=$why"), $before)
  [void](WaitFor { (UiaName 'achievement-notify-state').Contains("why=$why") } 20)
  Start-Sleep -Milliseconds 600
}

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-achievement-notify'
$overlay = Join-Path $fixtureRoot 'unlocks.json'
$backup = "$profileDir.achievement-notify-backup-$PID"
$envVars = [ordered]@{
  HOMEDECK_STORES_FIXTURE_ONLY = '1'
  HOMEDECK_SKIP_FIRST_RUN = '1'
  HOMEDECK_STEAM_ROOT = (Join-Path $fixtureRoot 'Steam')
  HOMEDECK_ACHIEVEMENTS_UNLOCKS = $overlay
}
$oldEnv = @{}
try {
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
  $steam = $envVars.HOMEDECK_STEAM_ROOT
  $steamapps = Join-Path $steam 'steamapps'
  New-Item -ItemType Directory -Force -Path $steamapps | Out-Null
  Write-Manifest $steamapps '900001' 'Achievement Alpha'
  Write-Manifest $steamapps '900002' 'Achievement Bravo'
  Write-Manifest $steamapps '900003' 'Achievement Charlie'
  Copy-Item -Recurse -Force (Join-Path $repo 'test\fixtures\steam_achievements\*') $steam

  if (Test-Path $profileDir) {
    Remove-Item -Recurse -Force $backup -ErrorAction SilentlyContinue
    Move-Item $profileDir $backup
  }
  $snapshot = Join-Path $profileDir 'achievement_snapshot.json'
  Remove-Item -Force $trace -ErrorAction SilentlyContinue
  foreach ($k in $envVars.Keys) {
    $oldEnv[$k] = [Environment]::GetEnvironmentVariable($k)
    [Environment]::SetEnvironmentVariable($k, $envVars[$k])
  }
  Start-HomeDeck

  # 1: import.
  Check 'achn_library_open_found' ($null -ne (Wait-Uia 'library-open' 30)) 'AutomationId library-open on Home'
  Focus-HomeDeck
  $shell.SendKeys('s')
  Check 'achn_scan_s' (WaitFor { (AppCount) -ge 3 } 60) ("apps={0}" -f (AppCount))
  Start-Sleep -Milliseconds 1000
  Check 'achn_peer_hidden_before_read' ($null -eq (Find-Uia 'achievement-notify-state')) 'no achievement-notify-state before any read'

  # 2: first read seeds silently.
  Focus-HomeDeck
  Key 'c'
  [void](Wait-Name 'achn_seeded' 'achievement-notify-state' 'snapshot=2 seeded=2 posted=0 last=none why=tab save=ok' 20)
  Check 'achn_seed_traces' ((TraceCount 'achievement_notify_seed app=') -eq 2) ("seed lines={0}" -f (TraceCount 'achievement_notify_seed app='))
  Check 'achn_snapshot_file' (Test-Path $snapshot) $snapshot
  Check 'achn_no_post_on_seed' ((TraceCount 'achievement_notify app=') -eq 0) 'no achievement_notify on seed'
  Check 'achn_no_achievement_entry' (-not (UiaName 'notifications-state').Contains('first=achievement')) ("notifications-state='{0}'" -f (UiaName 'notifications-state'))

  # 3: a fixture unlock, then a rescan refresh posts once.
  [IO.File]::WriteAllText($overlay, '{"900001":["ACH_SECRET"]}')
  $before = TraceCount 'achievements_refresh why=rescan'
  Focus-HomeDeck
  Key 's'
  Await-Refresh 'achn_rescan1' 'rescan' $before
  [void](Wait-Name 'achn_posted' 'achievement-notify-state' 'posted=1 last=900001:1 why=rescan save=ok' 20)
  Check 'achn_notify_trace' ((TraceCount 'achievement_notify app=900001 new=1') -eq 1) ("notify lines={0}" -f (TraceCount 'achievement_notify app='))
  [void](Wait-Name 'achn_notif_first' 'notifications-state' 'first=achievement' 15)
  Check 'achn_panel_not_opened' ((UiaName 'notifications-state').StartsWith('open=0')) ("notifications-state='{0}'" -f (UiaName 'notifications-state'))
  Shot 'posted_badge'
  $before = TraceCount 'achievements_refresh why=rescan'
  Focus-HomeDeck
  Key 's'
  Await-Refresh 'achn_rescan2' 'rescan' $before
  Check 'achn_no_repost' ((TraceCount 'achievement_notify app=') -eq 1 -and (UiaName 'achievement-notify-state').Contains('posted=1 ')) ("notify lines={0} state='{1}'" -f (TraceCount 'achievement_notify app='), (UiaName 'achievement-notify-state'))

  # 4: A on the entry opens the Trophies section.
  $dispatchBefore = Dispatches
  Check 'achn_open_invoked' (Invoke-Id 'notifications-open') 'notifications-open'
  [void](Wait-Name 'achn_panel_open' 'notifications-state' 'open=1 unread=0' 10)
  [void](Wait-Name 'achn_focus_achievement' 'notifications-state' 'kind=achievement' 10)
  Start-Sleep -Milliseconds 600
  Shot 'panel'
  Focus-HomeDeck
  Key '{ENTER}'
  [void](Wait-Name 'achn_trophies_section' 'game-achievements-state' 'game=900001 unlocked=4 total=5 state=ready section=open' 15)
  Start-Sleep -Milliseconds 800
  Shot 'trophies_section'
  Check 'achn_zero_launches' ((Dispatches) -eq $dispatchBefore) ("launch_dispatch +{0}" -f ((Dispatches) - $dispatchBefore))
  Key '{ESC}'
  Start-Sleep -Milliseconds 600

  # 5: restart does not repost.
  Check 'achn_notifications_saved' (WaitFor { (TraceCount 'notifications_saved') -gt 0 } 15) 'notifications_saved traced'
  Start-Sleep -Milliseconds 800
  $countBefore = NotifCount
  $notifyBefore = TraceCount 'achievement_notify app='
  Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force
  Start-Sleep -Milliseconds 800
  $script:proc = $null
  Start-HomeDeck
  Check 'achn_relaunch_library' ($null -ne (Wait-Uia 'library-open' 30)) 'library-open after relaunch'
  [void](WaitFor { (NotifCount) -ge 0 } 20)
  Focus-HomeDeck
  Key 'c'
  [void](Wait-Name 'achn_restart_tab' 'achievement-notify-state' 'snapshot=2 seeded=0 posted=0 last=none why=tab save=ok' 20)
  Focus-HomeDeck
  Key '{ESC}'
  $before = TraceCount 'achievements_refresh why=rescan'
  Focus-HomeDeck
  Key 's'
  Await-Refresh 'achn_restart_rescan' 'rescan' $before
  [void](Wait-Name 'achn_restart_no_post' 'achievement-notify-state' 'seeded=0 posted=0 last=none why=rescan' 15)
  Check 'achn_restart_trace' ((TraceCount 'achievement_notify app=') -eq $notifyBefore) ("notify lines {0} -> {1}" -f $notifyBefore, (TraceCount 'achievement_notify app='))
  Check 'achn_restart_count' ((NotifCount) -eq $countBefore) ("notifications count {0} -> {1}" -f $countBefore, (NotifCount))
  Shot 'after_restart'

  if (Test-Path $trace) {
    Get-Content $trace | Select-String -Pattern '(achievement_notify|achievements_refresh)' | Select-Object -Last 12 | ForEach-Object { Log "  trace: $_" }
  }
  Check 'achn_no_hung_probes_total' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  if ($proc) { Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 500 }
  foreach ($k in $oldEnv.Keys) { [Environment]::SetEnvironmentVariable($k, $oldEnv[$k]) }
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  if (Test-Path $backup) {
    Move-Item $backup $profileDir
  }
}

if ($failures.Count -gt 0) {
  Log ("ACHIEVEMENT_NOTIFY_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Log 'ACHIEVEMENT_NOTIFY_SMOKE PASS'
exit 0
