# CI smoke for M74 sleep / resume handling (iiSU parity gap 9).
# The runner's CI hook (HOMEDECK_POWER_TEST=1) turns a posted
# WM_HOMEDECK_POWER_TEST into the real WM_POWERBROADCAST sequence it would
# get from Windows: suspend = PBT_APMSUSPEND + display off, resume =
# PBT_APMRESUMEAUTOMATIC + PBT_APMRESUMESUSPEND + display on.
#   0. Control: without HOMEDECK_POWER_TEST the hook is ignored
#      (`power_test_ignored`, no `power_suspend`).
#   1. Fixture library ($Games Steam games, HOMEDECK_STORES_FIXTURE_ONLY=1),
#      Steam folder open, focus on the second tile of page 2.
#   2. $Cycles suspend / resume cycles with HomeDeck in front. In cycles 2
#      and 4 the taskbar takes the foreground while "asleep", so the
#      resume must reclaim it. Each cycle: music ducks on suspend and is
#      back to the same `music-state` within 5s of the resume, HomeDeck is
#      the foreground window, `library-folder-page` is unchanged (same
#      page, same focused tile), `power-state` reads `last=resume
#      count=<n>` with `heal=ok`. The first cycle runs after the rescan
#      threshold (HOMEDECK_POWER_RESCAN_AFTER_S) and must read
#      `rescan=ran` with the library still on screen (no
#      `library-rescanning`, same app count); later cycles read
#      `rescan=skipped reason=recent`.
#   3. Display off / on only: `display_on`, `power_resume src=display`.
#   4. A fixture game in front: suspend / resume leaves it in front,
#      the music stays ducked, `rescan=skipped reason=game heal=game`.
#   WM_NULL probes (SMTO_ABORTIFHUNG, 1000ms) run through every wait:
#   0 may hang.
# Screenshots land in smoke-power\.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$Cycles = 5,
  [int]$Games = 24,
  [int]$RescanAfterSec = 45
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
$env:HOMEDECK_SKIP_FIRST_RUN = '1'
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdPower {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern void SwitchToThisWindow(IntPtr h, bool alt);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindow(string cls, string title);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  public static uint ForegroundPid() { uint pid; GetWindowThreadProcessId(GetForegroundWindow(), out pid); return pid; }
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
$shots = Join-Path $PWD 'smoke-power'
New-Item -ItemType Directory -Force -Path $shots | Out-Null
$failures = New-Object System.Collections.Generic.List[string]
# WM_APP + 0xF4; WPARAM 1 suspend, 2 resume, 3 display off, 4 display on.
$WM_POWER_TEST = 0x80F4
function Log($m) { Write-Host ("[{0}] {1}" -f (Get-Date).ToString('HH:mm:ss.fff'), $m) }
function Check($name, [bool]$ok, $detail) {
  Log ("CHECK {0}: {1} -- {2}" -f $name, $(if ($ok) { 'PASS' } else { 'FAIL' }), $detail)
  if (-not $ok) { $failures.Add($name); Dump-Diag $name }
}
function AppCount() {
  if (-not (Test-Path $lib)) { return 0 }
  try { return @((Get-Content $lib -Raw | ConvertFrom-Json).apps).Count } catch { return 0 }
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero
$script:probes = 0
$script:hung = 0
$script:maxProbeMs = 0
$script:sawRescanning = $false

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $script:probes++
  $ok = [HdPower]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 1000, [ref]$r) -ne [IntPtr]::Zero
  $ms = $sw.ElapsedMilliseconds
  if ($ms -gt $script:maxProbeMs) { $script:maxProbeMs = $ms }
  if (-not $ok) {
    $script:hung++
    Log ("  HUNG WM_NULL probe #{0} ({1}ms)" -f $script:probes, $ms)
  }
}
function WaitFor([scriptblock]$cond, [int]$timeoutSec) {
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    if (& $cond) { return $true }
    Probe
    Start-Sleep -Milliseconds 150
  }
  return [bool](& $cond)
}
function Focus-Window([IntPtr]$target, [int]$targetPid) {
  for ($i = 0; $i -lt 5; $i++) {
    [void][HdPower]::SetForegroundWindow($target)
    [void]$shell.AppActivate($targetPid)
    Start-Sleep -Milliseconds 300
    if ([HdPower]::GetForegroundWindow() -eq $target) { return $true }
  }
  return $false
}
function Focus-HomeDeck() {
  if (-not (Focus-Window $hwnd $proc.Id)) { Log 'warn: HomeDeck is not foreground' }
}
function Find-Uia([string]$automationId) {
  $root = [Windows.Automation.AutomationElement]::FromHandle($hwnd)
  $cond = New-Object Windows.Automation.PropertyCondition(
    [Windows.Automation.AutomationElement]::AutomationIdProperty, $automationId)
  try { return $root.FindFirst([Windows.Automation.TreeScope]::Descendants, $cond) } catch { return $null }
}
function Wait-Uia([string]$automationId, [int]$timeoutSec) {
  $script:found = $null
  [void](WaitFor { $script:found = Find-Uia $automationId; $null -ne $script:found } $timeoutSec)
  return $script:found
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
    $bmp.Save((Join-Path $shots "power_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  if ($hwnd -eq [IntPtr]::Zero) { return }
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
  $script:hwnd = [IntPtr]::Zero
}
function TraceLines($skip) {
  return @((Get-HdTraceSince -Lines @(Get-HdCompleteTrace -Path $trace -Window $hwnd) -Mark $skip) | ForEach-Object { ($_ -split ' ', 2)[1] })
}
function TraceCount() { return New-HdTraceMark -Lines @(Get-HdCompleteTrace -Path $trace -Window $hwnd) }
function PowerTest([int]$kind) {
  [void][HdPower]::PostMessage($hwnd, $WM_POWER_TEST, [IntPtr]$kind, [IntPtr]::Zero)
  Probe
}
function Write-Manifest([string]$steamapps, [string]$appId, [string]$name) {
  [IO.File]::WriteAllText((Join-Path $steamapps "appmanifest_$appId.acf"),
    ("`"AppState`"`n{{`n`t`"appid`"`t`t`"{0}`"`n`t`"name`"`t`t`"{1}`"`n`t`"StateFlags`"`t`t`"4`"`n}}`n" -f $appId, $name))
}
function FixtureProcs() { return @(Get-Process PowerFixture -ErrorAction SilentlyContinue) }
function RescanSettled() { $s = UiaName 'power-state'; return ($s -match ' rescan=(ran|skipped)') }

$fixRoot = Join-Path $env:TEMP 'homedeck-smoke-power'
$steam = Join-Path $fixRoot 'Steam'
$steamapps = Join-Path $steam 'steamapps'
$bin = Join-Path $fixRoot 'bin'
$fixtureExe = Join-Path $bin 'PowerFixture.exe'
$powerEnv = @{
  HOMEDECK_STEAM_ROOT = $steam
  HOMEDECK_STORES_FIXTURE_ONLY = '1'
  HOMEDECK_POWER_TEST = '1'
  HOMEDECK_POWER_RESCAN_AFTER_S = "$RescanAfterSec"
  HOMEDECK_POWER_RESCAN_DELAY_MS = '1500'
}
try {
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  New-Item -ItemType Directory -Force -Path $steamapps, $bin | Out-Null
  foreach ($n in 1..$Games) {
    Write-Manifest $steamapps ("{0}" -f (9400000 + $n)) ("Power Game {0:D2}" -f $n)
  }
  # Fixture game: a window that activates itself and stays until killed.
  Add-Type -OutputAssembly $fixtureExe -OutputType WindowsApplication -ReferencedAssemblies ([Windows.Forms.Form].Assembly.Location), ([Drawing.Point].Assembly.Location) -TypeDefinition @"
using System;
using System.Runtime.InteropServices;
using System.Windows.Forms;
public static class PowerFixtureMain {
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr h);
  [STAThread] public static void Main(string[] args) {
    var form = new Form();
    form.Text = "HomeDeck Power Fixture Game";
    form.Width = 800; form.Height = 450;
    form.StartPosition = FormStartPosition.CenterScreen;
    form.Shown += (s, e) => { form.Activate(); SetForegroundWindow(form.Handle); };
    Application.Run(form);
  }
}
"@

  # 0: control — the hook is off unless HOMEDECK_POWER_TEST=1.
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Start-HomeDeck @{ HOMEDECK_STORES_FIXTURE_ONLY = '1' }
  [void](Wait-Uia 'library-open' 30)
  $mark = TraceCount
  PowerTest 1
  Start-Sleep -Milliseconds 1500
  $lines = TraceLines $mark
  Check 'power_hook_off_by_default' ((@($lines | Where-Object { $_ -match '^power_test_ignored' }).Count -ge 1) -and (@($lines | Where-Object { $_ -match '^power_suspend' }).Count -eq 0) -and ((UiaName 'power-state') -eq '')) (($lines | Where-Object { $_ -match '^power' }) -join ' | ')
  Stop-HomeDeck

  # 1: fixture library, folder page 2, second tile.
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  # This is a pre-start prefix, not an acceptance count.
  $startMark = New-HdTraceMark -Lines @(if (Test-Path $trace) { Get-Content $trace -Encoding UTF8 })
  Start-HomeDeck $powerEnv
  [void](Wait-Uia 'library-open' 30)
  Check 'power_registered' (WaitFor { @(TraceLines $startMark | Where-Object { $_ -match '^power_register display=1' }).Count -ge 1 } 10) 'RegisterPowerSettingNotification(GUID_CONSOLE_DISPLAY_STATE)'
  Focus-HomeDeck
  $shell.SendKeys('s')
  Check 'power_scan_s' (WaitFor { (AppCount) -ge $Games } 90) ("apps={0}" -f (AppCount))
  $scanDone = Get-Date
  Start-Sleep -Seconds 2
  Check 'power_library_open' (Invoke-Id 'library-open') 'InvokePattern'
  Check 'power_folder_open' (Invoke-Id 'library-folder-open') 'InvokePattern'
  Check 'power_folder_focused' (WaitFor { (UiaName 'library-folder-page').Contains('focused Power Game 01') } 15) ("page='{0}'" -f (UiaName 'library-folder-page'))
  Check 'power_next_page' (Invoke-Id 'library-folder-next-page') 'InvokePattern'
  [void](WaitFor { (UiaName 'library-folder-page') -match 'page 2 of' } 10)
  Focus-HomeDeck
  $shell.SendKeys('{RIGHT}')
  Start-Sleep -Milliseconds 600
  $page = UiaName 'library-folder-page'
  Check 'power_focus_page2' ($page -match 'page 2 of \d+, .*, focused Power Game \d\d$' -and -not $page.Contains('focused Power Game 01')) ("page='{0}'" -f $page)
  [void](WaitFor { (UiaName 'music-state') -match 'ducked=false' } 15)
  Start-Sleep -Seconds 2
  $musicBefore = UiaName 'music-state'
  Check 'power_music_before' ($musicBefore -match '^playing=(true|false) volume=[01]\.\d\d ducked=false$') ("music-state='{0}'" -f $musicBefore)
  $appsBefore = AppCount
  Shot '0_before'

  # The first resume must be past the rescan threshold.
  while (((Get-Date) - $scanDone).TotalSeconds -lt ($RescanAfterSec + 3)) {
    Probe
    Start-Sleep -Milliseconds 250
  }
  Focus-HomeDeck

  # 2: suspend / resume cycles with HomeDeck in front.
  $script:hung = 0
  $movedCycles = 0
  for ($c = 1; $c -le $Cycles; $c++) {
    $label = "power_cycle$c"
    $mark = TraceCount
    PowerTest 1
    $ok = WaitFor { (UiaName 'power-state').StartsWith(("last=suspend count={0} " -f ($c - 1))) } 5
    Check "${label}_suspend_state" $ok ("power-state='{0}'" -f (UiaName 'power-state'))
    $ok = WaitFor { $m = UiaName 'music-state'; $m.Contains('ducked=true') } 5
    Check "${label}_music_ducked" $ok ("music-state='{0}'" -f (UiaName 'music-state'))
    $moved = $false
    if ($c % 2 -eq 0) {
      # The shell takes the foreground while "asleep" (lock / wake UI).
      $tray = [HdPower]::FindWindow('Shell_TrayWnd', $null)
      $shell.SendKeys('{F15}')
      [void][HdPower]::SetForegroundWindow($tray)
      [HdPower]::SwitchToThisWindow($tray, $true)
      $moved = WaitFor { [HdPower]::GetForegroundWindow() -ne $hwnd } 2
      Log ("  {0}: foreground moved to the taskbar: {1}" -f $label, $moved)
      if ($moved) { $movedCycles++ }
    }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    PowerTest 2
    $ok = WaitFor { (UiaName 'power-state').StartsWith(("last=resume count={0} " -f $c)) } 5
    Check "${label}_resume_state" $ok ("power-state='{0}'" -f (UiaName 'power-state'))
    $ok = WaitFor { (UiaName 'music-state') -eq $musicBefore } 5
    $musicMs = $sw.ElapsedMilliseconds
    Check "${label}_music_restored_5s" ($ok -and $musicMs -le 5500) ("music-state='{0}' after {1}ms (before '{2}')" -f (UiaName 'music-state'), $musicMs, $musicBefore)
    $front = WaitFor { [HdPower]::GetForegroundWindow() -eq $hwnd } 5
    Check "${label}_foreground" $front ("foreground pid={0} homedeck={1} moved={2}" -f [HdPower]::ForegroundPid(), $proc.Id, $moved)
    $pageNow = UiaName 'library-folder-page'
    Check "${label}_same_tile" ($pageNow -eq $page) ("page='{0}' expected '{1}'" -f $pageNow, $page)
    $settled = WaitFor { if ((Find-Uia 'library-rescanning') -ne $null) { $script:sawRescanning = $true }; RescanSettled } 30
    $state = UiaName 'power-state'
    Check "${label}_heal" ($state -match ' heal=ok$') ("power-state='{0}'" -f $state)
    if ($c -eq 1) {
      Check "${label}_rescan_ran" ($settled -and $state.Contains(' rescan=ran ')) ("power-state='{0}'" -f $state)
    } else {
      Check "${label}_rescan_skipped_recent" ($settled -and $state.Contains(' rescan=skipped reason=recent ')) ("power-state='{0}'" -f $state)
    }
    $lines = TraceLines $mark
    $text = ($lines | Where-Object { $_ -match '^(power_|display_)' }) -join ' | '
    $oneSuspend = @($lines | Where-Object { $_ -match '^power_suspend src=apm front=1' }).Count -eq 1
    $resumes = @($lines | Where-Object { $_ -match '^power_resume src=automatic count=\d+ front=1 game=0' }).Count -eq 1
    $displayOn = @($lines | Where-Object { $_ -match '^display_on$' }).Count -eq 1
    Check "${label}_trace" ($oneSuspend -and $resumes -and $displayOn -and @($lines | Where-Object { $_ -match '^power_resume ' }).Count -eq 1) $text
    if ($moved) {
      Check "${label}_reclaim_trace" (@($lines | Where-Object { $_ -match '^power_reclaim src=automatic ok=1' }).Count -eq 1) $text
    }
    Shot "cycle$c"
    Focus-HomeDeck
  }
  Check 'power_cycles_page_still_2' ((UiaName 'library-folder-page') -eq $page) ("page='{0}'" -f (UiaName 'library-folder-page'))
  Check 'power_no_busy_chrome' (-not $script:sawRescanning) 'library-rescanning never appeared over the populated library'
  Check 'power_apps_unchanged' ((AppCount) -eq $appsBefore) ("apps={0} before={1}" -f (AppCount), $appsBefore)
  Log ("  cycles where the taskbar took the foreground: {0}" -f $movedCycles)

  # 3: display off / on only (Modern Standby screen-off).
  $n = $Cycles + 1
  $mark = TraceCount
  PowerTest 3
  [void](WaitFor { (UiaName 'power-state').StartsWith('last=suspend ') } 5)
  PowerTest 4
  $ok = WaitFor { (UiaName 'power-state').StartsWith(("last=resume count={0} " -f $n)) -and (UiaName 'music-state') -eq $musicBefore } 6
  $lines = TraceLines $mark
  $text = ($lines | Where-Object { $_ -match '^(power_|display_)' }) -join ' | '
  Check 'power_display_cycle' ($ok -and @($lines | Where-Object { $_ -match '^display_off$' }).Count -eq 1 -and @($lines | Where-Object { $_ -match '^display_on$' }).Count -eq 1 -and @($lines | Where-Object { $_ -match '^power_resume src=display ' }).Count -eq 1) ("power-state='{0}' music='{1}' | {2}" -f (UiaName 'power-state'), (UiaName 'music-state'), $text)
  Check 'power_display_same_tile' ((UiaName 'library-folder-page') -eq $page) ("page='{0}'" -f (UiaName 'library-folder-page'))
  [void](WaitFor { RescanSettled } 10)

  # 4: a fixture game in front is left alone.
  $n++
  $game = Start-Process $fixtureExe -PassThru
  $gameHwnd = [IntPtr]::Zero
  [void](WaitFor { $game.Refresh(); $script:gameHwnd = $game.MainWindowHandle; $script:gameHwnd -ne [IntPtr]::Zero } 15)
  $gameHwnd = $script:gameHwnd
  $gameFront = Focus-Window $gameHwnd $game.Id
  Check 'power_game_front' $gameFront ("foreground pid={0} game={1}" -f [HdPower]::ForegroundPid(), $game.Id)
  Check 'power_game_music_ducked' (WaitFor { (UiaName 'music-state').Contains('ducked=true') } 5) ("music-state='{0}'" -f (UiaName 'music-state'))
  $mark = TraceCount
  PowerTest 1
  [void](WaitFor { (UiaName 'power-state').StartsWith('last=suspend ') } 5)
  PowerTest 2
  [void](WaitFor { (UiaName 'power-state').StartsWith(("last=resume count={0} " -f $n)) } 5)
  # Give a wrong reclaim or unduck time to happen.
  [void](WaitFor { $false } 4)
  $state = UiaName 'power-state'
  Check 'power_game_left_in_front' ([HdPower]::ForegroundPid() -eq $game.Id) ("foreground pid={0} game={1}" -f [HdPower]::ForegroundPid(), $game.Id)
  Check 'power_game_music_stays_ducked' ((UiaName 'music-state').Contains('ducked=true')) ("music-state='{0}'" -f (UiaName 'music-state'))
  Check 'power_game_state' ($state -eq ("last=resume count={0} rescan=skipped reason=game heal=game" -f $n)) ("power-state='{0}'" -f $state)
  $lines = TraceLines $mark
  $text = ($lines | Where-Object { $_ -match '^(power_|display_)' }) -join ' | '
  Check 'power_game_trace' (@($lines | Where-Object { $_ -match '^power_suspend src=apm front=0' }).Count -eq 1 -and @($lines | Where-Object { $_ -match '^power_resume src=automatic count=\d+ front=0 game=1' }).Count -eq 1 -and @($lines | Where-Object { $_ -match '^power_reclaim' }).Count -eq 0) $text
  Shot 'game_front'
  Stop-Process -Id $game.Id -Force -ErrorAction SilentlyContinue
  Focus-HomeDeck
  Check 'power_game_closed_music_back' (WaitFor { (UiaName 'music-state') -eq $musicBefore } 8) ("music-state='{0}'" -f (UiaName 'music-state'))

  Check 'power_no_hung_probes' ($script:hung -eq 0) ("probes={0} hung={1} max={2}ms" -f $script:probes, $script:hung, $script:maxProbeMs)
} finally {
  if ($proc) { Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  FixtureProcs | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 500
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("POWER_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Log 'POWER_SMOKE PASS'
exit 0
