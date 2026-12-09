# CI smoke for M65 "real game hero and cover art".
# Drives the release build through UIA (same as the Ally harness) and the
# runner's bare-key hook (SendKeys `s`, `h`, arrows):
#   1. Fresh profile + a HOMEDECK_STEAM_ROOT fixture: three named games
#      (Alpha: flat librarycache layout, Bravo: newer <appid>/ subfolder
#      layout, Charlie: no art) plus filler games that all carry art. Bare
#      `s` imports them (Library only).
#   2. Library → open the folder → `game-art-state` Name reads
#      "art=steam hero=yes game=Art Game Alpha"; {RIGHT} → Bravo (steam);
#      {RIGHT} → Charlie "art=placeholder hero=no".
#   3. D-pad through every page of art-heavy rows and back while WM_NULL
#      probes (SendMessageTimeout 2s, SMTO_ABORTIFHUNG) run after every key
#      and every poll: zero hung probes.
#   4. Bare `h` pins Charlie (the first pin returns to Home), then Alpha from
#      the reopened folder; relaunch (Home is the start tab): art_index.json
#      exists, the peer is hidden on Now Playing, and the D-pad onto the
#      pins reads placeholder for Charlie, steam (5s, from the disk index)
#      for Alpha.
# Screenshots land in smoke-art\ (uploaded by CI).
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$Fillers = 21
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdArt {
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
$artIndex = Join-Path $profileDir 'art_index.json'
$shots = Join-Path $PWD 'smoke-art'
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

# WM_NULL with SMTO_ABORTIFHUNG: a UI thread stuck on art IO/decode fails it.
function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdArt]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdArt]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdArt]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "art_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdArt]::Children($hwnd))
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 40 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
  } catch { Log "  uia dump failed: $_" }
  $trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
  if (Test-Path $trace) {
    Get-Content $trace | Select-String -Pattern '(art_|scan_)' | Select-Object -Last 60 | ForEach-Object { Log "  trace: $_" }
  }
  Shot "diag_$label"
}
# Polls the game-art-state Name until it contains $expected.
function Wait-Art([string]$label, [string]$expected, [int]$timeoutSec = 15) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ok = WaitFor { (UiaName 'game-art-state').Contains($expected) } $timeoutSec
  Check $label $ok ("after {0:N0}ms name='{1}' expected~'{2}'" -f $sw.ElapsedMilliseconds, (UiaName 'game-art-state'), $expected)
  if (-not $ok) { Dump-Diag $label }
  return $ok
}
# Ally M65 FAIL @ 07a6eb3: the initially focused tile of a freshly opened
# folder stayed art=pending. Poll UIA hard (the Ally harness flood) with no
# key or focus move; the focused game must leave pending within 5s.
function Wait-LeavesPending([string]$label, [int]$timeoutSec = 5) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $name = ''
  $ok = $false
  $seen = @()
  $slowest = 0
  while ($sw.Elapsed.TotalSeconds -lt $timeoutSec) {
    $t0 = $sw.ElapsedMilliseconds
    $name = UiaName 'game-art-state'
    $slowest = [Math]::Max($slowest, $sw.ElapsedMilliseconds - $t0)
    $tag = if ($name) { $name } else { '<hidden>' }
    if ($seen.Count -eq 0 -or $seen[-1] -notlike "*=$tag") { $seen += ("{0}ms={1}" -f $t0, $tag) }
    if ($name -match 'game=' -and $name -notmatch 'art=pending') { $ok = $true; break }
    Start-Sleep -Milliseconds 50
  }
  Check $label $ok ("after {0:N0}ms name='{1}' (no focus move) slowestPoll={2}ms seen: {3}" -f $sw.ElapsedMilliseconds, $name, $slowest, ($seen -join ' | '))
  if (-not $ok) { Dump-Diag $label }
  return $ok
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 350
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

