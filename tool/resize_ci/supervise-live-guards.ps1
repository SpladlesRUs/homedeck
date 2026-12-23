$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'lifecycle.ps1')
Add-Type -Path (Join-Path $PSScriptRoot 'OwnedClient.cs')
$info=New-Object Diagnostics.ProcessStartInfo
Set-IsolatedChildEnvironment $info
$exe=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
$script=Join-Path $PSScriptRoot 'test_live_guards.ps1'
if($script.Contains('"')){throw 'Unsupported path'}
$environment=(@($info.EnvironmentVariables.Keys|Sort-Object|ForEach-Object{$_+'='+$info.EnvironmentVariables[$_]}) -join "`0")+"`0`0"
$report=Join-Path $env:RUNNER_TEMP 'resize-admission/live-guards.json'
$client=$null
try{
 $client=[OwnedClient]::Start($exe,('-NoProfile -STA -File "'+$script+'" -Report "'+$report+'"'),$environment)
 if(-not $client.Wait(20000)){throw 'Synthetic guard deadline'}
 if($client.ExitCode -ne 0){throw 'Synthetic guard failed or unsupported'}
}finally{if($client){$empty=$client.StopAndDrain(5000);$client.Dispose();if(-not $empty){throw 'Synthetic guard job not empty'}}}
'PASS independently bounded synthetic guard process and job teardown'
