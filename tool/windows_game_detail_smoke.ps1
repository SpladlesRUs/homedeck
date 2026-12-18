# CI smoke for M68 "game detail page".
# Drives the release build through UIA (same as the Ally harness) and the
# runner's bare-key hook (SendKeys `p`, `-`, arrows, Enter, Esc):
#   1. Fresh profile + a HOMEDECK_START_MENU_ROOT fixture: three shortcuts to
#      .cmd scripts that append to their own marker file when launched. No
#      game-detail peer on the empty Home; bare `p` imports the games.
#   2. Library → open the folder → {RIGHT} to Bravo. Invoke
#      `game-detail-open`: `game-detail-state` reads
#      "game=Detail Game Bravo source=other pinned=no"; Invoke
#      `game-detail-pin` → pinned=yes (library.json Home pin); Invoke
#      `game-detail-back` → page gone, folder focus still on Bravo.
#   3. Bare `-` opens the page for Bravo; {RIGHT}{ENTER} unpins exactly once,
#      {ENTER} pins again; {ESC} returns focus to Bravo.
#   4. Bare `-` then {ENTER} (Play is selected first) launches Bravo only
#      (its marker, not Alpha's / Charlie's); the page is closed.
#   5. {RIGHT} to Charlie, Invoke `game-detail-open` + `game-detail-play`
#      launches Charlie.
#   6. Relaunch on Home: {RIGHT} to the Bravo pin, bare `-` opens its page
#      (pinned=yes), {ESC} returns focus to the Bravo pin.
#   7. Fresh profile + a Steam fixture and a fake HKCU `steam:` protocol
#      handler that logs each URI, and every launch held 1.2s like the
#      Ally's Steam handler: UIA `game-detail-play`, Enter on the page, Enter
#      on the tile and Enter in the Recents drawer each launch exactly that
#      steam://rungameid once (no `launch_dedup_dropped` either) while a UIA
#      client keeps polling.
# WM_NULL probes (SendMessageTimeout 2s, SMTO_ABORTIFHUNG) run after every
# key and poll, except for 4s after each Play: zero hung probes. Screenshots land in smoke-detail\.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe')
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
# M69: fresh profiles must land on the empty Library, not first-run setup.
$env:HOMEDECK_SKIP_FIRST_RUN = '1'
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdDetail {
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
$shots = Join-Path $PWD 'smoke-detail'
New-Item -ItemType Directory -Force -Path $shots | Out-Null
$failures = New-Object System.Collections.Generic.List[string]
$script:probes = 0
$script:hung = 0
$script:probeQuietUntil = [DateTime]::MinValue
$script:steamKeyCreated = $false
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
function HomePins() {
  $j = LibJson
  if ($null -eq $j -or $null -eq $j.home) { return 0 }
  return @($j.home.slots | Where-Object { $_ }).Count
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  if ((Get-Date) -lt $script:probeQuietUntil) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdDetail]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdDetail]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdDetail]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "detail_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdDetail]::Children($hwnd))
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 40 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
  } catch { Log "  uia dump failed: $_" }
  $trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
  if (Test-Path $trace) {
    Get-Content $trace | Select-Object -Last 40 | ForEach-Object { Log "  trace: $_" }
  }
  Shot "diag_$label"
}
function Wait-Name([string]$label, [string]$automationId, [string]$expected, [int]$timeoutSec = 10) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ok = WaitFor { (UiaName $automationId).Contains($expected) } $timeoutSec
  Check $label $ok ("after {0:N0}ms {1}='{2}' expected~'{3}'" -f $sw.ElapsedMilliseconds, $automationId, (UiaName $automationId), $expected)
  if (-not $ok) { Dump-Diag $label }
  return $ok
}
function Wait-State([string]$label, [string]$expected, [int]$timeoutSec = 10) {
  return (Wait-Name $label 'game-detail-state' $expected $timeoutSec)
}
function Wait-Closed([string]$label) {
  $ok = Wait-Gone 'game-detail-state' 10
  Check $label $ok 'game-detail-state / play / pin / back hidden'
  if ($ok) {
    Check "${label}_buttons_hidden" ($null -eq (Find-Uia 'game-detail-play') -and $null -eq (Find-Uia 'game-detail-pin') -and $null -eq (Find-Uia 'game-detail-back')) 'page peers gone'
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
# Play hands off to the existing ShellExecute launch path (fullscreen on
# launch, console window of the fixture .cmd); probes resume 4s later.
function Quiet-Launch() { $script:probeQuietUntil = (Get-Date).AddSeconds(4) }
# App trace lines (`<epochMs> <event>`), e.g. detail_play_begin / _end.
function TraceCount([string]$traceEvent) {
  $trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
  return @((Get-HdCompleteTrace -Path $trace -Window $hwnd) | Where-Object { $_ -match " $traceEvent\b" }).Count
}
function Plays([string]$game) {
  $marker = Join-Path $markers "$game.txt"
  if (-not (Test-Path $marker)) { return 0 }
  return @(Get-Content $marker | Where-Object { $_ -match 'played' }).Count
}

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-detail'
$markers = Join-Path $fixtureRoot 'markers'
try {
  # 1: fixture + fresh profile.
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
  $programs = Join-Path $fixtureRoot 'Programs'
  $scripts = Join-Path $fixtureRoot 'scripts'
  New-Item -ItemType Directory -Force -Path $programs, $scripts, $markers | Out-Null
  foreach ($game in 'Alpha', 'Bravo', 'Charlie') {
    $cmd = Join-Path $scripts "detail-$game.cmd"
    $body = "@echo played>>`"{0}`"`r`n" -f (Join-Path $markers "$game.txt")
    # Charlie is a native "game" that takes the foreground for ~6s (music
    # must stay ducked while it is in front, and return after it exits).
    if ($game -eq 'Charlie') { $body += "@ping -n 7 127.0.0.1 >nul`r`n" }
    [IO.File]::WriteAllText($cmd, $body)
    $lnk = $shell.CreateShortcut((Join-Path $programs "Detail Game $game.lnk"))
    $lnk.TargetPath = $cmd
    $lnk.WorkingDirectory = $scripts
    $lnk.WindowStyle = $(if ($game -eq 'Charlie') { 1 } else { 7 })
    $lnk.Save()
  }
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force (Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt') -ErrorAction SilentlyContinue
  $env:HOMEDECK_START_MENU_ROOT = $programs
  Start-HomeDeck
  Remove-Item Env:HOMEDECK_START_MENU_ROOT

  $tab = Wait-Uia 'library-open' 30
  Check 'detail_library_open_found' ($null -ne $tab) 'AutomationId library-open on Home'
  Check 'detail_open_hidden_on_empty_home' ($null -eq (Find-Uia 'game-detail-open') -and $null -eq (Find-Uia 'game-detail-state')) 'no game-detail peer while the library is empty'

  Focus-HomeDeck
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ends0 = ScanEnds 'start_menu'
  $shell.SendKeys('p')
  $imported = WaitFor { (AppCount) -ge 3 -and (ScanEnds 'start_menu') -gt $ends0 } 60
  Check 'detail_scan_p' $imported ("apps={0} after {1:N0}ms" -f (AppCount), $sw.ElapsedMilliseconds)

  # 2: Library folder → Bravo; open / pin / back through UIA.
  Check 'detail_library_open_invoked' (Invoke-Id 'library-open') 'InvokePattern'
  Check 'detail_folder_open_invoked' (Invoke-Id 'library-folder-open') 'InvokePattern'
  [void](Wait-Name 'detail_folder_alpha' 'library-folder-page' 'focused Detail Game Alpha' 15)
  Focus-HomeDeck
  Key '{RIGHT}'
  [void](Wait-Name 'detail_folder_bravo' 'library-folder-page' 'focused Detail Game Bravo')
  $folderBefore = UiaName 'library-folder-page'
  $open = Wait-Uia 'game-detail-open' 10
  Check 'detail_open_peer_visible' ($null -ne $open) 'game-detail-open while a game tile is focused'
  if ($null -eq $open) { Dump-Diag 'open_peer_miss' }

  Check 'detail_open_invoked' (Invoke-Id 'game-detail-open') 'InvokePattern'
  [void](Wait-State 'detail_state_uia' 'game=Detail Game Bravo source=other pinned=no')
  Check 'detail_open_peer_hidden' (Wait-Gone 'game-detail-open' 5) 'game-detail-open hidden while the page is open'
  Check 'detail_folder_peers_hidden' (Wait-Gone 'library-folder-page' 5) 'folder peers hidden under the page'
  Start-Sleep -Milliseconds 800
  Shot 'page_bravo'

  Check 'detail_pin_invoked' (Invoke-Id 'game-detail-pin') 'InvokePattern'
  [void](Wait-State 'detail_pin_yes' 'game=Detail Game Bravo source=other pinned=yes')
  Check 'detail_pin_persisted' (WaitFor { (HomePins) -eq 1 } 10) ("home pins={0}" -f (HomePins))

  Check 'detail_back_invoked' (Invoke-Id 'game-detail-back') 'InvokePattern'
  Wait-Closed 'detail_back_closed'
  $folderAfter = ''
  $restored = WaitFor { $script:folderAfter = UiaName 'library-folder-page'; $script:folderAfter -eq $folderBefore } 10
  Check 'detail_back_same_tile_and_page' $restored ("before='{0}' after='{1}'" -f $folderBefore, (UiaName 'library-folder-page'))
  Check 'detail_open_peer_back' ($null -ne (Wait-Uia 'game-detail-open' 5)) 'game-detail-open visible again'

  # 3: the key path — bare `-` opens, arrows + Enter toggle pin, Esc goes back.
  Focus-HomeDeck
  Key '-'
  [void](Wait-State 'detail_state_key' 'game=Detail Game Bravo source=other pinned=yes')
  Focus-HomeDeck
  Key '{RIGHT}'
  Key '{ENTER}'
  [void](Wait-State 'detail_key_unpin' 'pinned=no')
  Start-Sleep -Milliseconds 1200
  Check 'detail_key_unpin_once' ((UiaName 'game-detail-state').Contains('pinned=no') -and (HomePins) -eq 0) ("state='{0}' pins={1}" -f (UiaName 'game-detail-state'), (HomePins))
  Key '{ENTER}'
  [void](Wait-State 'detail_key_pin_again' 'pinned=yes')
  Check 'detail_key_pin_persisted' (WaitFor { (HomePins) -eq 1 } 10) ("home pins={0}" -f (HomePins))
  Key '{ESC}'
  Wait-Closed 'detail_esc_closed'
  [void](Wait-Name 'detail_esc_same_tile' 'library-folder-page' 'focused Detail Game Bravo')

  # 4: Play (selected first) launches Bravo through the normal launch path.
  Focus-HomeDeck
  Key '-'
  [void](Wait-State 'detail_state_before_play' 'game=Detail Game Bravo')
  Quiet-Launch
  Key '{ENTER}'
  $played = WaitFor { (Plays 'Bravo') -ge 1 } 15
  Check 'detail_play_key_launched_bravo' $played ("bravo={0} alpha={1} charlie={2}" -f (Plays 'Bravo'), (Plays 'Alpha'), (Plays 'Charlie'))
  Wait-Closed 'detail_play_closed_page'
  Start-Sleep -Milliseconds 1500
  Check 'detail_play_key_right_game_once' ((Plays 'Bravo') -eq 1 -and (Plays 'Alpha') -eq 0 -and (Plays 'Charlie') -eq 0) ("bravo={0} alpha={1} charlie={2}" -f (Plays 'Bravo'), (Plays 'Alpha'), (Plays 'Charlie'))

  # 5: UIA Play on Charlie.
  Focus-HomeDeck
  [void](Wait-Name 'detail_after_play_focus' 'library-folder-page' 'focused Detail Game Bravo')
  Key '{RIGHT}'
  [void](Wait-Name 'detail_folder_charlie' 'library-folder-page' 'focused Detail Game Charlie')
  $nativeMusicBefore = ''
  [void](WaitFor {
    $first = UiaName 'music-state'
    Start-Sleep -Milliseconds 1000
    $script:nativeMusicBefore = UiaName 'music-state'
    $first -eq $script:nativeMusicBefore -and $first.Contains('ducked=false')
  } 15)
  $nativeMusicBefore = UiaName 'music-state'
  Check 'detail_native_music_before' ($nativeMusicBefore -match '^playing=(true|false) volume=[01]\.\d\d ducked=false$') ("music-state='{0}'" -f $nativeMusicBefore)
  Check 'detail_open_charlie_invoked' (Invoke-Id 'game-detail-open') 'InvokePattern'
  [void](Wait-State 'detail_state_charlie' 'game=Detail Game Charlie source=other pinned=no')
  Quiet-Launch
  Check 'detail_play_invoked' (Invoke-Id 'game-detail-play') 'InvokePattern'
  Check 'detail_play_uia_launched_charlie' (WaitFor { (Plays 'Charlie') -ge 1 } 15) ("charlie={0} alpha={1}" -f (Plays 'Charlie'), (Plays 'Alpha'))
  Wait-Closed 'detail_play_uia_closed_page'
  Check 'detail_play_uia_path_settled' (WaitFor { (TraceCount 'detail_play_end') -ge 2 } 10) ("end={0}" -f (TraceCount 'detail_play_end'))
  # Ally: a native game in front left music playing. 3s in, Charlie's
  # window is still up: music must be ducked (or paused).
  $playSw = [Diagnostics.Stopwatch]::StartNew()
  $charlieUp = WaitFor { (Plays 'Charlie') -ge 1 } 1
  while ($playSw.ElapsedMilliseconds -lt 3000) { Start-Sleep -Milliseconds 100 }
  $inGame = UiaName 'music-state'
  $fg = [HdDetail]::GetForegroundWindow()
  Check 'detail_native_music_ducked_in_game' ($charlieUp -and ($inGame.Contains('ducked=true') -or $inGame.StartsWith('playing=false'))) ("music-state='{0}' homedeck_foreground={1}" -f $inGame, ($fg -eq $hwnd))
  # Charlie exits (~6s): the watched process returns HomeDeck to the front.
  [void](Wait-Name 'detail_native_music_back' 'music-state' $nativeMusicBefore 15)

  # 6: Home — relaunch (Home is the start tab), D-pad onto the Bravo pin.
  Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force
  Start-Sleep -Seconds 1
  Start-HomeDeck
  [void](Wait-Uia 'library-open' 30)
  Start-Sleep -Milliseconds 800
  Check 'detail_open_hidden_on_now_playing' ($null -eq (Find-Uia 'game-detail-open')) 'Now Playing focused, no game'
  Focus-HomeDeck
  $onBravo = $false
  foreach ($i in 1..3) {
    Key '{RIGHT}'
    if (WaitFor { (UiaName 'game-art-state').Contains('game=Detail Game Bravo') } 3) { $onBravo = $true; break }
  }
  Check 'detail_home_reached_bravo' $onBravo ("art='{0}'" -f (UiaName 'game-art-state'))
  Key '-'
  [void](Wait-State 'detail_home_state' 'game=Detail Game Bravo source=other pinned=yes')
  Start-Sleep -Milliseconds 800
  Shot 'page_home_bravo'
  Key '{ESC}'
  Wait-Closed 'detail_home_closed'
  [void](Wait-Name 'detail_home_same_tile' 'game-art-state' 'game=Detail Game Bravo')

  # Remove opened from detail must route one settled Enter to confirmation,
  # without launching either the removed game or the tile revealed beneath it.
  Check 'detail_remove_library_open' (Invoke-Id 'library-open') 'InvokePattern'
  Check 'detail_remove_folder_open' (Invoke-Id 'library-folder-open') 'InvokePattern'
  Focus-HomeDeck
  Key '{LEFT}{LEFT}'
  [void](Wait-Name 'detail_remove_alpha_focus' 'library-folder-page' 'focused Detail Game Alpha')
  Check 'detail_remove_open' (Invoke-Id 'game-detail-open') 'InvokePattern'
  [void](Wait-State 'detail_remove_alpha_state' 'game=Detail Game Alpha')
  # Play, Pin, Collection, Media, Game settings (M82), Remove. Navigation
  # does not confirm.
  Key '{RIGHT}{RIGHT}{RIGHT}{RIGHT}{RIGHT}'
  $alphaBeforeRemove = Plays 'Alpha'
  $bravoBeforeRemove = Plays 'Bravo'
  $charlieBeforeRemove = Plays 'Charlie'
  Key '{ENTER}'
  Wait-Closed 'detail_remove_dialog_open'
  Check 'detail_remove_waits_for_confirmation' ((AppCount) -eq 3) 'record retained before confirmation'
  Start-Sleep -Milliseconds 800
  Shot 'remove_confirmation'
  Key '{ENTER}'
  Check 'detail_remove_one_enter_persisted' (WaitFor {
    $j = LibJson
    $null -ne $j -and @($j.apps).Count -eq 2 -and
      @($j.apps | Where-Object { $_.displayName -eq 'Detail Game Alpha' }).Count -eq 0
  } 10) 'Alpha removed by one settled Enter'
  [void](Wait-Name 'detail_remove_neighbor_focused' 'library-folder-page' 'focused Detail Game Bravo')
  Start-Sleep -Milliseconds 1200
  Check 'detail_remove_zero_launches' ((Plays 'Alpha') -eq $alphaBeforeRemove -and
    (Plays 'Bravo') -eq $bravoBeforeRemove -and (Plays 'Charlie') -eq $charlieBeforeRemove) 'all three launch markers unchanged'

  # 7: Steam games (steam://rungameid) through a fake `steam:` protocol
  # handler under HKCU that logs each URI. UIA Play, Enter on the page and
  # Enter on the tile must each launch exactly that game once.
  Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force
  Start-Sleep -Seconds 1
  $steam = Join-Path $fixtureRoot 'Steam'
  $steamapps = Join-Path $steam 'steamapps'
  New-Item -ItemType Directory -Force -Path $steamapps | Out-Null
  foreach ($game in @(@('9200001', 'Detail Steam One'), @('9200002', 'Detail Steam Two'))) {
    [IO.File]::WriteAllText((Join-Path $steamapps "appmanifest_$($game[0]).acf"),
      ("`"AppState`"`n{{`n`t`"appid`"`t`t`"{0}`"`n`t`"name`"`t`t`"{1}`"`n`t`"StateFlags`"`t`t`"4`"`n}}`n" -f $game[0], $game[1]))
  }
  $fakeSteam = Join-Path $scripts 'fake-steam.cmd'
  $steamLog = Join-Path $markers 'steam-uris.txt'
  [IO.File]::WriteAllText($fakeSteam, ("@echo %~1>>`"{0}`"`r`n" -f $steamLog))
  $script:steamKeyCreated = -not (Test-Path 'HKCU:\Software\Classes\steam')
  if ($script:steamKeyCreated) {
    New-Item -Force -Path 'HKCU:\Software\Classes\steam\shell\open\command' | Out-Null
    Set-ItemProperty -Path 'HKCU:\Software\Classes\steam' -Name '(default)' -Value 'URL:Steam Protocol'
    Set-ItemProperty -Path 'HKCU:\Software\Classes\steam' -Name 'URL Protocol' -Value ''
    Set-ItemProperty -Path 'HKCU:\Software\Classes\steam\shell\open\command' -Name '(default)' -Value ("`"{0}`" /c `"{1}`" %1" -f (Join-Path $env:SystemRoot 'System32\cmd.exe'), $fakeSteam)
  } else {
    Log 'warn: HKCU steam: protocol already registered; leaving it alone'
  }
  function SteamLaunches([string]$appId) {
    if (-not (Test-Path $steamLog)) { return 0 }
    return @(Get-Content $steamLog | Where-Object { $_ -match "rungameid/$appId\b" }).Count
  }
  function SteamCounts() { return ("one={0} two={1}" -f (SteamLaunches '9200001'), (SteamLaunches '9200002')) }

  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  $env:HOMEDECK_STEAM_ROOT = $steam
  # Every Launch() waits 1.2s before ShellExecute, like the Ally's Steam
  # handler: a launch run inside the keyboard hook overruns its timeout and
  # Windows hands the same Enter on to Flutter, which launched again.
  $env:HOMEDECK_LAUNCH_DELAY_MS = '1200'
  Start-HomeDeck
  Remove-Item Env:HOMEDECK_STEAM_ROOT
  Remove-Item Env:HOMEDECK_LAUNCH_DELAY_MS
  $dedupBefore = TraceCount 'launch_dedup_dropped'
  [void](Wait-Uia 'library-open' 30)
  Focus-HomeDeck
  $ends0 = ScanEnds 'steam'
  $shell.SendKeys('s')
  Check 'detail_steam_scan_s' (WaitFor { (AppCount) -ge 2 -and (ScanEnds 'steam') -gt $ends0 } 60) ("apps={0}" -f (AppCount))
  Check 'detail_steam_library_open' (Invoke-Id 'library-open') 'InvokePattern'
  Check 'detail_steam_folder_open' (Invoke-Id 'library-folder-open') 'InvokePattern'
  [void](Wait-Name 'detail_steam_folder_one' 'library-folder-page' 'focused Detail Steam One' 15)

  # Menu music before any launch (`music-state`: playing / volume / ducked);
  # each return to HomeDeck must restore exactly this.
  # Wait until it is settled (start-up fade-in done, same value 1s apart).
  $musicBefore = ''
  [void](WaitFor {
    $first = UiaName 'music-state'
    Start-Sleep -Milliseconds 1000
    $script:musicBefore = UiaName 'music-state'
    $first -eq $script:musicBefore -and $first.Contains('ducked=false')
  } 15)
  $musicBefore = UiaName 'music-state'
  Check 'detail_music_state_peer' ($musicBefore -match '^playing=(true|false) volume=[01]\.\d\d ducked=false$') ("music-state='{0}'" -f $musicBefore)

  Check 'detail_steam_open_invoked' (Invoke-Id 'game-detail-open') 'InvokePattern'
  [void](Wait-State 'detail_steam_state' 'game=Detail Steam One source=steam pinned=no')
  Quiet-Launch
  Check 'detail_steam_play_invoked' (Invoke-Id 'game-detail-play') 'InvokePattern'
  # Keep a UIA client busy (FindFirst every 200ms) while the launch runs.
  Check 'detail_steam_uia_play_launched' (WaitFor { (SteamLaunches '9200001') -ge 1 } 15) (SteamCounts)
  Wait-Closed 'detail_steam_uia_play_closed_page'
  Start-Sleep -Milliseconds 3000
  Check 'detail_steam_uia_play_once' ((SteamLaunches '9200001') -eq 1 -and (SteamLaunches '9200002') -eq 0) (SteamCounts)
  Focus-HomeDeck
  [void](Wait-Name 'detail_music_back_after_uia_play' 'music-state' $musicBefore)

  Focus-HomeDeck
  Key '-'
  [void](Wait-State 'detail_steam_state_key' 'game=Detail Steam One source=steam')
  Quiet-Launch
  Key '{ENTER}'
  Check 'detail_steam_enter_play_launched' (WaitFor { (SteamLaunches '9200001') -ge 2 } 15) (SteamCounts)
  Wait-Closed 'detail_steam_enter_play_closed_page'
  Start-Sleep -Milliseconds 3000
  Check 'detail_steam_enter_play_once' ((SteamLaunches '9200001') -eq 2 -and (SteamLaunches '9200002') -eq 0) (SteamCounts)

  # Tile Enter after the page was open and closed (runner mirror path).
  Focus-HomeDeck
  [void](Wait-Name 'detail_steam_back_on_one' 'library-folder-page' 'focused Detail Steam One')
  Key '{RIGHT}'
  [void](Wait-Name 'detail_steam_folder_two' 'library-folder-page' 'focused Detail Steam Two')
  Start-Sleep -Milliseconds 500
  Quiet-Launch
  Key '{ENTER}'
  Check 'detail_steam_tile_enter_launched' (WaitFor { (SteamLaunches '9200002') -ge 1 } 15) (SteamCounts)
  Start-Sleep -Milliseconds 3000
  Check 'detail_steam_tile_enter_once' ((SteamLaunches '9200002') -eq 1 -and (SteamLaunches '9200001') -eq 2) (SteamCounts)
  Focus-HomeDeck
  [void](Wait-Name 'detail_music_back_after_steam' 'music-state' $musicBefore)

  # Recents drawer Enter: the drawer's first row is Two (latest launch).
  [void](Wait-Uia 'recents-open' 15)
  Check 'detail_steam_recents_open' (Invoke-Id 'recents-open') 'InvokePattern'
  Start-Sleep -Milliseconds 800
  Focus-HomeDeck
  Quiet-Launch
  $shell.SendKeys('{ENTER}')
  Check 'detail_steam_recents_enter_launched' (WaitFor { (SteamLaunches '9200002') -ge 2 } 15) (SteamCounts)
  Start-Sleep -Milliseconds 3000
  Check 'detail_steam_recents_enter_once' ((SteamLaunches '9200002') -eq 2 -and (SteamLaunches '9200001') -eq 2) (SteamCounts)

  # One confirm per press, so the runner's same-path guard never fired.
  $dedup = (TraceCount 'launch_dedup_dropped') - $dedupBefore
  Check 'detail_steam_no_duplicate_launch' ($dedup -eq 0) ("launch_dedup_dropped={0} dispatch={1}" -f $dedup, (TraceCount 'launch_dispatch'))
  Focus-HomeDeck
  [void](Wait-Name 'detail_music_back_after_recents' 'music-state' $musicBefore)

  # Every detail Play (Bravo key, Charlie UIA, Steam UIA, Steam Enter) must
  # finish its whole launch path (music duck + fullscreen), and none may be
  # dropped as busy. A duck fade superseded by the unduck when the launched
  # console hands focus back used to hang the path and drop the next Play.
  $settled = WaitFor { (TraceCount 'detail_play_end') -ge 4 } 10
  $playTrace = "begin={0} launched={1} end={2} dropped={3} fade_superseded={4}" -f (TraceCount 'detail_play_begin'), (TraceCount 'detail_play_launched'), (TraceCount 'detail_play_end'), (TraceCount 'detail_play_dropped'), (TraceCount 'music_fade_superseded')
  Check 'detail_play_paths_settled' ($settled -and (TraceCount 'detail_play_begin') -eq 4 -and (TraceCount 'detail_play_dropped') -eq 0) $playTrace

  Check 'detail_no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  if ($proc) { Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  if ($script:steamKeyCreated) { Remove-Item -Recurse -Force 'HKCU:\Software\Classes\steam' -ErrorAction SilentlyContinue }
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("DETAIL_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Log 'DETAIL_SMOKE PASS'
exit 0
