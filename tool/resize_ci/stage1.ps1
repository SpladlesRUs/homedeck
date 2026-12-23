$ErrorActionPreference='Stop'
$out=Join-Path $env:RUNNER_TEMP 'resize-stage1'
New-Item -ItemType Directory -Force $out|Out-Null
'Stage 1 entered; no compilation or runtime operation yet'|Set-Content (Join-Path $out 'bootstrap.log')
python (Join-Path $PSScriptRoot 'verify_inputs.py') --output (Join-Path $out 'input-verification-build.json')
if($LASTEXITCODE -ne 0){throw 'Input verification failed; receipt retained'}
$patch=Join-Path $PSScriptRoot 'resize-diagnostics.patch'
$driver=Join-Path $PSScriptRoot 'resize-synthetic.cs'
if((Get-FileHash $patch).Hash.ToLower() -ne '16bdfe391629463f48fb66b2d9e1f5a3c6e0bfd0cb2a245eb6edcf69ede720fe'){throw 'Patch hash mismatch'}
if((Get-FileHash $driver).Hash.ToLower() -ne '0dae3f2a532380d8de45d7d7232d1ed21707253362539177792ac6066cdfaffb'){throw 'Driver hash mismatch'}
$refs=@((Get-ChildItem "$PSHOME/ref/*.dll").FullName)+@((Get-ChildItem "$PSHOME/System.Drawing.Common.dll","$PSHOME/System.Private.Windows.*.dll" -ErrorAction SilentlyContinue).FullName)
# Compile only. No native method, capture, HWND or process operation is invoked.
Add-Type -ReferencedAssemblies $refs -TypeDefinition (Get-Content $driver -Raw)
'CSharp compilation PASS; no native method invoked'|Set-Content (Join-Path $out 'csharp-compile.log')
foreach($rev in @('bd846364d26aabac5d6c3720025abfe2a4ebbddd','eaa52175250783057b4069a32e9f6bfd76192a2b')){
 $case=Join-Path $out $rev;New-Item -ItemType Directory $case|Out-Null
 $src=Join-Path $env:RUNNER_TEMP ('resize-archive-'+$rev);New-Item -ItemType Directory $src|Out-Null
 git fetch --no-tags --depth=1 origin $rev
 if($LASTEXITCODE -ne 0){throw 'Exact revision fetch failed'}
 if((git rev-parse FETCH_HEAD).Trim() -ne $rev){throw 'Fetched revision mismatch'}
 $archive=Join-Path $env:RUNNER_TEMP ($rev+'.tar')
 git archive --format=tar --output=$archive $rev
 if($LASTEXITCODE -ne 0){throw 'Archive failed'}
 tar -xf $archive -C $src
 if($LASTEXITCODE -ne 0){throw 'Extraction failed'}
 Push-Location $src
 try{
  git apply --check $patch
  if($LASTEXITCODE -ne 0){throw 'Reviewed patch does not apply'}
  git apply $patch
  if($LASTEXITCODE -ne 0){throw 'Patch failed'}
  flutter pub get 2>&1|Tee-Object (Join-Path $case 'pub.log')
  if($LASTEXITCODE -ne 0){throw 'Dependencies failed'}
  Remove-Item Env:HOMEDECK_RESIZE_DIAGNOSTICS -ErrorAction SilentlyContinue
  flutter build windows --release 2>&1|Tee-Object (Join-Path $case 'build.log')
  if($LASTEXITCODE -ne 0){throw 'MSVC release build failed'}
  @'
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/resize_diagnostics.dart';
import 'package:homedeck/core/scan_trace.dart';
void main(){testWidgets('default off emits nothing and schedules nothing',(t)async{
 final lines=<String>[];ScanTrace.enabled=true;ScanTrace.appendForTest=(p,s)async{lines.add(s);};
 addTearDown((){ScanTrace.appendForTest=null;ScanTrace.enabled=false;});
 late BuildContext context;await t.pumpWidget(MaterialApp(home:Builder(builder:(c){context=c;return const SizedBox();})));await t.pumpAndSettle();
 expect(ResizeDiagnostics.enabled,isFalse);final observer=ResizeDiagnostics(()=>context);observer.start();expect(SchedulerBinding.instance.hasScheduledFrame,isFalse);
 t.view.devicePixelRatio=1.5;addTearDown(t.view.resetDevicePixelRatio);await t.pump();await t.runAsync(()=>ScanTrace.idle);expect(lines,isEmpty);observer.dispose();
});}
'@ |Set-Content test/ui/resize_diagnostics_off_ci_test.dart
  flutter test test/ui/resize_diagnostics_off_ci_test.dart --reporter expanded 2>&1|Tee-Object (Join-Path $case 'observer-off.log')
  if($LASTEXITCODE -ne 0){throw 'Default-off observer contract failed'}
  $env:HOMEDECK_RESIZE_DIAGNOSTICS='1'
  flutter test test/ui/resize_diagnostics_probe_test.dart --reporter expanded 2>&1|Tee-Object (Join-Path $case 'observer-on.log')
  if($LASTEXITCODE -ne 0){throw 'Opt-in observer contract failed'}
  @{revision=$rev;patch_sha256=(Get-FileHash $patch).Hash;exe_sha256=(Get-FileHash build/windows/x64/runner/Release/homedeck.exe).Hash;mode='release';runtime_executed=$false;capture_executed=$false;presentation='unobserved';stage='compile-and-observer-contracts-only'}|ConvertTo-Json|Set-Content (Join-Path $case 'qualification.json')
 }finally{Remove-Item Env:HOMEDECK_RESIZE_DIAGNOSTICS -ErrorAction SilentlyContinue;Pop-Location}
}
