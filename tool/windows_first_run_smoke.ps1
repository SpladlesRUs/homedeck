# CI smoke for M69 "first-run setup".
# Drives the release build through UIA (same as the Ally harness) and the
# runner's bare-key hook (SendKeys Enter / arrows / Esc):
#   1. Fresh profile, no bypass, fixture stores (Epic + Steam with art, an
#      empty Start Menu root): setup opens on `step=welcome` instead of Home;
#      no Home / Settings / empty-rescan peers are up.
#   2. setup-next → stores (detected ones ticked); Esc goes back a step;
#      Enter toggles the focused store off and on; setup-next scans and moves
#      on to pins on its own; Enter / {RIGHT} / Enter picks 2 games; the
#      autostart step is left off (no Run value); setup-next finishes.
#   3. Home: library.json has exactly the 2 pins, and {RIGHT} from Now
#      Playing lands on the first pin (game-art-state game=<name>).
#   4. Relaunch: setup does not reappear.
#   5. Settings → settings-run-setup re-opens setup; setup-skip finishes it
#      with the pins kept; a relaunch stays on Home.
# Every other smoke runs with HOMEDECK_SKIP_FIRST_RUN=1 (CI job env); this
# one clears it for its own launches.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe')
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdSetup {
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
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$setupJson = Join-Path $profileDir 'setup.json'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$shots = Join-Path $PWD 'smoke-first-run'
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
function HomePinIds() {
  $j = LibJson
  if ($null -eq $j -or $null -eq $j.home) { return @() }
  return @($j.home.slots | Where-Object { $_ })
}
function AppName([string]$id) {
  $j = LibJson
  if ($null -eq $j) { return '' }
  $app = @($j.apps | Where-Object { $_.id -eq $id }) | Select-Object -First 1
  if ($null -eq $app) { return '' }
  return [string]$app.displayName
}
function RunValue() {
  $item = Get-ItemProperty -Path $runKey -Name 'HomeDeck' -ErrorAction SilentlyContinue
  if ($null -eq $item) { return $null }
  return [string]$item.HomeDeck
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdSetup]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdSetup]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdSetup]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "setup_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdSetup]::Children($hwnd))
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 40 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
  } catch { Log "  uia dump failed: $_" }
  Shot "diag_$label"
}
function State() { return UiaName 'setup-state' }
# Polls the setup-state Name until it matches $pattern (regex).
function Wait-State([string]$label, [string]$pattern, [int]$timeoutSec = 15) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ok = WaitFor { (State) -match $pattern } $timeoutSec
  Check $label $ok ("after {0:N0}ms state='{1}' expected~'{2}'" -f $sw.ElapsedMilliseconds, (State), $pattern)
  if (-not $ok) { Dump-Diag $label }
  return $ok
}
function StoresCount() {
  if ((State) -match 'stores=(\d+)') { return [int]$Matches[1] }
  return -1
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
function Start-HomeDeck([switch]$Bypass) {
  $script:hwnd = [IntPtr]::Zero
  if ($Bypass) { $env:HOMEDECK_SKIP_FIRST_RUN = '1' } else { Remove-Item Env:HOMEDECK_SKIP_FIRST_RUN -ErrorAction SilentlyContinue }
  $script:proc = Start-Process $Exe -PassThru
  $deadline = (Get-Date).AddSeconds(60)
  while ((Get-Date) -lt $deadline -and $script:hwnd -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 250
    $script:proc.Refresh()
    $script:hwnd = $script:proc.MainWindowHandle
  }
  if ($script:hwnd -eq [IntPtr]::Zero) { throw 'HomeDeck window never appeared' }
}
function Stop-HomeDeck() {
  if ($script:proc) { Stop-Process -Id $script:proc.Id -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Seconds 1
}

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-first-run'
$savedSkip = $env:HOMEDECK_SKIP_FIRST_RUN
$savedRun = RunValue
try {
  Remove-ItemProperty -Path $runKey -Name 'HomeDeck' -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
  $epic = Join-Path $fixtureRoot 'Epic\Manifests'
  New-Item -ItemType Directory -Force -Path $epic | Out-Null
  foreach ($n in 1..2) {
    [IO.File]::WriteAllText((Join-Path $epic "setup$n.item"),
      ('{{"AppName":"SetupEpic{0}","DisplayName":"Setup Epic {0}","CatalogNamespace":"sns{0}","CatalogItemId":"sitem{0}"}}' -f $n))
  }
  $steam = Join-Path $fixtureRoot 'Steam'
  $steamapps = Join-Path $steam 'steamapps'
  $cache = Join-Path $steam 'appcache\librarycache'
  New-Item -ItemType Directory -Force -Path $steamapps, $cache | Out-Null
  foreach ($n in 1..3) {
    $id = 9300000 + $n
    [IO.File]::WriteAllText((Join-Path $steamapps "appmanifest_$id.acf"),
      ("`"AppState`"`n{{`n`t`"appid`"`t`t`"{0}`"`n`t`"name`"`t`t`"Setup Steam {1}`"`n`t`"StateFlags`"`t`t`"4`"`n}}`n" -f $id, $n))
    $bmp = New-Object Drawing.Bitmap 600, 900
    $g = [Drawing.Graphics]::FromImage($bmp)
    $g.Clear([Drawing.Color]::FromArgb(30, 60 + 50 * $n, 140))
    $g.DrawString("STEAM $n", (New-Object Drawing.Font 'Arial', 60), [Drawing.Brushes]::White, 40, 40)
    $g.Dispose()
    $bmp.Save((Join-Path $cache "${id}_library_600x900.jpg"), [Drawing.Imaging.ImageFormat]::Jpeg)
    $bmp.Dispose()
  }
  $startMenu = Join-Path $fixtureRoot 'StartMenu'
  New-Item -ItemType Directory -Force -Path $startMenu | Out-Null
  $env:HOMEDECK_EPIC_ROOT = Split-Path $epic
  $env:HOMEDECK_STEAM_ROOT = $steam
  $env:HOMEDECK_START_MENU_ROOT = $startMenu
  $games = 5

  # 1: fresh profile, no bypass → setup instead of Home.
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Start-HomeDeck
  $state = Wait-Uia 'setup-state' 30
  Check 'setup_shown_on_fresh_profile' ($null -ne $state) ("state='{0}'" -f (State))
  [void](Wait-State 'setup_welcome' '^step=welcome stores=\d+ pins=0$')
  Check 'setup_no_home_peers' (($null -eq (Find-Uia 'library-open')) -and ($null -eq (Find-Uia 'settings-open'))) 'library-open / settings-open hidden'
  Check 'setup_no_empty_rescan_peer' ($null -eq (Find-Uia 'library-empty-rescan')) 'library-empty-rescan hidden'
  Check 'setup_welcome_has_no_back' ($null -eq (Find-Uia 'setup-back')) 'no Back on the first step'
  Check 'setup_welcome_has_skip' ($null -ne (Find-Uia 'setup-skip')) 'setup-skip shown'
  Shot 'welcome'

  # 2: stores (B back once), toggle, scan, pins, autostart, finish.
  Check 'setup_next_welcome' (Invoke-Id 'setup-next') 'InvokePattern'
  [void](Wait-State 'setup_stores' '^step=stores ')
  [void](WaitFor { (StoresCount) -ge 3 } 10)
  $detected = StoresCount
  Check 'setup_fixture_stores_ticked' ($detected -ge 3) ("stores={0} (Epic, Steam, Start Menu expected)" -f $detected)
  Check 'setup_stores_has_back' ($null -ne (Find-Uia 'setup-back')) 'setup-back shown'
  Focus-HomeDeck
  Key '{ESC}'
  [void](Wait-State 'setup_b_goes_back' '^step=welcome ')
  Check 'setup_next_again' (Invoke-Id 'setup-next') 'InvokePattern'
  [void](Wait-State 'setup_stores_again' ("^step=stores stores={0} " -f $detected))
  Shot 'stores'
  Focus-HomeDeck
  Key '{ENTER}'
  [void](Wait-State 'setup_store_toggled_off' ("stores={0} " -f ($detected - 1)))
  Key '{ENTER}'
  [void](Wait-State 'setup_store_toggled_on' ("stores={0} " -f $detected))

  $sw = [Diagnostics.Stopwatch]::StartNew()
  Check 'setup_next_scan' (Invoke-Id 'setup-next') 'InvokePattern'
  [void](Wait-State 'setup_scan_reaches_pins' '^step=pins ' 90)
  Check 'setup_scan_imported' ((AppCount) -ge $games) ("apps={0} after {1:N0}ms" -f (AppCount), $sw.ElapsedMilliseconds)
  Check 'setup_scan_no_pins_yet' (@(HomePinIds).Count -eq 0) ("home pins={0}" -f @(HomePinIds).Count)
  Start-Sleep -Seconds 2
  Shot 'pins'
  Focus-HomeDeck
  Key '{ENTER}'
  [void](Wait-State 'setup_pin_one' ' pins=1$')
  Key '{RIGHT}'
  Key '{ENTER}'
  [void](Wait-State 'setup_pin_two' ' pins=2$')
  Shot 'pins_picked'

  Check 'setup_next_pins' (Invoke-Id 'setup-next') 'InvokePattern'
  [void](Wait-State 'setup_autostart' '^step=autostart .* pins=2$')
  Check 'setup_autostart_default_off' ($null -eq (RunValue)) ("Run value='{0}'" -f (RunValue))
  Shot 'autostart'
  Check 'setup_finish' (Invoke-Id 'setup-next') 'InvokePattern'

  # 3: Home with the 2 pins.
  $homeEl = Wait-Uia 'library-open' 20
  Check 'setup_finished_to_home' ($null -ne $homeEl) 'library-open shown'
  Check 'setup_peer_gone' (WaitFor { $null -eq (Find-Uia 'setup-state') } 10) 'setup-state hidden'
  Check 'setup_flag_written' (WaitFor { (Test-Path $setupJson) -and ((Get-Content $setupJson -Raw) -match '"completed":true') } 10) $setupJson
  $pins = @(HomePinIds)
  Check 'home_has_two_pins' ($pins.Count -eq 2) ("home pins={0}" -f $pins.Count)
  Check 'autostart_left_off' ($null -eq (RunValue)) ("Run value='{0}'" -f (RunValue))
  if ($pins.Count -ge 1) {
    $first = AppName $pins[0]
    Focus-HomeDeck
    $onPin = $false
    foreach ($i in 1..3) {
      Key '{RIGHT}'
      if (WaitFor { (UiaName 'game-art-state').Contains("game=$first") } 3) { $onPin = $true; break }
    }
    Check 'home_shows_first_pin' $onPin ("game-art-state='{0}' expected game={1}" -f (UiaName 'game-art-state'), $first)
  }
  Start-Sleep -Milliseconds 800
  Shot 'home'

  # 4: relaunch → no setup.
  Stop-HomeDeck
  Start-HomeDeck
  $homeEl = Wait-Uia 'library-open' 30
  Check 'relaunch_opens_home' ($null -ne $homeEl) 'library-open shown'
  Start-Sleep -Seconds 3
  Check 'relaunch_no_setup' ($null -eq (Find-Uia 'setup-state')) 'setup-state absent'
  Check 'relaunch_pins_kept' (@(HomePinIds).Count -eq 2) ("home pins={0}" -f @(HomePinIds).Count)

  # 5: Settings → Run setup again → B / Skip → Home; relaunch stays on Home.
  Check 'settings_open' (Invoke-Id 'settings-open') 'InvokePattern'
  $rerun = Wait-Uia 'settings-run-setup' 15
  Check 'settings_run_setup_found' ($null -ne $rerun) 'AutomationId settings-run-setup'
  if ($null -eq $rerun) { Dump-Diag 'run_setup_miss' }
  Check 'settings_run_setup_invoked' (Invoke-Id 'settings-run-setup') 'InvokePattern'
  [void](Wait-State 'rerun_welcome' '^step=welcome ')
  Check 'rerun_settings_peers_hidden' (WaitFor { ($null -eq (Find-Uia 'settings-run-setup')) -and ($null -eq (Find-Uia 'settings-autostart')) -and ($null -eq (Find-Uia 'settings-open')) } 10) 'Settings peers hidden during setup'
  Shot 'rerun_welcome'
  Check 'rerun_next' (Invoke-Id 'setup-next') 'InvokePattern'
  [void](Wait-State 'rerun_stores' '^step=stores ')
  Check 'rerun_back_peer' (Invoke-Id 'setup-back') 'InvokePattern'
  [void](Wait-State 'rerun_back_to_welcome' '^step=welcome ')
  Check 'rerun_skip' (Invoke-Id 'setup-skip') 'InvokePattern'
  Check 'rerun_skip_to_home' ($null -ne (Wait-Uia 'library-open' 20)) 'library-open shown'
  Check 'rerun_skip_keeps_pins' (@(HomePinIds).Count -eq 2) ("home pins={0}" -f @(HomePinIds).Count)
  Stop-HomeDeck
  Start-HomeDeck
  [void](Wait-Uia 'library-open' 30)
  Start-Sleep -Seconds 3
  Check 'rerun_relaunch_no_setup' ($null -eq (Find-Uia 'setup-state')) 'setup-state absent'

  # Bypass on a fresh profile: straight to the empty Home (M60 harness path).
  Stop-HomeDeck
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Start-HomeDeck -Bypass
  Check 'bypass_opens_home' ($null -ne (Wait-Uia 'library-open' 30)) 'library-open shown'
  Start-Sleep -Seconds 2
  Check 'bypass_no_setup' ($null -eq (Find-Uia 'setup-state')) 'setup-state absent'
  Check 'bypass_no_flag' (-not (Test-Path $setupJson)) 'setup.json not written'

  Check 'setup_no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  Stop-HomeDeck
  Remove-Item Env:HOMEDECK_EPIC_ROOT -ErrorAction SilentlyContinue
  Remove-Item Env:HOMEDECK_STEAM_ROOT -ErrorAction SilentlyContinue
  Remove-Item Env:HOMEDECK_START_MENU_ROOT -ErrorAction SilentlyContinue
  if ($null -ne $savedSkip) { $env:HOMEDECK_SKIP_FIRST_RUN = $savedSkip } else { Remove-Item Env:HOMEDECK_SKIP_FIRST_RUN -ErrorAction SilentlyContinue }
  Remove-ItemProperty -Path $runKey -Name 'HomeDeck' -ErrorAction SilentlyContinue
  if ($null -ne $savedRun) { Set-ItemProperty -Path $runKey -Name 'HomeDeck' -Value $savedRun }
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("FIRST_RUN_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'FIRST_RUN_SMOKE PASS'
exit 0
