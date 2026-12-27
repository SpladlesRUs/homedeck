# CI smoke: M95 Settings "Motion" (iiSU Settings -> Appearance -> Motion:
# page transition, animate heroes, asset settle delay).
# HOMEDECK_STORES_FIXTURE_ONLY=1 with a 14-game Epic manifest fixture
# (Library only, no Home pins), populated by Invoking
# `library-empty-rescan`. No step ever sends {ENTER} or presses A on a
# tile, and every process must record 0 native launch_dispatch.
#   1. Fresh profile: `motion-state` = `transition=off heroes=on
#      settle=standard played=0 last=none`; library.json has no
#      pageTransition / animateHeroes / artSettle keys; the row peers are
#      hidden while Settings is closed.
#   2. Settings: `settings-page-transition` `Page transition: Off`;
#      Invoke x2 -> `Slide` -> `Pop`; `settings-animate-heroes` Invoke ->
#      `Animate heroes: Off`; `settings-art-settle` Invoke -> `Art settle:
#      Calm`. library.json pageTransition=pop, animateHeroes=false,
#      artSettle=calm; Settings still open; traces `motion_set ...`.
#   3. {ESC} closes Settings (row peers gone, settings-open back).
#   4. Restart: the three values are kept (motion-state), played=0.
#   5. Library -> `library-folder-open` -> `library-folder-next-page`: page 2
#      and `motion-state` played=1 last=library-folder page=2/2 style=pop
#      (trace `page_motion_played`); `library-folder-prev-page` -> played=2
#      page=1/2. Opening the folder plays nothing.
#   6. Settings: back to Off / On / Standard; the keys are gone; {ESC};
#      restart -> defaults.
# Every process: 0 native launch_dispatch, 0 hung WM_NULL probes.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$PopulateTimeoutSec = 90,
  [int]$Games = 14
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdMotion {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$shots = Join-Path $PWD 'smoke-motion'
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
  if ([HdMotion]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdMotion]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdMotion]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "motion_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
function State() { return UiaName 'motion-state' }

$fixRoot = Join-Path $env:TEMP 'homedeck-motion'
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
function Rows() {
  return ('{0} | {1} | {2}' -f (UiaName 'settings-page-transition'), (UiaName 'settings-animate-heroes'), (UiaName 'settings-art-settle'))
}
function Open-Settings([string]$tag) {
  $ok = (Invoke-Id 'settings-open' 15) -and ($null -ne (Wait-Uia 'settings-page-transition' 10))
  Check "${tag}_settings_open" $ok ("rows='{0}'" -f (Rows))
  return $ok
}
function Close-Settings([string]$tag) {
  Focus-HomeDeck
  Key '{ESC}'
  # Read UIA after every Escape.
  $closed = WaitFor { $null -eq (Find-Uia 'settings-page-transition') -and $null -eq (Find-Uia 'settings-art-settle') -and $null -ne (Find-Uia 'settings-open') } 10
  Check "${tag}_esc_closed" $closed ("settings-open={0} motion-state='{1}'" -f ($null -ne (Find-Uia 'settings-open')), (State))
}
function Row-To([string]$tag, [string]$id, [string]$name) {
  $ok = (Invoke-Id $id 5) -and (WaitFor { (UiaName $id) -eq $name } 10)
  Check "${tag}" $ok ("{0} name='{1}' expected '{2}'" -f $id, (UiaName $id), $name)
}
function FolderPage() { return UiaName 'library-folder-page' }

