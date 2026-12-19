# CI smoke: Settings "Start on" (iiSU "Default launch page").
# HOMEDECK_STORES_FIXTURE_ONLY=1; a Start Menu fixture with two .lnk
# shortcuts to a tiny FocusCounter exe that appends a line to a counter file
# (the launch counter). Populate by Invoking `library-empty-rescan`. No step
# ever sends {ENTER} or presses A on a tile: this smoke expects 0 launches.
#   1. Fresh profile: `start-page-state` starts with `start=home`, and
#      library.json has no startPage key.
#   2. Settings → `settings-start-page` Name `Start on: Home`; Invoke →
#      `Start on: Library`, `start-page-state` start=library, library.json
#      startPage=library, the current tab unchanged, Settings still open.
#   3. {ESC} closes Settings (peer gone, settings-open back). {PGDN} until
#      tab=home: the saved page never switches tabs by itself.
#   4. Restart → `start-page-state` = `start=library tab=library`,
#      `library-open` absent, `library-folder-open` present (focus on the
#      first folder), trace `start_page page=library tab=library`.
#   5. Settings → Invoke again → `Start on: Home`; {ESC}; restart →
#      `start=home tab=home`, no startPage key.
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
public static class HdStartPage {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$shots = Join-Path $PWD 'smoke-start-page'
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
function SavedStartPage() {
  $j = LibJson
  if ($null -eq $j) { return '<no file>' }
  $prop = $j.PSObject.Properties['startPage']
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
  if ([HdStartPage]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdStartPage]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdStartPage]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "start_page_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
function State() { return UiaName 'start-page-state' }

$fixRoot = Join-Path $env:TEMP 'homedeck-start-page'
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
  $ok = (Invoke-Id 'settings-open' 15) -and ($null -ne (Wait-Uia 'settings-start-page' 10))
  Check "${tag}_settings_open" $ok ("settings-start-page name='{0}'" -f (UiaName 'settings-start-page'))
  return $ok
}
function Close-Settings([string]$tag) {
  Focus-HomeDeck
  Key '{ESC}'
  # Read UIA after every Escape.
  $closed = WaitFor { $null -eq (Find-Uia 'settings-start-page') -and $null -ne (Find-Uia 'settings-open') } 10
  Check "${tag}_esc_closed" $closed ("settings-open={0} start-page-state='{1}'" -f ($null -ne (Find-Uia 'settings-open')), (State))
}

