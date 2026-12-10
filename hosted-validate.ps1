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
 if((Hash (Join-Path $root 'payload.zip')) -cne '15f99117babbbffea01811980e470cc814ae0eeee0e7c7bff5b558fadb1ce91e'){throw 'Sealed ZIP differs'}
 Expand-Archive -LiteralPath (Join-Path $root 'payload.zip') -DestinationPath (Join-Path $root 'unpacked')
 $source=Join-Path $root 'unpacked/preservation-observer-v3'
 $manifest='acf8c86497a2e7e12d9b1c485d6a5a4b72afc70f4e8232cbfa8bb4cc615b3dab'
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
 & (Join-Path $source 'Validate-PreservationOnly.ps1') -ExpectedManifestSha256 $manifest -EvidenceRoot $validation
 $returned=$true
 # Check the genuine emitted result with the exact same sealed metadata predicate.
 . (Join-Path $source 'observer/Preservation.Common.ps1')
 $proofFile=Join-Path $validation 'PRESERVATION-WINDOWS-VALIDATION.json'
 $proof=Get-Content -LiteralPath $proofFile -Raw -Encoding UTF8|ConvertFrom-Json
 $controls=Get-Content -LiteralPath (Join-Path $validation 'Windows.Controls.json') -Raw -Encoding UTF8|ConvertFrom-Json
 if(!(P-TestProofBundle $proof $controls $manifest (Hash (Join-Path $source 'observer/Preservation.cs')) (Hash (Join-Path $source 'derived/Run-Continuity.ps1')) (Hash (Join-Path $validation 'Preservation.dll')) (Hash (Join-Path $validation 'Windows.Controls.json')))){throw 'Emitted proof did not pass exact sealed metadata validator'}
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
  $streams=New-Object Collections.Generic.List[object]
  while($stack.Count){
   $dir=$stack.Pop()
   try{$entries=@(Get-ChildItem -LiteralPath $dir -Force)}catch{$exportErrors.Add(@{path=$dir;operation='enumerate';error="$($_.Exception)"});continue}
   foreach($item in $entries){
    $relative=$item.FullName.Substring($validation.Length+1);$destination=Join-Path $copyRoot $relative
    if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){$reparse.Add(@{path=$relative;attributes=$item.Attributes.ToString();target=$item.Target;followed=$false});continue}
    if($item.PSIsContainer){[void][IO.Directory]::CreateDirectory($destination);$stack.Push($item.FullName)}else{
     try{[void][IO.Directory]::CreateDirectory((Split-Path -Parent $destination));[IO.File]::Copy($item.FullName,$destination,$false)}catch{$exportErrors.Add(@{path=$relative;operation='copy ordinary bytes';error="$($_.Exception)"})}
    }
    # Only exact ADS names created by sealed owned NTFS fixtures; no owner paths.
    if($relative -like 'owned-fixtures-*'){
     $names=if($item.PSIsContainer){@('directory-meta')}elseif($item.Name -ceq 'library.json'){@('meta','extra')}else{@()}
     foreach($name in $names){
      $path=$item.FullName+':'+$name
      try {
       $bytes=[IO.File]::ReadAllBytes($path)
       $id=$streams.Count.ToString('D4');$export=Join-Path $output ('ads-export/'+$id+'.bin');[void][IO.Directory]::CreateDirectory((Split-Path -Parent $export));[IO.File]::WriteAllBytes($export,$bytes)
       $streams.Add(@{objectPath=$relative;stream=$name;status='EXPORTED_OWNED_FIXTURE_BYTES';bytes=$bytes.Length;sha256=(Hash $export);export=('ads-export/'+$id+'.bin')})
      } catch {
       $exception=$_.Exception;while($exception.InnerException){$exception=$exception.InnerException}
       if($exception -is [IO.FileNotFoundException] -or $exception -is [IO.DirectoryNotFoundException]){$streams.Add(@{objectPath=$relative;stream=$name;status='NOT_PRESENT_AT_EXPORT';error=$exception.Message})}
       else{$exportErrors.Add(@{path=$relative;stream=$name;operation='owned ADS export';error=$exception.ToString()})}
      }
     }
    }
   }
  }
  Json (Join-Path $output 'reparse-export.json') @{entries=$reparse.ToArray();followed=$false;scope='Raw fixture junction metadata only; no traversal or cleanup'}
  Json (Join-Path $output 'ads-export.json') @{entries=$streams.ToArray();scope='Post-validation diagnostic copy of exact fixture-created ADS names; not a substitute for boundary hashes; reads may affect fixture access times'}
 }
 Json (Join-Path $output 'export-errors.json') $exportErrors.ToArray()
 Json (Join-Path $output 'execution-result.json') @{entryReturned=$returned;emittedProofAccepted=$validated;error=$failure;immutableSourceUnchanged=$unchanged;exportErrorCount=$exportErrors.Count;entryInvocations=1;caseRetries=0;startTick=$start;stopTick=[Diagnostics.Stopwatch]::GetTimestamp();frequency=[Diagnostics.Stopwatch]::Frequency;ownerProfileRead=$false;productRun=$false;deviceInput=$false;saclRead=$false;policyChanged=$false;timestampSetterUsed=$false;fixturesRetained=$validation;fixtureCleanup='No delete or unknown cleanup; fixture data retained/exported';scope='Validation-only; actual owner preservation and continuity NOT_TESTED'}
 Stop-Transcript|Out-Null
}
if(!$validated -or $unchanged -ne $true -or $exportErrors.Count){exit 1}
