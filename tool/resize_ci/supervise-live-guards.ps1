param([ValidateSet('Baseline','TrustedNone')][string]$DiscoverySetup='Baseline')
$ErrorActionPreference='Stop'
$out=Join-Path $env:RUNNER_TEMP 'resize-admission'
if($DiscoverySetup -eq 'TrustedNone'){$out=Join-Path $out 'fixed-synthetic-guard'}
New-Item -ItemType Directory -Force $out|Out-Null
# This receipt precedes helper load and compilation; owned paths only, no environment dump.
$boot=[IO.FileStream]::new((Join-Path $out 'supervisor-bootstrap.txt'),[IO.FileMode]::Create,[IO.FileAccess]::Write,[IO.FileShare]::Read,4096,[IO.FileOptions]::WriteThrough)
try{$bytes=[Text.Encoding]::UTF8.GetBytes('entered; pixels=none; matched_trials=false');$boot.Write($bytes,0,$bytes.Length);$boot.Flush($true)}finally{$boot.Dispose()}
. (Join-Path $PSScriptRoot 'guard-receipts.ps1')
$events=Join-Path $out 'supervisor-stages.jsonl'
Write-GuardReceipt $events 'supervisor-entry'
trap {
 Write-GuardReceipt $events 'supervisor-error' $_.Exception.GetType().Name
 if(-not (Test-Path (Join-Path $out 'supervisor.json'))){Write-GuardResult (Join-Path $out 'supervisor.json') @{status='failed-closed';reason='bootstrap-or-setup';pixels='none';matched_trials=$false}}
 break
}
. (Join-Path $PSScriptRoot 'lifecycle.ps1')
Write-GuardReceipt $events 'compile-owned-client'
Add-Type -Path (Join-Path $PSScriptRoot 'OwnedClient.cs')
Write-GuardReceipt $events 'compile-owned-client' 'returned'
$info=New-Object Diagnostics.ProcessStartInfo
Set-IsolatedChildEnvironment $info
$exe=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
$script=Join-Path $PSScriptRoot 'test_live_guards.ps1'
$report=Join-Path $out 'live-guards.json'
foreach($path in @($script,$report)){if($path.Contains('"')){throw 'Unsupported path'}}
$environment=(@($info.EnvironmentVariables.Keys|Sort-Object|ForEach-Object{$_+'='+$info.EnvironmentVariables[$_]}) -join "`0")+"`0`0"
$arguments='-NoProfile -NonInteractive -STA -File "'+$script+'" -Report "'+$report+'"'
if($DiscoverySetup -eq 'TrustedNone'){
 $moduleRoot=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/Modules'
 $utility=(Get-FileHash (Join-Path $moduleRoot 'Microsoft.PowerShell.Utility/Microsoft.PowerShell.Utility.psd1')).Hash.ToLowerInvariant()
 $management=(Get-FileHash (Join-Path $moduleRoot 'Microsoft.PowerShell.Management/Microsoft.PowerShell.Management.psd1')).Hash.ToLowerInvariant()
 $arguments+=' -DiscoverySetup TrustedNone -UtilityHash '+$utility+' -ManagementHash '+$management
}
Write-GuardResult (Join-Path $out 'owned-command.json') @{exe=$exe;exe_sha256=(Get-FileHash $exe).Hash;script=$script;script_sha256=(Get-FileHash $script).Hash;arguments=$arguments;environment='allowlisted-only';pixels='none'}
Write-GuardReceipt $events 'owned-client-start'
$client=$null;$supervising=$false
try{
 $client=[OwnedClient]::Start($exe,$arguments,$environment)
 Write-GuardReceipt $events 'owned-client-start' ('returned pid='+$client.Pid)
 Write-GuardReceipt $events 'owned-process-identity'
 $process=[Diagnostics.Process]::GetProcessById($client.Pid)
 try{
  $record=New-OwnedRecord $process $exe (Get-FileHash $exe).Hash
  Assert-Owned $record
  Write-GuardResult (Join-Path $out 'owned-process.json') @{pid=$record.Pid;ticks=$record.Ticks;exe=$record.Exe;sha256=$record.Hash;pixels='none'}
 }finally{$process.Dispose()}
 Write-GuardReceipt $events 'owned-process-identity' 'returned'
 $supervising=$true
 Complete-GuardSupervision $client $out $DiscoverySetup
}finally{
 # Start failures have no returned client: OwnedClient.Start owns suspended-start teardown.
 if($client -and -not $supervising){try{$empty=$client.StopAndDrain(5000)}finally{$client.Dispose()};Write-GuardResult (Join-Path $out 'supervisor.json') @{status='failed-closed';reason='identity-setup';job_empty=$empty;pixels='none';matched_trials=$false}}
 if(-not $client){Write-GuardResult (Join-Path $out 'supervisor.json') @{status='failed-closed';reason='client-start';pixels='none';matched_trials=$false}}
}
'PASS independently bounded synthetic guard process, receipts and job teardown'
