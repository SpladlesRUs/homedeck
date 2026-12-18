# M77 controller media smoke: Epic fixture, real hook input, persisted set/reset and WM_NULL probes.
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
public static class HdMedia {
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
$shots = Join-Path $PWD 'smoke-media'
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
# Preserve valid UTF-8 paths; malformed IDs use lossless UTF-16BE separately.
# Pure function extracted by windows_media_art_path_test.ps1.
function GameArtDirectory([string]$gameId) {
  $malformed = $false
  for ($i = 0; $i -lt $gameId.Length; $i++) {
    $unit = [int][char]$gameId[$i]
    if ($unit -ge 0xd800 -and $unit -le 0xdbff) {
      if ($i + 1 -lt $gameId.Length -and [int][char]$gameId[$i + 1] -ge 0xdc00 -and [int][char]$gameId[$i + 1] -le 0xdfff) {
        $i++
      } else { $malformed = $true; break }
    } elseif ($unit -ge 0xdc00 -and $unit -le 0xdfff) { $malformed = $true; break }
  }
  if ($malformed) {
    $raw = New-Object 'System.Collections.Generic.List[byte]'
    foreach ($ch in $gameId.ToCharArray()) {
      $raw.Add([byte](([int]$ch) -shr 8))
      $raw.Add([byte](([int]$ch) -band 255))
    }
    $bytes = $raw.ToArray()
    $prefix = 'art\games\utf16'
  } else {
    $bytes = [Text.Encoding]::UTF8.GetBytes($gameId)
    $prefix = 'art\games'
  }
  $sha = [Security.Cryptography.SHA256]::Create()
  try { $digest = [BitConverter]::ToString($sha.ComputeHash([byte[]]$bytes)).Replace('-', '').ToLowerInvariant() }
  finally { $sha.Dispose() }
  return "$prefix\$digest"
}
function MediaArtPath([string]$slot) {
  $game = @((LibJson).apps | Where-Object { $_.displayName -eq 'Media Epic' }) | Select-Object -First 1
  if ($null -eq $game -or -not $game.id) { throw 'Media fixture ID missing' }
  return Join-Path $profileDir ((GameArtDirectory ([string]$game.id)) + "\$slot.png")
}
function AppCount() { $j = LibJson; if ($null -eq $j) { return 0 }; return @($j.apps).Count }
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
  if ([HdMedia]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdMedia]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdMedia]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "media_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdMedia]::Children($hwnd))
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

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-media'
$backup = "$profileDir.media-backup-$PID"
$roots = @{
  HOMEDECK_STORES_FIXTURE_ONLY = '1'
  HOMEDECK_SKIP_FIRST_RUN = '1'
  HOMEDECK_EPIC_ROOT = (Join-Path $fixtureRoot 'epic')
  HOMEDECK_STEAM_ROOT = (Join-Path $fixtureRoot 'steam')
  HOMEDECK_START_MENU_ROOT = (Join-Path $fixtureRoot 'programs')
  HOMEDECK_MEDIA_ROOTS = (Join-Path $fixtureRoot 'images')
}
$oldEnv = @{}
function Stop-HomeDeck() {
  if ($script:proc -and -not $script:proc.HasExited) {
    Save-HdTraceBeforeStop -Path $trace -Window $hwnd; Stop-Process -Id $script:proc.Id -Force
    $script:proc.WaitForExit(10000) | Out-Null
  }
  $script:hwnd = [IntPtr]::Zero
}
function Open-Media() {
  Check 'media_detail_open' (Invoke-Id 'game-detail-open') 'Details for Epic fixture'
  Check 'media_open' (Invoke-Id 'media-open') 'Manage Media on detail page'
  [void](Wait-Name 'media_panel' 'media-state' 'ui=panel')
}
function Focus-HomeGame() {
  Focus-HomeDeck
  foreach ($attempt in 1..3) {
    if ((UiaName 'game-art-state').Contains('game=Media Epic')) { return }
    Key '{RIGHT}' # fresh Home starts on Now Playing
  }
}
function Set-Image([string]$slot) {
  Check "media_choose_$slot" (Invoke-Id "media-choose-$slot") 'open thumbnail browser'
  [void](Wait-Name "media_browser_$slot" 'media-state' 'ui=browser')
  Check "media_browser_ready_$slot" (WaitFor { (UiaName 'media-state').Contains('busy=False') -or (UiaName 'media-state').Contains('busy=false') } 15) 'listing completed off thread'
  Focus-HomeDeck
  Key '{RIGHT}' # parent folder -> first image
  [void](Wait-Name "media_focus_$slot" 'media-state' 'focus=a.png')
  Key '{ENTER}'
  [void](Wait-Name "media_set_$slot" 'media-state' "message=$slot updated.")
  [void](Wait-Name "media_override_$slot" 'media-state' 'source=override')
  Shot "set_$slot"
}
function Save-Source([int]$width, [Drawing.Color]$color) {
  $bmp = New-Object Drawing.Bitmap $width, 480
  $graphics = [Drawing.Graphics]::FromImage($bmp)
  $graphics.Clear($color)
  $bmp.Save((Join-Path $roots.HOMEDECK_MEDIA_ROOTS 'a.png'), [Drawing.Imaging.ImageFormat]::Png)
  $graphics.Dispose(); $bmp.Dispose()
}
# IHDR width without opening an image decoder (which would lock the file).
function PngWidth([string]$path) {
  try {
    $b = [IO.File]::ReadAllBytes($path)
    if ($b.Length -lt 24) { return 0 }
    return ($b[16] -shl 24) -bor ($b[17] -shl 16) -bor ($b[18] -shl 8) -bor $b[19]
  } catch { return 0 }
}
function Alive() { $script:proc.Refresh(); return -not $script:proc.HasExited }
# Ally FAIL @ 4cbb04d: one 0xc0000005 crash right after replacing an already
# overridden cover with a same-name file, while moving focus toward hero.
# Overwrite the same canonical cover.png 20 times, moving focus between.
function FileHash([string]$path) {
  try { return [BitConverter]::ToString([Security.Cryptography.SHA256]::Create().ComputeHash([IO.File]::ReadAllBytes($path))) } catch { return '' }
}
function Overwrite-Stress([int]$rounds) {
  $cover = MediaArtPath 'cover'
  $bad = 0
  $hungBefore = $script:hung
  for ($round = 1; $round -le $rounds; $round++) {
    $width = 500 + $round
    $color = if ($round % 2) { [Drawing.Color]::SeaGreen } else { [Drawing.Color]::Goldenrod }
    Save-Source $width $color
    $before = FileHash $cover
    $stage = 'choose'
    if (-not (Invoke-Id 'media-choose-cover')) { $bad++; Log "  round $round choose-cover missing"; break }
    $ok = WaitFor { $s = UiaName 'media-state'; $s.Contains('ui=browser') -and $s.Contains('busy=false') } 15
    if ($ok) {
      $stage = 'focus'
      Focus-HomeDeck
      Key '{RIGHT}' # parent folder -> a.png
      $ok = WaitFor { (UiaName 'media-state').Contains('focus=a.png') } 10
    }
    if ($ok) {
      $stage = 'replace'
      $shell.SendKeys('{ENTER}')
      $ok = WaitFor { $s = UiaName 'media-state'; (FileHash $cover) -ne $before -and $s.Contains('ui=panel') -and $s.Contains('busy=false') -and $s.Contains('message=cover updated.') } 15
    }
    if ($ok) {
      # Move toward hero the moment the replace has settled (no extra sleep).
      $stage = 'hero'
      $shell.SendKeys('{DOWN}')
      $ok = WaitFor { (UiaName 'media-state').Contains('slot=hero') } 10
    }
    if ($ok) {
      $stage = 'back'
      Key '{UP}'
      $ok = WaitFor { (UiaName 'media-state').Contains('slot=cover') } 10
    }
    if (-not (Alive)) { $bad++; Log "  round ${round}: HomeDeck exited (code $($script:proc.ExitCode))"; break }
    if (-not $ok) {
      $bad++
      Log ("  round {0} stalled at {1}: width={2} expected={3} changed={4} state={5}" -f $round, $stage, (PngWidth $cover), $width, ((FileHash $cover) -ne $before), (UiaName 'media-state'))
      # Recover to the panel for the next round.
      if ((UiaName 'media-state').Contains('ui=browser')) { Key '{ESC}' }
    }
  }
  Check 'media_overwrite_stress_alive' (Alive) "process alive after $rounds same-name overwrites"
  Check 'media_overwrite_stress_rounds' ($bad -eq 0) "bad rounds=$bad of $rounds"
  Check 'media_overwrite_stress_hung' ($script:hung -eq $hungBefore) ("hung probes during stress={0}" -f ($script:hung - $hungBefore))
  Check 'media_overwrite_stress_no_temp' (@(Get-ChildItem (Split-Path $cover) -Filter '*.tmp' -Force -ErrorAction SilentlyContinue).Count -eq 0) 'no temp files left beside the override'
  Shot 'overwrite_stress'
}
try {
  Get-Process homedeck -ErrorAction SilentlyContinue | Stop-Process -Force
  if (Test-Path $profileDir) { Move-Item $profileDir $backup }
  Remove-Item $fixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
  Remove-Item (Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt') -Force -ErrorAction SilentlyContinue
  foreach ($key in $roots.Keys) {
    $oldEnv[$key] = [Environment]::GetEnvironmentVariable($key, 'Process')
    [Environment]::SetEnvironmentVariable($key, $roots[$key], 'Process')
  }
  $manifests = Join-Path $roots.HOMEDECK_EPIC_ROOT 'Manifests'
  New-Item -ItemType Directory -Force -Path $manifests, $roots.HOMEDECK_MEDIA_ROOTS, $roots.HOMEDECK_START_MENU_ROOT, $roots.HOMEDECK_STEAM_ROOT | Out-Null
  [IO.File]::WriteAllText((Join-Path $manifests 'media.item'), '{"AppName":"MediaEpic","DisplayName":"Media Epic","CatalogNamespace":"media","CatalogItemId":"media"}')
  $bmp = New-Object Drawing.Bitmap 800, 600
  $graphics = [Drawing.Graphics]::FromImage($bmp)
  $graphics.Clear([Drawing.Color]::CornflowerBlue)
  $bmp.Save((Join-Path $roots.HOMEDECK_MEDIA_ROOTS 'a.png'), [Drawing.Imaging.ImageFormat]::Png)
  $graphics.Dispose(); $bmp.Dispose()
  Start-HomeDeck
  Check 'media_ready' ($null -ne (Wait-Uia 'library-open' 30)) 'HomeDeck ready for input'
  Check 'media_hidden_empty' ($null -eq (Find-Uia 'media-state')) 'no media peer at empty rest'
  Focus-HomeDeck
  Key 'e'
  Check 'media_epic_imported' (WaitFor { (AppCount) -eq 1 } 30) 'one Epic fixture'
  Check 'media_library' (Invoke-Id 'library-open') 'Library'
  Check 'media_folder' (Invoke-Id 'library-folder-open') 'Epic folder'
  Check 'media_detail' (Invoke-Id 'game-detail-open') 'Epic detail'
  Check 'media_pin' (Invoke-Id 'game-detail-pin') 'pin Epic game for Home art status'
  Check 'media_pin_saved' (WaitFor { (HomePins) -eq 1 } 10) 'one Home pin'
  Check 'media_open_detail' (Invoke-Id 'media-open') 'Manage Media'
  [void](Wait-Name 'media_panel_first' 'media-state' 'ui=panel')
  Set-Image 'cover'
  Set-Image 'hero'
  # Same-path replacement: change source colour, choose cover again.
  $bmp = New-Object Drawing.Bitmap 640, 480
  $graphics = [Drawing.Graphics]::FromImage($bmp)
  $graphics.Clear([Drawing.Color]::OrangeRed)
  $bmp.Save((Join-Path $roots.HOMEDECK_MEDIA_ROOTS 'a.png'), [Drawing.Imaging.ImageFormat]::Png)
  $graphics.Dispose(); $bmp.Dispose()
  Set-Image 'cover'
  Overwrite-Stress 20
  Key '{ESC}' # media -> detail
  Key '{ESC}' # detail -> same folder tile
  [void](Wait-Name 'media_return_focus' 'library-folder-page' 'focused Media Epic')
  # B closes the folder; RB wraps Library -> Home through the hardware path.
  Key '{ESC}'
  Key '{PGDN}'
  Focus-HomeGame
  [void](Wait-Name 'media_home_override' 'game-art-state' 'source=override')
  Check 'media_cover_file' (Test-Path (MediaArtPath 'cover')) 'canonical override'
  Check 'media_hero_file' (Test-Path (MediaArtPath 'hero')) 'canonical override'
  Stop-HomeDeck
  Start-HomeDeck
  [void](Wait-Uia 'library-open' 30)
  Focus-HomeGame
  [void](Wait-Name 'media_persisted' 'game-art-state' 'source=override' 30)
  Open-Media
  Check 'media_reset_cover' (Invoke-Id 'media-reset-cover') 'reset one slot'
  [void](Wait-Name 'media_reset_feedback' 'media-state' 'cover reset to default.')
  Check 'media_cover_removed' (-not (Test-Path (MediaArtPath 'cover'))) 'cover removed'
  Check 'media_hero_preserved' (Test-Path (MediaArtPath 'hero')) 'hero still overridden'
  Check 'media_reset_hero' (Invoke-Id 'media-reset-hero') 'reset second slot'
  [void](Wait-Name 'media_reset_hero_feedback' 'media-state' 'hero reset to default.')
  Key '{ESC}'; Key '{ESC}'
  Check 'media_defaults_restored' (WaitFor { $state = UiaName 'game-art-state'; $state.Contains('game=Media Epic') -and -not $state.Contains('source=override') } 10) 'resolved defaults live'
  Check 'media_no_launch' ((TraceCount 'launch_dispatch') -eq 0) 'media confirmations never launch'
  Check 'media_no_hung_probes' ($script:hung -eq 0) ("probes={0} hung={1}" -f $script:probes, $script:hung)
  Shot 'final'
} catch {
  $failures.Add('exception')
  Log "EXCEPTION: $_"
  Dump-Diag 'exception'
} finally {
  Stop-HomeDeck
  Remove-Item $profileDir -Recurse -Force -ErrorAction SilentlyContinue
  if (Test-Path $backup) { Move-Item $backup $profileDir }
  foreach ($key in $oldEnv.Keys) { [Environment]::SetEnvironmentVariable($key, $oldEnv[$key], 'Process') }
  Remove-Item $fixtureRoot -Recurse -Force -ErrorAction SilentlyContinue
}
Log ("MEDIA_SMOKE failures={0} probes={1} hung={2}" -f $failures.Count, $script:probes, $script:hung)
if ($failures.Count -gt 0) { exit 1 }
if ($script:HdNativeTraceFailed) { exit 1 }
exit 0
