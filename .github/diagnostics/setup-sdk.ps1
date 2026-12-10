$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'setup-common.ps1')
function Save-Sdk($Path,$Data){[IO.File]::WriteAllText($Path,(ConvertTo-Json -InputObject $Data -Depth 30),[Text.UTF8Encoding]::new($false))}
$root=$env:M60_ARTIFACT_ROOT
Need-Sdk ($env:OS -eq 'Windows_NT' -and [IntPtr]::Size -eq 8 -and (Test-Path -LiteralPath (Join-Path $root 'RUN-INITIALIZED.json'))) 'Hosted x64 Windows with early evidence required'
$failed=$true;$started=$false
$row=@{scope='OFFICIAL_EXACT_SDK_EXTRACTION_ONLY_NO_APP';status='UNVERIFIED';runId=$env:GITHUB_RUN_ID;workflowSha=$env:GITHUB_SHA;commands=@();applicationLaunched=$false;observerLaunched=$false;fixtureOrSmokeRun=$false;additionalExtractionOrNativeBuildToolsInstalled=$false;archiveRetainedInArtifact=$false}
function Sdk-Command($Label,$Program,[string[]]$Arguments){
 $record=@{label=$Label;program=$Program;arguments=$Arguments;startTick=[Diagnostics.Stopwatch]::GetTimestamp();exit=$null};$saved=$ErrorActionPreference
 try{$ErrorActionPreference='Continue';& $Program @Arguments 1> (Join-Path $root ($Label+'.stdout.txt')) 2> (Join-Path $root ($Label+'.stderr.txt'));$record.exit=$LASTEXITCODE}
 finally{$ErrorActionPreference=$saved;$record.returnTick=[Diagnostics.Stopwatch]::GetTimestamp();$row.commands+=@($record);Save-Sdk (Join-Path $root 'SDK-COMMANDS.json') $row.commands}
 Need-Sdk ($record.exit -is [int] -and $record.exit -eq 0) ('Raw setup command failure: '+$Label)
}
try{
 Start-Transcript -LiteralPath (Join-Path $root 'sdk-setup-transcript.txt')|Out-Null;$started=$true
 foreach($name in 'setup-sdk.ps1','setup-common.ps1','SDK-PIN.json','RELEASE-CATALOG.json','INPUTS.json'){Copy-Item -LiteralPath (Join-Path $PSScriptRoot $name) -Destination $root}
 $pin=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'SDK-PIN.json') -Raw|ConvertFrom-Json
 Need-Sdk ((Sdk-Equal $pin.release.version '3.50.1') -and (Sdk-Equal $pin.release.hash 'ae9b586f34a8443573f82ef57c3bf914a908cbf7') -and (Sdk-Equal $pin.release.dart_sdk_version '3.14.0') -and (Sdk-Equal $pin.release.dart_sdk_arch 'x64')) 'No SDK/Dart version substitution'
 Need-Sdk (Sdk-Equal (Sdk-Hash (Join-Path $PSScriptRoot 'RELEASE-CATALOG.json')) $pin.catalogSha256) 'Pinned catalog bytes differ'
 Need-Sdk ((Sdk-Equal $pin.archiveUrl 'https://storage.googleapis.com/flutter_infra_release/releases/stable/windows/flutter_windows_3.50.1-stable.zip') -and (Sdk-Equal $pin.release.sha256 '33c1e3d4dd08f1136ddb9c7976cfd2b0ab20296f1565b78ba176a4cbb4e140eb')) 'Exact archive URL/checksum required'
 $expand=Get-Command Expand-Archive -ErrorAction Stop
 Save-Sdk (Join-Path $root 'EXTRACTION-SUPPORT.json') @{powershell=$PSVersionTable.PSVersion.ToString();edition=$PSVersionTable.PSEdition;clr=[Environment]::Version.ToString();bits=64;command=$expand.Name;module=$expand.ModuleName;moduleVersion=$expand.Module.Version.ToString();modulePath=$expand.Module.Path;moduleSha256=(Sdk-Hash $expand.Module.Path);externalUnzipUsed=$false}
 $work=Join-Path $env:RUNNER_TEMP ("m60-sdk-$env:GITHUB_RUN_ID-$env:GITHUB_RUN_ATTEMPT");Need-Sdk (!(Test-Path -LiteralPath $work)) 'Fresh SDK work root required';[void](New-Item -ItemType Directory $work)
 $zip=Join-Path $work 'flutter-sdk.zip';$row.stage='DOWNLOAD_EXACT_OFFICIAL_ARCHIVE';$row.downloadStart=[Diagnostics.Stopwatch]::GetTimestamp()
 Invoke-WebRequest -Uri $pin.archiveUrl -OutFile $zip -ErrorAction Stop
 $row.downloadReturn=[Diagnostics.Stopwatch]::GetTimestamp();$row.archiveBytes=(Get-Item -LiteralPath $zip).Length;$row.archiveSha256=Sdk-Hash $zip
 Verify-SdkArchive $zip $pin.release.sha256
 Save-Sdk (Join-Path $root 'SDK-ARCHIVE-VERIFIED.json') @{url=$pin.archiveUrl;archiveSha256=$row.archiveSha256;bytes=$row.archiveBytes;catalogSha256=$pin.catalogSha256;frameworkCommit=$pin.release.hash;dartVersion=$pin.release.dart_sdk_version;archiveInOwnedEphemeralWorkRoot=$true;archiveIncludedInArtifact=$false}
 $row.stage='EXPAND_EXISTING_POWERSHELL_MODULE';$row.extractStart=[Diagnostics.Stopwatch]::GetTimestamp()
 $extracted=Join-Path $work 'sdk';$row.archiveEntries=Expand-OwnedSdk $zip $extracted
 $row.extractReturn=[Diagnostics.Stopwatch]::GetTimestamp();$sdk=Join-Path $extracted 'flutter';$flutter=Join-Path $sdk 'bin/flutter.bat'
 $row.stage='VERIFY_ACTUAL_SDK_SOURCE_AND_DART'
 Sdk-Command 'sdk-git-head' 'git' @('-C',$sdk,'rev-parse','HEAD')
 $head=(Get-Content -LiteralPath (Join-Path $root 'sdk-git-head.stdout.txt') -Raw).Trim();Need-Sdk (Sdk-Equal $head $pin.release.hash) 'Extracted SDK git HEAD differs'
 Sdk-Command 'sdk-flutter-version' $flutter @('--version','--machine')
 $actual=Get-Content -LiteralPath (Join-Path $root 'sdk-flutter-version.stdout.txt') -Raw|ConvertFrom-Json
 Need-Sdk ((Sdk-Equal $actual.frameworkRevision $pin.release.hash) -and (Sdk-Equal $actual.frameworkVersion $pin.release.version) -and (Sdk-Equal $actual.dartSdkVersion $pin.release.dart_sdk_version)) 'Actual Flutter/Dart identity differs'
 $row.sdkRoot=$sdk;$row.actualVersion=$actual;$row.dartExeSha256=Sdk-Hash (Join-Path $sdk 'bin/cache/dart-sdk/bin/dart.exe');$row.flutterToolsSnapshotSha256=Sdk-Hash (Join-Path $sdk 'bin/cache/flutter_tools.snapshot')
 (Join-Path $sdk 'bin')|Out-File -LiteralPath $env:GITHUB_PATH -Encoding utf8 -Append
 (Join-Path $sdk 'bin/cache/dart-sdk/bin')|Out-File -LiteralPath $env:GITHUB_PATH -Encoding utf8 -Append
 "M60_SDK_ROOT=$sdk"|Out-File -LiteralPath $env:GITHUB_ENV -Encoding utf8 -Append
 "FLUTTER_ROOT=$sdk"|Out-File -LiteralPath $env:GITHUB_ENV -Encoding utf8 -Append
 $row.status='EXACT_SDK_VERIFIED_EXISTING_EXTRACTION_ONLY';$failed=$false
}catch{
 $row.status='RAW_FAILED_SDK_SETUP_NO_RETRY';$row.error=$_.Exception.ToString()
 $_|Format-List * -Force|Out-File -LiteralPath (Join-Path $root 'sdk-setup-error.txt') -Encoding utf8
}finally{
 Save-Sdk (Join-Path $root 'SDK-SETUP-RESULT.json') $row
 if($started){Stop-Transcript|Out-Null}
}
if($failed){exit 1}
