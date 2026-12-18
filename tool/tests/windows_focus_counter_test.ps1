$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../windows_focus_counter.ps1')
function Require($ok, $message) { if (-not $ok) { throw $message } }
$zero = [int[]](1..14 | ForEach-Object { 0 })
$first = [int[]]$zero.Clone(); $first[0] = 1
$shared = [int[]]$zero.Clone(); $shared[3] = 1
$double = [int[]]$first.Clone(); $double[0] = 2
$extra = [int[]]$first.Clone(); $extra[3] = 1
Require (Test-FocusCounterDelta $zero $zero) 'No launch must pass'
Require (Test-FocusCounterDelta $zero $first 1) 'Single deliberate first launch must pass'
Require (Test-FocusCounterDelta $zero $shared 4) 'Fresh shared selection must pass'
Require (-not (Test-FocusCounterDelta $zero $shared 1)) 'Wrong target accepted'
Require (-not (Test-FocusCounterDelta $zero $double 1)) 'Double launch accepted'
Require (-not (Test-FocusCounterDelta $zero $extra 1)) 'Extra target accepted'
Require (-not (Test-FocusCounterDelta $zero $zero 1)) 'Missed launch accepted'
Require (-not (Test-FocusCounterDelta $zero $first)) 'Launch during reopen accepted'
Require (-not (Test-FocusCounterDelta $zero @(0) 1)) 'Missing counters accepted'
Write-Host 'FOCUS_COUNTER_TEST PASS (9 cases)'
