$ErrorActionPreference='Stop'
$zipExpected='1e2a0921aa2634b398b6a9e1ab51628c54fe012cae820a906d1815301470a14e'
$manifestExpected='b762ae1df950829a0994004747e073044cc4c589665b1e27a9fade91a3d4bcce'
$transportExpected='8ce627c53a13ea25d91ed2907f83b9069388f59e0f66d03d23fb327aa3aea40d'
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
$root=Join-Path $env:RUNNER_TEMP "m60-sta-trace-v2-validation-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"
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
 $zip=Join-Path $PSScriptRoot 'm60-sta-acquisition-trace-v2.zip'
 if(!(Exact (Hash $zip) $zipExpected)){throw 'Exact accepted ZIP transport differs'}
 Copy-Item -LiteralPath $zip -Destination (Join-Path $root 'm60-sta-acquisition-trace-v2.zip')
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $archive=[IO.Compression.ZipFile]::OpenRead($zip)
 try{
  $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach($e in $archive.Entries){$n=$e.FullName;if(!$names.Add($n) -or $n.Contains('\') -or [IO.Path]::IsPathRooted($n) -or $n -match '(^|/)\.\.(/|$)|[:\x00-\x1f]'){throw 'Unsafe ZIP entry'}}
  if($names.Count -ne 42){throw 'Exact42 packet entries required'}
 }finally{$archive.Dispose()}
 $extracted=Join-Path $root 'packet';[IO.Compression.ZipFile]::ExtractToDirectory($zip,$extracted)
 $outerCount=Verify-Inventory $extracted 'TRANSPORT-MANIFEST.json' $transportExpected
 $kit=Join-Path $extracted 'kit';$kitCount=Verify-Inventory $kit 'MANIFEST.json' $manifestExpected
 Get-ChildItem -LiteralPath $extracted -Recurse -File|ForEach-Object {$_.IsReadOnly=$true}
 Save (Join-Path $root 'PACKET-VERIFIED-BEFORE.json') @{zipSha256=(Hash $zip);transportManifestSha256=$transportExpected;kitManifestSha256=$manifestExpected;outerPayloadFiles=$outerCount;kitPayloadFiles=$kitCount;exactInventory=$true}

 $dependencyZip=Join-Path $PSScriptRoot 'dependencies.zip'
 if(!(Exact (Hash $dependencyZip) '1d9f5da8171bfee8370d6ebc1ff2afa65424514a82dedc54d9e3e6f1fbe2fd08')){throw 'Immutable dependency transport differs'}
 Copy-Item -LiteralPath $dependencyZip -Destination (Join-Path $root 'dependencies.zip')
 $depRoot=Join-Path $root 'dependencies';[IO.Compression.ZipFile]::ExtractToDirectory($dependencyZip,$depRoot)
 $depCount=Verify-Inventory $depRoot 'DEPENDENCIES.json' 'b0e32d55e015bc99fa57c32c3e13bbc9790f289e7b16d5535fba1e236c827de2'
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
 if(!(Exact $proof.scope 'TRACE_OVERLAY_WINDOWS_MANAGED_VALIDATION_ONLY') -or !(Exact $proof.manifestSha256 $manifestExpected) -or $proof.bitness -ne 64 -or !$proof.powershell.StartsWith('5.1.') -or @($proof.parses).Count -ne 10 -or @($proof.parses|Where-Object errors -ne 0).Count){throw 'Official validation record incomplete/wrong'}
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
 $result.status='EXACT_TRACE_V2_WINDOWS_VALIDATOR_AND_100_MANAGED_CONTROLS_ONLY';$result.officialValidationSha256=Hash $proofFile;$result.controlsSha256=Hash (Join-Path $output 'EQUIVALENCE.json');$result.waitCasesSha256=Hash (Join-Path $output 'WAIT-REGRESSIONS.json');$result.controlCount=100;$result.parseCount=10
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
