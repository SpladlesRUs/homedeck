# CI smoke for M73 "Collections" (iiSU parity gap 8).
# Drives the release build through UIA and the runner's bare-key hook, with
# HOMEDECK_STORES_FIXTURE_ONLY=1 (only fixture roots are scanned) and
# HOMEDECK_SKIP_FIRST_RUN=1:
#   1. Fresh profile + a Start Menu fixture: Alpha Kart, Bravo Kart and
#      Charlie Kart, shortcuts to .cmd scripts that append to their own
#      marker file. Bare `p` imports them; `collections-state` reads
#      "count=0 names= " and collections.json does not exist yet. Names in
#      `collections-state` are always double-quoted ("Racing"|"Collection 1").
#   2. Library → Native folder on Alpha. Invoke `collection-add` (picker),
#      `collection-new` (name keyboard), SendKeys "racing" types through the
#      hook, {ENTER} on Done saves "Racing" holding Alpha.
#      Settings (`settings-open`) hides collections-state, collection-add
#      and collection-new; {ESC} brings them back.
#   3. {RIGHT} to Bravo, bare `-` opens the detail page, {RIGHT}{RIGHT} to
#      Add to collection, {ENTER} opens the picker; `collection-new` +
#      {ENTER} keeps the default "Collection 1" (with Bravo). {ESC} closes
#      the page.
#   4. {RIGHT} to Charlie, bare `=` opens the tile menu (`tile-menu-state`
#      row=none; {ENTER} there does nothing), {DOWN} walks to Add to
#      collection, {ENTER} opens the picker once (both Enters consumed by
#      the hook: one `enter_confirm target=tile_menu src=hook` trace each),
#      {DOWN} to Racing, {ENTER}:
#      Racing holds Alpha and Charlie. collections.json says so.
#   5. Relaunch: `collections-state` comes back from collections.json.
#   6. Library root: D-pad to the Racing folder (after the Native folder),
#      {ENTER} opens it on Alpha, {ENTER} launches Alpha exactly once
#      (native ShellExecute, the same launch path), {ESC} is back on Racing.
#   7. `collection-rename`: {BACKSPACE} x6 + "kart" + {ENTER} renames it.
#   8. `collection-delete` + {ENTER} deletes "Kart" once: no folder opens and
#      nothing launches; collections.json keeps only "Collection 1".
# WM_NULL probes (SendMessageTimeout 2s, SMTO_ABORTIFHUNG) run after every
# key and poll, except for 4s after each launch: zero hung probes.
# Screenshots land in smoke-collections\.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe')
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdCollections {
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
$collectionsFile = Join-Path $profileDir 'collections.json'
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
# Enters the runner's hook consumed for the tile menu (one confirm each).
function MenuEnters() {
  if (-not (Test-Path $trace)) { return 0 }
  return @(Select-String -Path $trace -SimpleMatch 'enter_confirm target=tile_menu src=hook').Count
}
$shots = Join-Path $PWD 'smoke-collections'
New-Item -ItemType Directory -Force -Path $shots | Out-Null
$failures = New-Object System.Collections.Generic.List[string]
$script:probes = 0
$script:hung = 0
$script:probeQuietUntil = [DateTime]::MinValue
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
function CollectionsJson() {
  if (-not (Test-Path $collectionsFile)) { return $null }
  try { return (Get-Content $collectionsFile -Raw | ConvertFrom-Json) } catch { return $null }
}
# "Racing=2,Collection 1=1" from collections.json.
function SavedCollections() {
  $j = CollectionsJson
  if ($null -eq $j) { return '<none>' }
  return ((@($j.collections) | ForEach-Object { "{0}={1}" -f $_.name, @($_.games).Count }) -join ',')
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  if ((Get-Date) -lt $script:probeQuietUntil) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdCollections]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
    $script:hung++
    Log ("  HUNG WM_NULL probe #{0}" -f $script:probes)
  }
}
function WaitFor([scriptblock]$cond, [int]$timeoutSec) {
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    if (& $cond) { return $true }
    Probe
    Start-Sleep -Milliseconds 150
  }
  return [bool](& $cond)
}
function Focus-HomeDeck() {
  for ($i = 0; $i -lt 5; $i++) {
    [void][HdCollections]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdCollections]::GetForegroundWindow() -eq $hwnd) { return }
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
function Wait-Gone([string]$automationId, [int]$timeoutSec) {
  return (WaitFor { $null -eq (Find-Uia $automationId) } $timeoutSec)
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
    $bmp.Save((Join-Path $shots "collections_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdCollections]::Children($hwnd))
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 50 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
  } catch { Log "  uia dump failed: $_" }
  Shot "diag_$label"
}
function Wait-Name([string]$label, [string]$automationId, [scriptblock]$match, [string]$expected, [int]$timeoutSec = 10) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ok = WaitFor { & $match (UiaName $automationId) } $timeoutSec
  Check $label $ok ("after {0:N0}ms {1}='{2}' expected {3}" -f $sw.ElapsedMilliseconds, $automationId, (UiaName $automationId), $expected)
  if (-not $ok) { Dump-Diag $label }
  return $ok
}
# collections-state starts with $prefix.
function Wait-State([string]$label, [string]$prefix, [int]$timeoutSec = 10) {
  return (Wait-Name $label 'collections-state' { param($n) $n.StartsWith($prefix) } "^'$prefix'" $timeoutSec)
}
# collections-state ends with $suffix (the open sheet).
function Wait-Ui([string]$label, [string]$suffix, [int]$timeoutSec = 10) {
  return (Wait-Name $label 'collections-state' { param($n) $n.EndsWith($suffix) } "...'$suffix'" $timeoutSec)
}
function Wait-Folder([string]$label, [string]$focused, [int]$timeoutSec = 10) {
  return (Wait-Name $label 'library-folder-page' { param($n) $n.EndsWith("focused $focused") } "focused $focused" $timeoutSec)
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
# Past the 450 ms guard that drops late copies of the press that opened a
# sheet.
function After-Open() { Start-Sleep -Milliseconds 700 }
function Quiet-Launch() { $script:probeQuietUntil = (Get-Date).AddSeconds(4) }
function Plays([string]$game) {
  $marker = Join-Path $markers "$game.txt"
  if (-not (Test-Path $marker)) { return 0 }
  return @(Get-Content $marker | Where-Object { $_ -match 'played' }).Count
}
function PlayCounts() { return ("alpha={0} bravo={1} charlie={2}" -f (Plays 'AlphaKart'), (Plays 'BravoKart'), (Plays 'CharlieKart')) }

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-collections'
$markers = Join-Path $fixtureRoot 'markers'
$roots = [ordered]@{
  HOMEDECK_EPIC_ROOT       = (Join-Path $fixtureRoot 'epic')
  HOMEDECK_STEAM_ROOT      = (Join-Path $fixtureRoot 'steam')
  HOMEDECK_START_MENU_ROOT = (Join-Path $fixtureRoot 'startmenu')
  HOMEDECK_ROM_ROOT        = (Join-Path $fixtureRoot 'roms')
  HOMEDECK_GOG_ROOT        = (Join-Path $fixtureRoot 'gog')
  HOMEDECK_UBISOFT_ROOT    = (Join-Path $fixtureRoot 'ubisoft')
  HOMEDECK_EA_ROOT         = (Join-Path $fixtureRoot 'ea')
  HOMEDECK_BATTLENET_ROOT  = (Join-Path $fixtureRoot 'battlenet')
  HOMEDECK_XBOX_ROOT       = (Join-Path $fixtureRoot 'xbox')
  HOMEDECK_STORES_FIXTURE_ONLY = '1'
  HOMEDECK_SKIP_FIRST_RUN  = '1'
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

try {
  # 1: fixture + fresh profile.
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -notin 'HOMEDECK_STORES_FIXTURE_ONLY', 'HOMEDECK_SKIP_FIRST_RUN') {
      New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null
    }
  }
  $scripts = Join-Path $fixtureRoot 'scripts'
  New-Item -ItemType Directory -Force -Path $scripts, $markers | Out-Null
  foreach ($game in 'Alpha Kart', 'Bravo Kart', 'Charlie Kart') {
    $slug = $game -replace ' ', ''
    $cmd = Join-Path $scripts "collections-$slug.cmd"
    [IO.File]::WriteAllText($cmd, ("@echo played>>`"{0}`"`r`n" -f (Join-Path $markers "$slug.txt")))
    $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT "$game.lnk"))
    $lnk.TargetPath = $cmd
    $lnk.WorkingDirectory = $scripts
    $lnk.WindowStyle = 7
    $lnk.Save()
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Start-HomeDeck

  [void](Wait-Uia 'library-open' 30)
  Start-Sleep 1
  Check 'collections_state_hidden_when_empty' ($null -eq (Find-Uia 'collections-state')) 'no collections-state on an empty library'
  Focus-HomeDeck
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $shell.SendKeys('p')
  $imported = WaitFor { (AppCount) -ge 3 } 60
  Check 'collections_scan_p' $imported ("apps={0} after {1:N0}ms" -f (AppCount), $sw.ElapsedMilliseconds)
  [void](Wait-State 'collections_state_zero' 'count=0 names= ' 20)
  Check 'collections_no_file_before_edit' (-not (Test-Path $collectionsFile)) 'collections.json not written before the first edit'

  # 2: Add to collection → New collection → type "racing" → Done.
  Check 'collections_library_open' (Invoke-Id 'library-open') 'InvokePattern'
  Check 'collections_folder_open' (Invoke-Id 'library-folder-open') 'InvokePattern'
  [void](Wait-Folder 'collections_folder_alpha' 'Alpha Kart' 15)
  Check 'collections_add_invoked' (Invoke-Id 'collection-add') 'InvokePattern'
  [void](Wait-Ui 'collections_picker_open' 'ui=picker row=new')
  Check 'collections_confirm_peer_shown' ($null -ne (Wait-Uia 'collection-confirm' 5)) 'collection-confirm while a sheet is open'
  Check 'collections_new_invoked' (Invoke-Id 'collection-new') 'InvokePattern'
  [void](Wait-Ui 'collections_name_open' 'ui=name key=done text=""')
  Shot 'name_keyboard'
  Focus-HomeDeck
  $before = AppCount
  foreach ($k in 'r', 'a', 'c', 'i', 'n', 'g') { Key $k }
  [void](Wait-Ui 'collections_typed' 'ui=name key=done text="Racing"')
  Check 'collections_typing_no_scan' ((AppCount) -eq $before) ("apps={0} (was {1})" -f (AppCount), $before)
  Key '{ENTER}'
  [void](Wait-State 'collections_racing_created' 'count=1 names="Racing" ')
  [void](Wait-Ui 'collections_racing_closed' 'ui=none')
  Check 'collections_confirm_peer_hidden' (Wait-Gone 'collection-confirm' 5) 'collection-confirm hidden at rest'
  [void](Wait-Folder 'collections_focus_kept' 'Alpha Kart')

  # 2b: Settings hides every collection peer (the M66 Settings tree stays
  # as it is without collections); Esc brings them back.
  Check 'collections_settings_invoked' (Invoke-Id 'settings-open') 'InvokePattern'
  [void](Wait-Gone 'settings-open' 10)
  $hidden = WaitFor { ($null -eq (Find-Uia 'collections-state')) -and ($null -eq (Find-Uia 'collection-add')) -and ($null -eq (Find-Uia 'collection-new')) } 5
  Check 'collections_peers_hidden_under_settings' $hidden 'collections-state / collection-add / collection-new absent while Settings is open'
  Focus-HomeDeck
  Key '{ESC}'
  [void](Wait-Uia 'settings-open' 10)
  Check 'collections_peers_back_after_settings' (($null -ne (Wait-Uia 'collections-state' 5)) -and ($null -ne (Wait-Uia 'collection-add' 5))) 'collections-state and collection-add back after Esc'
  [void](Wait-Folder 'collections_settings_focus_kept' 'Alpha Kart')

  # 3: detail page → Add to collection → New collection → default name.
  Focus-HomeDeck
  Key '{RIGHT}'
  [void](Wait-Folder 'collections_folder_bravo' 'Bravo Kart')
  Key '-'
  [void](Wait-Name 'collections_detail_open' 'game-detail-state' { param($n) $n.StartsWith('game=Bravo Kart ') } 'game=Bravo Kart')
  Key '{RIGHT}'
  Key '{RIGHT}'
  Key '{ENTER}'
  [void](Wait-Ui 'collections_detail_picker' 'ui=picker row=new')
  Shot 'picker_over_detail'
  Check 'collections_detail_new_invoked' (Invoke-Id 'collection-new') 'InvokePattern'
  [void](Wait-Ui 'collections_detail_name' 'ui=name key=done text=""')
  After-Open
  Focus-HomeDeck
  Key '{ENTER}'
  [void](Wait-State 'collections_default_created' 'count=2 names="Racing"|"Collection 1" ')
  Check 'collections_detail_still_open' ((UiaName 'game-detail-state').StartsWith('game=Bravo Kart ')) ("game-detail-state='{0}'" -f (UiaName 'game-detail-state'))
  Key '{ESC}'
  Check 'collections_detail_closed' (Wait-Gone 'game-detail-state' 10) 'detail page closed'
  [void](Wait-Folder 'collections_back_on_bravo' 'Bravo Kart')

  # 4: Charlie → Racing through the picker.
  Focus-HomeDeck
  Key '{RIGHT}'
  [void](Wait-Folder 'collections_folder_charlie' 'Charlie Kart')
  # Through the tile menu on the D-pad alone.
  Key '='
  [void](Wait-Name 'collections_menu_open' 'tile-menu-state' { param($n) $n.StartsWith('row=none ') } 'row=none' 10)
  Shot 'tile_menu'
  $menuEnters = MenuEnters
  Key '{ENTER}'
  Start-Sleep -Milliseconds 300
  # Ally FAIL @ 8285bcb: the hook let Enter through to Flutter, which had no
  # focused node on the Ally, so the row never ran. The hook owns it now.
  Check 'collections_menu_enter_hook_no_row' ((MenuEnters) -eq $menuEnters + 1) ("hook tile-menu confirms +{0}" -f ((MenuEnters) - $menuEnters))
  Check 'collections_menu_enter_no_row' ((UiaName 'tile-menu-state').StartsWith('row=none ') -and ($null -eq (Find-Uia 'collection-confirm'))) ("tile-menu-state='{0}'" -f (UiaName 'tile-menu-state'))
  Check 'collections_peers_hidden_under_menu' (($null -eq (Find-Uia 'collections-state')) -and ($null -eq (Find-Uia 'collection-add')) -and ($null -eq (Find-Uia 'collection-new'))) 'collections-state / collection-add / collection-new absent while the tile menu is open'
  $onRow = $false
  foreach ($i in 1..30) {
    Key '{DOWN}'
    if ((UiaName 'tile-menu-state').StartsWith('row=menu-add-to-collection ')) { $onRow = $true; break }
  }
  Check 'collections_menu_dpad_row' $onRow ("tile-menu-state='{0}'" -f (UiaName 'tile-menu-state'))
  Shot 'tile_menu_row'
  $menuEnters = MenuEnters
  Key '{ENTER}'
  [void](Wait-Ui 'collections_charlie_picker' 'ui=picker row=new')
  Check 'collections_menu_enter_hook_row' ((MenuEnters) -eq $menuEnters + 1) ("hook tile-menu confirms +{0}" -f ((MenuEnters) - $menuEnters))
  Check 'collections_menu_closed' (Wait-Gone 'tile-menu-state' 5) 'tile-menu-state hidden once the picker opens'
  Start-Sleep -Milliseconds 600
  Check 'collections_menu_enter_once' ((UiaName 'collections-state').EndsWith('ui=picker row=new')) ("collections-state='{0}'" -f (UiaName 'collections-state'))
  Focus-HomeDeck
  Key '{DOWN}'
  [void](Wait-Ui 'collections_picker_racing' 'ui=picker row="Racing"')
  After-Open
  Key '{ENTER}'
  [void](Wait-Ui 'collections_picker_closed' 'ui=none')
  $saved = WaitFor { (SavedCollections) -eq 'Racing=2,Collection 1=1' } 10
  Check 'collections_json_saved' $saved ("collections.json: {0}" -f (SavedCollections))
  Check 'collections_no_launch_while_editing' ((Plays 'AlphaKart') + (Plays 'BravoKart') + (Plays 'CharlieKart') -eq 0) (PlayCounts)

  # 5: persistence across a relaunch.
  Stop-Process -Id $proc.Id -Force
  Start-Sleep -Seconds 1
  Start-HomeDeck
  [void](Wait-Uia 'library-open' 30)
  [void](Wait-State 'collections_persisted' 'count=2 names="Racing"|"Collection 1" ' 30)
  Shot 'relaunch'

  # 6: open Racing from the Library root; A launches once; B back.
  Check 'collections_relaunch_library_open' (Invoke-Id 'library-open') 'InvokePattern'
  Focus-HomeDeck
  $onRacing = $false
  foreach ($i in 1..6) {
    if ((UiaName 'collections-state').Contains('focused="Racing" items=2')) { $onRacing = $true; break }
    Key '{RIGHT}'
    $onRacing = WaitFor { (UiaName 'collections-state').Contains('focused="Racing" items=2') } 2
    if ($onRacing) { break }
  }
  Check 'collections_root_focus_racing' $onRacing ("collections-state='{0}'" -f (UiaName 'collections-state'))
  Check 'collections_rename_peer_shown' ($null -ne (Wait-Uia 'collection-rename' 5)) 'collection-rename on a focused collection'
  Shot 'root_racing'
  Key '{ENTER}'
  [void](Wait-Folder 'collections_racing_open' 'Alpha Kart' 15)
  Check 'collections_racing_page' ((UiaName 'library-folder-page').StartsWith('Racing: page 1 of 1, games 1-2 of 2')) ("library-folder-page='{0}'" -f (UiaName 'library-folder-page'))
  Check 'collections_remove_peer_shown' ($null -ne (Wait-Uia 'collection-remove' 5)) 'collection-remove inside a collection'
  Start-Sleep -Milliseconds 600
  Focus-HomeDeck
  Quiet-Launch
  Key '{ENTER}'
  Check 'collections_launch_alpha' (WaitFor { (Plays 'AlphaKart') -ge 1 } 15) (PlayCounts)
  Start-Sleep -Milliseconds 2000
  Check 'collections_launch_once' ((Plays 'AlphaKart') -eq 1 -and (Plays 'BravoKart') -eq 0 -and (Plays 'CharlieKart') -eq 0) (PlayCounts)
  Focus-HomeDeck
  Key '{ESC}'
  Check 'collections_b_back_to_root' (Wait-Gone 'library-folder-page' 10) 'Library root'
  [void](Wait-Name 'collections_b_same_tile' 'collections-state' { param($n) $n.Contains('focused="Racing" items=2') } 'focused=Racing')

  # 7: rename on the keyboard.
  Check 'collections_rename_invoked' (Invoke-Id 'collection-rename') 'InvokePattern'
  [void](Wait-Ui 'collections_rename_open' 'ui=name key=done text="Racing"')
  Focus-HomeDeck
  foreach ($i in 1..6) { Key '{BACKSPACE}' }
  foreach ($k in 'k', 'a', 'r', 't') { Key $k }
  [void](Wait-Ui 'collections_rename_typed' 'ui=name key=done text="Kart"')
  Key '{ENTER}'
  [void](Wait-State 'collections_renamed' 'count=2 names="Kart"|"Collection 1" focused="Kart" items=2 ui=none')

  # 8: delete, one Enter.
  Check 'collections_delete_invoked' (Invoke-Id 'collection-delete') 'InvokePattern'
  [void](Wait-Ui 'collections_delete_confirm' 'ui=delete name="Kart"')
  Shot 'delete_confirm'
  After-Open
  Focus-HomeDeck
  $plays = PlayCounts
  Key '{ENTER}'
  [void](Wait-State 'collections_deleted' 'count=1 names="Collection 1" ')
  Start-Sleep -Milliseconds 1500
  Check 'collections_delete_no_folder_open' ($null -eq (Find-Uia 'library-folder-page')) 'no folder opened by a late Enter'
  Check 'collections_delete_no_launch' ((PlayCounts) -eq $plays) (PlayCounts)
  $saved = WaitFor { (SavedCollections) -eq 'Collection 1=1' } 10
  Check 'collections_json_after_delete' $saved ("collections.json: {0}" -f (SavedCollections))
  Check 'collections_games_stay' ((AppCount) -ge 3) ("apps={0}" -f (AppCount))

  Check 'collections_no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  if ($proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("COLLECTIONS_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'COLLECTIONS_SMOKE PASS'
exit 0
