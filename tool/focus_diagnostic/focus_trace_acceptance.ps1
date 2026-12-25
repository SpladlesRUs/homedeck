# Diagnostic acceptance is fail-closed. Never infer zero dispatches from an
# absent/late/failed native trace. UIA reads are metadata-only; no app-thread I/O.
function Read-HdNativeTraceStatus([IntPtr]$Window) {
  if (-not (OwnForeground)) { throw 'Focus diagnostic scope: foreground changed' }
  if ($Window -eq [IntPtr]::Zero) { throw 'Native trace completeness: no live window' }
  $root = [Windows.Automation.AutomationElement]::FromHandle($Window)
  $condition = New-Object Windows.Automation.PropertyCondition(
    [Windows.Automation.AutomationElement]::AutomationIdProperty, 'native-trace-state')
  $peer = $root.FindFirst([Windows.Automation.TreeScope]::Descendants, $condition)
  if ($null -eq $peer) { throw 'Native trace completeness: missing status peer' }
  $wire = $peer.Current.Name
  if ($wire -notmatch '^session=(\d+-\d+) accepted=(\d+) completed=(\d+) failed=(\d+) dropped=(\d+) dispatches=(\d+)$') {
    throw "Native trace completeness: invalid status '$wire'"
  }
  return [pscustomobject]@{ Wire=$wire; Session=$Matches[1]; Accepted=[long]$Matches[2];
    Completed=[long]$Matches[3]; Failed=[long]$Matches[4]; Dropped=[long]$Matches[5]; Dispatches=[long]$Matches[6] }
}
if (-not ('HdTraceHash' -as [type])) {
  Add-Type -TypeDefinition 'using System.Text;
public static class HdTraceHash {
  public static uint Line(string line) {
    unchecked { uint h=2166136261; foreach(byte b in Encoding.UTF8.GetBytes(line+"\n")) h=(h^b)*16777619; return h; }
  }
}'
}
function Get-HdCompleteTrace([string]$Path, [IntPtr]$Window, [int]$TimeoutMs = 5000) {
  if ($script:HdNativeTraceFailed) { throw 'Native trace incomplete: previous process lost evidence' }
  $deadline = [DateTime]::UtcNow.AddMilliseconds($TimeoutMs)
  do {
    $before = Read-HdNativeTraceStatus $Window
    if ($before.Failed -ne 0 -or $before.Dropped -ne 0) {
      throw "Native trace incomplete: $($before.Wire)"
    }
    if ($before.Accepted -eq $before.Completed) {
      if (-not (Test-Path $Path)) { throw 'Native trace incomplete: missing file' }
      $stream=[IO.FileStream]::new($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,
        ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
      try {
        $reader=[IO.StreamReader]::new($stream,[Text.Encoding]::UTF8,$true)
        try {$raw=$reader.ReadToEnd()} finally {$reader.Dispose()}
      } finally {$stream.Dispose()}
      # A concurrent Dart append may have an unfinished tail. Native records
      # still require their complete commit below; never cache a partial line.
      $lines=@(($raw -split "`n") | Select-Object -SkipLast 1 | ForEach-Object {$_.TrimEnd("`r")})
      $after = Read-HdNativeTraceStatus $Window
      if ($before.Wire -eq $after.Wire) {
        $expected = 1L
        $dispatches = 0L
        for ($i=0; $i -lt $lines.Count; $i++) {
          if ($lines[$i] -match '^\d+ native_trace_commit session=(\d+-\d+) seq=(\d+) hash=(\d+)$' -and $Matches[1] -eq $before.Session) {
            if ([long]$Matches[2] -ne $expected -or $i -eq 0 -or
                [uint32]$Matches[3] -ne [HdTraceHash]::Line($lines[$i-1])) {
              throw 'Native trace incomplete: missing, reordered or corrupt record'
            }
            if ($lines[$i-1] -match '^\d+ launch_dispatch ') { $dispatches++ }
            $expected++
          }
        }
        if ($expected -ne $before.Completed + 1) { throw 'Native trace incomplete: missing commit records' }
        if ($dispatches -eq $before.Dispatches) {
          if ($null -ne $script:HdTraceMark) {
            $null = Get-HdTraceSince -Lines $lines -Mark $script:HdTraceMark
          }
          $script:HdTraceSession=$before.Session
          $script:HdTraceMark=New-HdTraceMark -Lines $lines
          $script:FocusVerifiedTraceReceipt=$before
          return $lines
        }
      }
    }
    [void][HdFocusProbe]::Changed.WaitOne([Math]::Max(1,[int]($deadline-[DateTime]::UtcNow).TotalMilliseconds))
  } while ([DateTime]::UtcNow -lt $deadline)
  throw 'Native trace incomplete: pending writes exceeded acceptance deadline'
}
function Save-HdTraceBeforeStop([string]$Path, [IntPtr]$Window) {
  try { $null=Get-HdCompleteTrace -Path $Path -Window $Window } catch {
    # Never let completeness failure prevent process/profile cleanup, but make
    # it sticky across relaunches and fatal to the final smoke result.
    $script:HdNativeTraceFailed=$true
    try {if ($null -ne $script:failures) { $script:failures.Add('native_trace_incomplete') | Out-Null }} catch {}
    try {Write-Host "NATIVE_TRACE_INCOMPLETE before stop: $_"} catch {}
  }
}
function New-HdTraceMark([string[]]$Lines) {
  # A raw line count can silently skip new dispatches after file truncation.
  return [pscustomobject]@{ Prefix=@($Lines) }
}
function Get-HdTraceSince([string[]]$Lines, $Mark) {
  if ($Mark -is [int] -and $Mark -eq 0) { return $Lines }
  if ($null -eq $Mark -or $null -eq $Mark.PSObject.Properties['Prefix']) {
    throw 'Native trace incomplete: unverified line offset'
  }
  $prefix=@($Mark.Prefix)
  if ($Lines.Count -lt $prefix.Count) { throw 'Native trace incomplete: truncated prefix' }
  for($i=0;$i -lt $prefix.Count;$i++) {
    if ($Lines[$i] -cne $prefix[$i]) { throw 'Native trace incomplete: changed prefix' }
  }
  return @($Lines | Select-Object -Skip $prefix.Count)
}

function Open-HdTerminalTrace([string]$Path, [IntPtr]$Window) {
  $lines=@(Get-HdCompleteTrace -Path $Path -Window $Window)
  $mapping=$null;$view=$null
  try {
    $mapping=[IO.MemoryMappedFiles.MemoryMappedFile]::OpenExisting(
      ('Local\HomeDeckTraceState.'+$script:HdTraceSession),
      [IO.MemoryMappedFiles.MemoryMappedFileRights]::Read)
    $view=$mapping.CreateViewAccessor(0,48,[IO.MemoryMappedFiles.MemoryMappedFileAccess]::Read)
    return [pscustomobject]@{Mapping=$mapping;View=$view;Session=$script:HdTraceSession;
      Prefix=(New-HdTraceMark -Lines $lines)}
  } catch {
    if($null -ne $view){$view.Dispose()}
    if($null -ne $mapping){$mapping.Dispose()}
    throw
  }
}
function Close-HdTerminalTrace($Terminal) {
  if($null -eq $Terminal){return}
  try {if($null -ne $Terminal.View){$Terminal.View.Dispose()}}
  finally {if($null -ne $Terminal.Mapping){$Terminal.Mapping.Dispose()}}
}
function Read-HdTerminalStatus($Terminal) {
  if($null -eq $Terminal -or $null -eq $Terminal.View){throw 'Terminal trace: missing retained ledger'}
  $v=$Terminal.View
  $first=$v.ReadInt32(0)
  [Threading.Thread]::MemoryBarrier()
  if(($first -band 1) -ne 0 -or $v.ReadUInt32(4) -ne 0x48445431){throw 'Terminal trace: incomplete ledger update'}
  $status=[pscustomobject]@{Accepted=$v.ReadInt64(8);Completed=$v.ReadInt64(16);
    Failed=$v.ReadInt64(24);Dropped=$v.ReadInt64(32);Dispatches=$v.ReadInt64(40)}
  [Threading.Thread]::MemoryBarrier()
  if($first -ne $v.ReadInt32(0)){throw 'Terminal trace: ledger changed after exit'}
  return $status
}
function Complete-HdTerminalTrace([string]$Path,$Terminal) {
  # Caller must first confirm owned process exit. The retained mapping belongs
  # to this client now; never call UIA or infer zero from a cached snapshot.
  $status=Read-HdTerminalStatus $Terminal
  if($status.Accepted -lt 0 -or $status.Completed -lt 0 -or $status.Dispatches -lt 0 -or
      $status.Failed -ne 0 -or $status.Dropped -ne 0 -or $status.Accepted -ne $status.Completed){
    throw 'Terminal trace: missing, failed or pending evidence'
  }
  $stream=[IO.FileStream]::new($Path,[IO.FileMode]::Open,[IO.FileAccess]::Read,
    ([IO.FileShare]::ReadWrite -bor [IO.FileShare]::Delete))
  try {
    $reader=[IO.StreamReader]::new($stream,[Text.Encoding]::UTF8,$true)
    try {$raw=$reader.ReadToEnd()} finally {$reader.Dispose()}
  } finally {$stream.Dispose()}
  if($raw.Length -gt 0 -and -not $raw.EndsWith("`n")){throw 'Terminal trace: partial final record'}
  $lines=@(($raw -split "`n") | Select-Object -SkipLast 1 | ForEach-Object {$_.TrimEnd("`r")})
  $late=@(Get-HdTraceSince -Lines $lines -Mark $Terminal.Prefix)
  $expected=1L;$dispatches=0L
  for($i=0;$i -lt $lines.Count;$i++) {
    if($lines[$i] -match '^\d+ native_trace_commit session=(\d+-\d+) seq=(\d+) hash=(\d+)$' -and $Matches[1] -eq $Terminal.Session){
      if([long]$Matches[2] -ne $expected -or $i -eq 0 -or [uint32]$Matches[3] -ne [HdTraceHash]::Line($lines[$i-1])){
        throw 'Terminal trace: missing, reordered or corrupt record'
      }
      if($lines[$i-1] -match '^\d+ launch_dispatch '){$dispatches++}
      $expected++
    }
  }
  if($expected -ne $status.Completed+1 -or $dispatches -ne $status.Dispatches){throw 'Terminal trace: ledger/file mismatch'}
  if(@($late | Select-String -SimpleMatch 'launch_dispatch ').Count -gt 0){throw 'Terminal trace: dispatch after verified snapshot'}
  return $lines
}
