$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\windows_layout_timing.ps1')
function Require($condition, $message) { if (!$condition) { throw $message } }

# Causal regression: selection is ready immediately, but a slow observer
# still FAILS the unchanged end-to-end gate. Native readiness is not RawMs.
$state = @{ Ready=$false }
$send = { $state.Ready=$true }.GetNewClosure()
$read = { [Threading.Thread]::Sleep(150); [string]$state.Ready }.GetNewClosure()
$match = { param($value) $value -eq 'True' }
$slowRead = Measure-LayoutNavigation -Send $send -Read $read -IsExpected $match
Require ($slowRead.Matched -and !$slowRead.Under100Ms) 'Slow observer was hidden by native readiness'
Require ($slowRead.RawMs -ge 125 -and $slowRead.QueryMs -ge 125) 'Query cost was omitted'
Require ($slowRead.RawMs -ge $slowRead.SendMs + $slowRead.QueryMs) 'Raw interval lost a stage'

# Submission overhead must also remain in the same gate, before the first query.
$slowSend = Measure-LayoutNavigation -Send { [Threading.Thread]::Sleep(150) } -Read { 'ready' } -IsExpected { param($v) $v -eq 'ready' }
Require ($slowSend.Matched -and !$slowSend.Under100Ms -and $slowSend.SendMs -ge 125) 'Send overhead was excluded'

# All polls count, not just the final successful UIA query.
$reads = @{ Count=0 }
$read = { [Threading.Thread]::Sleep(120); $reads.Count++; if($reads.Count -eq 2){'ready'}else{'old'} }.GetNewClosure()
$multiple = Measure-LayoutNavigation -Send {} -Read $read -IsExpected { param($v) $v -eq 'ready' }
Require ($multiple.Polls -eq 2 -and $multiple.QueryMs -ge 210 -and !$multiple.Under100Ms) 'Earlier query overhead was dropped'
# Assign the JSON array directly: Windows PowerShell 5.1 retains it as one
# pipeline value, while newer PowerShell versions enumerate its elements.
$queries = $multiple.QueryTicksJson | ConvertFrom-Json
Require ($queries.Count -eq 2) 'Per-query monotonic timestamps missing'
foreach ($query in $queries) {
  Require ($query.StartTick -ge $multiple.StartTick -and $query.EndTick -le $multiple.EndTick -and $query.EndTick -gt $query.StartTick) 'Query timestamps escaped raw interval'
}


# A screenshot/probe is a separate observation, never mislabeled as the
# time at which pixels first became visible or subtracted from RawMs.
$visual = Measure-LayoutNavigation -Send {} -Read { 'ready' } -IsExpected { param($v) $v -eq 'ready' } -VisualProbe { [Threading.Thread]::Sleep(150); 'captured-after-state' }
Require ($visual.VisualProbeMs -ge 125 -and $visual.VisualProbeResult -eq 'captured-after-state') 'Visual probe timing missing'
Require ($visual.EndTick -gt $visual.StartTick -and $visual.Polls -eq 1) 'Raw interval metadata invalid'
Write-Output 'LAYOUT_TIMING_CONTRACT PASS (slow query, slow send, repeated polls, separate visual probe)'
