# Each file has exactly one owned writer. Flush(true) survives external job kill.
function Write-GuardReceipt([string]$Path,[string]$Stage,[string]$State='enter') {
 if($Stage.Length -gt 96 -or $State.Length -gt 160){throw 'Guard receipt bound'}
 if($script:GuardBootstrapPath){Boot 'receipt-before-json'}
 $line=(@{stage=$Stage;state=$State;pid=$PID;thread=[Threading.Thread]::CurrentThread.ManagedThreadId;qpc=[Diagnostics.Stopwatch]::GetTimestamp();qpf=[Diagnostics.Stopwatch]::Frequency;pixels='none';matched_trials=$false}|ConvertTo-Json -Compress)+"`n"
 if($script:GuardBootstrapPath){Boot 'receipt-after-json'}
 $bytes=[Text.Encoding]::UTF8.GetBytes($line)
 if($script:GuardBootstrapPath){Boot 'receipt-before-open'}
 $file=[IO.FileStream]::new($Path,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite,4096,[IO.FileOptions]::WriteThrough)
 if($script:GuardBootstrapPath){Boot 'receipt-after-open'}
 try{if($file.Length -gt 65536){throw 'Guard receipt file bound'};$null=$file.Seek(0,[IO.SeekOrigin]::End);$file.Write($bytes,0,$bytes.Length);$file.Flush($true)}finally{$file.Dispose()}
}
function Write-GuardResult([string]$Path,$Value) {
 $bytes=[Text.Encoding]::UTF8.GetBytes(($Value|ConvertTo-Json -Depth 8))
 if($bytes.Length -gt 16384){throw 'Guard result bound'}
 $file=[IO.FileStream]::new($Path,[IO.FileMode]::Create,[IO.FileAccess]::Write,[IO.FileShare]::Read,4096,[IO.FileOptions]::WriteThrough)
 try{$file.Write($bytes,0,$bytes.Length);$file.Flush($true)}finally{$file.Dispose()}
}
function Complete-GuardSupervision($Client,[string]$Directory,[string]$ExpectedSetup='') {
 $events=Join-Path $Directory 'supervisor-stages.jsonl'
 $status=[ordered]@{status='failed-closed';deadline_ms=20000;drain_ms=5000;job_empty=$false;disposed=$false;pixels='none';matched_trials=$false}
 try{
  Write-GuardReceipt $events 'client-wait'
  if(-not $Client.Wait(20000)){$status.reason='deadline';throw 'Synthetic guard deadline'}
  Write-GuardReceipt $events 'client-wait' 'returned'
  $status.exit_code=$Client.ExitCode
  if($status.exit_code -ne 0){$status.reason='client-failure';throw 'Synthetic guard failed or unsupported'}
  $report=Join-Path $Directory 'live-guards.json'
  if(-not (Test-Path $report) -or (Get-Item $report).Length -gt 16384){throw 'Missing or oversized guard result'}
  $result=Get-Content $report -Raw|ConvertFrom-Json
  if($result.status -ne 'synthetic-guards-qualified' -or -not $result.owned_windows_removed -or -not $result.dpi_context_restored){throw 'Incomplete live guard result'}
  if($ExpectedSetup -and $result.discovery_setup -ne $ExpectedSetup){throw 'Unverified discovery setup'}
  $cleanupPath=Join-Path $Directory 'child-cleanup.json'
  if(-not (Test-Path $cleanupPath) -or (Get-Item $cleanupPath).Length -gt 16384){throw 'Missing/oversized child cleanup receipt'}
  $cleanup=Get-Content $cleanupPath -Raw|ConvertFrom-Json
  foreach($name in @('cleanup-probe','cleanup-child','cleanup-root','cleanup-class','cleanup-dpi')){if($cleanup.$name -ne 'returned'){throw 'Incomplete child cleanup receipt'}}
  $childEvents=Join-Path $Directory 'child-stages.jsonl'
  if(-not (Test-Path $childEvents) -or (Get-Item $childEvents).Length -gt 65536){throw 'Missing/bounded child stages'}
  $lastChild=@(Get-Content $childEvents|ForEach-Object{$_|ConvertFrom-Json})[-1]
  if($lastChild.stage -ne 'child-complete' -or $lastChild.state -ne 'returned'){throw 'Child did not reach terminal stage'}
  $status.status='qualified'
 }catch{if(-not $status.reason){$status.reason='verification-or-interop-error'};throw}
 finally{
  try{
   Write-GuardReceipt $events 'job-terminate-and-drain'
   $status.job_empty=$Client.StopAndDrain(5000)
   Write-GuardReceipt $events 'job-terminate-and-drain' ([string]$status.job_empty)
  }finally{
   try{$Client.Dispose();$status.disposed=$true;Write-GuardReceipt $events 'dispose' 'returned'}
   finally{
    if(-not $status.job_empty -or -not $status.disposed){$status.status='failed-closed'}
    $stages=Join-Path $Directory 'child-stages.jsonl'
    if((Test-Path $stages) -and (Get-Item $stages).Length -le 65536){
     try{$last=@(Get-Content $stages|ForEach-Object{$_|ConvertFrom-Json})[-1];$status.last_child_stage=$last.stage;$status.last_child_state=$last.state}catch{$status.last_child_stage='unreadable'}
    }else{$status.last_child_stage='no-entry-receipt'}
    Write-GuardResult (Join-Path $Directory 'supervisor.json') $status
   }
  }
  if(-not $status.job_empty -or -not $status.disposed){throw 'Synthetic guard teardown unverified'}
 }
}
function Invoke-GuardCleanupStep([string]$Events,[string]$Stage,[scriptblock]$Action,$Ledger) {
 $failed=$false
 try{Write-GuardReceipt $Events $Stage}catch{$failed=$true}
 try{$null=& $Action}catch{$failed=$true}
 try{Write-GuardReceipt $Events $Stage $(if($failed){'failed'}else{'returned'})}catch{$failed=$true}
 $Ledger[$Stage]=if($failed){'failed'}else{'returned'}
}
function Get-GuardError($Record,[string]$Phase) {
 # No raw message/stack/paths/environment; retain types, code and owned script line.
 $id=[string]$Record.FullyQualifiedErrorId
 if($id.Length -gt 160){$id=$id.Substring(0,160)}
 return @{phase=$Phase;type=$Record.Exception.GetType().FullName;hresult=$Record.Exception.HResult;id=$id;line=$Record.InvocationInfo.ScriptLineNumber;category=[string]$Record.CategoryInfo.Category;inner_type=$(if($Record.Exception.InnerException){$Record.Exception.InnerException.GetType().FullName}else{'none'})}
}
function Wait-GuardTarget($Client,$Receipt,[string]$Events) {
 try{
  Write-GuardReceipt $Events 'target-wait'
  $Receipt.wait_started_qpc=[Diagnostics.Stopwatch]::GetTimestamp()
  $Receipt.qpf=[Diagnostics.Stopwatch]::Frequency
  $Receipt.wait_performed=$true;$Receipt.exited=$Client.Wait(20000)
  $Receipt.wait_returned_qpc=[Diagnostics.Stopwatch]::GetTimestamp()
  if($Receipt.exited){$Receipt.exit_code=$Client.ExitCode}
  Write-GuardReceipt $Events 'target-wait' 'returned'
 }catch{$Receipt.wait_error=Get-GuardError $_ 'target-wait'}
}
function Stop-GuardClient($Client,$Receipt,[string]$Prefix) {
 try{$Receipt[$Prefix+'drain_started_qpc']=[Diagnostics.Stopwatch]::GetTimestamp();$Receipt[$Prefix+'job_empty']=$Client.StopAndDrain(5000);$Receipt[$Prefix+'drain_returned_qpc']=[Diagnostics.Stopwatch]::GetTimestamp()}catch{$Receipt[$Prefix+'drain_error']=Get-GuardError $_ ($Prefix+'drain')}
 finally{try{$Client.Dispose();$Receipt[$Prefix+'disposed']=$true}catch{$Receipt[$Prefix+'dispose_error']=Get-GuardError $_ ($Prefix+'dispose')}}
}
