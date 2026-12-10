$ErrorActionPreference='Stop'
$zipExpected='bcb94c695d514b8d91dae6452edfa1302746cd62cf818351fb239e50a628ef61'
$manifestExpected='e5049fe1d1e250db35bf8695d7b45645cb592613922b4a47d5e35bb645f401d5'
$transportExpected='68021531caeb995fac3664f53b814d6f1caaff12bf105eb7e03b9b9ccb98c2ec'
function Hash($Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Save($Path,$Data){[IO.File]::WriteAllText($Path,($Data|ConvertTo-Json -Depth 32),[Text.UTF8Encoding]::new($false))}
function Exact($A,$B){return ($A -is [string] -and $B -is [string] -and [string]::Equals($A,$B,[StringComparison]::Ordinal))}
function Require-False($Value){if($Value -isnot [bool] -or $Value -ne $false){throw 'Missing/malformed no-native/no-child scope flag'}}
function Verify-Inventory($Directory,$Name,$Expected){
 if(!(Exact (Hash (Join-Path $Directory $Name)) $Expected)){throw 'External inventory identity differs'}
 $m=Get-Content -LiteralPath (Join-Path $Directory $Name) -Raw|ConvertFrom-Json
 $actual=@(Get-ChildItem -LiteralPath $Directory -Recurse -File -Force|ForEach-Object {$_.FullName.Substring($Directory.Length+1).Replace('\','/')}|Where-Object {$_ -cne $Name})
 if(Compare-Object @($actual|Sort-Object) @($m.files.path|Sort-Object)){throw 'Extra/missing packet entry'}
 foreach($f in $m.files){
  if($f.path -isnot [string] -or [IO.Path]::IsPathRooted($f.path) -or $f.path -match '(^|[/\\])\.\.([/\\]|$)'){throw 'Unsafe source inventory path'}
  $p=Join-Path $Directory $f.path
  if((Get-Item -LiteralPath $p).Length -ne $f.bytes -or !(Exact (Hash $p) $f.sha256)){throw "Source bytes differ: $($f.path)"}
 }
 return @($m.files).Count
}
$root=Join-Path $env:RUNNER_TEMP "m60-empty-lookup-v2-validation-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"
if(Test-Path -LiteralPath $root){throw 'Never reuse validation evidence'}
[void](New-Item -ItemType Directory -Path $root)
"M60_ARTIFACT_ROOT=$root"|Out-File -LiteralPath $env:GITHUB_ENV -Encoding utf8 -Append
$result=@{scope='HOSTED_EXACT_TRACE_VALIDATOR_ONLY_NO_CHILD_HOST_NATIVE_OR_PRODUCT';status='UNVERIFIED';runId=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;zipSha256=$zipExpected;manifestSha256=$manifestExpected;childDiagnosticStarted=$false;nativeHandleObservation=$false;uiaInvoked=$false;productRun=$false;packetEdited=$false}
$transcriptStarted=$false;$failed=$true
try{
 Start-Transcript -LiteralPath (Join-Path $root 'adapter-transcript.txt') -ErrorAction Stop|Out-Null;$transcriptStarted=$true
 if($env:OS -ne 'Windows_NT' -or $PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1 -or [IntPtr]::Size -ne 8){throw 'Windows PowerShell5.1 Desktop x64 required'}
 $shell=Join-Path $PSHOME 'powershell.exe'
 $framework=Join-Path ([Environment]::GetFolderPath('Windows')) 'Microsoft.NET/Framework64/v4.0.30319'
 $csc=Join-Path $framework 'csc.exe'
 $compiler=@{scope='AVAILABLE_RUNTIME_COMPILER_FILE_IDENTITY_NOT_PROCESS_TRACE';path=$csc;exists=(Test-Path -LiteralPath $csc)}
 if($compiler.exists){$compiler.sha256=Hash $csc;$compiler.version=(Get-Item -LiteralPath $csc).VersionInfo.FileVersion}
 Save (Join-Path $root 'RUNNER-IDENTITY.json') @{os=[Environment]::OSVersion.VersionString;powershell=$PSVersionTable.PSVersion.ToString();edition=$PSVersionTable.PSEdition;bits=([IntPtr]::Size*8);clr=[Environment]::Version.ToString();shell=$shell;shellSha256=(Hash $shell);imageOS=$env:ImageOS;imageVersion=$env:ImageVersion;compiler=$compiler;repository=$env:GITHUB_REPOSITORY;workflowRef=$env:GITHUB_WORKFLOW_REF;sha=$env:GITHUB_SHA;run=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT}
 $zip=Join-Path $PSScriptRoot 'm60-empty-lookup-trace-v2.zip'
 if(!(Exact (Hash $zip) $zipExpected)){throw 'Exact accepted ZIP transport differs'}
 Copy-Item -LiteralPath $zip -Destination (Join-Path $root 'm60-empty-lookup-trace-v2.zip')
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $archive=[IO.Compression.ZipFile]::OpenRead($zip)
 try{
  $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach($e in $archive.Entries){$n=$e.FullName;if(!$names.Add($n) -or $n.Contains('\') -or [IO.Path]::IsPathRooted($n) -or $n -match '(^|/)\.\.(/|$)|[:\x00-\x1f]'){throw 'Unsafe ZIP entry'}}
  if($names.Count -ne 56){throw 'Exact56 packet entries required'}
 }finally{$archive.Dispose()}
 $extracted=Join-Path $root 'packet';[IO.Compression.ZipFile]::ExtractToDirectory($zip,$extracted)
 $outerCount=Verify-Inventory $extracted 'TRANSPORT-MANIFEST.json' $transportExpected
 $kit=Join-Path $extracted 'kit';$kitCount=Verify-Inventory $kit 'MANIFEST.json' $manifestExpected
 Get-ChildItem -LiteralPath $extracted -Recurse -File|ForEach-Object {$_.IsReadOnly=$true}
 Save (Join-Path $root 'PACKET-VERIFIED-BEFORE.json') @{zipSha256=(Hash $zip);transportManifestSha256=$transportExpected;kitManifestSha256=$manifestExpected;outerPayloadFiles=$outerCount;kitPayloadFiles=$kitCount;exactInventory=$true}

 $dependencyZip=Join-Path $PSScriptRoot 'dependencies.zip'
 if(!(Exact (Hash $dependencyZip) '13a13f50e19e6ae745f1b20e1d194a68e6f3fc497a80e893cb845681e0c7731c')){throw 'Immutable dependency transport differs'}
 Copy-Item -LiteralPath $dependencyZip -Destination (Join-Path $root 'dependencies.zip')
 $depRoot=Join-Path $root 'dependencies';[IO.Compression.ZipFile]::ExtractToDirectory($dependencyZip,$depRoot)
 $depCount=Verify-Inventory $depRoot 'DEPENDENCIES.json' 'd05f1212221818b3acc355bec5cc2d5ea70e55fbfb6d8df868956b5acdc6119f'
 $baseRoot=Join-Path $depRoot 'base-source'
 $null=Verify-Inventory $baseRoot 'MANIFEST.json' 'e9f062c5a7d43f61dd449b3fb9781ffc51b021b8bf3b13d26b707b5e30a65fb6'
 $compileRoot=Join-Path $depRoot 'compiled';$baseProof=Join-Path $compileRoot 'COMPILE-PROOF.json'
 if(!(Exact (Hash $baseProof) '40380aa0fa9af76da3e87afe11efa3aa855483bc2261da7f15bb11608cfa9c69')){throw 'Genuine base compile proof differs'}
 $bp=Get-Content -LiteralPath $baseProof -Raw|ConvertFrom-Json
 foreach($f in $bp.files){if(!(Exact (Hash (Join-Path $compileRoot $f.path)) $f.sha256)){throw 'Bound compiled bytes differ'}}
 Get-ChildItem -LiteralPath $depRoot -Recurse -File|ForEach-Object {$_.IsReadOnly=$true}
 Save (Join-Path $root 'DEPENDENCIES-VERIFIED.json') @{scope='HASH_ONLY_NEVER_LOADED_OR_EXECUTED';count=$depCount;zipSha256=(Hash $dependencyZip);baseProofSha256=(Hash $baseProof);nativeSourceOrBinaryLoaded=$false}
 $output=(New-Item -ItemType Directory -Path (Join-Path $root 'validation')).FullName
 $entry=Join-Path $kit 'Validate-Only.ps1'
 Save (Join-Path $root 'ENTRY-INVOCATION.json') @{filePath=$shell;arguments=@('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',$entry,'-EvidenceRoot',$output,'-ExpectedManifestSha256',$manifestExpected);entrySha256=(Hash $entry);note='Only exact validation entry; Run-OneContext, Invoke-ReviewedCase and Measure-OwnedHost are never invoked'}
 $result.startTick=[Diagnostics.Stopwatch]::GetTimestamp();$result.frequency=[Diagnostics.Stopwatch]::Frequency
 # Direct synchronous native-shell invocation avoids Start-Process object ExitCode
 # acquisition. Continue applies only to parent stream transport, not sealed code.
 $savedPreference=$ErrorActionPreference
 try{
  $ErrorActionPreference='Continue'
  & $shell -NoProfile -STA -ExecutionPolicy Bypass -File $entry -EvidenceRoot $output -ExpectedManifestSha256 $manifestExpected 1> (Join-Path $root 'validation.stdout.txt') 2> (Join-Path $root 'validation.stderr.txt')
  $result.observedEntryExitCode=$LASTEXITCODE
 }finally{$ErrorActionPreference=$savedPreference}
 $result.returnTick=[Diagnostics.Stopwatch]::GetTimestamp()
 $null=Verify-Inventory $extracted 'TRANSPORT-MANIFEST.json' $transportExpected
 $null=Verify-Inventory $kit 'MANIFEST.json' $manifestExpected
 Save (Join-Path $root 'PACKET-VERIFIED-AFTER.json') @{allBytesUnchanged=$true;kitManifestSha256=$manifestExpected;transportManifestSha256=$transportExpected}
 if($result.observedEntryExitCode -isnot [int] -or $result.observedEntryExitCode -ne 0){$result.status='RAW_VALIDATION_FAILURE_OR_EXIT_MISSING';throw 'Exact validator failed or native exit unavailable; never retry or edit'}
 $proofFile=Join-Path $output 'VALIDATION.json'
 if(!(Test-Path -LiteralPath $proofFile)){throw 'Official validator record missing; exit0 is insufficient'}
 $proof=Get-Content -LiteralPath $proofFile -Raw|ConvertFrom-Json
 if(!(Exact $proof.scope 'EMPTY_LOOKUP_TRACE_WINDOWS_MANAGED_VALIDATION_ONLY') -or !(Exact $proof.manifestSha256 $manifestExpected) -or $proof.bitness -ne 64 -or !$proof.powershell.StartsWith('5.1.') -or @($proof.parses).Count -ne 14 -or @($proof.parses|Where-Object errors -ne 0).Count){throw 'Official validation record incomplete/wrong'}
 foreach($key in 'hostOrChildStarted','nativeMethodCalled'){Require-False $proof.$key}
 $controls=Get-Content -LiteralPath (Join-Path $output 'EQUIVALENCE.json') -Raw|ConvertFrom-Json
 if($controls.passed -ne 100 -or @($controls.cases).Count -ne 100){throw 'Declared100 controls missing'}
 foreach($row in $controls.cases){if($row.passed -isnot [bool] -or !$row.passed){throw 'Control failed or malformed'}}
 Require-False $controls.hostOrChildStarted;Require-False $controls.nativeMethodCalled
 $waits=Get-Content -LiteralPath (Join-Path $output 'WAIT-REGRESSIONS.json') -Raw|ConvertFrom-Json
 Require-False $waits.hostOrChildStarted;Require-False $waits.nativeMethodCalled
 $replays=@($waits.cases|Where-Object case -like 'reviewer-*')
 if($replays.Count -ne 6){throw 'Six reviewer replays missing'}
 foreach($case in $replays){if($case.v1Complete -ne $true -or $case.v2.exitCode -ne $(if($case.case -ceq 'reviewer-success'){0}else{1})){throw 'Reviewer replay differs'}}

 $lookup=Get-Content -LiteralPath (Join-Path $output 'LOOKUP-CONTROLS.json') -Raw|ConvertFrom-Json
 if($lookup.passed -ne 60 -or @($lookup.cases).Count -ne 60 -or $proof.lookupControlCount -ne 60){throw 'Declared60 lookup controls missing'}
 foreach($case in $lookup.cases){if($case.passed -isnot [bool] -or !$case.passed){throw 'Lookup control failed/malformed'}}
 Require-False $lookup.nativeCalled;Require-False $lookup.hostOrChildStarted
 $mixed=Get-Content -LiteralPath (Join-Path $output 'MIXED-BOUNDARY.json') -Raw|ConvertFrom-Json
 Require-False $mixed.nativeCalled;Require-False $mixed.hostOrChildStarted
 $exact=@($mixed.cases|Where-Object case -ceq 'exact-reviewer-mixed-boundary')
 if($exact.Count -ne 1 -or @($exact[0].v1.uia).Count -ne 65 -or @($exact[0].v2.uia).Count -ne 64 -or $exact[0].v1.walkerCalls -ne 127 -or $exact[0].v2.walkerCalls -ne 127 -or $exact[0].v2NativeStubCalls -ne 1 -or $exact[0].failureSticky -isnot [bool] -or !$exact[0].failureSticky){throw 'Actual mixed boundary replay missing/wrong'}
 $result.lookupControlsSha256=Hash (Join-Path $output 'LOOKUP-CONTROLS.json');$result.boundarySha256=Hash (Join-Path $output 'MIXED-BOUNDARY.json')
 $result.status='EXACT_LOOKUP_V2_WINDOWS_VALIDATOR_AND_160_MANAGED_CONTROLS_ONLY';$result.officialValidationSha256=Hash $proofFile;$result.controlsSha256=Hash (Join-Path $output 'EQUIVALENCE.json');$result.waitCasesSha256=Hash (Join-Path $output 'WAIT-REGRESSIONS.json');$result.controlCount=160;$result.parseCount=14
 $failed=$false
}catch{
 $result.error="$_";if(Exact $result.status 'UNVERIFIED'){$result.status='FAILED_OR_MISSING_VALIDATION_EVIDENCE'}
 $_|Format-List * -Force|Out-File -LiteralPath (Join-Path $root 'adapter-error.txt') -Encoding utf8
}finally{
 Save (Join-Path $root 'ADAPTER-RESULT.json') $result
 if($transcriptStarted){Stop-Transcript|Out-Null}
 $entries=@(Get-ChildItem -LiteralPath $root -Recurse -File -Force|Where-Object Name -cne 'EXTERNAL-ARTIFACT-MANIFEST.json'|ForEach-Object {@{path=$_.FullName.Substring($root.Length+1).Replace('\','/');bytes=$_.Length;sha256=(Hash $_.FullName)}})
 Save (Join-Path $root 'EXTERNAL-ARTIFACT-MANIFEST.json') @{scope='HOSTED_EXACT_TRACE_MANAGED_VALIDATION_ONLY';run=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;files=$entries;childDiagnosticStarted=$false;nativeHandleObservation=$false;productRun=$false;uiaInvoked=$false}
}
if($failed){exit 1}
