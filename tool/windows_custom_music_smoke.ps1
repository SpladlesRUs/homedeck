# CI smoke: M92 Settings "Custom music" (iiSU Settings -> Audio -> Add
# Custom Music): a user audio file as looped home music, picked with the
# controller file browser. HOMEDECK_STORES_FIXTURE_ONLY=1; a Start Menu
# fixture with two .lnk shortcuts to a tiny FocusCounter exe that appends a
# line to a counter file (the launch counter). HOMEDECK_MUSIC_ROOTS points
# the browser's first starting place at a fixture folder `Songs` holding a
# subfolder `More` and two short silent WAV files. No step sends {ENTER} or
# presses A on a tile: this smoke expects 0 launches. The browser is driven
# by its UIA peers (x 215-218) and bare {DOWN} / {UP} arrows.
#   1. Fresh profile: `custom-music-state` = `file=none failed=false
#      picker=closed`; library.json audio has no customMusic key.
#   2. Settings -> `settings-custom-music` Name `Custom music: None`;
#      Invoke -> browser at the starting places (`picker=roots`, focus
#      Songs); `custom-music-select` -> `picker=folder`, focus on the first
#      file `Fixture Theme.wav` (past `More`); {DOWN} -> `Zed.wav`; {UP} ->
#      back; `custom-music-select` -> browser closed, `Custom music: Fixture
#      Theme`, `Home music: Fixture Theme (custom)`, `home-music-state`
#      `pick=custom now=...`, audio.customMusic = the file and
#      audio.homeTrack = -2, Settings still open, trace `custom_music_set`.
#      Playback (`now=custom`) is recorded, not gated: runners may have no
#      audio device (then `failed=true` and the playlist plays).
#   3. {ESC} closes Settings; restart -> `pick=custom`, `file=Fixture Theme`.
#   4. Settings -> browser -> `custom-music-back` closes it (Settings stays
#      open); browser again -> focus `remove` -> `custom-music-select` ->
#      `Custom music: None`, `Home music: Shuffle`, no customMusic /
#      homeTrack keys; restart -> `file=none`, `pick=shuffle`.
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
public static class HdCustomMusic {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$shots = Join-Path $PWD 'smoke-custom-music'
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
function SavedAudio([string]$key) {
  $j = LibJson
  if ($null -eq $j) { return '<no file>' }
  $audio = $j.PSObject.Properties['audio']
  if ($null -eq $audio) { return '<absent>' }
  $prop = $audio.Value.PSObject.Properties[$key]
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
  if ([HdCustomMusic]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdCustomMusic]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdCustomMusic]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "custom_music_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
function State() { return UiaName 'custom-music-state' }
function Row() { return UiaName 'settings-custom-music' }
function HomeState() { return UiaName 'home-music-state' }
function HomeRow() { return UiaName 'settings-home-music' }

$fixRoot = Join-Path $env:TEMP 'homedeck-custom-music'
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
  HOMEDECK_MUSIC_ROOTS     = (Join-Path $fixRoot 'Songs')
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
  $ok = (Invoke-Id 'settings-open' 15) -and ($null -ne (Wait-Uia 'settings-custom-music' 10))
  Check "${tag}_settings_open" $ok ("settings-custom-music name='{0}'" -f (Row))
  return $ok
}
function Close-Settings([string]$tag) {
  Focus-HomeDeck
  Key '{ESC}'
  # Read UIA after every Escape.
  $closed = WaitFor { $null -eq (Find-Uia 'settings-custom-music') -and $null -ne (Find-Uia 'settings-open') } 10
  Check "${tag}_esc_closed" $closed ("settings-open={0} custom-music-state='{1}'" -f ($null -ne (Find-Uia 'settings-open')), (State))
}
function Open-Picker([string]$tag) {
  $invoked = Invoke-Id 'settings-custom-music' 5
  $ok = $invoked -and (WaitFor { (State) -match 'picker=roots .*busy=false' -and $null -ne (Find-Uia 'custom-music-select') } 10)
  Check "${tag}_picker_open" $ok ("invoked={0} custom-music-state='{1}'" -f $invoked, (State))
  return $ok
}
# A 0.5 s silent 8 kHz mono 16-bit PCM WAV.
function Write-SilentWav([string]$path) {
  $samples = 4000
  $data = $samples * 2
  $ms = New-Object IO.MemoryStream
  $w = New-Object IO.BinaryWriter($ms)
  $w.Write([Text.Encoding]::ASCII.GetBytes('RIFF')); $w.Write([int](36 + $data))
  $w.Write([Text.Encoding]::ASCII.GetBytes('WAVEfmt ')); $w.Write([int]16)
  $w.Write([int16]1); $w.Write([int16]1); $w.Write([int]8000); $w.Write([int]16000)
  $w.Write([int16]2); $w.Write([int16]16)
  $w.Write([Text.Encoding]::ASCII.GetBytes('data')); $w.Write([int]$data)
  $w.Write((New-Object byte[] $data))
  $w.Flush()
  [IO.File]::WriteAllBytes($path, $ms.ToArray())
  $w.Dispose()
}

