# Pure counter oracle shared by the real-input fixture and its negative controls.
function Test-FocusCounterDelta([int[]]$Before, [int[]]$After, [int]$Expected = 0) {
  if ($Before.Count -ne 14 -or $After.Count -ne 14) { return $false }
  for ($i = 0; $i -lt 14; $i++) {
    $wanted = if ($Expected -eq ($i + 1)) { 1 } else { 0 }
    if (($After[$i] - $Before[$i]) -ne $wanted) { return $false }
  }
  return $true
}

# PID discovery comes from this run's own counter output, not process names
# or a case-sensitive comparison with TEMP (which may use RUNNER~1 aliases).
function Get-FocusCounterPids([string[]]$Lines) {
  $seen = @{}
  foreach ($line in $Lines) {
    if ($line -notmatch '^started pid=([1-9][0-9]*)$') { throw "Unexpected counter output: $line" }
    $counterPid = 0
    if (-not [int]::TryParse($Matches[1], [ref]$counterPid)) { throw 'Invalid counter PID' }
    if (-not $seen.ContainsKey($counterPid)) { $seen[$counterPid] = $true; $counterPid }
  }
}

function Test-FocusCounterImage([string]$CanonicalRoot, [string]$CanonicalImage) {
  if (-not $CanonicalRoot -or -not $CanonicalImage) { return $false }
  $prefix = $CanonicalRoot.Replace('/', '\').TrimEnd('\') + '\'
  $image = $CanonicalImage.Replace('/', '\')
  return $image.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -and $image.EndsWith('\FocusCounter.exe', [StringComparison]::OrdinalIgnoreCase)
}
