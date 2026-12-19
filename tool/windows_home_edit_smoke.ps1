# CI smoke for M79 Home edit mode (pencil icon). Drives the release build
# through UIA and the runner's bare-key hook, with
# HOMEDECK_STORES_FIXTURE_ONLY=1 (only fixture roots are scanned) and
# HOMEDECK_SKIP_FIRST_RUN=1 (set by CI):
#   1. Fresh profile; a Start Menu fixture with three .lnk shortcuts to a tiny
#      exe that appends a line to a counter file ("Edit Game Alpha" / "Bravo"
#      / "Charlie"). Populate by Invoking `library-empty-rescan` (M60), then
#      stop and pin the three to Home slots 0, 1, 2 in library.json.
#   2. Relaunch on Home. {UP} from Now Playing reaches the pencil
#      (`home-edit-state` focus=pencil) through the hook's nudge path;
#      {ENTER} turns edit mode on (one consumed confirm).
#   3. {RIGHT} onto Alpha, {ENTER} picks it up, {RIGHT} x5 carries it across
#      the page-1 row onto page 2 (slot 15), {ENTER} drops it.
#   4. Back to Charlie (slot 1); {DELETE} takes it off Home (still in
#      library.json apps). `home-edit-add-page` / `home-edit-remove-page` /
#      `home-edit-add-page` Invokes leave three pages. `home-edit-media`
#      opens Manage Media for Bravo ({ESC} back to edit mode); bare `y`
#      opens neither Search nor Media. {ENTER} on
#      Bravo picks it up and {ESC} cancels. {ESC} leaves edit mode.
#   5. Zero fixture launches and zero runner `launch_dispatch` lines while in
#      edit mode.
#   6. Relaunch: Home is `0:<Bravo>|15:<Alpha>`, three pages, Charlie gone.
#      Outside edit mode {RIGHT}{ENTER} launches Bravo exactly once.
#   7. (before the launch) Once the dock idle-hides, the native
#      `dock-reveal-hit` peer (Name `Show tabs`) is present; Invoking it
#      reveals the dock (peer gone within 2s) with `home-edit-state` focus
#      unchanged, the peer returns after the next idle hide, and nothing
#      launches.
# WM_NULL probes run after every key and poll: zero hung probes.
# Screenshots land in smoke-home-edit\ (uploaded by CI).
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$PopulateTimeoutSec = 90
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdHomeEdit {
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
$shots = Join-Path $PWD 'smoke-home-edit'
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
  if ([HdHomeEdit]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdHomeEdit]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdHomeEdit]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "home_edit_$label.png"))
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
    Get-Content $trace | Select-String -Pattern '(home_edit|enter_confirm|launch_)' | Select-Object -Last 40 | ForEach-Object { Log "  trace: $_" }
  }
  if (Test-Path $lib) { Log ("  library.json home: {0}" -f ((Get-Content $lib -Raw | ConvertFrom-Json).home | ConvertTo-Json -Compress -Depth 5)) }
  Shot "diag_$label"
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
function State() { return (UiaName 'home-edit-state') }
function Wait-State([string]$label, [scriptblock]$cond, [int]$timeoutSec = 15) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ok = WaitFor $cond $timeoutSec
  Check $label $ok ("after {0:N0}ms home-edit-state='{1}'" -f $sw.ElapsedMilliseconds, (State))
  if (-not $ok) { Dump-Diag $label }
  return $ok
}
function FocusOf() {
  $m = [regex]::Match((State), 'focus=(\S+)')
  if ($m.Success) { return $m.Groups[1].Value }
  return ''
}

function EditOn() { return (State).StartsWith('edit=on ') }
function EditOff() { return (State).StartsWith('edit=off ') }
function HomeOf() {
  $m = [regex]::Match((State), 'home=(\S*)')
  if ($m.Success) { return $m.Groups[1].Value }
  return ''
}
function PagesOf() {
  $m = [regex]::Match((State), 'pages=(\d+)')
  if ($m.Success) { return [int]$m.Groups[1].Value }
  return -1
}

$fixRoot = Join-Path $env:TEMP 'homedeck-m79-home-edit'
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
  Start-Sleep -Milliseconds 1500
  $script:hwnd = [IntPtr]::Zero
}

