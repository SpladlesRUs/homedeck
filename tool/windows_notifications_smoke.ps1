# CI smoke for M83 local Notifications.
# Drives the release build through UIA and the runner's bare-key hook, with
# HOMEDECK_STORES_FIXTURE_ONLY=1 (only fixture roots are scanned) and
# HOMEDECK_SKIP_FIRST_RUN=1 (set by CI):
#   1. Fresh profile; a Start Menu fixture with two .lnk shortcuts to a tiny
#      exe that appends a line to a counter file and exits ("Notif Alpha",
#      "Notif Bravo"). No `notifications-state` on the empty library.
#      Populate by Invoking `library-empty-rescan` (the M60 path, unchanged):
#      the scan adds games, so `notifications-state` reads
#      `open=0 unread=1 count=1 ... first=games-added`.
#   2. `notifications-open` → `open=1 unread=0`, focus on the games-added
#      row. {ENTER} (A, one consumed confirm through the runner) closes the
#      panel and opens the Library folder with a new game focused
#      (`library-folder-page`, `game-art-state` game=Notif …); nothing
#      launched.
#   3. Two more shortcuts ("Notif Charlie", "Notif Broken") and bare `p`
#      (Start Menu scan): unread=1 count=2 first=games-added.
#   4. Delete Broken's exe, focus it, {ENTER}: the launch fails (missing
#      file) → `launch_failure` traced, error toast, a launch-failed
#      notification (unread=2 count=3 first=launch-failed). {ESC} dismisses
#      the toast. The panel never opened by itself.
#   5. Open the panel: focus kind=launch-failed. `notifications-dismiss`
#      removes it (count=2). {ESC} closes.
#   6. Kill + relaunch: count=2 unread=0, `notifications.json` has 2 entries.
#   7. Open, `notifications-clear` → count=0; kill + relaunch → count=0.
# WM_NULL probes run after every key and poll: zero hung probes.
# Screenshots land in smoke-notifications\ (uploaded by CI).
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$PopulateTimeoutSec = 90
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdNotif {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$notifFile = Join-Path $profileDir 'notifications.json'
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
$shots = Join-Path $PWD 'smoke-notifications'
New-Item -ItemType Directory -Force -Path $shots | Out-Null
$failures = New-Object System.Collections.Generic.List[string]
$script:probes = 0
$script:hung = 0
function Log($m) { Write-Host ("[{0}] {1}" -f (Get-Date).ToString('HH:mm:ss.fff'), $m) }
function Check($name, [bool]$ok, $detail) {
  Log ("CHECK {0}: {1} -- {2}" -f $name, $(if ($ok) { 'PASS' } else { 'FAIL' }), $detail)
  if (-not $ok) { $failures.Add($name) }
}
function AppCount() {
  if (-not (Test-Path $lib)) { return 0 }
  try { return @((Get-Content $lib -Raw | ConvertFrom-Json).apps).Count } catch { return 0 }
}
function FileCount() {
  if (-not (Test-Path $notifFile)) { return -1 }
  try { return @((Get-Content $notifFile -Raw | ConvertFrom-Json).notifications).Count } catch { return -1 }
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdNotif]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdNotif]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdNotif]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "notifications_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 60 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
  } catch { Log "  uia dump failed: $_" }
  if (Test-Path $trace) {
    Get-Content $trace | Select-String -Pattern '(notification|launch_|scan)' | Select-Object -Last 40 | ForEach-Object { Log "  trace: $_" }
  }
  if (Test-Path $notifFile) { Log ("  notifications.json: {0}" -f (Get-Content $notifFile -Raw)) }
  Shot "diag_$label"
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
function State() { return (UiaName 'notifications-state') }
function Field([string]$name) {
  $m = [regex]::Match((State), ('(?:^| ){0}=(\S+)' -f $name))
  if ($m.Success) { return $m.Groups[1].Value }
  return ''
}
function Wait-State([string]$label, [scriptblock]$cond, [int]$timeoutSec = 15) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ok = WaitFor $cond $timeoutSec
  Check $label $ok ("after {0:N0}ms notifications-state='{1}'" -f $sw.ElapsedMilliseconds, (State))
  if (-not $ok) { Dump-Diag $label }
  return $ok
}
function TraceCount([string]$pattern) {
  return @((Get-HdCompleteTrace -Path $trace -Window $hwnd) | Where-Object { $_ -match $pattern }).Count
}

