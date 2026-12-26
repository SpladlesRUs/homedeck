# CI smoke: Settings "Home music" (iiSU Settings -> Audio -> home music).
# HOMEDECK_STORES_FIXTURE_ONLY=1; a Start Menu fixture with two .lnk
# shortcuts to a tiny FocusCounter exe that appends a line to a counter file
# (the launch counter). Populate by Invoking `library-empty-rescan`. No step
# ever sends {ENTER} or presses A on a tile: this smoke expects 0 launches.
#   1. Fresh profile: `home-music-state` starts with `pick=shuffle now=`,
#      and library.json audio has no homeTrack key.
#   2. Settings -> `settings-home-music` Name `Home music: Shuffle`; Invoke
#      -> `Home music: Cozy Console Menu`; Invoke -> `... Cozy Console Menu
#      (take 2)`, `home-music-state` = `pick=menu-02 now=menu-02`,
#      audio.homeTrack=1, Settings still open, trace `home_music_set
#      pick=1`.
#   3. {ESC} closes Settings (row peer gone, settings-open back); the state
#      peer keeps `pick=menu-02`.
#   4. Restart -> `pick=menu-02 now=menu-02` (the saved track, not a random
#      start).
#   5. Settings -> Invoke 9 more times (tracks 3..10, then Shuffle) ->
#      `Home music: Shuffle`, `pick=shuffle now=menu-10`, no homeTrack key.
#      Restart -> `pick=shuffle`.
# Every process: 0 fixture launches, 0 native launch_dispatch, 0 hung
# WM_NULL probes. Music playback itself is checked by the game detail smoke
# (`music-state`); runners may have no audio device.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$PopulateTimeoutSec = 90
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdHomeMusic {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$shots = Join-Path $PWD 'smoke-home-music'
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
function SavedHomeTrack() {
  $j = LibJson
  if ($null -eq $j) { return '<no file>' }
  $audio = $j.PSObject.Properties['audio']
  if ($null -eq $audio) { return '<absent>' }
  $prop = $audio.Value.PSObject.Properties['homeTrack']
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
  if ([HdHomeMusic]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdHomeMusic]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdHomeMusic]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "home_music_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
function State() { return UiaName 'home-music-state' }
function Row() { return UiaName 'settings-home-music' }

$fixRoot = Join-Path $env:TEMP 'homedeck-home-music'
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
  $ok = (Invoke-Id 'settings-open' 15) -and ($null -ne (Wait-Uia 'settings-home-music' 10))
  Check "${tag}_settings_open" $ok ("settings-home-music name='{0}'" -f (Row))
  return $ok
}
# Invoke the row once and wait for its Name to become $want.
function Pick([string]$tag, [string]$want) {
  $invoked = Invoke-Id 'settings-home-music' 5
  $ok = $invoked -and (WaitFor { (Row) -eq $want } 10)
  Check "${tag}" $ok ("invoked={0} name='{1}' want='{2}'" -f $invoked, (Row), $want)
}
function Close-Settings([string]$tag) {
  Focus-HomeDeck
  Key '{ESC}'
  # Read UIA after every Escape.
  $closed = WaitFor { $null -eq (Find-Uia 'settings-home-music') -and $null -ne (Find-Uia 'settings-open') } 10
  Check "${tag}_esc_closed" $closed ("settings-open={0} home-music-state='{1}'" -f ($null -ne (Find-Uia 'settings-open')), (State))
}

