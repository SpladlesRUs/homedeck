# CI smoke: revealing the dock keeps the selected Library folder tile fully
# visible (Ally X device smoke for PR #108: at a 960x600 client / 144 DPI the
# dock cut Pager Game 07's focus ring at 25 of ~52 px).
# Drives the release build through UIA and the runner's bare-key hook:
#   1. Fresh profile + a 30-game HOMEDECK_EPIC_ROOT fixture; bare `e` imports.
#   2. Client resized to the same logical size as 960x600 at 144 DPI
#      (640x400 at the runner's DPI scale), then 1280x800 logical.
#   3. Invoke library-open and library-folder-open, {DOWN} x2 to Pager
#      Game 07 (library-folder-page Name), wait for the dock to be hidden
#      (native `dock-reveal-hit` peer present).
#   4. Invoke `dock-reveal-hit`; the peer goes away (dock shown).
#   5. At ~431 ms and ~1119 ms after the Invoke, the Flutter UIA node of the
#      focused tile (Name starts with "Pager Game 07") keeps its dock-hidden
#      height (not clipped by the scroll viewport), lies inside the client
#      area and ends above the top of the dock's tab buttons; the page Name
#      still reports Game 07 and page 1.
# No launches: only UIA Invoke on peers and arrow keys.
# Screenshots land in smoke-dock-reveal\ (uploaded by CI).
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$Games = 30
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdDock {
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int Left, Top, Right, Bottom; }
  [StructLayout(LayoutKind.Sequential)] public struct POINT { public int X, Y; }
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool GetClientRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr h, out RECT r);
  [DllImport("user32.dll")] public static extern bool ClientToScreen(IntPtr h, ref POINT p);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr h, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [DllImport("user32.dll")] public static extern uint GetDpiForWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr h, int cmd);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  // Client area in screen coordinates.
  public static int[] Client(IntPtr h) {
    RECT r; GetClientRect(h, out r);
    POINT p = new POINT(); ClientToScreen(h, ref p);
    return new int[] { p.X, p.Y, p.X + r.Right, p.Y + r.Bottom };
  }
  // Resize so the client area is w x h physical px.
  public static void SetClient(IntPtr h, int w, int hgt) {
    RECT win; GetWindowRect(h, out win);
    RECT cl; GetClientRect(h, out cl);
    int dw = (win.Right - win.Left) - cl.Right;
    int dh = (win.Bottom - win.Top) - cl.Bottom;
    SetWindowPos(h, IntPtr.Zero, 0, 0, w + dw, hgt + dh, 0x0014);
  }
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$lib = Join-Path $env:APPDATA 'Horton Press\HomeDeck\library.json'
$shots = Join-Path $PWD 'smoke-dock-reveal'
New-Item -ItemType Directory -Force -Path $shots | Out-Null
$failures = New-Object System.Collections.Generic.List[string]
function Log($m) { Write-Host ("[{0}] {1}" -f (Get-Date).ToString('HH:mm:ss.fff'), $m) }
function Check($name, [bool]$ok, $detail) {
  Log ("CHECK {0}: {1} -- {2}" -f $name, $(if ($ok) { 'PASS' } else { 'FAIL' }), $detail)
  if (-not $ok) { $failures.Add($name) }
}
function AppCount() {
  if (-not (Test-Path $lib)) { return 0 }
  try { return @((Get-Content $lib -Raw | ConvertFrom-Json).apps).Count } catch { return 0 }
}
function ScanEnds([string]$label) {
  $t = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
  if (-not (Test-Path $t)) { return 0 }
  return @(Select-String -Path $t -SimpleMatch "scan_end $label ").Count
}
function WaitFor([scriptblock]$cond, [int]$timeoutSec) {
  $deadline = (Get-Date).AddSeconds($timeoutSec)
  while ((Get-Date) -lt $deadline) {
    if (& $cond) { return $true }
    Start-Sleep -Milliseconds 200
  }
  return [bool](& $cond)
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero
function Focus-HomeDeck() {
  for ($i = 0; $i -lt 5; $i++) {
    [void][HdDock]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdDock]::GetForegroundWindow() -eq $hwnd) { return }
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
# Screen rect [l, t, r, b] of the first UIA node whose Name starts with
# $prefix, or $null. Flutter clips semantics rects to the scroll viewport,
# so a tile cut by the viewport reports a shorter rect.
function NameRect([string]$prefix) {
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
  } catch { return $null }
  foreach ($el in $all) {
    $name = ''
    try { $name = [string]$el.Current.Name } catch { continue }
    if (-not $name.StartsWith($prefix)) { continue }
    $r = $el.Current.BoundingRectangle
    if ($r.IsEmpty -or $r.Height -le 0) { continue }
    return @([double]$r.Left, [double]$r.Top, [double]$r.Right, [double]$r.Bottom)
  }
  return $null
}
function Fmt($r) {
  if ($null -eq $r) { return '(none)' }
  return ('[{0:N0},{1:N0} {2:N0}x{3:N0}]' -f $r[0], $r[1], ($r[2] - $r[0]), ($r[3] - $r[1]))
}
function Shot([string]$label) {
  try {
    $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
    [Drawing.Graphics]::FromImage($bmp).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
    $bmp.Save((Join-Path $shots "dock_reveal_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Dump-Diag([string]$label) {
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 60 | ForEach-Object { "[{0}|{1}|{2}]" -f $_.Current.AutomationId, $_.Current.Name, $_.Current.BoundingRectangle }) -join ' '))
  } catch { Log "  uia dump failed: $_" }
  Shot "diag_$label"
}

