# M84 art / texture stress: rapid D-pad focus changes over art-heavy
# surfaces for a fixed time, looking for the rare AMD driver crash
# (amdxx64.dll +0x9d215, 0xc0000005) and any UI-thread hang.
#
# Default (CI): fresh profile + a HOMEDECK_STEAM_ROOT fixture of $Games games,
# each with a 600x900 cover and a 3840x1240 hero (every 5th game also gets a
# 600x9000 "banner" cover and a 1000x6000 hero, which M84 bounds to
# 360x720 / 1920x1080 decodes). Bare `s` imports them; the script then pins
# the first $Pins games and seeds $Recents recent launches straight into
# library.json / recents.json while HomeDeck is stopped, and relaunches.
#
# -RealProfile (Ally): uses the existing profile and library as they are.
# Nothing is deleted, written, pinned, scanned or launched.
#
# Cycles until -Minutes is up, one key per SendKeys, -KeyMs apart:
#   1. Library folder: library-open, library-folder-open, sweeps
#      Right x8 / Down x3 / Left x8 / Up x3 (tiles, folder portrait, hero
#      backdrop crossfades), library-folder-back.
#   2. Search: bare `y` (on-screen keyboard hidden with {ESC} when a
#      controller is attached), types $Query, sweeps Down / Up over results,
#      {ESC} until Search is closed. Never Enter.
#   3. Home layouts: Invoke appearance-layout-carousel (Right / Left sweeps),
#      -xmb (Down / Up sweeps), -standard (Right / Down / Left / Up).
#   4. Jump back in (Standard): {UP} into the strip, Right / Left sweeps,
#      {ESC} back to the grid.
# Never Enter / A, so no game is launched; letter keys are only sent while
# Search is open. HomeDeck is brought to the foreground before every phase
# so keys never reach another window.
#
# -EmptyHome (CI): the same fixture, but no pins and no recents are seeded,
# like an Ally profile whose Standard Home is empty. Jump back in must SKIP.
#
# Phases with nothing to move over SKIP with a reason instead of failing:
# Jump back in with no recents, and a Home layout whose sweep moved nothing
# while it showed no games (`index=0/0`). Library folder and Search never
# skip: they must run and move focus on every profile.
#
# Gates (any one fails the run):
#   - the homedeck.exe process is alive at the end (no crash / exit),
#   - 0 hung WM_NULL probes (SendMessageTimeout 2s, SMTO_ABORTIFHUNG after
#     every key),
#   - no Application Error (event 1000) or WER (1001) entry naming
#     homedeck.exe since the run started,
#   - folder and search ran and moved focus (`game-art-state` /
#     `search-state` changed); every other phase either did the same
#     (`home-layout-state` / `jump-back-state`) or SKIPped for no content.
# Screenshots + a summary land in smoke-art-stress\.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [double]$Minutes = 2,
  [int]$KeyMs = 45,
  [int]$Games = 30,
  [int]$Pins = 12,
  [int]$Recents = 6,
  [string]$Query = 'art',
  [switch]$RealProfile,
  # Fixture without pins / recents (an empty Standard Home).
  [switch]$EmptyHome,
  # Extra runner arguments, e.g. '--renderer=skia' (M84 opt-in).
  [string]$ExtraArgs = ''
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdStress {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$recentsFile = Join-Path $profileDir 'recents.json'
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
$shots = Join-Path $PWD 'smoke-art-stress'
New-Item -ItemType Directory -Force -Path $shots | Out-Null
$failures = New-Object System.Collections.Generic.List[string]
$script:probes = 0
$script:hung = 0
$script:keys = 0
$phaseRuns = @{ folder = 0; search = 0; carousel = 0; xmb = 0; standard = 0; jump = 0 }
$phaseMoves = @{ folder = 0; search = 0; carousel = 0; xmb = 0; standard = 0; jump = 0 }
# Phase -> why it had nothing to stress (empty Home, no recents).
$phaseSkips = @{}
# Pinned games total from `home-layout-state` (`index=<i>/<total>`), or -1.
function LayoutTotal() {
  $m = [regex]::Match((UiaName 'home-layout-state'), ' index=\d+/(\d+)')
  if ($m.Success) { return [int]$m.Groups[1].Value }
  return -1
}
$runStart = Get-Date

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
function ScanEnds([string]$label) {
  if (-not (Test-Path $trace)) { return 0 }
  return @(Select-String -Path $trace -SimpleMatch "scan_end $label ").Count
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Alive() { return ($null -ne $proc) -and -not $proc.HasExited }
function Probe() {
  if ($hwnd -eq [IntPtr]::Zero -or -not (Alive)) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdStress]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
    $script:hung++
    Log ("  HUNG WM_NULL probe #{0}" -f $script:probes)
  }
}
function WaitFor([scriptblock]$cond, [int]$timeoutSec) {
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    if (& $cond) { return $true }
    if (-not (Alive)) { return $false }
    Probe
    Start-Sleep -Milliseconds 150
  }
  return [bool](& $cond)
}
function Focus-HomeDeck() {
  for ($i = 0; $i -lt 5; $i++) {
    if (-not (Alive)) { return $false }
    [void][HdStress]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 200
    if ([HdStress]::GetForegroundWindow() -eq $hwnd) { return $true }
  }
  Log 'warn: HomeDeck is not foreground; skipping keys for this phase'
  return $false
}
function Find-Uia([string]$automationId) {
  if (-not (Alive)) { return $null }
  try {
    $root = [Windows.Automation.AutomationElement]::FromHandle($hwnd)
    $cond = New-Object Windows.Automation.PropertyCondition(
      [Windows.Automation.AutomationElement]::AutomationIdProperty, $automationId)
    return $root.FindFirst([Windows.Automation.TreeScope]::Descendants, $cond)
  } catch { return $null }
}
function UiaName([string]$automationId) {
  $el = Find-Uia $automationId
  if ($null -eq $el) { return '' }
  try { return [string]$el.Current.Name } catch { return '' }
}
function Invoke-Id([string]$automationId, [int]$timeoutSec = 10) {
  $el = $null
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline -and $null -eq $el -and (Alive)) {
    $el = Find-Uia $automationId
    if ($null -eq $el) { Probe; Start-Sleep -Milliseconds 150 }
  }
  $pattern = $null
  try {
    if ($el -and $el.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
      $pattern.Invoke()
      return $true
    }
  } catch { Log "  invoke $automationId failed: $_" }
  return $false
}
function Shot([string]$label) {
  try {
    $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
    [Drawing.Graphics]::FromImage($bmp).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
    $bmp.Save((Join-Path $shots "stress_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
# One key, a short gap, a WM_NULL probe. Fast on purpose: the Ally crash
# came during quick focus moves over art with crossfades running.
function Key([string]$keys) {
  if (-not (Alive)) { return }
  $shell.SendKeys($keys)
  $script:keys++
  Start-Sleep -Milliseconds $KeyMs
  Probe
}
function Sweep([string]$phase, [string]$peer, [string[]]$keys) {
  $before = UiaName $peer
  $seen = @{}
  foreach ($k in $keys) {
    Key $k
    if (($script:keys % 4) -eq 0) {
      $name = UiaName $peer
      if ($name) { $seen[$name] = $true }
    }
  }
  Start-Sleep -Milliseconds 300
  $after = UiaName $peer
  if ($after) { $seen[$after] = $true }
  $moved = @($seen.Keys | Where-Object { $_ -ne $before }).Count
  $phaseMoves[$phase] += $moved
}
function Repeat([string]$key, [int]$n) { return @(1..$n | ForEach-Object { $key }) }
function Start-HomeDeck() {
  $script:hwnd = [IntPtr]::Zero
  if ($ExtraArgs) {
    $script:proc = Start-Process $Exe -ArgumentList $ExtraArgs -PassThru
  } else {
    $script:proc = Start-Process $Exe -PassThru
  }
  $deadline = (Get-Date).AddSeconds(60)
  while ((Get-Date) -lt $deadline -and $script:hwnd -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 250
    $script:proc.Refresh()
    $script:hwnd = $script:proc.MainWindowHandle
  }
  if ($script:hwnd -eq [IntPtr]::Zero) { throw 'HomeDeck window never appeared' }
}
function Save-Jpeg([string]$path, [int]$w, [int]$h, [Drawing.Color]$color, [string]$text) {
  New-Item -ItemType Directory -Force -Path (Split-Path $path) | Out-Null
  $bmp = New-Object Drawing.Bitmap $w, $h
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.Clear($color)
  $font = New-Object Drawing.Font 'Arial', 48
  $g.DrawString($text, $font, [Drawing.Brushes]::White, 20, 20)
  $g.Dispose()
  $bmp.Save($path, [Drawing.Imaging.ImageFormat]::Jpeg)
  $bmp.Dispose()
}
function Write-Manifest([string]$steamapps, [string]$appId, [string]$name) {
  [IO.File]::WriteAllText((Join-Path $steamapps "appmanifest_$appId.acf"),
    ("`"AppState`"`n{{`n`t`"appid`"`t`t`"{0}`"`n`t`"name`"`t`t`"{1}`"`n`t`"StateFlags`"`t`t`"4`"`n}}`n" -f $appId, $name))
}
# Application Error 1000 / WER 1001 entries for homedeck.exe since $since.
function CrashEvents([datetime]$since) {
  try {
    return @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Id = 1000, 1001; StartTime = $since } -ErrorAction Stop |
      Where-Object { $_.Message -match 'homedeck\.exe' })
  } catch {
    if ("$_" -match 'No events were found') { return @() }
    Log "  warn: event log read failed: $_"
    return @()
  }
}

# Home is up when `home-layout-state` is visible: the app shows it on the
# Home tab in every layout, including an empty Standard Home with no pins
# and no recents (M75; hidden on every other tab). Ally FAIL @ d143d86: the
# old test also wanted jump-back-state or Carousel / XMB, which an
# unpinned, recents-less Standard Home never has.
function OnHome() {
  return ((UiaName 'home-layout-state') -match '^layout=(standard|carousel|xmb) ')
}
function Go-Home() {
  if (OnHome) { return $true }
  if (-not (Focus-HomeDeck)) { return $false }
  foreach ($i in 1..3) {
    Key '{ESC}'
    if (WaitFor { OnHome } 1) { return $true }
  }
  foreach ($i in 1..4) {
    Key '{PGUP}'
    if (WaitFor { OnHome } 2) { return $true }
  }
  Log ("  warn: Home not reached (layout='{0}')" -f (UiaName 'home-layout-state'))
  return $false
}

function Phase-Folder() {
  if (-not (Go-Home)) { return }
  if (-not (Invoke-Id 'library-open')) { Log '  warn: library-open missing'; return }
  if (-not (Invoke-Id 'library-folder-open')) { Log '  warn: library-folder-open missing'; return }
  [void](WaitFor { (UiaName 'game-art-state') -match 'game=' } 10)
  if (-not (Focus-HomeDeck)) { return }
  $phaseRuns.folder++
  Sweep 'folder' 'game-art-state' ((Repeat '{RIGHT}' 8) + (Repeat '{DOWN}' 3) + (Repeat '{LEFT}' 8) + (Repeat '{UP}' 3))
  if ($phaseRuns.folder -eq 1) { Shot 'folder' }
  [void](Invoke-Id 'library-folder-back' 5)
}
function Phase-Search() {
  if (-not (Go-Home)) { return }
  if (-not (Focus-HomeDeck)) { return }
  Key 'y'
  if (-not (WaitFor { (UiaName 'search-state') -ne '' } 5)) { Log '  warn: Search did not open'; return }
  if ((UiaName 'search-state') -match ' keyboard=on') { Key '{ESC}' }
  foreach ($ch in $Query.ToCharArray()) { Key ([string]$ch) }
  [void](WaitFor { (UiaName 'search-state') -match "query=$([regex]::Escape($Query)) results=[1-9]" } 5)
  $phaseRuns.search++
  Sweep 'search' 'search-state' ((Repeat '{DOWN}' 6) + (Repeat '{UP}' 6) + (Repeat '{DOWN}' 6) + (Repeat '{UP}' 6))
  if ($phaseRuns.search -eq 1) { Shot 'search' }
  foreach ($i in 1..4) {
    if ((UiaName 'search-state') -eq '') { break }
    Key '{ESC}'
    Start-Sleep -Milliseconds 150
  }
}
function Phase-Layout([string]$layout, [string[]]$keys) {
  if (-not (Go-Home)) { return }
  if (-not (Invoke-Id "appearance-layout-$layout")) { Log "  warn: appearance-layout-$layout missing"; return }
  [void](WaitFor { (UiaName 'home-layout-state') -match "^layout=$layout" } 5)
  if (-not (Focus-HomeDeck)) { return }
  $total = LayoutTotal
  $movesBefore = $phaseMoves[$layout]
  $phaseRuns[$layout]++
  Sweep $layout 'home-layout-state' $keys
  if ($phaseRuns[$layout] -eq 1) { Shot $layout }
  if ($phaseMoves[$layout] -eq $movesBefore -and $total -eq 0) {
    $phaseSkips[$layout] = "no pinned games on Home ('$(UiaName 'home-layout-state')')"
  }
}
function Phase-JumpBack() {
  if (-not (Go-Home)) { return }
  if ((UiaName 'home-layout-state') -notmatch '^layout=standard') {
    [void](Invoke-Id 'appearance-layout-standard')
    [void](WaitFor { (UiaName 'home-layout-state') -match '^layout=standard ' } 5)
  }
  # The strip's peer reads count=0 when Recents is empty or the strip is
  # switched off; it is hidden until Recents has been read.
  [void](WaitFor { (UiaName 'jump-back-state') -ne '' } 3)
  $strip = UiaName 'jump-back-state'
  if ($strip -notmatch 'count=[1-9]') {
    $phaseSkips.jump = "no Jump back in cards (jump-back-state='$strip')"
    return
  }
  if (-not (Focus-HomeDeck)) { return }
  $inStrip = $false
  foreach ($i in 1..4) {
    Key '{UP}'
    if (WaitFor { (UiaName 'jump-back-state') -match 'focus=(?!none)' } 1) { $inStrip = $true; break }
  }
  if (-not $inStrip) { Log ("  warn: Jump back in not focused: '{0}'" -f (UiaName 'jump-back-state')); return }
  $phaseSkips.Remove('jump')
  $phaseRuns.jump++
  Sweep 'jump' 'jump-back-state' ((Repeat '{RIGHT}' 6) + (Repeat '{LEFT}' 6) + (Repeat '{RIGHT}' 6) + (Repeat '{LEFT}' 6))
  if ($phaseRuns.jump -eq 1) { Shot 'jump_back' }
  Key '{ESC}'
}

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-art-stress'
try {
  if (-not $RealProfile) {
    # Fixture: $Games Steam games with real cover + hero art.
    Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
    $steam = Join-Path $fixtureRoot 'Steam'
    $steamapps = Join-Path $steam 'steamapps'
    $cache = Join-Path $steam 'appcache\librarycache'
    New-Item -ItemType Directory -Force -Path $steamapps, $cache | Out-Null
    foreach ($n in 1..$Games) {
      $id = 9400000 + $n
      $nn = '{0:D2}' -f $n
      Write-Manifest $steamapps "$id" "Art Stress $nn"
      $tint = [Drawing.Color]::FromArgb(30 + (7 * $n) % 200, 40, 90 + (5 * $n) % 160)
      if ($n % 5 -eq 0) {
        Save-Jpeg (Join-Path $cache "${id}_library_600x900.jpg") 600 9000 $tint "BANNER $nn"
        Save-Jpeg (Join-Path $cache "${id}_library_hero.jpg") 1000 6000 $tint "TALL HERO $nn"
      } else {
        Save-Jpeg (Join-Path $cache "${id}_library_600x900.jpg") 600 900 $tint "COVER $nn"
        Save-Jpeg (Join-Path $cache "${id}_library_hero.jpg") 3840 1240 $tint "HERO $nn"
      }
    }
    Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
    Remove-Item -Force $trace -ErrorAction SilentlyContinue
    $env:HOMEDECK_STEAM_ROOT = $steam
    Start-HomeDeck
    [void](WaitFor { $null -ne (Find-Uia 'library-open') } 30)
    [void](Focus-HomeDeck)
    $ends0 = ScanEnds 'steam'
    $shell.SendKeys('s')
    $imported = WaitFor { (AppCount) -ge $Games -and (ScanEnds 'steam') -gt $ends0 } 90
    Check 'stress_fixture_imported' $imported ("apps={0} of {1}" -f (AppCount), $Games)

    if ($EmptyHome) {
      # Leave Home as the import left it: no pins, no recents.
      Remove-Item Env:HOMEDECK_STEAM_ROOT
      Check 'stress_empty_home_profile' (WaitFor { (UiaName 'home-layout-state') -match ' index=\d+/0 ' } 15) ("home-layout-state='{0}' jump-back-state='{1}'" -f (UiaName 'home-layout-state'), (UiaName 'jump-back-state'))
    } else {
    # Pins + recents written while stopped (no launches, no pin keys).
    Stop-Process -Id $proc.Id -Force
    [void]$proc.WaitForExit(10000)
    Start-Sleep -Milliseconds 500
    $apps = @((LibJson).apps)
    $pinIds = @($apps | Select-Object -First $Pins | ForEach-Object { [string]$_.id })
    $raw = Get-Content $lib -Raw
    $slots = '"slots":[' + (($pinIds | ForEach-Object { '"' + $_ + '"' }) -join ',') + ']'
    $pattern = '"home"\s*:\s*\{\s*"slots"\s*:\s*\[[^\]]*\]'
    if ($raw -match $pattern) {
      $raw = [regex]::Replace($raw, $pattern, ('"home":{' + $slots))
    } else {
      $raw = [regex]::Replace($raw, '^\s*\{', ('{"home":{' + $slots + '},'))
    }
    [IO.File]::WriteAllText($lib, $raw)
    $now = [DateTime]::UtcNow
    $entries = @()
    $i = 0
    foreach ($app in ($apps | Select-Object -Skip 2 -First $Recents)) {
      $i++
      $entries += [ordered]@{
        id = [string]$app.id; name = [string]$app.name
        launchedAt = $now.AddMinutes(-10 * $i).ToString('o')
        endedAt = $now.AddMinutes(-10 * $i + 5).ToString('o')
        launches = 1
      }
    }
    [IO.File]::WriteAllText($recentsFile, ([ordered]@{ version = 1; entries = $entries } | ConvertTo-Json -Depth 5))
    Start-HomeDeck
    Remove-Item Env:HOMEDECK_STEAM_ROOT
    Check 'stress_pins_seeded' (WaitFor { (UiaName 'jump-back-state') -match 'count=[1-9]' } 30) ("jump-back-state='{0}' pins={1}" -f (UiaName 'jump-back-state'), $pinIds.Count)
    }
  } else {
    Log 'Real profile: nothing is deleted, written, scanned, pinned or launched.'
    $running = @(Get-Process homedeck -ErrorAction SilentlyContinue)
    if ($running.Count -gt 0) {
      throw ("Close HomeDeck first (running pid {0}); the stress run starts its own instance." -f (($running | ForEach-Object { $_.Id }) -join ','))
    }
    Start-HomeDeck
    [void](WaitFor { $null -ne (Find-Uia 'library-open') } 60)
  }
  # Every profile starts on Home, pinned or not (Ally FAIL @ d143d86).
  Check 'stress_home_detected' (WaitFor { OnHome } 30) ("home-layout-state='{0}' jump-back-state='{1}'" -f (UiaName 'home-layout-state'), (UiaName 'jump-back-state'))
  $layoutBefore = (UiaName 'home-layout-state') -replace '^layout=(\w+).*', '$1'
  Log ("renderer trace: {0}" -f ((Get-Content $trace -ErrorAction SilentlyContinue | Select-String -SimpleMatch ' renderer ' | Select-Object -Last 1) -join ''))

  # Stress loop.
  $deadline = (Get-Date).AddMinutes($Minutes)
  $cycle = 0
  while ((Get-Date) -lt $deadline -and (Alive)) {
    $cycle++
    Phase-Folder
    if (-not (Alive)) { break }
    Phase-Search
    if (-not (Alive)) { break }
    Phase-Layout 'carousel' ((Repeat '{RIGHT}' 10) + (Repeat '{LEFT}' 10))
    if (-not (Alive)) { break }
    Phase-Layout 'xmb' ((Repeat '{DOWN}' 10) + (Repeat '{UP}' 10))
    if (-not (Alive)) { break }
    Phase-Layout 'standard' ((Repeat '{RIGHT}' 5) + (Repeat '{DOWN}' 2) + (Repeat '{LEFT}' 5) + (Repeat '{UP}' 2))
    if (-not (Alive)) { break }
    Phase-JumpBack
    Log ("cycle {0}: keys={1} probes={2} hung={3} runs={4}" -f $cycle, $script:keys, $script:probes, $script:hung,
      (($phaseRuns.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ' '))
  }

  $alive = Alive
  if (-not $alive) { Log ("  homedeck.exe exited, code {0}" -f $(try { $proc.ExitCode } catch { '?' })) }
  Shot 'end'
  Check 'stress_process_alive' $alive ("after {0:N1} min, {1} cycles, {2} keys" -f ((Get-Date) - $runStart).TotalMinutes, $cycle, $script:keys)
  Check 'stress_no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
  Start-Sleep -Seconds 2
  $events = CrashEvents $runStart
  foreach ($e in $events) { Log ("  event {0} {1}: {2}" -f $e.Id, $e.TimeCreated, ($e.Message -replace '\s+', ' ')) }
  Check 'stress_no_application_error' ($events.Count -eq 0) ("{0} Application Error / WER entries for homedeck.exe" -f $events.Count)
  foreach ($phase in 'folder', 'search', 'carousel', 'xmb', 'standard', 'jump') {
    $ran = $phaseRuns[$phase] -gt 0 -and $phaseMoves[$phase] -gt 0
    $detail = "runs={0} focus changes seen={1}" -f $phaseRuns[$phase], $phaseMoves[$phase]
    # Library folder and Search always have content: never skipped.
    if (-not $ran -and $phase -notin 'folder', 'search' -and $phaseSkips.ContainsKey($phase)) {
      Log ("CHECK stress_phase_{0}: SKIP -- {1} ({2})" -f $phase, $phaseSkips[$phase], $detail)
      continue
    }
    Check "stress_phase_$phase" $ran $detail
  }
  if ($EmptyHome) {
    Check 'stress_empty_home_jump_skipped' ($phaseSkips.ContainsKey('jump') -and $phaseRuns.jump -eq 0) ("skip='{0}'" -f $phaseSkips['jump'])
  }
  # Leave the Ally on the layout it started with.
  if ($RealProfile -and $alive -and $layoutBefore -match '^(standard|carousel|xmb)$') {
    if (Go-Home) { [void](Invoke-Id "appearance-layout-$layoutBefore" 5) }
  }
  [IO.File]::WriteAllText((Join-Path $shots 'summary.txt'),
    ("minutes={0:N1} cycles={1} keys={2} probes={3} hung={4} alive={5} events={6} runs={7} moves={8} skipped={9}" -f
      ((Get-Date) - $runStart).TotalMinutes, $cycle, $script:keys, $script:probes, $script:hung, $alive, $events.Count,
      (($phaseRuns.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ','),
      (($phaseMoves.GetEnumerator() | Sort-Object Name | ForEach-Object { "$($_.Name)=$($_.Value)" }) -join ','),
      (($phaseSkips.Keys | Sort-Object) -join ',')))
} finally {
  if (-not $RealProfile -and $proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  if (-not $RealProfile) { Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue }
  if (Test-Path $trace) { Copy-Item $trace (Join-Path $shots 'scan-trace.txt') -ErrorAction SilentlyContinue }
}

if ($failures.Count -gt 0) {
  Log ("ART_STRESS FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'ART_STRESS PASS'
exit 0
