$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'lifecycle.ps1')
. (Join-Path $PSScriptRoot 'guard-receipts.ps1')
Add-Type -Path (Join-Path $PSScriptRoot 'OwnedClient.cs')
$out=Join-Path $env:RUNNER_TEMP 'resize-admission/entry-probes';New-Item -ItemType Directory $out|Out-Null
$info=New-Object Diagnostics.ProcessStartInfo;Set-IsolatedChildEnvironment $info
$exe=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
$script=Join-Path $PSScriptRoot 'entry-probe.ps1'
$envBlock=(@($info.EnvironmentVariables.Keys|Sort-Object|ForEach-Object{$_+'='+$info.EnvironmentVariables[$_]}) -join "`0")+"`0`0"
$failed=$false
foreach($mode in @('raw','streams','helpers','autoload','failure','blocked')){
 $dir=Join-Path $out $mode;New-Item -ItemType Directory $dir|Out-Null;$nonce=[guid]::NewGuid().ToString('N')
 foreach($path in @($script,$dir)){if($path.Contains('"')){throw 'Unsupported quote'}}
 $client=$null;$receipt=[ordered]@{mode=$mode;status='failed-closed';nonce=$nonce;wait_ms=20000;drain_ms=5000;job_empty=$false;disposed=$false;pixels='none'}
 Write-GuardResult (Join-Path $dir 'supervisor.json') $receipt
 try{
  $argsText='-NoProfile -NonInteractive -STA -File "'+$script+'" -Directory "'+$dir+'" -Mode '+$mode+' -Nonce '+$nonce
  $client=[OwnedClient]::Start($exe,$argsText,$envBlock);$receipt.pid=$client.Pid
  $receipt.exited=$client.Wait(20000)
  if($receipt.exited){$receipt.exit_code=$client.ExitCode}
 }catch{$receipt.error_type=$_.Exception.GetType().Name}
 finally{
  if($client){try{$receipt.job_empty=$client.StopAndDrain(5000)}finally{$client.Dispose();$receipt.disposed=$true}}
  try{
   $path=Join-Path $dir 'raw.jsonl'
   if(-not (Test-Path $path) -or (Get-Item $path).Length -gt 8192){throw 'Missing/bounded raw evidence'}
   $rows=@(Get-Content $path|ForEach-Object{$_|ConvertFrom-Json})
   foreach($row in $rows){if($row.pid -ne $receipt.pid -or $row.nonce -ne $nonce){throw 'Foreign raw writer'}}
   $receipt.stages=@($rows|ForEach-Object{$_.stage})
   $good=if($mode -eq 'blocked'){-not $receipt.exited -and $rows[-1].stage -eq 'injected-block'}elseif($mode -eq 'failure'){$receipt.exited -and $receipt.exit_code -eq 7 -and $rows[-1].stage -eq 'failed'}else{$receipt.exited -and $receipt.exit_code -eq 0 -and $rows[-1].stage -eq 'complete'}
   if($good -and $receipt.job_empty -and $receipt.disposed){$receipt.status='control-passed'}
  }catch{$receipt.evidence_error=$_.Exception.GetType().Name}
  Write-GuardResult (Join-Path $dir 'supervisor.json') $receipt
 }
 if($receipt.status -ne 'control-passed'){$failed=$true}
}
if($failed){throw 'Entry interval controls failed; independent receipts retained'}
'PASS independent raw, helper, autoload, failure and externally bounded block controls'
