# Disposable hosted runner only. No navigation inputs or live profiles.
[CmdletBinding()]
param([Parameter(Mandatory=$true)][string]$Exe)
$ErrorActionPreference='Stop'
$out=Join-Path (Get-Location) 'focus-evidence'
New-Item -ItemType Directory -Force -Path $out|Out-Null
$report=[ordered]@{schema='home-focus-hosted-qualification-v1';qualified=$false;baseline='eaa52175250783057b4069a32e9f6bfd76192a2b';watchdog='NOT_RUN';ownership='NOT_RUN';privacy='NOT_RUN';teardown='NOT_RUN';child_observer='NOT_RUN';blockers=@()}
$report.blockers+=@('Engine SetFocus-origin is not observable through the exposed app message/semantics boundary; no engine binary modification is authorized.','New child/confirm instrumentation and prepared single-Up-through-Enter route have no Windows navigation validation; qualification sends no input.')
try{
 if($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or $env:RUNNER_OS -ne 'Windows'){throw 'RequiresDisposableHostedWindows'}
 & (Join-Path $PSScriptRoot 'validate_parser.ps1')
 if($LASTEXITCODE -ne 0){throw 'PowerShellParserFailed'}
 # Exercise the real bounded watchdog against an inert synthetic child and
 # a deliberately stuck client. No keyboard/UIA operation is performed.
 $testRoot=Join-Path $env:RUNNER_TEMP ('focus-watchdog-'+[guid]::NewGuid().ToString('N'))
 New-Item -ItemType Directory -Path $testRoot|Out-Null
 $fixture=Join-Path $testRoot 'inert-watchdog-fixture.exe'
 Add-Type -TypeDefinition 'public class InertFocusFixture { public static void Main() { new System.Threading.ManualResetEvent(false).WaitOne(); } }' -OutputAssembly $fixture -OutputType ConsoleApplication
 Copy-Item (Join-Path $PSScriptRoot 'run_windows_focus_probe.ps1') $testRoot
 $stub=@'
param([string]$Exe,[string]$Surface,[string]$Action,[string]$OutputRoot)
$ErrorActionPreference='Stop'
New-Item -ItemType Directory -Path $OutputRoot|Out-Null
$p=[Diagnostics.Process]::Start($Exe)
@{pid=$p.Id;start_ticks=$p.StartTime.ToUniversalTime().Ticks;exe=$Exe}|ConvertTo-Json|Set-Content -Encoding UTF8 (Join-Path $OutputRoot 'owned-process.json')
$p.WaitForExit()
'@
 [IO.File]::WriteAllText((Join-Path $testRoot 'windows_focus_intent_probe.ps1'),$stub)
 $watchOut=Join-Path $out 'watchdog'
 & powershell.exe -NoProfile -STA -File (Join-Path $testRoot 'run_windows_focus_probe.ps1') -Exe $fixture -OutputRoot $watchOut -TimeoutSec 10
 if($LASTEXITCODE -ne 3){throw 'SyntheticWatchdogExitCode'}
 $watch=Get-Content (Join-Path $watchOut 'watchdog-result.json') -Raw|ConvertFrom-Json
 if($watch.outcome -ne 'UnsupportedDriverTimeout' -or $watch.cleanup -ne 'stopped-owned-child'){throw 'SyntheticWatchdogCleanupUnverified'}
 $owned=Get-Content (Join-Path $watchOut 'case/owned-process.json') -Raw|ConvertFrom-Json
 try{$p=[Diagnostics.Process]::GetProcessById([int]$owned.pid);if($p.StartTime.ToUniversalTime().Ticks -eq [long]$owned.start_ticks){throw 'SyntheticOwnedChildStillLive'}}catch [ArgumentException]{}
 $report.watchdog='VERIFIED_TIMEOUT_AND_OWNED_EXIT'
 # One startup-only private fixture. The driver stops before its single Up.
 $probeOut=Join-Path $out 'startup'
 & powershell.exe -NoProfile -STA -File (Join-Path $PSScriptRoot 'run_windows_focus_probe.ps1') -Exe $Exe -OutputRoot $probeOut -QualifyOnly
 $probeExit=$LASTEXITCODE
 $resultPath=Join-Path $probeOut 'case/result.json'
 if(-not(Test-Path $resultPath)){throw 'StartupQualificationResultMissing'}
 $r=Get-Content $resultPath -Raw|ConvertFrom-Json
 $report.child_observer=$r.child_observer
 if($r.root_ownership -eq 'VERIFIED'){$report.ownership='VERIFIED'}
 if($r.process_exit -eq 'VERIFIED' -and $r.terminal_trace -eq 'VERIFIED' -and $r.temp_removed -eq 'VERIFIED' -and $r.unwatch -eq 'VERIFIED'){$report.teardown='VERIFIED'}
 $profile=Join-Path $probeOut 'case/profile'
 $lib=Get-Content (Join-Path $profile 'library.json') -Raw|ConvertFrom-Json
 if(@($lib.apps).Count -ne 3 -or @($lib.apps|Where-Object{@($_.targets.PSObject.Properties).Count -ne 0}).Count -ne 0){throw 'PrivateFixtureTargetsInvalid'}
 if($lib.audio.musicEnabled -or $lib.audio.uiClicksEnabled){throw 'PrivateAudioNotDisabled'}
 if($r.capability -ne 'QualificationNoInput' -or $r.action_result -ne 'NO_INPUT' -or $r.original_up -ne 'not-run'){throw 'QualificationSentInputOrFailedBeforeNoInputBoundary'}
 if(@(Get-Content (Join-Path $probeOut 'case/focus-diag.log')|Where-Object{$_ -match 'source=hook |event=hardware '}).Count -ne 0){throw 'QualificationUnexpectedNavigationEvent'}
 $report.privacy='VERIFIED_INERT_PRIVATE_FIXTURE_NO_INPUT'
 if($probeExit -ne 0 -or $r.instrumentation -ne 'AVAILABLE' -or $report.ownership -ne 'VERIFIED' -or $report.teardown -ne 'VERIFIED' -or $r.terminal_dispatches -ne 0 -or $r.child_observer -ne 'ATTACHED' -or $r.child_observer_errors -ne 0){throw 'StartupInstrumentationOwnershipOrTeardownUnqualified'}
 # Child observer and confirm tokens have been locally reviewed/tested, but
 # no app-level message hook can identify the reason an engine accessibility
 # action was issued. Do not infer that origin from sequence or timestamps.
 $report.blockers+=@('Existing smoke includes capture and synthetic launch phases; it cannot run unchanged under this capture-free no-launch scope.')
}catch{
 $report.blockers+=@(('QualificationFailure: '+$_.Exception.GetType().Name),('Code: '+($_.Exception.Message -replace '[^A-Za-z0-9_: -]','').Substring(0,[Math]::Min(140,($_.Exception.Message -replace '[^A-Za-z0-9_: -]','').Length))))
}finally{
 $report|ConvertTo-Json -Depth 8|Set-Content -Encoding UTF8 (Join-Path $out 'qualification.json')
 if($env:GITHUB_OUTPUT){'qualified=false'|Out-File -Append -Encoding UTF8 $env:GITHUB_OUTPUT}
}
$report|ConvertTo-Json -Depth 8
exit 3
