# CI smoke: HomeDeck ends cleanly however it is ended. Each pass starts the
# release exe on a fresh profile (HOMEDECK_STORES_FIXTURE_ONLY=1, empty
# fixture roots), waits for the window, reads `native-trace-state` and
# `settings-open` over UIA (UIA peers live while it ends, as on the Ally),
# optionally opens Settings, then ends it one way:
#   wm_close        PostMessage(WM_CLOSE) to the top-level window
#   close_main      Process.CloseMainWindow()
#   alt_f4          Alt+F4 while HomeDeck is foreground (through the hook)
#   taskkill        taskkill /pid (no /f: WM_CLOSE from another process)
#   stop_process    Stop-Process -Force (TerminateProcess)
# Every method also runs on a seeded profile (tool/fixtures/shutdown-pager30:
# 30 synthetic Native games with non-existent targets, never launched) with
# the Library open, a whole-tree UIA walk and a dwell, once with Home music
# playing and once with it off (`music-state` gates which).
# HomeDeck has no in-app exit command, so there is no "own exit" route.
# Ally #130 run: every end crashed (0xC0000409 abort, UI thread, in the
# audioplayers_windows teardown) only with a real audio device; CI installs a
# virtual one (VB-CABLE) before this smoke so the media engine really plays.
# Gates per pass: the UI process exits within 20 s with 0 (Stop-Process: -1,
# its own TerminateProcess code); the --homedeck-trace-writer child exits
# too and not with a crash code (0xC0000xxx / 0x8000xxxx / 3 = abort); no
# Application Error 1000 / WER 1001 / hang 1002 event names homedeck.exe;
# no new WER dump. With -DumpDir, WER LocalDumps (full) are enabled for
# homedeck.exe (needs admin; CI is) and any dump is analysed with cdb if the
# Debugging Tools are present (symbols from -SymbolPath).
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [string]$DumpDir = (Join-Path $PWD 'smoke-shutdown\dumps'),
  [string]$SymbolPath = '',
  [int]$Rounds = 2,
  # Seeded passes copy this profile (30 synthetic Native games with
  # non-existent targets, 18 collections; nothing is ever launched), open
  # the Library, walk the whole UIA tree and dwell before ending.
  [string]$SeedProfile = (Join-Path $PSScriptRoot 'fixtures\shutdown-pager30'),
  [int]$SeedDwellSec = 8,
  [string[]]$Methods = @('wm_close', 'close_main', 'alt_f4', 'taskkill', 'stop_process')
)
$ErrorActionPreference = 'Stop'
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdShutdown {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr h, uint m, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, UIntPtr extra);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$out = Split-Path $DumpDir
New-Item -ItemType Directory -Force -Path $out, $DumpDir | Out-Null
$failures = New-Object System.Collections.Generic.List[string]
function Log($m) { Write-Host ("[{0}] {1}" -f (Get-Date).ToString('HH:mm:ss.fff'), $m) }
function Check($name, [bool]$ok, $detail) {
  Log ("CHECK {0}: {1} -- {2}" -f $name, $(if ($ok) { 'PASS' } else { 'FAIL' }), $detail)
  if (-not $ok) { $failures.Add($name) }
}

# WER LocalDumps for homedeck.exe only; restored at the end.
$werKey = 'HKLM:\SOFTWARE\Microsoft\Windows\Windows Error Reporting\LocalDumps\homedeck.exe'
$werCreated = $false
try {
  if (-not (Test-Path $werKey)) { New-Item -Path $werKey -Force | Out-Null; $werCreated = $true }
  New-ItemProperty -Path $werKey -Name DumpFolder -PropertyType ExpandString -Value $DumpDir -Force | Out-Null
  New-ItemProperty -Path $werKey -Name DumpType -PropertyType DWord -Value 2 -Force | Out-Null
  New-ItemProperty -Path $werKey -Name DumpCount -PropertyType DWord -Value 20 -Force | Out-Null
  Log "WER LocalDumps -> $DumpDir"
} catch { Log "warn: WER LocalDumps not enabled ($_); events and exit codes still gate" }

$fixRoot = Join-Path $env:TEMP 'homedeck-shutdown'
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
foreach ($dir in $roots.Values) { if ($dir -ne '1') { New-Item -ItemType Directory -Force -Path $dir | Out-Null } }

