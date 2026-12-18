# CI smoke for M76 Home "Jump back in" (iiSU parity: Recents on Home).
# Drives the release build through UIA and the runner's bare-key hook, with
# HOMEDECK_STORES_FIXTURE_ONLY=1 (only fixture roots are scanned) and
# HOMEDECK_SKIP_FIRST_RUN=1 (set by CI):
#   1. Fresh profile; a Start Menu fixture with three .lnk shortcuts to a tiny
#      exe that appends a line to a counter file, sleeps 3s and exits
#      ("Jump Game Alpha" / "Bravo" / "Charlie"). Populate by Invoking
#      `library-empty-rescan` (M60).
#   2. Library folder → Enter on Alpha, wait for its session end; same for
#      Bravo. Then bare `h` pins Charlie, which lands on Home with Charlie
#      focused (top row). `jump-back-state` must read
#      `count=2 focus=none order=Jump Game Bravo|Jump Game Alpha`.
#   3. {UP} enters the strip (focus=<Bravo id>), {RIGHT} moves to Alpha.
#   3b. M74 x M76: two HOMEDECK_POWER_TEST suspend / resume cycles keep the
#      focus on Alpha's card (`power-state` heal=ok, runner trace
#      `power_focus_heal result=ok id=<Alpha> strip=1`).
#   4. {ENTER} relaunches Alpha exactly once: one fixture launch and one
#      runner `launch_dispatch`. The order flips to Alpha|Bravo and focus
#      stays on Alpha.
#   5. {ESC} (B) leaves the strip (focus=none) and the grid focus is still
#      Charlie (`game-art-state`).
#   6. `jump-back-item-1` Invoke relaunches Bravo once; order Bravo|Alpha.
# WM_NULL probes run after every key and poll: zero hung probes.
# Screenshots land in smoke-jump-back\ (uploaded by CI).
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$PopulateTimeoutSec = 90
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdJumpBack {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$recentsFile = Join-Path $profileDir 'recents.json'
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
$shots = Join-Path $PWD 'smoke-jump-back'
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

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdJumpBack]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdJumpBack]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdJumpBack]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "jump_back_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 50 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
  } catch { Log "  uia dump failed: $_" }
  if (Test-Path $trace) {
    Get-Content $trace | Select-String -Pattern '(jump_back|recents_|launch_)' | Select-Object -Last 40 | ForEach-Object { Log "  trace: $_" }
  }
  if (Test-Path $recentsFile) { Log ("  recents.json: {0}" -f (Get-Content $recentsFile -Raw)) }
  Shot "diag_$label"
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
function State() { return (UiaName 'jump-back-state') }
function Wait-State([string]$label, [scriptblock]$cond, [int]$timeoutSec = 15) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ok = WaitFor $cond $timeoutSec
  Check $label $ok ("after {0:N0}ms jump-back-state='{1}'" -f $sw.ElapsedMilliseconds, (State))
  if (-not $ok) { Dump-Diag $label }
  return $ok
}
function FocusOf() {
  $m = [regex]::Match((State), 'focus=(\S+)')
  if ($m.Success) { return $m.Groups[1].Value }
  return ''
}

$fixRoot = Join-Path $env:TEMP 'homedeck-m76-jump-back'
$bin = Join-Path $fixRoot 'bin'
$counter = Join-Path $bin 'launches.txt'
function Launches() {
  if (-not (Test-Path $counter)) { return 0 }
  return @(Get-Content $counter).Count
}
function Dispatches() {
  return @((Get-HdCompleteTrace -Path $trace -Window $hwnd) | Select-String -SimpleMatch 'launch_dispatch ').Count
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
  # CI-only power hook (WM_APP + 0xF4) for step 3b.
  $env:HOMEDECK_POWER_TEST = '1'
  $script:proc = Start-Process $Exe -PassThru
  Remove-Item Env:HOMEDECK_POWER_TEST -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  $deadline = (Get-Date).AddSeconds(60)
  while ((Get-Date) -lt $deadline -and $script:hwnd -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 250
    $script:proc.Refresh()
    $script:hwnd = $script:proc.MainWindowHandle
  }
  if ($script:hwnd -eq [IntPtr]::Zero) { throw 'HomeDeck window never appeared' }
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
  Check "${label}_session_ended" (Wait-Ended $game 30) ("recents.json first='{0}' endedAt present" -f $game)
  Start-Sleep -Milliseconds 800
  Focus-HomeDeck
}

