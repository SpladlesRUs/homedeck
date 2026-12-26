# CI smoke: M94 Settings "ROM folders" (iiSU Settings -> Library: "Add
# game library folder"). HomeDeck scanned one ROM folder; Settings now links
# several (internal drive + microSD card) through a controller folder
# browser. HOMEDECK_ROM_ROOT is NOT set (it overrides the linked folders);
# every store root points at an empty fixture, the Start Menu fixture holds
# one .lnk to a FocusCounter exe (the launch counter), and
# HOMEDECK_ROM_BROWSE_ROOTS lists the fixture "cards" folder first in the
# browser. No step sends {ENTER} or A on a tile: 0 launches expected. CI
# has no XInput pad; the controller paths are widget tests
# (test/ui/rom_folders_test.dart).
#   1. Fresh profile: Settings -> `rom-folders-state` folders=0
#      browse=closed, `settings-rom-add` shown, `settings-rom-remove` hidden.
#   2. Peers: settings-rom-add -> rom-browse-open (cards) -> open (Internal)
#      -> open (Roms, an empty leaf lands on "use") -> rom-browse-use:
#      browser closed, folders=1 last=added, romRoot=...\Internal\Roms, the
#      scan imports its 2 ROMs (Alpha, Bravo).
#   3. Keyboard: settings-rom-add, then {ENTER} cards, {DOWN} Sd, {ENTER},
#      {ENTER} Roms, {ENTER} on "use" (state read before each key): folders=2,
#      extraRomFolders=...\Sd\Roms, 3 ROMs. A third add of the same folder
#      by keyboard reports last=duplicate and keeps the browser open; {ESC}
#      walks up and closes only the browser (Settings stays open).
#   4. {ESC} closes Settings; restart keeps both folders.
#   5. settings-rom-remove (target = the last folder, Sd) arms (Name
#      "Confirm remove ...(1 games)"), a second Invoke removes it: folders=1,
#      Charlie gone, Alpha / Bravo kept, extraRomFolders absent, the ROM file
#      still on disk.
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
public static class HdRomFolders {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$shots = Join-Path $PWD 'smoke-rom-folders'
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
function EmulatedCount() {
  $j = LibJson
  if ($null -eq $j) { return 0 }
  return @($j.apps | Where-Object { $_.kind -eq 'emulated' }).Count
}
function EmulatedNames() {
  $j = LibJson
  if ($null -eq $j) { return '' }
  return ((@($j.apps | Where-Object { $_.kind -eq 'emulated' }) | ForEach-Object { $_.displayName } | Sort-Object) -join ',')
}
function SavedRoot() {
  $j = LibJson
  if ($null -eq $j) { return '<no file>' }
  $prop = $j.PSObject.Properties['romRoot']
  if ($null -eq $prop) { return '<absent>' }
  return [string]$prop.Value
}
function SavedExtra() {
  $j = LibJson
  if ($null -eq $j) { return '<no file>' }
  $prop = $j.PSObject.Properties['extraRomFolders']
  if ($null -eq $prop) { return '<absent>' }
  return (@($prop.Value) -join '|')
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdRomFolders]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdRomFolders]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdRomFolders]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "rom_folders_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
function State() { return UiaName 'rom-folders-state' }
function Wait-State([string]$tag, [string]$pattern, [int]$timeoutSec = 15) {
  $ok = WaitFor { (State) -match $pattern } $timeoutSec
  Check $tag $ok ("rom-folders-state='{0}' want /{1}/" -f (State), $pattern)
  return $ok
}
# Keyboard key into the browser, reading rom-folders-state (the focus)
# before every key.
function Browse-Key([string]$keys) {
  Log ("  before {0}: rom-folders-state='{1}'" -f $keys, (State))
  Focus-HomeDeck
  Key $keys
}

