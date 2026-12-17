# Cross-platform regression checks for the actual smoke polling function.
# Extract only that function so these checks need neither UIA nor HomeDeck.
$ErrorActionPreference = 'Stop'
$tokens = $null; $errors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
  (Join-Path $PSScriptRoot 'windows_empty_rescan_stress.ps1'), [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw ($errors -join "`n") }
$fn = $ast.Find({ param($node)
  $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Invoke-EmptyRescan'
}, $true)
if (-not $fn) { throw 'Invoke-EmptyRescan was not found' }
# Adapt only the clock construction in this test's extracted copy. The
# production body, 50ms cadence and 12s/90s acceptance windows stay intact.
$clockStart = '[Diagnostics.Stopwatch]::StartNew()'
if (-not $fn.Extent.Text.Contains($clockStart)) { throw 'Stress clock construction changed' }
Invoke-Expression ($fn.Extent.Text.Replace($clockStart, '(New-TestClock)'))
$ast = [System.Management.Automation.Language.Parser]::ParseFile(
  (Join-Path $PSScriptRoot 'windows_recents_smoke.ps1'), [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw ($errors -join "`n") }
$fn = $ast.Find({ param($node)
  $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Wait-EmptyRescanObservation'
}, $true)
if (-not $fn) { throw 'Wait-EmptyRescanObservation was not found' }
$clockParameter = '[Diagnostics.Stopwatch]$clock'
if (-not $fn.Extent.Text.Contains($clockParameter)) { throw 'Recents clock parameter changed' }
Invoke-Expression ($fn.Extent.Text.Replace($clockParameter, '$clock'))

# Scheduling/JIT pauses must not consume a fixture deadline before its
# third busy poll. Advance logical time only when the real body sleeps;
# neither a longer timeout nor a stubbed polling algorithm hides a failure.
function New-TestClock() {
  $script:testClock = [pscustomobject]@{ Elapsed = [TimeSpan]::Zero; ElapsedMilliseconds = [long]0 }
  return $script:testClock
}
function Start-Sleep([int]$Milliseconds) {
  if ($Milliseconds -ne 50) { throw "Unexpected polling cadence: $Milliseconds" }
  $script:testClock.ElapsedMilliseconds += $Milliseconds
  $script:testClock.Elapsed = [TimeSpan]::FromMilliseconds($script:testClock.ElapsedMilliseconds)
}

function Log($m) {}
function Check($name, [bool]$ok, $detail) { $script:checks[$name] = $ok }
function Dump-Diag($label) {}
function Invoke-El($peer) { $script:invoked = $true; return $true }
function CrumbLines() {
  if ($script:invoked) {
    'kick_session_begin seq=1'
    'kick_empty_rescan_invoke_method_request seq=1 attempt=1 ms=0'
    'dart_empty_rescan'
    'dart_epic_fixture_sync added=2'
    'dart_empty_rescan_acked seq=1 via=channel attempts=1 ms=0'
  }
}
function WaitFor($condition, $timeout) { return (& $condition) }
function Find-Uia($id) {
  if ($id -ne 'library-rescanning') { throw "Unexpected lookup: $id" }
  $script:busyPolls++
  if ($script:busyAfter -ge 0 -and $script:busyPolls -ge $script:busyAfter) { return 'busy peer' }
  return $null
}
function AppCount() {
  if ($script:appReadIndex -lt $script:appReads.Count) {
    $count = $script:appReads[$script:appReadIndex]
    $script:appReadIndex++
    return $count
  }
  return $script:apps
}
function Assert($ok, $message) { if (-not $ok) { throw $message } }
function Reset-Scenario([int]$appCount, [int]$busyAfterPoll) {
  $script:checks = @{}; $script:invoked = $false
  $script:busyPolls = 0; $script:busyAfter = $busyAfterPoll; $script:apps = $appCount
  $script:appReads = @(); $script:appReadIndex = 0
}

# Use the production deadline. Virtual sleep makes negative cases quick
# without truncating the independent 12s busy observation window.
$PopulateTimeoutSec = 90
Reset-Scenario 2 3
$result = Invoke-EmptyRescan 'late_busy' 'rescan peer' $false
Assert ($result.ok -and $checks['stress_late_busy_saw_busy']) 'Must observe busy even when populate precedes the first successful UIA lookup'
Assert ($busyPolls -ge 3) 'Must continue busy polling after library.json is populated'
Assert ($result.ms -lt 100) 'Populate time must measure first population, excluding later busy polling'
Assert ($testClock.ElapsedMilliseconds -eq 100) 'Late busy must be observed on the third 50ms poll'

Reset-Scenario 2 -1
$result = Invoke-EmptyRescan 'missing_busy' 'rescan peer' $false
Assert ($result.ok -and -not $checks['stress_missing_busy_saw_busy']) ("Missing busy must still fail its gate even when population succeeds: result={0} checks={1}" -f ($result | ConvertTo-Json -Compress), ($checks | ConvertTo-Json -Compress))

Reset-Scenario 0 1
$result = Invoke-EmptyRescan 'missing_populate' 'rescan peer' $false
Assert (-not $result.ok) 'Busy without population must still fail the populate gate'

Reset-Scenario 2 -1
$result = Invoke-EmptyRescan 'silent' 'rescan peer' $true
Assert ($result.ok -and $busyPolls -eq 0 -and $checks['stress_silent_kick_without_uia']) 'Silent iterations must populate without any post-Invoke UIA lookup'

Reset-Scenario 2 -1
$result = Invoke-EmptyRescan 'second' 'rescan peer' $false 2
Assert ($result.ok -and -not $checks.ContainsKey('stress_second_saw_busy')) 'Same-process second Invoke must retain its existing populate and info-only busy contract'

Reset-Scenario 0 3
$script:appReads = @(2, 0, 0)
$result = Invoke-EmptyRescan 'transient_read' 'rescan peer' $false
Assert ($result.ok -and $checks['stress_transient_read_saw_busy']) 'A later incomplete file read must not erase a valid stress population observation'

Reset-Scenario 0 3
$script:appReads = @(2, 0, 0)
$seen = Wait-EmptyRescanObservation (New-TestClock)
Assert ($seen.apps -eq 2 -and $seen.sawBusy) 'Recents must retain first valid count while independently observing busy'
Assert ($seen.ms -eq 0 -and $seen.busyMs -eq 100) 'Recents population time must exclude the later busy observation'
Assert ((AppCount) -eq 0 -and $seen.apps -eq 2) 'A concurrent overwrite after the observation must not change its retained count'

Reset-Scenario 0 1
$seen = Wait-EmptyRescanObservation (New-TestClock)
Assert ($seen.apps -eq 0) 'Recents must fail population when no complete file with apps was observed'
Assert ($seen.sawBusy -and $seen.ms -eq 90000) 'Busy alone must not terminate the 90s population window'

Reset-Scenario 2 -1
$seen = Wait-EmptyRescanObservation (New-TestClock)
Assert ($seen.apps -eq 2 -and -not $seen.sawBusy -and $seen.busyMs -eq -1) 'Recents must not invent a busy observation when population succeeds'
Assert ($seen.ms -eq 0 -and $testClock.ElapsedMilliseconds -eq 12000) 'Missing busy must poll the full independent 12s window without changing population time'
Write-Host 'EMPTY_RESCAN_POLL_TEST PASS (9 scenarios)'
