$ErrorActionPreference='Stop'
$zipExpected='c0aa231d6d11a273179048835063ed0907df08bf197841e2f6b7688d789ab48c'
$manifestExpected='0cfc98010066416ca82353b7388a6e26931507194f2d1bd2581cf3829c237796'
$transportExpected='8ae62b618b8702a4337cf80c8ec320e60be12b763956282381f95299f8be0669'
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
$root=Join-Path $env:RUNNER_TEMP "m60-acq-v3-validation-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"
if(Test-Path -LiteralPath $root){throw 'Never reuse validation evidence'}
[void](New-Item -ItemType Directory -Path $root)
"M60_ARTIFACT_ROOT=$root"|Out-File -LiteralPath $env:GITHUB_ENV -Encoding utf8 -Append
$result=@{scope='HOSTED_EXACT_VALIDATOR_ONLY_NO_BENIGN_CHILD_NATIVE_OR_PRODUCT';status='UNVERIFIED';runId=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;zipSha256=$zipExpected;manifestSha256=$manifestExpected;childDiagnosticStarted=$false;nativeHandleObservation=$false;uiaInvoked=$false;productRun=$false;packetEdited=$false}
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
 $zip=Join-Path $PSScriptRoot 'm60-acquisition-only-v3.zip'
 if(!(Exact (Hash $zip) $zipExpected)){throw 'Exact accepted ZIP transport differs'}
 Copy-Item -LiteralPath $zip -Destination (Join-Path $root 'm60-acquisition-only-v3.zip')
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $archive=[IO.Compression.ZipFile]::OpenRead($zip)
 try{
  $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach($e in $archive.Entries){$n=$e.FullName;if(!$names.Add($n) -or $n.Contains('\') -or [IO.Path]::IsPathRooted($n) -or $n -match '(^|/)\.\.(/|$)|[:\x00-\x1f]'){throw 'Unsafe ZIP entry'}}
  if($names.Count -ne 47){throw 'Exact47 packet entries required'}
 }finally{$archive.Dispose()}
 $extracted=Join-Path $root 'packet';[IO.Compression.ZipFile]::ExtractToDirectory($zip,$extracted)
 $outerCount=Verify-Inventory $extracted 'TRANSPORT-MANIFEST.json' $transportExpected
 $kit=Join-Path $extracted 'kit';$kitCount=Verify-Inventory $kit 'MANIFEST.json' $manifestExpected
 Get-ChildItem -LiteralPath $extracted -Recurse -File|ForEach-Object {$_.IsReadOnly=$true}
 Save (Join-Path $root 'PACKET-VERIFIED-BEFORE.json') @{zipSha256=(Hash $zip);transportManifestSha256=$transportExpected;kitManifestSha256=$manifestExpected;outerPayloadFiles=$outerCount;kitPayloadFiles=$kitCount;exactInventory=$true}
 $output=(New-Item -ItemType Directory -Path (Join-Path $root 'validation')).FullName
 $entry=Join-Path $kit 'Validate-Only.ps1'
 Save (Join-Path $root 'ENTRY-INVOCATION.json') @{filePath=$shell;arguments=@('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',$entry,'-EvidenceRoot',$output,'-ExpectedManifestSha256',$manifestExpected);entrySha256=(Hash $entry);note='Only exact validation entry; Run-AcquisitionOnly and Child are never invoked'}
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
 if(!(Exact $proof.scope 'WINDOWS_MANAGED_COMPILATION_AND_PURE_CONTROLS_ONLY') -or !(Exact $proof.packetManifestSha256 $manifestExpected) -or $proof.bitness -ne 64 -or @($proof.parses).Count -ne 7 -or @($proof.parses|Where-Object errors -ne 0).Count){throw 'Official validation record incomplete/wrong'}
 foreach($key in 'childLaunched','nativeMethodCalled','productRun','uiaInvoked'){Require-False $proof.$key}
 $controls=Get-Content -LiteralPath (Join-Path $output 'PURE-CONTROLS.json') -Raw|ConvertFrom-Json
 if($controls.passed -ne 211 -or @($controls.rows).Count -ne 211){throw 'Declared211 controls missing'}
 foreach($row in $controls.rows){if($row.passed -isnot [bool] -or !$row.passed){throw 'Control failed or malformed'}}
 Require-False $controls.childLaunched;Require-False $controls.nativeMethodCalled
 $labels=Get-Content -LiteralPath (Join-Path $output 'LABEL-CASES.json') -Raw|ConvertFrom-Json
 if(@($labels.cases).Count -ne 53){throw 'Raw53 label scenarios missing'}
 $replays=@($labels.cases|Where-Object scope -ceq 'EXACT_V2_HELPERS_AND_ACTUAL_V3_DECISION_SYNTHETIC_INPUT')
 if($replays.Count -ne 6){throw 'Six exact reviewer replays missing'}
 foreach($case in $replays){if($case.v2.exitCode -ne 0 -or $case.v3.exitCode -ne 1){throw 'Reviewer replay differs'}}
 Require-False $labels.childLaunched;Require-False $labels.nativeMethodCalled
 $result.status='EXACT_V3_WINDOWS_VALIDATOR_AND_211_MANAGED_CONTROLS_ONLY';$result.officialValidationSha256=Hash $proofFile;$result.controlsSha256=Hash (Join-Path $output 'PURE-CONTROLS.json');$result.labelCasesSha256=Hash (Join-Path $output 'LABEL-CASES.json');$result.controlCount=211;$result.parseCount=7
 $failed=$false
}catch{
 $result.error="$_";if(Exact $result.status 'UNVERIFIED'){$result.status='FAILED_OR_MISSING_VALIDATION_EVIDENCE'}
 $_|Format-List * -Force|Out-File -LiteralPath (Join-Path $root 'adapter-error.txt') -Encoding utf8
}finally{
 Save (Join-Path $root 'ADAPTER-RESULT.json') $result
 if($transcriptStarted){Stop-Transcript|Out-Null}
 $entries=@(Get-ChildItem -LiteralPath $root -Recurse -File -Force|Where-Object Name -cne 'EXTERNAL-ARTIFACT-MANIFEST.json'|ForEach-Object {@{path=$_.FullName.Substring($root.Length+1).Replace('\','/');bytes=$_.Length;sha256=(Hash $_.FullName)}})
 Save (Join-Path $root 'EXTERNAL-ARTIFACT-MANIFEST.json') @{scope='HOSTED_EXACT_ACQUISITION_VALIDATION_ONLY';run=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;files=$entries;childDiagnosticStarted=$false;nativeHandleObservation=$false;productRun=$false;uiaInvoked=$false}
}
if($failed){exit 1}