$fixRoot = Join-Path $env:TEMP 'homedeck-rom-folders'
$cards = Join-Path $fixRoot 'cards'
$internal = Join-Path $cards 'Internal\Roms'
$sd = Join-Path $cards 'Sd\Roms'
$roots = [ordered]@{
  HOMEDECK_EPIC_ROOT       = (Join-Path $fixRoot 'epic')
  HOMEDECK_STEAM_ROOT      = (Join-Path $fixRoot 'steam')
  HOMEDECK_START_MENU_ROOT = (Join-Path $fixRoot 'startmenu')
  HOMEDECK_GOG_ROOT        = (Join-Path $fixRoot 'gog')
  HOMEDECK_UBISOFT_ROOT    = (Join-Path $fixRoot 'ubisoft')
  HOMEDECK_EA_ROOT         = (Join-Path $fixRoot 'ea')
  HOMEDECK_BATTLENET_ROOT  = (Join-Path $fixRoot 'battlenet')
  HOMEDECK_XBOX_ROOT       = (Join-Path $fixRoot 'xbox')
  HOMEDECK_ROM_BROWSE_ROOTS = $cards
}
$bin = Join-Path $fixRoot 'bin'
$counter = Join-Path $bin 'launches.txt'
function Launches() {
  if (-not (Test-Path $counter)) { return 0 }
  return @(Get-Content $counter).Count
}
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
function Start-HomeDeck() {
  $savedRom = $env:HOMEDECK_ROM_ROOT
  Remove-Item Env:HOMEDECK_ROM_ROOT -ErrorAction SilentlyContinue
  Remove-Item Env:HOMEDECK_STORES_FIXTURE_ONLY -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) { Set-Item -Path "Env:$k" -Value $roots[$k] }
  $script:hwnd = [IntPtr]::Zero
  $script:proc = Start-Process $Exe -PassThru
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  if ($null -ne $savedRom) { $env:HOMEDECK_ROM_ROOT = $savedRom }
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
function Open-Settings([string]$tag) {
  $ok = (Invoke-Id 'settings-open' 15) -and ($null -ne (Wait-Uia 'settings-rom-add' 10))
  Check "${tag}_settings_open" $ok ("rom-folders-state='{0}'" -f (State))
  return $ok
}
function Close-Settings([string]$tag) {
  Focus-HomeDeck
  Key '{ESC}'
  # Read UIA after every Escape.
  $closed = WaitFor { $null -eq (Find-Uia 'settings-rom-add') -and $null -ne (Find-Uia 'settings-open') } 10
  Check "${tag}_esc_closed" $closed ("settings-open={0} rom-folders-state='{1}'" -f ($null -ne (Find-Uia 'settings-open')), (State))
}
function Wait-ScanIdle([string]$tag, [int]$want) {
  $ok = WaitFor { ((State) -match ' scan=idle ') -and ((EmulatedCount) -eq $want) } 60
  Check $tag $ok ("emulated={0} want {1} names='{2}' state='{3}'" -f (EmulatedCount), $want, (EmulatedNames), (State))
}

