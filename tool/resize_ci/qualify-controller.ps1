$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'lifecycle.ps1')
Add-Type -Path (Join-Path $PSScriptRoot 'OwnedClient.cs')
$out=Join-Path $env:RUNNER_TEMP 'resize-stage2';New-Item -ItemType Directory $out|Out-Null
'Qualification only; matched resize trials disabled; pixels none'|Set-Content (Join-Path $out 'bootstrap.log')
& (Join-Path $PSScriptRoot 'test_policy.ps1')|Tee-Object (Join-Path $out 'policy.log')
& (Join-Path $PSScriptRoot 'test_lifecycle.ps1')|Tee-Object (Join-Path $out 'lifecycle-tests.log')
$main='bd846364d26aabac5d6c3720025abfe2a4ebbddd';$pr='eaa52175250783057b4069a32e9f6bfd76192a2b'
# Complementary ABBA blocks. These are lifecycle qualifications, not resize trials.
$cases=@(@($main,'0',$false),@($pr,'1',$true),@($pr,'0',$false),@($main,'1',$true),@($main,'0',$true),@($pr,'1',$false),@($pr,'0',$true),@($main,'1',$false))
$bundles=@{}
foreach($rev in @($main,$pr)){
 $release=Join-Path $env:RUNNER_TEMP "resize-archive-$rev/build/windows/x64/runner/Release"
 $bundles[$rev]=@(Get-ChildItem $release -File -Recurse|Sort-Object FullName|ForEach-Object{@{path=$_.FullName;sha256=(Get-FileHash $_.FullName).Hash}})
}
$bundles|ConvertTo-Json -Depth 6|Set-Content (Join-Path $out 'frozen-bundle-hashes.json')
$i=0
foreach($spec in $cases){
 $case=Join-Path $out ('case-'+$i);New-Item -ItemType Directory $case|Out-Null
 $rev=$spec[0];$exe=Join-Path $env:RUNNER_TEMP "resize-archive-$rev/build/windows/x64/runner/Release/homedeck.exe"
 $build=Get-Content (Join-Path $env:RUNNER_TEMP "resize-stage1/$rev/qualification.json") -Raw|ConvertFrom-Json
 if($build.revision -ne $rev -or (Get-FileHash $exe).Hash -ne $build.exe_sha256){throw 'Stage 1 build qualification mismatch'}
 $nonce=[guid]::NewGuid().ToString('N')
 @{output=$case;revision=$rev;exe=$exe;exe_hash=$build.exe_sha256;mode=$spec[1];recent=$spec[2];nonce=$nonce;bundle=$bundles[$rev]}|ConvertTo-Json|Set-Content (Join-Path $case 'case.json')
 $info=New-Object Diagnostics.ProcessStartInfo;$info.FileName=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe';$info.UseShellExecute=$false;$info.CreateNoWindow=$true
 Set-IsolatedChildEnvironment $info
 $scriptFile=Join-Path $PSScriptRoot 'qualify-case.ps1';$configFile=Join-Path $case 'case.json'
 foreach($path in @($scriptFile,$configFile)){if($path.Contains('"')){throw 'Unsupported quote'}}
 $info.Arguments='-NoProfile -STA -File "'+$scriptFile+'" -CaseFile "'+$configFile+'"'
 $environment=(@($info.EnvironmentVariables.Keys|Sort-Object|ForEach-Object{$_+'='+$info.EnvironmentVariables[$_]}) -join "`0")+"`0`0"
 $client=$null;$jobEmpty=$false
 try{
  $client=[OwnedClient]::Start($info.FileName,$info.Arguments,$environment)
  if(-not $client.Wait(75000)){throw 'Qualification client deadline'}
  if($client.ExitCode -ne 0){throw 'Qualification client failed'}
 }finally{
  if($client){$jobEmpty=$client.StopAndDrain(5000);$client.Dispose()}
  @{job_empty=$jobEmpty;matched_trials=$false;pixels='none'}|ConvertTo-Json|Set-Content (Join-Path $case 'supervisor.json')
  # The job owns the entire creation lineage before worker execution begins.
  # Only verified zero active processes permits marker-qualified profile cleanup.
  $profile=Join-Path $env:APPDATA 'Horton Press\HomeDeck';$marker=Join-Path $profile '.resize-qualification-owned'
  if($jobEmpty -and (Test-Path $marker) -and (Get-Content $marker -Raw) -eq $nonce){Remove-Item -LiteralPath $profile -Recurse -Force}
  if(-not $jobEmpty){throw 'Unverified job teardown'}
 }
 $result=Get-Content (Join-Path $case 'result.json') -Raw|ConvertFrom-Json
 if($result.status -ne 'qualified-lifecycle-only' -or -not $result.trace_complete -or $result.profile_cleanup -ne 'verified-marker-owned'){throw 'Qualification incomplete'}
 $i++
}
