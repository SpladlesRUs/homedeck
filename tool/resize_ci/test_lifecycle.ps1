$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'lifecycle.ps1')
. (Join-Path $PSScriptRoot '..\native_trace_acceptance.ps1')
$info=New-Object Diagnostics.ProcessStartInfo;$info.FileName=(Get-Process -Id $PID).Path;$info.UseShellExecute=$false;$info.CreateNoWindow=$true
$info.EnvironmentVariables['SYNTHETIC_TEST_SECRET']='not-a-secret-control';$info.EnvironmentVariables['ACTIONS_RUNTIME_TOKEN']='not-a-secret-control'
Set-IsolatedChildEnvironment $info
if($info.EnvironmentVariables.ContainsKey('SYNTHETIC_TEST_SECRET') -or $info.EnvironmentVariables.ContainsKey('ACTIONS_RUNTIME_TOKEN')){throw 'Unexpected child secret environment'}
'PASS child environment excludes unapproved/token variables'
$info.Arguments='-NoProfile -Command "Start-Sleep -Seconds 2"'
$p=[Diagnostics.Process]::Start($info);$record=New-OwnedRecord $p $info.FileName (Get-FileHash $info.FileName).Hash
try{
 Assert-Owned $record
 $bad=New-OwnedRecord $p $info.FileName $record.Hash;$bad.Ticks=0
 $rejected=$false;try{Assert-Owned $bad}catch{$rejected=$true};if(-not $rejected -or $p.HasExited){throw 'Wrong lifetime not safely rejected'}
 $bad.Ticks=$record.Ticks;$bad.Pid=-1
 $rejected=$false;try{Assert-Owned $bad}catch{$rejected=$true};if(-not $rejected){throw 'Wrong PID accepted'}
 $bad.Pid=$record.Pid;$bad.Hash='invalid'
 $rejected=$false;try{Assert-Owned $bad}catch{$rejected=$true};if(-not $rejected){throw 'Changed binary accepted'}
 Stop-Owned $record;if(-not $p.HasExited){throw 'Teardown failed'}
 'PASS owned process, wrong lifetime/hash, bounded teardown'
}finally{if(-not $p.HasExited){$p.Kill();$p.WaitForExit(5000)|Out-Null}}
$info.Arguments='-NoProfile -Command "Start-Sleep -Seconds 10"';$p=[Diagnostics.Process]::Start($info)
$rejected=$false;try{Wait-OwnedClient $p 100}catch{$rejected=$true}
if(-not $rejected -or -not $p.HasExited){throw 'Watchdog failed'}
'PASS external client timeout and owned helper termination'
# Consumer-unit ledger is fake only in this process, never in the live case client.
$saved=${function:Read-HdTerminalStatus}
function Read-HdTerminalStatus($Terminal){if(-not $script:TestLedger){throw 'Missing ledger'};return $script:TestLedger}
$dir=Join-Path ([IO.Path]::GetTempPath()) ('trace-consumer-'+[guid]::NewGuid().ToString('N'));New-Item -ItemType Directory $dir|Out-Null
try{
 $path=Join-Path $dir 'trace.txt';$line='123 native diagnostic';$hash=[HdTraceHash]::Line($line)
 $valid=$line+"`n"+"124 native_trace_commit session=123-456 seq=1 hash=$hash`n"
 $terminal=[pscustomobject]@{Session='123-456';Prefix=(New-HdTraceMark -Lines @())}
 $script:TestLedger=[pscustomobject]@{Accepted=1;Completed=1;Failed=0;Dropped=0;Dispatches=0}
 [IO.File]::WriteAllText($path,$valid);$null=Complete-HdTerminalTrace $path $terminal
 'PASS complete consumer receipt (fake ledger unit only)'
 foreach($mode in @('missing-file','missing-ledger','pending','dropped','corrupt','partial')){
  $script:TestLedger=[pscustomobject]@{Accepted=1;Completed=1;Failed=0;Dropped=0;Dispatches=0};[IO.File]::WriteAllText($path,$valid)
  switch($mode){'missing-file'{Remove-Item $path}'missing-ledger'{$script:TestLedger=$null}'pending'{$script:TestLedger.Accepted=2}'dropped'{$script:TestLedger.Dropped=1}'corrupt'{[IO.File]::WriteAllText($path,$valid.Replace('hash='+$hash,'hash=0'))}'partial'{[IO.File]::WriteAllText($path,$valid.TrimEnd("`n"))}}
  $rejected=$false;try{$null=Complete-HdTerminalTrace $path $terminal}catch{$rejected=$true}
  if(-not $rejected){throw "Trace error accepted: $mode"};"PASS trace rejection $mode"
 }
}finally{${function:Read-HdTerminalStatus}=$saved;$script:TestLedger=$null;Remove-Item -LiteralPath $dir -Recurse -Force}

$source=Get-Content (Join-Path $PSScriptRoot 'qualify-case.ps1') -Raw
if($source -match '\.Run\(|\.Resize\(|CopyFromScreen|PrintWindow|SetWindowPos'){throw 'Matched resize or pixel method reachable in qualification script'}
'PASS qualification script has no resize or pixel call'
if([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT){
 if(-not ('OwnedClient' -as [type])){Add-Type -Path (Join-Path $PSScriptRoot 'OwnedClient.cs')}
 $environment=(@($info.EnvironmentVariables.Keys|Sort-Object|ForEach-Object{$_+'='+$info.EnvironmentVariables[$_]}) -join "`0")+"`0`0"
 $scope=$null
 try{$scope=[OwnedClient]::Start($info.FileName,'-NoProfile -Command "Start-Sleep -Milliseconds 300"',$environment);if(-not $scope.Wait(5000) -or $scope.ExitCode -ne 0 -or -not $scope.StopAndDrain(5000)){throw 'Job positive failed'}}finally{if($scope){$scope.Dispose()}}
 'PASS Windows suspended-start job positive exit and zero-active drain'
 try{$scope=[OwnedClient]::Start($info.FileName,'-NoProfile -Command "Start-Sleep -Seconds 10"',$environment);if($scope.Wait(100) -or -not $scope.StopAndDrain(5000)){throw 'Job timeout failed'}}finally{if($scope){$scope.Dispose()}}
 'PASS Windows job timeout and bounded descendant termination'
 try{
  $scope=[OwnedClient]::Start($info.FileName,'-NoProfile -Command "Start-Sleep -Seconds 10"',$environment)
  $p=[Diagnostics.Process]::GetProcessById([int]$scope.Pid);$null=$p.Handle
  $scope.Dispose();$scope=$null
  if(-not $p.WaitForExit(5000)){$p.Kill();$p.WaitForExit(5000)|Out-Null;throw 'Job close did not terminate owned helper'}
 }finally{if($scope){$scope.Dispose()}}
 'PASS Windows kill-on-close owned lineage'
}else{'UNSUPPORTED locally: Windows job kernel tests deferred to hosted qualification'}
