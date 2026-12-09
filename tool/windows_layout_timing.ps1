# Shared measurement only: never subtract SendKeys/UIA/observer costs from RawMs.
# Foreground validation belongs before the call; Send must contain only the
# original key submission. Read must retain the original UIA lookup strategy.
function Measure-LayoutNavigation {
  param(
    [Parameter(Mandatory=$true)][scriptblock]$Send,
    [Parameter(Mandatory=$true)][scriptblock]$Read,
    [Parameter(Mandatory=$true)][scriptblock]$IsExpected,
    [int]$TimeoutMs = 1500,
    [int]$PollDelayMs = 1,
    [Diagnostics.Process]$ProductProcess,
    [scriptblock]$VisualProbe
  )
  $observer = [Diagnostics.Process]::GetCurrentProcess()
  $observerBefore = $observer.TotalProcessorTime.TotalMilliseconds
  $productBefore = $null
  if ($ProductProcess) {
    try { $ProductProcess.Refresh(); $productBefore = $ProductProcess.TotalProcessorTime.TotalMilliseconds } catch {}
  }
  $queryTicks = New-Object System.Collections.Generic.List[object]
  $startTick = [Diagnostics.Stopwatch]::GetTimestamp()
  $clock = [Diagnostics.Stopwatch]::StartNew()
  $null = & $Send
  $sendMs = $clock.Elapsed.TotalMilliseconds
  $queryMs = 0.0
  $maxQueryMs = 0.0
  $polls = 0
  $matched = $false
  $state = ''
  do {
    $queryStart = $clock.Elapsed.TotalMilliseconds
    $queryStartTick = [Diagnostics.Stopwatch]::GetTimestamp()
    $state = & $Read
    $queryEndTick = [Diagnostics.Stopwatch]::GetTimestamp()
    $duration = $clock.Elapsed.TotalMilliseconds - $queryStart
    $queryMs += $duration
    $maxQueryMs = [Math]::Max($maxQueryMs, $duration)
    $queryTicks.Add([pscustomobject]@{ StartTick=$queryStartTick; EndTick=$queryEndTick })
    $polls++
    if (& $IsExpected $state) { $matched = $true; break }
    if ($PollDelayMs -gt 0) { Start-Sleep -Milliseconds $PollDelayMs }
  } while ($clock.Elapsed.TotalMilliseconds -lt $TimeoutMs)
  $clock.Stop()
  $endTick = [Diagnostics.Stopwatch]::GetTimestamp()
  $rawMs = 1000.0 * ($endTick - $startTick) / [Diagnostics.Stopwatch]::Frequency

  # CPU snapshots and optional visual capture happen AFTER the acceptance
  # interval. Their own cost is never presented as input-to-visible latency.
  $observer.Refresh()
  $observerCpu = $observer.TotalProcessorTime.TotalMilliseconds - $observerBefore
  $productCpu = $null
  $productWorkingSet = $null
  if ($ProductProcess -and $null -ne $productBefore) {
    try {
      $ProductProcess.Refresh()
      $productCpu = $ProductProcess.TotalProcessorTime.TotalMilliseconds - $productBefore
      $productWorkingSet = $ProductProcess.WorkingSet64
    } catch {}
  }
  $visualMs = $null
  $visualResult = $null
  if ($VisualProbe) {
    $visualClock = [Diagnostics.Stopwatch]::StartNew()
    $visualResult = & $VisualProbe
    $visualClock.Stop()
    $visualMs = $visualClock.Elapsed.TotalMilliseconds
  }
  [pscustomobject]@{
    RawMs = $rawMs
    SendMs = $sendMs
    QueryMs = $queryMs
    QueryTicksJson = ConvertTo-Json -InputObject @($queryTicks.ToArray()) -Compress
    MaxQueryMs = $maxQueryMs
    OtherMs = $rawMs - $sendMs - $queryMs
    Polls = $polls
    Matched = $matched
    Under100Ms = $matched -and $rawMs -lt 100
    State = $state
    StartTick = $startTick
    EndTick = $endTick
    TickFrequency = [Diagnostics.Stopwatch]::Frequency
    ObserverCpuMs = $observerCpu
    ProductCpuMs = $productCpu
    ProductWorkingSetBytes = $productWorkingSet
    VisualProbeMs = $visualMs
    VisualProbeResult = $visualResult
    # Aggregate process CPU includes the small snapshot overhead; it is a
    # workload clue, not a partition of the raw elapsed-time components.
    CpuIncludesSnapshotOverhead = $true
  }
}
