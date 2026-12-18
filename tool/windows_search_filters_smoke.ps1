# CI smoke for M87 "collections as Search results, store / platform
# filters". Drives the release build through UIA and the runner's bare-key
# hook, with HOMEDECK_STORES_FIXTURE_ONLY=1 and HOMEDECK_SKIP_FIRST_RUN=1:
#   1. Fresh profile; Start Menu fixture Alpha Kart / Bravo Kart and an Epic
#      manifest Moon Racer. Bare `p` then bare `e` import all three.
#   2. Library -> Native folder on Alpha: `collection-add`, `collection-new`,
#      "racing", {ENTER}: collection "Racing" holds Alpha. {ESC} to the root.
#   3. `search-open`, type "racing": `query=racing results=1 focused=Racing`.
#      {ESC} hides the keyboard. `search-result-activate` opens the Racing
#      folder (`library-folder-page` "Racing: ...", search-state gone,
#      trace `search_collection_open`). {ESC} brings Search back with the
#      same query and focused row (trace `search_collection_back`).
#   4. {BACKSPACE} x6: `mode=recent` ("racing" was recorded). The filter
#      peers show; `search-filter-clear` does not. `search-filter-next`:
#      `query= results=1 focused=Moon Racer ... mode=results filter=Epic`,
#      `search-filter-clear` shows; Invoke it: `mode=recent` again.
#   5. Chip row on keys: {UP} from the first recent row -> `chip=All`,
#      {RIGHT} -> `chip=Epic`, {ENTER} -> `filter=Epic chip=Epic` (no
#      launch_dispatch), {DOWN} leaves the chips, one {ESC} clears the
#      filter, the next {ESC} closes Search.
#   Persistence for the run (a new Search starts on the last filter) is
#   covered by test/ui/search_collections_filters_test.dart: with B
#   clearing first, only a launch or a pointer close leaves one set.
# Trace: `search_filter_set` / `search_filter_clear` once per change.
# WM_NULL probes (2s, SMTO_ABORTIFHUNG): zero hung. Screenshots land in
# smoke-search-filters\.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe')
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdSearchFilters {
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
# Trace lines containing $text.
function TraceCount([string]$text) {
  return @((Get-HdCompleteTrace -Path $trace -Window $hwnd) | Select-String -SimpleMatch $text).Count
}
$shots = Join-Path $PWD 'smoke-search-filters'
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
  if ([HdSearchFilters]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdSearchFilters]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdSearchFilters]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "search_filters_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdSearchFilters]::Children($hwnd))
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
# search-state starts with $prefix.
function Wait-Search([string]$label, [string]$prefix, [int]$timeoutSec = 10) {
  return (Wait-Name $label 'search-state' { param($n) $n.StartsWith($prefix) } "^'$prefix'" $timeoutSec)
}
# search-state ends with $suffix (the M80 / M87 tail).
function Wait-SearchEnd([string]$label, [string]$suffix, [int]$timeoutSec = 10) {
  return (Wait-Name $label 'search-state' { param($n) $n.EndsWith($suffix) } "...'$suffix'" $timeoutSec)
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


$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-search-filters'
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
  New-Item -ItemType Directory -Force -Path $scripts | Out-Null
  foreach ($game in 'Alpha Kart', 'Bravo Kart') {
    $slug = $game -replace ' ', ''
    $cmd = Join-Path $scripts "filters-$slug.cmd"
    [IO.File]::WriteAllText($cmd, "@echo off`r`n")
    $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT "$game.lnk"))
    $lnk.TargetPath = $cmd
    $lnk.WorkingDirectory = $scripts
    $lnk.WindowStyle = 7
    $lnk.Save()
  }
  $manifests = Join-Path $roots.HOMEDECK_EPIC_ROOT 'Manifests'
  New-Item -ItemType Directory -Force -Path $manifests | Out-Null
  [IO.File]::WriteAllText((Join-Path $manifests 'moonracer.item'),
    '{"AppName":"MoonRacer","DisplayName":"Moon Racer","CatalogNamespace":"nsmoon","CatalogItemId":"itemmoon"}')
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Start-HomeDeck

  [void](Wait-Uia 'library-open' 30)
  Start-Sleep 1
  Focus-HomeDeck
  $sw = [Diagnostics.Stopwatch]::StartNew()
  # Bare `p` scans the Start Menu, bare `e` Epic (`s` is Steam only).
  $shell.SendKeys('p')
  $imported = WaitFor { (AppCount) -ge 2 } 60
  Check 'filters_scan_p' $imported ("apps={0} after {1:N0}ms" -f (AppCount), $sw.ElapsedMilliseconds)
  Focus-HomeDeck
  $shell.SendKeys('e')
  $imported = WaitFor { (AppCount) -ge 3 } 60
  Check 'filters_scan_e' $imported ("apps={0} after {1:N0}ms" -f (AppCount), $sw.ElapsedMilliseconds)
  [void](Wait-State 'filters_collections_ready' 'count=0 names= ' 30)

  # 2: collection "Racing" holding Alpha.
  Check 'filters_library_open' (Invoke-Id 'library-open') 'InvokePattern'
  Check 'filters_folder_open' (Invoke-Id 'library-folder-open') 'InvokePattern'
  [void](Wait-Folder 'filters_folder_alpha' 'Alpha Kart' 15)
  Check 'filters_add_invoked' (Invoke-Id 'collection-add') 'InvokePattern'
  [void](Wait-Ui 'filters_picker_open' 'ui=picker row=new')
  Check 'filters_new_invoked' (Invoke-Id 'collection-new') 'InvokePattern'
  [void](Wait-Ui 'filters_name_open' 'ui=name key=done text=""')
  Focus-HomeDeck
  foreach ($k in 'r', 'a', 'c', 'i', 'n', 'g') { Key $k }
  [void](Wait-Ui 'filters_typed' 'ui=name key=done text="Racing"')
  Key '{ENTER}'
  [void](Wait-State 'filters_racing_created' 'count=1 names="Racing" ')
  [void](Wait-Ui 'filters_racing_closed' 'ui=none')
  Focus-HomeDeck
  Key '{ESC}'
  Check 'filters_back_to_root' (Wait-Gone 'library-folder-page' 10) 'Library root'

  # 3: the collection is a result; A opens it, B comes back.
  Check 'filters_search_open' (Invoke-Id 'search-open') 'InvokePattern'
  [void](Wait-Search 'filters_search_keyboard' 'query= ' 10)
  Focus-HomeDeck
  foreach ($k in 'r', 'a', 'c', 'i', 'n', 'g') { Key $k }
  [void](Wait-Search 'filters_collection_hit' 'query=racing results=1 focused=Racing keyboard=on')
  Key '{ESC}'
  [void](Wait-Search 'filters_keyboard_hidden' 'query=racing results=1 focused=Racing keyboard=off')
  Shot 'collection_result'
  $opens = TraceCount 'search_collection_open'
  $launches = TraceCount 'launch_dispatch '
  Check 'filters_activate_invoked' (Invoke-Id 'search-result-activate') 'InvokePattern'
  Check 'filters_search_hidden_in_collection' (Wait-Gone 'search-state' 10) 'search-state hidden while the collection is open'
  [void](Wait-Name 'filters_collection_page' 'library-folder-page' { param($n) $n.StartsWith('Racing: ') } 'Racing: ...' 10)
  Check 'filters_collection_open_trace' (WaitFor { (TraceCount 'search_collection_open') -eq $opens + 1 } 5) ("search_collection_open +{0}" -f ((TraceCount 'search_collection_open') - $opens))
  Shot 'collection_open'
  $backs = TraceCount 'search_collection_back'
  Focus-HomeDeck
  Key '{ESC}'
  [void](Wait-Name 'filters_collection_back' 'search-state' { param($n) $n -eq 'query=racing results=1 focused=Racing keyboard=off recent=1 mode=results' } 'query=racing ... recent=1 mode=results' 10)
  Check 'filters_collection_back_trace' ((TraceCount 'search_collection_back') -eq $backs + 1) ("search_collection_back +{0}" -f ((TraceCount 'search_collection_back') - $backs))
  Check 'filters_collection_no_launch' ((TraceCount 'launch_dispatch ') -eq $launches) 'no launch_dispatch for the collection round trip'

  # 4: filter peers; empty query + filter lists the store.
  foreach ($i in 1..6) { Key '{BACKSPACE}' }
  [void](Wait-SearchEnd 'filters_recent_mode' 'recent=1 mode=recent')
  Check 'filters_next_peer_shown' ($null -ne (Wait-Uia 'search-filter-next' 5)) 'search-filter-next while Search is open'
  Check 'filters_previous_peer_shown' ($null -ne (Find-Uia 'search-filter-previous')) 'search-filter-previous while Search is open'
  Check 'filters_clear_peer_hidden' ($null -eq (Find-Uia 'search-filter-clear')) 'no search-filter-clear without a filter'
  $sets = TraceCount 'search_filter_set '
  $clears = TraceCount 'search_filter_clear'
  Check 'filters_next_invoked' (Invoke-Id 'search-filter-next') 'InvokePattern'
  [void](Wait-Name 'filters_epic' 'search-state' { param($n) $n -eq 'query= results=1 focused=Moon Racer keyboard=off recent=1 mode=results filter=Epic' } 'query= results=1 focused=Moon Racer ... filter=Epic' 10)
  Check 'filters_set_trace' ((TraceCount 'search_filter_set ') -eq $sets + 1) ("search_filter_set +{0}" -f ((TraceCount 'search_filter_set ') - $sets))
  Shot 'filter_epic'
  Check 'filters_clear_peer_shown' ($null -ne (Wait-Uia 'search-filter-clear' 5)) 'search-filter-clear while filtered'
  Check 'filters_clear_invoked' (Invoke-Id 'search-filter-clear') 'InvokePattern'
  [void](Wait-SearchEnd 'filters_cleared' 'recent=1 mode=recent')
  Check 'filters_clear_trace' ((TraceCount 'search_filter_clear') -eq $clears + 1) ("search_filter_clear +{0}" -f ((TraceCount 'search_filter_clear') - $clears))
  Check 'filters_clear_peer_gone' (Wait-Gone 'search-filter-clear' 5) 'search-filter-clear hidden again'

  # 5: chip row on keys.
  Focus-HomeDeck
  Key '{UP}'
  [void](Wait-SearchEnd 'filters_chips_all' 'mode=recent chip=All')
  Key '{RIGHT}'
  [void](Wait-SearchEnd 'filters_chip_epic' 'mode=recent chip=Epic')
  Start-Sleep -Milliseconds 300
  $launches = TraceCount 'launch_dispatch '
  Key '{ENTER}'
  [void](Wait-SearchEnd 'filters_chip_picked' 'mode=results filter=Epic chip=Epic')
  Shot 'chips'
  Start-Sleep -Milliseconds 800
  Check 'filters_chip_no_launch' ((TraceCount 'launch_dispatch ') -eq $launches) 'Enter on a chip launches nothing'
  Key '{DOWN}'
  [void](Wait-SearchEnd 'filters_chips_left' 'mode=results filter=Epic')
  Key '{ESC}'
  [void](Wait-SearchEnd 'filters_b_clears' 'recent=1 mode=recent')
  Check 'filters_b_keeps_search' ($null -ne (Find-Uia 'search-state')) 'Search still open after the clearing B'
  Key '{ESC}'
  Check 'filters_b_closes' (Wait-Gone 'search-state' 10) 'second B closes Search'

  Check 'filters_no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  if ($proc) { Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("SEARCH_FILTERS_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Log 'SEARCH_FILTERS_SMOKE PASS'
exit 0