try {
  # 1: fixtures + fresh profile.
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -ne 'HOMEDECK_STORES_FIXTURE_ONLY') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  New-Item -ItemType Directory -Force -Path $bin | Out-Null
  $src = 'public static class JumpBackFixtureGame { public static void Main() { ' +
    'System.IO.File.AppendAllText(System.IO.Path.Combine(System.AppDomain.CurrentDomain.BaseDirectory, "launches.txt"), "launch\r\n"); ' +
    'System.Threading.Thread.Sleep(3000); } }'
  $exes = @{}
  foreach ($name in 'Alpha', 'Bravo', 'Charlie') {
    $exes[$name] = Join-Path $bin ("JumpGame{0}.exe" -f $name)
  }
  Add-Type -TypeDefinition $src -OutputAssembly $exes['Alpha'] -OutputType WindowsApplication
  Copy-Item $exes['Alpha'] $exes['Bravo']
  Copy-Item $exes['Alpha'] $exes['Charlie']
  foreach ($name in 'Alpha', 'Bravo', 'Charlie') {
    $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT ("Jump Game {0}.lnk" -f $name)))
    $lnk.TargetPath = $exes[$name]
    $lnk.WorkingDirectory = $bin
    $lnk.Save()
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force $trace -ErrorAction SilentlyContinue
  Start-HomeDeck

  [void](Wait-Uia 'library-open' 30)
  Start-Sleep 2
  Check 'jump_back_hidden_at_empty_rest' ($null -eq (Find-Uia 'jump-back-state')) 'no jump-back-state on an empty library'
  [void](Invoke-Id 'library-open')
  Check 'jump_back_populated' ((Invoke-Id 'library-empty-rescan' 15) -and (WaitFor { (AppCount) -ge 3 } $PopulateTimeoutSec)) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
  [void](WaitFor { $null -ne (Find-Uia 'recents-state') } 20)

  # 2: two launches from the Library, then pin Charlie (lands on Home).
  Launch-Game 'jump_back_alpha' 'Jump Game Alpha'
  Launch-Game 'jump_back_bravo' 'Jump Game Bravo'
  $charlie = Focus-Game 'Jump Game Charlie'
  Check 'jump_back_charlie_focused' $charlie ("game-art-state='{0}'" -f (UiaName 'game-art-state'))
  Focus-HomeDeck
  Key 'h'
  $expected = 'count=2 focus=none order=Jump Game Bravo|Jump Game Alpha'
  [void](Wait-State 'jump_back_strip_order' { (State) -eq $expected } 20)
  Check 'jump_back_grid_on_charlie' (WaitFor { (UiaName 'game-art-state').Contains('game=Jump Game Charlie') } 10) ("game-art-state='{0}'" -f (UiaName 'game-art-state'))
  Check 'jump_back_two_items' ($null -ne (Find-Uia 'jump-back-item-1') -and $null -eq (Find-Uia 'jump-back-item-2')) 'jump-back-item-0..1 only'
  Start-Sleep -Milliseconds 600
  Shot '1_home_strip'

  # 3: D-pad into the strip and across.
  Focus-HomeDeck
  Key '{UP}'
  [void](Wait-State 'jump_back_up_enters' { (FocusOf) -ne 'none' -and (FocusOf) -ne '' } 5)
  $bravoId = FocusOf
  Key '{RIGHT}'
  [void](Wait-State 'jump_back_right_moves' { (FocusOf) -ne $bravoId -and (FocusOf) -ne 'none' -and (FocusOf) -ne '' } 5)
  $alphaId = FocusOf
  Start-Sleep -Milliseconds 400
  Shot '2_strip_alpha_focused'

  # 3b: suspend / resume with a strip card focused keeps the card.
  $WM_POWER_TEST = 0x8000 + 0xF4
  for ($cycle = 1; $cycle -le 2; $cycle++) {
    $mark = if (Test-Path $trace) { @(Get-Content $trace).Count } else { 0 }
    [void][HdJumpBack]::PostMessage($script:hwnd, $WM_POWER_TEST, [IntPtr]1, [IntPtr]::Zero)
    [void](WaitFor { (UiaName 'power-state').StartsWith('last=suspend ') } 10)
    Start-Sleep -Milliseconds 800
    [void][HdJumpBack]::PostMessage($script:hwnd, $WM_POWER_TEST, [IntPtr]2, [IntPtr]::Zero)
    $resumed = WaitFor { (UiaName 'power-state') -match ('^last=resume count={0} .*heal=ok' -f $cycle) } 10
    Check ("jump_back_resume_heal_ok_{0}" -f $cycle) $resumed ("power-state='{0}'" -f (UiaName 'power-state'))
    [void](Wait-State ("jump_back_resume_keeps_card_{0}" -f $cycle) { (FocusOf) -eq $alphaId } 5)
    [void](WaitFor { @(Get-Content $trace | Select-Object -Skip $mark | Where-Object { $_ -match 'power_focus_heal ' }).Count -ge 1 } 5)
    $heal = @(Get-Content $trace | Select-Object -Skip $mark | Where-Object { $_ -match 'power_focus_heal ' })
    Check ("jump_back_resume_heal_trace_{0}" -f $cycle) (($heal.Count -eq 1) -and ($heal[0] -match ('result=ok id={0} strip=1' -f [regex]::Escape($alphaId)))) ("trace: {0}" -f ($heal -join ' | '))
  }
  Shot '2b_after_resume'

  # 4: A (Enter) relaunches Alpha exactly once.
  $launchesBefore = Launches
  $dispatchBefore = Dispatches
  Focus-HomeDeck
  $shell.SendKeys('{ENTER}')
  $ended = Wait-Ended 'Jump Game Alpha' 30
  Check 'jump_back_enter_session_ended' $ended 'Alpha relaunched from the strip and exited'
  if (-not $ended) { Dump-Diag 'enter_session_ended' }
  [void](Wait-State 'jump_back_order_after_relaunch' { (State) -eq ("count=2 focus={0} order=Jump Game Alpha|Jump Game Bravo" -f $alphaId) } 15)
  Start-Sleep -Milliseconds 1500
  Check 'jump_back_one_launch' ((Launches) -eq $launchesBefore + 1) ("fixture launches {0} -> {1}" -f $launchesBefore, (Launches))
  Check 'jump_back_one_dispatch' ((Dispatches) -eq $dispatchBefore + 1) ("launch_dispatch +{0}" -f ((Dispatches) - $dispatchBefore))
  Focus-HomeDeck
  Shot '3_after_relaunch'

  # 5: B (Esc) returns to the same grid tile.
  Key '{ESC}'
  [void](Wait-State 'jump_back_b_leaves' { (FocusOf) -eq 'none' } 5)
  Check 'jump_back_b_same_tile' ((UiaName 'game-art-state').Contains('game=Jump Game Charlie')) ("game-art-state='{0}'" -f (UiaName 'game-art-state'))
  $launchesAfterB = Launches
  Start-Sleep -Milliseconds 800
  Check 'jump_back_b_no_launch' ((Launches) -eq $launchesAfterB -and $null -eq (Get-Process JumpGameAlpha, JumpGameBravo, JumpGameCharlie -ErrorAction SilentlyContinue)) 'no fixture game started by B'

  # 6: the item peer relaunches the second card (Bravo) once.
  $launchesBefore = Launches
  $dispatchBefore = Dispatches
  Check 'jump_back_item_invoked' (Invoke-Id 'jump-back-item-1') 'InvokePattern jump-back-item-1'
  Check 'jump_back_item_session_ended' (Wait-Ended 'Jump Game Bravo' 30) 'Bravo launched from jump-back-item-1 and exited'
  [void](Wait-State 'jump_back_order_after_item' { (State) -eq 'count=2 focus=none order=Jump Game Bravo|Jump Game Alpha' } 15)
  Start-Sleep -Milliseconds 1500
  Check 'jump_back_item_one_launch' ((Launches) -eq $launchesBefore + 1 -and (Dispatches) -eq $dispatchBefore + 1) ("fixture launches +{0} launch_dispatch +{1}" -f ((Launches) - $launchesBefore), ((Dispatches) - $dispatchBefore))
  Focus-HomeDeck
  Shot '4_end'

  Check 'jump_back_no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  if ($proc) { Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  Get-Process JumpGameAlpha, JumpGameBravo, JumpGameCharlie -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 500
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("JUMP_BACK_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Log 'JUMP_BACK_SMOKE PASS'
exit 0
