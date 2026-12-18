# CI smoke for M82 "Game settings" (per-game rename / hide / folder /
# launch options). Drives the release build through UIA and the runner's
# bare-key hook, with HOMEDECK_STORES_FIXTURE_ONLY=1 and
# HOMEDECK_SKIP_FIRST_RUN=1:
#   1. Fresh profile + a Start Menu fixture: Alpha Fixture and Bravo Fixture
#      (shortcuts to .cmd scripts that append to a marker file) and Gamma
#      Fixture (a shortcut to ArgvFixture.exe, which appends its argv and
#      current folder to a file; the scan resolves it to the .exe, a local
#      game). Bare `p` imports them.
#   2. Rename: Library → Native folder on Alpha, Invoke `game-settings-open`
#      and `game-settings-rename`; {BACKSPACE} x7 + "Prime" through the hook,
#      `game-settings-done` saves "Alpha Prime". The folder peer and
#      library.json gameOverrides follow; the scanned displayName stays.
#   3. Hide: `game-settings-hide` + `-done`: the folder shows 2 games.
#      Settings → `settings-show-hidden` shows it again (3 games); unhide
#      from its panel; toggle "Show hidden games" back off: still 3.
#   4. Folder: on Bravo, `game-settings-folder` → `folder=store:steam`.
#   5. Launch options: on Gamma, `game-settings-args` types
#      "-alpha --beta=2" (symbols through the hook), `game-settings-cwd`
#      types a fixture folder; `-done` closes. {ENTER} on the tile launches
#      once on the M72 worker thread (`launch_dispatch ... thread=worker ...
#      cwd=`); ArgvFixture wrote exactly those args and that folder.
#   6. Bad working folder: a folder that does not exist, {ENTER}: no
#      fixture run, `launch_failure` traced (the error toast), {ESC}
#      dismisses it, no hung probe.
#   7. Rescan (`p` again) and a relaunch keep every setting; no duplicate
#      tiles.
#   8. `game-settings-reset` clears Gamma's settings.
# WM_NULL probes (SendMessageTimeout 2s, SMTO_ABORTIFHUNG) run after every
# key and poll, except for 4s after each launch: zero hung probes.
# Screenshots land in smoke-game-settings\.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe')
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdGameSettings {
  public delegate bool EnumProc(IntPtr h, IntPtr l);
  [DllImport("user32.dll")] public static extern bool EnumChildWindows(IntPtr p, EnumProc cb, IntPtr l);
  [DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr h);
  [DllImport("user32.dll", CharSet=CharSet.Unicode)] public static extern int GetClassName(IntPtr h, StringBuilder s, int n);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  [StructLayout(LayoutKind.Sequential)] public struct KEYBDINPUT { public ushort wVk; public ushort wScan; public uint dwFlags; public uint time; public IntPtr dwExtraInfo; }
  [StructLayout(LayoutKind.Explicit, Size = 40)] public struct INPUT { [FieldOffset(0)] public uint type; [FieldOffset(8)] public KEYBDINPUT ki; }
  [DllImport("user32.dll", SetLastError = true)] public static extern uint SendInput(uint n, INPUT[] inputs, int size);
  // KEYEVENTF_UNICODE (VK_PACKET): the hook gets the character itself, with
  // no Shift / layout translation (paths need `:` and upper case).
  public static uint TypeUnicode(char ch) {
    var inputs = new INPUT[2];
    inputs[0].type = 1; inputs[0].ki.wScan = ch; inputs[0].ki.dwFlags = 0x0004;
    inputs[1].type = 1; inputs[1].ki.wScan = ch; inputs[1].ki.dwFlags = 0x0004 | 0x0002;
    return SendInput(2, inputs, Marshal.SizeOf(typeof(INPUT)));
  }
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
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
$shots = Join-Path $PWD 'smoke-game-settings'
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
function AppId([string]$name) {
  $j = LibJson
  if ($null -eq $j) { return $null }
  $app = @($j.apps | Where-Object { $_.displayName -eq $name }) | Select-Object -First 1
  if ($null -eq $app) { return $null }
  return [string]$app.id
}
# gameOverrides.<id> from library.json (or $null).
function Overrides([string]$id) {
  $j = LibJson
  if ($null -eq $j -or $null -eq $j.gameOverrides -or [string]::IsNullOrEmpty($id)) { return $null }
  return $j.gameOverrides.$id
}
function OverridesJson() {
  $j = LibJson
  if ($null -eq $j -or $null -eq $j.gameOverrides) { return '{}' }
  return ($j.gameOverrides | ConvertTo-Json -Compress -Depth 5)
}
function TraceCount([string]$pattern) {
  return @((Get-HdCompleteTrace -Path $trace -Window $hwnd) | Where-Object { $_ -match $pattern }).Count
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  if ((Get-Date) -lt $script:probeQuietUntil) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdGameSettings]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdGameSettings]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdGameSettings]::GetForegroundWindow() -eq $hwnd) { return }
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
  if ($el -and $el.TryGetCurrentPattern([Windows.Automation.TogglePattern]::Pattern, [ref]$pattern)) {
    $pattern.Toggle()
    return $true
  }
  return $false
}
function Shot([string]$label) {
  try {
    $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
    [Drawing.Graphics]::FromImage($bmp).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
    $bmp.Save((Join-Path $shots "game_settings_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdGameSettings]::Children($hwnd))
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 60 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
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
# game-settings-state contains $part.
function Wait-State([string]$label, [string]$part, [int]$timeoutSec = 10) {
  return (Wait-Name $label 'game-settings-state' { param($n) $n.Contains($part) } "contains '$part'" $timeoutSec)
}
function Wait-Folder([string]$label, [string]$part, [int]$timeoutSec = 10) {
  return (Wait-Name $label 'library-folder-page' { param($n) $n.Contains($part) } "contains '$part'" $timeoutSec)
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 350
  Probe
}
# Types $text one character at a time through the hook as VK_PACKET
# (KEYEVENTF_UNICODE), the path on-screen keyboards and IMEs use.
function TypeText([string]$text) {
  foreach ($ch in $text.ToCharArray()) {
    if ([HdGameSettings]::TypeUnicode($ch) -ne 2) { Log "  SendInput failed for '$ch'" }
    Start-Sleep -Milliseconds 90
  }
  Start-Sleep -Milliseconds 300
  Probe
}
function Quiet-Launch() { $script:probeQuietUntil = (Get-Date).AddSeconds(4) }
function Plays([string]$game) {
  $marker = Join-Path $markers "$game.txt"
  if (-not (Test-Path $marker)) { return 0 }
  return @(Get-Content $marker | Where-Object { $_ -match 'played' }).Count
}
function ArgvRuns() {
  if (-not (Test-Path $argvFile)) { return @() }
  return @(Get-Content $argvFile)
}
# Focus the folder tile whose name is $name with {LEFT}/{RIGHT}.
function Focus-Tile([string]$name) {
  for ($i = 0; $i -lt 6; $i++) {
    if ((UiaName 'library-folder-page').EndsWith("focused $name")) { return $true }
    Key '{LEFT}'
  }
  for ($i = 0; $i -lt 6; $i++) {
    if ((UiaName 'library-folder-page').EndsWith("focused $name")) { return $true }
    Key '{RIGHT}'
  }
  return (UiaName 'library-folder-page').EndsWith("focused $name")
}
function Open-Settings([string]$label, [string]$name) {
  Focus-HomeDeck
  Check "${label}_focus" (Focus-Tile $name) ("library-folder-page='{0}'" -f (UiaName 'library-folder-page'))
  Check "${label}_open" (Invoke-Id 'game-settings-open') 'InvokePattern'
  [void](Wait-State "${label}_state" 'ui=open row=name')
  Start-Sleep -Milliseconds 600
}
function Close-Settings([string]$label) {
  Check "${label}_done" (Invoke-Id 'game-settings-done') 'InvokePattern'
  Check "${label}_closed" (Wait-Gone 'game-settings-state' 10) 'panel closed'
}

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-game-settings'
$markers = Join-Path $fixtureRoot 'markers'
$argvFile = Join-Path $markers 'argv.txt'
# The working folder the smoke types: under the repo, no `~` short names.
$cwdDir = Join-Path $PWD 'smoke-game-settings\cwd'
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
  Remove-Item -Recurse -Force $cwdDir -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -notin 'HOMEDECK_STORES_FIXTURE_ONLY', 'HOMEDECK_SKIP_FIRST_RUN') {
      New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null
    }
  }
  $scripts = Join-Path $fixtureRoot 'scripts'
  $bin = Join-Path $fixtureRoot 'bin'
  New-Item -ItemType Directory -Force -Path $scripts, $markers, $bin, $cwdDir | Out-Null
  foreach ($game in 'Alpha Fixture', 'Bravo Fixture') {
    $slug = $game -replace ' ', ''
    $cmd = Join-Path $scripts "settings-$slug.cmd"
    [IO.File]::WriteAllText($cmd, ("@echo played>>`"{0}`"`r`n" -f (Join-Path $markers "$slug.txt")))
    $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT "$game.lnk"))
    $lnk.TargetPath = $cmd
    $lnk.WorkingDirectory = $scripts
    $lnk.WindowStyle = 7
    $lnk.Save()
  }
  $argvExe = Join-Path $bin 'ArgvFixture.exe'
  $argvOut = $argvFile.Replace('\', '\\')
  Add-Type -OutputAssembly $argvExe -OutputType WindowsApplication -TypeDefinition @"
using System;
using System.IO;
public static class ArgvFixture {
  public static void Main(string[] args) {
    File.AppendAllText("$argvOut", "args=" + string.Join("|", args) + " cwd=" + Environment.CurrentDirectory + Environment.NewLine);
  }
}
"@
  $lnk = $shell.CreateShortcut((Join-Path $roots.HOMEDECK_START_MENU_ROOT 'Gamma Fixture.lnk'))
  $lnk.TargetPath = $argvExe
  $lnk.WorkingDirectory = $bin
  $lnk.Save()

  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Start-HomeDeck
  [void](Wait-Uia 'library-open' 30)
  Start-Sleep 1
  Check 'settings_peers_hidden_when_empty' (($null -eq (Find-Uia 'game-settings-open')) -and ($null -eq (Find-Uia 'game-settings-state'))) 'no game-settings peers on an empty library'
  Focus-HomeDeck
  $shell.SendKeys('p')
  Check 'settings_scan_p' (WaitFor { (AppCount) -ge 3 } 60) ("apps={0}" -f (AppCount))
  $alpha = AppId 'Alpha Fixture'
  $bravo = AppId 'Bravo Fixture'
  $gamma = AppId 'Gamma Fixture'
  Log ("ids alpha={0} bravo={1} gamma={2}" -f $alpha, $bravo, $gamma)

  # 2: rename Alpha.
  Check 'settings_library_open' (Invoke-Id 'library-open') 'InvokePattern'
  Check 'settings_folder_open' (Invoke-Id 'library-folder-open') 'InvokePattern'
  [void](Wait-Folder 'settings_folder_three' 'games 1-3 of 3' 15)
  Open-Settings 'rename' 'Alpha Fixture'
  [void](Wait-State 'rename_state_initial' 'hidden=0 max=0 folder=store:other kind=shortcut field=none')
  Shot 'panel'
  # Ally @ 369d55d: bare `=` behind the open panel opened the tile menu.
  $blockedBefore = TraceCount 'game_settings_key_blocked'
  Focus-HomeDeck
  Key '='
  Key '-'
  Start-Sleep -Milliseconds 400
  Check 'panel_blocks_bare_keys' (($null -eq (Find-Uia 'tile-menu-state')) -and (UiaName 'game-settings-state').Contains('ui=open row=name') -and ((TraceCount 'game_settings_key_blocked') -ge $blockedBefore + 2)) ("tile-menu-state='{0}' blocked +{1}" -f (UiaName 'tile-menu-state'), ((TraceCount 'game_settings_key_blocked') - $blockedBefore))
  Check 'rename_invoked' (Invoke-Id 'game-settings-rename') 'InvokePattern'
  [void](Wait-State 'rename_keyboard' 'ui=keyboard row=name')
  [void](Wait-State 'rename_text' 'field=name text="Alpha Fixture"')
  Focus-HomeDeck
  $before = AppCount
  foreach ($i in 1..7) { Key '{BACKSPACE}' }
  # Ally @ 369d55d: the name field dropped `-` `=` `\` `:`.
  TypeText '-=\:'
  [void](Wait-State 'rename_symbols' 'text="Alpha -=\\:"')
  foreach ($i in 1..4) { Key '{BACKSPACE}' }
  TypeText 'Prime'
  [void](Wait-State 'rename_typed' 'text="Alpha Prime"')
  Check 'rename_typing_no_scan' ((AppCount) -eq $before) ("apps={0} (was {1})" -f (AppCount), $before)
  Shot 'rename_keyboard'
  Check 'rename_save' (Invoke-Id 'game-settings-done') 'InvokePattern'
  [void](Wait-State 'rename_saved' 'ui=open')
  [void](Wait-State 'rename_name' 'name="Alpha Prime"')
  Check 'rename_json' (WaitFor { $o = Overrides $alpha; $null -ne $o -and $o.name -eq 'Alpha Prime' } 10) (OverridesJson)
  Check 'rename_raw_kept' ($null -ne (AppId 'Alpha Fixture')) 'scanned displayName unchanged in apps[]'
  Close-Settings 'rename'
  [void](Wait-Folder 'rename_tile' 'focused Alpha Prime')

  # 3: hide, find with Show hidden games, unhide.
  Open-Settings 'hide' 'Alpha Prime'
  Check 'hide_invoked' (Invoke-Id 'game-settings-hide') 'InvokePattern'
  [void](Wait-State 'hide_state' 'hidden=1')
  Close-Settings 'hide'
  [void](Wait-Folder 'hide_folder_two' 'games 1-2 of 2')
  Check 'hide_not_focused' (-not (UiaName 'library-folder-page').Contains('Alpha Prime')) ("library-folder-page='{0}'" -f (UiaName 'library-folder-page'))
  Check 'hide_json' (WaitFor { $o = Overrides $alpha; $null -ne $o -and $o.hidden -eq $true } 10) (OverridesJson)
  Shot 'hidden'
  Check 'hide_settings_open' (Invoke-Id 'settings-open') 'InvokePattern'
  Check 'hide_show_hidden_peer' ($null -ne (Wait-Uia 'settings-show-hidden' 10)) 'settings-show-hidden while Settings is open'
  Check 'hide_show_hidden_on' (Invoke-Id 'settings-show-hidden') 'Toggle'
  Check 'hide_show_hidden_json' (WaitFor { (LibJson).showHiddenGames -eq $true } 10) 'showHiddenGames=true'
  Focus-HomeDeck
  Key '{ESC}'
  [void](Wait-Uia 'settings-open' 10)
  [void](Wait-Folder 'hide_shown_again' 'games 1-3 of 3')
  Open-Settings 'unhide' 'Alpha Prime'
  [void](Wait-State 'unhide_state_before' 'hidden=1')
  Check 'unhide_invoked' (Invoke-Id 'game-settings-hide') 'InvokePattern'
  [void](Wait-State 'unhide_state' 'hidden=0')
  Close-Settings 'unhide'
  Check 'unhide_settings_open' (Invoke-Id 'settings-open') 'InvokePattern'
  Check 'unhide_show_hidden_off' (Invoke-Id 'settings-show-hidden') 'Toggle'
  Check 'unhide_show_hidden_json' (WaitFor { (LibJson).showHiddenGames -ne $true } 10) 'showHiddenGames off'
  Focus-HomeDeck
  Key '{ESC}'
  [void](Wait-Uia 'settings-open' 10)
  [void](Wait-Folder 'unhide_three' 'games 1-3 of 3')

  # 4: move Bravo to the Steam folder.
  Open-Settings 'folder' 'Bravo Fixture'
  Check 'folder_invoked' (Invoke-Id 'game-settings-folder') 'InvokePattern'
  [void](Wait-State 'folder_state' 'folder=store:steam')
  Check 'folder_json' (WaitFor { $o = Overrides $bravo; $null -ne $o -and $o.folder -eq 'store:steam' } 10) (OverridesJson)
  Close-Settings 'folder'

  # 5: Gamma launch options.
  Open-Settings 'launch' 'Gamma Fixture'
  # The Start Menu scan resolves a shortcut to an .exe: a local game.
  [void](Wait-State 'launch_kind_local' 'kind=local')
  Check 'launch_args_invoked' (Invoke-Id 'game-settings-args') 'InvokePattern'
  [void](Wait-State 'launch_args_keyboard' 'field=args text=""')
  Focus-HomeDeck
  TypeText '-alpha --beta=2'
  [void](Wait-State 'launch_args_typed' 'text="-alpha --beta=2"')
  Check 'launch_args_save' (Invoke-Id 'game-settings-done') 'InvokePattern'
  [void](Wait-State 'launch_args_saved' 'args="-alpha --beta=2"')
  Check 'launch_cwd_invoked' (Invoke-Id 'game-settings-cwd') 'InvokePattern'
  [void](Wait-State 'launch_cwd_keyboard' 'field=cwd')
  Focus-HomeDeck
  TypeText $cwdDir
  $cwdQuoted = 'text="' + $cwdDir.Replace('\', '\\') + '"'
  [void](Wait-State 'launch_cwd_typed' $cwdQuoted)
  Shot 'cwd_keyboard'
  Check 'launch_cwd_save' (Invoke-Id 'game-settings-done') 'InvokePattern'
  [void](Wait-State 'launch_cwd_saved' ('cwd="' + $cwdDir.Replace('\', '\\') + '"'))
  Check 'launch_cwd_json' (WaitFor { $o = Overrides $gamma; $null -ne $o -and $o.workingDirectory -eq $cwdDir -and $o.args -eq '-alpha --beta=2' } 10) (OverridesJson)
  Close-Settings 'launch'
  [void](Wait-Folder 'launch_on_gamma' 'focused Gamma Fixture')
  $dispatchBefore = TraceCount '^.*launch_dispatch .*thread=worker .*cwd='
  Start-Sleep -Milliseconds 700
  Focus-HomeDeck
  Quiet-Launch
  Key '{ENTER}'
  Check 'launch_fixture_ran' (WaitFor { @(ArgvRuns).Count -ge 1 } 15) ("argv runs={0}" -f @(ArgvRuns).Count)
  Start-Sleep -Milliseconds 2000
  $runs = @(ArgvRuns)
  Log ("argv.txt: {0}" -f ($runs -join ' || '))
  Check 'launch_once' ($runs.Count -eq 1) ("runs={0}" -f $runs.Count)
  $expected = 'args=-alpha|--beta=2 cwd=' + $cwdDir
  Check 'launch_args_cwd' ($runs.Count -ge 1 -and $runs[0].Trim().TrimEnd('\').ToLowerInvariant() -eq $expected.ToLowerInvariant()) ("got '{0}' expected '{1}'" -f $(if ($runs.Count) { $runs[0] } else { '' }), $expected)
  Check 'launch_worker_thread' ((TraceCount '^.*launch_dispatch .*thread=worker .*cwd=') -eq $dispatchBefore + 1) ("worker dispatches with cwd: {0}" -f ((TraceCount '^.*launch_dispatch .*thread=worker .*cwd=') - $dispatchBefore))
  Check 'launch_no_other_games' ((Plays 'AlphaFixture') -eq 0 -and (Plays 'BravoFixture') -eq 0) ("alpha={0} bravo={1}" -f (Plays 'AlphaFixture'), (Plays 'BravoFixture'))
  Shot 'launched'

  # 6: a working folder that does not exist: error toast, no run, no hang.
  Focus-HomeDeck
  Open-Settings 'badcwd' 'Gamma Fixture'
  Check 'badcwd_invoked' (Invoke-Id 'game-settings-cwd') 'InvokePattern'
  [void](Wait-State 'badcwd_keyboard' 'field=cwd')
  Focus-HomeDeck
  foreach ($i in 1..($cwdDir.Length + 2)) { $shell.SendKeys('{BACKSPACE}'); Start-Sleep -Milliseconds 40 }
  $missing = Join-Path $cwdDir 'missing'
  TypeText $missing
  Check 'badcwd_save' (Invoke-Id 'game-settings-done') 'InvokePattern'
  [void](Wait-State 'badcwd_saved' ('cwd="' + $missing.Replace('\', '\\') + '"'))
  Close-Settings 'badcwd'
  $failBefore = TraceCount 'launch_failure '
  Start-Sleep -Milliseconds 700
  Focus-HomeDeck
  Quiet-Launch
  Key '{ENTER}'
  Check 'badcwd_failure_traced' (WaitFor { (TraceCount 'launch_failure ') -gt $failBefore } 15) ("launch_failure +{0}" -f ((TraceCount 'launch_failure ') - $failBefore))
  Start-Sleep -Milliseconds 1500
  Check 'badcwd_no_run' (@(ArgvRuns).Count -eq 1) ("argv runs={0}" -f @(ArgvRuns).Count)
  Shot 'bad_cwd_error'
  Focus-HomeDeck
  Key '{ESC}'
  Start-Sleep -Milliseconds 600
  Check 'badcwd_window_alive' (-not $proc.HasExited) 'HomeDeck still running'

  # 7: rescan and relaunch keep everything.
  $settingsBefore = OverridesJson
  Focus-HomeDeck
  Key '{ESC}'
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $shell.SendKeys('p')
  Start-Sleep -Seconds 4
  Probe
  Check 'rescan_no_duplicates' ((AppCount) -eq 3) ("apps={0}" -f (AppCount))
  Check 'rescan_keeps_settings' ((OverridesJson) -eq $settingsBefore) ("before={0} after={1}" -f $settingsBefore, (OverridesJson))
  Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force
  Start-Sleep -Seconds 1
  Start-HomeDeck
  [void](Wait-Uia 'library-open' 30)
  Check 'relaunch_keeps_settings' ((OverridesJson) -eq $settingsBefore) (OverridesJson)
  Check 'relaunch_library_open' (Invoke-Id 'library-open') 'InvokePattern'
  Check 'relaunch_folder_open' (Invoke-Id 'library-folder-open') 'InvokePattern'
  [void](Wait-Folder 'relaunch_renamed' 'Alpha Prime' 15)

  # 8: reset Gamma.
  Open-Settings 'reset' 'Gamma Fixture'
  Check 'reset_invoked' (Invoke-Id 'game-settings-reset') 'InvokePattern'
  [void](Wait-State 'reset_state' 'cwd="" name="Gamma Fixture" args=""')
  Check 'reset_json' (WaitFor { $null -eq (Overrides $gamma) } 10) (OverridesJson)
  Check 'reset_others_kept' ($null -ne (Overrides $alpha) -and $null -ne (Overrides $bravo)) (OverridesJson)
  Close-Settings 'reset'

  # 9 (Ally G10 @ 369d55d): with no settings the game starts in the
  # shortcut's "Start in" folder ($bin), never HomeDeck's own folder.
  [void](Wait-Folder 'g10_on_gamma' 'focused Gamma Fixture')
  $runsBefore = @(ArgvRuns).Count
  Start-Sleep -Milliseconds 700
  Focus-HomeDeck
  Quiet-Launch
  Key '{ENTER}'
  Check 'g10_fixture_ran' (WaitFor { @(ArgvRuns).Count -ge $runsBefore + 1 } 15) ("argv runs={0}" -f @(ArgvRuns).Count)
  Start-Sleep -Milliseconds 1500
  $runs = @(ArgvRuns)
  $last = if ($runs.Count) { $runs[$runs.Count - 1].Trim().TrimEnd('\') } else { '' }
  # %TEMP% may be an 8.3 short path (RUNNER~1), so compare the folder by
  # what is in it: the shortcut's "Start in" holds ArgvFixture.exe.
  $reported = if ($last -match '^args= cwd=(.+)$') { $Matches[1] } else { '' }
  $inStartIn = $reported -ne '' -and (Test-Path -LiteralPath (Join-Path $reported 'ArgvFixture.exe'))
  Check 'g10_start_in_folder' ($runs.Count -eq $runsBefore + 1 -and $inStartIn) ("got '{0}' expected the shortcut folder {1}" -f $last, $bin)

  Check 'settings_no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  if ($proc) { Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  Get-Process -Name 'ArgvFixture' -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("GAME_SETTINGS_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Log 'GAME_SETTINGS_SMOKE PASS'
exit 0
