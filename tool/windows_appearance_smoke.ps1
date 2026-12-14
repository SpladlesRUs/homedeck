# CI smoke for M71 "Appearance panels take effect".
# Drives the release build through UIA (same as the Ally harness):
#   1. Fresh profile + a HOMEDECK_STEAM_ROOT fixture of $Games games with
#      cover + hero art (HOMEDECK_STORES_FIXTURE_ONLY=1, so no real store
#      games); bare `s` imports them. `appearance-state` reads the
#      defaults (accent=#7AE7FF blur=10 bgopacity=25 ...).
#   2. In a Library folder (ring set to Solid so it does not animate):
#      Invoke appearance-accent-next, then -blur-next with Settings open
#      (the overlay blur covers the screen), then -bgopacity-next: each
#      changes the Name and the screen (sampled pixel diff vs the previous
#      screenshot).
#   3. library.json carries the new values; relaunch: `appearance-state`
#      reads the same values.
#   4. Dynamic borders on, blur on: Library folder, D-pad through every page
#      and back with WM_NULL probes after every key: zero hung probes; the
#      ring picks up an art colour.
#   5. appearance-reset restores the defaults (Name + library.json).
#   Focus-move latency (key → game-art-state Name) is sampled with blur 16,
#   blur 16 + dynamic borders, and defaults; the appearance settings must not
#   make it much slower than defaults.
# Screenshots land in smoke-appearance\ (uploaded by CI).
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$Games = 56
)
$ErrorActionPreference = 'Stop'
Add-Type -ReferencedAssemblies System.Drawing @"
using System;
using System.Drawing;
using System.Runtime.InteropServices;
public static class HdLook {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  // Samples every `step` px; counts samples whose RGB moved more than 24.
  public static int Diff(string a, string b, int step) {
    using (var x = new Bitmap(a)) using (var y = new Bitmap(b)) {
      int w = Math.Min(x.Width, y.Width), h = Math.Min(x.Height, y.Height), n = 0;
      for (int j = 0; j < h; j += step) for (int i = 0; i < w; i += step) {
        Color p = x.GetPixel(i, j), q = y.GetPixel(i, j);
        if (Math.Abs(p.R - q.R) + Math.Abs(p.G - q.G) + Math.Abs(p.B - q.B) > 24) n++;
      }
      return n;
    }
  }
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$shots = Join-Path $PWD 'smoke-appearance'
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
# Finished bare-key imports (lib/core/scan_trace.dart). library.json has the
# apps before the import returns, and its completion focuses the first game
# (opening that folder if the Library is up), so navigate after this moves.
function ScanEnds([string]$label) {
  $t = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
  if (-not (Test-Path $t)) { return 0 }
  return @(Select-String -Path $t -SimpleMatch "scan_end $label ").Count
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdLook]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdLook]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdLook]::GetForegroundWindow() -eq $hwnd) { return }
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
# Peers are direct children of the main window: a Children search does not
# walk (and load) the whole Flutter accessibility tree on the UI thread.
function PeerName([string]$automationId) {
  try {
    $root = [Windows.Automation.AutomationElement]::FromHandle($hwnd)
    $cond = New-Object Windows.Automation.PropertyCondition(
      [Windows.Automation.AutomationElement]::AutomationIdProperty, $automationId)
    $el = $root.FindFirst([Windows.Automation.TreeScope]::Children, $cond)
    if ($null -eq $el) { return '' }
    return [string]$el.Current.Name
  } catch { return '' }
}
function State() { return PeerName 'appearance-state' }
# Everything but the ring, which follows whatever is focused.
function Look([string]$status) { return ($status -replace ' ring=\S+$', '') }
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
  $path = Join-Path $shots "appearance_$label.png"
  try {
    $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
    [Drawing.Graphics]::FromImage($bmp).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
    $bmp.Save($path)
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
  return $path
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 250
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
function Save-Jpeg([string]$path, [int]$w, [int]$h, [Drawing.Color]$color, [string]$text) {
  New-Item -ItemType Directory -Force -Path (Split-Path $path) | Out-Null
  $bmp = New-Object Drawing.Bitmap $w, $h
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.Clear($color)
  $font = New-Object Drawing.Font 'Arial', ([Math]::Max(24, [int]($h / 10)))
  $g.DrawString($text, $font, [Drawing.Brushes]::White, 20, 20)
  $g.Dispose()
  $bmp.Save($path, [Drawing.Imaging.ImageFormat]::Jpeg)
  $bmp.Dispose()
}
function Write-Manifest([string]$steamapps, [string]$appId, [string]$name) {
  [IO.File]::WriteAllText((Join-Path $steamapps "appmanifest_$appId.acf"),
    ("`"AppState`"`n{{`n`t`"appid`"`t`t`"{0}`"`n`t`"name`"`t`t`"{1}`"`n`t`"StateFlags`"`t`t`"4`"`n}}`n" -f $appId, $name))
}
# Invokes $id, waits for appearance-state to contain $expected, then checks
# the screen moved versus $before. Returns the new screenshot.
function Change([string]$label, [string]$id, [string]$expected, [string]$before, [int]$minDiff = 150) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  Check "${label}_invoked" (Invoke-Id $id) "InvokePattern $id"
  $ok = WaitFor { (State).Contains($expected) } 10
  Check "${label}_state" $ok ("after {0:N0}ms name='{1}' expected~'{2}'" -f $sw.ElapsedMilliseconds, (State), $expected)
  Start-Sleep -Milliseconds 1200
  $after = Shot $label
  $diff = [HdLook]::Diff($before, $after, 2)
  Check "${label}_screen_changed" ($diff -ge $minDiff) ("{0} sampled pixels differ (need {1})" -f $diff, $minDiff)
  return $after
}
# Opens the first Library folder and waits for a focused game.
function Open-Folder([string]$label) {
  Check "${label}_library_open" (Invoke-Id 'library-open') 'InvokePattern'
  [void](Wait-Uia 'library-folder-open' 15)
  Check "${label}_folder_open" (Invoke-Id 'library-folder-open') 'InvokePattern'
  Check "${label}_game_focused" (WaitFor { (PeerName 'game-art-state').Contains('game=Look Game') } 15) ("name='{0}'" -f (PeerName 'game-art-state'))
  Focus-HomeDeck
}
# D-pad $keys; per key, ms until game-art-state names another game.
function Walk([string]$label, [string[]]$keys) {
  $ms = New-Object System.Collections.Generic.List[double]
  foreach ($k in $keys) {
    $before = PeerName 'game-art-state'
    $t = [Diagnostics.Stopwatch]::StartNew()
    $shell.SendKeys($k)
    while ($t.ElapsedMilliseconds -lt 3000 -and (PeerName 'game-art-state') -eq $before) {
      Start-Sleep -Milliseconds 30
    }
    $ms.Add($t.Elapsed.TotalMilliseconds)
    Probe
    Start-Sleep -Milliseconds 150
  }
  $sorted = @($ms | Sort-Object)
  $r = [pscustomobject]@{ P50 = $sorted[[int]($sorted.Count / 2)]; Max = $sorted[-1]; Count = $sorted.Count }
  Log ("  latency {0}: p50={1:N0}ms max={2:N0}ms over {3} moves" -f $label, $r.P50, $r.Max, $r.Count)
  return $r
}
$sample = @('{DOWN}', '{DOWN}', '{DOWN}', '{RIGHT}', '{RIGHT}', '{DOWN}', '{UP}', '{LEFT}', '{LEFT}', '{UP}', '{UP}', '{UP}')

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-appearance'
try {
  # 1: fixture + fresh profile.
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
  $steam = Join-Path $fixtureRoot 'Steam'
  $steamapps = Join-Path $steam 'steamapps'
  $cache = Join-Path $steam 'appcache\librarycache'
  New-Item -ItemType Directory -Force -Path $steamapps, $cache | Out-Null
  foreach ($n in 1..$Games) {
    $id = 9200000 + $n
    $nn = '{0:D2}' -f $n
    Write-Manifest $steamapps "$id" "Look Game $nn"
    $hue = [Drawing.Color]::FromArgb((37 * $n) % 200 + 40, (71 * $n) % 200 + 40, (113 * $n) % 200 + 40)
    Save-Jpeg (Join-Path $cache "${id}_library_600x900.jpg") 600 900 $hue "COVER $nn"
    Save-Jpeg (Join-Path $cache "${id}_library_hero.jpg") 1920 620 $hue "HERO $nn"
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  $env:HOMEDECK_STEAM_ROOT = $steam
  # Only the fixture: no real Steam / Start Menu / other stores on the box.
  $env:HOMEDECK_STORES_FIXTURE_ONLY = '1'
  Start-HomeDeck

  [void](Wait-Uia 'library-open' 30)
  $defaults = State
  Check 'look_default_state' ($defaults -match '^accent=#7AE7FF font=system blur=10 gradient=sweep bgopacity=25 borders=off icons=on preset=homedeck ') ("name='{0}'" -f $defaults)
  Focus-HomeDeck
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ends0 = ScanEnds 'steam'
  $shell.SendKeys('s')
  Check 'look_scan_s' (WaitFor { (AppCount) -ge $Games -and (ScanEnds 'steam') -gt $ends0 } 90) ("apps={0} after {1:N0}ms" -f (AppCount), $sw.ElapsedMilliseconds)
  Start-Sleep -Seconds 2

  # 2: in a folder with a static (Solid) ring: accent, blur, bg opacity.
  Open-Folder 'look_pre'
  [void](Invoke-Id 'appearance-gradient-next')
  [void](WaitFor { (State).Contains('gradient=gradient ') } 10)
  [void](Invoke-Id 'appearance-gradient-next')
  Check 'look_gradient_solid' (WaitFor { (State).Contains('gradient=solid ') } 10) ("name='{0}'" -f (State))
  Start-Sleep -Seconds 2
  $shot = Shot '0_default'
  $shot = Change 'look_accent' 'appearance-accent-next' 'accent=#FF9E5E ' $shot
  Check 'look_settings_open' (Invoke-Id 'settings-open') 'InvokePattern'
  Start-Sleep -Milliseconds 1500
  $shot = Shot '1_settings_blur10'
  $shot = Change 'look_blur' 'appearance-blur-next' 'blur=16 ' $shot
  Focus-HomeDeck
  Key '{ESC}'
  Check 'look_settings_closed' (WaitFor { $null -eq (Find-Uia 'settings-run-setup') } 10) 'Settings closed'
  Start-Sleep -Milliseconds 1500
  $shot = Shot '2_blur16'
  $shot = Change 'look_bgopacity' 'appearance-bgopacity-next' 'bgopacity=50 ' $shot
  $changed = State
  Check 'look_changed_state' ($changed -match 'accent=#FF9E5E .*blur=16 gradient=solid bgopacity=50 .*preset=sunset') ("name='{0}'" -f $changed)

  # 3: persisted; relaunch reads the same look.
  $saved = WaitFor {
    $j = LibJson
    $null -ne $j -and $j.appearance.preset -eq 'sunset' -and $j.appearance.blurStrength -eq 16 -and $j.backgroundOpacity -eq 50
  } 10
  Check 'look_saved_json' $saved 'library.json appearance.preset=sunset blurStrength=16 backgroundOpacity=50'
  Stop-Process -Id $proc.Id -Force
  Start-Sleep -Seconds 1
  Start-HomeDeck
  [void](Wait-Uia 'appearance-state' 30)
  $relaunched = WaitFor { (Look (State)) -eq (Look $changed) } 15
  Check 'look_persisted_relaunch' $relaunched ("name='{0}' expected~'{1}'" -f (State), (Look $changed))
  Start-Sleep -Seconds 1
  [void](Shot '1_relaunched')

  # 4: blur 16, then + dynamic borders; scroll the whole library.
  Open-Folder 'look_post'
  $blurOnly = Walk 'blur16' $sample
  Check 'look_borders_invoked' (Invoke-Id 'appearance-borders-toggle') 'InvokePattern'
  Check 'look_borders_on' (WaitFor { (State).Contains('borders=on') } 10) ("name='{0}'" -f (State))
  Focus-HomeDeck
  $ringed = WaitFor { (State) -match 'ring=#[0-9A-F]{6}$' } 10
  Check 'look_dynamic_ring' $ringed ("name='{0}'" -f (State))
  Start-Sleep -Milliseconds 600
  [void](Shot '3_borders_folder')
  $withBorders = Walk 'blur16+borders' $sample

  $hungBefore = $script:hung
  $probesBefore = $script:probes
  $rows = [Math]::Ceiling($Games / 3)
  $keys = @()
  foreach ($i in 1..($rows - 1)) { $keys += '{DOWN}' }
  foreach ($i in 1..($rows - 1)) { $keys += '{UP}' }
  $full = Walk 'full-library blur16+borders' $keys
  Check 'look_no_hung_probes_scrolling' ($script:hung -eq $hungBefore) ("hung={0} of {1} probes with blur + dynamic borders on, max move {2:N0}ms" -f ($script:hung - $hungBefore), ($script:probes - $probesBefore), $full.Max)
  [void](Shot '4_after_scroll')

  # 5: reset to defaults.
  Check 'look_reset_invoked' (Invoke-Id 'appearance-reset') 'InvokePattern'
  $reset = WaitFor { (Look (State)) -eq (Look $defaults) } 10
  Check 'look_reset_state' $reset ("name='{0}' expected~'{1}'" -f (State), (Look $defaults))
  Check 'look_reset_json' (WaitFor { $j = LibJson; $null -ne $j -and $j.appearance.preset -eq 'homedeck' -and $j.backgroundOpacity -eq 25 -and -not $j.dynamicBorders } 10) 'library.json back to defaults'
  [void](Shot '5_reset')
  Focus-HomeDeck
  $defaultsWalk = Walk 'defaults' $sample
  $budget = $defaultsWalk.P50 * 1.5 + 150
  Check 'look_latency_blur' ($blurOnly.P50 -le $budget) ("p50 blur16={0:N0}ms vs defaults={1:N0}ms (budget {2:N0}ms)" -f $blurOnly.P50, $defaultsWalk.P50, $budget)
  Check 'look_latency_borders' ($withBorders.P50 -le $budget) ("p50 blur16+borders={0:N0}ms vs defaults={1:N0}ms (budget {2:N0}ms)" -f $withBorders.P50, $defaultsWalk.P50, $budget)
  Check 'look_latency_max' ($full.Max -lt 2000) ("max move over the full walk {0:N0}ms" -f $full.Max)

  Check 'look_no_hung_probes_total' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  Remove-Item Env:HOMEDECK_STEAM_ROOT -ErrorAction SilentlyContinue
  Remove-Item Env:HOMEDECK_STORES_FIXTURE_ONLY -ErrorAction SilentlyContinue
  if ($proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("APPEARANCE_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'APPEARANCE_SMOKE PASS'
exit 0