try {
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -ne 'HOMEDECK_STORES_FIXTURE_ONLY') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  New-Item -ItemType Directory -Force -Path $bin | Out-Null
  $gameExe = Join-Path $bin 'FocusCounter.exe'
  $src = 'public static class HomeMusicFixtureGame { public static void Main() { ' +
    'System.IO.File.AppendAllText(System.IO.Path.Combine(System.AppDomain.CurrentDomain.BaseDirectory, "launches.txt"), "launch\r\n"); ' +
    'System.Threading.Thread.Sleep(300); } }'
  Add-Type -TypeDefinition $src -OutputAssembly $gameExe -OutputType WindowsApplication
  $bravoExe = Join-Path $bin 'FocusCounterB.exe'
  Copy-Item $gameExe $bravoExe
  foreach ($pair in @(@('Home Music Alpha', $gameExe), @('Home Music Bravo', $bravoExe))) {
    $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT ("{0}.lnk" -f $pair[0])))
    $lnk.TargetPath = $pair[1]
    $lnk.WorkingDirectory = $bin
    $lnk.Save()
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force $trace -ErrorAction SilentlyContinue
  $titles = @('Cozy Console Menu', 'Cozy Console Menu (take 2)', 'Cozy Rainy Afternoon', 'Cozy Rainy Afternoon (take 2)', 'Sunny Plaza Menu', 'Plaza Morning', 'Browsing Menu', 'Cozy Menu Groove', 'Menu of Tomorrow', 'Save Game')

  # 1. Fresh profile: Shuffle.
  Start-HomeDeck
  Check 'fresh_state_shuffle' (WaitFor { (State).StartsWith('pick=shuffle now=menu-') } 30) ("home-music-state='{0}'" -f (State))
  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Check 'populated' ((Invoke-Id 'library-empty-rescan' 15) -and (WaitFor { (AppCount) -ge 2 } $PopulateTimeoutSec)) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
  Check 'fresh_no_key' ((SavedHomeTrack) -eq '<absent>') ("homeTrack={0}" -f (SavedHomeTrack))

  # 2. Settings: Shuffle -> track 1 -> track 2.
  if (Open-Settings 'pick') {
    Check 'pick_row_shuffle' ((Row) -eq 'Home music: Shuffle') ("name='{0}'" -f (Row))
    Pick 'pick_track1' ("Home music: {0}" -f $titles[0])
    Pick 'pick_track2' ("Home music: {0}" -f $titles[1])
    Check 'pick_state' (WaitFor { (State) -eq 'pick=menu-02 now=menu-02' } 10) ("home-music-state='{0}'" -f (State))
    Check 'pick_saved' (WaitFor { (SavedHomeTrack) -eq '1' } 10) ("homeTrack={0}" -f (SavedHomeTrack))
    Check 'pick_settings_still_open' ($null -ne (Find-Uia 'settings-home-music')) 'settings-home-music shown'
    Check 'pick_trace' (TraceHas 'home_music_set pick=1') 'home_music_set pick=1'
    Shot 'settings_track2'
    Close-Settings 'pick'
  }
  Check 'closed_state_kept' ((State) -eq 'pick=menu-02 now=menu-02') ("home-music-state='{0}'" -f (State))
  Check 'run1_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run1'
  Stop-HomeDeck

  # 4. Restart starts on the saved track.
  Start-HomeDeck
  Check 'restart_state_track2' (WaitFor { (State) -eq 'pick=menu-02 now=menu-02' } 30) ("home-music-state='{0}'" -f (State))
  Check 'run2_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run2'

  # 5. Tracks 3..10, then back to Shuffle.
  if (Open-Settings 'wrap') {
    Check 'wrap_row_track2' ((Row) -eq ("Home music: {0}" -f $titles[1])) ("name='{0}'" -f (Row))
    foreach ($i in 2..9) {
      Pick ("wrap_track{0}" -f ($i + 1)) ("Home music: {0}" -f $titles[$i])
    }
    Check 'wrap_state_track10' (WaitFor { (State) -eq 'pick=menu-10 now=menu-10' } 10) ("home-music-state='{0}'" -f (State))
    Pick 'wrap_shuffle' 'Home music: Shuffle'
    Check 'wrap_state_shuffle' (WaitFor { (State) -eq 'pick=shuffle now=menu-10' } 10) ("home-music-state='{0}'" -f (State))
    Check 'wrap_saved_absent' (WaitFor { (SavedHomeTrack) -eq '<absent>' } 10) ("homeTrack={0}" -f (SavedHomeTrack))
    Shot 'settings_shuffle'
    Close-Settings 'wrap'
  }
  Check 'run3_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run3'
  Stop-HomeDeck

  Start-HomeDeck
  Check 'final_state_shuffle' (WaitFor { (State).StartsWith('pick=shuffle now=menu-') } 30) ("home-music-state='{0}'" -f (State))
  Check 'run4_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run4'

  Check 'no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  Stop-HomeDeck
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  Get-Process FocusCounter, FocusCounterB -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Write-Host ("HOME_MUSIC_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Write-Host 'HOME_MUSIC_SMOKE PASS'