$fixRoot = Join-Path $env:TEMP 'homedeck-m83-notifications'
$bin = Join-Path $fixRoot 'bin'
$counter = Join-Path $bin 'launches.txt'
function Launches() {
  if (-not (Test-Path $counter)) { return 0 }
  return @(Get-Content $counter).Count
}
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
  if ($script:proc) { Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $script:proc.Id -Force -ErrorAction SilentlyContinue }
  Start-Sleep -Milliseconds 800
  $script:hwnd = [IntPtr]::Zero
}
function Add-Game([string]$name, [string]$exe) {
  $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT ("{0}.lnk" -f $name)))
  $lnk.TargetPath = $exe
  $lnk.WorkingDirectory = $bin
  $lnk.Save()
}
# Library → the fixture folder → {RIGHT} until game-art-state names $game.
function Focus-Game([string]$game) {
  $match = "game=$game"
  if ((UiaName 'game-art-state').Contains($match) -and $null -ne (Find-Uia 'library-folder-page')) { return $true }
  if ($null -eq (Find-Uia 'library-folder-page')) {
    if ($null -ne (Find-Uia 'library-open')) { [void](Invoke-Id 'library-open') }
    $folder = Wait-Uia 'library-folder-open' 3
    foreach ($k in '{RIGHT}', '{LEFT}', '{DOWN}', '{UP}') {
      if ($null -ne $folder) { break }
      Focus-HomeDeck
      Key $k
      $folder = Wait-Uia 'library-folder-open' 3
    }
    if (-not (Invoke-Id 'library-folder-open' 3)) { return $false }
    [void](Wait-Uia 'library-folder-page' 5)
  }
  Focus-HomeDeck
  foreach ($i in 1..10) {
    if (WaitFor { (UiaName 'game-art-state').Contains($match) } 2) { return $true }
    Key '{RIGHT}'
  }
  return $false
}

