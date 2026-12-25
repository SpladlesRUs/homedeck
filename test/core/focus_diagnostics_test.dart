import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/focus_diagnostics.dart';
void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 test('disabled default, nav allowlist, bounded numeric-only payload and map gate',()async{
  final events=<Map<Object?,Object?>>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(FocusDiagnostics.channel,(call)async{expect(call.method,'focusDiagnosticEvent');events.add(call.arguments as Map<Object?,Object?>);return null;});
  expect(FocusDiagnostics.direction('up'),'up');
  final diagnostic={'direction':'up','focusDiagInput':17};
  expect(FocusDiagnostics.direction(diagnostic),FocusDiagnostics.enabled?'up':'');
  expect(FocusDiagnostics.token(diagnostic),FocusDiagnostics.enabled?17:0);
  expect(FocusDiagnostics.token({'focusDiagInput':-1}),0);
  expect(FocusDiagnostics.selection('secret-title-or-path'),3);
  FocusDiagnostics.note('secret typed string',key:9);FocusDiagnostics.note('hardware',key:65);
  for(var i=0;i<1100;i++){FocusDiagnostics.note('hardware',key:9,node:123,owner:2);}
  await Future<void>.value();await Future<void>.value();
  expect(events.length,FocusDiagnostics.enabled?FocusDiagnostics.limit:0);
  for(final event in events){expect(event['source'],'hardware');expect(event['key'],9);expect(event.keys.toSet(),{'source','seq','input','context','key','node','owner','selected','detail','generation','created'});expect(event.values.whereType<String>().toList(),['hardware']);}
 });
 test('isolated profile marker required independently of trace compile gate',(){
  final root=Platform.environment['HOMEDECK_FOCUS_DIAG_ROOT'];
  if(root==null){expect(FocusDiagnostics.profileOverride,throwsStateError);}else{expect(FocusDiagnostics.profileOverride().path,root);}
 });
}
