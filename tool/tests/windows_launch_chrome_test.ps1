$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\windows_launch_chrome.ps1')
function Require($ok, $message) { if (-not $ok) { throw $message } }
function Scenario([bool]$initialFullscreen, [bool]$setupWorks, [bool]$keyWorks, [bool]$lateTransition = $false, [bool]$focusWorks = $true) {
  $s = @{
    Native = $initialFullscreen; Saved = $initialFullscreen; Foreground = $false
    Directed = 0; Global = 0; Phases = @(); Diagnoses = @(); Deadlines = @()
  }
  $result = Test-LaunchFullscreenPrecondition -ReadState {
    [pscustomobject]@{ Native = $s.Native; Saved = $s.Saved; Foreground = $s.Foreground }
  } -ReadNative { $s.Native } -SetWindowed {
    $s.Directed++
    if ($setupWorks) { $s.Native = $false; $s.Saved = $false }
  } -Focus { $s.Foreground = $focusWorks } -SendGlobalF11 {
    Require (-not $s.Native -and -not $s.Saved -and $s.Foreground) 'Global F11 sent without verified windowed foreground'
    $s.Global++
    if ($keyWorks) { $s.Native = $true; $s.Saved = $true }
  } -Wait {
    param($condition, $seconds)
    $s.Deadlines += $seconds
    if ($lateTransition -and $s.Deadlines.Count -eq 2) {
      $s.Native = $true
      return $false
    }
    & $condition
  } -Record {
    param($phase, $state)
    $s.Phases += $phase
    if ($phase -eq 'initial') { Require ($state.Native -eq $initialFullscreen) 'Initial evidence lost' }
    if ($phase -eq 'before-input' -and $setupWorks -and $focusWorks) { Require (-not $state.Native -and -not $state.Saved -and $state.Foreground) 'Before-input evidence incorrect' }
  } -Diagnose { param($label) $s.Diagnoses += $label }
  return @{ Result = $result; State = $s }
}

foreach ($initial in @($false, $true)) {
  $case = Scenario $initial $true $true
  Require ($case.Result.SetupOk -and $case.Result.TransitionOk -and $case.Result.Sent) 'Valid initial state must pass'
  Require ($case.State.Directed -eq [int]$initial -and $case.State.Global -eq 1) 'Normalization replaced or repeated global F11'
  Require (($case.State.Deadlines -join ',') -eq '5,5') 'Setup or original transition deadline changed'
  Require (($case.State.Phases -join ',') -eq 'initial,before-input,after-success') 'Success evidence ordering changed'
  Require ($case.State.Diagnoses.Count -eq 0) 'Success reported failure'
}
$case = Scenario $true $false $true
Require (-not $case.Result.SetupOk -and -not $case.Result.TransitionOk -and -not $case.Result.Sent) 'Failed fixture setup was masked'
Require ($case.State.Global -eq 0 -and $case.State.Directed -eq 1) 'Failed setup sent global input'
Require (($case.State.Phases -join ',') -eq 'initial,before-input,setup-failed') 'Setup failure evidence missing'
Require ($case.State.Diagnoses -contains 'launch_enter_windowed_foreground_setup') 'Setup failure diagnostic missing'
$case = Scenario $false $true $true $false $false
Require (-not $case.Result.SetupOk -and $case.State.Global -eq 0) 'Missing foreground was accepted'
$case = Scenario $false $true $false
Require ($case.Result.SetupOk -and -not $case.Result.TransitionOk -and $case.Result.Sent) 'Missed global transition was masked'
Require ($case.State.Global -eq 1 -and $case.State.Directed -eq 0) 'Missed transition was retried or replaced'
Require (($case.State.Deadlines -join ',') -eq '5,5') 'Missed transition deadline changed'
Require (($case.State.Phases -join ',') -eq 'initial,before-input,after-failure') 'Missed transition evidence missing'
Require ($case.State.Diagnoses -contains 'launch_enter_fullscreen_first') 'Missed transition diagnostic missing'
$case = Scenario $false $true $false $true
Require (-not $case.Result.TransitionOk -and $case.State.Native) 'Later diagnostic state masked the failed deadline'
Require ($case.State.Global -eq 1 -and $case.State.Phases -contains 'after-failure') 'Late observation retried or hid failure'
Write-Host 'LAUNCH_CHROME_TEST PASS (6 scenarios)'
