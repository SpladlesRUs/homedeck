# CI smoke: M98 Settings "Automatic artwork" (opt-in) with the official
# SteamGridDB API v2 and the user's own key, against the local fake
# (tool/autoart_fake_server.ps1 on 127.0.0.1). No request ever goes to the
# internet: HOMEDECK_AUTOART_BASE_URL points HomeDeck at the fake, every
# process is checked for TCP connections to anything but loopback, and the
# key is a synthetic test value written to the #97 Credential Manager target
# (HortonPress/HomeDeck/SteamGridDB) by this script and deleted at the end.
# The script refuses to run if that target already holds a credential.
# HOMEDECK_STORES_FIXTURE_ONLY=1; a Steam fixture (appids 900101 "Auto
# Alpha", which the fake has art for, and 900102 "Auto Bravo", which it
# lacks) and a ROM folder ("Tetris (World).gb": no exact id, so no request).
# Populate by Invoking `library-empty-rescan`. Nothing is ever launched.
#   1. Off (fresh profile, no key): `autoart-state` `enabled=no …
#      requests=0`, no autoArtwork key, 0 fake requests, no art-auto folder,
#      no non-loopback TCP. A user cover is placed for Auto Alpha
#      (art/games/<sha256(id)>/cover.png, as Manage Media writes it).
#   2. Settings -> Invoke `settings-autoart-toggle` (Off -> On) with no key:
#      saved, trace `autoart_set on`, `last=no_key`, still 0 requests.
#   3. The synthetic key is stored; Invoke `settings-autoart-run`: queued=5
#      fetched=2 skipped_manual=1 requests=7 last=done (Alpha's hero and
#      logo: 2 API + 2 CDN; Bravo: 3 API 404s; Alpha's cover is the user's:
#      kept byte-for-byte and never requested; the ROM is never requested).
#      The fake saw the key on every API request and on no CDN request.
#   4. Invoke `settings-autoart-run` again: Bravo's 3 misses are asked again
#      (requests=10, fetched=0). {ESC} closes Settings.
#   5. Restart with the fake stopped (offline): requests=0 queued=0, the
#      cached files are still there and art_index.json records auto slots.
#   6. A wrong key (another synthetic value) with one cached file removed:
#      one API request, 401, `last=key_rejected`, nothing else.
#   7. Settings -> toggle Off: key absent, `enabled=no`; restart with the
#      fake running: 0 requests, no non-loopback TCP. The credential is
#      deleted.
# Every process: 0 native launch_dispatch, 0 hung WM_NULL probes.
param(
  [string]$Exe = (Join-Path $PWD 'build\windows\x64\runner\Release\homedeck.exe'),
  [int]$PopulateTimeoutSec = 90
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'native_trace_acceptance.ps1')
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class HdAutoArt {
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr h);
  [DllImport("user32.dll")] public static extern IntPtr SendMessageTimeout(IntPtr h, uint m, IntPtr w, IntPtr l, uint f, uint t, out IntPtr r);
}
"@
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Windows.Forms, System.Drawing
# The #97 Credential Manager target, written with a UTF-8 blob exactly as
# HomeDeck's WindowsCoverCredentials does (cmdkey would store UTF-16).
Add-Type @"
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class HdSgdbCred {
  [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
  struct CREDENTIAL {
    public int Flags; public int Type; public string TargetName; public string Comment;
    public long LastWritten; public int CredentialBlobSize; public IntPtr CredentialBlob;
    public int Persist; public int AttributeCount; public IntPtr Attributes;
    public string TargetAlias; public string UserName;
  }
  [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
  static extern bool CredWriteW(ref CREDENTIAL c, int flags);
  [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
  static extern bool CredReadW(string target, int type, int flags, out IntPtr c);
  [DllImport("advapi32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
  static extern bool CredDeleteW(string target, int type, int flags);
  [DllImport("advapi32.dll")] static extern void CredFree(IntPtr c);
  public const string Target = "HortonPress/HomeDeck/SteamGridDB";
  public static bool Exists() {
    IntPtr c; if (!CredReadW(Target, 1, 0, out c)) return false; CredFree(c); return true;
  }
  public static bool Write(string value) {
    byte[] b = Encoding.UTF8.GetBytes(value);
    IntPtr blob = Marshal.AllocHGlobal(b.Length);
    try {
      Marshal.Copy(b, 0, blob, b.Length);
      CREDENTIAL c = new CREDENTIAL();
      c.Type = 1; c.TargetName = Target; c.CredentialBlobSize = b.Length;
      c.CredentialBlob = blob; c.Persist = 2; c.UserName = "HomeDeck";
      return CredWriteW(ref c, 0);
    } finally { Marshal.FreeHGlobal(blob); }
  }
  public static bool Delete() { return CredDeleteW(Target, 1, 0); }
}
"@
# Synthetic test values only; never live credentials.
$script:fakeKey = '0123456789abcdef0123456789abcdef'
$script:wrongKey = 'fedcba9876543210fedcba9876543210'
$script:wroteCred = $false

$Exe = (Resolve-Path $Exe).Path
$profileDir = Join-Path $env:APPDATA 'Horton Press\HomeDeck'
$lib = Join-Path $profileDir 'library.json'
$autoDir = Join-Path $profileDir 'art-auto'
$artIndex = Join-Path $profileDir 'art_index.json'
$shots = Join-Path $PWD 'smoke-autoart'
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
function Saved([string]$key) {
  $j = LibJson
  if ($null -eq $j) { return '<no file>' }
  $prop = $j.PSObject.Properties[$key]
  if ($null -eq $prop) { return '<absent>' }
  return [string]$prop.Value
}

$shell = New-Object -ComObject WScript.Shell
$proc = $null
$hwnd = [IntPtr]::Zero

function Probe() {
  if ($hwnd -eq [IntPtr]::Zero) { return }
  $r = [IntPtr]::Zero
  $script:probes++
  if ([HdAutoArt]::SendMessageTimeout($hwnd, 0, [IntPtr]::Zero, [IntPtr]::Zero, 2, 2000, [ref]$r) -eq [IntPtr]::Zero) {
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
    [void][HdAutoArt]::SetForegroundWindow($hwnd)
    [void]$shell.AppActivate($proc.Id)
    Start-Sleep -Milliseconds 300
    if ([HdAutoArt]::GetForegroundWindow() -eq $hwnd) { return }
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
    $bmp.Save((Join-Path $shots "autoart_$label.png"))
    $bmp.Dispose()
  } catch { Log "  screenshot failed: $_" }
}
function Key([string]$keys) {
  $shell.SendKeys($keys)
  Start-Sleep -Milliseconds 400
  Probe
}
function State() { return UiaName 'autoart-state' }
# One `key=value` field of `autoart-state`.
function Field([string]$name) {
  foreach ($part in ((State) -split ' ')) {
    $kv = $part -split '=', 2
    if ($kv.Count -eq 2 -and $kv[0] -eq $name) { return $kv[1] }
  }
  return ''
}
# TCP connections HomeDeck holds to anything but loopback.
function RemoteConnections() {
  if (-not $proc) { return @() }
  try {
    return @(Get-NetTCPConnection -OwningProcess $proc.Id -ErrorAction SilentlyContinue |
      Where-Object { $_.RemoteAddress -and $_.RemoteAddress -notin @('127.0.0.1', '::1', '0.0.0.0', '::') -and $_.State -ne 'Listen' })
  } catch { return @() }
}
function NoRemote([string]$tag) {
  $remote = RemoteConnections
  Check "${tag}_no_remote_tcp" ($remote.Count -eq 0) ("connections={0}" -f (($remote | ForEach-Object { "$($_.RemoteAddress):$($_.RemotePort)/$($_.State)" }) -join ','))
}

$fixRoot = Join-Path $env:TEMP 'homedeck-autoart'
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
  HOMEDECK_SKIP_FIRST_RUN  = '1'
  HOMEDECK_AUTOART_BASE_URL = ''
}
$fakeLog = Join-Path $fixRoot 'fake.log'
$script:fake = $null
function FakeLines() {
  if (-not (Test-Path $fakeLog)) { return @() }
  return @(Get-Content $fakeLog)
}
function FakeCount() { return @(FakeLines).Count }
function Start-Fake() {
  $probe = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, 0)
  $probe.Start(); $port = $probe.LocalEndpoint.Port; $probe.Stop()
  Remove-Item -Force "$fakeLog.ready" -ErrorAction SilentlyContinue
  # Start-Process joins -ArgumentList with plain spaces: quote every value
  # that may contain one (the ROM name, and paths under TEMP).
  $fakeErr = Join-Path $fixRoot ("fake-{0}.err" -f $port)
  $script:fake = Start-Process powershell -PassThru -NoNewWindow -RedirectStandardError $fakeErr -ArgumentList @(
    '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"{0}"' -f (Join-Path $PSScriptRoot 'autoart_fake_server.ps1')),
    '-Port', $port, '-Log', ('"{0}"' -f $fakeLog), '-HaveAppIds', '900101', '-Key', $script:fakeKey)
  $roots.HOMEDECK_AUTOART_BASE_URL = "http://127.0.0.1:$port"
  $ready = WaitFor { Test-Path "$fakeLog.ready" } 30
  $err = if (Test-Path $fakeErr) { (Get-Content $fakeErr -Raw) } else { '' }
  Check 'fake_ready' $ready ("{0} stderr='{1}'" -f $roots.HOMEDECK_AUTOART_BASE_URL, $err)
}
function Stop-Fake() {
  if ($script:fake) {
    Stop-Process -Id $script:fake.Id -Force -ErrorAction SilentlyContinue
    $script:fake = $null
    Start-Sleep -Milliseconds 300
  }
}
$trace = Join-Path $env:TEMP 'homedeck-m63-scan-trace.txt'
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
function Open-Settings([string]$tag) {
  $ok = (Invoke-Id 'settings-open' 15) -and ($null -ne (Wait-Uia 'settings-autoart-toggle' 10)) -and ($null -ne (Wait-Uia 'settings-autoart-run' 10))
  Check "${tag}_settings_open" $ok ("toggle='{0}' run='{1}'" -f (UiaName 'settings-autoart-toggle'), (UiaName 'settings-autoart-run'))
  return $ok
}
function Close-Settings([string]$tag) {
  Focus-HomeDeck
  Key '{ESC}'
  $closed = WaitFor { $null -eq (Find-Uia 'settings-autoart-toggle') -and $null -ne (Find-Uia 'settings-open') } 10
  Check "${tag}_esc_closed" $closed ("settings-open={0} autoart-state='{1}'" -f ($null -ne (Find-Uia 'settings-open')), (State))
}
function Populate([string]$tag) {
  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Check "${tag}_populated" ((Invoke-Id 'library-empty-rescan' 15) -and (WaitFor { (AppCount) -ge 3 } $PopulateTimeoutSec)) ("apps={0}" -f (AppCount))
  [void](WaitFor { $null -eq (Find-Uia 'library-rescanning') } 30)
}
function Sha256Hex([byte[]]$bytes) {
  $sha = [Security.Cryptography.SHA256]::Create()
  try { return (($sha.ComputeHash($bytes) | ForEach-Object { $_.ToString('x2') }) -join '') } finally { $sha.Dispose() }
}
function Write-Manifest([string]$steamapps, [string]$appId, [string]$name) {
  [IO.File]::WriteAllText((Join-Path $steamapps "appmanifest_$appId.acf"),
    ("`"AppState`"`n{{`n`t`"appid`"`t`t`"{0}`"`n`t`"name`"`t`t`"{1}`"`n`t`"StateFlags`"`t`t`"4`"`n}}`n" -f $appId, $name))
}

try {
  if ([HdSgdbCred]::Exists()) {
    throw "A credential already exists at $([HdSgdbCred]::Target); refusing to touch it."
  }
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
  foreach ($k in $roots.Keys) {
    if ($k -like 'HOMEDECK_*_ROOT') { New-Item -ItemType Directory -Force -Path $roots[$k] | Out-Null }
  }
  $steamapps = Join-Path $roots.HOMEDECK_STEAM_ROOT 'steamapps'
  New-Item -ItemType Directory -Force -Path $steamapps | Out-Null
  Write-Manifest $steamapps '900101' 'Auto Alpha'
  Write-Manifest $steamapps '900102' 'Auto Bravo'
  [IO.File]::WriteAllBytes((Join-Path $roots.HOMEDECK_ROM_ROOT 'Tetris (World).gb'), [byte[]](1..64))
  Remove-Item -Recurse -Force $profileDir -ErrorAction SilentlyContinue
  Remove-Item -Force $trace -ErrorAction SilentlyContinue
  Start-Fake

  # 1. Off, no key.
  Start-HomeDeck
  Check 'off_state' (WaitFor { (Field 'enabled') -eq 'no' } 30) ("autoart-state='{0}'" -f (State))
  Populate 'off'
  Check 'off_rows_hidden' ($null -eq (Find-Uia 'settings-autoart-toggle') -and $null -eq (Find-Uia 'settings-autoart-run')) 'row peers hidden while Settings is closed'
  Start-Sleep -Seconds 5
  Check 'off_zero_requests' ((Field 'requests') -eq '0' -and (FakeCount) -eq 0) ("autoart-state='{0}' fake={1}" -f (State), (FakeCount))
  Check 'off_no_key' ((Saved 'autoArtwork') -eq '<absent>') ("autoArtwork={0}" -f (Saved 'autoArtwork'))
  Check 'off_no_cache_dir' (-not (Test-Path $autoDir)) $autoDir
  NoRemote 'off'
  if (Open-Settings 'off') {
    Check 'off_toggle_name' ((UiaName 'settings-autoart-toggle') -eq 'Automatic artwork: Off') ("name='{0}'" -f (UiaName 'settings-autoart-toggle'))
    Check 'off_run_name' ((UiaName 'settings-autoart-run') -eq 'Download missing artwork now: Off') ("name='{0}'" -f (UiaName 'settings-autoart-run'))
    [void](Invoke-Id 'settings-autoart-run' 5)
    Start-Sleep -Seconds 2
    Check 'off_run_ignored' ((Field 'requests') -eq '0' -and (FakeCount) -eq 0) ("autoart-state='{0}' fake={1}" -f (State), (FakeCount))
    Close-Settings 'off'
  }
  Shot 'off'
  $alpha = @((LibJson).apps | Where-Object { $_.displayName -eq 'Auto Alpha' })[0]
  Check 'alpha_found' ($null -ne $alpha) 'Auto Alpha in library.json'
  $userCover = $null
  $userHash = ''
  if ($alpha) {
    $dir = Join-Path $profileDir ("art\games\{0}" -f (Sha256Hex ([Text.Encoding]::UTF8.GetBytes([string]$alpha.id))))
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $userCover = Join-Path $dir 'cover.png'
    $bmp = New-Object Drawing.Bitmap 30, 45
    [Drawing.Graphics]::FromImage($bmp).Clear([Drawing.Color]::Orange)
    $bmp.Save($userCover, [Drawing.Imaging.ImageFormat]::Png)
    $bmp.Dispose()
    $userHash = (Get-FileHash $userCover -Algorithm SHA256).Hash
  }
  NoDispatch 'run1'

  if (Open-Settings 'on') {
    # 2. On, still no key: nothing is requested.
    Check 'on_invoked' (Invoke-Id 'settings-autoart-toggle' 5) 'InvokePattern'
    Check 'on_toggle_name' (WaitFor { (UiaName 'settings-autoart-toggle') -eq 'Automatic artwork: On' } 10) ("name='{0}'" -f (UiaName 'settings-autoart-toggle'))
    Check 'on_saved' (WaitFor { (Saved 'autoArtwork') -eq 'True' } 10) ("autoArtwork={0}" -f (Saved 'autoArtwork'))
    Check 'on_trace' (TraceHas 'autoart_set on') 'autoart_set on'
    Check 'on_no_key' (WaitFor { (Field 'last') -eq 'no_key' } 30) ("autoart-state='{0}'" -f (State))
    Check 'on_no_key_zero_requests' ((Field 'requests') -eq '0' -and (FakeCount) -eq 0) ("autoart-state='{0}' fake={1}" -f (State), (FakeCount))

    # 3. The user's key (synthetic) is saved; Download now.
    $script:wroteCred = [HdSgdbCred]::Write($script:fakeKey)
    Check 'key_written' $script:wroteCred ([HdSgdbCred]::Target)
    Check 'run_invoked' (Invoke-Id 'settings-autoart-run' 5) 'InvokePattern'
    Check 'run_done' (WaitFor { (Field 'last') -eq 'done' } 60) ("autoart-state='{0}'" -f (State))
    $expect = 'enabled=yes queued=5 fetched=2 skipped_uncertain=0 skipped_manual=1 requests=7 last=done'
    Check 'run_counts' ((State) -eq $expect) ("autoart-state='{0}' expected '{1}'" -f (State), $expect)
    $lines = FakeLines
    Check 'run_fake_hits' ($lines.Count -eq 7 -and @($lines | Where-Object { $_ -eq 'api 200' }).Count -eq 2 -and @($lines | Where-Object { $_ -eq 'cdn 200' }).Count -eq 2 -and @($lines | Where-Object { $_ -eq 'api 404' }).Count -eq 3) ("fake='{0}'" -f ($lines -join ';'))
    Check 'run_key_only_to_api' (@($lines | Where-Object { $_ -eq 'cdn_auth' -or $_ -eq 'api 401' -or $_ -like 'other*' }).Count -eq 0) ("fake='{0}'" -f ($lines -join ';'))
    $alphaDir = Join-Path $autoDir 'steamgriddb\steam\900101'
    Check 'run_cached' ((Test-Path (Join-Path $alphaDir 'hero.png')) -and (Test-Path (Join-Path $alphaDir 'logo.png')) -and -not (Test-Path (Join-Path $alphaDir 'cover.png'))) (@(Get-ChildItem $autoDir -Recurse -File -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName.Substring($autoDir.Length) }) -join ',')
    Check 'run_user_cover_kept' ($userCover -and (Test-Path $userCover) -and (Get-FileHash $userCover -Algorithm SHA256).Hash -eq $userHash) $userCover
    Check 'run_only_pixels_in_cache' (@(Get-ChildItem $autoDir -Recurse -File -ErrorAction SilentlyContinue | Where-Object { $_.Extension -notin @('.png', '.miss', '.source') }).Count -eq 0) 'only .png / .miss / .source files'
    $keyInFiles = @(Get-ChildItem $autoDir -Recurse -File -Include *.source, *.miss -ErrorAction SilentlyContinue | Where-Object { (Get-Content $_.FullName -Raw) -match $script:fakeKey }).Count
    Check 'run_key_not_in_cache' ($keyInFiles -eq 0) 'no cache file contains the key'
    Check 'run_key_not_in_trace' (-not (TraceHas $script:fakeKey)) 'the trace never contains the key'
    Check 'run_key_not_in_peer' (-not ((State) -match $script:fakeKey)) 'autoart-state never contains the key'
    NoRemote 'run'
    Shot 'run_settings'

    # 4. Download now again: Bravo's misses are asked again.
    Check 'retry_name_ready' (WaitFor { (UiaName 'settings-autoart-run') -eq 'Download missing artwork now: Ready' } 10) ("name='{0}'" -f (UiaName 'settings-autoart-run'))
    Check 'retry_invoked' (Invoke-Id 'settings-autoart-run' 5) 'InvokePattern'
    Check 'retry_done' (WaitFor { (Field 'requests') -eq '10' -and (Field 'last') -eq 'done' } 60) ("autoart-state='{0}'" -f (State))
    Check 'retry_fetched_none' ((Field 'fetched') -eq '0' -and (Field 'queued') -eq '3' -and (FakeCount) -eq 10) ("autoart-state='{0}' fake={1}" -f (State), (FakeCount))
    Check 'retry_trace' (TraceHas 'autoart_run_now') 'autoart_run_now'
    Close-Settings 'on'
  }
  Check 'run2_user_cover_kept' ($userCover -and (Get-FileHash $userCover -Algorithm SHA256).Hash -eq $userHash) 'unchanged'
  NoDispatch 'run2'
  Stop-HomeDeck

  # 5. Offline restart: the cache serves everything, zero requests.
  Stop-Fake
  Start-HomeDeck
  Check 'offline_enabled' (WaitFor { (Field 'enabled') -eq 'yes' } 30) ("autoart-state='{0}'" -f (State))
  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Check 'offline_pass_done' (WaitFor { (Field 'last') -eq 'done' } 60) ("autoart-state='{0}'" -f (State))
  Check 'offline_zero_requests' ((Field 'requests') -eq '0' -and (Field 'queued') -eq '0') ("autoart-state='{0}'" -f (State))
  Check 'offline_index_auto' (WaitFor { (Test-Path $artIndex) -and (Get-Content $artIndex -Raw) -match '"auto"' } 30) 'art_index.json records automatic slots'
  Check 'offline_user_cover_kept' ($userCover -and (Get-FileHash $userCover -Algorithm SHA256).Hash -eq $userHash) 'unchanged'
  NoRemote 'offline'
  Focus-HomeDeck
  Start-Sleep -Milliseconds 1000
  Shot 'offline_library'
  NoDispatch 'run3'
  Stop-HomeDeck

  # 6. A wrong key: one 401, then the pass stops.
  Remove-Item -Force (Join-Path $autoDir 'steamgriddb\steam\900101\hero.png') -ErrorAction SilentlyContinue
  [void][HdSgdbCred]::Write($script:wrongKey)
  Start-Fake
  $before = FakeCount
  Start-HomeDeck
  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Check 'wrong_key_rejected' (WaitFor { (Field 'last') -eq 'key_rejected' } 60) ("autoart-state='{0}'" -f (State))
  Check 'wrong_key_one_request' ((Field 'requests') -eq '1' -and ((FakeCount) - $before) -eq 1 -and @(FakeLines)[-1] -eq 'api 401') ("autoart-state='{0}' fake+={1}" -f (State), ((FakeCount) - $before))
  NoRemote 'wrong_key'

  # 7. Off again; restart with the fake running: nothing.
  if (Open-Settings 'set_off') {
    Check 'set_off_invoked' (Invoke-Id 'settings-autoart-toggle' 5) 'InvokePattern'
    Check 'set_off_saved' (WaitFor { (Saved 'autoArtwork') -eq '<absent>' } 10) ("autoArtwork={0}" -f (Saved 'autoArtwork'))
    Check 'set_off_state' (WaitFor { (Field 'enabled') -eq 'no' } 10) ("autoart-state='{0}'" -f (State))
    Check 'set_off_trace' (TraceHas 'autoart_set off') 'autoart_set off'
    Close-Settings 'set_off'
  }
  NoDispatch 'run4'
  Stop-HomeDeck
  $before = FakeCount
  Start-HomeDeck
  Check 'final_off' (WaitFor { (Field 'enabled') -eq 'no' } 30) ("autoart-state='{0}'" -f (State))
  [void](Wait-Uia 'library-open' 30)
  [void](Invoke-Id 'library-open')
  Start-Sleep -Seconds 5
  Check 'final_zero_requests' ((Field 'requests') -eq '0' -and (FakeCount) -eq $before) ("autoart-state='{0}' fake={1} before={2}" -f (State), (FakeCount), $before)
  NoRemote 'final'
  NoDispatch 'run5'

  Check 'no_hung_probes' ($script:hung -eq 0) ("hung={0} of {1} probes" -f $script:hung, $script:probes)
} finally {
  Stop-HomeDeck
  Stop-Fake
  if ($script:wroteCred) { [void][HdSgdbCred]::Delete() }
  foreach ($k in $roots.Keys) { Remove-Item -Path "Env:$k" -ErrorAction SilentlyContinue }
  if (Test-Path $fakeLog) { Copy-Item $fakeLog (Join-Path $shots 'fake.log') -ErrorAction SilentlyContinue }
  Remove-Item -Recurse -Force $fixRoot -ErrorAction SilentlyContinue
}

if ($failures.Count -gt 0) {
  Write-Host ("AUTOART_SMOKE FAIL: {0}" -f ($failures -join ', '))
  exit 1
}
if ($script:HdNativeTraceFailed) { exit 1 }
Write-Host 'AUTOART_SMOKE PASS'
