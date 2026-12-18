"""Extract actual Dispatches consumers; missing/late/lost data must fail closed."""
from pathlib import Path
import argparse
import json
import subprocess
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument('--unsafe', action='store_true', help='expected failing negative control')
args = parser.parse_args()
root = Path(__file__).resolve().parents[2]
consumers = []
for file in sorted((root / 'tool').glob('windows_*smoke.ps1')):
    text = file.read_text()
    if 'function Dispatches()' in text:
        start = text.index('function Dispatches()')
        end = text.index('\n}', start) + 2
        consumers.append({'name': file.name, 'body': text[start:end]})
    for name in ['Dispatches', 'TraceCount', 'TraceLines', 'Trace-New']:
        marker = 'function ' + name
        if marker in text:
            start = text.index(marker)
            opening = text.index('{', start)
            depth, end = 1, opening + 1
            while depth:
                depth += (text[end] == '{') - (text[end] == '}')
                end += 1
            assert 'Get-HdCompleteTrace' in text[start:end], (file.name, name)
assert any(c['name'] == 'windows_achievements_smoke.ps1' for c in consumers)
script = r'''
param([string]$Root,[string]$Dir,[switch]$Unsafe)
$ErrorActionPreference='Stop'
. (Join-Path $Root 'tool/native_trace_acceptance.ps1')
Set-Item Function:Invoke-HdCompleteTrace (Get-Item Function:Get-HdCompleteTrace).ScriptBlock
function Get-HdCompleteTrace([string]$Path,[IntPtr]$Window) {
  if ($Unsafe) { if (Test-Path $Path) { return @(Get-Content $Path) }; return @() }
  return Invoke-HdCompleteTrace -Path $Path -Window $Window -TimeoutMs 60
}
$trace=Join-Path $Dir 'synthetic.txt'; $hwnd=[IntPtr]1
$script:accepted=0L; $script:completed=0L; $script:failed=0L; $script:dropped=0L;$script:dispatches=0L
function Read-HdNativeTraceStatus([IntPtr]$Window) {
  if ($script:missing) {throw 'Native trace completeness: missing status peer'}
  $script:reads++
  if ($script:publish -eq $script:reads) { $script:publish=0; Complete 1 }
  return [pscustomobject]@{Wire="session=10-20 accepted=$script:accepted completed=$script:completed failed=$script:failed dropped=$script:dropped dispatches=$script:dispatches";
    Session='10-20';Accepted=$script:accepted;Completed=$script:completed;Failed=$script:failed;Dropped=$script:dropped;Dispatches=$script:dispatches}
}
$script:failures=[Collections.Generic.List[string]]::new();$script:passed=0
function Reject([string]$name) {
  $accepted=$true
  try {$null=Dispatches} catch {$accepted=$false}
  if ($accepted) {$script:failures.Add($name)} else {$script:passed++}
}
function Complete([int]$count) {
  $script:HdTraceSession=$null;$script:HdTraceMark=$null
  $script:accepted=$count;$script:completed=$count;$script:failed=0;$script:dropped=0
  $script:dispatches=$count
  $text=''
  for($i=1;$i -le $count;$i++) {
    $line='123 launch_dispatch path=SYNTHETIC_NO_PROCESS'
    $text+=$line+"`n123 native_trace_commit session=10-20 seq=$i hash=$([HdTraceHash]::Line($line))`n"
  }
  [IO.File]::WriteAllText($trace,$text)
}
foreach($consumer in (Get-Content (Join-Path $Dir 'consumers.json') -Raw | ConvertFrom-Json)) {
  Invoke-Expression $consumer.body
  Complete 0
  if((Dispatches) -ne 0) {throw 'valid zero control failed'};$script:passed++
  $script:accepted=1;Reject "$($consumer.name) pending false zero"
  Complete 1
  if((Dispatches) -ne 1) {throw 'post-drain count control failed'};$script:passed++
  $script:failed=1;Reject "$($consumer.name) failed write"
  Complete 1;$script:dropped=1;Reject "$($consumer.name) overflow"
  Complete 1;[IO.File]::WriteAllText($trace,'');Reject "$($consumer.name) lost commit"
  Complete 1;Remove-Item $trace;Reject "$($consumer.name) missing file"
  Complete 1;(Get-Content $trace -Raw).Replace('seq=1','seq=2') | Set-Content $trace;Reject "$($consumer.name) missing sequence"
  Complete 1;(Get-Content $trace -Raw).Replace('SYNTHETIC_NO_PROCESS','CORRUPTED') | Set-Content $trace;Reject "$($consumer.name) changed event"
  Complete 1;(Get-Content $trace -Raw).Replace('session=10-20','session=9-19') | Set-Content $trace;Reject "$($consumer.name) old session"
  Complete 0;$script:missing=$true;Reject "$($consumer.name) missing status";$script:missing=$false
  Complete 0;$script:dispatches=1;Reject "$($consumer.name) dispatch accepted before trace enqueue"
  Complete 0;$script:reads=0;$script:publish=2
  if((Dispatches) -ne 1) {throw 'concurrent publication yielded false zero'};$script:passed++
}
Complete 1
$mark=New-HdTraceMark -Lines @(Get-HdCompleteTrace -Path $trace -Window $hwnd)
Complete 2
$delta=@(Get-HdTraceSince -Lines @(Get-HdCompleteTrace -Path $trace -Window $hwnd) -Mark $mark)
if(@($delta | Select-String -SimpleMatch 'launch_dispatch ').Count -ne 1) {throw 'prefix control lost new dispatch'}
$script:passed++
Complete 0
$rejected=$false
try {$null=Get-HdTraceSince -Lines @(Get-HdCompleteTrace -Path $trace -Window $hwnd) -Mark $mark} catch {$rejected=$true}
if(-not $rejected) {throw 'truncated prefix silently skipped dispatch evidence'};$script:passed++
Complete 0
[IO.File]::WriteAllText($trace,"123 prior Dart evidence`n")
$null=Get-HdCompleteTrace -Path $trace -Window $hwnd
[IO.File]::WriteAllText($trace,'')
$rejected=$false
try {$null=Get-HdCompleteTrace -Path $trace -Window $hwnd} catch {$rejected=$true}
if(-not $rejected) {throw 'same-session history silently disappeared'};$script:passed++
Complete 0
[IO.File]::WriteAllText($trace,"123 previous process evidence`n")
$null=Get-HdCompleteTrace -Path $trace -Window $hwnd
$script:HdTraceSession='9-19'
[IO.File]::WriteAllText($trace,'')
$rejected=$false
try {$null=Get-HdCompleteTrace -Path $trace -Window $hwnd} catch {$rejected=$true}
if(-not $rejected) {throw 'cross-session history silently disappeared'};$script:passed++
Complete 0;$script:accepted=1
$script:failures.Clear()
Save-HdTraceBeforeStop -Path $trace -Window $hwnd
if(-not $script:HdNativeTraceFailed -or $script:failures.Count -ne 1) {throw 'stop lost pending evidence without recording failure'}
$script:passed++
$script:failures.Clear()
Complete 0
$rejected=$false
try {$null=Dispatches} catch {$rejected=$true}
if(-not $rejected) {throw 'relaunch erased previous trace failure'};$script:passed++
$script:HdNativeTraceFailed=$false
if($script:failures.Count) {throw "FAIL unsafe acceptance: $($script:failures -join ', ')"}
Write-Host "PASS $script:passed actual consumer acceptance controls; no process launched"
'''
with tempfile.TemporaryDirectory(prefix='hd_trace_acceptance_') as temp:
    path = Path(temp)
    (path / 'consumers.json').write_text(json.dumps(consumers))
    (path / 'test.ps1').write_text(script)
    command = ['pwsh', '-NoProfile', '-File', str(path / 'test.ps1'), str(root), str(path)]
    if args.unsafe:
        command.append('-Unsafe')
    subprocess.run(command, check=True, timeout=60)
