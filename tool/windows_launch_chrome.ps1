# Fixture setup for the launch smoke's global F11 gate. Callbacks keep the
# state machine testable without a Windows desktop; no product code is used.
function Test-LaunchFullscreenPrecondition {
  param(
    [scriptblock]$ReadState,
    [scriptblock]$ReadNative,
    [scriptblock]$SetWindowed,
    [scriptblock]$Focus,
    [scriptblock]$SendGlobalF11,
    [scriptblock]$Wait,
    [scriptblock]$Record,
    [scriptblock]$Diagnose
  )
  $initial = & $ReadState
  & $Record 'initial' $initial
  if ($initial.Native -eq $true) { & $SetWindowed }
  & $Focus
  $setup = & $Wait {
    $state = & $ReadState
    $state.Native -eq $false -and $state.Saved -eq $false -and $state.Foreground -eq $true
  } 5
  $before = & $ReadState
  & $Record 'before-input' $before
  $setup = $setup -and $before.Native -eq $false -and $before.Saved -eq $false -and $before.Foreground -eq $true
  if (-not $setup) {
    & $Record 'setup-failed' $before
    & $Diagnose 'launch_enter_windowed_foreground_setup'
    return [pscustomobject]@{ SetupOk = $false; TransitionOk = $false; Sent = $false }
  }
  # Exactly one global F11, followed by the original five-second native
  # popup assertion. Fixture normalization never substitutes for this key.
  & $SendGlobalF11
  $transition = & $Wait { (& $ReadNative) -eq $true } 5
  $after = & $ReadState
  & $Record $(if ($transition) { 'after-success' } else { 'after-failure' }) $after
  if (-not $transition) { & $Diagnose 'launch_enter_fullscreen_first' }
  return [pscustomobject]@{ SetupOk = $true; TransitionOk = [bool]$transition; Sent = $true }
}
