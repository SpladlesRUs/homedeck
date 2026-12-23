$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'guard-receipts.ps1')
$temp=Join-Path ([IO.Path]::GetTempPath()) ('guard-receipts-'+[guid]::NewGuid().ToString('N'));New-Item -ItemType Directory $temp|Out-Null
try{
 foreach($mode in @('positive','timeout','exit-failure','missing-report','incomplete-report','teardown-failure','dispose-failure','missing-cleanup','unfinished-child')){
  $dir=Join-Path $temp $mode;New-Item -ItemType Directory $dir|Out-Null
  $fake=[pscustomobject]@{Mode=$mode;ExitCode=$(if($mode -eq 'exit-failure'){1}else{0});WaitArg=0;DrainArg=0;Disposed=$false}
  $fake|Add-Member ScriptMethod Wait {param($ms);$this.WaitArg=$ms;return $this.Mode -ne 'timeout'}
  $fake|Add-Member ScriptMethod StopAndDrain {param($ms);$this.DrainArg=$ms;return $this.Mode -ne 'teardown-failure'}
  $fake|Add-Member ScriptMethod Dispose {$this.Disposed=$true;if($this.Mode -eq 'dispose-failure'){throw 'injected dispose failure'}}
  if($mode -ne 'missing-report'){
   Write-GuardResult (Join-Path $dir 'live-guards.json') @{status='synthetic-guards-qualified';owned_windows_removed=$true;dpi_context_restored=($mode -ne 'incomplete-report')}
  }
  if($mode -ne 'missing-cleanup'){
   Write-GuardResult (Join-Path $dir 'child-cleanup.json') @{'cleanup-probe'='returned';'cleanup-child'='returned';'cleanup-root'='returned';'cleanup-class'='returned';'cleanup-dpi'='returned'}
  }
  $stage=if($mode -eq 'unfinished-child'){'injected-child-operation'}else{'child-complete'}
  Write-GuardReceipt (Join-Path $dir 'child-stages.jsonl') $stage 'returned'
  $rejected=$false;try{Complete-GuardSupervision $fake $dir}catch{$rejected=$true}
  if($rejected -ne ($mode -ne 'positive')){throw "unexpected admission $mode"}
  if($fake.WaitArg -ne 20000 -or $fake.DrainArg -ne 5000 -or -not $fake.Disposed){throw 'Supervision bounds/cleanup changed'}
  $result=Get-Content (Join-Path $dir 'supervisor.json') -Raw|ConvertFrom-Json
  if($result.last_child_stage -ne $stage){throw 'Missing last child operation'}
  if($mode -ne 'positive' -and $result.status -ne 'failed-closed'){throw 'Failure receipt incorrectly qualified'}
  "PASS ${mode}: unchanged wait/drain bounds, dispose and flushed terminal receipt"
 }
 $events=Join-Path $temp 'cleanup.jsonl';$ledger=[ordered]@{}
 Invoke-GuardCleanupStep $events 'first-fails' {throw 'injected cleanup'} $ledger
 Invoke-GuardCleanupStep $events 'second-still-runs' {} $ledger
 if($ledger['first-fails'] -ne 'failed' -or $ledger['second-still-runs'] -ne 'returned'){throw 'Cleanup did not continue'}
 'PASS independent cleanup steps continue after failure'
 Add-Type 'public static class GuardStyleControl {public static uint Echo(uint style){return style;}}'
 $windowText=Get-Content (Join-Path $PSScriptRoot 'test_live_guards.ps1') -Raw
 $match=[regex]::Match($windowText,"(?s)Add-Type @'\r?\n(.*?)\r?\n'@")
 if(-not $match.Success){throw 'Missing native interop source'}
 Add-Type -TypeDefinition $match.Groups[1].Value
 if([IntPtr]::Size -eq 8){
  $layout=[Runtime.InteropServices.Marshal]::SizeOf([object]([SyntheticGuards+WC]::new()))
  if($layout -ne 72){throw 'WNDCLASS x64 interop size mismatch'}
  foreach($field in @(@('proc',8),@('instance',24),@('name',64))){
   if([Runtime.InteropServices.Marshal]::OffsetOf([SyntheticGuards+WC],$field[0]).ToInt32() -ne $field[1]){throw 'WNDCLASS x64 interop offset mismatch'}
  }
 }
 'PASS child interop compiles and WNDCLASS x64 layout is exact; no native API called'
 $rejected=$false;try{$null=[GuardStyleControl]::Echo(0x90000000)}catch{$rejected=$true}
 if(-not $rejected -or [GuardStyleControl]::Echo([Convert]::ToUInt32('90000000',16)) -ne 2415919104){throw 'Style conversion control failed'}
 'PASS original signed PowerShell style rejected and explicit unsigned style preserved'
}finally{Remove-Item -LiteralPath $temp -Recurse -Force}
