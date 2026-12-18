# CI smoke for M75 "Carousel and XMB Home layouts".
# Drives the release build through UIA and the runner's bare-key hook, with
# HOMEDECK_STORES_FIXTURE_ONLY=1 (only fixture roots are scanned) and
# HOMEDECK_SKIP_FIRST_RUN=1 (set by CI):
#   1. Fresh profile; a Start Menu fixture of $Games .lnk shortcuts ("Layout
#      Game 01".."NN"), each to its own copy of a tiny exe that appends a
#      line to a counter file and exits (the launch counter). Populate by
#      Invoking `library-empty-rescan`; pin every game from its detail page
#      (`game-detail-open` / `-pin` / `-back`, {RIGHT} to the next one).
#   2. Relaunch on Home. For Carousel, XMB and Standard: Invoke
#      `appearance-layout-<name>`, D-pad with SendKeys and assert
#      `home-layout-state` after each key, then launch the focused game with
#      {ENTER}: exactly one new counter line and one `launch_dispatch`, and
#      `recents-state` names it. Switching keeps the focused game.
#   3. Carousel Right x20 (and XMB Down x20): key -> `home-layout-state`
#      latency, median and max logged.
#   4. XMB, then relaunch: `home-layout-state` still reads layout=xmb.
# WM_NULL probes run after every key and poll: zero hung probes.
# Screenshots land in smoke-layout\ (uploaded by CI).
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$Games = 22,
  [int]$PopulateTimeoutSec = 90
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
. (Join-Path $PSScriptRoot 'windows_layout_timing.ps1')
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdLayout {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
$shots = Join-Path $PWD 'smoke-layout'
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
function PinCount() {
  $j = LibJson
  if ($null -eq $j -or $null -eq $j.home) { return 0 }
  return @($j.home.slots | Where-Object { $null -ne $_ }).Count
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdLayout]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdLayout]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdLayout]::GetForegroundWindow() -eq $hwnd) { return }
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
function State() { return PeerName 'home-layout-state' }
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
    $bmp.Save((Join-Path $shots "layout_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 350
  Probe
}

$fixRoot = Join-Path $env:TEMP 'homedeck-m75-layout'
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
# Runner ShellExecute dispatches (Launch() traces each one).
function Dispatches() {
  return @((Get-HdCompleteTrace -Path $trace -Window $hwnd) | Select-String -SimpleMatch 'launch_dispatch ').Count
}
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
function Game([int]$n) { return ('Layout Game {0:D2}' -f $n) }
# `index=<n>/<total>` and `game=<title>` parts of home-layout-state.
function StateIndex() { if ((State) -match ' index=(\d+)/(\d+) ') { return [int]$Matches[1] }; return -1 }
function StateGame() { if ((State) -match ' game=(.*)$') { return $Matches[1] }; return '' }
function Expect-State([string]$label, [string]$pattern, [int]$timeoutSec = 5) {
  $ok = WaitFor { (State) -match $pattern } $timeoutSec
  Check $label $ok ("home-layout-state='{0}' expected~/{1}/" -f (State), $pattern)
  return $ok
}
function Nav([string]$label, [string]$keys, [string]$pattern) {
  Focus-HomeDeck
  Key $keys
  [void](Expect-State $label $pattern)
}
# D-pad $key $count times; per key, ms until home-layout-state changes.
function Latency([string]$label, [string]$key, [int]$count) {
  $ms = New-Object System.Collections.Generic.List[double]
  $stages = New-Object System.Collections.Generic.List[object]
  $hungBefore = $script:hung
  Focus-HomeDeck
  foreach ($i in 1..$count) {
    $before = State
    $sample = Measure-LayoutNavigation `
      -Send { $shell.SendKeys($key) } `
      -Read { State } `
      -IsExpected { param($value) $value -ne $before } `
      -TimeoutMs 3000 -PollDelayMs 15 -ProductProcess $script:proc
    $ms.Add($sample.RawMs)
    $sample | Add-Member -NotePropertyName Movement -NotePropertyValue $i
    $stages.Add($sample)
    Log ("  latency_stage {0} key={1} raw={2:F3} send={3:F3} query={4:F3} maxQuery={5:F3} other={6:F3} polls={7} observerCpu={8} productCpu={9}" -f $label,$i,$sample.RawMs,$sample.SendMs,$sample.QueryMs,$sample.MaxQueryMs,$sample.OtherMs,$sample.Polls,$sample.ObserverCpuMs,$sample.ProductCpuMs)
    Probe
    Start-Sleep -Milliseconds 120
  }
  $stages | Export-Csv (Join-Path $shots ("{0}-latency-stages.csv" -f $label)) -NoTypeInformation
  $sorted = @($ms | Sort-Object)
  $median = $sorted[[int]([Math]::Floor($sorted.Count / 2))]
  Log ("  latency {0}: {1} x{2} median={3:N0}ms max={4:N0}ms" -f $label, $key, $count, $median, $sorted[-1])
  Check "${label}_latency_moves" ($sorted[-1] -lt 3000) ("every move changed home-layout-state (max {0:N0}ms)" -f $sorted[-1])
  Check "${label}_latency_no_hung" ($script:hung -eq $hungBefore) ("hung={0}" -f ($script:hung - $hungBefore))
}
# Enter on the focused Home game: one counter line, one launch_dispatch,
# and recents-state names it.
function Launch-Focused([string]$label) {
  $game = StateGame
  Start-Sleep -Milliseconds 1800
  Focus-HomeDeck
  $before = Launches
  $dispatchBefore = Dispatches
  $shell.SendKeys('{ENTER}')
  $launched = WaitFor { (Launches) -ge $before + 1 } 20
  Start-Sleep -Milliseconds 2500
  Probe
  Check "${label}_launch_once" ($launched -and (Launches) -eq $before + 1 -and (Dispatches) -eq $dispatchBefore + 1) ("game='{0}' launches {1} -> {2} launch_dispatch +{3}" -f $game, $before, (Launches), ((Dispatches) - $dispatchBefore))
  Check "${label}_launch_recents" (WaitFor { (UiaName 'recents-state') -match ('first=' + [regex]::Escape($game) + '$') } 10) ("recents-state='{0}'" -f (UiaName 'recents-state'))
  Focus-HomeDeck
}
function Switch-Layout([string]$name) {
  Check "${name}_invoked" (Invoke-Id "appearance-layout-$name") 'InvokePattern'
  $ok = WaitFor { (State).StartsWith("layout=$name ") } 10
  Check "${name}_applied" $ok ("home-layout-state='{0}'" -f (State))
  Check "${name}_saved" (WaitFor { $j = LibJson; $null -ne $j -and $j.layoutSelection -eq $name } 10) "library.json layoutSelection=$name"
  Start-Sleep -Milliseconds 800
}

try {
  # 1: fixture, fresh profile, populate, pin every game.
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -ne 'HOMEDECK_STORES_FIXTURE_ONLY') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  New-Item -ItemType Directory -Force -Path $bin | Out-Null
  $gameExe = Join-Path $bin 'LayoutGame.exe'
  $src = 'public static class LayoutFixtureGame { public static void Main() { ' +
    'System.IO.File.AppendAllText(System.IO.Path.Combine(System.AppDomain.CurrentDomain.BaseDirectory, "launches.txt"), "launch\r\n"); ' +
    'System.Threading.Thread.Sleep(300); } }'
  Add-Type -TypeDefinition $src -OutputAssembly $gameExe -OutputType WindowsApplication
  foreach ($n in 1..$Games) {
    $copy = Join-Path $bin ('LayoutGame{0:D2}.exe' -f $n)
    Copy-Item $gameExe $copy
    $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT ("{0}.lnk" -f (Game $n))))
    $lnk.TargetPath = $copy
    $lnk.WorkingDirectory = $bin
    $lnk.Save()
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force $trace -ErrorAction SilentlyContinue
  Start-HomeDeck

  [void](Wait-Uia 'library-open' 30)
  Check 'layout_default_state' (WaitFor { (State).StartsWith('layout=standard ') } 15) ("home-layout-state='{0}'" -f (State))
  [void](Invoke-Id 'library-open')
  Check 'layout_populated' ((Invoke-Id 'library-empty-rescan' 15) -and (WaitFor { (AppCount) -ge $Games } $PopulateTimeoutSec)) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
  Check 'layout_hidden_off_home' ((State) -eq '') ("home-layout-state='{0}' on Library" -f (State))

  # The populate may already land inside the folder on its first game.
  if ($null -eq (Wait-Uia 'library-folder-page' 3)) {
    $folder = Wait-Uia 'library-folder-open' 5
    foreach ($k in '{RIGHT}', '{LEFT}', '{DOWN}', '{UP}') {
      if ($null -ne $folder) { break }
      Focus-HomeDeck
      Key $k
      $folder = Wait-Uia 'library-folder-open' 3
    }
    [void](Invoke-Id 'library-folder-open' 5)
  }
  Check 'layout_folder_open' ($null -ne (Wait-Uia 'library-folder-page' 10)) ("library-folder-page='{0}'" -f (UiaName 'library-folder-page'))
  foreach ($n in 1..$Games) {
    $name = Game $n
    $focused = WaitFor { (PeerName 'game-art-state').Contains("game=$name") } 8
    if (-not $focused) {
      Check "layout_pin_focus_$n" $false ("game-art-state='{0}' expected {1}" -f (PeerName 'game-art-state'), $name)
      break
    }
    [void](Invoke-Id 'game-detail-open')
    [void](WaitFor { (PeerName 'game-detail-state').StartsWith("game=$name ") } 10)
    [void](Invoke-Id 'game-detail-pin')
    $pinned = WaitFor { (PeerName 'game-detail-state').Contains('pinned=yes') } 10
    if (-not $pinned) { Check "layout_pin_$n" $false ("game-detail-state='{0}'" -f (PeerName 'game-detail-state')) }
    [void](Invoke-Id 'game-detail-back')
    [void](WaitFor { (PeerName 'game-detail-state') -eq '' } 10)
    if ($n -lt $Games) {
      Focus-HomeDeck
      Key '{RIGHT}'
    }
  }
  Check 'layout_all_pinned' (WaitFor { (PinCount) -eq $Games } 10) ("home pins={0} of {1}" -f (PinCount), $Games)

  # 2: relaunch on Home (Standard).
  Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force
  Start-Sleep -Seconds 1
  Start-HomeDeck
  [void](Wait-Uia 'appearance-state' 30)
  Check 'standard_home' (WaitFor { (State) -match ('^layout=standard focus=\S+ index=\d+/' + $Games + ' ') } 15) ("home-layout-state='{0}'" -f (State))
  Start-Sleep -Seconds 1
  Shot '0_standard'

  # Carousel.
  Switch-Layout 'carousel'
  [void](Expect-State 'carousel_first_tile' ('^layout=carousel focus=\S+ index=1/' + $Games + ' game=' + (Game 1) + '$'))
  Shot '1_carousel'
  Nav 'carousel_left_stops' '{LEFT}' (' index=1/' + $Games + ' ')
  Nav 'carousel_right' '{RIGHT}' (' index=2/' + $Games + ' game=' + (Game 2) + '$')
  Nav 'carousel_right_again' '{RIGHT}' (' index=3/' + $Games + ' game=' + (Game 3) + '$')
  Nav 'carousel_down_stays' '{DOWN}' (' index=3/' + $Games + ' ')
  Nav 'carousel_left' '{LEFT}' (' index=2/' + $Games + ' ')
  Nav 'carousel_left_home' '{LEFT}' (' index=1/' + $Games + ' ')
  Latency 'carousel_right20' '{RIGHT}' 20
  [void](Expect-State 'carousel_after_right20' (' index=21/' + $Games + ' game=' + (Game 21) + '$'))
  Shot '2_carousel_right20'
  Launch-Focused 'carousel'
  [void](Expect-State 'carousel_after_launch' (' game=' + (Game 21) + '$') 15)
  # M76 strip above the row: Up enters it on the launched game, Down
  # returns to the same tile; nothing launches.
  $rowState = State
  $before = Launches
  Focus-HomeDeck
  Key '{UP}'
  Check 'carousel_strip_entered' (WaitFor { (PeerName 'jump-back-state') -match '^count=1 focus=\S+ order=Layout Game 21$' -and (PeerName 'jump-back-state') -notmatch 'focus=none' } 5) ("jump-back-state='{0}'" -f (PeerName 'jump-back-state'))
  Check 'carousel_strip_row_kept' ((State) -eq $rowState) ("home-layout-state='{0}'" -f (State))
  Focus-HomeDeck
  Key '{DOWN}'
  Check 'carousel_strip_left' (WaitFor { (PeerName 'jump-back-state').StartsWith('count=1 focus=none ') } 5) ("jump-back-state='{0}'" -f (PeerName 'jump-back-state'))
  Check 'carousel_strip_back_on_row' (WaitFor { (State) -eq $rowState } 5) ("home-layout-state='{0}'" -f (State))
  Check 'carousel_strip_no_launch' ((Launches) -eq $before) ("launches {0} -> {1}" -f $before, (Launches))

  # XMB: the focused game stays focused, in the Home column.
  Switch-Layout 'xmb'
  [void](Expect-State 'xmb_keeps_focus' ('^layout=xmb category=home focus=\S+ index=21/' + $Games + ' game=' + (Game 21) + '$'))
  Shot '3_xmb'
  Check 'xmb_no_strip' ((PeerName 'jump-back-state') -eq '') ("jump-back-state='{0}' (XMB uses its Recents column)" -f (PeerName 'jump-back-state'))
  Nav 'xmb_up' '{UP}' ('^layout=xmb category=home .* index=20/' + $Games + ' game=' + (Game 20) + '$')
  Nav 'xmb_right_recents' '{RIGHT}' ('^layout=xmb category=recents .* index=1/1 game=' + (Game 21) + '$')
  Nav 'xmb_right_library' '{RIGHT}' '^layout=xmb category=library:\S+ .* index=1/'
  Nav 'xmb_down_library' '{DOWN}' '^layout=xmb category=library:\S+ .* index=2/'
  Nav 'xmb_right_settings' '{RIGHT}' '^layout=xmb category=settings focus=xmb-action:settings index=1/'
  Nav 'xmb_right_stops' '{RIGHT}' '^layout=xmb category=settings '
  Nav 'xmb_left_library_keeps_row' '{LEFT}' '^layout=xmb category=library:\S+ .* index=2/'
  Nav 'xmb_b_top_of_list' '{ESC}' '^layout=xmb category=library:\S+ .* index=1/'
  Nav 'xmb_b_first_category' '{ESC}' ('^layout=xmb category=home .* index=20/' + $Games + ' ')
  Nav 'xmb_b_top_of_home' '{ESC}' ('^layout=xmb category=home .* index=1/' + $Games + ' game=' + (Game 1) + '$')
  Latency 'xmb_down20' '{DOWN}' 20
  [void](Expect-State 'xmb_after_down20' ('^layout=xmb category=home .* index=21/' + $Games + ' '))
  # One key per SendKeys: two keys in one call can lose one on the runner.
  Nav 'xmb_up_to_20' '{UP}' ('^layout=xmb category=home .* index=20/' + $Games + ' ')
  Nav 'xmb_up_to_19' '{UP}' ('^layout=xmb category=home .* index=19/' + $Games + ' game=' + (Game 19) + '$')
  Shot '4_xmb_list'
  Launch-Focused 'xmb'

  # Standard: back to the grid with the same game focused.
  Switch-Layout 'standard'
  [void](Expect-State 'standard_keeps_focus' ('^layout=standard focus=\S+ index=19/' + $Games + ' game=' + (Game 19) + '$'))
  Nav 'standard_right' '{RIGHT}' ('^layout=standard focus=\S+ index=20/' + $Games + ' ')
  Shot '5_standard'
  Launch-Focused 'standard'

  # 4: XMB survives a relaunch.
  Switch-Layout 'xmb'
  Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force
  Start-Sleep -Seconds 1
  Start-HomeDeck
  [void](Wait-Uia 'appearance-state' 30)
  Check 'xmb_relaunch_keeps_layout' (WaitFor { (State).StartsWith('layout=xmb category=') } 15) ("home-layout-state='{0}'" -f (State))
  Start-Sleep -Seconds 1
  Shot '6_xmb_relaunched'
  Nav 'xmb_relaunch_navigates' '{DOWN}' '^layout=xmb category=\S+ .* index=2/'

  Check 'layout_launches_total' ((Launches) -eq 3) ("launches={0} (one per layout)" -f (Launches))
  Check 'layout_no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  if ($proc) { Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  Get-Process | Where-Object { $_.ProcessName -like 'LayoutGame*' } | Stop-Process -Force -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Write-Host ("LAYOUT_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Write-Host 'LAYOUT_SMOKE PASS'
exit 0
