# Reviewed transport only. Inputs are externally supplied; no approval is generated here.
. (Join-Path $PSScriptRoot 'Common.ps1')
$evidence=$env:PAIR_EVIDENCE_ROOT
$status=[ordered]@{scope='ASSIGNED_MANAGED_PAIR_TRANSPORT_NO_RECEIPT';stage='ENTRY';entryCalls=0;entryStarted=$null;entryReturned=$null;rawEntryExit=$null;intendedTransportExit=1;observedTransportExit=$null;handbackRequired=$false;refusal='NOT_RUN_OR_UNVERIFIED';primaryError=$null;finalErrors=@();capture=$null;compiler=$null;runtime=$null;before=$null;after=$null;treeBefore=$null;treeAfter=$null;roots=$null;authority=$false;proofAccepted=$false;runtimeReady=$false}
$errs=[Collections.Generic.List[object]]::new();$plan=$null;$tree=$null
try{
 T-Physical $evidence
 T-Save (Join-Path $evidence 'TRANSPORT-ENTERED.json') ([pscustomobject]@{stage='BEFORE_INPUT_OR_SDK_SETUP';authority=$false})
 T-Save (Join-Path $evidence 'RAW-EXTERNAL-INPUTS.json') ([pscustomobject]@{assignment_b64=$env:INPUT_ASSIGNMENT_B64;assignment_sha256=$env:INPUT_ASSIGNMENT_SHA256;transport_review_b64=$env:INPUT_TRANSPORT_REVIEW_B64;transport_review_sha256=$env:INPUT_TRANSPORT_REVIEW_SHA256;transport_review_pins_b64=$env:INPUT_TRANSPORT_REVIEW_PINS_B64;transport_review_pins_sha256=$env:INPUT_TRANSPORT_REVIEW_PINS_SHA256;transport_manifest_sha256=$env:INPUT_TRANSPORT_MANIFEST_SHA256;transport_commit=$env:INPUT_TRANSPORT_COMMIT;authorization_b64=$env:INPUT_AUTHORIZATION_B64;authorization_sha256=$env:INPUT_AUTHORIZATION_SHA256;scope='EXTERNAL_NONCREDENTIAL_ASSIGNMENT_DATA_NOT_AUTHORITY'})
 $status.stage='EXTERNAL_INPUTS'
 T-Need ($env:GITHUB_EVENT_NAME -ceq 'workflow_dispatch' -and $env:GITHUB_RUN_ATTEMPT -ceq '1' -and $env:GITHUB_REF -cmatch '\Arefs/heads/diagnostics/m60-observable-refusal-[A-Za-z0-9_-]+\z') 'one explicit isolated transport dispatch, no rerun'
 T-Need ($env:OS -ceq 'Windows_NT' -and $PSVersionTable.PSEdition -ceq 'Desktop' -and $PSVersionTable.PSVersion.Major -eq 5 -and $PSVersionTable.PSVersion.Minor -eq 1 -and [IntPtr]::Size -eq 8 -and [Environment]::Version.Major -eq 4) 'existing Desktop5.1 Framework x64'
 $tree=$env:GITHUB_WORKSPACE;T-Physical $tree
 T-Need (T-Text $env:GITHUB_SHA $env:INPUT_TRANSPORT_COMMIT) 'externally pinned checkout commit'
 $status.treeBefore=@(T-Tree $tree $env:INPUT_TRANSPORT_MANIFEST_SHA256)
 T-Save (Join-Path $evidence 'TRANSPORT-TREE-BEFORE.json') $status.treeBefore
 $workflow=Join-Path $tree '.github/workflows/pair.yml'
 $assignmentBytes=T-Decode $env:INPUT_ASSIGNMENT_B64 $env:INPUT_ASSIGNMENT_SHA256
 $reviewBytes=T-Decode $env:INPUT_TRANSPORT_REVIEW_B64 $env:INPUT_TRANSPORT_REVIEW_SHA256
 $reviewPinsBytes=T-Decode $env:INPUT_TRANSPORT_REVIEW_PINS_B64 $env:INPUT_TRANSPORT_REVIEW_PINS_SHA256
 $authBytes=T-Decode $env:INPUT_AUTHORIZATION_B64 $env:INPUT_AUTHORIZATION_SHA256
 $assignment=T-Object ([Text.UTF8Encoding]::new($false,$true).GetString($assignmentBytes));$plan=T-Plan $assignment
 $auth=T-Object ([Text.UTF8Encoding]::new($false,$true).GetString($authBytes))
 T-Authorization $auth $env:INPUT_ASSIGNMENT_SHA256 $env:INPUT_TRANSPORT_MANIFEST_SHA256 $env:INPUT_TRANSPORT_REVIEW_SHA256 $env:INPUT_TRANSPORT_REVIEW_PINS_SHA256 $env:INPUT_TRANSPORT_COMMIT (T-Hash $workflow)
 $status.roots=$plan
 T-Nonnested @($tree,$evidence,$plan.source,$plan.external,$plan.host,$plan.inner,$plan.output)
 foreach($p in @($plan.source,$plan.external,$plan.host,$plan.inner,$plan.output)){T-Need (-not (Test-Path -LiteralPath $p)) 'all five assigned roots fresh';T-Physical (Split-Path $p -Parent)}
 # Only fixed nonce-derived roots are exported; no untrusted path is interpolated into shell text.
 foreach($v in @(@('PAIR_SOURCE_ROOT',$plan.source),@('PAIR_EXTERNAL_ROOT',$plan.external),@('PAIR_HOST_ROOT',$plan.host),@('PAIR_INNER_ROOT',$plan.inner),@('PAIR_OUTPUT_ROOT',$plan.output))){[IO.File]::AppendAllText($env:GITHUB_ENV,($v[0]+'='+$v[1]+[Environment]::NewLine))}
 $status.stage='EXTERNAL_ASSIGNMENT_AND_REVIEW_COPY'
 [void][IO.Directory]::CreateDirectory($plan.external)
 T-Bytes (Join-Path $plan.external 'assignment.json') $assignmentBytes
 T-Bytes (Join-Path $plan.external 'TRANSPORT-REVIEW.md') $reviewBytes
 T-Bytes (Join-Path $plan.external 'TRANSPORT-REVIEW-PINS.json') $reviewPinsBytes
 T-Bytes (Join-Path $plan.external 'AUTHORIZATION.json') $authBytes
 foreach($v in @(@('ACCEPTED-SOURCE-REVIEW.md','6c4ea58c0b603331fc3984f7434adbc1f53bdc9162e0a45f9f64a5bc820b1e27'),@('ACCEPTED-SOURCE-REVIEW-PINS.json','bf1f0005690c6e10eb84e66b2a630da3a8b10ff25fceca11b50ca6cf284022a9'))){$p=Join-Path $tree ('payload/'+$v[0]);T-Need (T-Text (T-Hash $p) $v[1]) 'accepted source review copy';[IO.File]::Copy($p,(Join-Path $plan.external $v[0]),$false)}
 foreach($f in Get-ChildItem -LiteralPath $plan.external -File -ErrorAction Stop){$f.IsReadOnly=$true}
 $externalBefore=@(T-Files $plan.external)
 T-Save (Join-Path $evidence 'EXTERNAL-BEFORE.json') $externalBefore
 T-Save (Join-Path $evidence 'EXTERNAL-BINDING.json') ([pscustomobject]@{assignmentSha256=$env:INPUT_ASSIGNMENT_SHA256;files=$externalBefore})
 $status.stage='EXACT_SOURCE_ACQUISITION'
 $acq=Join-Path $evidence 'acquisition';[void][IO.Directory]::CreateDirectory($acq)
 $zip=Join-Path $acq 'source.zip';[IO.File]::Copy((Join-Path $tree 'payload/source.zip'),$zip,$false)
 Add-Type -AssemblyName System.IO.Compression.FileSystem -ErrorAction Stop
 $zipRows=@(T-Zip $zip (Join-Path $tree 'payload/SOURCE-MANIFEST.json'));T-Save (Join-Path $evidence 'ZIP-MEMBERS.json') $zipRows
 $status.stage='FRESH_EXTRACTION_AND_READONLY'
 Expand-Archive -LiteralPath $zip -DestinationPath $plan.source -ErrorAction Stop
 [IO.File]::Copy($zip,(Join-Path $plan.source 'SOURCE.zip'),$false)
 foreach($f in Get-ChildItem -LiteralPath $plan.source -Recurse -Force -File -ErrorAction Stop){T-Physical $f.FullName;$f.IsReadOnly=$true}
 $status.before=@(T-Source $plan.source);T-Save (Join-Path $evidence 'SOURCE-BEFORE.json') $status.before
 foreach($p in @($plan.source,$plan.external)){T-Physical $p};foreach($p in @($plan.host,$plan.inner,$plan.output)){T-Need (-not (Test-Path -LiteralPath $p)) 'capture/output roots still uncreated'}
 T-Need (T-Text (T-Hash (Join-Path $plan.external 'assignment.json')) $env:INPUT_ASSIGNMENT_SHA256) 'original seven-field bytes retained'
 $status.stage='EXACT_RUNTIME_AND_CAPTURE_COMPILER'
 $sma=[Management.Automation.PowerShell].Assembly.Location
 T-Need (T-Text (T-Hash $sma) '126ac1c6a64b8836ba4e3b4e9f3ab93b48e8291bb05eceb1fd298bae71e09207') 'exact installed SMA, no substitution'
 $image='C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe';T-Physical $image
 $status.runtime=[pscustomobject]@{edition=$PSVersionTable.PSEdition;version=$PSVersionTable.PSVersion.ToString();clr=[Environment]::Version.ToString();bits=([IntPtr]::Size*8);apartment=[Threading.Thread]::CurrentThread.GetApartmentState().ToString();smaPath=$sma;smaSha256=(T-Hash $sma);smaVersion=[Management.Automation.PowerShell].Assembly.GetName().Version.ToString();smaMvid=[Management.Automation.PowerShell].Assembly.ManifestModule.ModuleVersionId.ToString();mscorlibVersion=[object].Assembly.GetName().Version.ToString();mscorlibMvid=[object].Assembly.ManifestModule.ModuleVersionId.ToString();mscorlibPath=[object].Assembly.Location;mscorlibSha256=(T-Hash ([object].Assembly.Location));image=$image;imageSha256=(T-Hash $image)}
 T-Save (Join-Path $evidence 'RUNTIME.json') $status.runtime
 $cs=Join-Path $PSScriptRoot 'Launch-Capture.cs';$dll=Join-Path $evidence 'Transport.Capture.dll'
 $status.compiler=[ordered]@{source=$cs;sourceSha256=(T-Hash $cs);api='Add-Type CodeDom';compilerOptions='OMITTED';numericCompilerExit=$null;reason='not exposed by Add-Type';returned=$false;error=$null;output=$dll;outputSha256=$null}
 T-Save (Join-Path $evidence 'COMPILER-BEFORE.json') $status.compiler
 try{Add-Type -Path $cs -OutputAssembly $dll -ReferencedAssemblies @('System.dll','System.Core.dll') -ErrorAction Stop;$status.compiler.returned=$true;$status.compiler.outputSha256=T-Hash $dll}catch{$status.compiler.error=T-Failure $_;throw}
 finally{T-Save (Join-Path $evidence 'COMPILER-AFTER.json') $status.compiler}
 Add-Type -Path $dll -ErrorAction Stop
 T-Save (Join-Path $evidence 'CAPTURE-DLL-METADATA.json') ([pscustomobject]@{path=[PairTransport.ValidationCapture].Assembly.Location;sha256=(T-Hash ([PairTransport.ValidationCapture].Assembly.Location));version=[PairTransport.ValidationCapture].Assembly.GetName().Version.ToString();mvid=[PairTransport.ValidationCapture].Assembly.ManifestModule.ModuleVersionId.ToString();type=[PairTransport.ValidationCapture].FullName;sourceSha256=$status.compiler.sourceSha256})
 $status.stage='EXACT_SINGLE_CAPTURE_HOST_ENTRY'
 $entry=Join-Path $plan.source 'producer/Capture-HostEntry.ps1';T-Physical $entry
 $entryHash=($status.before|Where-Object {$_.path -ceq 'producer/Capture-HostEntry.ps1'}).sha256
 T-Need ((T-Digest $entryHash) -and (T-Text (T-Hash $entry) $entryHash)) 'canonical manifest-bound entry'
 $argsForEntry=[string[]]@('-RunAssignedValidation','-ExpectedManifest','841a3926c6f590bcf8e386616b01f36ac7e734420c87a928b8de9a8ea45ffc71','-AssignmentPath',(Join-Path $plan.external 'assignment.json'),'-AssignmentSha256',$env:INPUT_ASSIGNMENT_SHA256,'-HostCaptureRoot',$plan.host,'-CaptureRoot',$plan.inner,'-OutputRoot',$plan.output)
 T-Save (Join-Path $evidence 'EXACT-COMMAND.json') ([pscustomobject]@{image=$image;prefix=@('-NoLogo','-NoProfile','-NonInteractive','-STA','-File',$entry);arguments=$argsForEntry;entrySha256=$entryHash;assignmentSha256=$env:INPUT_ASSIGNMENT_SHA256;callsAllowed=1})
 $status.entryCalls=1
 $status.capture=[PairTransport.ValidationCapture]::Run($image,$status.runtime.imageSha256,$entry,$entryHash,$argsForEntry,(Join-Path $evidence 'entry.stdout.raw'),(Join-Path $evidence 'entry.stderr.raw'))
 $status.entryStarted=$status.capture.Started
 if($status.capture.Exit.ExitCaptured){$status.rawEntryExit=$status.capture.Exit.Exit}
 $status.entryReturned=($status.capture.Exit.WaitReturned -and $status.capture.Exit.Joined)
 if(-not $status.entryReturned){$status.handbackRequired=$true}
 T-Save (Join-Path $evidence 'IMMEDIATE-ENTRY-CAPTURE.json') $status.capture
 T-Need ([PairTransport.ValidationCapture]::Complete($status.capture)) 'unstarted/incomplete/unjoined capture; retain and hand back'
 T-Need ($status.rawEntryExit -is [int] -and $status.rawEntryExit -eq 1) 'diagnostic exit must remain actual failure1, never normalized'
 T-Need (-not (Test-Path -LiteralPath (Join-Path $plan.output 'PROOF.json'))) 'unexpected proof artifact retained but never accepted'
 $status.stage='DIAGNOSTIC_RETURN_RETAIN_ONLY'
}catch{$status.primaryError=T-Failure $_}
finally{
 try{if($plan -and (Test-Path -LiteralPath $plan.source)){$status.after=@(T-Source $plan.source);T-Save (Join-Path $evidence 'SOURCE-AFTER.json') $status.after;T-Need ((ConvertTo-Json -InputObject $status.before -Depth 100 -Compress) -ceq (ConvertTo-Json -InputObject $status.after -Depth 100 -Compress)) 'source before/after unchanged'}}catch{[void]$errs.Add((T-Failure $_))}
 try{if($tree){$status.treeAfter=@(T-Tree $tree $env:INPUT_TRANSPORT_MANIFEST_SHA256);T-Save (Join-Path $evidence 'TRANSPORT-TREE-AFTER.json') $status.treeAfter;T-Need ((ConvertTo-Json -InputObject $status.treeBefore -Depth 100 -Compress) -ceq (ConvertTo-Json -InputObject $status.treeAfter -Depth 100 -Compress)) 'transport source before/after unchanged'}}catch{[void]$errs.Add((T-Failure $_))}
 try{if($plan -and (Test-Path -LiteralPath $plan.external)){$extAfter=@(T-Files $plan.external);T-Save (Join-Path $evidence 'EXTERNAL-AFTER.json') $extAfter;$extBefore=T-Object ([IO.File]::ReadAllText((Join-Path $evidence 'EXTERNAL-BINDING.json')));T-Need (T-Text $extBefore.assignmentSha256 (T-Hash (Join-Path $plan.external 'assignment.json'))) 'external assignment unchanged';T-Need ((ConvertTo-Json -InputObject $extBefore.files -Depth 100 -Compress) -ceq (ConvertTo-Json -InputObject $extAfter -Depth 100 -Compress)) 'all external bytes/attributes unchanged'}}catch{[void]$errs.Add((T-Failure $_))}
 try{
  $hostRecord=$null;$innerRecord=$null;$normalGate=$null;$refusalPresent=$false
  if($plan){foreach($v in @(@('hostRecord',(Join-Path $plan.host 'CAPTURE.json')),@('innerRecord',(Join-Path $plan.inner 'CAPTURE.json')),@('normalGate',(Join-Path $plan.output 'normal/gate.json')))){if(Test-Path -LiteralPath $v[1]){Set-Variable -Name $v[0] -Value (T-Object ([IO.File]::ReadAllText($v[1])))}};$refusalPresent=Test-Path -LiteralPath (Join-Path $plan.output 'refusal/case.json')}
  $o=if($status.capture){T-Object (ConvertTo-Json -InputObject $status.capture -Depth 100 -Compress)}else{$null}
  $availability=T-Availability $o $hostRecord $innerRecord $normalGate $refusalPresent $status.entryCalls
  $status.refusal=$availability.refusal;$status.handbackRequired=($status.handbackRequired -or $availability.handbackRequired)
  T-Save (Join-Path $evidence 'AVAILABILITY-ONLY.json') $availability
 }catch{[void]$errs.Add((T-Failure $_));$status.handbackRequired=$true}
 $status.finalErrors=$errs.ToArray()
 try{T-Save (Join-Path $evidence 'TRANSPORT-STATUS.json') $status}catch{[Console]::Error.WriteLine('TRANSPORT_STATUS_EXPORT_FAILED; raw runner log retained; no authority')}
}
# Exact child exit is retained above; this wrapper/workflow remains failure, even if no child started.
exit 1
