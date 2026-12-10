# Independent always-retention phase; never calls validation or interprets a comparison as success.
. (Join-Path $PSScriptRoot 'Common.ps1')
$root=$env:PAIR_EVIDENCE_ROOT
$failures=[Collections.Generic.List[object]]::new();$index=[Collections.Generic.List[object]]::new()
try{
 T-Physical $root
 T-Save (Join-Path $root 'WORKFLOW-STEP-STATUS.json') ([pscustomobject]@{scope='PRE_UPLOAD_SERVICE_SNAPSHOT_NOT_FINAL_JOB_CONCLUSION';runId=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;commit=$env:GITHUB_SHA;ref=$env:GITHUB_REF;workflowRef=$env:GITHUB_WORKFLOW_REF;workflowSha=$env:GITHUB_WORKFLOW_SHA;initOutcome=$env:INIT_OUTCOME;checkoutOutcome=$env:CHECKOUT_OUTCOME;transportOutcome=$env:TRANSPORT_OUTCOME;finalJobConclusion=$null;numericWorkflowExit=$null;authority=$false})
 $roots=[ordered]@{evidence=$root;source=$env:PAIR_SOURCE_ROOT;external=$env:PAIR_EXTERNAL_ROOT;host=$env:PAIR_HOST_ROOT;inner=$env:PAIR_INNER_ROOT;output=$env:PAIR_OUTPUT_ROOT}

 # Preserve the exact checked-out workflow/scripts/payload even when setup did not reach extraction.
 $checkout=$env:GITHUB_WORKSPACE
 if(Test-Path -LiteralPath (Join-Path $checkout 'TRANSPORT-MANIFEST.json')){
  $snapshot=Join-Path $root 'TRANSPORT-SOURCE-SNAPSHOT';[void][IO.Directory]::CreateDirectory($snapshot)
  $names=@('.github/workflows/pair.yml','transport/Common.ps1','transport/Transport.ps1','transport/Finalize.ps1','transport/Launch-Capture.cs','payload/source.zip','payload/SOURCE-MANIFEST.json','payload/ACCEPTED-SOURCE-REVIEW.md','payload/ACCEPTED-SOURCE-REVIEW-PINS.json','TRANSPORT-MANIFEST.json')
  foreach($name in $names){$p=Join-Path $checkout $name;if(Test-Path -LiteralPath $p){T-Physical $p;$dst=Join-Path $snapshot $name;[void][IO.Directory]::CreateDirectory((Split-Path $dst -Parent));[IO.File]::Copy($p,$dst,$false)}}
 }
 foreach($n in $roots.Keys){
  $p=$roots[$n];$present=($p -is [string] -and $p.Length -gt 0 -and (Test-Path -LiteralPath $p))
  if(-not $present){[void]$index.Add([pscustomobject]@{role=$n;root=$p;present=$false;files=$null;error=$null});continue}
  try{$rows=@(T-Files $p);[void]$index.Add([pscustomobject]@{role=$n;root=$p;present=$true;files=$rows;error=$null;scope='FILE_SNAPSHOT_ONLY; lifetime completeness requires capture records; unjoined streams may still grow'})}catch{[void]$index.Add([pscustomobject]@{role=$n;root=$p;present=$true;files=$null;error=(T-Failure $_)})}
 }
}catch{[void]$failures.Add((T-Failure $_))}
finally{
 try{T-Save (Join-Path $root 'EXTERNAL-ROOT-INDEX.json') ([pscustomobject]@{scope='RAW_PARTIAL_OR_COMPLETE_ARTIFACT_SNAPSHOT_NO_PROOF';selfExclusion='evidence/EXTERNAL-ROOT-INDEX.json only';roots=$index.ToArray();errors=$failures.ToArray();authority=$false;runtimeReady=$false})}catch{[Console]::Error.WriteLine('ALWAYS_INDEX_FAILED; retain runner logs and available roots')}
}
# Retention step is failure too; the upload always-step still runs.
exit 1
