# CI smoke: M97 optional RetroAchievements sign-in, against a local fake
# (tool/retro_fake_server.ps1 on 127.0.0.1). No request ever goes to
# retroachievements.org: HOMEDECK_RA_BASE_URL points HomeDeck at the fake
# (HomeDeck accepts only a loopback origin there), and the signed-out gates
# also prove HomeDeck opens no TCP connection to anything but loopback.
# HOMEDECK_STORES_FIXTURE_ONLY=1 with one synthetic Game Boy ROM fixture.
# No step ever sends {ENTER} or presses A on a tile: 0 launches expected.
#   1. Signed out (fresh profile): `retro-state` signed_in=no requests=0;
#      `settings-retro-signin` only while Settings is open; Trophies (bare
#      `c`) and Settings make 0 fake requests and HomeDeck holds no
#      non-loopback TCP connection; no credential in Credential Manager.
#   2. Bad key: Invoke `settings-retro-signin` (sheet opens), type the user
#      name (hook typing), Invoke again (key field), type a wrong key,
#      Invoke (submit) -> last=bad_key, still signed out, no credential.
#   3. Good key: retype the key, submit -> signed_in=yes, the credential is
#      in Credential Manager, `settings-retro-signout` shows.
#   4. Esc closes Settings; Trophies -> the fake sees the hash list,
#      completion and recent unlock reads once; matched=1; the cache folder
#      exists. A second Trophies visit asks nothing more.
#   5. Restart: signed_in=yes from Credential Manager, 0 requests at start.
#   6. Settings -> Invoke `settings-retro-signout` twice (arm, confirm) ->
#      signed_in=no, the credential and the cache folder are gone, trace
#      `retro_signout ok=true`.
#   7. Restart: signed out, Trophies makes 0 requests.
# Every file under the HomeDeck profile and the trace is scanned: neither
# the user name nor the key appears. Every process: 0 fixture launches,
# 0 native launch_dispatch, 0 hung WM_NULL probes.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$PopulateTimeoutSec = 90
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdRetro {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
  [StructLayout(LayoutKind.Sequential)] public struct RECT { public int L, T, R, B; }
  [StructLayout(LayoutKind.Sequential)] public struct GUITHREADINFO {
    public int cbSize; public int flags; public IntPtr hwndActive, hwndFocus, hwndCapture, hwndMenuOwner, hwndMoveSize, hwndCaret; public RECT rcCaret;
  }
  [DllImport("user32.dll")] public static extern bool GetGUIThreadInfo(uint tid, ref GUITHREADINFO info);
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr h, out uint pid);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetClassName(IntPtr h, System.Text.StringBuilder s, int n);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string cls, string title);
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint a, uint b, bool attach);
  [DllImport("user32.dll")] public static extern IntPtr SetFocus(IntPtr h);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  // Class name of the window holding keyboard focus on HomeDeck's UI thread.
  public static string FocusClass(IntPtr top) {
    uint pid; uint tid = GetWindowThreadProcessId(top, out pid);
    GUITHREADINFO info = new GUITHREADINFO(); info.cbSize = Marshal.SizeOf(typeof(GUITHREADINFO));
    if (!GetGUIThreadInfo(tid, ref info)) return "error";
    if (info.hwndFocus == IntPtr.Zero) return "none";
    System.Text.StringBuilder sb = new System.Text.StringBuilder(128);
    GetClassName(info.hwndFocus, sb, sb.Capacity); return sb.ToString();
  }
  // Moves Win32 keyboard focus onto HomeDeck's child window of class `cls`
  // (what a UIA client focusing that element would do).
  public static bool FocusChild(IntPtr top, string cls) {
    IntPtr child = FindWindowEx(top, IntPtr.Zero, cls, null);
    if (child == IntPtr.Zero) return false;
    uint pid; uint tid = GetWindowThreadProcessId(top, out pid); uint me = GetCurrentThreadId();
    if (!AttachThreadInput(me, tid, true)) return false;
    try { SetFocus(child); } finally { AttachThreadInput(me, tid, false); }
    return true;
  }
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$cacheDir = Join-Path $profileDir 'retroachievements'
$credTarget = 'HortonPress/HomeDeck/RetroAchievements'
# Synthetic values (never a real account).
$fakeUser = 'FakeUser01'
$fakeKey = 'SynthKey0SynthKey0SynthKey0Synth'
$wrongKey = 'WrongKey0WrongKey0WrongKey0Wrong'
$shots = Join-Path $PWD 'smoke-retro'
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

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdRetro]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdRetro]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdRetro]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "retro_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
# Letters / digits only (no SendKeys specials); one at a time so the hook
# sees each with its own Shift state.
function TypeText([string]$text) {
  Focus-HomeDeck
  foreach ($ch in $text.ToCharArray()) {
    $shell.SendKeys([string]$ch)
    Start-Sleep -Milliseconds 60
  }
  Start-Sleep -Milliseconds 300
  Probe
}
function State() { return UiaName 'retro-state' }
# Keyboard focus is on the Flutter view (what typing in the sheet needs).
function ViewFocused() { return [HdRetro]::FocusClass($hwnd) -eq 'FLUTTERVIEW' }
function FocusCheck([string]$tag) {
  Check "${tag}_view_focus" (WaitFor { ViewFocused } 5) ("focus={0} fg={1}" -f [HdRetro]::FocusClass($hwnd), ([HdRetro]::GetForegroundWindow() -eq $hwnd))
}
# `retro-state` field, e.g. Field 'requests' -> '0'.
function Field([string]$name) {
  foreach ($part in ((State) -split ' ')) {
    $kv = $part -split '=', 2
    if ($kv.Count -eq 2 -and $kv[0] -eq $name) { return $kv[1] }
  }
  return ''
}
# `cmdkey /list:<target>` echoes the target in its header even when there is
# no entry ("* NONE *"); an entry is a `Target:` line naming it.
function CredentialSaved() {
  $out = @(& cmdkey.exe "/list:$credTarget" 2>&1 | ForEach-Object { [string]$_ })
  return @($out | Where-Object { $_ -match ('^\s*Target:.*' + [regex]::Escape($credTarget)) }).Count -gt 0
}
# TCP connections HomeDeck holds to anything but loopback.
function RemoteConnections() {
  if (-not $proc) { return @() }
  try {
    return @(Get-NetTCPConnection -OwningProcess $proc.Id -ErrorAction SilentlyContinue |
      Where-Object { $_.RemoteAddress -and $_.RemoteAddress -notin @('127.0.0.1', '::1', '0.0.0.0', '::') -and $_.State -ne 'Listen' })
  } catch { return @() }
}

