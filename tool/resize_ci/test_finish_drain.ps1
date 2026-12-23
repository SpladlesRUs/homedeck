param([Parameter(Mandatory)][string]$OutputDirectory)
$ErrorActionPreference='Stop'
$exe=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
$info=New-Object Diagnostics.ProcessStartInfo;Set-IsolatedChildEnvironment $info
$block=(@($info.EnvironmentVariables.Keys|Sort-Object|ForEach-Object{$_+'='+$info.EnvironmentVariables[$_]}) -join "`0")+"`0`0"
foreach($mode in @('exits','blocked')){
 $client=$null;$result=[ordered]@{mode=$mode;budget_ms=5000;status='failed-closed'}
 try{
  $childArguments=if($mode -eq 'exits'){'-NoProfile -NonInteractive -Command "exit 7"'}else{'-NoProfile -NonInteractive -Command "[void][Threading.ManualResetEvent]::new($false).WaitOne()"'}
  $client=[OwnedClient]::Start($exe,$childArguments,$block);$result.pid=$client.Pid
  $clock=[Diagnostics.Stopwatch]::StartNew();$result.job_empty=$client.FinishAndDrain(5000);$result.elapsed_ms=$clock.ElapsedMilliseconds
  $result.natural_exit=$client.NaturalExitObserved
  if($client.NaturalExitObserved){$result.exit_code=$client.ObservedExitCode}
  if(-not $result.job_empty -or ($mode -eq 'exits' -and (-not $result.natural_exit -or $result.exit_code -ne 7)) -or ($mode -eq 'blocked' -and $result.natural_exit)){throw 'Finish contract failed'}
  $result.status='control-passed'
 }finally{if($client){$client.Dispose()};Write-GuardResult (Join-Path $OutputDirectory ('finish-'+$mode+'.json')) $result}
}
