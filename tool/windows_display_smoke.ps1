# CI smoke: M96 Settings "Display" (iiSU Settings -> Appearance: Button
# Hints, Show System Status). HOMEDECK_STORES_FIXTURE_ONLY=1; a Start Menu
# fixture with two .lnk shortcuts to a tiny FocusCounter exe that appends a
# line to a counter file (the launch counter). Populate by Invoking
# `library-empty-rescan`. No step ever sends {ENTER} or presses A on a tile:
# this smoke expects 0 launches.
#   1. Fresh profile: `display-state` = `hints=on status=on`, library.json
#      has no showButtonHints / showSystemStatus key, both row peers hidden.
#      Baseline `display-geometry` (HomeDeck's measured chrome boxes: bell,
#      title pill, profile, pencil, dock search, Back / Select hint pills).
#   2. Settings -> Invoke `settings-button-hints` (Name `Button hints: On`
#      -> `Button hints: Off`) and `settings-system-status` (`System status:
#      On` -> `Off`): `display-state` = `hints=off status=off`, both keys
#      false, Settings still open, trace `display_set hints=off` / `status=off`.
#   3. {ESC} closes Settings. Geometry: the hint boxes are `none`; every
#      other box equals the baseline (+-1 logical px); the title pill holds
#      the focused title, so the peer reports only its top and height.
#   4. Restart -> `hints=off status=off` (saved), same geometry gates.
#   5. Settings -> Invoke both back on, keys absent, trace; {ESC}; restart
#      -> `hints=on status=on`, the hint boxes back at their baseline, the
#      rest unchanged.
# Every process: 0 fixture launches, 0 native launch_dispatch, 0 hung
# WM_NULL probes.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$PopulateTimeoutSec = 90
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdDisplay {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$shots = Join-Path $PWD 'smoke-display'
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
function AppCount() {
  $j = LibJson
  if ($null -eq $j) { return 0 }
  return @($j.apps).Count
}
function Saved([string]$key) {
  $j = LibJson
  if ($null -eq $j) { return '<no file>' }
  $prop = $j.PSObject.Properties[$key]
  if ($null -eq $prop) { return '<absent>' }
  return [string]$prop.Value
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdDisplay]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdDisplay]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdDisplay]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "display_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
function State() { return UiaName 'display-state' }

$fixRoot = Join-Path $env:TEMP 'homedeck-display'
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
  HOMEDECK_STORES_FIXTURE_ONLY = '1'
}
$bin = Join-Path $fixRoot 'bin'
$counter = Join-Path $bin 'launches.txt'
function Launches() {
  if (-not (Test-Path $counter)) { return 0 }
  return @(Get-Content $counter).Count
}
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
function Start-HomeDeck() {
  foreach ($k in $roots.Keys) { Set-Item -Path "Env:$k" -Value $roots[$k] }
  $script:hwnd = [IntPtr]::Zero
  $script:proc = Start-Process $Exe -PassThru
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  $deadline = (Get-Date).AddSeconds(60)
  while ((Get-Date) -lt $deadline -and $script:hwnd -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 250
    $script:proc.Refresh()
    $script:hwnd = $script:proc.MainWindowHandle
  }
  if ($script:hwnd -eq [IntPtr]::Zero) { throw 'HomeDeck window never appeared' }
}
function Stop-HomeDeck() {
  if ($script:proc) {
    Save-HdTraceBeforeStop -Path $trace -Window $script:hwnd
    Stop-Process -Id $script:proc.Id -Force -ErrorAction SilentlyContinue
    try { $script:proc.WaitForExit(10000) | Out-Null } catch {}
    $script:proc = $null
    $script:hwnd = [IntPtr]::Zero
    Start-Sleep -Milliseconds 800
  }
}
# 0 runner ShellExecute dispatches in the live process (native ledger).
function NoDispatch([string]$tag) {
  try {
    $status = Read-HdNativeTraceStatus $hwnd
    Check "${tag}_no_dispatch" ($status.Dispatches -eq 0) $status.Wire
  } catch {
    Check "${tag}_no_dispatch" $false "native-trace-state: $_"
  }
}
function TraceHas([string]$text) {
  try {
    return @((Get-HdCompleteTrace -Path $trace -Window $hwnd) | Select-String -SimpleMatch $text).Count -gt 0
  } catch { Log "  trace read failed: $_"; return $false }
}
function Open-Settings([string]$tag) {
  $ok = (Invoke-Id 'settings-open' 15) -and ($null -ne (Wait-Uia 'settings-button-hints' 10)) -and ($null -ne (Wait-Uia 'settings-system-status' 10))
  Check "${tag}_settings_open" $ok ("hints='{0}' status='{1}'" -f (UiaName 'settings-button-hints'), (UiaName 'settings-system-status'))
  return $ok
}
function Close-Settings([string]$tag) {
  Focus-HomeDeck
  Key '{ESC}'
  # Read UIA after every Escape.
  $closed = WaitFor { $null -eq (Find-Uia 'settings-button-hints') -and $null -eq (Find-Uia 'settings-system-status') -and $null -ne (Find-Uia 'settings-open') } 10
  Check "${tag}_esc_closed" $closed ("settings-open={0} display-state='{1}'" -f ($null -ne (Find-Uia 'settings-open')), (State))
}


