$ErrorActionPreference='Stop'
$root=Join-Path $env:RUNNER_TEMP "m60-parent-v10-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"
function Hash($p){return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Save($p,$v){[IO.File]::WriteAllText($p,(ConvertTo-Json -InputObject $v -Depth 100),[Text.UTF8Encoding]::new($false))}
function Need([bool]$v,$message){if(!$v){throw $message}}
function CheckZip($path,$count){
 $a=[IO.Compression.ZipFile]::OpenRead($path)
 try{$seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase);foreach($e in $a.Entries){$n=$e.FullName;Need ($n.Length -gt 0 -and !$n.Contains('\') -and ![IO.Path]::IsPathRooted($n) -and $n -notmatch '(^|/)\.\.?(/|$)' -and $seen.Add($n)) 'Unsafe/duplicate input ZIP member'};Need ($seen.Count -eq $count) 'Exact input ZIP count differs'}finally{$a.Dispose()}
}
$status=@{scope='EXACT_SEALED_PARENT_V10_NO_TARGET_TRANSPORT';runId=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;stage='INITIAL';entryInvocations=0;entryReturned=$false;directExit=$null;error=$null;proofPresent=$false;proofAccepted=$false;runtimeReady=$false;nativeInvoked=$false;diagnosticChildRun=$false;ownerProfileRead=$false;productRun=$false;deviceInput=$false}
Start-Transcript -LiteralPath (Join-Path $root 'transport-transcript.txt') -NoClobber|Out-Null
try{
 Need ($env:OS -ceq 'Windows_NT' -and $PSVersionTable.PSEdition -ceq 'Desktop' -and $PSVersionTable.PSVersion.Major -eq 5 -and $PSVersionTable.PSVersion.Minor -eq 1 -and [IntPtr]::Size -eq 8) 'Existing Windows Desktop5.1 x64 required'
 $status.stage='INPUT_IDENTITY'
 $inputs=Join-Path $root 'inputs';$null=New-Item -ItemType Directory -Path $inputs
 $zip=Join-Path $inputs 'source.zip';Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'source.zip') -Destination $zip
 Need ((Hash $zip) -ceq '481763a1e3eacd819f856a1abea10f8ef260abe960891a4193466beb524bdb48') 'Exact accepted ZIP differs'
 $review=Join-Path $PSScriptRoot 'ACCEPTED-SOURCE-REVIEW.md';Need ((Hash $review) -ceq 'e12c274669329dc512df1c4aa70b13cc7f8079ac3f5db62fa012ed36afa0ea8b') 'Exact source review differs'
 Copy-Item -LiteralPath $review -Destination $inputs
 $reviewPins=Join-Path $PSScriptRoot 'ACCEPTED-SOURCE-REVIEW-PINS.json';Need ((Hash $reviewPins) -ceq 'fe95c67711b9c51661cd6b22a16a73ee6cfeaa35653b0be951f2bcffdd2d0f44') 'Exact review PINS differ';Copy-Item -LiteralPath $reviewPins -Destination $inputs
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $status.stage='MATCHED_ARCHIVE_EXACT_BYTE_TRANSPORT'
 $chunkIndex=Join-Path $PSScriptRoot 'CHUNK-INDEX.json'
 Need ((Hash $chunkIndex) -ceq '4509062c3acfa2e36256dfe18cad81c03b38dcf7a64b6c34ddc8b89e5714c144') 'Exact transport chunk inventory differs'
 $chunks=ConvertFrom-Json -InputObject ([IO.File]::ReadAllText($chunkIndex))
 $matchedZip=Join-Path $inputs 'matched-inputs.zip';$stream=[IO.File]::Open($matchedZip,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read)
 try{
  foreach($part in $chunks.files){
   $file=Join-Path $PSScriptRoot $part.name
   Need ((Get-Item -LiteralPath $file -Force).Length -eq $part.bytes -and (Hash $file) -ceq $part.sha256) 'Raw transport part differs'
   $read=[IO.File]::OpenRead($file);try{$read.CopyTo($stream)}finally{$read.Dispose()}
  };$stream.Flush($true)
 }finally{$stream.Dispose()}
 Need ((Get-Item -LiteralPath $matchedZip).Length -eq 657304421 -and (Hash $matchedZip) -ceq '829eb4f77c0e952554f2360c7305b136f9c3d5da342a281b8471ec5619f941c9') 'Complete accepted companion archive differs'
 CheckZip $matchedZip 675
 $archive=[IO.Compression.ZipFile]::OpenRead($zip)
 try{$seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase);foreach($entry in $archive.Entries){$n=$entry.FullName;Need ($n.Length -gt 0 -and !$n.Contains('\') -and ![IO.Path]::IsPathRooted($n) -and $n -notmatch '(^|/)\.\.?(/|$)' -and $seen.Add($n)) 'Unsafe or duplicate ZIP member'};Need ($seen.Count -eq 1469) 'Exact ZIP inventory count differs'}finally{$archive.Dispose()}
 $status.stage='EXACT_EXPANSION_AND_SOURCE_ADMISSION'
 $source=Join-Path $root 'source';Expand-Archive -LiteralPath $zip -DestinationPath $source
 . (Join-Path $source 'producer/Proof.Common.ps1')
 $pin='0f992ca622ac7f14fbb1529b4b90464861fc5856b5554d3172b5662319e427b7'
 Q-Inventory $source $pin
 $matched=Join-Path $root 'matched-inputs';Expand-Archive -LiteralPath $matchedZip -DestinationPath $matched
 . (Join-Path $source 'producer/MatchedInputs.ps1')
 $matchedRecord=Q-MatchedInputs $matched
 Save (Join-Path $root 'MATCHED-BEFORE.json') $matchedRecord
 Save (Join-Path $root 'SOURCE-BEFORE.json') @{zipSha256=(Hash $zip);manifestSha256=(Hash (Join-Path $source 'MANIFEST.json'));reviewSha256=(Hash $review);payloadFiles=1468;runtime=(Q-Runtime);entrySha256=(Hash (Join-Path $source 'producer/Capture-HostEntry.ps1'));parentManifestSha256=(Hash (Join-Path $source 'inputs/parent-v4/MANIFEST.json'));prior1092RowsScope='RETAINED_HISTORICAL_UNTIL_ACTUAL_CURRENT_GROUPS_EXECUTE';runtimeReady=$false}
 $status.stage='EXACT_NO_TARGET_ENTRY_ONCE';$status.entryInvocations=1
 $hostCapture=Join-Path $root 'host-capture';$capture=Join-Path $root 'inner-capture';$output=Join-Path $root 'validation'
 & (Join-Path $source 'producer/Capture-HostEntry.ps1') -RunAssignedValidation -ExpectedManifestSha256 $pin -MatchedInputsRoot $matched -HostCaptureRoot $hostCapture -CaptureRoot $capture -OutputRoot $output 1> (Join-Path $root 'entry.stdout.txt') 2> (Join-Path $root 'entry.stderr.txt')
 $status.directExit=$LASTEXITCODE;$status.entryReturned=$true
 Save (Join-Path $root 'DIRECT-ENTRY-EXIT.json') @{returned=$true;exit=$status.directExit;scope='VALIDATION_INTERPRETER_EXIT_NOT_CSC_OR_PROVIDER_TIMING';invocations=1}
 Need ($status.directExit -is [int] -and $status.directExit -eq 0) 'Original no-target entry failed or exit unavailable; no retry'
 $status.stage='GENUINE_PROOF_ADMISSION'
 $file=Join-Path $output 'PROOF.json';$status.proofPresent=Test-Path -LiteralPath $file;Need $status.proofPresent 'No genuine producer proof emitted'
 . (Join-Path $source 'producer/Require-Complete.Definition.ps1')
 $assembly=Join-Path $output 'ParentProduction.dll';$parent=Hash (Join-Path $source 'inputs/parent-v4/MANIFEST.json')
 $proof=Q-RequirePurePhase $pin $parent (Hash $assembly) $file (Hash $file)
 $status.proofSha256=Hash $file;$status.productionAssemblySha256=Hash $assembly;$status.proofAccepted=$true
 $status.stage='COMPLETE_NO_TARGET_VALIDATION_ONLY'
}catch{$status.error=$_.Exception.ToString();$status.failedStage=$status.stage;Save (Join-Path $root 'TRANSPORT-FAILURE.json') $status;throw}
finally{
 try{if($matched -and (Test-Path -LiteralPath (Join-Path $matched 'MANIFEST.json'))){$after=Q-MatchedInputs $matched;Save (Join-Path $root 'MATCHED-AFTER.json') @{manifestSha256=$after.manifestSha256;immutableInputsUnchanged=$true;runtimeReady=$false}}}catch{$status.matchedAfterCheckError=$_.Exception.ToString();if(!$status.error){$status.error=$status.matchedAfterCheckError;throw}}
 try{if($source -and (Test-Path -LiteralPath (Join-Path $source 'MANIFEST.json'))){Q-Inventory $source '0f992ca622ac7f14fbb1529b4b90464861fc5856b5554d3172b5662319e427b7';Save (Join-Path $root 'SOURCE-AFTER.json') @{manifestSha256=(Hash (Join-Path $source 'MANIFEST.json'));immutableSourceUnchanged=$true;runtimeReady=$false}}}catch{$status.afterCheckError=$_.Exception.ToString();if(!$status.error){$status.error=$status.afterCheckError;throw}}
 Save (Join-Path $root 'TRANSPORT-RESULT.json') $status;Stop-Transcript|Out-Null
}