try {
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -ne 'HOMEDECK_STORES_FIXTURE_ONLY') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  $songs = $roots.HOMEDECK_MUSIC_ROOTS
  New-Item -ItemType Directory -Force -Path (Join-Path $songs 'More') | Out-Null
  $theme = Join-Path $songs 'Fixture Theme.wav'
  Write-SilentWav $theme
  Write-SilentWav (Join-Path $songs 'Zed.wav')
  Set-Content -Path (Join-Path $songs 'notes.txt') -Value 'not audio'
  New-Item -ItemType Directory -Force -Path $bin | Out-Null
  $gameExe = Join-Path $bin 'FocusCounter.exe'
  $src = 'public static class CustomMusicFixtureGame { public static void Main() { ' +
    'System.IO.File.AppendAllText(System.IO.Path.Combine(System.AppDomain.CurrentDomain.BaseDirectory, "launches.txt"), "launch\r\n"); ' +
    'System.Threading.Thread.Sleep(300); } }'
  Add-Type -TypeDefinition $src -OutputAssembly $gameExe -OutputType WindowsApplication
  $bravoExe = Join-Path $bin 'FocusCounterB.exe'
  Copy-Item $gameExe $bravoExe
  foreach ($pair in @(@('Custom Music Alpha', $gameExe), @('Custom Music Bravo', $bravoExe))) {
    $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT ("{0}.lnk" -f $pair[0])))
    $lnk.TargetPath = $pair[1]
    $lnk.WorkingDirectory = $bin
    $lnk.Save()
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force $trace -ErrorAction SilentlyContinue

  # 1. Fresh profile: no custom file.
  Start-HomeDeck
  Check 'fresh_state_none' (WaitFor { (State) -eq 'file=none failed=false picker=closed' } 30) ("custom-music-state='{0}'" -f (State))
  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Check 'populated' ((Invoke-Id 'library-empty-rescan' 15) -and (WaitFor { (AppCount) -ge 2 } $PopulateTimeoutSec)) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
  Check 'fresh_no_key' ((SavedAudio 'customMusic') -eq '<absent>') ("customMusic={0}" -f (SavedAudio 'customMusic'))

  # 2. Pick Fixture Theme.wav in the browser.
  if (Open-Settings 'pick') {
    Check 'pick_row_none' ((Row) -eq 'Custom music: None') ("name='{0}'" -f (Row))
    if (Open-Picker 'pick') {
      Check 'pick_roots_focus' ((State) -match 'focus=Songs items=') ("custom-music-state='{0}'" -f (State))
      Check 'pick_row_peer_hidden' ($null -eq (Find-Uia 'settings-custom-music')) 'settings-custom-music hidden while the browser is open'
      Shot 'browser_roots'
      [void](Invoke-Id 'custom-music-select' 5)
      Check 'pick_folder' (WaitFor { (State) -match 'picker=folder .*focus=Fixture Theme\.wav items=3 busy=false' } 10) ("custom-music-state='{0}'" -f (State))
      Focus-HomeDeck
      Key '{DOWN}'
      Check 'pick_down' (WaitFor { (State) -match 'focus=Zed\.wav' } 5) ("custom-music-state='{0}'" -f (State))
      Key '{UP}'
      Check 'pick_up' (WaitFor { (State) -match 'focus=Fixture Theme\.wav' } 5) ("custom-music-state='{0}'" -f (State))
      Shot 'browser_folder'
      [void](Invoke-Id 'custom-music-select' 5)
      Check 'pick_closed' (WaitFor { (State) -match '^file=Fixture Theme failed=(true|false) picker=closed$' } 10) ("custom-music-state='{0}'" -f (State))
      Check 'pick_row' (WaitFor { (Row) -eq 'Custom music: Fixture Theme' } 10) ("name='{0}'" -f (Row))
      Check 'pick_home_row' (WaitFor { (HomeRow) -eq 'Home music: Fixture Theme (custom)' } 10) ("settings-home-music='{0}'" -f (HomeRow))
      Check 'pick_home_state' (WaitFor { (HomeState).StartsWith('pick=custom now=') } 10) ("home-music-state='{0}'" -f (HomeState))
      Log ("  RECORD-ONLY playback: home-music-state='{0}' custom-music-state='{1}'" -f (HomeState), (State))
      Check 'pick_saved_file' (WaitFor { (SavedAudio 'customMusic') -eq $theme } 10) ("customMusic={0}" -f (SavedAudio 'customMusic'))
      Check 'pick_saved_track' ((SavedAudio 'homeTrack') -eq '-2') ("homeTrack={0}" -f (SavedAudio 'homeTrack'))
      Check 'pick_settings_still_open' ($null -ne (Find-Uia 'settings-custom-music')) 'settings-custom-music shown'
      Check 'pick_trace' (TraceHas 'custom_music_set') 'custom_music_set'
      Shot 'settings_custom'
    }
    Close-Settings 'pick'
  }
  Check 'run1_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run1'
  Stop-HomeDeck

  # 3. Restart keeps the file and the custom pick.
  Start-HomeDeck
  Check 'restart_home_state' (WaitFor { (HomeState).StartsWith('pick=custom now=') } 30) ("home-music-state='{0}'" -f (HomeState))
  Check 'restart_state' (WaitFor { (State) -match '^file=Fixture Theme ' } 10) ("custom-music-state='{0}'" -f (State))
  Log ("  RECORD-ONLY restart playback: home-music-state='{0}'" -f (HomeState))

  # 4. B closes the browser; the remove row forgets the file.
  if (Open-Settings 'remove') {
    if (Open-Picker 'back') {
      [void](Invoke-Id 'custom-music-back' 5)
      Check 'back_closed' (WaitFor { (State) -match 'picker=closed$' -and $null -ne (Find-Uia 'settings-custom-music') } 10) ("custom-music-state='{0}'" -f (State))
      Check 'back_settings_open' ($null -ne (Find-Uia 'settings-home-music')) 'Settings still open'
    }
    if (Open-Picker 'remove') {
      Check 'remove_focus' ((State) -match 'focus=remove') ("custom-music-state='{0}'" -f (State))
      [void](Invoke-Id 'custom-music-select' 5)
      Check 'remove_state' (WaitFor { (State) -eq 'file=none failed=false picker=closed' } 10) ("custom-music-state='{0}'" -f (State))
      Check 'remove_row' (WaitFor { (Row) -eq 'Custom music: None' } 10) ("name='{0}'" -f (Row))
      Check 'remove_home_row' (WaitFor { (HomeRow) -eq 'Home music: Shuffle' } 10) ("settings-home-music='{0}'" -f (HomeRow))
      Check 'remove_saved' (WaitFor { (SavedAudio 'customMusic') -eq '<absent>' -and (SavedAudio 'homeTrack') -eq '<absent>' } 10) ("customMusic={0} homeTrack={1}" -f (SavedAudio 'customMusic'), (SavedAudio 'homeTrack'))
      Check 'remove_trace' (TraceHas 'custom_music_cleared') 'custom_music_cleared'
    }
    Close-Settings 'remove'
  }
  Check 'run2_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run2'
  Stop-HomeDeck

  Start-HomeDeck
  Check 'final_state_none' (WaitFor { (State) -eq 'file=none failed=false picker=closed' } 30) ("custom-music-state='{0}'" -f (State))
  Check 'final_home_shuffle' (WaitFor { (HomeState).StartsWith('pick=shuffle now=menu-') } 10) ("home-music-state='{0}'" -f (HomeState))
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
  Write-Host ("CUSTOM_MUSIC_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Write-Host 'CUSTOM_MUSIC_SMOKE PASS'
