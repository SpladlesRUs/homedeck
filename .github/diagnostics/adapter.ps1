$ErrorActionPreference='Stop'
$root=Join-Path $env:RUNNER_TEMP "m60-parent-v3-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT"
function Hash($p){return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Save($p,$v){[IO.File]::WriteAllText($p,(ConvertTo-Json -InputObject $v -Depth 100),[Text.UTF8Encoding]::new($false))}
function Need([bool]$v,$message){if(!$v){throw $message}}
$status=@{scope='EXACT_SEALED_PARENT_V3_NO_TARGET_TRANSPORT';runId=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;stage='INITIAL';entryInvocations=0;entryReturned=$false;directExit=$null;error=$null;proofPresent=$false;proofAccepted=$false;runtimeReady=$false;nativeInvoked=$false;diagnosticChildRun=$false;ownerProfileRead=$false;productRun=$false;deviceInput=$false}
Start-Transcript -LiteralPath (Join-Path $root 'transport-transcript.txt') -NoClobber|Out-Null
try{
 Need ($env:OS -ceq 'Windows_NT' -and $PSVersionTable.PSEdition -ceq 'Desktop' -and $PSVersionTable.PSVersion.Major -eq 5 -and $PSVersionTable.PSVersion.Minor -eq 1 -and [IntPtr]::Size -eq 8) 'Existing Windows Desktop5.1 x64 required'
 $status.stage='INPUT_IDENTITY'
 $inputs=Join-Path $root 'inputs';$null=New-Item -ItemType Directory -Path $inputs
 $zip=Join-Path $inputs 'source.zip';Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'source.zip') -Destination $zip
 Need ((Hash $zip) -ceq 'b6f34391cfc83f040c8cee4f5fac6ebeba4099310d05be28f45275d6a628ceff') 'Exact accepted ZIP differs'
 $review=Join-Path $PSScriptRoot 'ACCEPTED-SOURCE-REVIEW.md';Need ((Hash $review) -ceq '145efc2d43e50001f004207095ebbd92d2d4e87f76adc8de969e4f416c1154fd') 'Exact source review differs'
 Copy-Item -LiteralPath $review -Destination $inputs
 Add-Type -AssemblyName System.IO.Compression.FileSystem
 $archive=[IO.Compression.ZipFile]::OpenRead($zip)
 try{$seen=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase);foreach($entry in $archive.Entries){$n=$entry.FullName;Need ($n.Length -gt 0 -and !$n.Contains('\') -and ![IO.Path]::IsPathRooted($n) -and $n -notmatch '(^|/)\.\.?(/|$)' -and $seen.Add($n)) 'Unsafe or duplicate ZIP member'};Need ($seen.Count -eq 723) 'Exact ZIP inventory count differs'}finally{$archive.Dispose()}
 $status.stage='EXACT_EXPANSION_AND_SOURCE_ADMISSION'
 $source=Join-Path $root 'source';Expand-Archive -LiteralPath $zip -DestinationPath $source
 . (Join-Path $source 'producer/Proof.Common.ps1')
 $pin='cdd62327421d712c93a2783f291d6e3c026497935cfe760b4591e2a0193306e8'
 Q-Inventory $source $pin
 Save (Join-Path $root 'SOURCE-BEFORE.json') @{zipSha256=(Hash $zip);manifestSha256=(Hash (Join-Path $source 'MANIFEST.json'));reviewSha256=(Hash $review);payloadFiles=722;runtime=(Q-Runtime);entrySha256=(Hash (Join-Path $source 'producer/Invoke-Assigned.ps1'));parentManifestSha256=(Hash (Join-Path $source 'inputs/parent-v4/MANIFEST.json'));prior1092RowsScope='RETAINED_HISTORICAL_UNTIL_ACTUAL_CURRENT_GROUPS_EXECUTE';runtimeReady=$false}
 $status.stage='EXACT_NO_TARGET_ENTRY_ONCE';$status.entryInvocations=1
 $shell=Join-Path $env:SystemRoot 'System32/WindowsPowerShell/v1.0/powershell.exe'
 $capture=Join-Path $root 'outer-capture';$output=Join-Path $root 'validation'
 & $shell -NoLogo -NoProfile -NonInteractive -STA -File (Join-Path $source 'producer/Invoke-Assigned.ps1') -RunAssignedValidation -Phase NO_TARGET -ExpectedManifestSha256 $pin -CaptureRoot $capture -OutputRoot $output 1> (Join-Path $root 'entry.stdout.txt') 2> (Join-Path $root 'entry.stderr.txt')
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
 try{if($source -and (Test-Path -LiteralPath (Join-Path $source 'MANIFEST.json'))){Q-Inventory $source 'cdd62327421d712c93a2783f291d6e3c026497935cfe760b4591e2a0193306e8';Save (Join-Path $root 'SOURCE-AFTER.json') @{manifestSha256=(Hash (Join-Path $source 'MANIFEST.json'));immutableSourceUnchanged=$true;runtimeReady=$false}}}catch{$status.afterCheckError=$_.Exception.ToString();if(!$status.error){$status.error=$status.afterCheckError;throw}}
 Save (Join-Path $root 'TRANSPORT-RESULT.json') $status;Stop-Transcript|Out-Null
}
