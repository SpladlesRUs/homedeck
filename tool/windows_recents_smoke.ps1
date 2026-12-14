# CI smoke for M67 "Recents" (iisu parity gap #3).
# Drives the release build through UIA and the runner's bare-key hook, with
# HOMEDECK_STORES_FIXTURE_ONLY=1 so only fixture roots are scanned:
#   1. Fresh profile; a 2-item Epic fixture plus a Start Menu fixture with two
#      .lnk shortcuts to tiny compiled exes ("Recents Game Alpha"/"Bravo")
#      that sleep a few seconds and exit. At cold empty rest there is no
#      `recents-state` and no `library-rescanning`.
#   2. M60 Invoke of `library-empty-rescan`: populates via path=rescan
#      (dart_empty_rescan then dart_epic_fixture_sync added>0).
#   3. Library → folder → {RIGHT} to Alpha (read from `game-art-state`) →
#      Enter (native ShellExecute); wait for the exit; then Bravo.
#      `recents-state` Name must read "count=2 first=Recents Game Bravo" and
#      recents.json must carry endedAt for the session.
#   4. `recents-open` Invoke → {DOWN} → Enter launches Alpha from the drawer:
#      "count=2 first=Recents Game Alpha".
#   5. Relaunch: the same Name comes back from recents.json.
#   6. Settings: Invoke `settings-clear-recents` → "count=0 first=".
#   7. Relaunch Alpha (count=1), fresh Settings open, {DOWN} (Clear Recents
#      is the first D-pad stop) + {ENTER} → "count=0 first="; recents.json
#      has no entries, and a relaunch still reads count=0.
# WM_NULL probes run after every key and poll: zero hung probes.
# Screenshots land in smoke-recents\ (uploaded by CI).
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$PopulateTimeoutSec = 90
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdRecents {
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
$recentsFile = Join-Path $profileDir 'recents.json'
$crumb = Join-Path $env:TEMP 'homedeck-m60-ally-breadcrumb.txt'
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
$shots = Join-Path $PWD 'smoke-recents'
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
function RecentsJson() {
  if (-not (Test-Path $recentsFile)) { return $null }
  try { return (Get-Content $recentsFile -Raw | ConvertFrom-Json) } catch { return $null }
}
function CrumbLines() {
  if (-not (Test-Path $crumb)) { return @() }
  return @(Get-Content $crumb | ForEach-Object { ($_ -split ' ', 2)[1] })
}

# Count and time belong to one successfully parsed JSON observation. Later
# scan commits may truncate/overwrite the file while an external reader
# looks; they must not invalidate a populate already witnessed in time.
function Wait-EmptyRescanObservation([Diagnostics.Stopwatch]$clock) {
  $sawBusy = $false; $busyMs = -1; $ms = -1; $apps = 0
  while ($clock.Elapsed.TotalSeconds -lt $PopulateTimeoutSec) {
    if (-not $sawBusy -and $clock.Elapsed.TotalSeconds -lt 12 -and $null -ne (Find-Uia 'library-rescanning')) { $sawBusy = $true; $busyMs = $clock.ElapsedMilliseconds }
    if ($ms -lt 0) {
      $count = AppCount
      if ($count -gt 0) { $apps = $count; $ms = $clock.ElapsedMilliseconds }
    }
    if ($ms -ge 0 -and ($sawBusy -or $clock.Elapsed.TotalSeconds -ge 12)) { break }
    Start-Sleep -Milliseconds 50
  }
  if ($ms -lt 0) { $ms = $clock.ElapsedMilliseconds }
  return @{ apps = $apps; ms = $ms; sawBusy = $sawBusy; busyMs = $busyMs }
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdRecents]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdRecents]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdRecents]::GetForegroundWindow() -eq $hwnd) { return }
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
  $el = $null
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
    $bmp.Save((Join-Path $shots "recents_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdRecents]::Children($hwnd))
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 40 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
  } catch { Log "  uia dump failed: $_" }
  if (Test-Path $trace) {
    Get-Content $trace | Select-String -Pattern '(recents_|scan_)' | Select-Object -Last 40 | ForEach-Object { Log "  trace: $_" }
  }
  if (Test-Path $recentsFile) { Log ("  recents.json: {0}" -f (Get-Content $recentsFile -Raw)) }
  Shot "diag_$label"
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
function Wait-Recents([string]$label, [string]$expected, [int]$timeoutSec = 20) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ok = WaitFor { (UiaName 'recents-state') -eq $expected } $timeoutSec
  Check $label $ok ("after {0:N0}ms name='{1}' expected='{2}'" -f $sw.ElapsedMilliseconds, (UiaName 'recents-state'), $expected)
  if (-not $ok) { Dump-Diag $label }
  return $ok
}

