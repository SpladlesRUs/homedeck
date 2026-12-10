$ErrorActionPreference='Stop'
if($PSVersionTable.PSEdition -cne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1 -or [IntPtr]::Size -ne 8){throw 'Windows Desktop5.1 x64 required'}
$root=$PSScriptRoot;$output=(New-Item -ItemType Directory -Path (Join-Path $root 'evidence')).FullName
function Hash($p){return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Json($p,$v){ConvertTo-Json -InputObject $v -Depth 100|Set-Content -LiteralPath $p -Encoding UTF8}
$validation=$null;$source=$null;$returned=$false;$accepted=$false;$entryExit=$null;$failure=$null;$invocations=0
try{
 $t=Get-Content -LiteralPath (Join-Path $root 'TRANSPORT.json') -Raw -Encoding UTF8|ConvertFrom-Json
 foreach($f in $t.files){$p=Join-Path $root $f.path;if((Get-Item -LiteralPath $p).Length -ne $f.bytes -or (Hash $p) -cne $f.sha256){throw 'Transport source mismatch'}}
 if((Hash (Join-Path $root 'payload.zip')) -cne 'cf7137fc27ce38057671ab68698f6a57377d8e1faeb91b95ca6e50a87c992b2c'){throw 'Sealed payload mismatch'}
 if((Hash (Join-Path $root 'SOURCE-ACCEPTANCE.md')) -cne '916156887033501db728b261298343f5890afd73f1e8d9bb766380c1c215af1e'){throw 'Acceptance identity mismatch'}
 $source=Join-Path $root 'unpacked';Expand-Archive -LiteralPath (Join-Path $root 'payload.zip') -DestinationPath $source
 $manifest='e5798fc01aa5d3393db9b9e32e91fdf07c70d00ec75d79bfa16642a34ec04818'
 . (Join-Path $source 'Producer.Common.ps1');V-CheckManifest $source $manifest
 $validation=(New-Item -ItemType Directory -Path (Join-Path ([IO.Path]::GetTempPath()) ('owner-managed-only-'+[Guid]::NewGuid().ToString('N')))).FullName
 $inventory=Join-Path ([IO.Path]::GetTempPath()) ('owner-managed-inventory-'+[Guid]::NewGuid().ToString('N'))
 Json (Join-Path $output 'PATHS.json') @{source=$source;validation=$validation;inventory=$inventory;scope='Fresh owned no-target metadata fixtures; retain and export; no cleanup or owner access'}
 Json (Join-Path $output 'source-before.json') @((Get-ChildItem -LiteralPath $source -File -Recurse -Force)|ForEach-Object {@{path=$_.FullName.Substring($source.Length+1);bytes=$_.Length;sha256=(Hash $_.FullName)}})
 Json (Join-Path $output 'host-provenance.json') @{runId=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;commit=$env:GITHUB_SHA;imageOS=$env:ImageOS;imageVersion=$env:ImageVersion;ps=$PSVersionTable.PSVersion.ToString();edition=$PSVersionTable.PSEdition;bitness=([IntPtr]::Size*8);clr=$PSVersionTable.CLRVersion.ToString();pid=$PID;frequency=[Diagnostics.Stopwatch]::Frequency;scope='Current validation host only; no target queries';SMA=[Management.Automation.PSObject].Assembly.FullName;SMAlocation=[Management.Automation.PSObject].Assembly.Location;SMAsha256=(Hash ([Management.Automation.PSObject].Assembly.Location));diagnosticProcessQueries=$false;ownerProfileRead=$false;productRun=$false;deviceInput=$false}
 $python=(Get-Command python -ErrorAction Stop).Source
 & $python --version 1> (Join-Path $output 'python-version.stdout.txt') 2> (Join-Path $output 'python-version.stderr.txt');$versionExit=$LASTEXITCODE
 if($versionExit -ne 0){throw 'Existing Python prerequisite failed'}
 & $python (Join-Path $source 'tests/Source.Controls.py') $source (Join-Path $output 'Source.Controls.json') 1> (Join-Path $output 'source-controls.stdout.txt') 2> (Join-Path $output 'source-controls.stderr.txt');$sourceExit=$LASTEXITCODE
 Json (Join-Path $output 'source-controls-execution.json') @{executions=1;retries=0;exitCode=$sourceExit;pythonPath=$python;pythonSha256=(Hash $python);scriptSha256=(Hash (Join-Path $source 'tests/Source.Controls.py'))}
 if($sourceExit -isnot [int] -or $sourceExit -ne 0){throw 'Exact source-only controls failed; retain before correction'}
 & (Join-Path $source 'tests/Sealed.Controls.ps1') -Root $source -ExpectedManifest $manifest -OutputRoot $inventory
 $inventoryResult=V-ReadObject (Join-Path $inventory 'Sealed.Controls.json')
 if($inventoryResult.checks -isnot [array] -or $inventoryResult.checks.Count -ne 16 -or @($inventoryResult.checks|Where-Object {$_.passed -isnot [bool] -or !$_.passed}).Count){throw 'Exact source inventory controls failed'}
 $invocations=1
 Json (Join-Path $output 'entry-start.json') @{invocations=$invocations;retries=0;tick=[Diagnostics.Stopwatch]::GetTimestamp();entrySha256=(Hash (Join-Path $source 'Validate-ManagedOnly.ps1'));manifest=$manifest}
 & (Join-Path $source 'Validate-ManagedOnly.ps1') -ExpectedProducerManifestSha256 $manifest -EvidenceRoot $validation
 $entryExit=$LASTEXITCODE;$returned=$true
 Json (Join-Path $output 'entry-return.json') @{exitCode=$entryExit;returned=$returned;exitSource='Immediate LASTEXITCODE after exact script invocation; raw final/result still required';tick=[Diagnostics.Stopwatch]::GetTimestamp()}
 if($entryExit -isnot [int] -or $entryExit -ne 0){throw 'Exact entry returned failed or missing exit; no retry'}
 $final=V-ReadObject (Join-Path $validation 'final.json')
 if(!(V-String $final.status 'MANAGED_VALIDATION_ONLY_PASS') -or $final.receiptEmitted -isnot [bool] -or !$final.receiptEmitted -or $final.errors -isnot [array] -or $final.errors.Count){throw 'Exact entry did not report complete managed success'}
 $proofPath=Join-Path $validation 'MANAGED-NO-TARGET-VALIDATION.json';$proof=V-ReadObject $proofPath
 if(!(V-TestReceipt $proof $source $manifest (Join-Path $source 'inputs/pr80-owner-integration-v2a') $validation)){throw 'Exact live-context receipt admission failed'}
 . (Join-Path $source 'inputs/pr80-owner-integration-v2a/Integration.Common.ps1')
 if(I-TestIntegrationProof $proof (Join-Path $source 'inputs/pr80-owner-integration-v2a') '4a80f6e6756b14443b633330065338bc062d05deef95aeac527cdcfb8e1ea11a' $validation){throw 'Managed receipt unexpectedly admitted as runtime schema2'}
 $accepted=$true
 Json (Join-Path $output 'receipt-live-assessment.json') @{accepted=$true;sha256=(Hash $proofPath);runtimeSchema2Rejected=$true;nativeLifetimeMeasured=$false;runtimeAuthorized=$false}
}catch{
 $failure=$_.Exception.ToString();Json (Join-Path $output 'raw-failure.json') @{message=$_.ToString();exception=$failure;position=$_.InvocationInfo.PositionMessage;stack=$_.ScriptStackTrace;tick=[Diagnostics.Stopwatch]::GetTimestamp()};Write-Error -ErrorRecord $_ -ErrorAction Continue
}finally{
 Json (Join-Path $output 'transport-result.json') @{entryInvocations=$invocations;retries=0;returned=$returned;entryExitCode=$entryExit;receiptLiveAccepted=$accepted;error=$failure;validation=$validation;source=$source;nativeLifetimeCases='NOT_MEASURED';runtimeSchema2Proof='ABSENT';ContextBridgeSupervisor='MISSING';ownerProfileRead=$false;productRun=$false;deviceInput=$false;scope='Transport only; genuine entry failures preserved'}
}
if(!$accepted){exit 1}
