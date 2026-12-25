# Run the UIA client out of process: a blocked COM provider must not hang
# the caller forever. Only the exact child PID/start-time/exe may be cleaned up.
[CmdletBinding()]
param(
 [Parameter(Mandatory=$true)][string]$Exe,
 [ValidateSet('Chrome','Edit','Strip')][string]$Surface='Chrome',
 [ValidateSet('OriginalUp','SetFocusNowPlaying','SetFocusGame','Tab','ShiftTab')][string]$Action='OriginalUp',
 [string]$OutputRoot,
 [ValidateRange(10,90)][int]$TimeoutSec=60,
 [switch]$QualifyOnly,
 [switch]$ThroughEnter
)
$ErrorActionPreference='Stop'
if([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT){Write-Output 'UnsupportedPlatform';exit 3}
$Exe=(Resolve-Path $Exe).Path
if(-not $OutputRoot){$OutputRoot=Join-Path ([IO.Path]::GetTempPath()) ('hd-focus-watch-'+[guid]::NewGuid().ToString('N'))}
$OutputRoot=[IO.Path]::GetFullPath($OutputRoot)
if(Test-Path $OutputRoot){throw 'OutputRoot must be new'}
New-Item -ItemType Directory -Path $OutputRoot|Out-Null
$case=Join-Path $OutputRoot 'case'
$driver=Join-Path $PSScriptRoot 'windows_focus_intent_probe.ps1'
foreach($value in @($Exe,$case,$driver)){if($value.Contains('"')){throw 'Unsupported quote in path'}}
$psi=New-Object Diagnostics.ProcessStartInfo
$psi.FileName=Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$psi.Arguments=('-NoProfile -STA -File "{0}" -Exe "{1}" -Surface {2} -Action {3} -OutputRoot "{4}"' -f $driver,$Exe,$Surface,$Action,$case)
if($QualifyOnly){$psi.Arguments+=' -QualifyOnly'}
if($ThroughEnter){$psi.Arguments+=' -ThroughEnter'}
$psi.UseShellExecute=$false;$psi.CreateNoWindow=$true
$client=[Diagnostics.Process]::Start($psi)
if($client.WaitForExit($TimeoutSec*1000)){
 $result=Join-Path $case 'result.json'
 if(Test-Path $result){Get-Content $result -Raw|Write-Output;if($client.ExitCode -in @(0,1,3)){exit $client.ExitCode}}
 @{outcome='UnsupportedDriverPreflightOrRuntime';client_exit=$client.ExitCode;focus_result='UNKNOWN'}|ConvertTo-Json|Set-Content -Encoding UTF8 (Join-Path $OutputRoot 'watchdog-result.json')
 exit 3
}
$client.Kill()
if(-not $client.WaitForExit(5000)){throw 'Watchdog client exit unverified'}
$cleanup='not-started'
$receipt=Join-Path $case 'owned-process.json'
if(Test-Path $receipt){
 $owned=Get-Content $receipt -Raw|ConvertFrom-Json
 try{
  $app=[Diagnostics.Process]::GetProcessById([int]$owned.pid)
  if($app.StartTime.ToUniversalTime().Ticks -eq [long]$owned.start_ticks -and [string]::Equals($app.MainModule.FileName,$Exe,[StringComparison]::OrdinalIgnoreCase)){$app.Kill();if(-not $app.WaitForExit(5000)){throw 'Owned child exit unverified'};$cleanup='stopped-owned-child'}else{$cleanup='refused-identity-mismatch'}
 }catch [ArgumentException]{$cleanup='already-exited'}catch{$cleanup='unverified'}
}
# The timed-out client's raw sink is private; retain no unverified raw content.
$temp=Join-Path $case 'temp'
if(Test-Path $temp){try{Remove-Item -LiteralPath $temp -Recurse -Force}catch{$cleanup='temp-cleanup-unverified'}}
@{outcome='UnsupportedDriverTimeout';focus_result='UNKNOWN';cleanup=$cleanup}|ConvertTo-Json|Set-Content -Encoding UTF8 (Join-Path $OutputRoot 'watchdog-result.json')
exit 3