$script:proc = $null
$script:hwnd = [IntPtr]::Zero
$script:hung = 0
function Probe() {
  $r = [IntPtr]::Zero
  if ([HdShutdown]::SendMessageTimeout($script:hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
    $script:hung++
  }
}
function Find-Uia([string]$automationId) {
  $root = [Windows.Automation.AutomationElement]::FromHandle($script:hwnd)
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
function CrashEvents([datetime]$since) {
  try {
    return @(Get-WinEvent -FilterHashtable @{ LogName = 'Application'; Id = 1000, 1001, 1002; StartTime = $since } -ErrorAction Stop |
      Where-Object { $_.Message -match 'homedeck\.exe' })
  } catch { return @() }
}
function Hex([int]$code) { return '0x{0:X8}' -f $code }
function IsCrashCode([int]$code) {
  # NTSTATUS error / warning (0xC..., 0x8...) or abort()'s 3.
  $u = [BitConverter]::ToUInt32([BitConverter]::GetBytes($code), 0)
  return $u -ge [uint32]2147483648 -or $code -eq 3
}
function TraceWriterChild([int]$parent) {
  return @(Get-CimInstance Win32_Process -Filter "ParentProcessId=$parent" |
    Where-Object { $_.CommandLine -match '--homedeck-trace-writer' })
}

function Invoke-Peer($el) {
  $pattern = $null
  if ($null -ne $el -and $el.TryGetCurrentPattern([Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) { $pattern.Invoke(); return $true }
  return $false
}
function Run-Pass([string]$method, [bool]$settings, [int]$round, [bool]$seeded = $false, [bool]$musicOff = $false) {
  $tag = "{0}{1}{2}{3}_r{4}" -f $method, $(if ($seeded) { '_seeded' } else { '' }), $(if ($musicOff) { '_nomusic' } else { '' }),
    $(if ($settings) { '_settings' } else { '' }), $round
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  if ($seeded) {
    New-Item -ItemType Directory -Force -Path $profileDir | Out-Null
    Copy-Item -Recurse -Force (Join-Path $SeedProfile '*') $profileDir
    if ($musicOff) {
      $libPath = Join-Path $profileDir 'library.json'
      $j = Get-Content $libPath -Raw | ConvertFrom-Json
      $j.audio.musicEnabled = $false
      [IO.File]::WriteAllText($libPath, ($j | ConvertTo-Json -Depth 32 -Compress))
    }
  }
  $dumpsBefore = @(Get-ChildItem $DumpDir -Filter *.dmp -ErrorAction SilentlyContinue).Count
  $since = (Get-Date).AddSeconds(-1)
  foreach ($k in $roots.Keys) { Set-Item -Path "Env:$k" -Value $roots[$k] }
  $script:proc = Start-Process $Exe -PassThru
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  $null = $script:proc.Handle  # keep the handle so ExitCode stays readable
  $script:hwnd = [IntPtr]::Zero
  $deadline = (Get-Date).AddSeconds(60)
  while ((Get-Date) -lt $deadline -and $script:hwnd -eq [IntPtr]::Zero) {
    Start-Sleep -Milliseconds 250
    $script:proc.Refresh()
    $script:hwnd = $script:proc.MainWindowHandle
  }
  if ($script:hwnd -eq [IntPtr]::Zero) { Check "${tag}_window" $false 'HomeDeck window never appeared'; return }
  $child = $null
  $childInfo = @(TraceWriterChild $script:proc.Id)
  if ($childInfo.Count -gt 0) {
    try { $child = Get-Process -Id $childInfo[0].ProcessId; $null = $child.Handle } catch { $child = $null }
  }
  $trace = Wait-Uia 'native-trace-state' 30
  $open = Wait-Uia 'settings-open' 30
  Check "${tag}_ready" ($null -ne $trace -and $null -ne $open) ("pid={0} child={1} trace='{2}'" -f $script:proc.Id,
    $(if ($child) { $child.Id } else { 'none' }), $(if ($trace) { $trace.Current.Name } else { '' }))
  if ($seeded) {
    $null = Invoke-Peer (Wait-Uia 'library-open' 15)
    Start-Sleep -Seconds 2
    try {
      $all = [Windows.Automation.AutomationElement]::FromHandle($script:hwnd).FindAll(
        [Windows.Automation.TreeScope]::Descendants, [Windows.Automation.Condition]::TrueCondition)
      Log ("  UIA tree: {0} elements" -f $all.Count)
    } catch { Log "  UIA FindAll failed: $_" }
    Start-Sleep -Seconds $SeedDwellSec
    # Home music really on / really off (read before Settings hides it).
    $music = Find-Uia 'music-state'
    $musicName = if ($music) { [string]$music.Current.Name } else { '' }
    $want = if ($musicOff) { 'playing=false' } else { 'playing=true' }
    Check "${tag}_music" ($musicName -match "^$want ") ("music-state='{0}' want {1}" -f $musicName, $want)
  }
  if ($settings -and $null -ne $open) {
    $null = Invoke-Peer (Wait-Uia 'settings-open' 5)
    $null = Wait-Uia 'settings-retro-signin' 15
  }
  Start-Sleep -Seconds 2
  Probe
  $expected = 0
  Log "  end $tag via $method"
  switch ($method) {
    'wm_close' { [void][HdShutdown]::PostMessage($script:hwnd, 0x0010, [IntPtr]::Zero, [IntPtr]::Zero) }
    'close_main' { [void]$script:proc.CloseMainWindow() }
    'alt_f4' {
      for ($i = 0; $i -lt 5 -and [HdShutdown]::GetForegroundWindow() -ne $script:hwnd; $i++) {
        [void][HdShutdown]::SetForegroundWindow($script:hwnd); Start-Sleep -Milliseconds 300
      }
      [HdShutdown]::keybd_event(0x12, 0, 0, [UIntPtr]::Zero)
      [HdShutdown]::keybd_event(0x73, 0, 0, [UIntPtr]::Zero)
      [HdShutdown]::keybd_event(0x73, 0, 2, [UIntPtr]::Zero)
      [HdShutdown]::keybd_event(0x12, 0, 2, [UIntPtr]::Zero)
    }
    'taskkill' { & taskkill.exe /pid $script:proc.Id | Out-Null }
    'stop_process' { Stop-Process -Id $script:proc.Id -Force; $expected = -1 }
  }
  $exited = $script:proc.WaitForExit(20000)
  if (-not $exited) {
    Check "${tag}_exited" $false 'UI process still running after 20 s'
    Stop-Process -Id $script:proc.Id -Force -ErrorAction SilentlyContinue
    [void]$script:proc.WaitForExit(10000)
  }
  $code = $script:proc.ExitCode
  if ($exited) {
    Check "${tag}_ui_exit" ($code -eq $expected) ("exit={0} expected {1}" -f (Hex $code), $expected)
  }
  if ($child) {
    $childExited = $child.WaitForExit(10000)
    $childCode = if ($childExited) { $child.ExitCode } else { $null }
    Check "${tag}_writer_exit" ($childExited -and -not (IsCrashCode $childCode)) ("writer pid={0} exited={1} exit={2}" -f $child.Id, $childExited,
      $(if ($null -ne $childCode) { Hex $childCode } else { 'n/a' }))
  } else {
    Check "${tag}_writer_seen" $false 'no --homedeck-trace-writer child found'
  }
  Start-Sleep -Seconds 3
  $events = @(CrashEvents $since)
  foreach ($e in $events) { Log ("  event {0} {1}: {2}" -f $e.Id, $e.TimeCreated, ($e.Message -replace '\s+', ' ')) }
  Check "${tag}_no_crash_event" ($events.Count -eq 0) ("{0} Application Error / WER / hang entries" -f $events.Count)
  $dumpsAfter = @(Get-ChildItem $DumpDir -Filter *.dmp -ErrorAction SilentlyContinue).Count
  Check "${tag}_no_dump" ($dumpsAfter -eq $dumpsBefore) ("{0} new dumps" -f ($dumpsAfter - $dumpsBefore))
  $script:proc = $null
  Start-Sleep -Milliseconds 800
}

try {
  for ($round = 1; $round -le $Rounds; $round++) {
    foreach ($m in $Methods) {
      Run-Pass $m $false $round
      Run-Pass $m $true $round
      if (Test-Path $SeedProfile) {
        Run-Pass $m $true $round $true $false
        Run-Pass $m $true $round $true $true
      }
    }
  }
  Check 'shutdown_no_hung_probes' ($script:hung -eq 0) ("hung={0}" -f $script:hung)
} finally {
  if ($script:proc -and -not $script:proc.HasExited) { Stop-Process -Id $script:proc.Id -Force -ErrorAction SilentlyContinue }
  if ($werCreated) { Remove-Item -Path $werKey -Recurse -Force -ErrorAction SilentlyContinue }
  $dumps = @(Get-ChildItem $DumpDir -Filter *.dmp -ErrorAction SilentlyContinue)
  if ($dumps.Count -gt 0) {
    $cdb = @("${env:ProgramFiles(x86)}\Windows Kits\10\Debuggers\x64\cdb.exe",
             "$env:ProgramFiles\Windows Kits\10\Debuggers\x64\cdb.exe") | Where-Object { Test-Path $_ } | Select-Object -First 1
    $sym = "srv*$env:TEMP\symcache*https://msdl.microsoft.com/download/symbols"
    if ($SymbolPath) { $sym = "$SymbolPath;$sym" }
    foreach ($d in $dumps | Select-Object -First 3) {
      Log "dump $($d.Name) ($($d.Length) bytes)"
      if ($cdb) {
        $report = Join-Path $out ($d.BaseName + '.txt')
        & $cdb -z $d.FullName -y $sym -i (Split-Path $Exe) -logo $report -c '.symfix+;.reload;.ecxr;kn 60;~*kn 30;!analyze -v;lmv m homedeck;q' | Out-Null
        Get-Content $report | Select-Object -First 400 | ForEach-Object { Write-Host $_ }
      } else { Log '  cdb not found; dump kept for upload' }
    }
  }
}
if ($failures.Count -gt 0) {
  Write-Host ("SHUTDOWN_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
Write-Host 'SHUTDOWN_SMOKE PASS'
