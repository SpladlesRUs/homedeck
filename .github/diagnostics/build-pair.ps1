$ErrorActionPreference='Stop'
function Hash($p){(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Save($p,$x){[IO.File]::WriteAllText($p,(ConvertTo-Json -InputObject $x -Depth 50),[Text.UTF8Encoding]::new($false))}
function Need([bool]$ok,$message){if(!$ok){throw $message}}
function Same($a,$b){return ($a -is [string] -and $b -is [string] -and [string]::Equals($a,$b,[StringComparison]::Ordinal))}
function Files($root){
 $list=@();foreach($p in Get-ChildItem -LiteralPath $root -Recurse -File -Force){Need (!(($p.Attributes -band [IO.FileAttributes]::ReparsePoint))) 'Unexpected file reparse input';$list+=@{path=$p.FullName.Substring($root.Length+1).Replace('\','/');bytes=$p.Length;sha256=(Hash $p.FullName)}}
 return $list
}
$root=Join-Path $env:RUNNER_TEMP "m60-paired-full-builds-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"
Need ((Test-Path -LiteralPath $root) -and (Test-Path -LiteralPath (Join-Path $root 'RUN-INITIALIZED.json'))) 'Independent early evidence initialization required'
Need ($env:M60_ARTIFACT_ROOT -ceq $root) 'Exact initialized artifact root required'
$result=@{scope='TWO_EXACT_FULL_WINDOWS_RELEASE_BUILDS_ONLY';status='UNVERIFIED';runId=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;applicationLaunched=$false;observerLaunched=$false;fixtureLaunched=$false;smokeRun=$false;deviceActivity=$false;sourceEdited=$false;arms=@();phases=@()}
$failed=$true;$started=$false
function Phase($label,$program,[string[]]$arguments){
 $row=@{label=$label;program=$program;arguments=$arguments;startTick=[Diagnostics.Stopwatch]::GetTimestamp();exit=$null};$saved=$ErrorActionPreference
 try{$ErrorActionPreference='Continue';& $program @arguments 1> (Join-Path $root ($label+'.stdout.txt')) 2> (Join-Path $root ($label+'.stderr.txt'));$row.exit=$LASTEXITCODE}
 finally{$ErrorActionPreference=$saved;$row.returnTick=[Diagnostics.Stopwatch]::GetTimestamp();$result.phases+=@($row);Save (Join-Path $root 'PHASES.json') $result.phases}
 if($row.exit -isnot [int] -or $row.exit -ne 0){$result.failedPhase=$label;throw ('RAW_PHASE_FAILURE_OR_MISSING_EXIT: '+$label)}
}
function Git-Text($directory,[string[]]$arguments){$text=(& git -C $directory @arguments|Out-String).Trim();Need ($LASTEXITCODE -eq 0) 'Git identity command failed';return $text}
function Check-Source($source,$arm){
 Need (Same (Git-Text $source @('rev-parse','HEAD')) $arm.commit) 'Wrong exact source commit'
 Need (Same (Git-Text $source @('rev-parse','HEAD^{tree}')) $arm.tree) 'Wrong exact source tree'
 Need ([string]::IsNullOrWhiteSpace((Git-Text $source @('status','--porcelain','--untracked-files=no')))) 'Tracked source was edited'
 foreach($f in $arm.files){$p=Get-Item -LiteralPath (Join-Path $source $f.path) -Force;Need (!$p.PSIsContainer -and !(($p.Attributes -band [IO.FileAttributes]::ReparsePoint)) -and $p.Length -eq $f.bytes -and (Same (Hash $p.FullName) $f.sha256)) ('Canonical tracked source differs: '+$f.path)}
}
function SDK-Identity($sdk){
 $f=Get-Content -LiteralPath (Join-Path $root 'flutter-version.stdout.txt') -Raw|ConvertFrom-Json
 $paths=@('bin/flutter.bat','bin/internal/engine.version','bin/cache/dart-sdk/bin/dart.exe','bin/cache/flutter_tools.snapshot')
 $files=@();foreach($name in $paths){$p=Join-Path $sdk $name;$files+=@{path=$name;sha256=(Hash $p)}}
 return @{gitHead=(Git-Text $sdk @('rev-parse','HEAD'));frameworkRevision=$f.frameworkRevision;engineRevision=$f.engineRevision;dartSdkVersion=$f.dartSdkVersion;frameworkVersion=$f.frameworkVersion;files=$files}
}
function Dependencies($source,$out){
 $configPath=Join-Path $source '.dart_tool/package_config.json';$config=Get-Content -LiteralPath $configPath -Raw|ConvertFrom-Json
 Copy-Item -LiteralPath $configPath -Destination (Join-Path $out 'package_config.json')
 $graph=Join-Path $source '.dart_tool/package_graph.json';if(Test-Path -LiteralPath $graph){Copy-Item -LiteralPath $graph -Destination (Join-Path $out 'package_graph.json')}
 $records=@();$uri=[Uri]::new($configPath)
 foreach($package in $config.packages){
  if($package.name -ceq 'homedeck'){$records+=@{name='homedeck';scope='TRACKED_PROJECT_BOUND_BY_SOURCE_MANIFEST';files=@()};continue}
  $path=[Uri]::new($uri,[string]$package.rootUri).LocalPath.TrimEnd('\','/')
  $records+=@{name=$package.name;root=$path;languageVersion=$package.languageVersion;files=@(Files $path)}
 }
 Save (Join-Path $out 'RESOLVED-DEPENDENCY-INPUTS.json') @{lockfileSha256=(Hash (Join-Path $source 'pubspec.lock'));packages=$records;scope='ACTUAL_RESOLVED_SOURCE_BYTES_BEFORE_COMPILE'}
 return $records
}
try{
 Start-Transcript -LiteralPath (Join-Path $root 'build-transcript.txt')|Out-Null;$started=$true
 Need ($env:OS -eq 'Windows_NT' -and $PSVersionTable.PSEdition -eq 'Desktop' -and [IntPtr]::Size -eq 8) 'Hosted Windows5.1 x64 required'
 Copy-Item -LiteralPath $PSCommandPath,(Join-Path $PSScriptRoot 'INPUTS.json') -Destination $root
 $inputs=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'INPUTS.json') -Raw|ConvertFrom-Json
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $flutter=(Get-Command flutter -ErrorAction Stop).Source;$sdk=(Get-Item -LiteralPath $flutter).Directory.Parent.FullName
 Phase 'flutter-version' $flutter @('--version','--machine')
 $sdkBefore=SDK-Identity $sdk
 Need ((Same $sdkBefore.gitHead $inputs.flutterCommit) -and (Same $sdkBefore.frameworkRevision $inputs.flutterCommit) -and (Same $sdkBefore.frameworkVersion $inputs.flutterVersion)) 'Exact Flutter framework source differs'
 Save (Join-Path $root 'SDK-IDENTITY-BEFORE.json') $sdkBefore
 $vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
 Phase 'vs2022-installed' $vswhere @('-latest','-products','*','-version','[17.0,18.0)','-requires','Microsoft.VisualStudio.Component.VC.Tools.x86.x64','-format','json')
 $vs=@(Get-Content -LiteralPath (Join-Path $root 'vs2022-installed.stdout.txt') -Raw|ConvertFrom-Json);Need ($vs.Count -eq 1) 'Existing VS2022 tools required'
 $toolVersion=(Get-Content -LiteralPath (Join-Path $vs[0].installationPath 'VC/Auxiliary/Build/Microsoft.VCToolsVersion.default.txt') -Raw).Trim()
 $cl=Join-Path $vs[0].installationPath ("VC/Tools/MSVC/$toolVersion/bin/Hostx64/x64/cl.exe")
 Save (Join-Path $root 'TOOLCHAIN-BEFORE.json') @{windows=[Environment]::OSVersion.VersionString;imageOS=$env:ImageOS;imageVersion=$env:ImageVersion;powershell=$PSVersionTable.PSVersion.ToString();clr=[Environment]::Version.ToString();bits=64;flutter=$sdkBefore;vs=$vs[0];defaultVcTools=$toolVersion;cl=$cl;clSha256=(Hash $cl);clVersion=(Get-Item -LiteralPath $cl).VersionInfo.FileVersion;installedSdkDirectories=@(Get-ChildItem -LiteralPath (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits/10/Include') -Directory|ForEach-Object Name);gitConfigAutocrlf=(Git-Text $env:GITHUB_WORKSPACE @('config','--get','core.autocrlf'))}
 $effectiveBefore=$null;$dependencyFirst=$null
 foreach($arm in $inputs.arms){
  $role=$arm.role;$source=Join-Path $env:GITHUB_WORKSPACE ('source-'+$role);$out=(New-Item -ItemType Directory (Join-Path $root $role)).FullName
  $armResult=@{role=$role;commit=$arm.commit;tree=$arm.tree;status='NOT_BUILT';freshBuild=$true;historicalArtifactReused=$false}
  $result.arms+=@($armResult)
  Check-Source $source $arm
  Need ((Same (Hash (Join-Path $source 'pubspec.lock')) $inputs.lockfileSha256)) 'Exact lockfile input differs'
  Save (Join-Path $out 'SOURCE-MANIFEST.json') $arm
  $sourceCopy=(New-Item -ItemType Directory (Join-Path $out 'source')).FullName
  foreach($f in $arm.files){$dest=Join-Path $sourceCopy $f.path;[void](New-Item -ItemType Directory -Path (Split-Path -Parent $dest) -Force);Copy-Item -LiteralPath (Join-Path $source $f.path) -Destination $dest}
  [IO.Compression.ZipFile]::CreateFromDirectory($sourceCopy,(Join-Path $out 'SOURCE.zip'))
  Push-Location $source
  try{
   Phase ($role+'-pub-get') $flutter @('pub','get')
   Check-Source $source $arm
   $deps=Dependencies $source $out
   Phase ($role+'-flutter-build-release') $flutter @('build','windows','--release','--verbose')
  }finally{Pop-Location}
  Check-Source $source $arm
  Need (Same (Hash (Join-Path $source 'pubspec.lock')) $inputs.lockfileSha256) 'Build changed locked dependencies'
  $sdkAfter=SDK-Identity $sdk
  Need (Same (ConvertTo-Json -InputObject $sdkAfter -Depth 10 -Compress) (ConvertTo-Json -InputObject $sdkBefore -Depth 10 -Compress)) 'SDK identity changed during pair'
  $build=Join-Path $source 'build/windows/x64';$compiler=Get-ChildItem -LiteralPath (Join-Path $build 'CMakeFiles') -Directory|ForEach-Object {Join-Path $_.FullName 'CMakeCXXCompiler.cmake'}|Where-Object {Test-Path -LiteralPath $_}
  Need (@($compiler).Count -eq 1) 'Effective CMake compiler metadata missing/ambiguous'
  $meta=(New-Item -ItemType Directory (Join-Path $out 'compiler')).FullName
  Copy-Item -LiteralPath $compiler -Destination (Join-Path $meta 'CMakeCXXCompiler.cmake')
  Copy-Item -LiteralPath (Join-Path $build 'CMakeCache.txt') -Destination $meta
  foreach($p in Get-ChildItem -LiteralPath (Join-Path $build 'CMakeFiles') -Recurse -File|Where-Object {$_.Name -in @('CMakeSystem.cmake','CMakeConfigureLog.yaml','CMakeOutput.log','CMakeError.log')}){Copy-Item -LiteralPath $p.FullName -Destination (Join-Path $meta ($p.Directory.Name+'-'+$p.Name))}
  $compilerText=Get-Content -LiteralPath $compiler -Raw
  Need ($compilerText -match 'set\(CMAKE_CXX_COMPILER "([^"]+)"\)') 'Effective compiler path missing';$actualCl=$Matches[1]
  Need ($compilerText -match 'set\(CMAKE_CXX_COMPILER_VERSION "([^"]+)"\)') 'Effective compiler version missing';$actualVersion=$Matches[1]
  $cache=Get-Content -LiteralPath (Join-Path $build 'CMakeCache.txt')
  $cmakeLine=@($cache|Where-Object {$_ -cmatch '\ACMAKE_COMMAND:INTERNAL='});Need ($cmakeLine.Count -eq 1) 'Effective CMake command missing';$cmake=$cmakeLine[0].Substring('CMAKE_COMMAND:INTERNAL='.Length)
  $project=Get-ChildItem -LiteralPath (Join-Path $build 'runner') -Filter 'homedeck.vcxproj' -File;Need (@($project).Count -eq 1) 'Native app project missing'
  Copy-Item -LiteralPath $project.FullName -Destination $meta
  [xml]$projectXml=Get-Content -LiteralPath $project.FullName -Raw
  $sdkVersion=@($projectXml.SelectNodes("//*[local-name()='WindowsTargetPlatformVersion']")|ForEach-Object InnerText|Select-Object -Unique)
  $toolset=@($projectXml.SelectNodes("//*[local-name()='PlatformToolset']")|ForEach-Object InnerText|Select-Object -Unique)
  Need ($sdkVersion.Count -eq 1 -and $toolset.Count -eq 1) 'Effective SDK/toolset missing or ambiguous'
  $effective=@{compiler=$actualCl;compilerSha256=(Hash $actualCl);compilerVersion=$actualVersion;cmake=$cmake;cmakeSha256=(Hash $cmake);windowsSdk=$sdkVersion[0];platformToolset=$toolset[0];sdkIdentity=$sdkAfter}
  Need (Same $effective.compilerSha256 (Hash $cl)) 'Flutter selected unexpected compiler versus pinned installed tuple'
  Save (Join-Path $out 'EFFECTIVE-TOOLCHAIN.json') $effective
  $engineInputs=@();foreach($dir in Get-ChildItem -LiteralPath (Join-Path $sdk 'bin/cache/artifacts/engine') -Directory|Where-Object {$_.Name -like 'windows-x64*' -or $_.Name -ceq 'common'}){$engineInputs+=@{directory=$dir.Name;files=@(Files $dir.FullName)}}
  Save (Join-Path $out 'SDK-ENGINE-INPUTS.json') @{frameworkRevision=$sdkAfter.frameworkRevision;engineRevision=$sdkAfter.engineRevision;directories=$engineInputs}
  if($null -eq $effectiveBefore){$effectiveBefore=$effective}else{Need (Same (ConvertTo-Json -InputObject $effective -Depth 20 -Compress) (ConvertTo-Json -InputObject $effectiveBefore -Depth 20 -Compress)) 'Actual pair toolchain differs'}
  # Canonical package identity excludes placement paths, not source file bytes.
  $dependencySignature=@($deps|Sort-Object name|ForEach-Object {@{name=$_.name;files=@($_.files|Sort-Object path)}})
  if($null -eq $dependencyFirst){$dependencyFirst=$dependencySignature}else{Need (Same (ConvertTo-Json -InputObject $dependencySignature -Depth 30 -Compress) (ConvertTo-Json -InputObject $dependencyFirst -Depth 30 -Compress)) 'Resolved dependency source bytes differ across pair'}
  $release=Join-Path $build 'runner/Release';$releaseFiles=@(Files $release)
  $expected=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal);foreach($p in $inputs.expectedReleasePaths){[void]$expected.Add($p)}
  $actual=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal);foreach($p in $releaseFiles){[void]$actual.Add($p.path)}
  Copy-Item -LiteralPath $release -Destination (Join-Path $out 'release') -Recurse
  [IO.Compression.ZipFile]::CreateFromDirectory((Join-Path $out 'release'),(Join-Path $out 'RELEASE.zip'))
  Save (Join-Path $out 'ACTUAL-RELEASE-INVENTORY.json') @{count=$releaseFiles.Count;files=$releaseFiles;notAValidatedBuildProof=$true}
  Need ($releaseFiles.Count -eq 34 -and $actual.SetEquals($expected)) 'Actual release is not the complete expected34-file set; never trim outputs'
  $manifest=@{scope='GENUINE_FRESH_COMPLETE_FULL_APP_BUILD_ONLY';role=$role;commit=$arm.commit;tree=$arm.tree;workflowSha=$env:GITHUB_SHA;runId=$env:GITHUB_RUN_ID;sourceManifestSha256=(Hash (Join-Path $out 'SOURCE-MANIFEST.json'));lockfileSha256=$inputs.lockfileSha256;effectiveToolchainSha256=(Hash (Join-Path $out 'EFFECTIVE-TOOLCHAIN.json'));dependencyInputsSha256=(Hash (Join-Path $out 'RESOLVED-DEPENDENCY-INPUTS.json'));releaseArchiveSha256=(Hash (Join-Path $out 'RELEASE.zip'));files=$releaseFiles;freshBuild=$true;historicalCandidateReused=$false;applicationLaunched=$false;observerLaunched=$false;smokeRun=$false}
  Save (Join-Path $out 'BUILD-MANIFEST.json') $manifest
  $armResult.status='FRESH_COMPLETE_BUILD_ONLY';$armResult.buildManifestSha256=Hash (Join-Path $out 'BUILD-MANIFEST.json');$armResult.releaseArchiveSha256=$manifest.releaseArchiveSha256;$armResult.releaseFiles=34;$armResult.exeSha256=Hash (Join-Path $release 'homedeck.exe');$armResult.appSoSha256=Hash (Join-Path $release 'data/app.so')
  Save (Join-Path $out 'BUILD-RESULT.json') $armResult
 }
 Need ($result.arms.Count -eq 2) 'Both exact builds required'
 Save (Join-Path $root 'SDK-IDENTITY-AFTER.json') (SDK-Identity $sdk)
 $result.status='BOTH_FRESH_FULL_BUILDS_COMPLETE_SAME_TOOLCHAIN_ONLY';$result.historicalCandidateReference=$inputs.historicalCandidateReference;$failed=$false
}catch{
 $result.status='RAW_FAILED_OR_MISSING_BUILD_STAGE_NO_RETRY';$result.error="$_"
 $_|Format-List * -Force|Out-File -LiteralPath (Join-Path $root 'build-error.txt') -Encoding utf8
 # Retain produced release/configuration bytes even when compilation or an
 # integrity check failed; partial data never becomes a successful proof.
 try{
  foreach($arm in $inputs.arms){
   $build=Join-Path $env:GITHUB_WORKSPACE ('source-'+$arm.role+'/build/windows/x64')
   if(Test-Path -LiteralPath $build){
    $partial=Join-Path $root ($arm.role+'/partial-build-metadata');[void](New-Item -ItemType Directory $partial -Force)
    foreach($p in Get-ChildItem -LiteralPath $build -Recurse -File|Where-Object {$_.Name -in @('CMakeCache.txt','CMakeCXXCompiler.cmake','CMakeSystem.cmake','CMakeConfigureLog.yaml','CMakeOutput.log','CMakeError.log')}){
     $relative=$p.FullName.Substring($build.Length+1);$dest=Join-Path $partial $relative;[void](New-Item -ItemType Directory (Split-Path -Parent $dest) -Force);Copy-Item -LiteralPath $p.FullName -Destination $dest
    }
    $release=Join-Path $build 'runner/Release'
    if(Test-Path -LiteralPath $release){Copy-Item -LiteralPath $release -Destination (Join-Path $root ($arm.role+'/partial-release')) -Recurse;Save (Join-Path $partial 'PARTIAL-RELEASE.json') @{files=@(Files $release);scope='FAILED_OR_UNVERIFIED_BUILD_OUTPUTS_NOT_PROOF'}}
   }
  }
 }catch{$result.failureHarvestError="$_"}
}finally{
 Save (Join-Path $root 'PAIR-RESULT.json') $result
 if($started){Stop-Transcript|Out-Null}
 $files=@(Files $root)
 Save (Join-Path $root 'EXTERNAL-ARTIFACT-MANIFEST.json') @{scope='EXACT_SAME_TOOLCHAIN_BUILD_ONLY_NO_RUNTIME';runId=$env:GITHUB_RUN_ID;workflowSha=$env:GITHUB_SHA;attempt=$env:GITHUB_RUN_ATTEMPT;files=$files;applicationLaunched=$false;observerLaunched=$false;fixtureLaunched=$false;smokeRun=$false;deviceActivity=$false}
}
if($failed){exit 1}
