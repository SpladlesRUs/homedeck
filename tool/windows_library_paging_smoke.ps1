# CI smoke for M64 "Library folders page through every game".
# Drives the release build through UIA (same as the Ally harness) and the
# runner's bare-key hook (SendKeys `e` and arrows):
#   1. Fresh profile + a 14-game HOMEDECK_EPIC_ROOT fixture; bare `e` imports
#      the games (Library only, no Home pins).
#   2. Invoke AutomationId library-open → Library root; the
#      library-folder-open peer appears with Name "Open <folder>".
#   3. Invoke library-folder-open → library-folder-page Name reads
#      "<folder>: page 1 of 2, games 1-9 of 14, focused Paging Game 01".
#   4. Invoke library-folder-next-page / -prev-page → page 2 (focused game
#      10) and back to page 1.
#   5. D-pad: {DOWN} x3 walks off page 1 onto game 10 (page 2); {UP} goes
#      back to game 07 on page 1.
#   6. Invoke library-folder-back → Library root again (folder peers gone).
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$Games = 14
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Text;
using System.Runtime.InteropServices;
public static class HdPage {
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
$lib = Join-Path $env:APPDATA 'Horton Press\HomeDeck\library.json'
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
# Finished bare-key imports (lib/core/scan_trace.dart). library.json has the
# apps before the import returns, and its completion focuses the first game
# (opening that folder if the Library is up), so navigate after this moves.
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
    [void][HdPage]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdPage]::GetForegroundWindow() -eq $hwnd) { return }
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
# Polls the library-folder-page Name until it contains $expected.
function Wait-Page([string]$label, [string]$expected, [int]$timeoutSec = 10) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ok = WaitFor { (UiaName 'library-folder-page').Contains($expected) } $timeoutSec
  Check $label $ok ("after {0:N0}ms name='{1}' expected~'{2}'" -f $sw.ElapsedMilliseconds, (UiaName 'library-folder-page'), $expected)
  if (-not $ok) { Dump-Diag $label }
}
function Dump-Diag([string]$label) {
  Log ("  children: {0}" -f [HdPage]::Children($hwnd))
  try {
    $all = [Windows.Automation.AutomationElement]::FromHandle($hwnd).FindAll(
      [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
    Log ("  uia: {0}" -f (($all | Select-Object -First 40 | ForEach-Object { "[{0}|{1}]" -f $_.Current.AutomationId, $_.Current.Name }) -join ' '))
  } catch { Log "  uia dump failed: $_" }
  try {
    $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds
    $bmp = New-Object Drawing.Bitmap $b.Width, $b.Height
    [Drawing.Graphics]::FromImage($bmp).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size)
    New-Item -ItemType Directory -Force -Path smoke-diag | Out-Null
    $bmp.Save((Join-Path $PWD "smoke-diag\paging_$label.png"))
  } catch { Log "  screenshot failed: $_" }
}

$fixtureRoot = Join-Path $env:TEMP 'homedeck-smoke-paging'
try {
  # 1: fresh profile + 14-game Epic fixture, imported with bare `e`.
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
  $manifests = Join-Path $fixtureRoot 'Manifests'
  New-Item -ItemType Directory -Force -Path $manifests | Out-Null
  foreach ($n in 1..$Games) {
    $nn = '{0:D2}' -f $n
    [IO.File]::WriteAllText((Join-Path $manifests "paging$nn.item"),
      ('{{"AppName":"PagingGame{0}","DisplayName":"Paging Game {0}","CatalogNamespace":"pns{0}","CatalogItemId":"pitem{0}"}}' -f $nn))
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

  $tab = Wait-Uia 'library-open' 30
  Check 'paging_library_open_found' ($null -ne $tab) 'AutomationId library-open on Home'
  Check 'paging_no_folder_peers_on_home' ($null -eq (Find-Uia 'library-folder-page') -and $null -eq (Find-Uia 'library-folder-open')) 'Home shows no folder peers'

  Focus-HomeDeck
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $ends0 = ScanEnds 'epic'
  $shell.SendKeys('e')
  $imported = WaitFor { (AppCount) -ge $Games -and (ScanEnds 'epic') -gt $ends0 } 60
  Check 'paging_scan_e' $imported ("apps={0} after {1:N0}ms" -f (AppCount), $sw.ElapsedMilliseconds)

  # 2: Library tab via UIA.
  $sw.Restart()
  Check 'paging_library_open_invoked' (Invoke-Id 'library-open') 'InvokePattern'
  $open = Wait-Uia 'library-folder-open' 15
  $openName = if ($open) { [string]$open.Current.Name } else { '' }
  Check 'paging_folder_open_found' ($null -ne $open -and $openName.StartsWith('Open ')) ("name='{0}' after {1:N0}ms" -f $openName, $sw.ElapsedMilliseconds)
  if ($null -eq $open) { Dump-Diag 'folder_open_miss' }
  Check 'paging_library_open_hidden' (Wait-Gone 'library-open' 5) 'library-open hidden on the Library tab'

  # 3: open the folder (same as A on the focused folder).
  Check 'paging_folder_open_invoked' (Invoke-Id 'library-folder-open') 'InvokePattern'
  Wait-Page 'paging_page1' "page 1 of 2, games 1-9 of $Games, focused Paging Game 01" 15
  Check 'paging_folder_open_hidden' (Wait-Gone 'library-folder-open' 5) 'library-folder-open hidden inside the folder'

  # 4: page buttons.
  Check 'paging_next_invoked' (Invoke-Id 'library-folder-next-page') 'InvokePattern'
  Wait-Page 'paging_next_page2' "page 2 of 2, games 10-$Games of $Games, focused Paging Game 10"
  Check 'paging_prev_invoked' (Invoke-Id 'library-folder-prev-page') 'InvokePattern'
  Wait-Page 'paging_prev_page1' "page 1 of 2, games 1-9 of $Games, focused Paging Game 01"

  # 5: D-pad (runner WH_KEYBOARD_LL arrows → Dart nudge).
  Focus-HomeDeck
  foreach ($i in 1..3) { $shell.SendKeys('{DOWN}'); Start-Sleep -Milliseconds 400 }
  Wait-Page 'paging_dpad_down_page2' "page 2 of 2, games 10-$Games of $Games, focused Paging Game 10"
  Focus-HomeDeck
  $shell.SendKeys('{UP}')
  Wait-Page 'paging_dpad_up_page1' "page 1 of 2, games 1-9 of $Games, focused Paging Game 07"

  # 6: back to the Library root.
  Check 'paging_back_invoked' (Invoke-Id 'library-folder-back') 'InvokePattern'
  Check 'paging_back_root' ($null -ne (Wait-Uia 'library-folder-open' 10)) 'library-folder-open visible again'
  Check 'paging_folder_peers_hidden' (Wait-Gone 'library-folder-page' 5) 'library-folder-page hidden at the root'

  $r = [IntPtr]::Zero
  $answered = [HdPage]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -ne [IntPtr]::Zero
  Check 'paging_responsive' $answered 'WM_NULL answered within 2s'
} finally {
  if ($proc) { Stop-Process -Id $proc.Id -Force -ErrorAction SilentlyContinue }
  Remove-Item -Recurse -Force $fixtureRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Log ("PAGING_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Log 'PAGING_SMOKE PASS'
exit 0