try {
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -ne 'HOMEDECK_ROM_BROWSE_ROOTS') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  New-Item -ItemType Directory -Force -Path $internal, $sd, $bin | Out-Null
  Set-Content -Path (Join-Path $internal 'Alpha.gba') -Value 'rom'
  Set-Content -Path (Join-Path $internal 'Bravo.nds') -Value 'rom'
  $charlie = Join-Path $sd 'Charlie.gba'
  Set-Content -Path $charlie -Value 'rom'
  $gameExe = Join-Path $bin 'FocusCounter.exe'
  $src = 'public static class RomFoldersFixtureGame { public static void Main() { ' +
    'System.IO.File.AppendAllText(System.IO.Path.Combine(System.AppDomain.CurrentDomain.BaseDirectory, "launches.txt"), "launch\r\n"); ' +
    'System.Threading.Thread.Sleep(300); } }'
  Add-Type -TypeDefinition $src -OutputAssembly $gameExe -OutputType WindowsApplication
  $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT 'Rom Folders Alpha.lnk'))
  $lnk.TargetPath = $gameExe
  $lnk.WorkingDirectory = $bin
  $lnk.Save()
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force $trace -ErrorAction SilentlyContinue

  # 1. Fresh profile.
  Start-HomeDeck
  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Check 'populated' ((Invoke-Id 'library-empty-rescan' 15) -and (WaitFor { (AppCount) -ge 1 } $PopulateTimeoutSec)) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
  Check 'fresh_state_hidden' ((State) -eq '') ("rom-folders-state='{0}' (Settings closed)" -f (State))
  Check 'fresh_no_emulated' ((EmulatedCount) -eq 0) ("emulated={0}" -f (EmulatedCount))
  if (Open-Settings 'fresh') {
    [void](Wait-State 'fresh_state' '^folders=0 armed=none scan=idle last=none browse=closed paths=$')
    Check 'fresh_remove_hidden' ($null -eq (Find-Uia 'settings-rom-remove')) 'settings-rom-remove hidden'
    Shot 'fresh'

    # 2. Peers: link cards\Internal\Roms.
    Check 'peer_add' (Invoke-Id 'settings-rom-add') 'InvokePattern'
    [void](Wait-State 'peer_roots' ('browse=roots path= focus=.*homedeck-rom-folders\\cards '))
    Check 'peer_add_hidden' (WaitFor { $null -eq (Find-Uia 'settings-rom-add') } 10) 'settings-rom-add hidden under the browser'
    Check 'peer_open_cards' (Invoke-Id 'rom-browse-open') 'InvokePattern'
    [void](Wait-State 'peer_cards' 'browse=folder path=.*\\cards focus=.*\\cards\\Internal ')
    Check 'peer_open_internal' (Invoke-Id 'rom-browse-open') 'InvokePattern'
    [void](Wait-State 'peer_internal' 'path=.*\\cards\\Internal focus=.*\\Internal\\Roms ')
    Check 'peer_open_roms' (Invoke-Id 'rom-browse-open') 'InvokePattern'
    [void](Wait-State 'peer_roms_leaf' 'path=.*\\Internal\\Roms focus=use items=0 ')
    Shot 'browser'
    Check 'peer_use' (Invoke-Id 'rom-browse-use') 'InvokePattern'
    [void](Wait-State 'peer_added' '^folders=1 armed=none scan=(busy|idle) last=added browse=closed paths=.*\\Internal\\Roms$')
    Wait-ScanIdle 'peer_scanned' 2
    Check 'peer_saved_root' (WaitFor { (SavedRoot) -like '*\Internal\Roms' } 10) ("romRoot='{0}'" -f (SavedRoot))
    Check 'peer_no_extra' ((SavedExtra) -eq '<absent>') ("extraRomFolders='{0}'" -f (SavedExtra))
    Check 'peer_names' ((EmulatedNames) -eq 'Alpha,Bravo') ("names='{0}'" -f (EmulatedNames))
    Check 'peer_remove_shown' (WaitFor { (UiaName 'settings-rom-remove') -like 'Remove ROM folder: *\Internal\Roms' } 10) ("settings-rom-remove='{0}'" -f (UiaName 'settings-rom-remove'))

    # 3. Keyboard: link cards\Sd\Roms.
    Check 'kbd_add' (Invoke-Id 'settings-rom-add') 'InvokePattern'
    [void](Wait-State 'kbd_roots' 'browse=roots path= focus=.*\\cards ')
    Browse-Key '{ENTER}'
    [void](Wait-State 'kbd_cards' 'browse=folder path=.*\\cards focus=.*\\cards\\Internal ')
    Browse-Key '{DOWN}'
    [void](Wait-State 'kbd_sd_focus' 'path=.*\\cards focus=.*\\cards\\Sd ')
    Browse-Key '{ENTER}'
    [void](Wait-State 'kbd_sd' 'path=.*\\cards\\Sd focus=.*\\Sd\\Roms ')
    Browse-Key '{ENTER}'
    [void](Wait-State 'kbd_sd_roms' 'path=.*\\Sd\\Roms focus=use items=0 ')
    Browse-Key '{ENTER}'
    [void](Wait-State 'kbd_added' '^folders=2 armed=none scan=(busy|idle) last=added browse=closed ')
    Wait-ScanIdle 'kbd_scanned' 3
    Check 'kbd_saved_extra' (WaitFor { (SavedExtra) -like '*\Sd\Roms' } 10) ("extraRomFolders='{0}'" -f (SavedExtra))
    Check 'kbd_names' ((EmulatedNames) -eq 'Alpha,Bravo,Charlie') ("names='{0}'" -f (EmulatedNames))
    Shot 'two_folders'

    # Same folder again: duplicate, the browser stays; Esc walks up and
    # closes only the browser.
    Check 'dup_add' (Invoke-Id 'settings-rom-add') 'InvokePattern'
    [void](Wait-State 'dup_roots' 'browse=roots ')
    Browse-Key '{ENTER}'
    [void](Wait-State 'dup_cards' 'path=.*\\cards focus=.*\\Internal ')
    Browse-Key '{DOWN}'
    Browse-Key '{ENTER}'
    [void](Wait-State 'dup_sd' 'path=.*\\cards\\Sd focus=.*\\Sd\\Roms ')
    Browse-Key '{ENTER}'
    [void](Wait-State 'dup_sd_roms' 'path=.*\\Sd\\Roms focus=use ')
    Browse-Key '{ENTER}'
    [void](Wait-State 'dup_reported' '^folders=2 .* last=duplicate browse=folder path=.*\\Sd\\Roms ')
    Shot 'duplicate'
    Browse-Key '{ESC}'
    [void](Wait-State 'esc_up' 'browse=folder path=.*\\cards\\Sd focus=.*\\Sd\\Roms ')
    Browse-Key '{ESC}'
    Browse-Key '{ESC}'
    [void](Wait-State 'esc_roots' 'browse=roots ')
    Browse-Key '{ESC}'
    [void](Wait-State 'esc_browser_closed' 'browse=closed ')
    Check 'esc_settings_still_open' ($null -ne (Wait-Uia 'settings-rom-add' 10)) 'settings-rom-add shown again'

    # 4. Esc closes Settings.
    Close-Settings 'run1'
  }
  Check 'run1_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run1'
  Stop-HomeDeck

  # Restart keeps both folders.
  Start-HomeDeck
  [void](Wait-Uia 'settings-open' 30)
  if (Open-Settings 'restart') {
    [void](Wait-State 'restart_two' '^folders=2 .*paths=.*\\Internal\\Roms\|.*\\Sd\\Roms$')

    # 5. Remove the microSD folder (two presses).
    Check 'remove_target' (WaitFor { (UiaName 'settings-rom-remove') -like 'Remove ROM folder: *\Sd\Roms' } 10) ("settings-rom-remove='{0}'" -f (UiaName 'settings-rom-remove'))
    Check 'remove_arm' (Invoke-Id 'settings-rom-remove') 'InvokePattern'
    [void](Wait-State 'remove_armed' '^folders=2 armed=1 ')
    Check 'remove_armed_name' (WaitFor { (UiaName 'settings-rom-remove') -like 'Confirm remove ROM folder: *\Sd\Roms (1 games)' } 10) ("settings-rom-remove='{0}'" -f (UiaName 'settings-rom-remove'))
    Check 'remove_still_two' ((EmulatedCount) -eq 3) ("emulated={0}" -f (EmulatedCount))
    Check 'remove_confirm' (Invoke-Id 'settings-rom-remove') 'InvokePattern'
    [void](Wait-State 'removed' '^folders=1 armed=none scan=idle last=removed games=1 browse=closed paths=.*\\Internal\\Roms$')
    Check 'removed_games' (WaitFor { (EmulatedNames) -eq 'Alpha,Bravo' } 10) ("names='{0}'" -f (EmulatedNames))
    Check 'removed_saved' (WaitFor { (SavedExtra) -eq '<absent>' -and (SavedRoot) -like '*\Internal\Roms' } 10) ("romRoot='{0}' extraRomFolders='{1}'" -f (SavedRoot), (SavedExtra))
    Check 'removed_file_kept' (Test-Path $charlie) $charlie
    Shot 'removed'
    Close-Settings 'run2'
  }
  Check 'run2_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run2'

  Check 'no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  Stop-HomeDeck
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  Get-Process FocusCounter -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Write-Host ("ROM_FOLDERS_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Write-Host 'ROM_FOLDERS_SMOKE PASS'
