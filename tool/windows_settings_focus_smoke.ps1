# CI smoke: Settings owns the keys from the moment it opens (Ally FAIL on
# PR #76 @ 15056df launched the Library tile behind Settings).
# HOMEDECK_STORES_FIXTURE_ONLY=1; a Start Menu fixture with two .lnk
# shortcuts to a tiny exe that appends a line to a counter file and exits
# (the launch counter). Populate by Invoking `library-empty-rescan`.
# Each round ($Rounds, default 5):
#   1. Library folder → focus "Focus Game Alpha" → {ENTER} launches it once
#      (counter +1, recents-state count=1).
#   2. From that still-focused tile: Invoke `settings-open`, then {ENTER}
#      at once. PASS: Settings stays open (`settings-clear-recents` shown)
#      and nothing launches.
#   3. {DOWN} {ENTER}. PASS: Clear Recents ran (recents-state count=0),
#      Settings is still open, and nothing launches.
#   4. {ESC} closes Settings.
# WM_NULL probes run after every key and poll: zero hung probes.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$Rounds = 5,
  [int]$PopulateTimeoutSec = 90
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdSettingsFocus {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$shots = Join-Path $PWD 'smoke-settings-focus'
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

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdSettingsFocus]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdSettingsFocus]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdSettingsFocus]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "settings_focus_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}

$fixRoot = Join-Path $env:TEMP 'homedeck-settings-focus'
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
function Focus-Game([string]$game) {
  $match = "game=$game"
  if ((UiaName 'game-art-state').Contains($match)) { return $true }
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
function SettingsOpen() { return $null -ne (Find-Uia 'settings-clear-recents') }

try {
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -ne 'HOMEDECK_STORES_FIXTURE_ONLY') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  New-Item -ItemType Directory -Force -Path $bin | Out-Null
  $gameExe = Join-Path $bin 'FocusGame.exe'
  $src = 'public static class FocusFixtureGame { public static void Main() { ' +
    'System.IO.File.AppendAllText(System.IO.Path.Combine(System.AppDomain.CurrentDomain.BaseDirectory, "launches.txt"), "launch\r\n"); ' +
    'System.Threading.Thread.Sleep(300); } }'
  Add-Type -TypeDefinition $src -OutputAssembly $gameExe -OutputType WindowsApplication
  $bravoExe = Join-Path $bin 'FocusGameB.exe'
  Copy-Item $gameExe $bravoExe
  foreach ($pair in @(@('Focus Game Alpha', $gameExe), @('Focus Game Bravo', $bravoExe))) {
    $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT ("{0}.lnk" -f $pair[0])))
    $lnk.TargetPath = $pair[1]
    $lnk.WorkingDirectory = $bin
    $lnk.Save()
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Start-HomeDeck

  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Check 'focus_populated' ((Invoke-Id 'library-empty-rescan' 15) -and (WaitFor { (AppCount) -ge 2 } $PopulateTimeoutSec)) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
  [void](WaitFor { (UiaName 'recents-state') -eq 'count=0 first=' } 15)

  foreach ($round in 1..$Rounds) {
    $tag = "r$round"
    # 1: one real launch so Clear Recents is enabled (the first D-pad stop).
    $focused = Focus-Game 'Focus Game Alpha'
    Check "focus_${tag}_tile_focused" $focused ("game-art-state='{0}'" -f (UiaName 'game-art-state'))
    if (-not $focused) { Shot "${tag}_focus_miss"; continue }
    Start-Sleep -Milliseconds 1800
    Focus-HomeDeck
    $before = Launches
    $shell.SendKeys('{ENTER}')
    $launched = WaitFor { (Launches) -eq $before + 1 -and (UiaName 'recents-state') -eq 'count=1 first=Focus Game Alpha' } 20
    Check "focus_${tag}_seed_launch" $launched ("launches {0} -> {1} recents='{2}'" -f $before, (Launches), (UiaName 'recents-state'))
    Start-Sleep -Milliseconds 1800
    Focus-HomeDeck
    [void](WaitFor { (UiaName 'game-art-state').Contains('game=Focus Game Alpha') } 5)

    # 2: from the focused tile, open Settings and press Enter at once.
    $before = Launches
    $open = Wait-Uia 'settings-open' 10
    $pattern = $null
    $invoked = $false
    if ($open -and $open.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
      $pattern.Invoke()
      $shell.SendKeys('{ENTER}')
      $invoked = $true
    }
    Check "focus_${tag}_open_enter_sent" $invoked 'InvokePattern + immediate {ENTER}'
    Start-Sleep -Milliseconds 1500
    Probe
    Check "focus_${tag}_enter_kept_settings" (SettingsOpen) ("settings-clear-recents shown={0}" -f (SettingsOpen))
    Check "focus_${tag}_enter_no_launch" ((Launches) -eq $before) ("launches {0} -> {1}" -f $before, (Launches))

    # 3: {DOWN} {ENTER} acts inside Settings (Clear Recents).
    Focus-HomeDeck
    $shell.SendKeys('{DOWN}{ENTER}')
    $cleared = WaitFor { (UiaName 'recents-state') -eq 'count=0 first=' } 10
    Start-Sleep -Milliseconds 1200
    Probe
    Shot "${tag}_after_down_enter"
    Check "focus_${tag}_down_enter_cleared" $cleared ("recents='{0}'" -f (UiaName 'recents-state'))
    Check "focus_${tag}_down_enter_kept_settings" (SettingsOpen) ("settings-clear-recents shown={0}" -f (SettingsOpen))
    Check "focus_${tag}_down_enter_no_launch" ((Launches) -eq $before) ("launches {0} -> {1}" -f $before, (Launches))

    # 4: Esc closes Settings.
    Focus-HomeDeck
    Key '{ESC}'
    Check "focus_${tag}_esc_closed" (WaitFor { -not (SettingsOpen) -and $null -ne (Find-Uia 'settings-open') } 10) 'settings-open back, clear peer hidden'
  }

  Check 'focus_no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  if ($proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  Get-Process FocusGame, FocusGameB -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Write-Host ("SETTINGS_FOCUS_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Write-Host 'SETTINGS_FOCUS_SMOKE PASS'
exit 0
