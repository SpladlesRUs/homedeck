$ErrorActionPreference='Stop'
function Hash($p){(Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Save($p,$x){[IO.File]::WriteAllText($p,(ConvertTo-Json -InputObject $x -Depth 45),[Text.UTF8Encoding]::new($false))}
function Need([bool]$ok,$message){if(!$ok){throw $message}}
function Equal($a,$b){return ($a -is [string] -and $b -is [string] -and [string]::Equals($a,$b,[StringComparison]::Ordinal))}
function Check-Inventory($directory,$name,$pin){
 Need (Equal (Hash (Join-Path $directory $name)) $pin) 'Exact inventory pin differs'
 $m=Get-Content -LiteralPath (Join-Path $directory $name) -Raw|ConvertFrom-Json
 $expected=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
 foreach($f in $m.files){
  Need ($f.path -is [string] -and ![IO.Path]::IsPathRooted($f.path) -and $f.path -cnotmatch '(^|/)\.{1,2}(/|$)|[:\\\x00-\x1f]' -and $expected.Add($f.path)) 'Unsafe/duplicate transport inventory path'
  $p=Join-Path $directory $f.path;$i=Get-Item -LiteralPath $p -Force
  Need (!$i.PSIsContainer -and !(($i.Attributes -band [IO.FileAttributes]::ReparsePoint)) -and $i.Length -eq $f.bytes -and (Equal (Hash $p) $f.sha256)) ('Transport bytes differ: '+$f.path)
 }
 $actual=[Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
 foreach($i in Get-ChildItem -LiteralPath $directory -Recurse -Force){
  Need (!(($i.Attributes -band [IO.FileAttributes]::ReparsePoint))) 'Transport reparse entry refused'
  if(!$i.PSIsContainer){$relative=$i.FullName.Substring($directory.Length+1).Replace('\','/');if(![string]::Equals($relative,$name,[StringComparison]::Ordinal)){Need ($actual.Add($relative)) 'Duplicate actual transport entry'}}
 }
 Need ($actual.SetEquals($expected)) 'Extra/missing ordinal transport entry'
 return $expected.Count
}
function Extract-Exact($zip,$destination,$pin,$count){
 Need (Equal (Hash $zip) $pin) 'Transport ZIP pin differs'
 $archive=[IO.Compression.ZipFile]::OpenRead($zip)
 try{
  $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach($entry in $archive.Entries){$n=$entry.FullName;Need ($n -is [string] -and ![IO.Path]::IsPathRooted($n) -and $n -cnotmatch '(^|/)\.{1,2}(/|$)|[:\\\x00-\x1f]' -and $names.Add($n)) 'Unsafe/duplicate ZIP entry'}
  Need ($names.Count -eq $count) 'Wrong exact archive count'
 }finally{$archive.Dispose()}
 [IO.Compression.ZipFile]::ExtractToDirectory($zip,$destination)
}
$sourcePin='f11a130e15bbc6dd1b7651cc8fde53ed2d6c35f798cfef5be3e7be0bd559092c'
$outerPin='f518ea47091fdf658d3885a38d8f487183bfa5959f3a666c60f5771337d533fa'
$artifactPin='31bc01eb0288bb0977bb23ed2f8e12d945c314e14a6852941f7560cb9f318bfe'
$root=Join-Path $env:RUNNER_TEMP "m60-fresh-binding-v2-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"
Need (!(Test-Path -LiteralPath $root)) 'Never reuse validation output'
[void](New-Item -ItemType Directory $root)
"M60_ARTIFACT_ROOT=$root"|Out-File -LiteralPath $env:GITHUB_ENV -Encoding utf8 -Append
$started=$false;$failed=$true
$result=@{scope='EXACT_V2_MANAGED_BINDING_ADMISSION_FRAMEWORK_METADATA_VALIDATION_ONLY';status='UNVERIFIED';runId=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;hostOrClientStarted=$false;diagnosticChildStarted=$false;uiaTargetQueried=$false;nativeTargetCalled=$false;deviceActivity=$false;productRun=$false;packetEdited=$false;phaseExit=$null}
try{
 Start-Transcript -LiteralPath (Join-Path $root 'adapter-transcript.txt')|Out-Null;$started=$true
 Need ($env:OS -eq 'Windows_NT' -and $PSVersionTable.PSEdition -eq 'Desktop' -and $PSVersionTable.PSVersion.Major -eq 5 -and $PSVersionTable.PSVersion.Minor -eq 1 -and [IntPtr]::Size -eq 8) 'Windows PowerShell5.1 x64 required'
 $shell=Join-Path $PSHOME 'powershell.exe';$csc=Join-Path $env:WINDIR 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
 Save (Join-Path $root 'RUNNER-IDENTITY.json') @{powershell=$PSVersionTable.PSVersion.ToString();edition=$PSVersionTable.PSEdition;bits=64;clr=[Environment]::Version.ToString();windows=[Environment]::OSVersion.VersionString;imageOS=$env:ImageOS;imageVersion=$env:ImageVersion;shell=$shell;shellSha256=(Hash $shell);cscPath=$csc;cscSha256=(Hash $csc);cscVersion=(Get-Item -LiteralPath $csc).VersionInfo.FileVersion;automationAssembly=[Management.Automation.PSObject].Assembly.Location;automationAssemblySha256=(Hash ([Management.Automation.PSObject].Assembly.Location));frameworkAssembly=[object].Assembly.Location;frameworkAssemblySha256=(Hash ([object].Assembly.Location));noToolsInstalled=$true;noNativeRebuild=$true}
 Copy-Item -LiteralPath $PSCommandPath -Destination (Join-Path $root 'adapter.ps1')
 $sourceZip=Join-Path $PSScriptRoot 'source.zip';$bundleZip=Join-Path $PSScriptRoot 'accepted-artifact.zip'
 Copy-Item -LiteralPath $sourceZip,$bundleZip -Destination $root
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $packet=Join-Path $root 'source';$bundle=Join-Path $root 'accepted-artifact'
 Extract-Exact $sourceZip $packet 'd6adc616e4175dfe4587c470d519a04aed9e9381609c6331992b6ef14a3805a6' 107
 Extract-Exact $bundleZip $bundle '248725a4e9015ca07fa823749a8cbdecf2cc6567b8c15dcdb7e8cfa8e2e3a8f2' 611
 $outerCount=Check-Inventory $packet 'MANIFEST.json' $outerPin
 $kit=Join-Path $packet 'kit';$kitCount=Check-Inventory $kit 'MANIFEST.json' $sourcePin
 $bundleCount=Check-Inventory $bundle 'EXTERNAL-ARTIFACT-MANIFEST.json' $artifactPin
 Get-ChildItem -LiteralPath $packet,$bundle -Recurse -File -Force|ForEach-Object {$_.IsReadOnly=$true}
 Save (Join-Path $root 'INPUTS-VERIFIED-BEFORE.json') @{outerManifest=$outerPin;kitManifest=$sourcePin;artifactManifest=$artifactPin;outerFiles=$outerCount;kitFiles=$kitCount;bundleFiles=$bundleCount;allInputsExact=$true}
 $validation=(New-Item -ItemType Directory (Join-Path $root 'validation')).FullName
 $entry=Join-Path $kit 'Validate-RuntimeBinding.ps1'
 $entryArguments=@('-NoProfile','-STA','-ExecutionPolicy','Bypass','-File',$entry,'-ProofBundle',$bundle,'-EvidenceRoot',$validation,'-ExpectedManifestSha256',$sourcePin)
 $phase=@{scope='ONE_EXACT_VALIDATION_ENTRY_NO_RETRY';program=$shell;arguments=$entryArguments;sourceSha256=(Hash $entry);startTick=[Diagnostics.Stopwatch]::GetTimestamp();frequency=[Diagnostics.Stopwatch]::Frequency;exit=$null}
 $saved=$ErrorActionPreference
 try{$ErrorActionPreference='Continue';& $shell @entryArguments 1> (Join-Path $root 'validation.stdout.txt') 2> (Join-Path $root 'validation.stderr.txt');$phase.exit=$LASTEXITCODE}
 finally{$ErrorActionPreference=$saved;$phase.returnTick=[Diagnostics.Stopwatch]::GetTimestamp();Save (Join-Path $root 'PHASE.json') $phase}
 $result.phaseExit=$phase.exit
 Need ($phase.exit -is [int] -and $phase.exit -eq 0) 'Raw validation failure or missing direct exit; no retry'
 $proofPath=Join-Path $validation 'RUNTIME-BINDING-VALIDATION.json'
 Need (Test-Path -LiteralPath $proofPath) 'Genuine emitted binding validation proof missing'
 . (Join-Path $kit 'Common.ps1');. (Join-Path $kit 'Observation.ps1');. (Join-Path $kit 'FreshBinding.ps1')
 $constants=Read-FreshObject (Join-Path $kit 'FRESH-BINDING.json');$proof=Read-FreshObject $proofPath
 Need (Test-BindingValidation $proof $sourcePin $constants) 'Genuine validation schema failed'
 foreach($pin in @(@('controlRecordSha256','BINDING-CONTROLS.json'),@('admissionRecordSha256','ADMISSION-CONTROLS.json'),@('derivedSemanticValidationSha256','VALIDATION.json'))){Need (Equal $proof.($pin[0]) (Hash (Join-Path $validation $pin[1]))) 'Actual validation output binding differs'}
 $semantic=Read-FreshObject (Join-Path $validation 'VALIDATION.json')
 Need (@($semantic.parses).Count -eq 20 -and $semantic.lookupControlCount -eq 60 -and $semantic.schemaMetadataControlCount -eq 14) 'Retained semantic/parse coverage missing'
 $equivalence=Read-FreshObject (Join-Path $validation 'EQUIVALENCE.json');Need ($equivalence.passed -eq 100) 'Actual retained equivalence/wait cases missing'
 $null=Check-Inventory $packet 'MANIFEST.json' $outerPin;$null=Check-Inventory $bundle 'EXTERNAL-ARTIFACT-MANIFEST.json' $artifactPin
 Save (Join-Path $root 'INPUTS-VERIFIED-AFTER.json') @{allInputBytesUnchanged=$true;sourceManifest=$sourcePin;artifactManifest=$artifactPin}
 $result.status='GENUINE_WINDOWS_BINDING_VALIDATION_ONLY';$result.bindingProofSha256=Hash $proofPath;$result.bindingControlCount=40;$result.admissionControlCount=154;$result.retainedControlCount=174;$result.parseCount=20;$failed=$false
}catch{
 $result.status='RAW_FAILED_OR_MISSING_VALIDATION_NO_RETRY';$result.error="$_"
 $_|Format-List * -Force|Out-File -LiteralPath (Join-Path $root 'adapter-error.txt') -Encoding utf8
}finally{
 Save (Join-Path $root 'ADAPTER-RESULT.json') $result
 if($started){Stop-Transcript|Out-Null}
 $files=@(Get-ChildItem -LiteralPath $root -Recurse -File -Force|ForEach-Object {@{path=$_.FullName.Substring($root.Length+1).Replace('\','/');bytes=$_.Length;sha256=(Hash $_.FullName)}})
 Save (Join-Path $root 'EXTERNAL-ARTIFACT-MANIFEST.json') @{scope='WINDOWS_VALIDATION_ONLY_NOT_STANDALONE_RUNTIME';runId=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;files=$files;hostOrClientStarted=$false;diagnosticChildStarted=$false;uiaTargetQueried=$false;nativeTargetCalled=$false;deviceActivity=$false;productRun=$false}
}
if($failed){exit 1}
