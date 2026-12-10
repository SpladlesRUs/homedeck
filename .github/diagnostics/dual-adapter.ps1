$ErrorActionPreference='Stop'
$zipPin='4bdb0f07460d8232c6697d333494200068a57ee05e51c35b8b6e77f1f70bf443'
$outerPin='525841870da4d38a899e950840e950c9040c45ef563e676c7c7373cf6b2283a8'
$hostPin='ed5f9a935db49084529b08d47e0797628414aaacdae71caf8d513e45c4ec4a70'
$lookupPin='47ecbfd7ab33fdcad3eb045adb08502e88ed7986a77c6284e5368be360cad307'
function Hash($Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Save($Path,$Data){[IO.File]::WriteAllText($Path,($Data|ConvertTo-Json -Depth 40),[Text.UTF8Encoding]::new($false))}
function Same($A,$B){return ($A -is [string] -and $B -is [string] -and [string]::Equals($A,$B,[StringComparison]::Ordinal))}
function Need-False($V){if($V -isnot [bool] -or $V){throw 'Required false scope flag missing/malformed'}}
function Inventory($Directory,$Name,$Pin){
 if(!(Same (Hash (Join-Path $Directory $Name)) $Pin)){throw 'Exact source/dependency manifest differs'}
 $m=Get-Content -LiteralPath (Join-Path $Directory $Name) -Raw|ConvertFrom-Json
 $actual=@(Get-ChildItem -LiteralPath $Directory -Recurse -File -Force|ForEach-Object {$_.FullName.Substring($Directory.Length+1).Replace('\','/')}|Where-Object {$_ -cne $Name})
 if(Compare-Object @($actual|Sort-Object) @($m.files.path|Sort-Object)){throw 'Extra/missing inventory entry'}
 foreach($f in $m.files){
  if($f.path -isnot [string] -or [IO.Path]::IsPathRooted($f.path) -or $f.path -match '(^|[/\\])\.\.([/\\]|$)'){throw 'Unsafe inventory path'}
  $p=Join-Path $Directory $f.path
  if((Get-Item -LiteralPath $p).Length -ne $f.bytes -or !(Same (Hash $p) $f.sha256)){throw "Inventory bytes differ: $($f.path)"}
 }
 return @($m.files).Count
}
$root=Join-Path $env:RUNNER_TEMP "m60-manifest-schema-v2-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"
if(Test-Path -LiteralPath $root){throw 'Never reuse hosted evidence root'}
[void](New-Item -ItemType Directory -Path $root)
"M60_ARTIFACT_ROOT=$root"|Out-File -LiteralPath $env:GITHUB_ENV -Encoding utf8 -Append
$result=@{scope='EXACT_HOST_COMPILE_PE_RESOURCES_AND_MANAGED_METADATA_ONLY';status='UNVERIFIED';runId=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;hostStarted=$false;diagnosticChildStarted=$false;uiaTargetQueried=$false;productRun=$false;deviceActivity=$false;packetEdited=$false;phases=@();frequency=[Diagnostics.Stopwatch]::Frequency}
$failed=$true;$started=$false
function Phase($Label,$Program,[string[]]$Arguments){
 $row=@{phase=$Label;program=$Program;arguments=$Arguments;start=[Diagnostics.Stopwatch]::GetTimestamp();exit=$null}
 $saved=$ErrorActionPreference
 try{
  $ErrorActionPreference='Continue'
  & $Program @Arguments 1> (Join-Path $root ($Label+'.stdout.txt')) 2> (Join-Path $root ($Label+'.stderr.txt'))
  $row.exit=$LASTEXITCODE
 }finally{$ErrorActionPreference=$saved;$row.return=[Diagnostics.Stopwatch]::GetTimestamp();$result.phases+=@($row);Save (Join-Path $root 'PHASES.json') $result.phases}
 if($row.exit -isnot [int] -or $row.exit -ne 0){$result.failedPhase=$Label;throw "Raw phase failure/missing exit: $Label"}
}
try{
 Start-Transcript -LiteralPath (Join-Path $root 'adapter-transcript.txt')|Out-Null;$started=$true
 if($env:OS -ne 'Windows_NT' -or $PSVersionTable.PSEdition -ne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1 -or [IntPtr]::Size -ne 8){throw 'Windows5.1 x64 required'}
 $shell=Join-Path $PSHOME 'powershell.exe';$python=(Get-Command python.exe -ErrorAction Stop).Source;$cmake=(Get-Command cmake.exe -ErrorAction Stop).Source
 $cmakeVersion=(& $cmake --version|Out-String);if($LASTEXITCODE -ne 0 -or $cmakeVersion -notmatch 'cmake version ([0-9]+\.[0-9]+\.[0-9]+)' -or [version]$Matches[1] -lt [version]'3.20.0'){throw 'Existing CMake>=3.20 required'}
 $pythonVersion=(& $python --version|Out-String);if($LASTEXITCODE -ne 0){throw 'Existing Python unavailable; no installs'}
 $vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
 $vsText=(& $vswhere -latest -products '*' -version '[17.0,18.0)' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -format json|Out-String)
 if($LASTEXITCODE -ne 0 -or !@($vsText|ConvertFrom-Json).Count){throw 'Existing VS2022 x64 tools required'}
 $vsText|Out-File -LiteralPath (Join-Path $root 'vs2022-installed.json') -Encoding utf8
 $cmakeVersion|Out-File -LiteralPath (Join-Path $root 'cmake-version.txt') -Encoding utf8
 Save (Join-Path $root 'RUNNER-IDENTITY.json') @{powershell=$PSVersionTable.PSVersion.ToString();edition=$PSVersionTable.PSEdition;bits=64;clr=[Environment]::Version.ToString();windows=[Environment]::OSVersion.VersionString;imageOS=$env:ImageOS;imageVersion=$env:ImageVersion;shell=$shell;shellSha256=(Hash $shell);python=$python;pythonVersion=$pythonVersion;pythonSha256=(Hash $python);cmake=$cmake;cmakeSha256=(Hash $cmake);runId=$env:GITHUB_RUN_ID;workflowSha=$env:GITHUB_SHA}
 $binding=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'SETUP-BINDING.json') -Raw|ConvertFrom-Json
 $zip=Join-Path $PSScriptRoot 'm60-manifest-schema-v2.zip';$deps=Join-Path $PSScriptRoot 'dependencies.zip'
 if(!(Same (Hash $zip) $zipPin) -or !(Same (Hash $deps) $binding.dependencyZipSha256)){throw 'Immutable transport ZIP differs'}
 Copy-Item -LiteralPath $zip -Destination (Join-Path $root 'm60-manifest-schema-v2.zip');Copy-Item -LiteralPath $deps -Destination (Join-Path $root 'dependencies.zip')
 Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'SETUP-BINDING.json') -Destination (Join-Path $root 'SETUP-BINDING.json')
 Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'CANONICAL-CONTROL-ADAPTER.diff') -Destination (Join-Path $root 'CANONICAL-CONTROL-ADAPTER.diff')
 Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'canonical-negative-controls.py') -Destination (Join-Path $root 'canonical-negative-controls.py')
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $archive=[IO.Compression.ZipFile]::OpenRead($zip)
 try{
  $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach($entry in $archive.Entries){$name=$entry.FullName;if(!$names.Add($name) -or $name.Contains('\') -or [IO.Path]::IsPathRooted($name) -or $name -match '(^|/)\.\.(/|$)|[:\x00-\x1f]'){throw 'Unsafe ZIP entry'}}
  if($names.Count -ne 274){throw 'Exact274 packet entries required'}
 }finally{$archive.Dispose()}
 $packet=Join-Path $root 'packet';$dependencyRoot=Join-Path $root 'dependencies'
 [IO.Compression.ZipFile]::ExtractToDirectory($zip,$packet);[IO.Compression.ZipFile]::ExtractToDirectory($deps,$dependencyRoot)
 $outerCount=Inventory $packet 'TRANSPORT-MANIFEST.json' $outerPin
 $hostKit=Join-Path $packet 'host-kit';$lookup=Join-Path $packet 'lookup-kit'
 $hostCount=Inventory $hostKit 'MANIFEST.json' $hostPin;$lookupCount=Inventory $lookup 'MANIFEST.json' $lookupPin
 $depCount=Inventory $dependencyRoot 'DEPENDENCIES.json' $binding.dependencyManifestSha256
 Get-ChildItem -LiteralPath $packet,$dependencyRoot -Recurse -File|ForEach-Object {$_.IsReadOnly=$true}
 Save (Join-Path $root 'PACKET-VERIFIED-BEFORE.json') @{zipSha256=$zipPin;hostManifest=$hostPin;lookupManifest=$lookupPin;outerFiles=$outerCount;hostFiles=$hostCount;lookupFiles=$lookupCount;dependencyFiles=$depCount;exactInventories=$true}
 $compile=(New-Item -ItemType Directory -Path (Join-Path $root 'compile')).FullName
 Phase 'host-compile' $shell @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',(Join-Path $hostKit 'Compile-WindowsOnly.ps1'),'-EvidenceRoot',$compile,'-Generator','Visual Studio 17 2022')
 $proofFile=Join-Path $compile 'COMPILE-PROOF.json'
 if(!(Test-Path -LiteralPath $proofFile)){throw 'Genuine fresh compile proof missing'}
 $result.compileProofSha256=Hash $proofFile
 $resourceOutput=Join-Path $root 'MANIFEST-COMPILE-VERIFICATION.json'
 Phase 'pe-verifier' $python @('-B',(Join-Path $packet 'Verify-PeManifests.py'),'--kit',$hostKit,'--compile-root',$compile,'--expected-source-manifest',$hostPin,'--output',$resourceOutput)
 if(!(Test-Path -LiteralPath $resourceOutput)){throw 'Actual new PE verification record missing'}
 $result.resourceVerificationSha256=Hash $resourceOutput
 Phase 'pe-verifier-optimized' $python @('-B','-O',(Join-Path $packet 'Verify-PeManifests.py'),'--kit',$hostKit,'--compile-root',$compile,'--expected-source-manifest',$hostPin,'--output',(Join-Path $root 'MANIFEST-COMPILE-VERIFICATION-OPTIMIZED.json'))
 $validation=(New-Item -ItemType Directory -Path (Join-Path $root 'validation')).FullName
 Phase 'lookup-validation' $shell @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',(Join-Path $lookup 'Validate-Only.ps1'),'-EvidenceRoot',$validation,'-ExpectedManifestSha256',$lookupPin)
 $validationProof=Join-Path $validation 'VALIDATION.json'
 if(!(Test-Path -LiteralPath $validationProof)){throw 'Genuine managed validation missing'}
 $vp=Get-Content -LiteralPath $validationProof -Raw|ConvertFrom-Json
 if(!(Same $vp.scope 'MANIFEST_SCHEMA_WINDOWS_MANAGED_VALIDATION_ONLY') -or !(Same $vp.manifestSha256 $lookupPin) -or $vp.lookupControlCount -ne 60 -or $vp.schemaMetadataControlCount -ne 14 -or @($vp.parses).Count -ne 16){throw 'Managed proof incomplete/wrong source'}
 Need-False $vp.hostOrChildStarted;Need-False $vp.nativeMethodCalled
 $result.validationProofSha256=Hash $validationProof
 Phase 'entry-refusals' $shell @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',(Join-Path $packet 'Entry-Refusal.Controls.ps1'),'-OutputPath',(Join-Path $root 'ENTRY-REFUSAL.json'))
 $negative=(New-Item -ItemType Directory -Path (Join-Path $root 'canonical-controls')).FullName
 $scratch=(New-Item -ItemType Directory -Path (Join-Path $root 'negative-fixtures')).FullName
 if(!(Same (Hash (Join-Path $PSScriptRoot 'canonical-negative-controls.py')) $binding.canonicalDriverSha256)){throw 'Exact canonical transport controls differ'}
 Phase 'canonical-negative-controls' $python @('-B',(Join-Path $PSScriptRoot 'canonical-negative-controls.py'),'--packet',$packet,'--old-compile',(Join-Path $dependencyRoot 'old-compile'),'--output',$negative,'--scratch',$scratch)
 $controls=Get-Content -LiteralPath (Join-Path $negative 'VERIFIER-CONTROLS.json') -Raw|ConvertFrom-Json
 if(@($controls.cases).Count -ne 64 -or @($controls.cases|Where-Object passed -ne $true).Count){throw 'Canonical semantic controls incomplete'}
 $null=Inventory $packet 'TRANSPORT-MANIFEST.json' $outerPin;$null=Inventory $hostKit 'MANIFEST.json' $hostPin;$null=Inventory $lookup 'MANIFEST.json' $lookupPin
 Save (Join-Path $root 'PACKET-VERIFIED-AFTER.json') @{allPacketBytesUnchanged=$true;hostManifest=$hostPin;lookupManifest=$lookupPin}
 $result.status='FRESH_HOST_COMPILE_PE_VERIFIED_AND_METADATA_CONTROLS_ONLY';$result.canonicalControlCount=64;$result.originalSuppliedNegativeCoverage='V1_SEALED_LOCAL60_ONLY_SYMLINK_REFUSAL_NOT_DISTINCT_BOUNDARIES';$failed=$false
}catch{
 $result.error="$_";$result.status='RAW_FAILED_OR_MISSING_STAGE_NO_RETRY'
 $_|Format-List * -Force|Out-File -LiteralPath (Join-Path $root 'adapter-error.txt') -Encoding utf8
}finally{
 Save (Join-Path $root 'ADAPTER-RESULT.json') $result
 if($started){Stop-Transcript|Out-Null}
 $files=@(Get-ChildItem -LiteralPath $root -Recurse -File -Force|Where-Object Name -cne 'EXTERNAL-ARTIFACT-MANIFEST.json'|ForEach-Object {@{path=$_.FullName.Substring($root.Length+1).Replace('\','/');bytes=$_.Length;sha256=(Hash $_.FullName)}})
 Save (Join-Path $root 'EXTERNAL-ARTIFACT-MANIFEST.json') @{scope='COMPILE_RESOURCE_METADATA_CONTROLS_ONLY';runId=$env:GITHUB_RUN_ID;workflowSha=$env:GITHUB_SHA;attempt=$env:GITHUB_RUN_ATTEMPT;files=$files;hostStarted=$false;diagnosticChildStarted=$false;uiaTargetQueried=$false;productRun=$false;deviceActivity=$false}
}
if($failed){exit 1}
