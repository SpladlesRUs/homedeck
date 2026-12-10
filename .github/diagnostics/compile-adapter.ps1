$ErrorActionPreference='Stop'
if($env:OS -ne 'Windows_NT' -or $PSVersionTable.PSEdition -ne 'Desktop' -or [IntPtr]::Size -ne 8){throw 'Windows PowerShell5.1 Desktop x64 required'}
$zipExpected='91a1ded5bfad2070c8ca5ba25b62f09dd9cac4f5bec182c730842ce84cec7bd0'
$manifestExpected='e9f062c5a7d43f61dd449b3fb9781ffc51b021b8bf3b13d26b707b5e30a65fb6'
function Hash($Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Save($Path,$Data){[IO.File]::WriteAllText($Path,($Data|ConvertTo-Json -Depth 25),[Text.UTF8Encoding]::new($false))}
$root=Join-Path $env:RUNNER_TEMP "m60-sta-v2-compile-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"
if(Test-Path -LiteralPath $root){throw 'Never reuse compile evidence root'}
[void](New-Item -ItemType Directory -Path $root)
"M60_ARTIFACT_ROOT=$root"|Out-File -LiteralPath $env:GITHUB_ENV -Encoding utf8 -Append
$result=@{scope='HOSTED_COMPILE_ONLY_NO_HOST_OR_PRODUCT_EXECUTION';status='UNVERIFIED';runId=$env:GITHUB_RUN_ID;runAttempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;packetZipSha256=$zipExpected;packetManifestSha256=$manifestExpected;hostStarted=$false;uiaTarget=$false;productRun=$false;allyInput=$false;packetEdited=$false}
function Verify-Packet($Packet,$Manifest){
 $actual=@(Get-ChildItem -LiteralPath $Packet -Recurse -File -Force|ForEach-Object {$_.FullName.Substring($Packet.Length+1).Replace('\','/')})
 $expected=@($Manifest.files.path)+@('MANIFEST.json')
 if(Compare-Object @($actual|Sort-Object) @($expected|Sort-Object)){throw 'Unexpected/missing extracted packet paths'}
 if((Hash (Join-Path $Packet 'MANIFEST.json')) -cne $manifestExpected){throw 'Packet manifest hash differs'}
 foreach($f in $Manifest.files){
  if([IO.Path]::IsPathRooted($f.path) -or $f.path -match '(^|[/\\])\.\.([/\\]|$)'){throw 'Unsafe manifest path'}
  $p=Join-Path $Packet $f.path
  if((Get-Item -LiteralPath $p).Length -ne $f.bytes -or (Hash $p) -cne $f.sha256){throw "Packet inventory mismatch $($f.path)"}
 }
}
try {
 $zip=Join-Path $PSScriptRoot 'm60-sta-discriminator-v2.zip'
 if((Hash $zip) -cne $zipExpected){throw 'Sealed ZIP transport mismatch'}
 Copy-Item -LiteralPath $zip -Destination (Join-Path $root 'm60-sta-discriminator-v2.zip')
 $cmake=(Get-Command cmake.exe -ErrorAction Stop).Source
 $cmakeText=(& $cmake --version|Out-String);$cmakeText|Out-File -LiteralPath (Join-Path $root 'cmake-version.txt') -Encoding utf8
 if($cmakeText -notmatch 'cmake version ([0-9]+\.[0-9]+\.[0-9]+)' -or [version]$Matches[1] -lt [version]'3.20.0'){throw 'Installed CMake>=3.20 required; no install/substitution'}
 $vswhere=Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio/Installer/vswhere.exe'
 if(!(Test-Path -LiteralPath $vswhere)){throw 'Existing Visual Studio installation locator missing'}
 $vs=(& $vswhere -latest -products '*' -version '[17.0,18.0)' -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -format json|Out-String)
 $vs|Out-File -LiteralPath (Join-Path $root 'vs2022-installed.json') -Encoding utf8
 $vsRows=@($vs|ConvertFrom-Json);if(!$vsRows.Count){throw 'Installed VS2022 x64 tools required; never install on Ally/runner'}
 Save (Join-Path $root 'RUNNER-IDENTITY.json') @{os=[Environment]::OSVersion.VersionString;powershell=$PSVersionTable.PSVersion.ToString();pointerBits=64;imageOS=$env:ImageOS;imageVersion=$env:ImageVersion;cmakePath=$cmake;vs2022=$vsRows;repository=$env:GITHUB_REPOSITORY;workflowRef=$env:GITHUB_WORKFLOW_REF;sha=$env:GITHUB_SHA;run=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT}
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $archive=[IO.Compression.ZipFile]::OpenRead($zip)
 try {
  $names=@($archive.Entries|ForEach-Object FullName)
  if(($names|Sort-Object -Unique).Count -ne $names.Count){throw 'Duplicate ZIP entry'}
  foreach($name in $names){if(!$name.StartsWith('kit/') -or $name -match '(^|/)\.\.(/|$)' -or $name.Contains('\')){throw 'Unsafe transport entry'}}
  $me=$archive.GetEntry('kit/MANIFEST.json');if(!$me){throw 'Manifest ZIP entry missing'}
  $stream=$me.Open();$hasher=[Security.Cryptography.SHA256]::Create()
  try{$mh=([BitConverter]::ToString($hasher.ComputeHash($stream))).Replace('-','').ToLowerInvariant()}finally{$stream.Dispose();$hasher.Dispose()}
  if($mh -cne $manifestExpected){throw 'ZIP manifest entry identity differs'}
 }finally{$archive.Dispose()}
 $extracted=Join-Path $root 'packet'
 [IO.Compression.ZipFile]::ExtractToDirectory($zip,$extracted)
 $packet=Join-Path $extracted 'kit';$manifest=Get-Content -LiteralPath (Join-Path $packet 'MANIFEST.json') -Raw|ConvertFrom-Json
 Verify-Packet $packet $manifest
 Get-ChildItem -LiteralPath $packet -Recurse -File|ForEach-Object {$_.IsReadOnly=$true}
 Save (Join-Path $root 'PACKET-VERIFIED-BEFORE.json') @{zipSha256=(Hash $zip);manifestSha256=$manifestExpected;files=@($manifest.files).Count;exactInventory=$true}
 $compile=(New-Item -ItemType Directory -Path (Join-Path $root 'compile')).FullName
 $entry=Join-Path $packet 'Compile-WindowsOnly.ps1';$shell=Join-Path $PSHOME 'powershell.exe'
 foreach($p in @($entry,$compile)){if($p -match '["\r\n]'){throw 'Unsupported adapter argument path'}}
 $result.compileStartTick=[Diagnostics.Stopwatch]::GetTimestamp();$result.frequency=[Diagnostics.Stopwatch]::Frequency
 $process=Start-Process -FilePath $shell -ArgumentList @('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',('"'+$entry+'"'),'-EvidenceRoot',('"'+$compile+'"'),'-Generator','"Visual Studio 17 2022"') -RedirectStandardOutput (Join-Path $root 'compile.stdout.txt') -RedirectStandardError (Join-Path $root 'compile.stderr.txt') -PassThru -Wait
 $result.compileExitCode=$process.ExitCode;$result.compileReturnedTick=[Diagnostics.Stopwatch]::GetTimestamp()
 Verify-Packet $packet $manifest
 Save (Join-Path $root 'PACKET-VERIFIED-AFTER.json') @{manifestSha256=(Hash (Join-Path $packet 'MANIFEST.json'));allBytesUnchanged=$true}
 if($result.compileExitCode -ne 0){$result.status='RAW_COMPILATION_FAILURE';throw 'Exact sealed compile-only entry failed; do not edit or retry packet semantics'}
 $proofFile=Join-Path $compile 'COMPILE-PROOF.json'
 if(!(Test-Path -LiteralPath $proofFile)){throw 'Compile entry returned without proof; never infer success from exit0'}
 $proof=Get-Content -LiteralPath $proofFile -Raw|ConvertFrom-Json
 if($proof.status -cne 'WINDOWS_COMPILE_AND_PURE_CONTROLS_ONLY' -or $proof.packetManifestSha256 -cne $manifestExpected -or $proof.hostStarted -ne $false -or $proof.uiaInvoked -ne $false -or $proof.productRun -ne $false){throw 'Wrong/incomplete compile proof'}
 $required=@('M77Watch.exact.dll','M77Watch.trace.dll','HostControl.dll','build/Release/m60_main_exact.exe','build/Release/m60_main_trace.exe','build/Release/m60_candidate_exact.exe','build/Release/m60_candidate_trace.exe')
 if(Compare-Object @($required|Sort-Object) @($proof.files.path|Sort-Object)){throw 'Four host EXEs and three managed DLL identities required'}
 foreach($f in $proof.files){if((Hash (Join-Path $compile $f.path)) -cne $f.sha256){throw 'Compile output hash mismatch'}}
 $controls=Get-Content -LiteralPath (Join-Path $compile 'pure-controls.json') -Raw|ConvertFrom-Json
 if(@($controls.checks).Count -ne 58 -or @($controls.checks|Where-Object passed -ne $true).Count){throw 'Pure controls missing/failed'}
 $result.status='EXACT_V2_COMPILE_AND_58_PURE_CONTROLS_PASS_ONLY';$result.compileProofSha256=Hash $proofFile;$result.compiled=$proof.files
}catch{
 $result.error="$_";if($result.status -ceq 'UNVERIFIED'){$result.status='FAILED_OR_MISSING_COMPILE_EVIDENCE'}
 $_|Format-List * -Force|Out-File -LiteralPath (Join-Path $root 'adapter-error.txt') -Encoding utf8
}finally{
 Save (Join-Path $root 'ADAPTER-RESULT.json') $result
 $entries=@(Get-ChildItem -LiteralPath $root -Recurse -File -Force|Where-Object Name -cne 'EXTERNAL-ARTIFACT-MANIFEST.json'|ForEach-Object {@{path=$_.FullName.Substring($root.Length+1).Replace('\','/');bytes=$_.Length;sha256=(Hash $_.FullName)}})
 Save (Join-Path $root 'EXTERNAL-ARTIFACT-MANIFEST.json') @{scope='HOSTED_EXACT_PACKET_COMPILE_ONLY';run=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;files=$entries;hostStarted=$false;productRun=$false;uiaTarget=$false}
}
if($result.status -cne 'EXACT_V2_COMPILE_AND_58_PURE_CONTROLS_PASS_ONLY'){exit 1}