# `display-geometry` (x 244): the chrome rectangles HomeDeck measured
# (logical px) as `name=L,T,W,H|none`. Flutter's own semantics rectangles
# are not exposed through UIA on the hosted runner, so the geometry gate
# reads HomeDeck's numbers.
$script:geoNames = @('bell', 'title', 'profile', 'pencil', 'search', 'back', 'select')
function Geo() {
  $map = @{}
  foreach ($part in ((UiaName 'display-geometry') -split ' ')) {
    $kv = $part -split '=', 2
    if ($kv.Count -eq 2) { $map[$kv[0]] = $kv[1] }
  }
  return $map
}
function SameBox([string]$a, [string]$b) {
  if ([string]::IsNullOrEmpty($a) -or [string]::IsNullOrEmpty($b)) { return $false }
  if ($a -eq 'none' -or $b -eq 'none') { return $a -eq $b }
  $x = $a -split ','; $y = $b -split ','
  if ($x.Count -ne 4 -or $y.Count -ne 4) { return $false }
  for ($i = 0; $i -lt 4; $i++) { if ([math]::Abs([int]$x[$i] - [int]$y[$i]) -gt 1) { return $false } }
  return $true
}
function SameTopHeight([string]$a, [string]$b) {
  if ([string]::IsNullOrEmpty($a) -or [string]::IsNullOrEmpty($b) -or $a -eq 'none' -or $b -eq 'none') { return $a -eq $b }
  # `title=T,H` (top, height).
  $x = $a -split ','; $y = $b -split ','
  if ($x.Count -ne 2 -or $y.Count -ne 2) { return $false }
  return ([math]::Abs([int]$x[0] - [int]$y[0]) -le 1) -and ([math]::Abs([int]$x[1] - [int]$y[1]) -le 1)
}
$script:base = @{}
function Baseline() {
  $ok = WaitFor { $g = Geo; $g['bell'] -and $g['bell'] -ne 'none' -and $g['back'] -and $g['back'] -ne 'none' -and $g['select'] -ne 'none' } 15
  $script:base = Geo
  Check 'baseline_geometry' $ok ("display-geometry='{0}'" -f (UiaName 'display-geometry'))
}
# Every element but the hints keeps its baseline box; the hints are gone
# while hidden and back at their baseline boxes when shown.
function Geometry([string]$tag, [bool]$hints) {
  Focus-HomeDeck
  $match = {
    $g = Geo
    foreach ($n in $script:geoNames) {
      if ($n -eq 'back' -or $n -eq 'select') {
        if ($hints) { if (-not (SameBox $g[$n] $script:base[$n])) { return $false } }
        elseif ($g[$n] -ne 'none') { return $false }
      } elseif ($n -eq 'title') {
        # The pill holds the focused title (a restart can focus another
        # game): its text, so its width and centred left, change by design.
        # Its top and height must not.
        if (-not (SameTopHeight $g[$n] $script:base[$n])) { return $false }
      } elseif (-not (SameBox $g[$n] $script:base[$n])) { return $false }
    }
    return $true
  }
  $ok = WaitFor $match 10
  $label = if ($hints) { 'unmoved_hints_back' } else { 'unmoved_hints_gone' }
  Check "${tag}_$label" $ok ("display-geometry='{0}' baseline='{1}'" -f (UiaName 'display-geometry'), (($script:geoNames | ForEach-Object { "$_=$($script:base[$_])" }) -join ' '))
}
function Toggle([string]$tag, [string]$id, [string]$from, [string]$to, [string]$key, [string]$saved, [string]$traceText) {
  Check "${tag}_row_$from" ((UiaName $id) -eq $from) ("name='{0}'" -f (UiaName $id))
  Check "${tag}_invoked" (Invoke-Id $id 5) 'InvokePattern'
  Check "${tag}_row_to" (WaitFor { (UiaName $id) -eq $to } 10) ("name='{0}' expected '{1}'" -f (UiaName $id), $to)
  Check "${tag}_saved" (WaitFor { (Saved $key) -eq $saved } 10) ("{0}={1} expected {2}" -f $key, (Saved $key), $saved)
  Check "${tag}_trace" (TraceHas $traceText) $traceText
}