$fixRoot = Join-Path $env:TEMP 'homedeck-m67-recents'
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

# Library → each folder → {RIGHT} until game-art-state names $game.
function Focus-Game([string]$game) {
  $match = "game=$game"
  if ((UiaName 'game-art-state').Contains($match)) { return $true }
  if ($null -eq (Find-Uia 'library-folder-page')) {
    if ($null -ne (Find-Uia 'library-open')) { [void](Invoke-Id 'library-open') }
    # After an empty-library populate nothing is focused at the Library
    # root, so library-folder-open stays hidden until the D-pad moves.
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
  foreach ($i in 1..8) {
    if (WaitFor { (UiaName 'game-art-state').Contains($match) } 2) { return $true }
    Key '{RIGHT}'
  }
  return $false
}
function Wait-Ended([string]$game, [int]$timeoutSec = 30) {
  return (WaitFor {
      $j = RecentsJson
      $null -ne $j -and @($j.entries).Count -gt 0 -and $j.entries[0].name -eq $game -and $null -ne $j.entries[0].endedAt
    } $timeoutSec)
}
function Launch-Game([string]$label, [string]$game) {
  $focused = Focus-Game $game
  Check "${label}_focused" $focused ("game-art-state='{0}'" -f (UiaName 'game-art-state'))
  if (-not $focused) { Dump-Diag "${label}_focus"; return }
  Focus-HomeDeck
  $shell.SendKeys('{ENTER}')
  $ended = Wait-Ended $game 30
  Check "${label}_session_ended" $ended ("recents.json first='{0}' endedAt present" -f $game)
  Start-Sleep -Milliseconds 800
  Focus-HomeDeck
}

try {
  # 1: fixtures + fresh profile.
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -ne 'HOMEDECK_STORES_FIXTURE_ONLY') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  $manifests = Join-Path $roots.HOMEDECK_EPIC_ROOT 'Manifests'
  New-Item -ItemType Directory -Force -Path $manifests | Out-Null
  foreach ($i in 1..2) {
    [IO.File]::WriteAllText((Join-Path $manifests "recents$i.item"),
      ('{{"AppName":"RecentsEpic{0}","DisplayName":"Zz Recents Epic {0}","CatalogNamespace":"rns{0}","CatalogItemId":"ritem{0}"}}' -f $i))
  }
  $bin = Join-Path $fixRoot 'bin'
  New-Item -ItemType Directory -Force -Path $bin | Out-Null
  $alphaExe = Join-Path $bin 'RecentsAlpha.exe'
  $bravoExe = Join-Path $bin 'RecentsBravo.exe'
  Add-Type -TypeDefinition 'public static class RecentsFixtureGame { public static void Main() { System.Threading.Thread.Sleep(4000); } }' `
    -OutputAssembly $alphaExe -OutputType WindowsApplication
  Copy-Item $alphaExe $bravoExe
  $programs = $roots.HOMEDECK_START_MENU_ROOT
  foreach ($pair in @(@('Recents Game Alpha', $alphaExe), @('Recents Game Bravo', $bravoExe))) {
    $lnk = $shell.CreateShortcut((Join-Path $programs ("{0}.lnk" -f $pair[0])))
    $lnk.TargetPath = $pair[1]
    $lnk.WorkingDirectory = $bin
    $lnk.Save()
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force $trace -ErrorAction SilentlyContinue
  Start-HomeDeck

  [void](Wait-Uia 'library-open' 30)
  Start-Sleep 2
  Check 'recents_zero_before' ((AppCount) -eq 0) ("apps={0}" -f (AppCount))
  Check 'recents_state_hidden_at_empty_rest' ($null -eq (Find-Uia 'recents-state')) 'no recents-state on an empty library'
  Check 'recents_no_busy_at_empty_rest' ($null -eq (Find-Uia 'library-rescanning')) 'no library-rescanning at cold empty rest'
  Check 'recents_no_file_at_empty_rest' (-not (Test-Path $recentsFile)) 'recents.json untouched while empty'

  # 2: M60 Invoke must still populate via path=rescan.
  [void](Invoke-Id 'library-open')
  $peer = Wait-Uia 'library-empty-rescan' 15
  Check 'recents_empty_rescan_found' ($null -ne $peer) 'AutomationId library-empty-rescan'
  $before = @(CrumbLines).Count
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $pattern = $null
  $invoked = $false
  if ($peer -and $peer.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) { $pattern.Invoke(); $invoked = $true }
  # Busy is polled on its own clock, like the Ally (immediate + 50ms for
  # 12s): the sync Epic import can fill library.json before the first poll,
  # and the native peer is held for 2.5s after the Invoke for this read.
  $seen = Wait-EmptyRescanObservation $sw
  $ms = $seen.ms; $sawBusy = $seen.sawBusy; $busyMs = $seen.busyMs
  [void](WaitFor { @(CrumbLines | Select-Object -Skip $before | Where-Object { $_ -match '^dart_epic_fixture_sync ' }).Count -gt 0 } 5)
  $chain = @(CrumbLines | Select-Object -Skip $before)
  $iRescan = [Array]::FindIndex([string[]]$chain, [Predicate[string]]{ param($c) $c -eq 'dart_empty_rescan' })
  $iSync = [Array]::FindIndex([string[]]$chain, [Predicate[string]]{ param($c) $c -match '^dart_epic_fixture_sync added=[1-9]' })
  $pathRescan = $iRescan -ge 0 -and $iSync -gt $iRescan
  Check 'recents_empty_rescan_populate' ($invoked -and $seen.apps -gt 0 -and $ms -le ($PopulateTimeoutSec * 1000) -and $pathRescan) ("invoked={0} observedApps={1} after {2:N0}ms path={3}" -f $invoked, $seen.apps, $ms, $(if ($pathRescan) { 'rescan' } else { 'MISS' }))
  Check 'recents_empty_rescan_saw_busy' $sawBusy ("library-rescanning seen during Invoke at {0:N0}ms (populate at {1:N0}ms)" -f $busyMs, $ms)
  $scanned = WaitFor { (Test-Path $trace) -and (Select-String -Path $trace -SimpleMatch 'scan_end rescan_all' -Quiet) } 120
  Check 'recents_rescan_all_done' ($scanned -and (AppCount) -ge 4) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 15)
  [void](Wait-Recents 'recents_state_zero' 'count=0 first=' 15)

  # 3: launch Alpha, then Bravo, from the Library folder (native Enter).
  Launch-Game 'recents_alpha' 'Recents Game Alpha'
  [void](Wait-Recents 'recents_after_alpha' 'count=1 first=Recents Game Alpha')
  Launch-Game 'recents_bravo' 'Recents Game Bravo'
  [void](Wait-Recents 'recents_after_bravo' 'count=2 first=Recents Game Bravo')
  $j = RecentsJson
  Check 'recents_json_order' ($null -ne $j -and @($j.entries).Count -eq 2 -and $j.entries[0].name -eq 'Recents Game Bravo' -and $j.entries[1].name -eq 'Recents Game Alpha') ("entries={0}" -f $(if ($j) { (@($j.entries) | ForEach-Object { $_.name }) -join ',' } else { '<none>' }))
  Shot 'after_two_launches'

  # 4: Recents drawer → {DOWN} → Enter relaunches Alpha (same launch path).
  Check 'recents_open_invoked' (Invoke-Id 'recents-open') 'InvokePattern'
  Start-Sleep -Milliseconds 800
  Shot 'drawer_open'
  Focus-HomeDeck
  # Two rows: selection clamps at Alpha, so a second {DOWN} only guards
  # against a dropped key.
  Key '{DOWN}'
  Key '{DOWN}'
  Shot 'drawer_second'
  $shell.SendKeys('{ENTER}')
  $ended = Wait-Ended 'Recents Game Alpha' 30
  Check 'recents_drawer_launch_ended' $ended 'Alpha relaunched from Recents and exited'
  [void](Wait-Recents 'recents_after_drawer' 'count=2 first=Recents Game Alpha')

  # 5: persistence across a relaunch.
  Stop-Process -Id $proc.Id -Force
  Start-Sleep -Seconds 1
  Start-HomeDeck
  [void](Wait-Uia 'library-open' 30)
  [void](Wait-Recents 'recents_persisted' 'count=2 first=Recents Game Alpha' 30)
  Shot 'relaunch'

  # 5b (Ally FAIL @ a6ab566): from a focused Library tile, Invoke
  # settings-open and send Enter at once. It must not launch the tile.
  # Alpha: Focus-Game only steps right, and step 7 refocuses Alpha.
  $tileFocused = Focus-Game 'Recents Game Alpha'
  Check 'recents_immediate_enter_tile_focused' $tileFocused ("game-art-state='{0}'" -f (UiaName 'game-art-state'))
  Focus-HomeDeck
  $beforeJson = Get-Content $recentsFile -Raw
  $open = Wait-Uia 'settings-open' 10
  $pattern = $null
  if ($open -and $open.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
    $pattern.Invoke()
    $shell.SendKeys('{ENTER}')
  }
  $launched = WaitFor { $null -ne (Get-Process RecentsAlpha, RecentsBravo -ErrorAction SilentlyContinue) } 4
  $afterJson = Get-Content $recentsFile -Raw
  Check 'recents_immediate_enter_no_launch' ((-not $launched) -and $afterJson -eq $beforeJson -and (UiaName 'recents-state') -eq 'count=2 first=Recents Game Alpha') ("launched={0} jsonChanged={1} state='{2}'" -f $launched, ($afterJson -ne $beforeJson), (UiaName 'recents-state'))
  if ($null -eq (Find-Uia 'settings-open') -or $null -ne (Find-Uia 'settings-clear-recents')) {
    Focus-HomeDeck
    Key '{ESC}'
  }
  [void](WaitFor { $null -ne (Find-Uia 'settings-open') -and $null -eq (Find-Uia 'settings-clear-recents') } 10)

  # 6: clear through the Settings UIA peer.
  Check 'recents_settings_open_peer' (Invoke-Id 'settings-open') 'InvokePattern'
  Check 'recents_clear_peer_invoked' (Invoke-Id 'settings-clear-recents') 'AutomationId settings-clear-recents'
  [void](Wait-Recents 'recents_cleared_by_peer' 'count=0 first=')
  Focus-HomeDeck
  Key '{ESC}'
  Check 'recents_settings_closed_peer' (WaitFor { $null -ne (Find-Uia 'settings-open') -and $null -eq (Find-Uia 'settings-clear-recents') } 10) 'Esc closes Settings; clear peer hidden'

  # 7: repopulate, then clear by keys from a fresh Settings open:
  # Clear Recents is the first D-pad stop, so {DOWN} then {ENTER}.
  Launch-Game 'recents_alpha_again' 'Recents Game Alpha'
  [void](Wait-Recents 'recents_repopulated' 'count=1 first=Recents Game Alpha')
  # From the still-focused Library tile, with no settle wait (Ally FAIL
  # @ a6ab566): Invoke settings-open, then {DOWN}{ENTER} at once.
  Check 'recents_keys_tile_focused' ((UiaName 'game-art-state').Contains('game=Recents Game Alpha')) ("game-art-state='{0}'" -f (UiaName 'game-art-state'))
  Focus-HomeDeck
  $open = Wait-Uia 'settings-open' 10
  $pattern = $null
  $invoked = $false
  if ($open -and $open.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
    $pattern.Invoke()
    $shell.SendKeys('{DOWN}{ENTER}')
    $invoked = $true
  }
  Check 'recents_settings_open_keys' $invoked 'InvokePattern + immediate {DOWN}{ENTER}'
  Start-Sleep -Milliseconds 400
  Shot 'settings_clear_focused'
  [void](Wait-Recents 'recents_cleared_by_keys' 'count=0 first=')
  Check 'recents_keys_no_launch' ($null -eq (Get-Process RecentsAlpha, RecentsBravo -ErrorAction SilentlyContinue)) 'no fixture game started by the immediate keys'
  Focus-HomeDeck
  Key '{ESC}'
  [void](Wait-Uia 'settings-open' 10)

  # 8: the cleared list persists across a relaunch.
  $j = RecentsJson
  Check 'recents_json_emptied' ((-not (Test-Path $recentsFile)) -or ($null -ne $j -and @($j.entries).Count -eq 0)) ("recents.json={0}" -f $(if (Test-Path $recentsFile) { Get-Content $recentsFile -Raw } else { '<none>' }))
  Stop-Process -Id $proc.Id -Force
  Start-Sleep -Seconds 1
  Start-HomeDeck
  [void](Wait-Uia 'library-open' 30)
  [void](Wait-Recents 'recents_clear_persisted' 'count=0 first=' 30)

  Check 'recents_no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  if ($proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  Get-Process RecentsAlpha, RecentsBravo -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 500
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("RECENTS_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'RECENTS_SMOKE PASS'
exit 0