try {
  # 1: fixtures + fresh profile + populate.
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -ne 'HOMEDECK_STORES_FIXTURE_ONLY') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  New-Item -ItemType Directory -Force -Path $bin | Out-Null
  $src = 'public static class HomeEditFixtureGame { public static void Main() { ' +
    'System.IO.File.AppendAllText(System.IO.Path.Combine(System.AppDomain.CurrentDomain.BaseDirectory, "launches.txt"), "launch\r\n"); ' +
    'System.Threading.Thread.Sleep(2000); } }'
  $exes = @{}
  foreach ($name in 'Alpha', 'Bravo', 'Charlie') {
    $exes[$name] = Join-Path $bin ("EditGame{0}.exe" -f $name)
  }
  Add-Type -TypeDefinition $src -OutputAssembly $exes['Alpha'] -OutputType WindowsApplication
  Copy-Item $exes['Alpha'] $exes['Bravo']
  Copy-Item $exes['Alpha'] $exes['Charlie']
  foreach ($name in 'Alpha', 'Bravo', 'Charlie') {
    $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT ("Edit Game {0}.lnk" -f $name)))
    $lnk.TargetPath = $exes[$name]
    $lnk.WorkingDirectory = $bin
    $lnk.Save()
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force $trace -ErrorAction SilentlyContinue
  Start-HomeDeck
  [void](Wait-Uia 'library-open' 30)
  Start-Sleep 2
  Check 'home_edit_hidden_at_empty_rest' ($null -eq (Find-Uia 'home-edit-button')) 'no pencil on an empty library'
  [void](Invoke-Id 'library-open')
  Check 'home_edit_populated' ((Invoke-Id 'library-empty-rescan' 15) -and (WaitFor { (AppCount) -ge 3 } $PopulateTimeoutSec)) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
  Start-Sleep 2
  Stop-HomeDeck

  # Pin the three fixtures to Home slots 0, 1, 2.
  $json = Get-Content $lib -Raw | ConvertFrom-Json
  $ids = @{}
  foreach ($app in @($json.apps)) {
    foreach ($name in 'Alpha', 'Bravo', 'Charlie') {
      if ($app.displayName -eq "Edit Game $name") { $ids[$name] = [string]$app.id }
    }
  }
  Check 'home_edit_fixture_ids' ($ids.Count -eq 3) ("ids={0}" -f (($ids.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ','))
  $a = $ids['Alpha']; $b = $ids['Bravo']; $c = $ids['Charlie']
  $json.home = [pscustomobject]@{ slots = @($a, $b, $c) }
  [IO.File]::WriteAllText($lib, ($json | ConvertTo-Json -Depth 30))

  # 2: Home, Up onto the pencil, Enter turns edit mode on.
  Start-HomeDeck
  [void](Wait-State 'home_edit_state_shown' { (EditOff) -and (HomeOf) -eq ("0:{0}|1:{1}|2:{2}" -f $a, $b, $c) } 30)
  Check 'home_edit_button_peer' ($null -ne (Find-Uia 'home-edit-button')) 'home-edit-button present on Home'
  $launches0 = Launches
  $dispatch0 = Dispatches
  Start-Sleep -Milliseconds 800
  Focus-HomeDeck
  Shot '1_home'
  Key '{UP}'
  [void](Wait-State 'home_edit_up_reaches_pencil' { (FocusOf) -eq 'pencil' } 5)
  Shot '2_pencil_focused'
  Key '{ENTER}'
  [void](Wait-State 'home_edit_enter_turns_on' { EditOn } 5)
  Check 'home_edit_bar_peers' ($null -ne (Find-Uia 'home-edit-done') -and $null -ne (Find-Uia 'home-edit-remove')) 'done / remove peers shown in edit mode'
  Start-Sleep -Milliseconds 500
  Shot '3_edit_on'

  # 3: pick Alpha, carry it across the page-1 row onto page 2, drop.
  Key '{RIGHT}'
  [void](Wait-State 'home_edit_focus_alpha' { (FocusOf) -eq $a } 5)
  Start-Sleep -Milliseconds 300
  Key '{ENTER}'
  [void](Wait-State 'home_edit_pick_alpha' { (State).Contains("picked=$a ") } 5)
  foreach ($i in 1..5) { Key '{RIGHT}' }
  [void](Wait-State 'home_edit_carried_to_page2' { (HomeOf).Contains("15:$a") -and (State).Contains(' page=1 ') } 5)
  Shot '4_carried_page2'
  Key '{ENTER}'
  [void](Wait-State 'home_edit_drop' { (State).Contains('picked=none') -and (HomeOf) -eq ("0:{0}|1:{1}|15:{2}" -f $b, $c, $a) } 5)

  # 4: back to Charlie (slot 1) and Delete it from Home.
  Key '{LEFT}'
  foreach ($i in 1..3) { Key '{LEFT}' }
  [void](Wait-State 'home_edit_focus_charlie' { (FocusOf) -eq $c } 5)
  Key '{DELETE}'
  [void](Wait-State 'home_edit_removed_charlie' { (HomeOf) -eq ("0:{0}|15:{1}" -f $b, $a) } 5)
  Check 'home_edit_charlie_still_in_library' (@((Get-Content $lib -Raw | ConvertFrom-Json).apps | Where-Object { $_.id -eq $c }).Count -eq 1) 'Charlie stays in library.json apps'
  $pages = PagesOf
  Check 'home_edit_add_page_invoked' (Invoke-Id 'home-edit-add-page') 'InvokePattern home-edit-add-page'
  [void](Wait-State 'home_edit_page_added' { (PagesOf) -eq $pages + 1 } 5)
  Check 'home_edit_remove_page_invoked' (Invoke-Id 'home-edit-remove-page') 'InvokePattern home-edit-remove-page'
  [void](Wait-State 'home_edit_page_removed' { (PagesOf) -eq $pages } 5)
  [void](Invoke-Id 'home-edit-add-page')
  [void](Wait-State 'home_edit_page_added_again' { (PagesOf) -eq $pages + 1 } 5)
  Shot '5_pages'

  # Media for Bravo (slot 0) via its peer, then back to edit mode.
  # PageUp (LB) changes page in edit mode with nothing picked; page 1
  # lands on Now Playing, {RIGHT} is Bravo in slot 0.
  Focus-HomeDeck
  foreach ($i in 1..4) { if ((State).Contains(' page=0 ')) { break }; Key '{PGUP}' }
  Check 'home_edit_pgup_page0' ((State).Contains(' page=0 ')) ("state='{0}'" -f (State))
  Key '{RIGHT}'
  [void](Wait-State 'home_edit_focus_bravo' { (FocusOf) -eq $b } 5)
  Check 'home_edit_media_invoked' (Invoke-Id 'home-edit-media') 'InvokePattern home-edit-media'
  Check 'home_edit_media_open' (WaitFor { (UiaName 'media-state') -ne '' } 10) ("media-state='{0}'" -f (UiaName 'media-state'))
  Start-Sleep -Milliseconds 600
  Shot '6_media'
  Focus-HomeDeck
  Key '{ESC}'
  [void](Wait-State 'home_edit_media_closed' { (UiaName 'media-state') -eq '' -and (EditOn) } 10)
  # Bare `y` (Search) is blocked in edit mode: neither Search nor Media opens.
  Key 'y'
  Start-Sleep -Milliseconds 800
  Check 'home_edit_y_blocked' ((UiaName 'media-state') -eq '' -and (UiaName 'search-state') -eq '' -and (EditOn)) ("media-state='{0}' search-state='{1}'" -f (UiaName 'media-state'), (UiaName 'search-state'))
  Check 'home_edit_page_peers_standard' ($null -ne (Find-Uia 'home-edit-add-page')) 'page peers shown in Standard edit mode'

  # Enter on Bravo picks it up (never launches), Esc cancels, Esc leaves.
  Start-Sleep -Milliseconds 500
  Key '{ENTER}'
  [void](Wait-State 'home_edit_enter_picks_bravo' { (State).Contains("picked=$b ") } 5)
  Key '{ESC}'
  [void](Wait-State 'home_edit_esc_cancels' { (State).Contains('picked=none') -and (EditOn) } 5)
  Key '{ESC}'
  [void](Wait-State 'home_edit_esc_leaves' { EditOff } 5)
  Start-Sleep -Milliseconds 1500
  Check 'home_edit_zero_launches' ((Launches) -eq $launches0) ("fixture launches {0} -> {1}" -f $launches0, (Launches))
  Check 'home_edit_zero_dispatch' ((Dispatches) -eq $dispatch0) ("launch_dispatch +{0}" -f ((Dispatches) - $dispatch0))
  $finalPages = PagesOf
  Shot '7_edit_off'

  # 6: relaunch keeps the order and pages; outside edit mode Enter launches once.
  Stop-HomeDeck
  Start-HomeDeck
  [void](Wait-State 'home_edit_relaunch_order' { (EditOff) -and (HomeOf) -eq ("0:{0}|15:{1}" -f $b, $a) } 30)
  Check 'home_edit_relaunch_pages' ((PagesOf) -eq $finalPages) ("pages={0} expected {1}" -f (PagesOf), $finalPages)
  Start-Sleep -Milliseconds 800
  Shot '8_relaunched'

  # 7: Home dock reveal strip. The dock idle-hides 2.5s after the last
  # input; the `dock-reveal-hit` peer (x slot 200) is shown only then.
  # Invoke reveals the dock (peer hidden again) with Home focus unchanged,
  # and the next idle hide brings the peer back. No launches.
  $revealFocus = FocusOf
  $revealLaunches = Launches
  $revealDispatch = Dispatches
  $revealEl = Wait-Uia 'dock-reveal-hit' 15
  Check 'dock_reveal_peer_shown_when_hidden' ($null -ne $revealEl) 'dock-reveal-hit present after the dock idle-hides'
  if ($null -ne $revealEl) {
    $revealName = ''
    try { $revealName = [string]$revealEl.Current.Name } catch { }
    Check 'dock_reveal_peer_name' ($revealName -eq 'Show tabs') ("Name='{0}'" -f $revealName)
  }
  Check 'dock_reveal_invoked' (Invoke-Id 'dock-reveal-hit' 5) 'InvokePattern dock-reveal-hit'
  Check 'dock_reveal_peer_hidden_after_invoke' (WaitFor { $null -eq (Find-Uia 'dock-reveal-hit') } 2) 'dock revealed (peer hidden) within 2s'
  Shot '9_dock_revealed'
  Check 'dock_reveal_focus_unchanged' ((FocusOf) -eq $revealFocus -and (EditOff)) ("focus '{0}' -> '{1}'" -f $revealFocus, (FocusOf))
  Check 'dock_reveal_peer_back_after_idle' ($null -ne (Wait-Uia 'dock-reveal-hit' 15)) 'dock-reveal-hit back after the next idle hide'
  Check 'dock_reveal_zero_launches' ((Launches) -eq $revealLaunches -and (Dispatches) -eq $revealDispatch) ("fixture launches +{0} launch_dispatch +{1}" -f ((Launches) - $revealLaunches), ((Dispatches) - $revealDispatch))
  if ($failures | Where-Object { $_ -like 'dock_reveal_*' }) { Dump-Diag 'dock_reveal' }

  Focus-HomeDeck
  Key '{RIGHT}'
  [void](Wait-State 'home_edit_relaunch_focus_bravo' { (FocusOf) -eq $b } 5)
  $launchesBefore = Launches
  $dispatchBefore = Dispatches
  $shell.SendKeys('{ENTER}')
  Check 'home_edit_launch_after' (WaitFor { (Launches) -ge $launchesBefore + 1 } 20) 'Bravo launched outside edit mode'
  Start-Sleep -Milliseconds 2500
  Check 'home_edit_launch_once' ((Launches) -eq $launchesBefore + 1 -and (Dispatches) -eq $dispatchBefore + 1) ("fixture launches +{0} launch_dispatch +{1}" -f ((Launches) - $launchesBefore), ((Dispatches) - $dispatchBefore))

  Check 'home_edit_no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  if ($proc) { Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  Get-Process EditGameAlpha, EditGameBravo, EditGameCharlie -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Start-Sleep -Milliseconds 500
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("HOME_EDIT_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Log 'HOME_EDIT_SMOKE PASS'
exit 0
