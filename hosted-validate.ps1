$ErrorActionPreference='Stop'
if($PSVersionTable.PSEdition -cne 'Desktop' -or $PSVersionTable.PSVersion.Major -ne 5 -or $PSVersionTable.PSVersion.Minor -ne 1 -or [IntPtr]::Size -ne 8){throw 'Existing Windows Desktop5.1 x64 required'}
$root=$PSScriptRoot;$output=[IO.Directory]::CreateDirectory((Join-Path $root 'evidence')).FullName
function Hash($p){return (Get-FileHash -LiteralPath $p -Algorithm SHA256).Hash.ToLowerInvariant()}
function Json($p,$v){ConvertTo-Json -InputObject $v -Depth 100|Set-Content -LiteralPath $p -Encoding UTF8}
$source=$null;$validation=$null;$exitCode=$null;$returned=$false;$invocations=0;$failure=$null
try{
 $t=Get-Content -LiteralPath (Join-Path $root 'TRANSPORT.json') -Raw -Encoding UTF8|ConvertFrom-Json
 foreach($f in $t.files){$p=Join-Path $root $f.path;if((Get-Item -LiteralPath $p).Length -ne $f.bytes -or (Hash $p) -cne $f.sha256){throw 'Transport source mismatch'}}
 if((Hash (Join-Path $root 'payload.zip')) -cne 'a47f4949270866e8e19acf5015c64002f13f0c1398eb4ef1e7d239cc2d3a3ac7'){throw 'Exact sealed payload required'}
 if((Hash (Join-Path $root 'SOURCE-ACCEPTANCE.md')) -cne 'c22f4c03b27f85792748f01c70df6815be0e3dc23c627f6737b765d432e6044c'){throw 'Exact source acceptance required'}
 $source=Join-Path $root 'unpacked';Expand-Archive -LiteralPath (Join-Path $root 'payload.zip') -DestinationPath $source
 . (Join-Path $source 'code/Environment.Helpers.ps1');V-CheckManifest $source 'd0c4fe7ed047dfa76588e06be8c1e6081ef1732c1024a669fba0e7272e706d65'
 if((Hash (Join-Path $source 'Validate-DiagnosticOnly.ps1')) -cne 'a281ae36a649b0156bae7668f89393f487301eb79404d813c21dcb4053503b9f'){throw 'Exact entry required'}
 $validation=[IO.Directory]::CreateDirectory((Join-Path ([IO.Path]::GetTempPath()) ('owner-pipeline-diagnostics-'+[Guid]::NewGuid().ToString('N')))).FullName
 Json (Join-Path $output 'PATHS.json') @{source=$source;validation=$validation;scope='Fresh owned hosted TEMP; no cleanup, target or owner observation'}
 Json (Join-Path $output 'source-before.json') @((Get-ChildItem -LiteralPath $source -File -Recurse -Force)|ForEach-Object {@{path=$_.FullName.Substring($source.Length+1);bytes=$_.Length;sha256=(Hash $_.FullName)}})
 $hostExe=Join-Path $env:WINDIR 'System32/WindowsPowerShell/v1.0/powershell.exe'
 Json (Join-Path $output 'host-provenance.json') @{runId=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;commit=$env:GITHUB_SHA;imageOS=$env:ImageOS;imageVersion=$env:ImageVersion;ps=$PSVersionTable.PSVersion.ToString();edition=$PSVersionTable.PSEdition;bitness=([IntPtr]::Size*8);clr=$PSVersionTable.CLRVersion.ToString();pid=$PID;frequency=[Diagnostics.Stopwatch]::Frequency;entryHost=$hostExe;entryHostSha256=(Hash $hostExe);SMAname=[Management.Automation.PSObject].Assembly.FullName;SMAlocation=[Management.Automation.PSObject].Assembly.Location;SMAsha256=(Hash ([Management.Automation.PSObject].Assembly.Location));scope='Current diagnostic tool host only; no native lifetime/app/diagnostic fixture/owner/device queries';runtimeAuthorized=$false}
 $invocations=1
 Json (Join-Path $output 'entry-start.json') @{invocations=1;retries=0;tick=[Diagnostics.Stopwatch]::GetTimestamp();entrySha256=(Hash (Join-Path $source 'Validate-DiagnosticOnly.ps1'));manifest='d0c4fe7ed047dfa76588e06be8c1e6081ef1732c1024a669fba0e7272e706d65';purpose='DIAGNOSTIC_ONLY';scope='One fresh Windows5.1 x64 tool host, not a diagnostic child fixture'}
 # Only the transport host permits redirected native stderr to return, so its
 # real exit can be captured. The fresh sealed entry retains its own preferences.
 $transportPreference=$ErrorActionPreference;$ErrorActionPreference='Continue'
 try{
  & "$env:WINDIR\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $source 'Validate-DiagnosticOnly.ps1') -ExpectedPackageManifest d0c4fe7ed047dfa76588e06be8c1e6081ef1732c1024a669fba0e7272e706d65 -OutputRoot $validation -Purpose DIAGNOSTIC_ONLY 1> (Join-Path $output 'entry.stdout.txt') 2> (Join-Path $output 'entry.stderr.txt')
  $diagnosticExit=$LASTEXITCODE
 }finally{$ErrorActionPreference=$transportPreference}
 $exitCode=$diagnosticExit;$returned=$true
 Json (Join-Path $output 'transport-error-history.json') @($Error|ForEach-Object {@{message=$_.ToString();exception=$_.Exception.ToString();position=$_.InvocationInfo.PositionMessage;stack=$_.ScriptStackTrace}})
 Json (Join-Path $output 'entry-return.json') @{returned=$returned;exitCode=$exitCode;tick=[Diagnostics.Stopwatch]::GetTimestamp();source='Immediate LASTEXITCODE after the exact fresh-host command, no Start-Process/poll/retry';scope='Non-admitting diagnostic exit only'}
}catch{
 $failure=$_.Exception.ToString();Json (Join-Path $output 'raw-failure.json') @{message=$_.ToString();exception=$failure;position=$_.InvocationInfo.PositionMessage;stack=$_.ScriptStackTrace;tick=[Diagnostics.Stopwatch]::GetTimestamp()};Write-Error -ErrorRecord $_ -ErrorAction Continue
}finally{
 Json (Join-Path $output 'transport-result.json') @{entryInvocations=$invocations;retries=0;returned=$returned;entryExitCode=$exitCode;error=$failure;validation=$validation;source=$source;managedReceipt='NOT_EMITTED_BY_DESIGN';runtimeSchema2Proof='ABSENT';nativeLifetime4='UNMEASURED';original17='NOT_REACHED_IN_ORIGINAL_RUN';contextBridgeSupervisor='MISSING';runtimeAuthorized=$false;scope='Exact diagnostic-only entry; no positive-row rescue or result normalization'}
}
if(!$returned -or $exitCode -isnot [int] -or $exitCode -ne 0 -or $null -ne $failure){exit 1}