try {
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -ne 'HOMEDECK_STORES_FIXTURE_ONLY') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  $manifests = Join-Path $roots.HOMEDECK_EPIC_ROOT 'Manifests'
  New-Item -ItemType Directory -Force -Path $manifests | Out-Null
  foreach ($n in 1..$Games) {
    $nn = '{0:D2}' -f $n
    [IO.File]::WriteAllText((Join-Path $manifests "motion$nn.item"),
      ('{{"AppName":"MotionGame{0}","DisplayName":"Motion Game {0}","CatalogNamespace":"mns{0}","CatalogItemId":"mitem{0}"}}' -f $nn))
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force $trace -ErrorAction SilentlyContinue
  $fresh = 'transition=off heroes=on settle=standard played=0 last=none'

  # 1. Fresh profile: defaults, no keys, rows hidden.
  Start-HomeDeck
  Check 'fresh_state' (WaitFor { (State) -eq $fresh } 30) ("motion-state='{0}'" -f (State))
  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Check 'populated' ((Invoke-Id 'library-empty-rescan' 15) -and (WaitFor { (AppCount) -ge $Games } $PopulateTimeoutSec)) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
  foreach ($key in 'pageTransition', 'animateHeroes', 'artSettle') {
    Check "fresh_no_$key" ((Saved $key) -eq '<absent>') ("{0}={1}" -f $key, (Saved $key))
  }
  Check 'fresh_rows_hidden' ($null -eq (Find-Uia 'settings-page-transition') -and $null -eq (Find-Uia 'settings-animate-heroes') -and $null -eq (Find-Uia 'settings-art-settle')) 'Motion row peers hidden while Settings is closed'

  # 2. Settings -> Pop, heroes off, Calm.
  if (Open-Settings 'set') {
    Check 'set_rows_before' ((Rows) -eq 'Page transition: Off | Animate heroes: On | Art settle: Standard') ("rows='{0}'" -f (Rows))
    Row-To 'set_transition_slide' 'settings-page-transition' 'Page transition: Slide'
    Row-To 'set_transition_pop' 'settings-page-transition' 'Page transition: Pop'
    Row-To 'set_heroes_off' 'settings-animate-heroes' 'Animate heroes: Off'
    Row-To 'set_settle_calm' 'settings-art-settle' 'Art settle: Calm'
    Check 'set_state' (WaitFor { (State) -eq 'transition=pop heroes=off settle=calm played=0 last=none' } 10) ("motion-state='{0}'" -f (State))
    Check 'set_saved' (WaitFor { (Saved 'pageTransition') -eq 'pop' -and (Saved 'animateHeroes') -eq 'False' -and (Saved 'artSettle') -eq 'calm' } 10) ("pageTransition={0} animateHeroes={1} artSettle={2}" -f (Saved 'pageTransition'), (Saved 'animateHeroes'), (Saved 'artSettle'))
    Check 'set_settings_still_open' ($null -ne (Find-Uia 'settings-page-transition')) 'Motion rows shown'
    Check 'set_trace' ((TraceHas 'motion_set transition=pop') -and (TraceHas 'motion_set heroes=off') -and (TraceHas 'motion_set settle=calm')) 'motion_set transition=pop / heroes=off / settle=calm'
    Shot 'settings_set'
    # 3. Keyboard Esc still closes Settings.
    Close-Settings 'set'
  }

  NoDispatch 'run1'
  Stop-HomeDeck

  # Restart keeps the values.
  Start-HomeDeck
  Check 'restart_state' (WaitFor { (State) -eq 'transition=pop heroes=off settle=calm played=0 last=none' } 30) ("motion-state='{0}'" -f (State))
  # 4. A Library folder page turn plays Pop. In a fresh process Invoking
  # library-open lands on the first folder (after the empty-Library rescan
  # in run 1 focus is not on a folder, so library-folder-open is hidden).
  Check 'library_open' ((Invoke-Id 'library-open' 15) -and ($null -ne (Wait-Uia 'library-folder-open' 15))) ("library-folder-open='{0}'" -f (UiaName 'library-folder-open'))
  Check 'folder_open' ((Invoke-Id 'library-folder-open' 15) -and (WaitFor { (FolderPage) -like '*page 1 of 2*' } 15)) ("library-folder-page='{0}'" -f (FolderPage))
  Check 'folder_not_played_on_open' ((State) -like '*played=0 last=none') ("motion-state='{0}'" -f (State))
  Check 'folder_next' ((Invoke-Id 'library-folder-next-page' 10) -and (WaitFor { (FolderPage) -like '*page 2 of 2*' } 10)) ("library-folder-page='{0}'" -f (FolderPage))
  Check 'folder_next_played' (WaitFor { (State) -eq 'transition=pop heroes=off settle=calm played=1 last=library-folder page=2/2 style=pop' } 10) ("motion-state='{0}'" -f (State))
  Shot 'folder_page2'
  Check 'folder_prev' ((Invoke-Id 'library-folder-prev-page' 10) -and (WaitFor { (FolderPage) -like '*page 1 of 2*' } 10)) ("library-folder-page='{0}'" -f (FolderPage))
  Check 'folder_prev_played' (WaitFor { (State) -eq 'transition=pop heroes=off settle=calm played=2 last=library-folder page=1/2 style=pop' } 10) ("motion-state='{0}'" -f (State))
  Check 'folder_trace' (TraceHas 'page_motion_played library-folder page=2/2 style=pop') 'page_motion_played library-folder page=2/2 style=pop'
  Check 'run2_still_folder' ($null -ne (Find-Uia 'library-folder-page')) 'still inside the folder (nothing launched)'
  Check 'folder_back' ((Invoke-Id 'library-folder-back' 10) -and ($null -ne (Wait-Uia 'library-folder-open' 10))) 'back at the Library root'
  NoDispatch 'run2'

  # 6. Back to the defaults.
  if (Open-Settings 'reset') {
    Check 'reset_rows_before' ((Rows) -eq 'Page transition: Pop | Animate heroes: Off | Art settle: Calm') ("rows='{0}'" -f (Rows))
    Row-To 'reset_transition_off' 'settings-page-transition' 'Page transition: Off'
    Row-To 'reset_heroes_on' 'settings-animate-heroes' 'Animate heroes: On'
    Row-To 'reset_settle_slow' 'settings-art-settle' 'Art settle: Slow'
    Row-To 'reset_settle_standard' 'settings-art-settle' 'Art settle: Standard'
    Check 'reset_saved_absent' (WaitFor { (Saved 'pageTransition') -eq '<absent>' -and (Saved 'animateHeroes') -eq '<absent>' -and (Saved 'artSettle') -eq '<absent>' } 10) ("pageTransition={0} animateHeroes={1} artSettle={2}" -f (Saved 'pageTransition'), (Saved 'animateHeroes'), (Saved 'artSettle'))
    Close-Settings 'reset'
  }
  Stop-HomeDeck

  Start-HomeDeck
  Check 'final_state' (WaitFor { (State) -eq $fresh } 30) ("motion-state='{0}'" -f (State))
  NoDispatch 'run3'

  Check 'no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  Stop-HomeDeck
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Write-Host ("MOTION_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Write-Host 'MOTION_SMOKE PASS'