try {
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -ne 'HOMEDECK_STORES_FIXTURE_ONLY') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  New-Item -ItemType Directory -Force -Path $bin | Out-Null
  $gameExe = Join-Path $bin 'FocusCounter.exe'
  $src = 'public static class DisplayFixtureGame { public static void Main() { ' +
    'System.IO.File.AppendAllText(System.IO.Path.Combine(System.AppDomain.CurrentDomain.BaseDirectory, "launches.txt"), "launch\r\n"); ' +
    'System.Threading.Thread.Sleep(300); } }'
  Add-Type -TypeDefinition $src -OutputAssembly $gameExe -OutputType WindowsApplication
  $bravoExe = Join-Path $bin 'FocusCounterB.exe'
  Copy-Item $gameExe $bravoExe
  foreach ($pair in @(@('Display Alpha', $gameExe), @('Display Bravo', $bravoExe))) {
    $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT ("{0}.lnk" -f $pair[0])))
    $lnk.TargetPath = $pair[1]
    $lnk.WorkingDirectory = $bin
    $lnk.Save()
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force $trace -ErrorAction SilentlyContinue

  # 1. Fresh profile: both shown, no keys, baseline geometry.
  Start-HomeDeck
  Check 'fresh_state_on' (WaitFor { (State) -eq 'hints=on status=on' } 30) ("display-state='{0}'" -f (State))
  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Check 'populated' ((Invoke-Id 'library-empty-rescan' 15) -and (WaitFor { (AppCount) -ge 2 } $PopulateTimeoutSec)) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
  Check 'fresh_no_keys' ((Saved 'showButtonHints') -eq '<absent>' -and (Saved 'showSystemStatus') -eq '<absent>') ("showButtonHints={0} showSystemStatus={1}" -f (Saved 'showButtonHints'), (Saved 'showSystemStatus'))
  Check 'fresh_rows_hidden' ($null -eq (Find-Uia 'settings-button-hints') -and $null -eq (Find-Uia 'settings-system-status')) 'row peers hidden while Settings is closed'
  Focus-HomeDeck
  Start-Sleep -Milliseconds 1500
  Baseline
  Shot 'baseline'

  # 2. Settings -> both off.
  if (Open-Settings 'set_off') {
    Toggle 'hints_off' 'settings-button-hints' 'Button hints: On' 'Button hints: Off' 'showButtonHints' 'False' 'display_set hints=off'
    Toggle 'status_off' 'settings-system-status' 'System status: On' 'System status: Off' 'showSystemStatus' 'False' 'display_set status=off'
    Check 'set_off_state' (WaitFor { (State) -eq 'hints=off status=off' } 10) ("display-state='{0}'" -f (State))
    Check 'set_off_settings_still_open' ($null -ne (Find-Uia 'settings-button-hints')) 'settings-button-hints shown'
    Shot 'settings_off'
    # 3. Esc closes Settings; geometry.
    Close-Settings 'set_off'
  }
  Start-Sleep -Milliseconds 800
  Geometry 'run1_off' $false
  Shot 'home_off'
  Check 'run1_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run1'
  Stop-HomeDeck

  # 4. Restart keeps both hidden.
  Start-HomeDeck
  Check 'restart_state_off' (WaitFor { (State) -eq 'hints=off status=off' } 30) ("display-state='{0}'" -f (State))
  # The baseline was read on the Library tab (where step 1 left it).
  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Focus-HomeDeck
  Start-Sleep -Milliseconds 1500
  Geometry 'run2_off' $false
  Shot 'restart_off'
  Check 'run2_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run2'

  # 5. Back on.
  if (Open-Settings 'set_on') {
    Toggle 'hints_on' 'settings-button-hints' 'Button hints: Off' 'Button hints: On' 'showButtonHints' '<absent>' 'display_set hints=on'
    Toggle 'status_on' 'settings-system-status' 'System status: Off' 'System status: On' 'showSystemStatus' '<absent>' 'display_set status=on'
    Check 'set_on_state' (WaitFor { (State) -eq 'hints=on status=on' } 10) ("display-state='{0}'" -f (State))
    Close-Settings 'set_on'
  }
  Stop-HomeDeck

  Start-HomeDeck
  Check 'final_state_on' (WaitFor { (State) -eq 'hints=on status=on' } 30) ("display-state='{0}'" -f (State))
  # The baseline was read on the Library tab (where step 1 left it).
  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Focus-HomeDeck
  Start-Sleep -Milliseconds 1500
  Geometry 'run3_on' $true
  Shot 'final_on'
  Check 'run3_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run3'

  Check 'no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  Stop-HomeDeck
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  Get-Process FocusCounter, FocusCounterB -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Write-Host ("DISPLAY_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Write-Host 'DISPLAY_SMOKE PASS'
