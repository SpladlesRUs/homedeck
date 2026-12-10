$ErrorActionPreference='Stop'
if($PSVersionTable.PSEdition -cne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1 -or [IntPtr]::Size -ne 8){throw 'Windows PowerShell 5.1 x64 required'}
$root=$PSScriptRoot
$output=Join-Path $root 'evidence'
$inputs=Join-Path $root 'unpacked'
New-Item -ItemType Directory $output,$inputs | Out-Null
Start-Transcript -LiteralPath (Join-Path $output 'runtime-transcript.txt')
$start=[Diagnostics.Stopwatch]::GetTimestamp()
$success=$false
function Hash($Path){return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Json($Path,$Value){$Value|ConvertTo-Json -Depth 50|Set-Content -LiteralPath $Path -Encoding UTF8}
try {
 $transport=Get-Content -LiteralPath (Join-Path $root 'TRANSPORT.json') -Raw|ConvertFrom-Json
 foreach($f in $transport.files){$p=Join-Path $root $f.path;if((Get-Item -LiteralPath $p).Length -ne $f.bytes -or (Hash $p) -cne $f.sha256){throw "Transport mismatch: $($f.path)"}}
 foreach($name in @('base','continuity','shared','parents')){Expand-Archive -LiteralPath (Join-Path $root ($name+'.zip')) -DestinationPath (Join-Path $inputs $name)}
 $base=Join-Path $inputs 'base/kit';$cont=Join-Path $inputs 'continuity/adapter';$shared=Join-Path $inputs 'shared/overlay';$parents=Join-Path $inputs 'parents'
 $remote=Get-Content -LiteralPath (Join-Path $root 'PARENT-REMOTE-MANIFEST.json') -Raw|ConvertFrom-Json
 foreach($f in $remote.files){$p=Join-Path $parents $f.path;if((Get-Item -LiteralPath $p).Length -ne $f.bytes -or (Hash $p) -cne $f.sha256){throw "Original parent mismatch: $($f.path)"}}
 $baseProof=Join-Path $parents 'M60-validation-ctx_96b6d307a9ab/evidence/WINDOWS-VALIDATION.json'
 $contProof=Join-Path $parents 'M60-continuity-review-v2-ctx_677538467d88/evidence/OVERLAY-WINDOWS-VALIDATION.json'
 if((Hash $baseProof) -cne '4b2a0770639a63b262d1cd8e12658046ddeeb13e2e41a056456ae5df4c1673e9' -or (Hash $contProof) -cne 'dbdc8a623f1bb851c411f1a8f692716fb484d2bdec5d08303f01eb1806e55714'){throw 'Genuine prerequisite proof pins differ'}
 $before=@(Get-ChildItem -LiteralPath $inputs -File -Recurse -Force|ForEach-Object {@{path=$_.FullName.Substring($inputs.Length+1);bytes=$_.Length;sha256=(Hash $_.FullName)}})
 Json (Join-Path $output 'immutable-inputs-before.json') $before
 Copy-Item -LiteralPath (Join-Path $root 'TRANSPORT.json'),(Join-Path $root 'PARENT-REMOTE-MANIFEST.json') -Destination $output
 Copy-Item -LiteralPath $parents -Destination (Join-Path $output 'original-parent-proofs') -Recurse
 Copy-Item -LiteralPath (Join-Path $shared 'SHARED-READ-MANIFEST.json'),(Join-Path $base 'KIT-MANIFEST.json'),(Join-Path $cont 'OVERLAY-MANIFEST.json') -Destination $output
 $compilers=@();foreach($framework in @('Framework64','Framework')){$p=Join-Path $env:WINDIR ('Microsoft.NET/'+$framework+'/v4.0.30319/csc.exe');if(Test-Path -LiteralPath $p){$f=Get-Item -LiteralPath $p;$compilers+=@{path=$p;sha256=(Hash $p);fileVersion=$f.VersionInfo.FileVersion;productVersion=$f.VersionInfo.ProductVersion}}}
 Json (Join-Path $output 'host-provenance.json') @{commit=$env:GITHUB_SHA;runId=$env:GITHUB_RUN_ID;runAttempt=$env:GITHUB_RUN_ATTEMPT;repository=$env:GITHUB_REPOSITORY;imageOS=$env:ImageOS;imageVersion=$env:ImageVersion;runnerOS=$env:RUNNER_OS;psVersion=$PSVersionTable.PSVersion.ToString();edition=$PSVersionTable.PSEdition;clr=$PSVersionTable.CLRVersion.ToString();os=[Environment]::OSVersion.VersionString;bitness=([IntPtr]::Size*8);processPath=(Get-Process -Id $PID).Path;compilers=$compilers;startTick=$start;frequency=[Diagnostics.Stopwatch]::Frequency;productRun=$false;targetRead=$false;deviceInput=$false;scope='Exact sealed Windows-only validator; original dependency binaries hashed only, never loaded or launched'}
 $validation=New-Item -ItemType Directory (Join-Path $output 'validation')
 & (Join-Path $shared 'Validate-SharedReaderOnly.ps1') -BaseKit $base -ContinuityRoot $cont -BaseWindowsValidation $baseProof -ContinuityWindowsValidation $contProof -EvidenceRoot $validation.FullName
 # Validate emitted evidence using the exact sealed runtime validator, metadata only.
 . (Join-Path $base 'operations/Common.ps1')
 . (Join-Path $cont 'Continuity.Common.ps1')
 . (Join-Path $shared 'Shared.Common.ps1')
 Assert-SharedOriginalProofScalars $base $cont $baseProof $contProof
 Assert-SharedReaderValidation $shared $base $cont (Join-Path $validation.FullName 'SHARED-READ-WINDOWS-VALIDATION.json') $baseProof $contProof
 $success=$true
} catch {
 Json (Join-Path $output 'raw-failure.json') @{message=$_.ToString();exception=$_.Exception.ToString();scriptStackTrace=$_.ScriptStackTrace;position=$_.InvocationInfo.PositionMessage;fullyQualifiedErrorId=$_.FullyQualifiedErrorId;tick=[Diagnostics.Stopwatch]::GetTimestamp()}
 Write-Error -ErrorRecord $_ -ErrorAction Continue
 throw
} finally {
 $unchanged=$null
 if($before){$unchanged=$true;foreach($f in $before){$p=Join-Path $inputs $f.path;if(!(Test-Path -LiteralPath $p) -or (Get-Item -LiteralPath $p).Length -ne $f.bytes -or (Hash $p) -cne $f.sha256){$unchanged=$false}}}
 $leftovers=@(Get-ChildItem -LiteralPath ([IO.Path]::GetTempPath()) -Directory -Filter 'real-proof-scalars-*' -ErrorAction SilentlyContinue|Select-Object -ExpandProperty FullName)
 $fixtureLeftovers=@(Get-ChildItem -LiteralPath $output -Directory -Recurse -Filter 'shared-handles-*' -ErrorAction SilentlyContinue|Select-Object -ExpandProperty FullName)
 Json (Join-Path $output 'execution-result.json') @{validationReturnedAndProofAccepted=$success;immutableInputsUnchanged=$unchanged;metadataFixtureLeftovers=$leftovers;handleFixtureLeftovers=$fixtureLeftovers;startTick=$start;stopTick=[Diagnostics.Stopwatch]::GetTimestamp();frequency=[Diagnostics.Stopwatch]::Frequency;caseRetries=0;productRun=$false;targetRead=$false;deviceInput=$false;ownerStateTouched=$false;scope='Validation-only synthetic local files; no owner profile/registry/environment mutation requested'}
 Stop-Transcript
}
if(!$success -or $unchanged -ne $true -or $leftovers.Count -or $fixtureLeftovers.Count){throw 'Validation or immutable-input/fixture cleanup evidence failed'}
