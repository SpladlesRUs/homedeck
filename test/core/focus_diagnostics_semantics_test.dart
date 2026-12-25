import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:homedeck/core/focus_diagnostics.dart';
void main(){
 TestWidgetsFlutterBinding.ensureInitialized();
 test('observe engine focus actions without adding handlers or recording arguments',()async{
  final events=<Object?>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(FocusDiagnostics.channel,(call)async{events.add(call.arguments);return null;});
  FocusDiagnostics.start();
  try{
   final dispatch=ui.PlatformDispatcher.instance.onSemanticsActionEvent!;
   dispatch(const ui.SemanticsActionEvent(viewId:0,nodeId:111,type:ui.SemanticsAction.didGainAccessibilityFocus));
   dispatch(const ui.SemanticsActionEvent(viewId:0,nodeId:111,type:ui.SemanticsAction.setText,arguments:'MUST_NOT_CAPTURE_TYPED_TEXT'));
   await Future<void>.value();await Future<void>.value();
   expect(events.length,FocusDiagnostics.enabled?1:0);
   if(events.isNotEmpty){expect((events.single as Map)['source'],'semantics');expect((events.single as Map)['node'],111);expect((events.single as Map)['detail'],1);expect(events.toString(),isNot(contains('MUST_NOT_CAPTURE')));}
  }finally{FocusDiagnostics.stop();}
 });
}