try {
  # 1: fixtures + fresh profile; populate through the M60 empty rescan.
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -ne 'HOMEDECK_STORES_FIXTURE_ONLY') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  New-Item -ItemType Directory -Force -Path $bin | Out-Null
  $src = 'public static class NotifFixtureGame { public static void Main() { ' +
    'System.IO.File.AppendAllText(System.IO.Path.Combine(System.AppDomain.CurrentDomain.BaseDirectory, "launches.txt"), "launch\r\n"); } }'
  $exes = @{}
  foreach ($name in 'Alpha', 'Bravo', 'Charlie', 'Broken') {
    $exes[$name] = Join-Path $bin ("NotifGame{0}.exe" -f $name)
  }
  Add-Type -TypeDefinition $src -OutputAssembly $exes['Alpha'] -OutputType WindowsApplication
  foreach ($name in 'Bravo', 'Charlie', 'Broken') { Copy-Item $exes['Alpha'] $exes[$name] }
  Add-Game 'Notif Alpha' $exes['Alpha']
  Add-Game 'Notif Bravo' $exes['Bravo']
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force $trace -ErrorAction SilentlyContinue
  Start-HomeDeck

  [void](Wait-Uia 'library-open' 30)
  Start-Sleep 2
  Check 'notif_hidden_at_empty_rest' ($null -eq (Find-Uia 'notifications-state') -and $null -eq (Find-Uia 'notifications-open')) 'no notifications-* peer on an empty library'
  [void](Invoke-Id 'library-open')
  Check 'notif_populated' ((Invoke-Id 'library-empty-rescan' 15) -and (WaitFor { (AppCount) -ge 2 } $PopulateTimeoutSec)) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
  [void](Wait-State 'notif_scan_added_unread' { (Field 'open') -eq '0' -and (Field 'unread') -eq '1' -and (Field 'count') -eq '1' -and (Field 'first') -eq 'games-added' } 30)
  Check 'notif_written' (WaitFor { (FileCount) -eq 1 } 15) ("notifications.json entries={0}" -f (FileCount))
  Focus-HomeDeck
  Shot '1_badge'

  # 2: open, A opens the folder with the new games.
  $launchesBefore = Launches
  Check 'notif_open_invoked' (Invoke-Id 'notifications-open') 'InvokePattern notifications-open'
  [void](Wait-State 'notif_open_reads_all' { (Field 'open') -eq '1' -and (Field 'unread') -eq '0' -and (Field 'kind') -eq 'games-added' } 10)
  Check 'notif_open_peers' ($null -ne (Find-Uia 'notifications-dismiss') -and $null -ne (Find-Uia 'notifications-clear') -and $null -eq (Find-Uia 'notifications-open')) 'dismiss / clear shown, open hidden'
  Start-Sleep -Milliseconds 500
  Shot '2_panel'
  Focus-HomeDeck
  Key '{ENTER}'
  [void](Wait-State 'notif_a_closes' { (Field 'open') -eq '0' } 10)
  Check 'notif_a_opens_folder' (WaitFor { $null -ne (Find-Uia 'library-folder-page') -and (UiaName 'game-art-state').Contains('game=Notif ') } 10) ("game-art-state='{0}'" -f (UiaName 'game-art-state'))
  Start-Sleep -Milliseconds 1200
  Check 'notif_a_no_launch' ((Launches) -eq $launchesBefore) ("fixture launches {0} -> {1}" -f $launchesBefore, (Launches))
  Shot '3_folder'

  # 3: a Start Menu scan (bare p) that adds two more games.
  Add-Game 'Notif Charlie' $exes['Charlie']
  Add-Game 'Notif Broken' $exes['Broken']
  Focus-HomeDeck
  Key 'p'
  [void](WaitFor { (AppCount) -ge 4 } 60)
  [void](Wait-State 'notif_second_scan' { (Field 'unread') -eq '1' -and (Field 'count') -eq '2' -and (Field 'first') -eq 'games-added' } 30)

  # 4: a launch with a missing file.
  Remove-Item -Force $exes['Broken']
  $failBefore = TraceCount 'launch_failure '
  $focused = Focus-Game 'Notif Broken'
  Check 'notif_broken_focused' $focused ("game-art-state='{0}'" -f (UiaName 'game-art-state'))
  Focus-HomeDeck
  $shell.SendKeys('{ENTER}')
  Check 'notif_failure_traced' (WaitFor { (TraceCount 'launch_failure ') -gt $failBefore } 20) ("launch_failure +{0}" -f ((TraceCount 'launch_failure ') - $failBefore))
  [void](Wait-State 'notif_failure_posted' { (Field 'unread') -eq '2' -and (Field 'count') -eq '3' -and (Field 'first') -eq 'launch-failed' -and (Field 'open') -eq '0' } 15)
  Start-Sleep -Milliseconds 400
  Shot '4_failure_toast'
  Focus-HomeDeck
  Key '{ESC}'
  Start-Sleep -Milliseconds 400

  # 5: open, dismiss the failure (focused first), close.
  Check 'notif_open_again' (Invoke-Id 'notifications-open') 'InvokePattern notifications-open'
  [void](Wait-State 'notif_focus_failure' { (Field 'open') -eq '1' -and (Field 'kind') -eq 'launch-failed' -and (Field 'unread') -eq '0' } 10)
  Check 'notif_dismiss_invoked' (Invoke-Id 'notifications-dismiss') 'InvokePattern notifications-dismiss'
  [void](Wait-State 'notif_dismissed' { (Field 'count') -eq '2' -and (Field 'first') -eq 'games-added' } 10)
  Focus-HomeDeck
  Key '{ESC}'
  [void](Wait-State 'notif_closed' { (Field 'open') -eq '0' } 10)
  Check 'notif_file_after_dismiss' (WaitFor { (FileCount) -eq 2 } 15) ("notifications.json entries={0}" -f (FileCount))

  # 6: relaunch keeps the list (read).
  Stop-HomeDeck
  Start-HomeDeck
  [void](Wait-State 'notif_relaunch_keeps' { (Field 'count') -eq '2' -and (Field 'unread') -eq '0' -and (Field 'open') -eq '0' } 45)
  Shot '5_relaunch'

  # 7: Clear all, relaunch: empty.
  Check 'notif_open_third' (Invoke-Id 'notifications-open') 'InvokePattern notifications-open'
  [void](Wait-State 'notif_open_third_state' { (Field 'open') -eq '1' } 10)
  Check 'notif_clear_invoked' (Invoke-Id 'notifications-clear') 'InvokePattern notifications-clear'
  [void](Wait-State 'notif_cleared' { (Field 'count') -eq '0' -and (Field 'focus') -eq 'none' } 10)
  Check 'notif_file_cleared' (WaitFor { (FileCount) -eq 0 } 15) ("notifications.json entries={0}" -f (FileCount))
  Focus-HomeDeck
  Key '{ESC}'
  Stop-HomeDeck
  Start-HomeDeck
  [void](Wait-State 'notif_relaunch_empty' { (Field 'count') -eq '0' -and (Field 'unread') -eq '0' } 45)
  Shot '6_end'

  Check 'notif_no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  if ($proc) { Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  Get-Process NotifGameAlpha, NotifGameBravo, NotifGameCharlie, NotifGameBroken -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 500
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("NOTIFICATIONS_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Log 'NOTIFICATIONS_SMOKE PASS'
exit 0