function Save-Jpeg([string]$path, [int]$w, [int]$h, [Drawing.Color]$color, [string]$text) {
  New-Item -ItemType Directory -Force -Path (Split-Path $path) | Out-Null
  $bmp = New-Object Drawing.Bitmap $w, $h
  $g = [Drawing.Graphics]::FromImage($bmp)
  $g.Clear($color)
  $font = New-Object Drawing.Font 'Arial', ([Math]::Max(24, [int]($h / 10)))
  $g.DrawString($text, $font, [Drawing.Brushes]::White, 20, 20)
  $g.Dispose()
  $bmp.Save($path, [Drawing.Imaging.ImageFormat]::Jpeg)
  $bmp.Dispose()
}
function Write-Manifest([string]$steamapps, [string]$appId, [string]$name) {
  [IO.File]::WriteAllText((Join-Path $steamapps "appmanifest_$appId.acf"),
    ("`"AppState`"`n{{`n`t`"appid`"`t`t`"{0}`"`n`t`"name`"`t`t`"{1}`"`n`t`"StateFlags`"`t`t`"4`"`n}}`n" -f $appId, $name))
}

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-art'
try {
  # 1: fixture + fresh profile, imported with bare `s`.
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
  $steam = Join-Path $fixtureRoot 'Steam'
  $steamapps = Join-Path $steam 'steamapps'
  $cache = Join-Path $steam 'appcache\librarycache'
  New-Item -ItemType Directory -Force -Path $steamapps, $cache | Out-Null
  Write-Manifest $steamapps '9100001' 'Art Game Alpha'
  Save-Jpeg (Join-Path $cache '9100001_library_600x900.jpg') 600 900 ([Drawing.Color]::DarkRed) 'ALPHA COVER'
  Save-Jpeg (Join-Path $cache '9100001_library_hero.jpg') 1920 620 ([Drawing.Color]::DarkOrange) 'ALPHA HERO'
  Write-Manifest $steamapps '9100002' 'Art Game Bravo'
  Save-Jpeg (Join-Path $cache '9100002\4f1c2a\library_600x900.jpg') 600 900 ([Drawing.Color]::DarkGreen) 'BRAVO COVER'
  Save-Jpeg (Join-Path $cache '9100002\library_hero.jpg') 1920 620 ([Drawing.Color]::Teal) 'BRAVO HERO'
  Write-Manifest $steamapps '9100003' 'Art Game Charlie'
  foreach ($n in 1..$Fillers) {
    $id = 9100100 + $n
    $nn = '{0:D2}' -f $n
    Write-Manifest $steamapps "$id" "Zz Art Filler $nn"
    Save-Jpeg (Join-Path $cache "${id}_library_600x900.jpg") 600 900 ([Drawing.Color]::FromArgb(40, 40 + 8 * $n, 120)) "FILLER $nn"
    Save-Jpeg (Join-Path $cache "${id}_library_hero.jpg") 3840 1240 ([Drawing.Color]::FromArgb(20, 30, 40 + 8 * $n)) "FILLER HERO $nn"
  }
  $games = 3 + $Fillers
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force (Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt') -ErrorAction SilentlyContinue
  $env:HOMEDECK_STEAM_ROOT = $steam
  Start-HomeDeck
  Remove-Item Env:HOMEDECK_STEAM_ROOT

  $tab = Wait-Uia 'library-open' 30
  Check 'art_library_open_found' ($null -ne $tab) 'AutomationId library-open on Home'
  Check 'art_peer_hidden_on_empty_home' ($null -eq (Find-Uia 'game-art-state')) 'no game focused on empty Home'

  Focus-HomeDeck
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ends0 = ScanEnds 'steam'
  $shell.SendKeys('s')
  $imported = WaitFor { (AppCount) -ge $games -and (ScanEnds 'steam') -gt $ends0 } 60
  Check 'art_scan_s' $imported ("apps={0} after {1:N0}ms" -f (AppCount), $sw.ElapsedMilliseconds)

  # 2: Library → folder; art per focused game.
  Check 'art_library_open_invoked' (Invoke-Id 'library-open') 'InvokePattern'
  $open = Wait-Uia 'library-folder-open' 15
  Check 'art_folder_open_found' ($null -ne $open) ("name='{0}'" -f $(if ($open) { $open.Current.Name } else { '' }))
  if ($null -eq $open) { Dump-Diag 'folder_open_miss' }
  Check 'art_folder_open_invoked' (Invoke-Id 'library-folder-open') 'InvokePattern'
  [void](Wait-LeavesPending 'art_initial_focus_left_pending_5s')
  $trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
  if (Test-Path $trace) {
    Get-Content $trace | Select-String -Pattern '(art_|scan_)' | Select-Object -Last 60 | ForEach-Object { Log "  trace0: $_" }
  }
  Log ("  smoke clock: {0}" -f [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds())
  [void](Wait-Art 'art_alpha_steam' 'art=steam hero=yes game=Art Game Alpha' 20)
  Start-Sleep -Milliseconds 800
  Shot 'folder_alpha'
  Focus-HomeDeck
  Key '{RIGHT}'
  [void](Wait-Art 'art_bravo_steam_subfolder' 'art=steam hero=yes game=Art Game Bravo')
  Key '{RIGHT}'
  [void](Wait-Art 'art_charlie_placeholder' 'art=placeholder hero=no game=Art Game Charlie')
  Start-Sleep -Milliseconds 800
  Shot 'folder_charlie'

  # 3: scroll every art-heavy page and back with probes after each key.
  $hungBefore = $script:hung
  $probesBefore = $script:probes
  $rows = [Math]::Ceiling($games / 3)
  foreach ($i in 1..($rows - 1)) { Key '{DOWN}' }
  $lastPage = UiaName 'library-folder-page'
  Check 'art_scrolled_to_last_page' ($lastPage -match 'page (\d+) of \1') ("page='{0}'" -f $lastPage)
  [void](Wait-Art 'art_filler_steam' 'art=steam hero=yes game=Zz Art Filler')
  Shot 'folder_last_page'
  foreach ($i in 1..($rows - 1)) { Key '{UP}' }
  [void](Wait-Art 'art_back_to_charlie' 'game=Art Game Charlie')
  Check 'art_no_hung_probes_scrolling' ($script:hung -eq $hungBefore) ("hung={0} of {1} probes while scrolling" -f ($script:hung - $hungBefore), ($script:probes - $probesBefore))

  # 4: pin Charlie (the first pin returns to Home, M55), then reopen the
  # folder and pin Alpha; relaunch on Home (slot 0 Charlie, slot 1 Alpha).
  $shell.SendKeys('h')
  Check 'art_pinned_charlie' (WaitFor { (HomePins) -ge 1 } 10) ("home pins={0}" -f (HomePins))
  [void](Wait-Art 'art_home_after_pin' 'art=placeholder hero=no game=Art Game Charlie' 10)
  Check 'art_reopen_library' (Invoke-Id 'library-open') 'InvokePattern'
  Check 'art_reopen_folder' (Invoke-Id 'library-folder-open') 'InvokePattern'
  [void](Wait-LeavesPending 'art_reopen_cached_left_pending_5s')
  Focus-HomeDeck
  foreach ($i in 1..3) {
    if (WaitFor { (UiaName 'game-art-state').Contains('game=Art Game Alpha') } 3) { break }
    Key '{LEFT}'
  }
  [void](Wait-Art 'art_back_to_alpha' 'art=steam hero=yes game=Art Game Alpha')
  $shell.SendKeys('h')
  Check 'art_pinned_two' (WaitFor { (HomePins) -ge 2 } 10) ("home pins={0}" -f (HomePins))
  Check 'art_index_written' (WaitFor { Test-Path $artIndex } 10) $artIndex

  # Same Steam root on relaunch (a real install is found via the registry
  # every launch); without it the once-per-session revalidation would
  # correctly drop Alpha's art.
  Stop-Process -Id $proc.Id -Force
  Start-Sleep -Seconds 1
  $env:HOMEDECK_STEAM_ROOT = $steam
  Start-HomeDeck
  Remove-Item Env:HOMEDECK_STEAM_ROOT
  [void](Wait-Uia 'library-open' 30)
  Start-Sleep -Milliseconds 800
  Check 'art_peer_hidden_on_now_playing' ($null -eq (Find-Uia 'game-art-state')) 'Now Playing focused, no game'
  Focus-HomeDeck
  $charlieOnHome = $false
  foreach ($i in 1..3) {
    Key '{RIGHT}'
    if (WaitFor { (UiaName 'game-art-state').Contains('game=Art Game Charlie') } 3) { $charlieOnHome = $true; break }
  }
  Check 'art_home_reached_charlie' $charlieOnHome ("name='{0}'" -f (UiaName 'game-art-state'))
  [void](Wait-Art 'art_home_charlie_placeholder' 'art=placeholder hero=no game=Art Game Charlie')
  Start-Sleep -Milliseconds 800
  Shot 'home_charlie_placeholder'
  Key '{RIGHT}'
  [void](Wait-Art 'art_home_alpha_steam' 'art=steam hero=yes game=Art Game Alpha' 5)
  Start-Sleep -Milliseconds 800
  Shot 'home_alpha_hero'

  Check 'art_no_hung_probes_total' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  if ($proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("ART_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'ART_SMOKE PASS'
exit 0
