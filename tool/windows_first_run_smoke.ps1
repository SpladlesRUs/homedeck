# CI smoke for M69 "first-run setup" (M81: look & layout and ROM folder
# steps).
# Drives the release build through UIA (same as the Ally harness) and the
# runner's bare-key hook (SendKeys Enter / arrows / Esc):
#   1. Fresh profile, no bypass, fixture stores (Epic + Steam with art, an
#      empty Start Menu root): setup opens on `step=welcome` instead of Home;
#      no Home / Settings / empty-rescan peers are up.
#   2. setup-next → look (M81): setup-theme-next picks Sunset,
#      setup-layout-next picks Carousel; Esc / setup-next keep them unsaved;
#      setup-next saves them (library.json appearance.preset, layoutSelection).
#      → stores (detected ones ticked; Next focused); Esc goes back a step;
#      {UP} then Enter toggles the first store off and on; setup-next → ROM
#      folder (M81): the Windows folder dialog row opens the real dialog,
#      Esc closes it and setup stays on the ROM step;
#      setup-rom-yes opens the browser (HOMEDECK_ROM_BROWSE_ROOTS lists the
#      fixture root first), setup-rom-open / -down / -open reach Roms,
#      setup-rom-use picks it and the step shows roms=3. setup-next saves the
#      ROM folder, scans (ROMs included) and moves on to pins on its own;
#      {UP} Enter / {RIGHT} / Enter picks 2 games; the autostart step is left off
#      (no Run value); setup-next finishes.
#   3. Home: library.json has exactly the 2 pins, the theme, Carousel, the
#      ROM folder and 3 emulated ROM tiles; home-layout-state reads
#      layout=carousel and reaches the first pin.
#   4. Relaunch: setup does not reappear.
#   5. Settings → settings-run-setup re-opens setup; the look step shows the
#      saved theme and layout; setup-skip finishes it with the pins kept; a
#      relaunch stays on Home.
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
  [DllImport("user32.dll")] public static extern bool EnumWindows(EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  // A visible top-level dialog (#32770) of process |pid|, e.g. the folder picker.
  public static IntPtr FindDialog(uint pid) {
    IntPtr found = IntPtr.Zero;
    EnumWindows((h, l) => {
      uint p; GetWindowThreadProcessId(h, out p);
      if (p == pid && IsWindowVisible(h)) {
        var c = new StringBuilder(256); GetClassName(h, c, 256);
        if (c.ToString() == "#32770") { found = h; return false; }
      }
      return true;
    }, IntPtr.Zero);
    return found;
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
function Browse() { return UiaName 'setup-rom-browse' }
function Wait-Browse([string]$label, [string]$pattern, [int]$timeoutSec = 15) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ok = WaitFor { (Browse) -match $pattern } $timeoutSec
  Check $label $ok ("after {0:N0}ms browse='{1}' expected~'{2}'" -f $sw.ElapsedMilliseconds, (Browse), $pattern)
  if (-not $ok) { Dump-Diag $label }
  return $ok
}
function EmulatedCount() {
  $j = LibJson
  if ($null -eq $j) { return 0 }
  return @($j.apps | Where-Object { $_.kind -eq 'emulated' }).Count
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
  # M81: a ROM folder with 3 ROMs in two subfolders (and a non-ROM file).
  $romDir = Join-Path $fixtureRoot 'Roms'
  New-Item -ItemType Directory -Force -Path (Join-Path $romDir 'GBA'), (Join-Path $romDir 'PS2') | Out-Null
  [IO.File]::WriteAllText((Join-Path $romDir 'GBA\Smoke Quest 1.gba'), 'rom')
  [IO.File]::WriteAllText((Join-Path $romDir 'GBA\Smoke Quest 2.gba'), 'rom')
  [IO.File]::WriteAllText((Join-Path $romDir 'PS2\Smoke Disc.iso'), 'rom')
  [IO.File]::WriteAllText((Join-Path $romDir 'readme.txt'), 'not a rom')
  $roms = 3
  $env:HOMEDECK_ROM_BROWSE_ROOTS = $fixtureRoot
  Remove-Item Env:HOMEDECK_ROM_ROOT -ErrorAction SilentlyContinue
  $env:HOMEDECK_EPIC_ROOT = Split-Path $epic
  $env:HOMEDECK_STEAM_ROOT = $steam
  $env:HOMEDECK_START_MENU_ROOT = $startMenu
  $games = 5 + $roms

  # 1: fresh profile, no bypass → setup instead of Home.
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Start-HomeDeck
  $state = Wait-Uia 'setup-state' 30
  Check 'setup_shown_on_fresh_profile' ($null -ne $state) ("state='{0}'" -f (State))
  [void](Wait-State 'setup_welcome' '^step=welcome stores=\d+ pins=0 theme=homedeck layout=standard roms=0 rom=none$')
  Check 'setup_no_home_peers' (($null -eq (Find-Uia 'library-open')) -and ($null -eq (Find-Uia 'settings-open'))) 'library-open / settings-open hidden'
  Check 'setup_no_empty_rescan_peer' ($null -eq (Find-Uia 'library-empty-rescan')) 'library-empty-rescan hidden'
  Check 'setup_welcome_has_no_back' ($null -eq (Find-Uia 'setup-back')) 'no Back on the first step'
  Check 'setup_welcome_has_skip' ($null -ne (Find-Uia 'setup-skip')) 'setup-skip shown'
  Shot 'welcome'

  # 2a (M81): look & layout. Defaults shown; pick Sunset and Carousel.
  Check 'setup_next_welcome' (Invoke-Id 'setup-next') 'InvokePattern'
  [void](Wait-State 'setup_look' '^step=look .* theme=homedeck layout=standard ')
  Check 'setup_look_peers' (($null -ne (Wait-Uia 'setup-theme-next' 10)) -and ($null -ne (Find-Uia 'setup-layout-next'))) 'setup-theme-next / setup-layout-next shown'
  Check 'setup_look_no_rom_peers' ($null -eq (Find-Uia 'setup-rom-yes')) 'setup-rom-yes hidden'
  Check 'setup_theme_next' (Invoke-Id 'setup-theme-next') 'InvokePattern'
  [void](Wait-State 'setup_theme_sunset' ' theme=sunset layout=standard ')
  Check 'setup_layout_next' (Invoke-Id 'setup-layout-next') 'InvokePattern'
  [void](Wait-State 'setup_layout_carousel' ' theme=sunset layout=carousel ')
  Shot 'look'
  $j = LibJson
  Check 'setup_look_not_saved_yet' (($null -eq $j) -or ($j.layoutSelection -ne 'carousel')) ("layoutSelection='{0}'" -f $(if ($j) { $j.layoutSelection } else { '' }))
  Focus-HomeDeck
  Key '{ESC}'
  [void](Wait-State 'setup_look_b_goes_back' '^step=welcome .* theme=sunset layout=carousel ')
  Check 'setup_next_to_look_again' (Invoke-Id 'setup-next') 'InvokePattern'
  [void](Wait-State 'setup_look_kept' '^step=look .* theme=sunset layout=carousel ')

  # 2b: stores (B back once), toggle.
  Check 'setup_next_look' (Invoke-Id 'setup-next') 'InvokePattern'
  [void](Wait-State 'setup_stores' '^step=stores ')
  Check 'setup_look_saved' (WaitFor { $j = LibJson; ($null -ne $j) -and ($j.layoutSelection -eq 'carousel') -and ($j.appearance.preset -eq 'sunset') } 10) ("layoutSelection='{0}' preset='{1}'" -f (LibJson).layoutSelection, (LibJson).appearance.preset)
  [void](WaitFor { (StoresCount) -ge 3 } 10)
  $detected = StoresCount
  Check 'setup_fixture_stores_ticked' ($detected -ge 3) ("stores={0} (Epic, Steam, Start Menu expected)" -f $detected)
  Check 'setup_stores_has_back' ($null -ne (Find-Uia 'setup-back')) 'setup-back shown'
  Focus-HomeDeck
  Key '{ESC}'
  [void](Wait-State 'setup_b_goes_back' '^step=look ')
  Check 'setup_next_again' (Invoke-Id 'setup-next') 'InvokePattern'
  [void](Wait-State 'setup_stores_again' ("^step=stores stores={0} " -f $detected))
  Shot 'stores'
  # Stores opens on Next (Ally gate 8): {UP} reaches the first row.
  Focus-HomeDeck
  Key '{UP}'
  Key '{ENTER}'
  [void](Wait-State 'setup_store_toggled_off' ("stores={0} " -f ($detected - 1)))
  Key '{ENTER}'
  [void](Wait-State 'setup_store_toggled_on' ("stores={0} " -f $detected))

  # 2c (M81): ROM folder. Skipped by default; browse to the fixture Roms.
  Check 'setup_next_stores' (Invoke-Id 'setup-next') 'InvokePattern'
  [void](Wait-State 'setup_rom' ("^step=rom stores={0} .* roms=0 rom=none$" -f $detected))
  Check 'setup_rom_peers' (($null -ne (Wait-Uia 'setup-rom-yes' 10)) -and ($null -ne (Find-Uia 'setup-rom-no'))) 'setup-rom-yes / setup-rom-no shown'
  Shot 'rom'
  # M81 Ally fix: the Windows folder dialog owns the keyboard. Open it with
  # {UP}{DOWN}{DOWN}{ENTER} (No → Yes → dialog row); it must appear and
  # answer, Esc must close it, and setup must stay on the ROM step (Esc
  # did not leak to setup as Back).
  Focus-HomeDeck
  Key '{UP}'
  Key '{DOWN}'
  Key '{DOWN}'
  $dlgSw = [Diagnostics.Stopwatch]::StartNew()
  Key '{ENTER}'
  $dlg = [IntPtr]::Zero
  $dlgOk = WaitFor { $script:dlgFound = [HdSetup]::FindDialog([uint32]$proc.Id); $script:dlgFound -ne [IntPtr]::Zero } 15
  $dlg = $script:dlgFound
  Check 'setup_rom_dialog_opens' $dlgOk ("dialog after {0:N0}ms" -f $dlgSw.ElapsedMilliseconds)
  if ($dlgOk) {
    Start-Sleep -Milliseconds 800
    Shot 'rom_dialog'
    $r = [IntPtr]::Zero
    $dlgAnswers = ([HdSetup]::SendMessageTimeout($dlg, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -ne [IntPtr]::Zero)
    Check 'setup_rom_dialog_responsive' $dlgAnswers 'WM_NULL to the dialog answered'
    [void][HdSetup]::SetForegroundWindow($dlg)
    Start-Sleep -Milliseconds 300
    $shell.SendKeys('{ESC}')
    $closed = WaitFor { [HdSetup]::FindDialog([uint32]$proc.Id) -eq [IntPtr]::Zero } 10
    Check 'setup_rom_dialog_esc_closes' $closed ("dialog closed by Esc after {0:N0}ms" -f $dlgSw.ElapsedMilliseconds)
    if (-not $closed) {
      Dump-Diag 'rom_dialog_stuck'
      [void][HdSetup]::SetForegroundWindow($dlg)
      $shell.SendKeys('%{F4}')
      [void](WaitFor { [HdSetup]::FindDialog([uint32]$proc.Id) -eq [IntPtr]::Zero } 10)
    }
  }
  Start-Sleep -Milliseconds 600
  [void](Wait-State 'setup_rom_dialog_esc_no_leak' ("^step=rom stores={0} .* roms=0 rom=none$" -f $detected) 5)
  Check 'setup_rom_yes' (Invoke-Id 'setup-rom-yes') 'InvokePattern'
  [void](Wait-Browse 'setup_rom_browser_roots' '^busy=0 items=\d+ path=roots focus=.*homedeck-smoke-first-run$')
  Check 'setup_rom_open_fixture' (Invoke-Id 'setup-rom-open') 'InvokePattern'
  [void](Wait-Browse 'setup_rom_browser_fixture' '^busy=0 items=\d+ path=.*homedeck-smoke-first-run focus=')
  $onRoms = $false
  foreach ($i in 1..8) {
    if ((Browse) -match 'focus=.*\\Roms$') { $onRoms = $true; break }
    [void](Invoke-Id 'setup-rom-down')
    Start-Sleep -Milliseconds 300
    Probe
  }
  Check 'setup_rom_focus_roms' $onRoms ("browse='{0}'" -f (Browse))
  Check 'setup_rom_open_roms' (Invoke-Id 'setup-rom-open') 'InvokePattern'
  [void](Wait-Browse 'setup_rom_browser_roms' '^busy=0 items=2 path=.*\\Roms focus=')
  Shot 'rom_browser'
  Check 'setup_rom_use' (Invoke-Id 'setup-rom-use') 'InvokePattern'
  [void](Wait-State 'setup_rom_chosen' ("^step=rom stores={0} .* roms={1} rom=.*\\Roms$" -f ($detected + 1), $roms))
  Check 'setup_rom_browser_closed' (WaitFor { $null -eq (Find-Uia 'setup-rom-browse') } 10) 'setup-rom-browse hidden'
  Shot 'rom_chosen'

  $sw = [Diagnostics.Stopwatch]::StartNew()
  Check 'setup_next_scan' (Invoke-Id 'setup-next') 'InvokePattern'
  [void](Wait-State 'setup_scan_reaches_pins' '^step=pins ' 90)
  Check 'setup_scan_imported' ((AppCount) -ge $games) ("apps={0} after {1:N0}ms" -f (AppCount), $sw.ElapsedMilliseconds)
  Check 'setup_rom_folder_saved' ([string](LibJson).romRoot -like '*\Roms') ("romRoot='{0}'" -f (LibJson).romRoot)
  Check 'setup_rom_games_imported' ((EmulatedCount) -eq $roms) ("emulated apps={0} expected {1}" -f (EmulatedCount), $roms)
  Check 'setup_scan_no_pins_yet' (@(HomePinIds).Count -eq 0) ("home pins={0}" -f @(HomePinIds).Count)
  Start-Sleep -Seconds 2
  Shot 'pins'
  # Pins opens on Next (Ally gate 8): {UP} reaches the first tile.
  Focus-HomeDeck
  Key '{UP}'
  Key '{ENTER}'
  [void](Wait-State 'setup_pin_one' ' pins=1 ')
  Key '{RIGHT}'
  Key '{ENTER}'
  [void](Wait-State 'setup_pin_two' ' pins=2 ')
  Shot 'pins_picked'

  Check 'setup_next_pins' (Invoke-Id 'setup-next') 'InvokePattern'
  [void](Wait-State 'setup_autostart' '^step=autostart stores=\d+ pins=2 ')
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
  $j = LibJson
  Check 'home_prefs_theme' (($j.appearance.preset -eq 'sunset') -and ($j.layoutSelection -eq 'carousel')) ("preset='{0}' layout='{1}'" -f $j.appearance.preset, $j.layoutSelection)
  Check 'home_prefs_rom_folder' ([string]$j.romRoot -like '*\Roms') ("romRoot='{0}'" -f $j.romRoot)
  Check 'home_rom_games' ((EmulatedCount) -eq $roms) ("emulated apps={0}" -f (EmulatedCount))
  Check 'home_layout_carousel' (WaitFor { (UiaName 'home-layout-state') -match '^layout=carousel ' } 15) ("home-layout-state='{0}'" -f (UiaName 'home-layout-state'))
  if ($pins.Count -ge 1) {
    $first = AppName $pins[0]
    Focus-HomeDeck
    $onPin = (UiaName 'home-layout-state').EndsWith("game=$first")
    foreach ($i in 1..3) {
      if ($onPin) { break }
      Key '{RIGHT}'
      if (WaitFor { (UiaName 'home-layout-state').EndsWith("game=$first") } 3) { $onPin = $true }
    }
    Check 'home_shows_first_pin' $onPin ("home-layout-state='{0}' expected game={1}" -f (UiaName 'home-layout-state'), $first)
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
  [void](Wait-State 'rerun_look_shows_saved' '^step=look .* theme=sunset layout=carousel roms=\d+ rom=.*\\Roms$')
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
  Remove-Item Env:HOMEDECK_ROM_BROWSE_ROOTS -ErrorAction SilentlyContinue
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