# One pass at a logical client size: open the folder, Game 07, dock hidden,
# Invoke dock-reveal-hit, check the tile against the dock.
function Test-Size([string]$tag, [int]$logicalW, [int]$logicalH, [bool]$required) {
  $scale = [HdDock]::GetDpiForWindow($hwnd) / 96.0
  if ($scale -le 0) { $scale = 1.0 }
  $w = [int][Math]::Round($logicalW * $scale)
  $h = [int][Math]::Round($logicalH * $scale)
  [HdDock]::SetClient($hwnd, $w, $h)
  Start-Sleep -Milliseconds 1200
  $client = [HdDock]::Client($hwnd)
  Log ("{0}: dpi scale {1}, client {2}x{3} at {4},{5}" -f $tag, $scale, ($client[2] - $client[0]), ($client[3] - $client[1]), $client[0], $client[1])
  $sized = [Math]::Abs(($client[2] - $client[0]) - $w) -le 2 -and [Math]::Abs(($client[3] - $client[1]) - $h) -le 2
  $sizeDetail = ("client {0}x{1} expected {2}x{3}" -f ($client[2] - $client[0]), ($client[3] - $client[1]), $w, $h)
  if (-not $sized -and -not $required) {
    # A runner screen smaller than the window clamps it; nothing to check.
    Log ("SKIP dock_reveal_{0}: {1}" -f $tag, $sizeDetail)
    return
  }
  Check "dock_reveal_${tag}_client" $sized $sizeDetail

  # Library root, open the folder, Down twice to Game 07.
  if ($null -eq (Find-Uia 'library-folder-open') -and $null -eq (Find-Uia 'library-folder-page')) {
    Check "dock_reveal_${tag}_library_open" (Invoke-Id 'library-open') 'InvokePattern library-open'
  }
  if ($null -eq (Find-Uia 'library-folder-page')) {
    Check "dock_reveal_${tag}_folder_open" (Invoke-Id 'library-folder-open') 'InvokePattern library-folder-open'
  }
  $opened = WaitFor { (UiaName 'library-folder-page').Contains('focused Pager Game 01') } 15
  Check "dock_reveal_${tag}_folder_page" $opened ("name='{0}'" -f (UiaName 'library-folder-page'))
  Focus-HomeDeck
  foreach ($i in 1..2) { $shell.SendKeys('{DOWN}'); Start-Sleep -Milliseconds 400 }
  $on7 = WaitFor { (UiaName 'library-folder-page').Contains('focused Pager Game 07') } 10
  $pageName = UiaName 'library-folder-page'
  Check "dock_reveal_${tag}_game07" $on7 ("name='{0}'" -f $pageName)

  # Same as the device repro: idle 3.2 s with the dock hidden.
  Start-Sleep -Milliseconds 3200
  $peer = Wait-Uia 'dock-reveal-hit' 10
  Check "dock_reveal_${tag}_hidden" ($null -ne $peer) 'dock-reveal-hit present (dock hidden)'
  $hidden = NameRect 'Pager Game 07'
  Check "dock_reveal_${tag}_tile_found" ($null -ne $hidden) ("dock-hidden tile {0}" -f (Fmt $hidden))
  Shot "${tag}_1_hidden"
  if ($null -eq $hidden) { Dump-Diag "${tag}_tile"; return }

  $sw = [Diagnostics.Stopwatch]::StartNew()
  Check "dock_reveal_${tag}_invoked" (Invoke-Id 'dock-reveal-hit' 5) 'InvokePattern dock-reveal-hit'
  $shown = WaitFor { $null -eq (Find-Uia 'dock-reveal-hit') } 2
  Check "dock_reveal_${tag}_shown" $shown ("peer gone after {0:N0}ms" -f $sw.ElapsedMilliseconds)

  foreach ($at in 431, 1119) {
    $wait = $at - $sw.ElapsedMilliseconds
    if ($wait -gt 0) { Start-Sleep -Milliseconds $wait }
    $label = "${tag}_${at}ms"
    $tile = NameRect 'Pager Game 07'
    $dock = NameRect 'Achievements'
    $client = [HdDock]::Client($hwnd)
    Shot "${tag}_2_revealed_${at}ms"
    $detail = ("t={0:N0}ms tile {1} (hidden {2}) dock tab {3} client bottom {4}" -f $sw.ElapsedMilliseconds, (Fmt $tile), (Fmt $hidden), (Fmt $dock), $client[3])
    Check "dock_reveal_${label}_dock_found" ($null -ne $dock) $detail
    Check "dock_reveal_${label}_tile_found" ($null -ne $tile) $detail
    if ($null -eq $tile -or $null -eq $dock) { Dump-Diag $label; continue }
    $fullHeight = ($tile[3] - $tile[1]) -ge (($hidden[3] - $hidden[1]) - 2)
    $aboveDock = $tile[3] -le $dock[1] + 1
    $inClient = $tile[1] -ge $client[1] - 1 -and $tile[3] -le $client[3] + 1
    Check "dock_reveal_${label}_tile_full_height" $fullHeight $detail
    Check "dock_reveal_${label}_tile_above_dock" $aboveDock $detail
    Check "dock_reveal_${label}_tile_in_client" $inClient $detail
    $nameNow = UiaName 'library-folder-page'
    Check "dock_reveal_${label}_focus_page_kept" ($nameNow -eq $pageName) ("name='{0}' before='{1}'" -f $nameNow, $pageName)
    if (-not ($fullHeight -and $aboveDock -and $inClient)) { Dump-Diag $label }
  }

  # Back to the Library root for the next size (closes the folder).
  Check "dock_reveal_${tag}_back" (Invoke-Id 'library-folder-back') 'InvokePattern library-folder-back'
  [void](Wait-Uia 'library-folder-open' 10)
}

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-dock-reveal'
try {
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
  $manifests = Join-Path $fixtureRoot 'Manifests'
  New-Item -ItemType Directory -Force -Path $manifests | Out-Null
  foreach ($n in 1..$Games) {
    $nn = '{0:D2}' -f $n
    [IO.File]::WriteAllText((Join-Path $manifests "pager$nn.item"),
      ('{{"AppName":"PagerGame{0}","DisplayName":"Pager Game {0}","CatalogNamespace":"dns{0}","CatalogItemId":"ditem{0}"}}' -f $nn))
  }
  Remove-Item -Recurse -Force (Join-Path $env:APPDATA 'Horton Press\HomeDeck') -ErrorAction SilentlyContinue
  $env:HOMEDECK_EPIC_ROOT = $fixtureRoot
  $proc = Start-Process $Exe -PassThru
  Remove-Item Env:HOMEDECK_EPIC_ROOT
  $deadline = (Get-Date).AddSeconds(60)
  while ((Get-Date) -lt $deadline -and $hwnd -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 250
    $proc.Refresh()
    $hwnd = $proc.MainWindowHandle
  }
  if ($hwnd -eq [IntPtr]::Zero) { throw 'HomeDeck window never appeared' }
  Check 'dock_reveal_library_open_found' ($null -ne (Wait-Uia 'library-open' 30)) 'AutomationId library-open on Home'

  Focus-HomeDeck
  $ends0 = ScanEnds 'epic'
  $shell.SendKeys('e')
  $imported = WaitFor { (AppCount) -ge $Games -and (ScanEnds 'epic') -gt $ends0 } 60
  Check 'dock_reveal_scan_e' $imported ("apps={0}" -f (AppCount))

  # Logical 640x400 is 960x600 at 144 DPI (the device repro); 1280x800
  # logical must stay unclipped too.
  Test-Size 'small' 640 400 $true
  Test-Size 'large' 1280 800 $false

  $r = [IntPtr]::Zero
  $answered = [HdDock]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -ne [IntPtr]::Zero
  Check 'dock_reveal_responsive' $answered 'WM_NULL answered within 2s'
} finally {
  if ($proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("DOCK_REVEAL_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'DOCK_REVEAL_SMOKE PASS'
exit 0
