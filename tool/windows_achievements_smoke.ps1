# CI smoke for M78 "real Steam achievements (Trophies tab) from local data".
# Drives the release build through UIA (same as the Ally harness) and the
# runner's bare-key hook (SendKeys `s`, `c`, arrows, Enter, Esc):
#   1. Fresh profile (the real one is backed up and restored) and a
#      HOMEDECK_STEAM_ROOT fixture with HOMEDECK_STORES_FIXTURE_ONLY=1:
#      three app manifests plus the synthetic stats cache committed under
#      test/fixtures/steam_achievements (schema + user stats binaries,
#      librarycache icons, localconfig.vdf). Bare `s` imports the games.
#   2. Bare `c` opens the Achievements tab: `achievements-state` reads
#      `tab=open games=3 recent=4 focus=900002 col=games state=ready`
#      (Bravo was played last). D-pad Down / Left / Right move the focus.
#   3. Enter on Alpha opens its detail achievements section:
#      `game-achievements-state` = `game=900001 unlocked=3 total=5
#      state=ready section=open`, no launch_dispatch. Esc returns to the
#      tab on the same row. Charlie (no schema) reads `state=none`.
#   4. WM_NULL probes (SendMessageTimeout 2s, SMTO_ABORTIFHUNG) after every
#      key and poll: zero hung.
# Screenshots land in smoke-achievements\ (uploaded by CI).
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe')
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdAch {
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
$shots = Join-Path $PWD 'smoke-achievements'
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
  if ([HdAch]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdAch]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdAch]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "ach_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdAch]::Children($hwnd))
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 40 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
  } catch { Log "  uia dump failed: $_" }
  if (Test-Path $trace) {
    Get-Content $trace | Select-String -Pattern '(achievements_|enter_confirm|launch_dispatch|scan_)' | Select-Object -Last 40 | ForEach-Object { Log "  trace: $_" }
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

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-achievements'
$backup = "$profileDir.achievements-backup-$PID"
$envVars = [ordered]@{
  HOMEDECK_STORES_FIXTURE_ONLY = '1'
  HOMEDECK_SKIP_FIRST_RUN = '1'
  HOMEDECK_STEAM_ROOT = (Join-Path $fixtureRoot 'Steam')
}
$oldEnv = @{}
try {
  # 1: fixture Steam root + fresh profile.
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
  $steam = $envVars.HOMEDECK_STEAM_ROOT
  $steamapps = Join-Path $steam 'steamapps'
  New-Item -ItemType Directory -Force -Path $steamapps | Out-Null
  Write-Manifest $steamapps '900001' 'Achievement Alpha'
  Write-Manifest $steamapps '900002' 'Achievement Bravo'
  Write-Manifest $steamapps '900003' 'Achievement Charlie'
  Copy-Item -Recurse -Force (Join-Path $repo 'test\fixtures\steam_achievements\*') $steam
  Check 'ach_fixture_schema' (Test-Path (Join-Path $steam 'appcache\stats\UserGameStatsSchema_900001.bin')) 'synthetic schema copied'

  if (Test-Path $profileDir) {
    Remove-Item -Recurse -Force $backup -ErrorAction SilentlyContinue
    Move-Item $profileDir $backup
  }
  Remove-Item -Force $trace -ErrorAction SilentlyContinue
  foreach ($k in $envVars.Keys) {
    $oldEnv[$k] = [Environment]::GetEnvironmentVariable($k)
    [Environment]::SetEnvironmentVariable($k, $envVars[$k])
  }
  Start-HomeDeck

  Check 'ach_library_open_found' ($null -ne (Wait-Uia 'library-open' 30)) 'AutomationId library-open on Home'
  Check 'ach_peer_hidden_on_home' ($null -eq (Find-Uia 'achievements-state')) 'achievements-state hidden on Home'
  Focus-HomeDeck
  $shell.SendKeys('s')
  Check 'ach_scan_s' (WaitFor { (AppCount) -ge 3 } 60) ("apps={0}" -f (AppCount))
  Start-Sleep -Milliseconds 800

  # 2: the tab.
  $dispatchBefore = Dispatches
  $hungBefore = $script:hung
  Focus-HomeDeck
  Key 'c'
  [void](Wait-Name 'ach_tab_ready' 'achievements-state' 'tab=open games=3 recent=4 focus=900002 col=games state=ready' 20)
  Start-Sleep -Milliseconds 800
  Shot 'tab'
  Focus-HomeDeck
  Key '{DOWN}'
  [void](Wait-Name 'ach_down_alpha' 'achievements-state' 'focus=900001 col=games')
  Key '{LEFT}'
  [void](Wait-Name 'ach_left_recent' 'achievements-state' 'focus=900001 col=recent')
  Key '{DOWN}'
  [void](Wait-Name 'ach_recent_down' 'achievements-state' 'focus=900002 col=recent')
  Key '{RIGHT}'
  [void](Wait-Name 'ach_right_games' 'achievements-state' 'focus=900001 col=games')

  # 3: Enter opens Alpha's section; Esc back to the same row.
  Key '{ENTER}'
  [void](Wait-Name 'ach_alpha_section' 'game-achievements-state' 'game=900001 unlocked=3 total=5 state=ready section=open')
  Wait-Hidden 'ach_tab_peer_hidden_under_detail' 'achievements-state'
  Start-Sleep -Milliseconds 800
  Shot 'alpha_section'
  Key '{DOWN}'
  Key '{DOWN}'
  Key '{DOWN}'
  Shot 'alpha_section_locked'
  Key '{ESC}'
  Wait-Hidden 'ach_section_closed' 'game-achievements-state'
  [void](Wait-Name 'ach_back_same_row' 'achievements-state' 'focus=900001 col=games')
  Key '{DOWN}'
  [void](Wait-Name 'ach_down_charlie' 'achievements-state' 'focus=900003 col=games')
  Key '{ENTER}'
  [void](Wait-Name 'ach_charlie_no_data' 'game-achievements-state' 'game=900003 unlocked=0 total=0 state=none section=open')
  Start-Sleep -Milliseconds 600
  Shot 'charlie_no_data'
  Key '{ESC}'
  [void](Wait-Name 'ach_back_charlie' 'achievements-state' 'focus=900003 col=games')
  Start-Sleep -Milliseconds 800
  Check 'ach_zero_launches' ((Dispatches) -eq $dispatchBefore) ("launch_dispatch +{0}" -f ((Dispatches) - $dispatchBefore))
  Check 'ach_no_hung_probes_navigating' ($script:hung -eq $hungBefore) ("hung={0} of {1} probes" -f ($script:hung - $hungBefore), $script:probes)
  if (Test-Path $trace) {
    Get-Content $trace | Select-String -Pattern 'achievements_read' | Select-Object -Last 6 | ForEach-Object { Log "  trace: $_" }
  }
  Check 'ach_no_hung_probes_total' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  if ($proc) { Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue; Start-Sleep -Milliseconds 500 }
  foreach ($k in $oldEnv.Keys) { [Environment]::SetEnvironmentVariable($k, $oldEnv[$k]) }
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
  if (Test-Path $backup) {
    Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
    Move-Item $backup $profileDir
  }
}

if ($failures.Count -gt 0) {
  Log ("ACHIEVEMENTS_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Log 'ACHIEVEMENTS_SMOKE PASS'
exit 0