$fixRoot = Join-Path $env:TEMP 'homedeck-retro'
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
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
$fakeLog = Join-Path $fixRoot 'fake-requests.log'
$fake = $null
function FakeCount([string]$endpoint = '') {
  if (-not (Test-Path $fakeLog)) { return 0 }
  $lines = @(Get-Content $fakeLog)
  if ($endpoint) { $lines = @($lines | Where-Object { $_ -like "$endpoint *" }) }
  return $lines.Count
}
function Start-HomeDeck() {
  foreach ($k in $roots.Keys) { Set-Item -Path "Env:$k" -Value $roots[$k] }
  $env:HOMEDECK_RA_BASE_URL = $script:fakeOrigin
  $script:hwnd = [IntPtr]::Zero
  $script:proc = Start-Process $Exe -PassThru
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  Remove-Item Env:HOMEDECK_RA_BASE_URL -ErrorAction SilentlyContinue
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
function NoDispatch([string]$tag) {
  try {
    $status = Read-HdNativeTraceStatus $hwnd
    Check "${tag}_no_dispatch" ($status.Dispatches -eq 0) $status.Wire
  } catch {
    Check "${tag}_no_dispatch" $false "native-trace-state: $_"
  }
}
function TraceHas([string]$text) {
  try {
    return @((Get-HdCompleteTrace -Path $trace -Window $hwnd) | Select-String -SimpleMatch $text).Count -gt 0
  } catch { Log "  trace read failed: $_"; return $false }
}
function Open-Settings([string]$tag, [string]$button) {
  $ok = (Invoke-Id 'settings-open' 15) -and ($null -ne (Wait-Uia $button 10))
  Check "${tag}_settings_open" $ok ("{0}='{1}' retro-state='{2}'" -f $button, (UiaName $button), (State))
  return $ok
}
function Close-Settings([string]$tag) {
  Focus-HomeDeck
  Key '{ESC}'
  $closed = WaitFor { $null -eq (Find-Uia 'settings-retro-signin') -and $null -eq (Find-Uia 'settings-retro-signout') -and $null -ne (Find-Uia 'settings-open') } 10
  Check "${tag}_esc_closed" $closed ("retro-state='{0}'" -f (State))
}
function Trophies([string]$tag) {
  Focus-HomeDeck
  Key 'c'
  Check "${tag}_trophies_open" (WaitFor { (UiaName 'achievements-state') -like 'tab=open*' } 15) ("achievements-state='{0}'" -f (UiaName 'achievements-state'))
}
function NoSecretsOnDisk([string]$tag) {
  $hits = @()
  $files = @(Get-ChildItem -Path $profileDir -Recurse -File -ErrorAction SilentlyContinue)
  if (Test-Path $trace) { $files += Get-Item $trace }
  foreach ($f in $files) {
    try {
      $text = [IO.File]::ReadAllText($f.FullName)
      if ($text.Contains($fakeKey) -or $text.Contains($wrongKey) -or $text.IndexOf($fakeUser, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
        $hits += $f.FullName
      }
    } catch {}
  }
  $logText = if (Test-Path $fakeLog) { [IO.File]::ReadAllText($fakeLog) } else { '' }
  if ($logText.Contains($fakeKey) -or $logText.Contains($fakeUser)) { $hits += $fakeLog }
  Check "${tag}_no_secrets_on_disk" ($hits.Count -eq 0) ("files={0} hits={1}" -f $files.Count, ($hits -join ';'))
}
function NoNamesInUia([string]$tag) {
  $names = @((State), (UiaName 'settings-retro-signin'), (UiaName 'settings-retro-signout'))
  $bad = @($names | Where-Object { $_.Contains($fakeKey) -or $_.IndexOf($fakeUser, [StringComparison]::OrdinalIgnoreCase) -ge 0 })
  Check "${tag}_no_secrets_in_uia" ($bad.Count -eq 0) ("names='{0}'" -f ($names -join "' '"))
}

try {
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -ne 'HOMEDECK_STORES_FIXTURE_ONLY') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  New-Item -ItemType Directory -Force -Path $bin | Out-Null
  # Synthetic Game Boy ROM (no real game): 4 KiB of a fixed pattern.
  $rom = Join-Path $roots.HOMEDECK_ROM_ROOT 'Synthetic Quest.gb'
  $bytes = New-Object byte[] 4096
  for ($i = 0; $i -lt $bytes.Length; $i++) { $bytes[$i] = [byte](($i * 31 + 1) -band 0xFF) }
  [IO.File]::WriteAllBytes($rom, $bytes)
  $romHash = (Get-FileHash -Algorithm MD5 -Path $rom).Hash.ToLowerInvariant()
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force $trace -ErrorAction SilentlyContinue
  & cmdkey.exe "/delete:$credTarget" 2>&1 | Out-Null
  Check 'start_no_credential' (-not (CredentialSaved)) 'Credential Manager has no HomeDeck RetroAchievements entry'

  # The local fake on a free loopback port.
  $probe = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
  $probe.Start(); $port = $probe.LocalEndpoint.Port; $probe.Stop()
  $script:fakeOrigin = "http://127.0.0.1:$port"
  $fakeScript = Join-Path $PSScriptRoot 'retro_fake_server.ps1'
  $fake = Start-Process powershell -PassThru -WindowStyle Hidden -ArgumentList @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $fakeScript,
    '-Port', $port, '-RomHash', $romHash, '-Log', $fakeLog)
  Check 'fake_ready' (WaitFor { Test-Path "$fakeLog.ready" } 30) ("origin={0}" -f $script:fakeOrigin)

  # 1. Signed out.
  Start-HomeDeck
  Check 'signed_out_state' (WaitFor { (Field 'signed_in') -eq 'no' } 30) ("retro-state='{0}'" -f (State))
  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Check 'populated' ((Invoke-Id 'library-empty-rescan' 15) -and (WaitFor { (AppCount) -ge 1 } $PopulateTimeoutSec)) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
  Check 'signed_out_rows_hidden' ($null -eq (Find-Uia 'settings-retro-signin') -and $null -eq (Find-Uia 'settings-retro-signout')) 'row peers hidden while Settings is closed'
  Trophies 'signed_out'
  Start-Sleep -Milliseconds 1500
  if (Open-Settings 'signed_out' 'settings-retro-signin') {
    Check 'signed_out_signin_name' ((UiaName 'settings-retro-signin') -eq 'Sign in to RetroAchievements') ("name='{0}'" -f (UiaName 'settings-retro-signin'))
    Check 'signed_out_no_signout' ($null -eq (Find-Uia 'settings-retro-signout')) 'settings-retro-signout hidden'
    Close-Settings 'signed_out'
  }
  Check 'signed_out_zero_requests' ((Field 'requests') -eq '0' -and (FakeCount) -eq 0) ("retro-state='{0}' fake={1}" -f (State), (FakeCount))
  $remote = RemoteConnections
  Check 'signed_out_no_remote_tcp' ($remote.Count -eq 0) ("connections={0}" -f (($remote | ForEach-Object { "$($_.RemoteAddress):$($_.RemotePort)/$($_.State)" }) -join ','))
  Check 'signed_out_no_cache' (-not (Test-Path $cacheDir)) $cacheDir
  Shot 'signed_out'

  # 2. Bad key.
  if (Open-Settings 'bad' 'settings-retro-signin') {
    Focus-HomeDeck
    Check 'bad_sheet_open' ((Invoke-Id 'settings-retro-signin' 5) -and (WaitFor { (Field 'sheet') -eq 'open' -and (Field 'field') -eq 'user' } 10)) ("retro-state='{0}'" -f (State))
    FocusCheck 'open'
    # Ally #129 RA3: a peer HWND never keeps keyboard focus. Push focus onto
    # the sign-in peer (as a UIA client focusing it would) and expect it
    # back on the Flutter view.
    Check 'peer_focus_pushed' ([HdRetro]::FocusChild($hwnd, 'HomeDeckRetroSignInUiaPeer')) 'SetFocus on the settings-retro-signin peer HWND'
    FocusCheck 'peer_focus_bounced'
    TypeText $fakeUser
    Check 'bad_user_typed' (WaitFor { (Field 'user_len') -eq "$($fakeUser.Length)" } 10) ("retro-state='{0}'" -f (State))
    [void](Invoke-Id 'settings-retro-signin' 5)
    Check 'bad_key_field' (WaitFor { (Field 'field') -eq 'key' } 10) ("retro-state='{0}'" -f (State))
    # The Ally RA3 finding: after Next the key must still be typeable.
    FocusCheck 'next'
    TypeText $wrongKey
    Check 'bad_key_typed' (WaitFor { (Field 'key_len') -eq "$($wrongKey.Length)" } 10) ("retro-state='{0}'" -f (State))
    NoNamesInUia 'bad_typed'
    Shot 'sheet_typed'
    [void](Invoke-Id 'settings-retro-signin' 5)
    FocusCheck 'submit_bad'
    Check 'bad_refused' (WaitFor { (Field 'last') -eq 'bad_key' -and (Field 'busy') -eq 'no' } 20) ("retro-state='{0}'" -f (State))
    Check 'bad_still_signed_out' ((Field 'signed_in') -eq 'no' -and (Field 'sheet') -eq 'open' -and (Field 'key_len') -eq '0') ("retro-state='{0}'" -f (State))
    Check 'bad_no_credential' (-not (CredentialSaved)) 'no credential after a refused key'
    Check 'bad_one_request' ((FakeCount 'API_GetUserProfile') -eq 1) ("fake profile={0}" -f (FakeCount 'API_GetUserProfile'))
    Shot 'bad_key'

    # 3. Good key (the sheet stays on the key field).
    TypeText $fakeKey
    Check 'good_key_typed' (WaitFor { (Field 'key_len') -eq "$($fakeKey.Length)" } 10) ("retro-state='{0}'" -f (State))
    [void](Invoke-Id 'settings-retro-signin' 5)
    Check 'good_signed_in' (WaitFor { (Field 'signed_in') -eq 'yes' -and (Field 'sheet') -eq 'closed' } 20) ("retro-state='{0}'" -f (State))
    Check 'good_credential_saved' (CredentialSaved) 'Credential Manager holds HortonPress/HomeDeck/RetroAchievements'
    Check 'good_signout_shown' ((UiaName 'settings-retro-signout') -eq 'Sign out of RetroAchievements' -and $null -eq (Find-Uia 'settings-retro-signin')) ("signout='{0}'" -f (UiaName 'settings-retro-signout'))
    Check 'good_trace' (TraceHas 'retro_signin result=ok') 'retro_signin result=ok'
    NoNamesInUia 'signed_in'
    Shot 'signed_in'
    Close-Settings 'signed_in'
  }

  # 4. Trophies reads the fake once.
  $before = FakeCount
  Trophies 'signed_in'
  Check 'signed_in_matched' (WaitFor { (Field 'matched') -eq '1' -and (Field 'busy') -eq 'no' } 30) ("retro-state='{0}' fake={1}" -f (State), ((Get-Content $fakeLog -ErrorAction SilentlyContinue) -join ';'))
  Check 'signed_in_reads' ((FakeCount 'API_GetGameList') -eq 1 -and (FakeCount 'API_GetUserCompletionProgress') -eq 1 -and (FakeCount 'API_GetUserRecentAchievements') -eq 1) ("fake={0}" -f ((Get-Content $fakeLog) -join ';'))
  Check 'signed_in_row' (WaitFor { (UiaName 'achievements-state') -like '*games=1*' } 15) ("achievements-state='{0}'" -f (UiaName 'achievements-state'))
  Check 'signed_in_cache' (Test-Path $cacheDir) $cacheDir
  Shot 'trophies'
  $afterFirst = FakeCount
  # Leave the tab (Library) and come back: within 10 minutes nothing is
  # asked again.
  [void](Invoke-Id 'library-open' 10)
  Start-Sleep -Milliseconds 600
  Trophies 'signed_in_again'
  Start-Sleep -Milliseconds 1500
  Check 'signed_in_cached' ((FakeCount) -eq $afterFirst) ("fake before={0} first={1} now={2}" -f $before, $afterFirst, (FakeCount))
  Check 'run1_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run1'
  Stop-HomeDeck

  # 5. Restart: signed in from Credential Manager, nothing asked at start.
  $atStop = FakeCount
  Start-HomeDeck
  Check 'restart_signed_in' (WaitFor { (Field 'signed_in') -eq 'yes' } 30) ("retro-state='{0}'" -f (State))
  Start-Sleep -Milliseconds 1500
  Check 'restart_no_requests' ((Field 'requests') -eq '0' -and (FakeCount) -eq $atStop) ("retro-state='{0}' fake={1}" -f (State), (FakeCount))

  # 6. Sign out (two presses) wipes the credential and the cache.
  if (Open-Settings 'signout' 'settings-retro-signout') {
    [void](Invoke-Id 'settings-retro-signout' 5)
    Check 'signout_armed' (WaitFor { (Field 'armed') -eq 'yes' -and (UiaName 'settings-retro-signout') -eq 'Confirm sign out of RetroAchievements' } 10) ("retro-state='{0}' name='{1}'" -f (State), (UiaName 'settings-retro-signout'))
    Check 'signout_still_signed_in' ((Field 'signed_in') -eq 'yes' -and (CredentialSaved)) 'the first press only arms'
    [void](Invoke-Id 'settings-retro-signout' 5)
    Check 'signout_done' (WaitFor { (Field 'signed_in') -eq 'no' -and (Field 'last') -eq 'signed_out' } 15) ("retro-state='{0}'" -f (State))
    Check 'signout_no_credential' (-not (CredentialSaved)) 'credential deleted'
    Check 'signout_no_cache' (-not (Test-Path $cacheDir)) $cacheDir
    Check 'signout_trace' (TraceHas 'retro_signout ok=true') 'retro_signout ok=true'
    Check 'signout_signin_back' ($null -ne (Wait-Uia 'settings-retro-signin' 5)) 'settings-retro-signin shown again'
    Shot 'signed_out_again'
    Close-Settings 'signout'
  }
  Check 'run2_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run2'
  Stop-HomeDeck

  # 7. Restart signed out: Trophies asks nothing.
  $atSignOut = FakeCount
  Start-HomeDeck
  Check 'final_signed_out' (WaitFor { (Field 'signed_in') -eq 'no' } 30) ("retro-state='{0}'" -f (State))
  Trophies 'final'
  Start-Sleep -Milliseconds 2000
  Check 'final_zero_requests' ((Field 'requests') -eq '0' -and (FakeCount) -eq $atSignOut) ("retro-state='{0}' fake={1}" -f (State), (FakeCount))
  $remote = RemoteConnections
  Check 'final_no_remote_tcp' ($remote.Count -eq 0) ("connections={0}" -f (($remote | ForEach-Object { "$($_.RemoteAddress):$($_.RemotePort)/$($_.State)" }) -join ','))
  Check 'final_no_cache' (-not (Test-Path $cacheDir)) $cacheDir
  Check 'run3_no_launch' ((Launches) -eq 0) ("launches={0}" -f (Launches))
  NoDispatch 'run3'
  Stop-HomeDeck
  NoSecretsOnDisk 'final'
  # Ally #129 RA3: at every RetroAchievements peer action the Flutter view
  # held keyboard focus (HomeDeck traces the holder when it does not).
  $holders = @(Get-Content $trace -ErrorAction SilentlyContinue | Select-String -SimpleMatch 'retro_peer_focus')
  Check 'peer_actions_view_focused' ($holders.Count -eq 0) ("retro_peer_focus lines: {0}" -f (($holders | ForEach-Object { $_.Line }) -join ' | '))
  # Diagnostics: HomeDeck's own RetroAchievements / focus trace lines (kinds
  # and booleans only; no user name or key ever reaches the trace).
  try {
    @(Get-Content $trace -ErrorAction SilentlyContinue | Select-String -Pattern 'retro_|focus' -SimpleMatch:$false) |
      ForEach-Object { Log ("  trace: {0}" -f $_.Line) }
  } catch { Log "  trace dump failed: $_" }

  Check 'no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  Stop-HomeDeck
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  Remove-Item Env:HOMEDECK_RA_BASE_URL -ErrorAction SilentlyContinue
  if ($fake) { Stop-Process -Id $fake.Id -Force -ErrorAction SilentlyContinue }
  & cmdkey.exe "/delete:$credTarget" 2>&1 | Out-Null
  if (Test-Path $fakeLog) { Copy-Item $fakeLog (Join-Path $shots 'fake-requests.log') -ErrorAction SilentlyContinue }
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Write-Host ("RETRO_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Write-Host 'RETRO_SMOKE PASS'
