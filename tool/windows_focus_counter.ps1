# Pure counter oracle shared by the real-input fixture and its negative controls.
function Test-FocusCounterDelta([int[]]$Before, [int[]]$After, [int]$Expected = 0) {
  if ($Before.Count -ne 14 -or $After.Count -ne 14) { return $false }
  for ($i = 0; $i -lt 14; $i++) {
    $wanted = if ($Expected -eq ($i + 1)) { 1 } else { 0 }
    if (($After[$i] - $Before[$i]) -ne $wanted) { return $false }
  }
  return $true
}
