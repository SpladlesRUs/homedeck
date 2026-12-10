$ErrorActionPreference='Stop'
$root=Join-Path $env:RUNNER_TEMP "m60-context-v3-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"
if(!(Test-Path -LiteralPath $root)){throw 'Early evidence root missing'}
$inputs=Join-Path $root 'inputs';$null=New-Item -ItemType Directory -Path $inputs
function Hash($p){return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Need([bool]$v,[string]$message){if(!$v){throw $message}}
function Save($p,$o){[IO.File]::WriteAllText($p,(ConvertTo-Json -InputObject $o -Depth 100),[Text.UTF8Encoding]::new($false))}
function TextEq($a,$b){return ($a -is [string] -and $b -is [string] -and [string]::Equals($a,$b,[StringComparison]::Ordinal))}
function Expand-Exact($zip,$destination){
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $z=[IO.Compression.ZipFile]::OpenRead($zip)
 try{
  $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach($entry in $z.Entries){$n=$entry.FullName;Need ($n.Length -gt 0 -and !$n.Contains('\') -and ![IO.Path]::IsPathRooted($n) -and $n -notmatch '(^|/)\.\.(/|$)' -and $seen.Add($n)) 'Unsafe or duplicate outer archive member'}
 }finally{$z.Dispose()}
 Expand-Archive -LiteralPath $zip -DestinationPath $destination
}
function Verify-Tree($directory,$manifestName,$pin){
 $path=Join-Path $directory $manifestName;Need (TextEq (Hash $path) $pin) 'External inventory pin differs'
 $m=Get-Content -LiteralPath $path -Raw|ConvertFrom-Json
 $expected=[Collections.Generic.Dictionary[string,object]]::new([StringComparer]::Ordinal)
 foreach($f in $m.files){Need ($f.path -is [string] -and !$expected.ContainsKey($f.path) -and ![IO.Path]::IsPathRooted($f.path) -and $f.path -notmatch '(^|/)\.\.(/|$)') 'Invalid inventory path';$expected.Add($f.path,$f)}
 $all=@(Get-ChildItem -LiteralPath $directory -Recurse -Force)
 foreach($f in $all){Need (!($f.Attributes -band [IO.FileAttributes]::ReparsePoint)) 'Reparse in immutable input'}
 $actual=@($all|Where-Object {!$_.PSIsContainer -and ![string]::Equals($_.FullName,$path,[StringComparison]::Ordinal)})
 Need ($actual.Count -eq $expected.Count) 'Full input cardinality differs'
 foreach($f in $actual){$name=$f.FullName.Substring($directory.Length+1).Replace('\','/');Need ($expected.ContainsKey($name)) 'Undeclared file';$e=$expected[$name];Need ($f.Length -eq $e.bytes -and (TextEq (Hash $f.FullName) $e.sha256)) 'Input file bytes differ'}
 return @{manifestSha256=$pin;verifiedFiles=$actual.Count}
}
$status=@{scope='EXACT_CONTEXT_V3_NO_TARGET_VALIDATION_TRANSPORT';runId=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;stage='INITIAL';entryInvocations=0;entryReturned=$false;proofPresent=$false;proofAccepted=$false;error=$null;runtimeReady=$false;ownerBridge='MISSING';productRun=$false;nativeTargetRead=$false;diagnosticChildRun=$false;deviceInput=$false}
Start-Transcript -LiteralPath (Join-Path $root 'transport-transcript.txt')|Out-Null
try{
 Need ($env:OS -eq 'Windows_NT' -and $PSVersionTable.PSEdition -eq 'Desktop' -and $PSVersionTable.PSVersion.Major -eq 5 -and $PSVersionTable.PSVersion.Minor -eq 1 -and [IntPtr]::Size -eq 8) 'Existing Windows PowerShell5.1 x64 required'
 $self=[Diagnostics.Process]::GetCurrentProcess()
 try{$shellPath=$self.MainModule.FileName}finally{$self.Dispose()}
 $compilerInfo=[CodeDom.Compiler.CodeDomProvider]::GetCompilerInfo('CSharp')
 $compilerType=$compilerInfo.CodeDomProviderType
 $csc=Join-Path ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) 'csc.exe'
 Save (Join-Path $root 'RUNTIME-COMPILER.json') @{powershell=$PSVersionTable.PSVersion.ToString();edition=$PSVersionTable.PSEdition;bitness=64;clr=$PSVersionTable.CLRVersion.ToString();environmentVersion=[Environment]::Version.ToString();osVersion=[Environment]::OSVersion.VersionString;imageOS=$env:ImageOS;imageVersion=$env:ImageVersion;shellPath=$shellPath;shellSha256=(Hash $shellPath);compilerProvider=$compilerType.FullName;compilerAssembly=$compilerType.Assembly.Location;compilerAssemblySha256=(Hash $compilerType.Assembly.Location);existingCompilerPath=$csc;existingCompilerSha256=$(if(Test-Path -LiteralPath $csc){Hash $csc}else{$null});compilerInvocation='Exact sealed Add-Type -Path source array -OutputAssembly; no additional compilation or compiler installation';frequency=[Diagnostics.Stopwatch]::Frequency}
 $source=Join-Path $inputs 'context-v3.zip';Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'source.zip') -Destination $source
 Need (TextEq (Hash $source) '36d9d3be18079b1f0039dfdfc503b3619cd19ddb1131cdfddc3f895d22809400') 'Exact source ZIP differs'
 $status.stage='SOURCE_EXPANSION';$sourceRoot=Join-Path $root 'source';Expand-Exact $source $sourceRoot
 $sourceInventory=Verify-Tree $sourceRoot 'OUTER-MANIFEST.json' '1311d9b002c7cd0c80c6f1e1c975ad38d9b1073d913567ab871515618437dbd7'
 $kit=Join-Path $sourceRoot 'kit';Need (TextEq (Hash (Join-Path $kit 'MANIFEST.json')) '70d421a811ae0fbab2586c91645b92f7e4d225d83974cdd9a66b379c43ee9957') 'Kit source pin differs'
 $status.stage='GENUINE_BUILD_ARTIFACT_DOWNLOAD'
 $buildZip=Join-Path $inputs 'accepted-full-builds.zip'
 Invoke-WebRequest -UseBasicParsing -Uri 'https://api.github.com/repos/SpladlesRUs/homedeck/actions/artifacts/16374980919/zip' -Headers @{Authorization=('Bearer '+$env:GITHUB_TOKEN);Accept='application/vnd.github+json';'X-GitHub-Api-Version'='2022-11-28'} -OutFile $buildZip
 Need (TextEq (Hash $buildZip) '81672f7abd66da33f3b7130a2d0d0193a82646bbaf5f5ea1dabaf8a5f53cd6e3') 'Genuine complete build artifact bytes differ'
 $status.stage='GENUINE_FULL_INPUT_VERIFICATION'
 $buildRoot=Join-Path $env:RUNNER_TEMP "m60-context-v3-build-inputs-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"
 Need (!(Test-Path -LiteralPath $buildRoot)) 'Fresh input root required';Expand-Exact $buildZip $buildRoot
 $buildInventory=Verify-Tree $buildRoot 'EXTERNAL-ARTIFACT-MANIFEST.json' '9d794b0be597592f425a879ab067e9e9206f8ec1b5d0778feb8d02583383d496'
 Need ($buildInventory.verifiedFiles -eq 666) 'Expected full accepted build inventory'
 Save (Join-Path $root 'INPUT-ADMISSION.json') @{sourceZipSha256=(Hash $source);source=$sourceInventory;kitManifestSha256=(Hash (Join-Path $kit 'MANIFEST.json'));genuineBuildZipSha256=(Hash $buildZip);genuineBuildArtifact='16374980919';genuineBuildRun='48489352763';build=$buildInventory;sourceReviewSha256='44325ade35a66f40343b077a760eb706056ebee10778e1bbdf278d33a34b6290';noOldOutputsSubstituted=$true}
 foreach($role in @('main','candidate')){
  $dest=Join-Path $inputs $role;$null=New-Item -ItemType Directory -Path $dest
  foreach($name in @('BUILD-MANIFEST.json','SOURCE-MANIFEST.json','EFFECTIVE-TOOLCHAIN.json','RESOLVED-DEPENDENCY-INPUTS.json')){Copy-Item -LiteralPath (Join-Path (Join-Path $buildRoot $role) $name) -Destination $dest}
 }
 Copy-Item -LiteralPath (Join-Path $buildRoot 'EXTERNAL-ARTIFACT-MANIFEST.json') -Destination (Join-Path $inputs 'FULL-BUILD-EXTERNAL-MANIFEST.json')
 $main=Join-Path $buildRoot 'main/release';$candidate=Join-Path $buildRoot 'candidate/release';$output=Join-Path $root 'validation'
 $status.stage='EXACT_VALIDATOR_ONCE';$status.entryInvocations=1
 & (Join-Path $kit 'Validate-ContextOnly.ps1') -ExpectedManifestSha256 '70d421a811ae0fbab2586c91645b92f7e4d225d83974cdd9a66b379c43ee9957' -OutputRoot $output -MainBuildRoot $main -CandidateBuildRoot $candidate
 $status.entryReturned=$true
 $proofFile=Join-Path $output 'CONTEXT-VALIDATION-ONLY.json';$status.proofPresent=Test-Path -LiteralPath $proofFile
 Need $status.proofPresent 'Genuine producer proof absent'
 $proof=Get-Content -LiteralPath $proofFile -Raw|ConvertFrom-Json
 Need ((TextEq $proof.status 'WINDOWS_CONTEXT_PURE_AND_METADATA_ONLY') -and (TextEq $proof.packetManifestSha256 '70d421a811ae0fbab2586c91645b92f7e4d225d83974cdd9a66b379c43ee9957') -and $proof.ownerIntegrationAccepted -is [bool] -and !$proof.ownerIntegrationAccepted -and $proof.runtimeReady -is [bool] -and !$proof.runtimeReady) 'Proof scope differs'
 $declared=Get-Content -LiteralPath (Join-Path $kit 'CONTROL-NAMES.json') -Raw|ConvertFrom-Json
 foreach($group in @('context','finalization','inherited','privateFiles')){
  $p=Join-Path $output ($group+'.json');Need (TextEq (Hash $p) $proof.groups.$group.sha256) 'Genuine group hash differs'
  $g=Get-Content -LiteralPath $p -Raw|ConvertFrom-Json
  $expected=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal);foreach($n in $declared.$group){Need ($n -is [string] -and $expected.Add($n)) 'Declared name invalid'}
  $seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
  Need ($g.rows -is [array] -and $g.rows.Count -eq $expected.Count -and $g.count -eq $expected.Count) 'Group incomplete'
  foreach($row in $g.rows){Need ($row.name -is [string] -and $expected.Contains($row.name) -and $seen.Add($row.name) -and $row.passed -is [bool] -and $row.passed) 'Failed/missing/malformed assertion'}
 }
 Need (@($proof.parses).Count -eq 15) 'Expected15actual parses'
 foreach($s in $proof.sources){Need (TextEq (Hash $s.path) $s.sha256) 'Compiler source differs'}
 Need (TextEq (Hash (Join-Path $output 'Synthetic.Context.Controls.dll')) $proof.validationOnlyAssemblySha256) 'Managed validation output differs'
 $status.proofSha256=Hash $proofFile;$status.proofAccepted=$true
 $status.stage='SOURCE_AND_INPUT_AFTER_CHECK'
 $null=Verify-Tree $sourceRoot 'OUTER-MANIFEST.json' '1311d9b002c7cd0c80c6f1e1c975ad38d9b1073d913567ab871515618437dbd7'
 $null=Verify-Tree $buildRoot 'EXTERNAL-ARTIFACT-MANIFEST.json' '9d794b0be597592f425a879ab067e9e9206f8ec1b5d0778feb8d02583383d496'
 $status.immutableInputsUnchanged=$true;$status.stage='COMPLETE_VALIDATION_ONLY'
}catch{$status.error=$_.Exception.ToString();$status.failedStage=$status.stage;Save (Join-Path $root 'TRANSPORT-FAILURE.json') $status;throw}
finally{Save (Join-Path $root 'TRANSPORT-RESULT.json') $status;Stop-Transcript|Out-Null}