try {
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -ne 'HOMEDECK_STORES_FIXTURE_ONLY') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  New-Item -ItemType Directory -Force -Path $bin | Out-Null
  $gameExe = Join-Path $bin 'FocusCounter.exe'
  $src = 'public static class StartPageFixtureGame { public static void Main() { ' +
    'System.IO.File.AppendAllText(System.IO.Path.Combine(System.AppDomain.CurrentDomain.BaseDirectory, "launches.txt"), "launch\r\n"); ' +
    'System.Threading.Thread.Sleep(300); } }'
  Add-Type -TypeDefinition $src -OutputAssembly $gameExe -OutputType WindowsApplication
  $bravoExe = Join-Path $bin 'FocusCounterB.exe'
  Copy-Item $gameExe $bravoExe
  foreach ($pair in @(@('Start Page Alpha', $gameExe), @('Start Page Bravo', $bravoExe))) {
    $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT ("{0}.lnk" -f $pair[0])))
    $lnk.TargetPath = $pair[1]
    $lnk.WorkingDirectory = $bin
    $lnk.Save()
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force $trace -ErrorAction SilentlyContinue

  # 1. Fresh profile opens on Home.
  Start-HomeDeck
  Check 'fresh_state_home' (WaitFor { (State).StartsWith('start=home tab=home') } 30) ("start-page-state='{0}'" -f (State))
  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Check 'populated' ((Invoke-Id 'library-empty-rescan' 15) -and (WaitFor { (AppCount) -ge 2 } $PopulateTimeoutSec)) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
  Check 'fresh_no_key' ((SavedStartPage) -eq '<absent>') ("startPage={0}" -f (SavedStartPage))
  Check 'fresh_state_on_library' (WaitFor { (State) -eq 'start=home tab=library' } 10) ("start-page-state='{0}'" -f (State))

  # 2. Settings → Start on: Library.
  if (Open-Settings 'set_library') {
    Check 'set_row_home' ((UiaName 'settings-start-page') -eq 'Start on: Home') ("name='{0}'" -f (UiaName 'settings-start-page'))
    Check 'set_invoked' (Invoke-Id 'settings-start-page' 5) 'InvokePattern'
    Check 'set_row_library' (WaitFor { (UiaName 'settings-start-page') -eq 'Start on: Library' } 10) ("name='{0}'" -f (UiaName 'settings-start-page'))
    Check 'set_state_library' (WaitFor { (State) -eq 'start=library tab=library' } 10) ("start-page-state='{0}'" -f (State))
    Check 'set_saved_library' (WaitFor { (SavedStartPage) -eq 'library' } 10) ("startPage={0}" -f (SavedStartPage))
    Check 'set_settings_still_open' ($null -ne (Find-Uia 'settings-start-page')) 'settings-start-page shown'
    Check 'set_trace' (TraceHas 'start_page_set page=library') 'start_page_set page=library'
    Shot 'settings_library'
    Close-Settings 'set_library'
  }

  # 3. The saved page never switches tabs: go Home with PageDown.
  Focus-HomeDeck
  foreach ($i in 1..6) {
    if ((State) -eq 'start=library tab=home') { break }
    Key '{PGDN}'
  }
  Check 'tab_home_before_restart' ((State) -eq 'start=library tab=home') ("start-page-state='{0}'" -f (State))
  Check 'run1_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run1'
  Stop-HomeDeck

  # 4. Restart opens on the Library root, focus on the first folder.
  Start-HomeDeck
  Check 'restart_state_library' (WaitFor { (State) -eq 'start=library tab=library' } 30) ("start-page-state='{0}'" -f (State))
  Check 'restart_library_tab' (WaitFor { $null -eq (Find-Uia 'library-open') -and $null -ne (Find-Uia 'library-folder-open') } 15) ("library-open={0} library-folder-open='{1}'" -f ($null -ne (Find-Uia 'library-open')), (UiaName 'library-folder-open'))
  Check 'restart_root_not_folder' ($null -eq (Find-Uia 'library-folder-page')) 'no folder interior'
  Check 'restart_trace' (TraceHas 'start_page page=library tab=library') 'start_page page=library tab=library'
  Shot 'restart_library'
  Check 'run2_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run2'

  # 5. Back to Home.
  if (Open-Settings 'set_home') {
    Check 'reset_row_library' ((UiaName 'settings-start-page') -eq 'Start on: Library') ("name='{0}'" -f (UiaName 'settings-start-page'))
    Check 'reset_invoked' (Invoke-Id 'settings-start-page' 5) 'InvokePattern'
    Check 'reset_row_home' (WaitFor { (UiaName 'settings-start-page') -eq 'Start on: Home' } 10) ("name='{0}'" -f (UiaName 'settings-start-page'))
    Check 'reset_saved_absent' (WaitFor { (SavedStartPage) -eq '<absent>' } 10) ("startPage={0}" -f (SavedStartPage))
    Close-Settings 'set_home'
  }
  Check 'reset_still_library' ((State) -eq 'start=home tab=library') ("start-page-state='{0}'" -f (State))
  Stop-HomeDeck

  Start-HomeDeck
  Check 'final_state_home' (WaitFor { (State) -eq 'start=home tab=home' } 30) ("start-page-state='{0}'" -f (State))
  Check 'final_library_open_peer' ($null -ne (Wait-Uia 'library-open' 15)) 'library-open shown (not on Library)'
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
  Write-Host ("START_PAGE_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Write-Host 'START_PAGE_SMOKE PASS'
