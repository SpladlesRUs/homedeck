# CI smoke for M70 "Global Search with D-pad and on-screen keyboard" and
# M80 "fuzzy search + recent searches".
# Drives the release build through UIA (same as the Ally harness) and the
# runner's bare-key hook (SendKeys arrows, Enter, Esc, `-`, letters):
#   1. Fresh profile + a HOMEDECK_START_MENU_ROOT fixture: Moon Kart, Moon
#      Kart Turbo, Sun Kart and (M80) Thronefall, shortcuts to .cmd scripts
#      that append to
#      their own marker file. `search-open` shows on the empty Home; bare
#      `p` imports the games. Library → Native folder → {RIGHT}{RIGHT} to
#      Sun Kart.
#   2. Invoke `search-open`: the on-screen keyboard is up (`keyboard=on
#      key=q`). Type "moon" on it with arrows + Enter only (the D-pad path):
#      "query=moon results=2 focused=Moon Kart". {ESC} hides the keyboard,
#      {DOWN} focuses Moon Kart Turbo, {ENTER} launches exactly Moon Kart
#      Turbo once; Search closes and folder focus is back on Sun Kart
#      ({ENTER} there launches Sun Kart, so the runner mirror came back).
#   3. B: `search-open`, {ESC} hides the keyboard, {ESC} closes Search,
#      focus still on Sun Kart.
#   4. Physical typing: bare `y`, SendKeys "sun karx{BACKSPACE}t" types
#      (s / u / n / a / r / t never scan, add or open panels; the app count
#      and the Open dialog say so); `search-result-activate` launches Sun
#      Kart once.
#   5. Folder: back to the Library root, `y`, "native", {ENTER} opens the
#      Native folder focused on Moon Kart.
#   6. `-` on a result opens the M68 detail page for it; {ESC} returns to
#      Search, {ESC} closes it.
#   7. M80: `y` opens on the recent list (`mode=recent`, newest first:
#      turbo, native, sun kart, moon). Misspellings typed through the hook
#      ("trubo", "thronfall") put the right game first; {ENTER} launches
#      Thronefall once. Reopen: "thronfall" is the first recent row;
#      `search-recent-remove` drops it (search_history.json too), {DOWN}
#      {ENTER} re-runs "native" without launching, `search-recent-next` /
#      `-run` re-run "sun kart", {ESC} closes.
#   8. -Layouts only (CI passes it): Spanish / French / Polish layouts typed
#      with real VK codes through the hook (see Run-LayoutStep).
# A connected controller (Ally) makes bare `y` open the on-screen keyboard;
# Open-SearchY hides it with {ESC} so the same steps run on CI and handhelds.
# `search-state` gains ` recent=<n> mode=<recent|results>` after the M70
# slots; M70 checks read it without that tail (SearchCore).
# WM_NULL probes (SendMessageTimeout 2s, SMTO_ABORTIFHUNG) run after every
# key and poll, except for 4s after each launch: zero hung probes.
# Screenshots land in smoke-search\.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  # M80 step 8: type through real Spanish / French / Polish (programmer)
  # layouts. Loads them for the run and unloads the ones it added; off by
  # default so a handheld's layout list is never touched unless asked.
  [switch]$Layouts
)
$ErrorActionPreference = 'Stop'
# M69: fresh profiles must land on the empty Library, not first-run setup.
$env:HOMEDECK_SKIP_FIRST_RUN = '1'
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdSearch {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr FindWindow(string c, string t);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern IntPtr LoadKeyboardLayout(string klid, uint flags);
  [DllImport("user32.dll")] public static extern bool UnloadKeyboardLayout(IntPtr hkl);
  [DllImport("user32.dll")] public static extern int GetKeyboardLayoutList(int n, IntPtr[] list);
  [DllImport("user32.dll")] public static extern IntPtr GetKeyboardLayout(uint thread);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, IntPtr pid);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern uint MapVirtualKeyEx(uint code, uint type, IntPtr hkl);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
  public static IntPtr[] Layouts() { int n = GetKeyboardLayoutList(0, null); var l = new IntPtr[n]; GetKeyboardLayoutList(n, l); return l; }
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
$shots = Join-Path $PWD 'smoke-search'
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
# Finished bare-key imports (lib/core/scan_trace.dart). library.json has the
# apps before the import returns, and its completion focuses the first game
# (opening that folder if the Library is up), so navigate after this moves.
function ScanEnds([string]$label) {
  $t = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
  if (-not (Test-Path $t)) { return 0 }
  return @(Select-String -Path $t -SimpleMatch "scan_end $label ").Count
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  if ((Get-Date) -lt $script:probeQuietUntil) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdSearch]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdSearch]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdSearch]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "search_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdSearch]::Children($hwnd))
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 40 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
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
# `search-state` without the M80 ` recent=<n> mode=<m>` tail.
function SearchCore() {
  return ((UiaName 'search-state') -replace ' recent=\d+ mode=(recent|results)$', '')
}
function Wait-State([string]$label, [string]$prefix, [int]$timeoutSec = 10) {
  return (Wait-Name $label 'search-state' { param($n) $n.StartsWith($prefix) } "^'$prefix'" $timeoutSec)
}
# Bare `y` opens Search. With a controller connected (the Ally) the
# on-screen keyboard comes up too (`keyboard=on`); {ESC} hides it so every
# step below types with bare keys from the same `keyboard=off` state on CI
# and on a handheld.
$script:controller = $false
function Open-SearchY([string]$label) {
  Key 'y'
  [void](Wait-State $label 'query= results=')
  if ((SearchCore) -match ' keyboard=on') {
    if (-not $script:controller) { Log '  controller connected: bare y opens the on-screen keyboard; {ESC} hides it' }
    $script:controller = $true
    Key '{ESC}'
    $ok = WaitFor { (SearchCore).EndsWith('keyboard=off') } 5
    Check "${label}_keyboard_hidden" $ok ("state='{0}'" -f (UiaName 'search-state'))
  }
}
function Wait-Folder([string]$label, [string]$focused, [int]$timeoutSec = 10) {
  return (Wait-Name $label 'library-folder-page' { param($n) $n.EndsWith("focused $focused") } "focused $focused" $timeoutSec)
}
function Wait-Closed([string]$label) {
  $ok = Wait-Gone 'search-state' 10
  Check $label $ok 'search-state / activate / back hidden'
  if ($ok) {
    Check "${label}_buttons_hidden" ($null -eq (Find-Uia 'search-result-activate') -and $null -eq (Find-Uia 'search-back')) 'search peers gone'
  } else { Dump-Diag $label }
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
function Start-HomeDeck() {
  $script:hwnd = [IntPtr]::Zero
  $script:proc = Start-Process $Exe -PassThru
  $deadline = (Get-Date).AddSeconds(60)
  while ((Get-Date) -lt $deadline -and $script:hwnd -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 250
    $script:proc.Refresh()
    $script:hwnd = $script:proc.MainWindowHandle
  }
  if ($script:hwnd -eq [IntPtr]::Zero) { throw 'HomeDeck window never appeared' }
}
function Quiet-Launch() { $script:probeQuietUntil = (Get-Date).AddSeconds(4) }
function Plays([string]$game) {
  $marker = Join-Path $markers "$game.txt"
  if (-not (Test-Path $marker)) { return 0 }
  return @(Get-Content $marker | Where-Object { $_ -match 'played' }).Count
}
function PlayCounts() { return ("moon={0} turbo={1} sun={2} throne={3}" -f (Plays 'MoonKart'), (Plays 'MoonKartTurbo'), (Plays 'SunKart'), (Plays 'Thronefall')) }
function HistoryJson() {
  $f = Join-Path $profileDir 'search_history.json'
  if (-not (Test-Path $f)) { return '' }
  try { return (Get-Content $f -Raw) } catch { return '' }
}

# On-screen keyboard layout (SearchKeys.rows in lib/core/global_search.dart;
# the M80 accent row 5 is not typed here).
$oskRows = @('1234567890', 'qwertyuiop', 'asdfghjkl', 'zxcvbnm')
$oskBottom = @('space', 'back', 'clear', 'done')
function Osk-Pos([string]$k) {
  $i = [Array]::IndexOf($oskBottom, $k)
  if ($i -ge 0) { return @(4, $i) }
  for ($r = 0; $r -lt $oskRows.Count; $r++) {
    $c = $oskRows[$r].IndexOf($k)
    if ($c -ge 0) { return @($r, $c) }
  }
  return $null
}
function Osk-Key() {
  if ((SearchCore) -match ' key=(\S+)$') { return $Matches[1] }
  return ''
}
# One D-pad / A press; waits for search-state to change.
function Osk-Step([string]$keys) {
  $before = UiaName 'search-state'
  $shell.SendKeys($keys)
  $ok = WaitFor { (UiaName 'search-state') -ne $before } 5
  Probe
  if (-not $ok) { Log ("  warn: search-state unchanged after {0}: '{1}'" -f $keys, $before) }
  return $ok
}
# Types $text with arrows + Enter only: rows first, then along the row.
function Type-Osk([string]$text) {
  foreach ($ch in $text.ToCharArray()) {
    $k = if ($ch -eq ' ') { 'space' } else { [string]$ch }
    $target = Osk-Pos $k
    for ($i = 0; $i -lt 12; $i++) {
      $at = Osk-Pos (Osk-Key)
      if ($null -eq $at -or $at[0] -eq $target[0]) { break }
      if ($at[0] -lt $target[0]) { [void](Osk-Step '{DOWN}') } else { [void](Osk-Step '{UP}') }
    }
    for ($i = 0; $i -lt 12; $i++) {
      $at = Osk-Pos (Osk-Key)
      if ($null -eq $at -or $at[1] -eq $target[1]) { break }
      if ($at[1] -lt $target[1]) { [void](Osk-Step '{RIGHT}') } else { [void](Osk-Step '{LEFT}') }
    }
    if ((Osk-Key) -ne $k) { Log ("  warn: keyboard cursor on '{0}', wanted '{1}'" -f (Osk-Key), $k) }
    [void](Osk-Step '{ENTER}')
  }
}

$script:loadedLayouts = @()
$script:homeLayout = [IntPtr]::Zero
function HomeLayout() { return [HdSearch]::GetKeyboardLayout([HdSearch]::GetWindowThreadProcessId($hwnd, [IntPtr]::Zero)) }
function Use-Layout([string]$klid) {
  $before = [HdSearch]::Layouts()
  $hkl = [HdSearch]::LoadKeyboardLayout($klid, 0)
  if ($hkl -eq [IntPtr]::Zero) { return [IntPtr]::Zero }
  if ($before -notcontains $hkl) { $script:loadedLayouts += $hkl }
  [void][HdSearch]::PostMessage($hwnd, 0x0050, [IntPtr]::Zero, $hkl)  # WM_INPUTLANGCHANGEREQUEST
  [void](WaitFor { (HomeLayout) -eq $hkl } 5)
  return $hkl
}
function Restore-Layouts() {
  if ($script:homeLayout -ne [IntPtr]::Zero -and $hwnd -ne [IntPtr]::Zero) {
    [void][HdSearch]::PostMessage($hwnd, 0x0050, [IntPtr]::Zero, $script:homeLayout)
    [void](WaitFor { (HomeLayout) -eq $script:homeLayout } 5)
  }
  foreach ($hkl in $script:loadedLayouts) { [void][HdSearch]::UnloadKeyboardLayout($hkl) }
  $script:loadedLayouts = @()
}
# One key press in HomeDeck's current layout; $mods: 'shift', 'altgr'.
function Press([int]$vk, [string]$mods = '') {
  $hkl = HomeLayout
  $scan = [byte]([HdSearch]::MapVirtualKeyEx([uint32]$vk, 0, $hkl) -band 0xFF)
  if ($mods -eq 'shift') { [HdSearch]::keybd_event(0x10, 0x2A, 0, [UIntPtr]::Zero) }
  if ($mods -eq 'altgr') { [HdSearch]::keybd_event(0xA5, 0x38, 1, [UIntPtr]::Zero) }
  [HdSearch]::keybd_event([byte]$vk, $scan, 0, [UIntPtr]::Zero)
  [HdSearch]::keybd_event([byte]$vk, $scan, 2, [UIntPtr]::Zero)
  if ($mods -eq 'altgr') { [HdSearch]::keybd_event(0xA5, 0x38, 3, [UIntPtr]::Zero) }
  if ($mods -eq 'shift') { [HdSearch]::keybd_event(0x10, 0x2A, 2, [UIntPtr]::Zero) }
  Start-Sleep -Milliseconds 250
  Probe
}
function Clear-Query() {
  for ($i = 0; $i -lt 6 -and -not (SearchCore).StartsWith('query= '); $i++) { Key '{BACKSPACE}' }
}
# Types $keys (@(vk, mods) pairs) and expects query=$expected.
function Layout-Case([string]$label, [string]$klid, [object[]]$keys, [string]$expected) {
  Focus-HomeDeck
  $hkl = Use-Layout $klid
  if ($hkl -eq [IntPtr]::Zero) { Check $label $false "layout $klid could not be loaded"; return }
  Clear-Query
  foreach ($k in $keys) { Press $k[0] $k[1] }
  $ok = WaitFor { (SearchCore).StartsWith("query=$expected ") } 5
  $codes = (((SearchCore) -replace '^query=(.*?) results=.*$', '$1').ToCharArray() | ForEach-Object { 'U+{0:X4}' -f [int]$_ }) -join ' '
  Check $label $ok ("layout={0} hkl=0x{1:X} query chars: {2}" -f $klid, [int64]$hkl, $codes)
  Clear-Query
}
function Run-LayoutStep() {
  $script:homeLayout = HomeLayout
  try {
    Focus-HomeDeck
    Open-SearchY 'search_layout_open'
    $c = { param($n) [string][char]$n }
    Layout-Case 'search_layout_es_ntilde' '0000040A' @(,@(0xC0, '')) (& $c 0x00F1)
    Layout-Case 'search_layout_es_dead_acute' '0000040A' @(@(0xDE, ''), @(0x41, '')) (& $c 0x00E1)
    Layout-Case 'search_layout_fr_e_acute' '0000040C' @(,@(0x32, '')) (& $c 0x00E9)
    Layout-Case 'search_layout_fr_shift_digit' '0000040C' @(,@(0x32, 'shift')) '2'
    Layout-Case 'search_layout_fr_dead_circumflex' '0000040C' @(@(0xDD, ''), @(0x45, '')) (& $c 0x00EA)
    Layout-Case 'search_layout_fr_c_cedilla' '0000040C' @(,@(0x39, '')) (& $c 0x00E7)
    Layout-Case 'search_layout_pl_altgr' '00000415' @(,@(0x41, 'altgr')) (& $c 0x0105)
    Check 'search_layout_no_scan_or_add' ((AppCount) -eq $apps -and [HdSearch]::FindWindow('#32770', 'Open') -eq [IntPtr]::Zero) ("apps={0}" -f (AppCount))
    Key '{ESC}'
    Wait-Closed 'search_layout_closed'
  } finally {
    Restore-Layouts
  }
}

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-search'
$markers = Join-Path $fixtureRoot 'markers'
try {
  # 1: fixture + fresh profile.
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
  $programs = Join-Path $fixtureRoot 'Programs'
  $scripts = Join-Path $fixtureRoot 'scripts'
  New-Item -ItemType Directory -Force -Path $programs, $scripts, $markers | Out-Null
  foreach ($game in 'Moon Kart', 'Moon Kart Turbo', 'Sun Kart', 'Thronefall') {
    $slug = $game -replace ' ', ''
    $cmd = Join-Path $scripts "search-$slug.cmd"
    [IO.File]::WriteAllText($cmd, ("@echo played>>`"{0}`"`r`n" -f (Join-Path $markers "$slug.txt")))
    $lnk = $shell.CreateShortcut((Join-Path $programs "$game.lnk"))
    $lnk.TargetPath = $cmd
    $lnk.WorkingDirectory = $scripts
    $lnk.WindowStyle = 7
    $lnk.Save()
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  $env:HOMEDECK_START_MENU_ROOT = $programs
  Start-HomeDeck
  Remove-Item Env:HOMEDECK_START_MENU_ROOT

  $tab = Wait-Uia 'library-open' 30
  Check 'search_library_open_found' ($null -ne $tab) 'AutomationId library-open on Home'
  Check 'search_open_on_empty_home' ($null -ne (Wait-Uia 'search-open' 10)) 'search-open while nothing is open'
  Check 'search_state_hidden_at_rest' ($null -eq (Find-Uia 'search-state')) 'no search-state while Search is closed'

  Focus-HomeDeck
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ends0 = ScanEnds 'start_menu'
  $shell.SendKeys('p')
  $imported = WaitFor { (AppCount) -ge 4 -and (ScanEnds 'start_menu') -gt $ends0 } 60
  Check 'search_scan_p' $imported ("apps={0} after {1:N0}ms" -f (AppCount), $sw.ElapsedMilliseconds)
  $apps = AppCount

  Check 'search_library_open_invoked' (Invoke-Id 'library-open') 'InvokePattern'
  Check 'search_folder_open_invoked' (Invoke-Id 'library-folder-open') 'InvokePattern'
  [void](Wait-Folder 'search_folder_moon' 'Moon Kart' 15)
  Focus-HomeDeck
  Key '{RIGHT}'
  Key '{RIGHT}'
  [void](Wait-Folder 'search_folder_sun' 'Sun Kart')
  $folderBefore = UiaName 'library-folder-page'

  # 2: on-screen keyboard (D-pad path), second result, launch once.
  Check 'search_open_invoked' (Invoke-Id 'search-open') 'InvokePattern'
  [void](Wait-State 'search_open_keyboard' 'query= results=')
  Check 'search_open_keyboard_on' ((SearchCore).EndsWith('keyboard=on key=q')) ("state='{0}'" -f (UiaName 'search-state'))
  Check 'search_open_m80_tail' ((UiaName 'search-state').EndsWith('key=q recent=0 mode=results')) ("no recent searches yet: '{0}'" -f (UiaName 'search-state'))
  Check 'search_open_peer_hidden' (Wait-Gone 'search-open' 5) 'search-open hidden while Search is open'
  Check 'search_folder_peers_hidden' (Wait-Gone 'library-folder-page' 5) 'folder peers hidden under Search'
  Focus-HomeDeck
  $typing = [Diagnostics.Stopwatch]::StartNew()
  Type-Osk 'moon'
  Log ("  typed 'moon' on the keyboard in {0:N0}ms" -f $typing.ElapsedMilliseconds)
  [void](Wait-State 'search_osk_typed' 'query=moon results=2 focused=Moon Kart keyboard=on')
  Start-Sleep -Milliseconds 500
  Shot 'keyboard_moon'

  Key '{ESC}'
  [void](Wait-State 'search_b_hides_keyboard' 'query=moon results=2 focused=Moon Kart keyboard=off')
  Check 'search_b_keeps_search_open' ($null -ne (Find-Uia 'search-state')) 'Search still open after the first B'
  Key '{DOWN}'
  [void](Wait-State 'search_second_result' 'query=moon results=2 focused=Moon Kart Turbo keyboard=off')
  Shot 'second_result'
  Quiet-Launch
  Key '{ENTER}'
  Check 'search_enter_launched_turbo' (WaitFor { (Plays 'MoonKartTurbo') -ge 1 } 15) (PlayCounts)
  Wait-Closed 'search_closed_after_launch'
  Start-Sleep -Milliseconds 1500
  Check 'search_launch_right_game_once' ((Plays 'MoonKartTurbo') -eq 1 -and (Plays 'MoonKart') -eq 0 -and (Plays 'SunKart') -eq 0) (PlayCounts)
  $restored = WaitFor { (UiaName 'library-folder-page') -eq $folderBefore } 10
  Check 'search_launch_focus_restored' $restored ("before='{0}' after='{1}'" -f $folderBefore, (UiaName 'library-folder-page'))
  Focus-HomeDeck
  Quiet-Launch
  Key '{ENTER}'
  Check 'search_tile_enter_after_search' (WaitFor { (Plays 'SunKart') -ge 1 } 15) (PlayCounts)
  Start-Sleep -Milliseconds 1500
  Check 'search_tile_enter_once' ((Plays 'SunKart') -eq 1 -and (Plays 'MoonKartTurbo') -eq 1) (PlayCounts)

  # 3: B closes the keyboard first, then Search; focus where it was.
  Focus-HomeDeck
  Check 'search_b_open_invoked' (Invoke-Id 'search-open') 'InvokePattern'
  [void](Wait-State 'search_b_open' 'query= results=')
  Key '{ESC}'
  [void](Wait-Name 'search_b_first' 'search-state' { param($n) $n.EndsWith('keyboard=off recent=1 mode=recent') } 'keyboard=off recent=1 mode=recent')
  Key '{ESC}'
  Wait-Closed 'search_b_second_closes'
  [void](Wait-Folder 'search_b_focus_restored' 'Sun Kart')
  Check 'search_open_peer_back' ($null -ne (Wait-Uia 'search-open' 5)) 'search-open visible again'

  # 4: physical typing; bare-letter actions stay quiet; UIA activate.
  Focus-HomeDeck
  Open-SearchY 'search_y_open'
  Check 'search_y_keyboard_off' ((SearchCore).EndsWith('keyboard=off')) ("controller={0} state='{1}'" -f $script:controller, (UiaName 'search-state'))
  $typing.Restart()
  foreach ($k in 's', 'u', 'n', ' ', 'k', 'a', 'r', 'x', '{BACKSPACE}', 't') { Key $k }
  Log ("  typed 'sun kart' on the keyboard in {0:N0}ms" -f $typing.ElapsedMilliseconds)
  [void](Wait-State 'search_typed_keys' 'query=sun kart results=1 focused=Sun Kart keyboard=off')
  Check 'search_typing_no_scan_or_add' ((AppCount) -eq $apps -and [HdSearch]::FindWindow('#32770', 'Open') -eq [IntPtr]::Zero) ("apps={0} (was {1}); no Open dialog" -f (AppCount), $apps)
  Quiet-Launch
  Check 'search_activate_invoked' (Invoke-Id 'search-result-activate') 'InvokePattern'
  Check 'search_activate_launched_sun' (WaitFor { (Plays 'SunKart') -ge 2 } 15) (PlayCounts)
  Wait-Closed 'search_closed_after_activate'
  Start-Sleep -Milliseconds 1500
  Check 'search_activate_once' ((Plays 'SunKart') -eq 2 -and (Plays 'MoonKartTurbo') -eq 1 -and (Plays 'MoonKart') -eq 0) (PlayCounts)

  # 5: a folder result opens the folder.
  Check 'search_folder_back_invoked' (Invoke-Id 'library-folder-back') 'InvokePattern'
  Check 'search_library_root' (Wait-Gone 'library-folder-page' 10) 'Library root (no folder page)'
  Focus-HomeDeck
  Open-SearchY 'search_folder_open'
  foreach ($k in 'n', 'a', 't', 'i', 'v', 'e') { Key $k }
  [void](Wait-State 'search_folder_typed' 'query=native results=1 focused=Native keyboard=off')
  Key '{ENTER}'
  Wait-Closed 'search_folder_closed'
  [void](Wait-Folder 'search_folder_opened' 'Moon Kart' 15)
  Check 'search_folder_no_launch' ((Plays 'MoonKart') -eq 0) (PlayCounts)
  Shot 'folder_opened'

  # 6: `-` opens the detail page for the focused result; B goes back.
  Focus-HomeDeck
  Open-SearchY 'search_detail_open'
  foreach ($k in 't', 'u', 'r', 'b', 'o') { Key $k }
  [void](Wait-State 'search_detail_typed' 'query=turbo results=1 focused=Moon Kart Turbo')
  Key '-'
  [void](Wait-Name 'search_detail_page' 'game-detail-state' { param($n) $n.StartsWith('game=Moon Kart Turbo ') } 'game=Moon Kart Turbo')
  Check 'search_state_hidden_under_detail' (Wait-Gone 'search-state' 5) 'search-state hidden while the page is on top'
  Shot 'detail_from_search'
  Key '{ESC}'
  Check 'search_detail_closed' (Wait-Gone 'game-detail-state' 10) 'detail page closed'
  [void](Wait-State 'search_back_from_detail' 'query=turbo results=1 focused=Moon Kart Turbo keyboard=off')
  Key '{ESC}'
  Wait-Closed 'search_closed_after_detail'
  [void](Wait-Folder 'search_detail_focus_restored' 'Moon Kart')

  # 7 (M80): recent searches, typo-tolerant ranking, remove, re-run.
  Focus-HomeDeck
  Open-SearchY 'search_recent_open_y'
  [void](Wait-Name 'search_recent_open' 'search-state' { param($n) $n.StartsWith('query= results=') -and $n.EndsWith(' focused=turbo keyboard=off recent=4 mode=recent') } 'focused=turbo keyboard=off recent=4 mode=recent')
  Check 'search_recent_peers_shown' ($null -ne (Wait-Uia 'search-recent-run' 5) -and $null -ne (Find-Uia 'search-recent-remove')) 'search-recent-run / -remove visible'
  Shot 'recent_list'
  foreach ($k in 't', 'r', 'u', 'b', 'o') { Key $k }
  [void](Wait-State 'search_typo_trubo' 'query=trubo results=1 focused=Moon Kart Turbo keyboard=off')
  Check 'search_recent_peers_hidden_typing' (Wait-Gone 'search-recent-run' 5) 'recent peers hidden in mode=results'
  foreach ($k in 1..5) { Key '{BACKSPACE}' }
  [void](Wait-Name 'search_back_to_recent' 'search-state' { param($n) $n.EndsWith('mode=recent') } 'mode=recent')
  $typing.Restart()
  foreach ($k in 't', 'h', 'r', 'o', 'n', 'f', 'a', 'l', 'l') { Key $k }
  Log ("  typed 'thronfall' in {0:N0}ms" -f $typing.ElapsedMilliseconds)
  [void](Wait-State 'search_typo_thronfall' 'query=thronfall results=1 focused=Thronefall keyboard=off')
  Shot 'typo_thronfall'
  Quiet-Launch
  Key '{ENTER}'
  Check 'search_typo_launched_thronefall' (WaitFor { (Plays 'Thronefall') -ge 1 } 15) (PlayCounts)
  Wait-Closed 'search_closed_after_typo_launch'
  Start-Sleep -Milliseconds 1500
  Check 'search_typo_launch_once' ((Plays 'Thronefall') -eq 1 -and (Plays 'MoonKartTurbo') -eq 1 -and (Plays 'SunKart') -eq 2 -and (Plays 'MoonKart') -eq 0) (PlayCounts)
  Check 'search_history_saved' (WaitFor { (HistoryJson) -match '"thronfall"' } 10) ("search_history.json: {0}" -f (HistoryJson))

  Focus-HomeDeck
  Open-SearchY 'search_recent_reopen_y'
  [void](Wait-Name 'search_recent_reopen' 'search-state' { param($n) $n.EndsWith(' focused=thronfall keyboard=off recent=5 mode=recent') } 'focused=thronfall recent=5 mode=recent')
  Check 'search_recent_remove_invoked' (Invoke-Id 'search-recent-remove') 'InvokePattern'
  [void](Wait-Name 'search_recent_removed' 'search-state' { param($n) $n.EndsWith(' focused=turbo keyboard=off recent=4 mode=recent') } 'focused=turbo recent=4 mode=recent')
  Check 'search_history_removed' (WaitFor { $j = HistoryJson; $j -ne '' -and $j -notmatch 'thronfall' -and $j -match '"turbo"' } 10) ("search_history.json: {0}" -f (HistoryJson))
  Key '{DOWN}'
  [void](Wait-Name 'search_recent_down' 'search-state' { param($n) $n.EndsWith(' focused=native keyboard=off recent=4 mode=recent') } 'focused=native')
  Key '{ENTER}'
  [void](Wait-State 'search_recent_rerun' 'query=native results=1 focused=Native keyboard=off')
  Check 'search_recent_rerun_mode' ((UiaName 'search-state').EndsWith('recent=4 mode=results')) ("state='{0}'" -f (UiaName 'search-state'))
  Check 'search_recent_rerun_no_launch' ((Plays 'Thronefall') -eq 1 -and (Plays 'MoonKart') -eq 0) (PlayCounts)
  foreach ($k in 1..6) { Key '{BACKSPACE}' }
  [void](Wait-Name 'search_recent_again' 'search-state' { param($n) $n.EndsWith(' focused=turbo keyboard=off recent=4 mode=recent') } 'focused=turbo mode=recent')
  Check 'search_recent_next_invoked' (Invoke-Id 'search-recent-next') 'InvokePattern'
  Check 'search_recent_next_invoked_2' (Invoke-Id 'search-recent-next') 'InvokePattern'
  [void](Wait-Name 'search_recent_next' 'search-state' { param($n) $n.EndsWith(' focused=sun kart keyboard=off recent=4 mode=recent') } 'focused=sun kart')
  Check 'search_recent_run_invoked' (Invoke-Id 'search-recent-run') 'InvokePattern'
  [void](Wait-State 'search_recent_run' 'query=sun kart results=1 focused=Sun Kart keyboard=off')
  Key '{ESC}'
  Wait-Closed 'search_closed_after_recents'
  Check 'search_recents_no_extra_launch' ((Plays 'SunKart') -eq 2 -and (Plays 'Thronefall') -eq 1) (PlayCounts)

  # 8 (M80, -Layouts): real keyboard layouts through the runner hook
  # (ToUnicodeEx in HomeDeck's layout): Spanish n-tilde on VK_OEM_3 and the
  # acute dead key, French e-acute on the 2 key, Shift+2 = 2, the ^ dead
  # key + e, c-cedilla on the 9 key, Polish programmer AltGr+a.
  if ($Layouts) { Run-LayoutStep }

  Check 'search_no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  Restore-Layouts
  if ($proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("SEARCH_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'SEARCH_SMOKE PASS'
exit 0
