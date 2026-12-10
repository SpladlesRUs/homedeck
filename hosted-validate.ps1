$ErrorActionPreference='Stop'
if($PSVersionTable.PSEdition -cne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1 -or [IntPtr]::Size -ne 8){throw 'Hosted Windows PowerShell5.1 x64 required'}
$root=$PSScriptRoot;$output=(New-Item -ItemType Directory (Join-Path $root 'evidence')).FullName
function Hash($p){return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Json($p,$v){$v|ConvertTo-Json -Depth 80|Set-Content -LiteralPath $p -Encoding UTF8}
Start-Transcript -LiteralPath (Join-Path $output 'transport-transcript.txt')|Out-Null
$start=[Diagnostics.Stopwatch]::GetTimestamp();$returned=$false;$validated=$false;$validation=$null;$before=$null;$failure=$null
$exportErrors=New-Object Collections.Generic.List[object]
try {
 $transport=Get-Content -LiteralPath (Join-Path $root 'TRANSPORT.json') -Raw -Encoding UTF8|ConvertFrom-Json
 foreach($f in $transport.files){$p=Join-Path $root $f.path;if((Get-Item -LiteralPath $p).Length -ne $f.bytes -or (Hash $p) -cne $f.sha256){throw "Transport mismatch: $($f.path)"}}
 if((Hash (Join-Path $root 'payload.zip')) -cne '611d49abcb7e216ea627e10b6b872bbce495fa157f080a872457768aa77372d6'){throw 'Sealed ZIP differs'}
 Expand-Archive -LiteralPath (Join-Path $root 'payload.zip') -DestinationPath (Join-Path $root 'unpacked')
 $source=Join-Path $root 'unpacked'
 $manifest='25bc768ef08314a0f6014a9bd47deac302b81351cd51c18e8052a6c40605f5b6'
 if((Hash (Join-Path $source 'MANIFEST.json')) -cne $manifest){throw 'Source manifest differs'}
 $before=@(Get-ChildItem -LiteralPath $source -File -Recurse -Force|ForEach-Object {@{path=$_.FullName.Substring($source.Length+1);bytes=$_.Length;sha256=(Hash $_.FullName)}})
 Json (Join-Path $output 'source-before.json') $before
 $validation=(New-Item -ItemType Directory (Join-Path ([IO.Path]::GetTempPath()) ('preservation-only-'+[guid]::NewGuid().ToString('N')))).FullName
 $drive=[IO.DriveInfo]::new([IO.Path]::GetPathRoot($validation))
 if($drive.DriveFormat -cne 'NTFS'){throw 'Actual owned fixture location must be NTFS'}
 $volume=$null;$volumeError=$null
 try{$volume=Get-Volume -DriveLetter $drive.Name.Substring(0,1)|Select-Object DriveLetter,FileSystem,FileSystemLabel,UniqueId,Path,Size}catch{$volumeError="$($_.Exception)"}
 $compilers=@();foreach($framework in 'Framework64','Framework'){$p=Join-Path $env:WINDIR "Microsoft.NET/$framework/v4.0.30319/csc.exe";if(Test-Path -LiteralPath $p){$f=Get-Item -LiteralPath $p;$compilers+=@{path=$p;sha256=(Hash $p);fileVersion=$f.VersionInfo.FileVersion;productVersion=$f.VersionInfo.ProductVersion}}}
 Json (Join-Path $output 'host-provenance.json') @{runId=$env:GITHUB_RUN_ID;runAttempt=$env:GITHUB_RUN_ATTEMPT;commit=$env:GITHUB_SHA;imageOS=$env:ImageOS;imageVersion=$env:ImageVersion;psVersion=$PSVersionTable.PSVersion.ToString();edition=$PSVersionTable.PSEdition;clr=$PSVersionTable.CLRVersion.ToString();os=[Environment]::OSVersion.VersionString;bitness=64;processPath=(Get-Process -Id $PID).Path;fixtureRoot=$validation;driveName=$drive.Name;driveFormat=$drive.DriveFormat;volume=$volume;volumeQueryError=$volumeError;compilerCandidates=$compilers;scope='Exact sealed file-only fixture validator, no owner/product target';ownerProfileRead=$false;productRun=$false;deviceInput=$false;frequency=[Diagnostics.Stopwatch]::Frequency;startTick=$start}
 Copy-Item -LiteralPath (Join-Path $root 'TRANSPORT.json'),(Join-Path $root 'SOURCE-ACCEPTANCE.md'),(Join-Path $source 'MANIFEST.json') -Destination $output
 # Exact accepted Python source comparison against the immutable bound v3 parent.
 if((Hash (Join-Path $root 'parent-v3.zip')) -cne '9ec6c7bf8d89c831fc10e62800f35487befba547f6d36e834bdd4087491fb908'){throw 'Immutable parent ZIP differs'}
 $parent=Join-Path $root 'parent-v3';Expand-Archive -LiteralPath (Join-Path $root 'parent-v3.zip') -DestinationPath $parent
 if((Hash (Join-Path $parent 'MANIFEST.json')) -cne '561ad4f5f837376a36532f35e0d54bb4c6166c4812ffc0c570669fa0367ad810'){throw 'Immutable parent manifest differs'}
 $parentManifest=Get-Content -LiteralPath (Join-Path $parent 'MANIFEST.json') -Raw -Encoding UTF8|ConvertFrom-Json
 foreach($f in $parentManifest.files){$p=Join-Path $parent $f.path;if((Get-Item -LiteralPath $p).Length -ne $f.bytes -or (Hash $p) -cne $f.sha256){throw 'Immutable parent payload differs'}}
 $python=(Get-Command python -ErrorAction Stop).Source
 & $python --version 1> (Join-Path $output 'python-version.stdout.txt') 2> (Join-Path $output 'python-version.stderr.txt');$pythonVersionExit=$LASTEXITCODE
 if($pythonVersionExit -ne 0){throw 'Existing hosted Python version query failed'}
 & $python (Join-Path $source 'tests/Producer.Source.Controls.py') $source $parent (Join-Path $output 'Producer.Source.Controls.json') 1> (Join-Path $output 'source-controls.stdout.txt') 2> (Join-Path $output 'source-controls.stderr.txt');$sourceExit=$LASTEXITCODE
 Json (Join-Path $output 'source-controls-execution.json') @{pythonPath=$python;pythonSha256=(Hash $python);pythonVersionExit=$pythonVersionExit;sourceControlExit=$sourceExit;executions=1;retries=0;scriptSha256=(Hash (Join-Path $source 'tests/Producer.Source.Controls.py'));parentManifestSha256=(Hash (Join-Path $parent 'MANIFEST.json'));scope='Exact accepted source-only comparison; no native or child test'}
 if($sourceExit -ne 0){throw 'Exact source comparison failed; no semantic correction or retry'}
 & (Join-Path $source 'Validate-BoundaryOnly.ps1') -ExpectedManifestSha256 $manifest -EvidenceRoot $validation
 $returned=$true
 # Check the genuine emitted result with the exact same sealed metadata predicate.
 . (Join-Path $source 'observer/Preservation.Common.ps1')
 $proofFile=Join-Path $validation 'PRESERVATION-WINDOWS-VALIDATION.json'
 $proof=Get-Content -LiteralPath $proofFile -Raw -Encoding UTF8|ConvertFrom-Json
 $controls=Get-Content -LiteralPath (Join-Path $validation 'Windows.Controls.json') -Raw -Encoding UTF8|ConvertFrom-Json
 if(!(P-TestProofBundle $proof $controls $manifest (Hash (Join-Path $source 'observer/Preservation.cs')) (Hash (Join-Path $source 'derived/Run-Continuity.ps1')) (Hash (Join-Path $validation 'Preservation.dll')) (Hash (Join-Path $validation 'Windows.Controls.json')))){throw 'Emitted proof did not pass exact sealed metadata validator'}
 . (Join-Path $source 'observer/Boundary.Evidence.ps1')
 if(!(B-TestImplementationEvidence $proof $validation $source)){throw 'Emitted proof failed exact accepted semantic admission gate'}
 $validated=$true
} catch {
 $failure=$_.Exception.ToString()
 Json (Join-Path $output 'raw-failure.json') @{message=$_.ToString();exception=$failure;position=$_.InvocationInfo.PositionMessage;stack=$_.ScriptStackTrace;tick=[Diagnostics.Stopwatch]::GetTimestamp()}
 Write-Error -ErrorRecord $_ -ErrorAction Continue
} finally {
 $unchanged=$null
 if($before){$unchanged=(@(Get-ChildItem -LiteralPath $source -File -Recurse -Force).Count -eq $before.Count);foreach($f in $before){$p=Join-Path $source $f.path;if(!(Test-Path -LiteralPath $p) -or (Get-Item -LiteralPath $p).Length -ne $f.bytes -or (Hash $p) -cne $f.sha256){$unchanged=$false}}}
 if($validation -and (Test-Path -LiteralPath $validation)){
  # Transport snapshot only: don't follow fixture junctions, mutate inputs or retry cases.
  $copyRoot=(New-Item -ItemType Directory (Join-Path $output 'validation')).FullName
  $stack=New-Object Collections.Generic.Stack[string];$stack.Push($validation)
  $reparse=New-Object Collections.Generic.List[object]
  while($stack.Count){
   $dir=$stack.Pop()
   try{$entries=@(Get-ChildItem -LiteralPath $dir -Force)}catch{$exportErrors.Add(@{path=$dir;operation='enumerate';error="$($_.Exception)"});continue}
   foreach($item in $entries){
    $relative=$item.FullName.Substring($validation.Length+1);$destination=Join-Path $copyRoot $relative
    if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){$reparse.Add(@{path=$relative;attributes=$item.Attributes.ToString();target=$item.Target;followed=$false});continue}
    if($item.PSIsContainer){[void][IO.Directory]::CreateDirectory($destination);$stack.Push($item.FullName)}else{
     try{[void][IO.Directory]::CreateDirectory((Split-Path -Parent $destination));[IO.File]::Copy($item.FullName,$destination,$false)}catch{$exportErrors.Add(@{path=$relative;operation='copy ordinary bytes';error="$($_.Exception)"})}
    }
    # Native ADS exports and journals are copied above as ordinary evidence files.

   }
  }
  Json (Join-Path $output 'reparse-export.json') @{entries=$reparse.ToArray();followed=$false;scope='Raw fixture junction metadata only; no traversal or cleanup'}
  Json (Join-Path $output 'ads-export-source.json') @{scope='Exact sealed native helper exports copied as ordinary bytes; no transport ADS path-string API';paths=@('validation/fixture-io-ads-export','validation/observer-fixture-ads-export');notObserverPass=$true}
 }
 Json (Join-Path $output 'export-errors.json') $exportErrors.ToArray()
 Json (Join-Path $output 'actual-host-assemblies.json') @([AppDomain]::CurrentDomain.GetAssemblies()|ForEach-Object {@{fullName=$_.FullName;location=$_.Location;dynamic=$_.IsDynamic}})
 Json (Join-Path $output 'execution-result.json') @{entryReturned=$returned;emittedProofAccepted=$validated;error=$failure;immutableSourceUnchanged=$unchanged;exportErrorCount=$exportErrors.Count;entryInvocations=1;caseRetries=0;startTick=$start;stopTick=[Diagnostics.Stopwatch]::GetTimestamp();frequency=[Diagnostics.Stopwatch]::Frequency;ownerProfileRead=$false;productRun=$false;deviceInput=$false;saclRead=$false;policyChanged=$false;timestampSetterUsed=$false;fixturesRetained=$validation;fixtureCleanup='No delete or unknown cleanup; fixture data retained/exported';scope='Validation-only; actual owner preservation and continuity NOT_TESTED'}
 Stop-Transcript|Out-Null
}
if(!$validated -or $unchanged -ne $true -or $exportErrors.Count){exit 1}
